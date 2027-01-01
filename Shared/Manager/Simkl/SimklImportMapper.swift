//
//  SimklImportMapper.swift
//  Cronica
//

import Foundation
import CronicaCore

enum SimklImportResult {
    case inserted
    case updated
    case skipped
}

enum SimklImportMapper {
    @MainActor
    static func importEntry(
        _ entry: SimklLibraryEntry,
        preferredMedia: MediaType,
        requireTMDB: Bool
    ) async throws -> SimklImportResult {
        guard let mediaObject = entry.mediaObject,
              let tmdbID = mediaObject.ids?.tmdb?.intValue else {
            return .skipped
        }

        let media: MediaType = {
            if preferredMedia == .movie || entry.movie != nil {
                return .movie
            }
            return .tvShow
        }()

        if requireTMDB, mediaObject.ids?.tmdb?.intValue == nil {
            return .skipped
        }

        let contentID = "\(tmdbID)@\(media.toInt)"
        let persistence = PersistenceController.shared
        let existed = persistence.isItemSaved(id: contentID)

        let content: ItemContent
        do {
            content = try await NetworkService.shared.fetchItem(id: tmdbID, type: media)
        } catch {
            // Still allow a minimal local row if TMDB lookup fails but we know the ID.
            if existed {
                applyStatus(entry, to: contentID, media: media)
                return .updated
            }
            throw error
        }

        let episodeIDs = media == .tvShow ? await fetchEpisodeIDs(for: entry, showID: tmdbID) : [:]

        if !existed {
            persistence.save(content)
        } else {
            persistence.update(item: content)
        }

        applyStatus(entry, to: content.itemContentID, media: media, episodeIDs: episodeIDs)
        SimklKnownItemsStore.insert(content.itemContentID)
        return existed ? .updated : .inserted
    }

    /// TMDB episode IDs for each season the entry has watched episodes in: season → episode number → ID.
    ///
    /// SIMKL reports episodes by number, while watched episodes are stored by TMDB episode ID.
    /// A season that can't be fetched is left out, so its episodes are skipped rather than stored wrongly.
    static func fetchEpisodeIDs(for entry: SimklLibraryEntry, showID: Int) async -> EpisodeIDs {
        let seasonNumbers = Set((entry.seasons ?? []).compactMap { season -> Int? in
            guard let number = season.number,
                  (season.episodes ?? []).contains(where: { $0.isWatched }) else { return nil }
            return number
        })
        guard !seasonNumbers.isEmpty else { return [:] }

        return await withTaskGroup(of: (Int, [Int: Int]?).self) { group in
            for number in seasonNumbers {
                group.addTask {
                    guard let season = try? await NetworkService.shared.fetchSeason(id: showID, season: number) else {
                        return (number, nil)
                    }
                    var ids: [Int: Int] = [:]
                    for episode in season.episodes ?? [] {
                        if let episodeNumber = episode.episodeNumber {
                            ids[episodeNumber] = episode.id
                        }
                    }
                    return (number, ids)
                }
            }
            var result: EpisodeIDs = [:]
            for await (number, ids) in group {
                if let ids {
                    result[number] = ids
                } else {
                    AppLogger.network.error("SIMKL import could not load season \(number) of show \(showID); its episodes were skipped.")
                }
            }
            return result
        }
    }

    /// Season number → episode number → TMDB episode ID.
    typealias EpisodeIDs = [Int: [Int: Int]]

    /// Maps SIMKL status / episode progress onto an existing Cronica watchlist item.
    @MainActor
    static func applyStatus(
        _ entry: SimklLibraryEntry,
        to contentID: String,
        media: MediaType,
        episodeIDs: EpisodeIDs = [:],
        persistence: PersistenceController = .shared
    ) {
        guard let item = persistence.fetch(for: contentID) else { return }
        let status = entry.status ?? .plantowatch

        switch status {
        case .plantowatch:
            item.watched = false
            item.isWatching = false
            item.isArchive = false
        case .watching, .hold:
            item.watched = false
            item.isWatching = true
            item.isArchive = false
            applyEpisodes(entry, to: item, episodeIDs: episodeIDs)
        case .completed:
            item.watched = true
            item.isWatching = false
            item.isArchive = false
            if media == .tvShow {
                applyEpisodes(entry, to: item, episodeIDs: episodeIDs)
            }
        case .dropped:
            item.watched = false
            item.isWatching = false
            item.isArchive = true
        }

        if item.watched {
            if let parsed = parseSimklDate(entry.lastWatchedAt) {
                item.watchedDate = parsed
            } else if item.watchedDate == nil {
                // Keep nil for historical imports without a date rather than inventing "now".
            }
        } else {
            item.watchedDate = nil
        }

        if let rating = entry.userRating {
            // SIMKL uses 1–10; Cronica stores 0–5 stars.
            item.userRating = Int64(max(0, min(5, (rating + 1) / 2)))
        }

        item.lastValuesUpdated = Date()
        persistence.save()
    }

    @MainActor
    private static func applyEpisodes(_ entry: SimklLibraryEntry, to item: WatchlistItem, episodeIDs: EpisodeIDs) {
        guard let seasons = entry.seasons, !seasons.isEmpty else { return }

        // Stored as "-<TMDB episode ID>@<season>" back to back. Work on whole tokens: a substring
        // check would treat "-5@1" as present whenever "-5@10" is.
        var tokens: [String] = []
        var known = Set<String>()
        for piece in (item.watchedEpisodes ?? "").split(separator: "-") where piece.contains("@") {
            let token = "-\(piece)"
            if known.insert(token).inserted { tokens.append(token) }
        }

        var lastWatched: (season: Int, number: Int, id: Int)?
        for season in seasons {
            guard let seasonNumber = season.number, let ids = episodeIDs[seasonNumber] else { continue }
            let idsInSeason = Set(ids.values)
            for episode in season.episodes ?? [] {
                guard episode.isWatched, let number = episode.number, let id = ids[number] else { continue }
                // Earlier imports stored the episode number in place of the ID, which nothing else
                // in the app can match. Drop that token unless it is a real episode ID of this season.
                let numberToken = episodeToken(episodeID: number, season: seasonNumber)
                if !idsInSeason.contains(number), known.remove(numberToken) != nil {
                    tokens.removeAll { $0 == numberToken }
                }
                let token = episodeToken(episodeID: id, season: seasonNumber)
                if known.insert(token).inserted { tokens.append(token) }
                if lastWatched == nil || (seasonNumber, number) > (lastWatched!.season, lastWatched!.number) {
                    lastWatched = (seasonNumber, number, id)
                }
            }
        }

        let watched = tokens.joined()
        item.watchedEpisodes = watched
        if !watched.isEmpty {
            item.isWatching = item.isWatching || !(entry.status == .completed)
        }

        // Point Up Next at the episode after the last one watched, the way marking it in the app
        // does. Without this Up Next offers S1E1 again, and marking a watched episode un-watches it.
        guard let lastWatched, entry.status != .completed else { return }
        let hasNextInSeason = episodeIDs[lastWatched.season]?[lastWatched.number + 1] != nil
        let next = hasNextInSeason
            ? (season: lastWatched.season, number: lastWatched.number + 1)
            : (season: lastWatched.season + 1, number: 1)
        let current = (Int(item.seasonNumberUpNext), Int(item.nextEpisodeNumberUpNext))
        if (next.season, next.number) > current {
            item.seasonNumberUpNext = Int64(next.season)
            item.nextEpisodeNumberUpNext = Int64(next.number)
            item.lastSelectedSeason = Int64(lastWatched.season)
            item.lastWatchedEpisode = Int64(lastWatched.id)
            if !item.hideFromUpNext {
                item.displayOnUpNext = true
            }
        }
    }

    // MARK: - Test helpers

    static func contentID(tmdbID: Int, media: MediaType) -> String {
        "\(tmdbID)@\(media.toInt)"
    }

    static func cronicaRating(fromSimkl rating: Int) -> Int64 {
        Int64(max(0, min(5, (rating + 1) / 2)))
    }

    /// Cronica 0–5 stars → SIMKL 1–10 (0 clears).
    static func simklRating(fromCronica rating: Int) -> Int {
        max(0, min(10, rating * 2))
    }

    static func shouldSkipAnimeWithoutTMDB(_ entry: SimklLibraryEntry) -> Bool {
        entry.mediaObject?.ids?.tmdb?.intValue == nil
    }


    static func parseSimklDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFractional.date(from: value) { return date }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: value) { return date }
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(secondsFromGMT: 0)
        day.dateFormat = "yyyy-MM-dd"
        return day.date(from: value)
    }

    static func episodeToken(episodeID: Int, season: Int) -> String {
        "-\(episodeID)@\(season)"
    }
}

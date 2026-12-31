import XCTest
@testable import CronicaCore

final class CronicaCoreTests: XCTestCase {
    func testMediaTypeMovieRawValue() {
        XCTAssertEqual(MediaType.movie.rawValue, "movie")
    }

    func testNetworkErrorDescriptions() {
        XCTAssertFalse(NetworkError.invalidApi.localizedName.isEmpty)
        XCTAssertFalse(NetworkError.decodingError.localizedName.isEmpty)
        XCTAssertFalse(NetworkError.unreachable.localizedName.isEmpty)
        XCTAssertFalse(NetworkError.accessDenied.localizedName.isEmpty)
    }

    func testTMDBConnectionFailureClassifiesTransportErrors() {
        XCTAssertEqual(TMDBConnectionFailure.classify(URLError(.cannotConnectToHost)), .unreachable)
        XCTAssertEqual(TMDBConnectionFailure.classify(URLError(.cannotFindHost)), .unreachable)
        XCTAssertEqual(TMDBConnectionFailure.classify(URLError(.dnsLookupFailed)), .unreachable)
        XCTAssertEqual(TMDBConnectionFailure.classify(URLError(.timedOut)), .unreachable)
        XCTAssertEqual(TMDBConnectionFailure.classify(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(TMDBConnectionFailure.classify(NetworkError.accessDenied), .accessDenied)
        XCTAssertNil(TMDBConnectionFailure.classify(NetworkError.decodingError))
        XCTAssertNil(TMDBConnectionFailure.classify(NetworkError.contentRemoved))
        XCTAssertTrue(TMDBConnectionFailure.unreachable.showsRegionHelp)
        XCTAssertFalse(TMDBConnectionFailure.offline.showsRegionHelp)
        XCTAssertFalse(TMDBConnectionFailure.unreachable.message.isEmpty)
        XCTAssertEqual(
            TMDBConnectionFailure.userFacingMessage(for: URLError(.cannotConnectToHost)),
            TMDBConnectionFailure.unreachable.message
        )
    }

    func testItemContentIDFormat() {
        var item = ItemContent(
            adult: nil, id: 42, title: "Test", name: nil, overview: nil, originalTitle: nil,
            posterPath: nil, backdropPath: nil, profilePath: nil, releaseDate: nil, status: nil, imdbId: nil,
            runtime: nil, numberOfEpisodes: nil, numberOfSeasons: nil, voteCount: nil,
            popularity: nil, voteAverage: nil, productionCompanies: nil, productionCountries: nil,
            seasons: nil, genres: nil, credits: nil, recommendations: nil, releaseDates: nil,
            mediaType: "movie", videos: nil, nextEpisodeToAir: nil, lastEpisodeToAir: nil,
            originalName: nil, firstAirDate: nil, homepage: nil, episodeRunTime: nil,
            placeholderImagePath: nil
        )
        XCTAssertEqual(item.itemContentID, "42@0")
        XCTAssertEqual(item.cronicaDeepLinkURL?.absoluteString, "cronica://42@0")
    }

    func testURLBuilderReturnsNilForMissingPath() {
        XCTAssertNil(NetworkService.urlBuilder(size: .w500, path: nil))
    }

    func testUITestingMockItemsDoesNotCrash() {
        XCTAssertNotNil(UITestingConfiguration.mockItems)
    }

    func testItemCalendarReleaseDateUsesTheatricalDateForMovies() {
        let releaseDate = Self.sampleDate(year: 2026, month: 8, day: 15)
        let item = Self.makeItem(
            id: 1,
            mediaType: "movie",
            releaseDate: Self.formatted(releaseDate)
        )

        XCTAssertEqual(item.itemCalendarReleaseDate, releaseDate)
    }

    func testItemCalendarReleaseDateUsesNextEpisodeDateForTVShows() {
        let episodeDate = Self.sampleDate(year: 2026, month: 9, day: 3)
        let episode = Episode(
            id: 10,
            episodeNumber: 5,
            seasonNumber: 2,
            name: "Mid-season",
            overview: nil,
            stillPath: nil,
            airDate: Self.formatted(episodeDate)
        )
        let item = Self.makeItem(id: 2, mediaType: "tv", nextEpisodeToAir: episode)

        XCTAssertEqual(item.itemCalendarReleaseDate, episodeDate)
    }

    func testItemCalendarReleaseDateFallsBackForTVShowsWithoutNextEpisode() {
        let lastAir = Self.sampleDate(year: 2024, month: 1, day: 10)
        let episode = Episode(
            id: 12,
            episodeNumber: 1,
            seasonNumber: 1,
            name: "Pilot",
            overview: nil,
            stillPath: nil,
            airDate: Self.formatted(lastAir)
        )
        let item = Self.makeItem(id: 3, mediaType: "tv", lastEpisodeToAir: episode)

        XCTAssertEqual(item.itemCalendarReleaseDate, lastAir)
    }

    func testNextEpisodeDateSupportsMidSeasonEpisodes() {
        let episodeDate = Self.sampleDate(year: 2026, month: 11, day: 20)
        let episode = Episode(
            id: 11,
            episodeNumber: 8,
            seasonNumber: 4,
            name: "Finale",
            overview: nil,
            stillPath: nil,
            airDate: Self.formatted(episodeDate)
        )
        let item = Self.makeItem(id: 4, mediaType: "tv", nextEpisodeToAir: episode)

        XCTAssertEqual(item.nextEpisodeDate, episodeDate)
        XCTAssertEqual(item.itemCalendarReleaseDate, episodeDate)
    }

    private static func makeItem(
        id: Int,
        mediaType: String,
        releaseDate: String? = nil,
        firstAirDate: String? = nil,
        nextEpisodeToAir: Episode? = nil,
        lastEpisodeToAir: Episode? = nil
    ) -> ItemContent {
        ItemContent(
            adult: nil,
            id: id,
            title: mediaType == "movie" ? "Movie \(id)" : nil,
            name: mediaType == "tv" ? "Series \(id)" : nil,
            overview: nil,
            originalTitle: nil,
            posterPath: nil,
            backdropPath: nil,
            profilePath: nil,
            releaseDate: releaseDate,
            status: nil,
            imdbId: nil,
            runtime: nil,
            numberOfEpisodes: nil,
            numberOfSeasons: nil,
            voteCount: nil,
            popularity: nil,
            voteAverage: nil,
            productionCompanies: nil,
            productionCountries: nil,
            seasons: nil,
            genres: nil,
            credits: nil,
            recommendations: nil,
            releaseDates: nil,
            mediaType: mediaType,
            videos: nil,
            nextEpisodeToAir: nextEpisodeToAir,
            lastEpisodeToAir: lastEpisodeToAir,
            originalName: nil,
            firstAirDate: firstAirDate,
            homepage: nil,
            episodeRunTime: nil,
            placeholderImagePath: nil
        )
    }

    private static func sampleDate(year: Int, month: Int, day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private static func formatted(_ date: Date) -> String {
        DatesManager.dateFormatter.string(from: date)
    }

    func testVoiceRoleDetectionIncludesLocalizedKeywords() {
        let voice = Person(
            adult: nil, id: 1, name: "Alex", job: nil, character: "Hero (voice)",
            biography: nil, profilePath: nil, knownForDepartment: "Acting", combinedCredits: nil, popularity: nil
        )
        let german = Person(
            adult: nil, id: 2, name: "Alex", job: "Synchronsprecher", character: "Held",
            biography: nil, profilePath: nil, knownForDepartment: "Acting", combinedCredits: nil, popularity: nil
        )
        let onScreen = Person(
            adult: nil, id: 3, name: "Alex", job: nil, character: "Hero",
            biography: nil, profilePath: nil, knownForDepartment: "Acting", combinedCredits: nil, popularity: nil
        )

        XCTAssertTrue(voice.isVoiceRole)
        XCTAssertTrue(german.isVoiceRole)
        XCTAssertFalse(onScreen.isVoiceRole)
    }

    func testVoiceCastSplittingAndAggregateCreditsParsing() throws {
        let cast = [
            Person(adult: nil, id: 1, name: "A", job: nil, character: "Lead (voice)", biography: nil, profilePath: nil, knownForDepartment: "Acting", combinedCredits: nil, popularity: nil),
            Person(adult: nil, id: 2, name: "B", job: nil, character: "Lead", biography: nil, profilePath: nil, knownForDepartment: "Acting", combinedCredits: nil, popularity: nil),
            Person(adult: nil, id: 1, name: "A", job: nil, character: "Alt (voice)", biography: nil, profilePath: nil, knownForDepartment: "Acting", combinedCredits: nil, popularity: nil)
        ]
        let split = VoiceCastFormatter.splitCast(cast)
        XCTAssertEqual(split.onScreen.count, 1)
        XCTAssertEqual(split.voice.count, 2)
        XCTAssertEqual(VoiceCastFormatter.deduplicatedVoiceCast(cast).count, 1)

        let json = """
        {"id":1399,"cast":[{"adult":false,"id":10,"name":"Actor","profile_path":"/a.jpg","known_for_department":"Acting","popularity":1.0,"roles":[{"character":"Dragon (voice)"}]}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(AggregateCreditsResponse.self, from: Data(json.utf8))
        let person = try XCTUnwrap(response.cast.first?.toPerson())
        XCTAssertTrue(person.isVoiceRole)
        XCTAssertEqual(person.character, "Dragon (voice)")
    }

    func testFixedFormatDatesAreGregorianRegardlessOfDeviceCalendar() throws {
        let formatter = DatesManager.dateFormatter
        XCTAssertEqual(formatter.calendar.identifier, .gregorian)
        XCTAssertEqual(formatter.locale.identifier, "en_US_POSIX")

        let date = try XCTUnwrap(formatter.date(from: "2026-12-25"))
        let components = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 12)
        XCTAssertEqual(components.day, 25)
        XCTAssertEqual("2026-12-25".toDate(), date)
    }

    func testSentryDSNRejectsValueTruncatedByXcconfigComment() {
        XCTAssertNil(Key.validatedSentryDSN(""))
        XCTAssertNil(Key.validatedSentryDSN("https:"))
        XCTAssertNil(Key.validatedSentryDSN("https://ingest.example.com/1"))
        XCTAssertEqual(
            Key.validatedSentryDSN("https://public@ingest.example.com/1"),
            "https://public@ingest.example.com/1"
        )
    }
}

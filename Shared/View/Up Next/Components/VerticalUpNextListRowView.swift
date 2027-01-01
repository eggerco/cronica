//
//  VerticalUpNextListRowView.swift
//  Story (iOS)
//
//  Created by Alexandre Madeira on 05/02/24.
//

import SwiftUI
import NukeUI

struct VerticalUpNextListRowView: View {
    let item: UpNextEpisode
    @StateObject private var settings: SettingsStore = .shared
    @State private var askConfirmation = false
    @EnvironmentObject var viewModel: UpNextViewModel
    @Binding var selectedEpisode: UpNextEpisode?
    var body: some View {
        Button {
            askConfirmation.toggle()
        } label: {
            ThumbnailRowLayout {
                LazyImage(url: settings.preferCoverOnUpNext ? item.backupImage : item.episode.itemImageLarge ?? item.backupImage) { state in
                    if let image = state.image {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Rectangle().fill(.gray.gradient)
                            Image(systemName: "sparkles.tv")
                                .foregroundColor(.white.opacity(0.8))
                        }
                        .frame(width: 80, height: 50)
                    }
                }
                .transition(.opacity)
                .frame(width: 80, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading) {
                    Text(item.showTitle)
                        .font(.callout)
                        .rowLineLimit(1)
                    Text(String(format: String(localized: "S%d, E%d"), item.episode.itemSeasonNumber, item.episode.itemEpisodeNumber))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .rowLineLimit(1)
                    if let progress = item.watchProgressLabel {
                        Text(progress)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .rowLineLimit(1)
                    }
                }
                .padding(.leading, 2)
                Spacer()
                if item.watchProgress > 0 {
                    WatchProgressRing(progress: item.watchProgress, size: 26)
                        .padding(.trailing, 4)
                }
            }
        }
        .buttonStyle(.plain)
#if !os(tvOS)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Watched", systemImage: "rectangle.badge.checkmark") {
                Task { await viewModel.markAsWatched(item) }
            }
        }
#endif
        .contextMenu {
            Button("Show Details") {
                selectedEpisode = item
            }
            Button("Skip this episode") {
                Task { await viewModel.skipEpisode(for: item) }
            }
            Button("Hide from Up Next", systemImage: "eye.slash") {
                Task { await viewModel.hideFromUpNext(item) }
            }
        }
        .confirmationDialog("Confirm Watched Episode",
                            isPresented: $askConfirmation, titleVisibility: .visible) {
            Button("Confirm") {
                Task {
                    await viewModel.markAsWatched(item)
                }
            }
            Button("Cancel", role: .cancel) {
                askConfirmation = false
            }
        } message: {
            Text("Mark Episode \(item.episode.itemEpisodeNumber) from season \(item.episode.itemSeasonNumber) of \(item.showTitle) as Watched?")
        }
    }
}

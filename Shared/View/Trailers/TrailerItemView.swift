//
//  TrailerItemView.swift
//  Cronica
//
//  Created by Alexandre Madeira on 20/08/22.
//

import SwiftUI
import NukeUI
#if os(iOS)
import YouTubePlayerKit
#endif

struct TrailerItemView: View {
    private let trailer: VideoItem
#if os(iOS)
    private let player: YouTubePlayer
#elseif os(tvOS)
    @FocusState var isFocused
#endif
    @State private var isLoading = false
#if os(iOS)
    @State private var showPlayer = false
    /// iPad plays web video inline instead of promoting it to the system fullscreen player,
    /// so the hidden player that iPhone relies on would only produce audio there.
    private var playsInline: Bool { UIDevice.current.userInterfaceIdiom == .pad }
#endif
    @AppStorage("openInYouTube") private var openInYouTube = false
    @Environment(\.openURL) private var openURL
    init(trailer: VideoItem) {
        self.trailer = trailer
#if os(iOS)
        self.player = YouTubePlayer(
            source: .video(id: trailer.videoID),
            configuration: .init(
                automaticallyAdjustsContentInsets: true,
                allowsPictureInPictureMediaPlayback: false,
                fullscreenMode: .system,
                autoPlay: false,
                showControls: true,
                showFullscreenButton: true,
                useModestBranding: true,
                playInline: false,
                showRelatedVideos: false
            )
        )
#endif
    }
    var body: some View {
#if os(tvOS)
        VStack {
            Button {
                openVideo()
            } label: {
                LazyImage(url: trailer.thumbnail) { state in
                    if let image = state.image {
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        placeholder
                    }
                }
                .transition(.opacity)
                .frame(width: DrawingConstants.imageWidth,
                       height: DrawingConstants.imageHeight)
                .clipShape(RoundedRectangle(cornerRadius: DrawingConstants.imageRadius,
                                            style: .continuous))
                .overlay { overlay }
            }
            .buttonStyle(.borderless)
            .hoverEffectDisabled(true)
            .focused($isFocused)
            HStack {
                Text(trailer.title)
                    .lineLimit(DrawingConstants.lineLimits)
                    .padding([.trailing, .bottom])
                    .font(.caption)
                    .foregroundColor(isFocused ? .primary : .secondary)
                Spacer()
            }
        }
        .frame(width: DrawingConstants.imageWidth)
#else
        Button {
            openVideo()
        } label: {
            ZStack {
#if os(iOS)
                if !playsInline {
                    YouTubePlayerView(player)
                        .frame(width: DrawingConstants.imageWidth,
                               height: DrawingConstants.imageHeight)
                        .opacity(0)
                }
#endif
                VStack {
                    LazyImage(url: trailer.thumbnail) { state in
                        if let image = state.image {
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            placeholder
                        }
                    }
                    .transition(.opacity)
                    .frame(width: DrawingConstants.imageWidth,
                           height: DrawingConstants.imageHeight)
                    .clipShape(RoundedRectangle(cornerRadius: DrawingConstants.imageRadius,
                                                style: .continuous))
                    .overlay { overlay }
                    .applyHoverEffect()
                    .shadow(radius: 2.5)
                    HStack {
                        Text(trailer.title)
                            .railLineLimit(DrawingConstants.lineLimits)
                            .padding([.trailing, .bottom])
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
                .frame(width: DrawingConstants.imageWidth)
            }
            .frame(width: DrawingConstants.imageWidth)
            .accessibilityElement(children: .combine)
        }
        .accessibilityLabel(trailer.title)
        .buttonStyle(.plain)
#if os(iOS)
        .fullScreenCover(isPresented: $showPlayer) {
            TrailerPlayerView(trailer: trailer)
        }
#endif
#endif
    }
    
    private func openVideo() {
#if os(iOS)
        if openInYouTube, let url = trailer.url {
            openURL(url)
        } else if playsInline {
            showPlayer = true
        } else {
            self.isLoading = true
            player.play()
        }
#elseif os(visionOS) || os(macOS)
        if let url = trailer.url {
            openURL(url)
        }
#elseif os(tvOS)
        if let videoUrl = trailer.url {
            let cleanUrl = "youtube://\(videoUrl)".replacingOccurrences(of: "youtube://https://", with: "youtube://")
            let cleanYouTubeUrl = cleanUrl.replacingOccurrences(of: "embed/", with: "watch?v=")
            guard let url = URL(string: cleanYouTubeUrl) else { return }
            openURL(url)
        }
#endif
    }
    
    private var placeholder: some View {
        ZStack {
            Color.secondary
            Image(systemName: "play.fill")
                .foregroundColor(.white)
                .imageScale(.medium)
        }
        .transition(.opacity)
        .frame(width: DrawingConstants.imageWidth,
               height: DrawingConstants.imageHeight)
        .clipShape(RoundedRectangle(cornerRadius: DrawingConstants.imageRadius,
                                    style: .continuous))
    }
    
    private var overlay: some View {
        ZStack {
            Color.black.opacity(DrawingConstants.overlayOpacity)
#if os(iOS)
            if isLoading {
                ProgressView()
                    .tint(.white)
                    .frame(width: DrawingConstants.overlayWidth,
                           height: DrawingConstants.overlayHeight,
                           alignment: .center)
                    .padding()
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                            withAnimation { self.isLoading = false }
                        }
                    }
            } else {
                Image(systemName: "play.circle.fill")
                    .resizable()
                    .frame(width: DrawingConstants.overlayWidth,
                           height: DrawingConstants.overlayHeight,
                           alignment: .center)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .secondary)
                    .scaledToFit()
                    .imageScale(.medium)
                    .padding()
            }
#else
            Image(systemName: "play.circle.fill")
                .resizable()
                .frame(width: DrawingConstants.overlayWidth,
                       height: DrawingConstants.overlayHeight,
                       alignment: .center)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .secondary)
                .scaledToFit()
                .imageScale(.medium)
                .padding()
#endif
        }
        .frame(width: DrawingConstants.imageWidth,
               height: DrawingConstants.imageHeight)
        .clipShape(RoundedRectangle(cornerRadius: DrawingConstants.imageRadius,
                                    style: .continuous))
    }
}

#if os(iOS)
/// A visible trailer player, presented where the system won't take web video fullscreen on its own.
private struct TrailerPlayerView: View {
    private let title: String
    @StateObject private var player: YouTubePlayer
    @Environment(\.dismiss) private var dismiss
    init(trailer: VideoItem) {
        self.title = trailer.title
        _player = StateObject(
            wrappedValue: YouTubePlayer(
                source: .video(id: trailer.videoID),
                configuration: .init(
                    fullscreenMode: .system,
                    autoPlay: true,
                    showControls: true,
                    showFullscreenButton: true,
                    useModestBranding: true,
                    playInline: true,
                    showRelatedVideos: false
                )
            )
        )
    }
    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                YouTubePlayerView(player) { state in
                    switch state {
                    case .idle:
                        ProgressView().tint(.white)
                    case .ready:
                        EmptyView()
                    case .error:
                        ContentUnavailableView("Try again later",
                                               systemImage: "play.slash")
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .nativeSheetDismissToolbar { dismiss() }
        }
        .preferredColorScheme(.dark)
    }
}
#endif

private struct DrawingConstants {
    static let imageRadius: CGFloat = 12
    static let imageShadow: CGFloat = 2.5
#if !os(tvOS)
    static let imageWidth: CGFloat = 220
    static let imageHeight: CGFloat = 120
#else
    static let imageWidth: CGFloat = 440
    static let imageHeight: CGFloat = 240
#endif
    static let overlayOpacity: Double = 0.2
    static let overlayWidth: CGFloat = 50
    static let overlayHeight: CGFloat = 50
    static let lineLimits: Int = 1
}

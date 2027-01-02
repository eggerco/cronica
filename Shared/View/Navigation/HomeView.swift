//
//  HomeView.swift
//  Story
//
//  Created by Alexandre Madeira on 10/02/22.
//

import SwiftUI

struct HomeView: View {
    static let tag: Screens? = .home
#if os(tvOS) || os(macOS)
    @AppStorage("showOnboarding") private var displayOnboard = false
#else
    @AppStorage("showOnboarding") private var displayOnboard = true
#endif
    @StateObject private var viewModel = HomeViewModel()
    @StateObject private var homeSections = HomeSectionStore.shared
    @State private var showNotifications = false
    @State private var showPopup = false
    @State private var reloadHome = false
    @State private var showWhatsNew = false
    @State private var hasNotifications = false
    @State private var popupType: ActionPopupItems?
    @State private var visibleHeight: CGFloat?
#if os(iOS)
    @AppStorage("launchCount") var launchCount: Int = 0
    @AppStorage("askedForReview") var askedForReview = false
    @State private var showReviewBanner = false
    @State private var showSettings = false
#endif
    var body: some View {
        homeContentView
        .accessibilityIdentifier("Home View")
#if os(iOS)
        .refreshable {
            reloadHome = true
            viewModel.reload()
        }
        .onAppear {
            checkAskForReview()
        }
#endif
        .actionPopup(isShowing: $showPopup, for: popupType)
#if os(tvOS)
        .ignoresSafeArea(.all, edges: .horizontal)
#endif
        .cronicaHomeNavigationDestinations(showNotifications: $showNotifications)
#if !os(tvOS) && !os(watchOS)
        .navigationDestination(for: AppNavigationRoute.self) { route in
            switch route {
            case .upNextList:
                VerticalUpNextListView().environmentObject(UpNextViewModel.shared)
            }
        }
#endif
        .onAppear {
            checkVersion()
#if os(iOS) || os(macOS)
            Task {
                let notifications = await NotificationManager.shared.hasDeliveredItems()
                hasNotifications = notifications
            }
#endif
        }
#if !os(tvOS)
        .navigationTitle("Home")
#endif
        .toolbar {
#if os(macOS)
            ToolbarItem(placement: .navigation) {
                Button {
                    reloadHome = true
                    viewModel.reload()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                }
                .keyboardShortcut("r", modifiers: .command)
            }
            ToolbarItem {
                NavigationLink(value: Screens.notifications) {
                    Label("Notifications", systemImage: hasNotifications ? "bell.badge.fill" : "bell")
                        .labelStyle(.iconOnly)
                }
            }
#elseif os(iOS) || os(visionOS)
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack {
                    NavigationLink(value: Screens.notifications) {
                        Image(systemName: hasNotifications ? "bell.badge.fill" : "bell")
                            .accessibilityLabel("Notifications")
                    }
                    NavigationLink(value: SettingsScreens.settings) {
                        Image(systemName: "gearshape")
                            .accessibilityLabel("Settings")
                    }
                }
            }
#endif
        }
#if !os(macOS)
        .sheet(isPresented: $displayOnboard) {
            WelcomeView()
        }
#endif
        .task {
            let notifications = await NotificationManager.shared.hasDeliveredItems()
            hasNotifications = notifications
        }
        .task(id: homeSections.visibleOrderedSections.map(\.rawValue).joined(separator: ",")) {
            await viewModel.load(visibleKinds: homeSections.visibleOrderedSections)
        }
    }

    private var homeContentView: some View {
        let sections = homeSections.visibleOrderedSections
        let catalogStatusSection = viewModel.catalogStatusSection(in: sections)
        return ScrollView {
            VStack(alignment: .leading) {
#if os(iOS)
                if showReviewBanner { CallToReviewAppView(showView: $showReviewBanner).unredacted() }
#endif
                ForEach(sections) { section in
                    if section == catalogStatusSection {
                        catalogStatusView
                    } else {
                        homeSectionView(section)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if viewModel.isLoaded {
                    AttributionView()
                }
            }
            // Lets the spinner or error fill the space that the saved sections leave free.
            .frame(minHeight: catalogStatusSection == nil ? nil : visibleHeight, alignment: .top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
    }

    /// Stands in for the TMDB sections while they load or when none of them could be loaded.
    private var catalogStatusView: some View {
        Group {
            if viewModel.isLoaded {
                TMDBCatalogUnavailableView(
                    title: String(localized: "Couldn't Load Home"),
                    failure: viewModel.catalogFailure,
                    fallbackMessage: homeLoadFailureFallbackMessage,
                    retry: { viewModel.reload() }
                )
            } else {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel("Loading")
                    .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var homeLoadFailureFallbackMessage: String {
#if os(iOS)
        String(localized: "Pull to refresh or try again.")
#else
        String(localized: "Check your connection and try again.")
#endif
    }

    @ViewBuilder
    private func homeSectionView(_ section: HomeSectionKind) -> some View {
        switch section {
        case .upNext:
            HorizontalUpNextListView(shouldReload: $reloadHome)
        case .upcomingWatchlist:
            UpcomingWatchlist(shouldReload: $reloadHome)
        case .pins:
            PinItemsList(showPopup: $showPopup, popupType: $popupType, shouldReload: $reloadHome)
        case .favoriteLists:
            HorizontalPinnedList(showPopup: $showPopup, popupType: $popupType, shouldReload: $reloadHome)
        case .featured:
            FeaturedHomeSectionView(items: viewModel.featured,
                                    title: section.title,
                                    subtitle: section.subtitle,
                                    showPopup: $showPopup,
                                    popupType: $popupType)
        case .moviesUpcoming, .moviesNowPlaying, .moviesPopular, .moviesTopRated, .tvPopular, .tvTopRated:
            if let endpoint = section.endpoint {
                let items = viewModel.sectionResults[endpoint] ?? []
                if !items.isEmpty {
                    HorizontalItemContentListView(items: items,
                                                  title: section.title,
                                                  subtitle: section.subtitle,
                                                  showPopup: $showPopup,
                                                  popupType: $popupType,
                                                  endpoint: endpoint)
                }
            }
        }
    }
    
    private func checkVersion() {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let lastSeenVersion = UserDefaults.standard.string(forKey: UserDefaults.lastSeenAppVersionKey)
        if SettingsStore.shared.displayOnboard {
            return
        } else {
            if currentVersion != lastSeenVersion {
                // showWhatsNew.toggle()
                UserDefaults.standard.set(currentVersion, forKey: UserDefaults.lastSeenAppVersionKey)
            }
        }
    }
    
#if os(iOS)
    private func checkAskForReview() {
        if launchCount < 30 {
            launchCount += 1
        } else {
            if !askedForReview {
                withAnimation { showReviewBanner = true }
            }
            askedForReview = true
        }
    }
#endif
}

#Preview {
    HomeView()
}



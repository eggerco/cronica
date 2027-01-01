//
//  CronicaApp.swift
//  Shared
//
//  Created by Alexandre Madeira on 14/01/22.
//
import SwiftUI
import BackgroundTasks
import CronicaCore
#if os(iOS)
import NotificationCenter
import CoreSpotlight
#endif

@main
struct CronicaApp: App {
    var persistence = PersistenceController.shared
    private let backgroundIdentifier = "dev.alexandremadeira.cronica.refreshContent"
    @Environment(\.scenePhase) private var scene
#if !os(watchOS) && !os(tvOS)
    private static var hasSyncedCalendarThisLaunch = false
#endif
    @State private var selectedItem: ItemContent?
    @State private var deepLinkLoadFailed = false
    @State private var deepLinkFailureMessage = String(localized: "Check your connection and try again.")
    @State private var showFeedbackForm = false
    @State private var showAbout = false
    @State private var showNewListView = false
    @ObservedObject private var settings = SettingsStore.shared
    @AppStorage("showMenuBarApp") var showMenuBar = true
#if os(iOS)
    @UIApplicationDelegateAdaptor(QuickActionAppDelegate.self) private var quickActionDelegate
    @ObservedObject private var notificationDelegate = NotificationDelegate()
    @State private var lastNotificationID = String()
#endif
    init() {
        CronicaTelemetry.shared.setup()
        SentryManager.setup()
        registerRefreshBGTask()
        if UITestingConfiguration.isUITesting {
            UserDefaults.standard.set(false, forKey: "showOnboarding")
            UserDefaults.standard.set(false, forKey: "showRemoveConfirmation")
        }
#if os(iOS)
        UNUserNotificationCenter.current().delegate = notificationDelegate
#endif
#if canImport(AppIntents) && !os(watchOS) && !os(tvOS)
        SiriShortcutRefreshBridge.refreshIfAvailable()
#endif
    }
    var body: some Scene {
        WindowGroup {
            ContentView()
#if os(macOS)
                .frame(minWidth: 1000, minHeight: 600)
#elseif os(visionOS)
                .frame(minWidth: 800)
#endif
                .environment(\.managedObjectContext, persistence.container.viewContext)
                .onOpenURL { url in
                    guard let contentID = Self.contentID(from: url) else { return }
                    Task {
                        await fetchContent(for: contentID)
                    }
                }
#if os(iOS)
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let contentID = SpotlightIndexManager.contentID(from: activity) else { return }
                    Task {
                        await fetchContent(for: contentID)
                    }
                }
#endif
                .task {
#if canImport(AppIntents) && !os(watchOS) && !os(tvOS)
                    await consumePendingSiriDeepLink()
#endif
#if os(iOS)
                    stagePendingNavigationForTabs()
                    SpotlightIndexManager.rebuildIndexIfNeeded()
#endif
                }
                .alert(
                    String(localized: "Couldn't Open Link"),
                    isPresented: $deepLinkLoadFailed
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(deepLinkFailureMessage)
                }
#if os(tvOS)
                // Sheets are small, fixed-size panels on tvOS and clip the details layout.
                .fullScreenCover(item: $selectedItem) { item in
                    NavigationStack {
                        ItemContentDetails(title: item.itemTitle,
                                           id: item.id,
                                           type: item.itemContentMedia,
                                           prefetchedContent: item,
                                           handleToolbar: true)
                        .cronicaStandardNavigationDestinations(itemContentHandleToolbar: true)
                    }
                    .background(.regularMaterial)
                    .appTheme()
                    .appTint()
                }
#else
                .sheet(item: $selectedItem) { item in
                    NavigationStack {
                        ItemContentDetails(title: item.itemTitle,
                                           id: item.id,
                                           type: item.itemContentMedia,
                                           prefetchedContent: item,
                                           handleToolbar: true)
                        .nativeSheetDismissToolbar { selectedItem = nil }
                        .cronicaStandardNavigationDestinations(itemContentHandleToolbar: true)
                    }
                    .onDisappear { selectedItem = nil }
#if os(macOS)
                    .frame(minWidth: 800, idealWidth: 800, minHeight: 600, idealHeight: 600, alignment: .center)
#else
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .appTheme()
                    .appTint()
#endif
                }
#endif
#if os(macOS)
                .sheet(isPresented: $showFeedbackForm) {
                    NavigationStack {
                        FeedbackComposerView()
                    }
                    .frame(width: 400, height: 400, alignment: .center)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                showFeedbackForm = false
                            }
                        }
                    }
                }
                .sheet(isPresented: $showAbout) {
                    NavigationStack {
                        AboutSettings()
                    }
                    .frame(width: 400, height: 400, alignment: .center)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                showAbout = false
                            }
                        }
                    }
                }
#endif
        }
#if os(visionOS)
        .windowResizability(.contentMinSize)
#endif
        .onChange(of: scene) { _, phase in
            if phase == .background {
                scheduleAppRefresh()
            }
#if !os(watchOS)
            if phase == .active {
                CloudKitSyncStatusStore.shared.startIfNeeded()
                Task { await SimklSyncService.syncIfNeededOnForeground() }
                Task { await TMDBSyncService.syncIfNeededOnForeground() }
#if os(iOS)
                WatchingSessionManagerBridge.restoreIfAvailable()
                WatchingSessionManagerBridge.endCompletedIfAvailable()
#endif
#if os(iOS) || os(macOS)
                WidgetSnapshotPublisherBridge.scheduleRefreshIfAvailable()
#endif
            }
#endif
#if !os(watchOS) && !os(tvOS)
            if phase == .active, !Self.hasSyncedCalendarThisLaunch, settings.allowCalendarSync {
                Self.hasSyncedCalendarThisLaunch = true
                Task { await CalendarManager.shared.syncAll() }
            }
#endif
#if os(iOS)
            if phase == .active {
                Task {
                    guard let id = notificationDelegate.notificationID else { return }
                    if lastNotificationID != id {
                        await fetchContent(for: id)
                    }
                    lastNotificationID = id
                }
            }
#endif
        }
#if os(macOS)
        .commands {
            CommandGroup(after: .sidebar) {
                Picker("Watchlist Style", selection: $settings.watchlistStyle) {
                    ForEach(SectionDetailsPreferredStyle.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                Picker("Section Details Style", selection: $settings.sectionStyleType) {
                    ForEach(SectionDetailsPreferredStyle.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                Picker("Horizontal List Style", selection: $settings.listsDisplayType) {
                    ForEach(ItemContentListPreferredDisplayType.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
            }
            
            CommandGroup(replacing: .help) {
                Button("Send Feedback") {
                    showFeedbackForm = true
                }
            }
            
            CommandGroup(replacing: .appInfo) {
                Button("About") {
                    showAbout.toggle()
                }
            }
        }
#endif
        
#if os(macOS)
        Settings {
            SettingsView()
        }
        
        MenuBarExtra("Up Next (Cronica)", systemImage: "popcorn", isInserted: $showMenuBar) {
            VStack {
                UpNextMenuBar()
                    .environment(\.managedObjectContext, persistence.container.viewContext)
            }
            .frame(minWidth: 360, minHeight: 300, maxHeight: 600)
        }
        .menuBarExtraStyle(.window)
#endif
    }
    
    static func contentID(from url: URL) -> String? {
        if url.scheme?.lowercased() == "cronica" {
            // Prefer URLComponents so encoding / path segments stay well-formed.
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let host = components?.host?.lowercased() ?? ""
            let path = (components?.path ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            // OAuth / account callbacks are not watchlist deep links.
            // cronica://tmdb/callback → host "tmdb", path "callback"
            // cronica://simkl/callback → host "simkl"
            if host == "tmdb" || host == "simkl"
                || path.lowercased().hasPrefix("tmdb/")
                || path.lowercased().hasPrefix("simkl/") {
                return nil
            }
            // Common form: cronica://550@0 (host holds the content id).
            if !host.isEmpty, host.contains("@") {
                return host
            }
            // Fallback: cronica:///550@0 or opaque absoluteString forms.
            if !path.isEmpty, path.contains("@") {
                return path
            }
            let raw = url.absoluteString.dropFirst("cronica://".count)
            let id = String(raw.split(separator: "?").first ?? Substring(raw))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let lower = id.lowercased()
            if lower.hasPrefix("simkl/") || lower.hasPrefix("tmdb/") {
                return nil
            }
            return id.isEmpty ? nil : id
        }

        guard url.host()?.lowercased() == "www.cronica.watch" else { return nil }
        let path = url.path()
        guard path == "/details" || path == "details" else { return nil }

        return URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "id" })?
            .value
    }

    private func fetchContent(for id: String) async {
        if selectedItem != nil { selectedItem = nil }
        guard let reference = TMDBURLParser.parseContentID(id) else {
            deepLinkLoadFailed = true
            return
        }
        do {
            let item = try await NetworkService.shared.fetchItem(id: reference.id, type: reference.type)
            self.selectedItem = item
        } catch {
            deepLinkFailureMessage = TMDBConnectionFailure.userFacingMessage(for: error)
            deepLinkLoadFailed = true
        }
    }

#if canImport(AppIntents) && !os(watchOS) && !os(tvOS)
    @MainActor
    private func consumePendingSiriDeepLink() async {
        guard let url = SiriNavigationBridge.consumePendingDeepLink(),
              let contentID = Self.contentID(from: url)
        else { return }
        await fetchContent(for: contentID)
    }
#endif

#if os(iOS)
    @MainActor
    private func stagePendingNavigationForTabs() {
        QuickActionManager.applyUITestLaunchActionIfNeeded()

        if let action = SiriNavigationBridge.peekPendingNavigation() {
            QuickActionCoordinator.shared.stage(action)
            return
        }

        if SiriNavigationBridge.consumeOpenSearchRequest() {
            QuickActionCoordinator.shared.deliver(.search)
        }
    }
#endif
    
    private func registerRefreshBGTask() {
#if os(iOS)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backgroundIdentifier, using: nil) { task in
            self.handleAppRefresh(task: task as? BGAppRefreshTask ?? nil)
        }
#elseif os(macOS)
        _ = Timer.scheduledTimer(withTimeInterval: 10 * 3600, repeats: true) { _ in
            self.handleAppRefresh()
        }
#endif
    }
    
    private func scheduleAppRefresh() {
#if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: backgroundIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 180 * 60) // Fetch no earlier than 3 hours from now
        try? BGTaskScheduler.shared.submit(request)
#endif
    }
    
#if os(iOS)
    // Fetch the latest updates from api.
    private func handleAppRefresh(task: BGAppRefreshTask?) {
        guard let task else { return }
        scheduleAppRefresh()

        let workItem = Task {
            await BackgroundManager.shared.handleWatchingContentRefresh()
            BackgroundManager.shared.lastWatchingRefresh = Date()
            await BackgroundManager.shared.handleUpcomingContentRefresh()
            BackgroundManager.shared.lastUpcomingRefresh = Date()
            await BackgroundManager.shared.handleAppRefreshMaintenance()
            BackgroundManager.shared.lastMaintenance = Date()
            guard !Task.isCancelled else { return }
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            workItem.cancel()
            task.setTaskCompleted(success: false)
        }
    }
#elseif os(macOS)
    private func handleAppRefresh() {
        Task {
            await BackgroundManager.shared.handleWatchingContentRefresh()
            BackgroundManager.shared.lastWatchingRefresh = Date()
            await BackgroundManager.shared.handleUpcomingContentRefresh()
            BackgroundManager.shared.lastUpcomingRefresh = Date()
            await BackgroundManager.shared.handleAppRefreshMaintenance()
            BackgroundManager.shared.lastMaintenance = Date()
        }
    }
#endif
}

#if os(iOS)
class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, ObservableObject {
    
    var notificationID: String?
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        
        // Get the ID of the notification from its userInfo dictionary
        notificationID = response.notification.request.content.userInfo["contentID"] as? String
        
        completionHandler()
    }
}
#endif

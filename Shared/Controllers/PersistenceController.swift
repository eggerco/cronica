//
//  PersistenceController.swift
//  Cronica
//
//  Created by Alexandre Madeira on 29/01/22.
//  swiftlint:disable trailing_whitespace

import CoreData
import CronicaCore

/// An environment singleton responsible for managing Watchlist Core Data stack, including handling saving,
/// tracking watchlists, and dealing with sample data.
struct PersistenceController {
    static let shared = PersistenceController()
    static let cloudKitContainerIdentifier = "iCloud.dev.alexandremadeira.Story"
    private static let sharedStoreDirectoryName = "Watchlist"
    private static let sharedStoreFileName = "Watchlist.sqlite"

    // MARK: Preview sample
    static var preview: PersistenceController = {
        let result = PersistenceController(inMemory: true)
        let viewContext = result.container.viewContext
        for item in ItemContent.examples {
            let newItem = WatchlistItem(context: viewContext)
            newItem.title = item.itemTitle
            newItem.id = Int64(item.id)
            newItem.image = item.cardImageMedium
            newItem.contentType = MediaType.movie.toInt
            newItem.notify = Bool.random()
        }
        do {
            try viewContext.save()
        } catch {
            fatalError("Fatal error creating preview: \(error.localizedDescription)")
        }
        return result
    }()

    let container: NSPersistentCloudKitContainer
    /// Set when the persistent store fails to load in Release (DEBUG still traps).
    static private(set) var storeLoadError: NSError?
    /// True in an extension when the app has not created the shared store yet. The extension then
    /// runs on a throwaway in-memory store and must not report anything as saved.
    static private(set) var isSharedStoreUnavailable = false

    var didFailToLoadStore: Bool { Self.storeLoadError != nil }

    init(inMemory: Bool = false) {
        container = NSPersistentCloudKitContainer(name: "Watchlist")
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        container.viewContext.automaticallyMergesChangesFromParent = true

        guard let description = container.persistentStoreDescriptions.first else {
            AppLogger.persistence.fault("Missing persistent store description for Watchlist.")
            return
        }

        // Optional attribute additions (e.g. watchedDate) use lightweight migration.
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true

        if inMemory {
            description.url = URL(fileURLWithPath: "/dev/null")
            description.cloudKitContainerOptions = nil
        } else {
            // App + Share Extension share one on-disk store via the App Group so adds
            // appear without waiting for CloudKit (and still work offline / without iCloud).
            // Watch keeps its own CloudKit-backed store and syncs through iCloud.
#if os(iOS)
            if let sharedStoreURL = Self.sharedAppGroupStoreURL() {
#if CRONICA_SHARE_EXTENSION || CRONICA_WIDGET_EXTENSION
                // Only the app can see the pre-App-Group store. If an extension created the shared
                // store first, the app would find it on next launch and skip the migration for good.
                if FileManager.default.fileExists(atPath: sharedStoreURL.path) {
                    description.url = sharedStoreURL
                } else {
                    Self.isSharedStoreUnavailable = true
                    description.url = URL(fileURLWithPath: "/dev/null")
                }
#else
                let legacyStoreURL = NSPersistentContainer
                    .defaultDirectoryURL()
                    .appendingPathComponent(Self.sharedStoreFileName)
                description.url = Self.resolveStoreURL(sharedStoreURL: sharedStoreURL,
                                                       legacyStoreURL: legacyStoreURL)
#endif
            }
#endif

            // Must be configured before loadPersistentStores.
            description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)

#if CRONICA_SHARE_EXTENSION
            // Share Extension writes only to the App Group SQLite. The main app owns CloudKit sync
            // so two processes never export the same store concurrently.
            description.cloudKitContainerOptions = nil
#elseif CRONICA_WIDGET_EXTENSION
            description.cloudKitContainerOptions = nil
#else
            // Always attach CloudKit options for the main app / Watch.
            // Gating on `ubiquityIdentityToken` at launch was a real sync bug: the token is often
            // briefly nil on cold start even when the user is signed into iCloud, which left the
            // store local-only for the whole process. With options attached, mirroring stays
            // inactive until an account is available and starts automatically when it is.
            // Skip under XCTest: CI runs with CODE_SIGNING_ALLOWED=NO (no iCloud entitlement),
            // and CloudKit setup can trap the test host before XCTest connects.
            if Self.isRunningUnderXCTest {
                description.cloudKitContainerOptions = nil
            } else {
                description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
                    containerIdentifier: Self.cloudKitContainerIdentifier
                )
                if !Self.isICloudAccountAvailable() {
                    AppLogger.persistence.info(
                        "iCloud account not ready at launch; CloudKit mirroring will start when available."
                    )
                }
            }
#endif
        }

        // CloudKit schema is managed in CloudKit Console (not in-app). After Core Data
        // model changes, add matching fields on CD_* record types in Development, then
        // Deploy Schema Changes → Production. Attribute names must match what
        // NSPersistentCloudKitContainer expects (typically CD_ prefixes).
        // Model v5 (Date Added + manual list order) still needs Production deploy of:
        //   CD_WatchlistItem: CD_dateAdded (Date/Time), CD_manualOrder (Int64)
        //   CD_CustomList:    CD_itemOrder (String)
        // Container: iCloud.dev.alexandremadeira.Story
        container.loadPersistentStores { _, error in
            if let error = error as NSError? {
#if DEBUG
                fatalError("Unresolved error \(error), \(error.userInfo)")
#else
                PersistenceController.storeLoadError = error
                AppLogger.persistence.fault("Unresolved error loading persistent store: \(error), \(error.userInfo)")
#if !os(watchOS) && !CRONICA_SHARE_EXTENSION && !CRONICA_WIDGET_EXTENSION
                SentryManager.capture(error, context: ["source": "PersistenceController.loadPersistentStores"])
#endif
#endif
            }
        }

#if os(iOS) && !CRONICA_SHARE_EXTENSION && !CRONICA_WIDGET_EXTENSION
        if !inMemory {
            PersistentHistoryMerger.startObserving(container: container)
        }
#endif
    }

    func save() {
        if container.viewContext.hasChanges {
            do {
                try container.viewContext.save()
#if !CRONICA_SHARE_EXTENSION
                WidgetSnapshotPublisherBridge.scheduleRefreshIfAvailable()
#endif
            } catch {
                AppLogger.persistence.error("Failed to save Core Data context: \(error.localizedDescription)")
#if !os(watchOS) && !CRONICA_SHARE_EXTENSION
                SentryManager.capture(error, context: ["source": "PersistenceController.save"])
#endif
            }
        }
    }

#if !CRONICA_SHARE_EXTENSION
    /// Deletes all watchlist items and custom lists via per-object deletes so CloudKit
    /// receives proper tombstones (unlike `NSBatchDeleteRequest`, which often skips sync).
    func deleteAllUserContent() throws {
        let context = container.viewContext

        let lists = try context.fetch(CustomList.fetchRequest())
        for list in lists {
            context.delete(list)
        }

        let items = try context.fetch(WatchlistItem.fetchRequest())
        for item in items {
            context.delete(item)
        }

        if context.hasChanges {
            try context.save()
        }
    }

    /// Restores a JSON backup, updating existing rows matched by `contentID` instead of duplicating.
    @discardableResult
    func importWatchlistBackup(from data: Data) throws -> (inserted: Int, updated: Int) {
        let backups = try JSONDecoder().decode([WatchlistItemBackup].self, from: data)
        var inserted = 0
        var updated = 0

        for backup in backups where !backup.contentID.isEmpty {
            if let existing = fetch(for: backup.contentID) {
                existing.apply(backup)
                updated += 1
            } else {
                let item = WatchlistItem(context: container.viewContext)
                item.apply(backup)
                inserted += 1
            }
        }

        save()
        return (inserted, updated)
    }

    /// Snapshot of watchlist rows for backup. Always runs on the main-queue view context.
    @MainActor
    func makeWatchlistBackupSnapshot() throws -> [WatchlistItemBackup] {
        let items = try container.viewContext.fetch(WatchlistItem.fetchRequest())
        return items.map(WatchlistItemBackup.init(item:))
    }

    /// Encodes an already-mapped backup snapshot (safe to call off the main actor).
    nonisolated static func encodeWatchlistBackup(_ backups: [WatchlistItemBackup]) throws -> Data {
        try JSONEncoder().encode(backups)
    }

    /// Synchronous helper for tests and callers that already own the main actor.
    @MainActor
    func exportWatchlistBackup() throws -> Data {
        try Self.encodeWatchlistBackup(try makeWatchlistBackupSnapshot())
    }

    /// Fetch/map on the main actor, then encode on a background worker.
    @MainActor
    func exportWatchlistBackupAsync() async throws -> Data {
        let backups = try makeWatchlistBackupSnapshot()
        return try await Task.detached(priority: .userInitiated) {
            try Self.encodeWatchlistBackup(backups)
        }.value
    }
#endif

    private static func isICloudAccountAvailable() -> Bool {
        // Synchronous signal for whether an iCloud account is signed in on this device/simulator.
        FileManager.default.ubiquityIdentityToken != nil
    }

    /// True when this process is hosting XCTest (unit / UI test runner).
    private static var isRunningUnderXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

#if os(iOS)
    private static func sharedAppGroupStoreURL() -> URL? {
        guard let containerURL = WidgetAppGroup.containerURL else { return nil }
        let directory = containerURL
            .appendingPathComponent(sharedStoreDirectoryName, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(sharedStoreFileName)
    }

    /// Picks the store to open, copying a pre-App-Group library into the shared container first.
    ///
    /// When the copy fails this returns the legacy URL, so the library stays visible and the
    /// migration is retried on the next launch instead of an empty shared store taking its place.
    static func resolveStoreURL(sharedStoreURL: URL, legacyStoreURL: URL) -> URL {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: sharedStoreURL.path) { return sharedStoreURL }
        guard fileManager.fileExists(atPath: legacyStoreURL.path) else { return sharedStoreURL }

        do {
            try copySQLiteStore(from: legacyStoreURL, to: sharedStoreURL)
            AppLogger.persistence.info("Migrated watchlist store into App Group container.")
            return sharedStoreURL
        } catch {
            AppLogger.persistence.error(
                "Failed to migrate watchlist store to App Group: \(error.localizedDescription)"
            )
#if !CRONICA_SHARE_EXTENSION && !CRONICA_WIDGET_EXTENSION
            SentryManager.capture(error, context: ["source": "PersistenceController.resolveStoreURL"])
#endif
            return legacyStoreURL
        }
    }

    /// Copies a SQLite store and its sidecars so that the destination either holds all of it or
    /// nothing: everything is staged next to the destination, then moved with the main file last.
    static func copySQLiteStore(from source: URL, to destination: URL) throws {
        let fileManager = FileManager.default
        let sidecarSuffixes = ["-wal", "-shm"]
        let staging = destination
            .deletingLastPathComponent()
            .appendingPathComponent(".migration-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        func staged(_ suffix: String) -> URL {
            URL(fileURLWithPath: staging.appendingPathComponent(destination.lastPathComponent).path + suffix)
        }
        func final(_ suffix: String) -> URL {
            URL(fileURLWithPath: destination.path + suffix)
        }

        try fileManager.copyItem(at: source, to: staged(""))
        for suffix in sidecarSuffixes {
            let sourceSidecar = URL(fileURLWithPath: source.path + suffix)
            if fileManager.fileExists(atPath: sourceSidecar.path) {
                try fileManager.copyItem(at: sourceSidecar, to: staged(suffix))
            }
        }

        // A sidecar left by an interrupted attempt would be replayed into the new store.
        for suffix in sidecarSuffixes where fileManager.fileExists(atPath: final(suffix).path) {
            try fileManager.removeItem(at: final(suffix))
        }

        var moved: [URL] = []
        do {
            for suffix in sidecarSuffixes + [""] where fileManager.fileExists(atPath: staged(suffix).path) {
                try fileManager.moveItem(at: staged(suffix), to: final(suffix))
                moved.append(final(suffix))
            }
        } catch {
            for url in moved { try? fileManager.removeItem(at: url) }
            throw error
        }
    }
#endif
}

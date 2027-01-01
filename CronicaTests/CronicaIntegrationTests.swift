import XCTest
@testable import Cronica

final class CronicaIntegrationTests: XCTestCase {
    func testPersistenceRoundTripForWatchedState() {
        let persistence = PersistenceController(inMemory: true)
        guard let sample = ItemContent.examples.first else {
            XCTFail("Missing preview content")
            return
        }
        persistence.save(sample)
        guard let saved = persistence.fetch(for: sample.itemContentID) else {
            XCTFail("Saved item not found")
            return
        }
        persistence.updateWatched(for: saved)
        XCTAssertTrue(persistence.isMarkedAsWatched(id: sample.itemContentID))
    }

    func testNetworkServiceInvalidItemID() async {
        do {
            _ = try await NetworkService.shared.fetchItem(id: 0, type: .movie)
            XCTFail("Expected content removed error")
        } catch let error as NetworkError {
            XCTAssertEqual(error.localizedName, NetworkError.contentRemoved.localizedName)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

#if os(iOS)
    // MARK: - App Group store migration

    private func makeStoreDirectories() throws -> (legacy: URL, shared: URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("store-migration-\(UUID().uuidString)", isDirectory: true)
        let legacyDirectory = root.appendingPathComponent("legacy", isDirectory: true)
        let sharedDirectory = root.appendingPathComponent("shared", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sharedDirectory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return (legacyDirectory.appendingPathComponent("Watchlist.sqlite"),
                sharedDirectory.appendingPathComponent("Watchlist.sqlite"))
    }

    private func write(_ text: String, to url: URL, suffix: String = "") throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: url.path + suffix))
    }

    private func read(_ url: URL, suffix: String = "") -> String? {
        (try? Data(contentsOf: URL(fileURLWithPath: url.path + suffix))).map { String(decoding: $0, as: UTF8.self) }
    }

    func testStoreMigrationCopiesStoreWithSidecars() throws {
        let urls = try makeStoreDirectories()
        try write("main", to: urls.legacy)
        try write("wal", to: urls.legacy, suffix: "-wal")
        try write("shm", to: urls.legacy, suffix: "-shm")

        let resolved = PersistenceController.resolveStoreURL(sharedStoreURL: urls.shared, legacyStoreURL: urls.legacy)

        XCTAssertEqual(resolved, urls.shared)
        XCTAssertEqual(read(urls.shared), "main")
        XCTAssertEqual(read(urls.shared, suffix: "-wal"), "wal")
        XCTAssertEqual(read(urls.shared, suffix: "-shm"), "shm")
        XCTAssertEqual(read(urls.legacy), "main", "The legacy store is copied, not moved.")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: urls.shared.deletingLastPathComponent().path)
        XCTAssertEqual(Set(leftovers), ["Watchlist.sqlite", "Watchlist.sqlite-wal", "Watchlist.sqlite-shm"])
    }

    func testStoreMigrationDropsSidecarsLeftByAnInterruptedAttempt() throws {
        let urls = try makeStoreDirectories()
        try write("main", to: urls.legacy)
        try write("stale", to: urls.shared, suffix: "-wal")

        let resolved = PersistenceController.resolveStoreURL(sharedStoreURL: urls.shared, legacyStoreURL: urls.legacy)

        XCTAssertEqual(resolved, urls.shared)
        XCTAssertEqual(read(urls.shared), "main")
        XCTAssertNil(read(urls.shared, suffix: "-wal"))
    }

    func testStoreMigrationLeavesAnExistingSharedStoreAlone() throws {
        let urls = try makeStoreDirectories()
        try write("legacy", to: urls.legacy)
        try write("shared", to: urls.shared)

        let resolved = PersistenceController.resolveStoreURL(sharedStoreURL: urls.shared, legacyStoreURL: urls.legacy)

        XCTAssertEqual(resolved, urls.shared)
        XCTAssertEqual(read(urls.shared), "shared")
    }

    func testStoreMigrationKeepsLegacyStoreWhenTheCopyFails() throws {
        let urls = try makeStoreDirectories()
        try write("main", to: urls.legacy)
        // A missing destination directory makes staging fail before anything is written.
        try FileManager.default.removeItem(at: urls.shared.deletingLastPathComponent())
        try write("not a directory", to: urls.shared.deletingLastPathComponent())

        let resolved = PersistenceController.resolveStoreURL(sharedStoreURL: urls.shared, legacyStoreURL: urls.legacy)

        XCTAssertEqual(resolved, urls.legacy)
        XCTAssertEqual(read(urls.legacy), "main")
    }

    func testFreshInstallUsesSharedStore() throws {
        let urls = try makeStoreDirectories()
        XCTAssertEqual(
            PersistenceController.resolveStoreURL(sharedStoreURL: urls.shared, legacyStoreURL: urls.legacy),
            urls.shared
        )
    }
#endif
}

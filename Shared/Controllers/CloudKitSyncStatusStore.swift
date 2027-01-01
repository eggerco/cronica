//
//  CloudKitSyncStatusStore.swift
//  Cronica
//

import CloudKit
import Combine
import CoreData
import Foundation

/// A failed sync that will not fix itself the way a dropped connection does.
enum CloudKitSyncIssue: Equatable {
    case storageFull
    case rejected(CKError.Code?)

    /// Returns nil for errors that Core Data retries on its own, such as being offline.
    init?(_ error: Error) {
        guard let ckError = Self.underlyingCKError(in: error as NSError) else {
            let error = error as NSError
            // Core Data reports a postponed or cancelled sync, or a missing account, in this range.
            if error.domain == NSCocoaErrorDomain, (134_400...134_421).contains(error.code) { return nil }
            self = .rejected(nil)
            return
        }
        switch ckError.code {
        case .quotaExceeded:
            self = .storageFull
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy,
                .operationCancelled, .notAuthenticated, .accountTemporarilyUnavailable, .changeTokenExpired,
                .serverRecordChanged, .limitExceeded, .zoneNotFound, .userDeletedZone:
            return nil
        default:
            self = .rejected(ckError.code)
        }
    }

    /// Finds the error that caused the failure. CloudKit wraps it in a partial failure, next to a
    /// `batchRequestFailed` for every other record that was sent along with it.
    private static func underlyingCKError(in error: NSError) -> CKError? {
        if let ckError = error as? CKError {
            guard ckError.code == .partialFailure else { return ckError }
            let causes = (ckError.partialErrorsByItemID ?? [:]).values
                .compactMap { underlyingCKError(in: $0 as NSError) }
                .filter { $0.code != .batchRequestFailed }
            return causes.first { CloudKitSyncIssue($0) != nil } ?? causes.first ?? ckError
        }
        guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else { return nil }
        return underlyingCKError(in: underlying)
    }

    /// The record types and fields an error mentions. These are names from our own schema, so they
    /// are safe to report, unlike the rest of the error, which can identify the person's records.
    static func schemaNames(in error: Error) -> [String] {
        let description = String(describing: error as NSError)
        let names = description.matches(of: #/CD_[A-Za-z]+/#).map { String($0.output) }
        return Set(names).sorted()
    }
}

/// Observes CloudKit account + mirroring events for Privacy & Data status.
@MainActor
final class CloudKitSyncStatusStore: ObservableObject {
    static let shared = CloudKitSyncStatusStore()

    @Published private(set) var statusTitle: String = String(localized: "Checking…")
    @Published private(set) var statusDetail: String = ""
    @Published private(set) var lastSuccessfulSync: Date?
    @Published private(set) var isAccountAvailable = false
    @Published private(set) var isMirroringEnabled = false

    private let lastSyncKey = "cloudKit.lastSuccessfulSync"
    private var eventObserver: NSObjectProtocol?
    private var accountObserver: NSObjectProtocol?
    private var didStart = false
    private var importIssue: CloudKitSyncIssue?
    private var exportIssue: CloudKitSyncIssue?
    private var reportedFailures = Set<String>()

    private init() {
        lastSuccessfulSync = UserDefaults.standard.object(forKey: lastSyncKey) as? Date
    }

    func startIfNeeded() {
        // Avoid CKContainer calls under XCTest (unsigned CI hosts lack iCloud entitlements).
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        guard !didStart else {
            Task { await refreshAccountStatus() }
            return
        }
        didStart = true

        eventObserver = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event
            else { return }
            Task { @MainActor in
                self?.handle(event)
            }
        }

        accountObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.CKAccountChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshAccountStatus()
            }
        }

        Task { await refreshAccountStatus() }
    }

    func refreshAccountStatus() async {
#if CRONICA_SHARE_EXTENSION || CRONICA_WIDGET_EXTENSION
        isMirroringEnabled = false
        isAccountAvailable = false
        statusTitle = String(localized: "Unavailable")
        statusDetail = String(localized: "iCloud sync runs in the main Cronica app.")
        return
#else
        isMirroringEnabled = PersistenceController.shared.container
            .persistentStoreDescriptions
            .contains { $0.cloudKitContainerOptions != nil }

        let container = CKContainer(identifier: PersistenceController.cloudKitContainerIdentifier)
        let status: CKAccountStatus
        do {
            status = try await container.accountStatus()
        } catch {
            isAccountAvailable = false
            statusTitle = String(localized: "Couldn't Check iCloud")
            statusDetail = error.localizedDescription
            return
        }

        switch status {
        case .available:
            isAccountAvailable = true
            statusTitle = String(localized: "iCloud Sync On")
            if let issueDetail {
                statusTitle = String(localized: "iCloud Sync Problem")
                statusDetail = issueDetail
            } else if let lastSuccessfulSync {
                statusDetail = String(
                    format: String(localized: "Last activity %@"),
                    lastSuccessfulSync.formatted(date: .abbreviated, time: .shortened)
                )
            } else {
                statusDetail = String(localized: "Waiting for the first sync with your other Apple devices. Keep Cronica open on Wi‑Fi for a few minutes.")
            }
        case .noAccount:
            isAccountAvailable = false
            statusTitle = String(localized: "Signed Out of iCloud")
            statusDetail = String(localized: "Sign in with the same Apple ID on each device, then open Cronica again.")
        case .restricted:
            isAccountAvailable = false
            statusTitle = String(localized: "iCloud Restricted")
            statusDetail = String(localized: "iCloud is restricted on this device, so Cronica can't sync.")
        case .couldNotDetermine:
            isAccountAvailable = FileManager.default.ubiquityIdentityToken != nil
            statusTitle = String(localized: "Checking iCloud…")
            statusDetail = String(localized: "Apple hasn't confirmed the iCloud account yet. Try again in a moment.")
        case .temporarilyUnavailable:
            isAccountAvailable = false
            statusTitle = String(localized: "iCloud Temporarily Unavailable")
            statusDetail = String(localized: "Try again when your network or Apple Account is available.")
        @unknown default:
            isAccountAvailable = false
            statusTitle = String(localized: "iCloud Status Unknown")
            statusDetail = String(localized: "Open Settings → Apple Account → iCloud and make sure Cronica is enabled.")
        }

        if isAccountAvailable && !isMirroringEnabled {
            statusTitle = String(localized: "iCloud Sync Unavailable")
            statusDetail = String(localized: "Restart Cronica to attach iCloud sync on this device.")
        }
#endif
    }

    /// Explains the current failure. Uploads come first: the person's own changes are at stake.
    private var issueDetail: String? {
        if exportIssue == .storageFull || importIssue == .storageFull {
            return String(localized: "Your iCloud storage is full, so new changes can't sync. Free up space in Settings → Apple Account → iCloud.")
        }
        if exportIssue != nil {
            return String(localized: "iCloud didn't accept your latest changes, so your other devices may not have them. Cronica will try again automatically.")
        }
        if importIssue != nil {
            return String(localized: "Cronica couldn't get the latest changes from your other devices. It will try again automatically.")
        }
        return nil
    }

    private func handle(_ event: NSPersistentCloudKitContainer.Event) {
        // Events are posted when they start, too.
        guard let endDate = event.endDate else { return }

        if let error = event.error {
            let issue = CloudKitSyncIssue(error)
            AppLogger.persistence.error(
                "CloudKit \(Self.name(of: event.type)) failed: \(error.localizedDescription)"
            )
            if let issue {
                setIssue(issue, for: event.type)
                report(error, issue: issue, type: event.type)
            }
        } else {
            setIssue(nil, for: event.type)
            if event.type != .setup {
                lastSuccessfulSync = endDate
                UserDefaults.standard.set(endDate, forKey: lastSyncKey)
            }
        }
        Task { await refreshAccountStatus() }
    }

    /// A working download says nothing about uploads, so each direction only clears its own issue.
    private func setIssue(_ issue: CloudKitSyncIssue?, for type: NSPersistentCloudKitContainer.EventType) {
        switch type {
        case .import: importIssue = issue
        case .export: exportIssue = issue
        // Nothing can be downloaded until setup works, so the next good download clears this.
        case .setup: if let issue { importIssue = issue }
        @unknown default: break
        }
    }

    /// Reports each kind of failure once per launch. A full iCloud account is not ours to fix.
    private func report(_ error: Error, issue: CloudKitSyncIssue, type: NSPersistentCloudKitContainer.EventType) {
        guard case .rejected(let code) = issue else { return }
        let operation = Self.name(of: type)
        let error = error as NSError
        let errorCode = code?.rawValue ?? error.code
        guard reportedFailures.insert("\(operation)-\(errorCode)").inserted else { return }
        // Rebuilt without its userInfo, which can identify the person's records.
        SentryManager.capture(
            NSError(domain: code == nil ? error.domain : CKError.errorDomain, code: errorCode),
            context: [
                "source": "CloudKitSyncStatusStore",
                "operation": operation,
                "schemaNames": CloudKitSyncIssue.schemaNames(in: error).joined(separator: ", ")
            ]
        )
    }

    private static func name(of type: NSPersistentCloudKitContainer.EventType) -> String {
        switch type {
        case .setup: "setup"
        case .import: "import"
        case .export: "export"
        @unknown default: "unknown"
        }
    }
}

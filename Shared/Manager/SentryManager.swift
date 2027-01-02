//
//  SentryManager.swift
//  Cronica
//

import Foundation
import Sentry

enum SentryManager {
    private static let filtered = "[Filtered]"

    /// The only query values that may leave the device. Everything else is filtered, because it can
    /// be a key, a token, a search term, or tell which titles someone looks at.
    private static let harmlessQueryKeys: Set<String> = [
        "append_to_response",
        "include_adult",
        "include_video",
        "language",
        "page",
        "region",
        "sort_by",
        "watch_region"
    ]

    static func setup() {
#if DEBUG
        return
#else
        guard let dsn = Key.sentryDSN, !dsn.isEmpty else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            options.enableAutoSessionTracking = true
            options.enableCaptureFailedRequests = true
            options.tracesSampleRate = 0.2
            options.environment = Bundle.main.bundleIdentifier ?? "production"
            options.releaseName = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            options.beforeSend = { event in
                scrub(event: event)
                return event
            }
            options.beforeBreadcrumb = { breadcrumb in
                scrub(breadcrumb: breadcrumb)
                return breadcrumb
            }
            options.beforeSendSpan = { span in
                scrub(span: span)
                return span
            }
        }
#endif
    }

    static func capture(_ error: Error, context: [String: String] = [:]) {
#if !DEBUG
        guard Key.sentryDSN != nil else { return }
        SentrySDK.capture(error: error) { scope in
            for (key, value) in context {
                scope.setExtra(value: redactedContextValue(value, for: key), key: key)
            }
        }
#endif
    }

    static func captureMessage(_ message: String, level: SentryLevel = .warning) {
#if !DEBUG
        guard Key.sentryDSN != nil else { return }
        SentrySDK.capture(message: message) { scope in
            scope.setLevel(level)
        }
#endif
    }

    // MARK: - Scrubbing helpers (callable from tests)

    /// Filters every value in a raw query string that isn't known to be harmless.
    static func redactedQueryString(_ query: String?) -> String? {
        guard let query, !query.isEmpty else { return query }
        return query.split(separator: "&", omittingEmptySubsequences: false).map { pair -> String in
            let name = pair.prefix { $0 != "=" }
            if harmlessQueryKeys.contains(name.lowercased()) { return String(pair) }
            return "\(name)=\(filtered)"
        }.joined(separator: "&")
    }

    /// Keeps the host and the fixed words of the path. Filters IDs, file names and query values, and
    /// drops the fragment. Only the scheme is left of other links, such as `cronica://550@0`.
    static func redactedURLString(_ urlString: String?) -> String? {
        guard let urlString, let schemeEnd = urlString.range(of: "://")?.upperBound else { return urlString }
        guard urlString.lowercased().hasPrefix("http") else { return "\(urlString[..<schemeEnd])\(filtered)" }
        let withoutFragment = urlString[schemeEnd...].prefix { $0 != "#" }
        let location = withoutFragment.prefix { $0 != "?" }
        let segments = location.split(separator: "/", omittingEmptySubsequences: false)
        let path = segments.enumerated().map { index, segment -> String in
            let isHost = index == 0
            let isAPIVersion = index == 1 && segment.count == 1
            return isHost || isAPIVersion || isFixedWord(segment) ? String(segment) : filtered
        }.joined(separator: "/")
        let redacted = urlString[..<schemeEnd] + path
        guard location.endIndex < withoutFragment.endIndex else { return String(redacted) }
        let query = String(withoutFragment[withoutFragment.index(after: location.endIndex)...])
        return "\(redacted)?\(redactedQueryString(query) ?? "")"
    }

    /// Redacts every URL inside a longer text, such as an error description.
    static func redactedText(_ text: String) -> String {
        guard text.contains("://") else { return text }
        var result = text
        for match in text.matches(of: /[A-Za-z][A-Za-z0-9+.-]*:\/\/[^\s"'<>,;)}]+/).reversed() {
            result.replaceSubrange(match.range, with: redactedURLString(String(match.output)) ?? filtered)
        }
        return result
    }

    /// Filters manual Sentry extras that may include content IDs or tokens.
    static func redactedContextValue(_ value: String, for key: String) -> String {
        let lowered = key.lowercased()
        if lowered.contains("contentid")
            || lowered.contains("content_id")
            || lowered == "id"
            || ["session_id", "api_key", "access_token", "client_secret"].contains(lowered) {
            return filtered
        }
        return redactedText(value)
    }

    /// Cleans the details Sentry records by itself with requests, screens and errors.
    static func redactedData(_ data: [String: Any]) -> [String: Any] {
        var result = [String: Any]()
        for (key, value) in data {
            switch key {
            case "title", "http.fragment":
                // Screen titles are the names of movies, shows, people and lists.
                continue
            case "http.query":
                result[key] = redactedQueryString(value as? String)
            default:
                result[key] = redactedValue(value)
            }
        }
        return result
    }

    private static func redactedValue(_ value: Any) -> Any {
        switch value {
        case let text as String: redactedText(text)
        case let url as URL: redactedText(url.absoluteString)
        case let data as [String: Any]: redactedData(data)
        case let values as [Any]: values.map(redactedValue)
        default: value
        }
    }

    /// Words of an API path like `movie` or `watch_providers`, unlike IDs and file names.
    private static func isFixedWord(_ segment: Substring) -> Bool {
        segment.count <= 24 && segment.allSatisfy { ("a"..."z").contains($0) || $0 == "_" || $0 == "-" }
    }

#if !DEBUG
    private static func scrub(event: Event) {
        if let request = event.request {
            request.url = redactedURLString(request.url)
            request.queryString = redactedQueryString(request.queryString)
            request.fragment = nil
            request.cookies = nil
            request.headers = nil
        }
        if let message = event.message {
            event.message = SentryMessage(formatted: redactedText(message.formatted))
        }
        event.exceptions?.forEach { $0.value = $0.value.map(redactedText) }
        event.extra = event.extra.map(redactedData)
        // A failed save lists the affected objects here, with their titles and notes.
        event.context?["user info"] = nil
        event.context = event.context?.mapValues(redactedData)
        event.breadcrumbs?.forEach(scrub(breadcrumb:))
    }

    private static func scrub(breadcrumb: Breadcrumb) {
        breadcrumb.message = breadcrumb.message.map(redactedText)
        guard let data = breadcrumb.data else { return }
        let redacted = redactedData(data)
        data.keys.forEach { breadcrumb.setData(value: redacted[$0], key: $0) }
    }

    private static func scrub(span: any Span) {
        span.spanDescription = span.spanDescription.map(redactedText)
        let data = span.data
        data.keys.forEach { span.removeData(key: $0) }
        redactedData(data).forEach { span.setData(value: $0.value, key: $0.key) }
    }
#endif
}

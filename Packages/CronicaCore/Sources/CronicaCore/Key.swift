//
//  Key.swift
//  Cronica
//

import Foundation

/// API keys loaded from build settings (Secrets.xcconfig) or CI environment variables.
public struct Key {
    private static func configurationValue(for key: String) -> String {
        if let env = ProcessInfo.processInfo.environment[key], !env.isEmpty {
            return env
        }
        if let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
           !value.isEmpty,
           !value.hasPrefix("$(") {
            return value
        }
        return ""
    }

    public static let tmdbApi = configurationValue(for: "TMDB_API_KEY")
    public static let sentryDSN: String? = validatedSentryDSN(configurationValue(for: "SENTRY_DSN"))

    /// Returns the DSN only when it is a complete URL.
    ///
    /// An unescaped `//` in an xcconfig value starts a comment, which cuts a DSN down to `https:`.
    /// Treating that as "not configured" keeps the SDK from starting with a DSN it can't use.
    static func validatedSentryDSN(_ raw: String) -> String? {
        guard let components = URLComponents(string: raw),
              components.scheme == "https" || components.scheme == "http",
              let host = components.host, !host.isEmpty,
              let user = components.user, !user.isEmpty else {
            return nil
        }
        return raw
    }
    public static let simklClientID = configurationValue(for: "SIMKL_CLIENT_ID")

    public static var isConfigured: Bool {
        !tmdbApi.isEmpty
    }

    public static var isSimklConfigured: Bool {
        !simklClientID.isEmpty && !simklClientID.hasPrefix("YOUR_")
    }
}

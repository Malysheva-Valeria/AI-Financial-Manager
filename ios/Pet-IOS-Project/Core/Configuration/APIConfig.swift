// API configuration.

import Foundation

struct APIConfig {
    /// Base URL from Info.plist `APIBaseURL`, set by the xcconfig.
    static let baseURL: String = {
        let configured = configuredValue
        #if DEBUG
        // Debug-only override (simctl launch with SIMCTL_CHILD_API_BASE_URL=..., or Edit Scheme →
        // Run → Environment), e.g. to route the app through a local proxy during manual testing.
        if let override = ProcessInfo.processInfo.environment["API_BASE_URL"], !override.isEmpty {
            return override
        }
        return configured.isEmpty ? debugFallback : configured
        #else
        // Release requires a valid HTTPS URL; otherwise show a configuration error.
        guard let error = releaseConfigurationError(configured) else { return configured }
        NSLog("APIConfig: %@. Set API_BASE_URL in Configuration/Production.xcconfig.", error)
        return "https://api-base-url-not-configured.invalid"
        #endif
    }()

    /// Why this build cannot talk to the API (Release with a missing or non-https API_BASE_URL),
    /// shown instead of the app. Always nil in Debug.
    static let configurationError: String? = {
        #if DEBUG
        return nil
        #else
        return releaseConfigurationError(configuredValue)
        #endif
    }()

    /// `APIBaseURL` from Info.plist (= `$(API_BASE_URL)` of the build configuration), trimmed.
    private static var configuredValue: String {
        (Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Debug builds without a configured value (e.g. an xcconfig not wired up) talk to a local backend.
    static let debugFallback = "http://localhost:8000/api/v1"

    /// Why a Release base URL is unusable, or nil if it is fine (https with a host).
    static func releaseConfigurationError(_ value: String) -> String? {
        if value.isEmpty || value.contains("$(") {
            return "API_BASE_URL is not set"
        }
        guard let url = URL(string: value), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else {
            return "API_BASE_URL must be an https:// URL, got \"\(value)\""
        }
        return nil
    }
    
    /// API timeout
    static let timeout: TimeInterval = 30.0
    
    /// API version
    static let version: String = "1.0"
}

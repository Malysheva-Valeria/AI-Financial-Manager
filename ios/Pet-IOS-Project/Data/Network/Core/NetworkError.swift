//
//  NetworkError.swift
//  Pet-IOS-Project
//
//  Network Error Types
//

import Foundation

// LocalizedError (not a plain `localizedDescription` property) so the message survives being
// caught as `any Error`; otherwise callers saw "The operation couldn't be completed. (NetworkError error 2.)".
enum NetworkError: LocalizedError {
    case invalidURL
    case noData
    case decodingError(Error)
    case encodingError(Error)
    case httpError(Int, String?)  // status code + message
    case unauthorized
    case serverError
    case networkFailure(Error)
    /// The device has no connection (airplane mode, Wi-Fi off, server host unreachable).
    case offline
    /// The server did not answer within `APIConfig.timeout`.
    case timeout
    /// 429 from the API rate limiter; `retryAfter` comes from the Retry-After header (seconds).
    case rateLimited(retryAfter: Int?)
    case unknown

    /// Maps a URLSession failure to the case the UI can explain.
    static func from(transportError error: Error) -> NetworkError {
        guard let urlError = error as? URLError else { return .networkFailure(error) }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .internationalRoamingOff:
            return .offline
        case .timedOut:
            return .timeout
        default:
            return .networkFailure(error)
        }
    }

    /// Worth retrying a read automatically (transient: connectivity, timeout, 5xx).
    var isTransient: Bool {
        switch self {
        case .offline, .timeout, .serverError: return true
        case .httpError(let code, _): return code >= 500
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidURL, .encodingError, .unknown, .noData:
            return "Something went wrong. Please try again.".localized
        case .decodingError:
            return "Unexpected response from the server. Please try again.".localized
        case .httpError(let code, let message):
            if code >= 500 { return "Server error. Please try again later".localized }
            // 4xx messages are written for the user by the API (validation, business rules).
            return message ?? "Something went wrong. Please try again.".localized
        case .unauthorized:
            return "Your session has expired. Please log in again.".localized
        case .serverError:
            return "Server error. Please try again later".localized
        case .networkFailure:
            return "Network error. Check your connection and try again.".localized
        case .offline:
            return "No internet connection. Check your network and try again.".localized
        case .timeout:
            return "The server is taking too long to respond. Please try again.".localized
        case .rateLimited(let seconds):
            if let seconds {
                return String(format: "Too many requests. Try again in %d s.".localized, seconds)
            }
            return "Too many requests. Please wait a moment and try again.".localized
        }
    }
}

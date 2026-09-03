//
//  NetworkError.swift
//  Pet-IOS-Project
//
//  Network Error Types
//

import Foundation

enum NetworkError: Error {
    case invalidURL
    case noData
    case decodingError(Error)
    case encodingError(Error)
    case httpError(Int, String?)  // status code + message
    case unauthorized
    case serverError
    case networkFailure(Error)
    case unknown
    
    var localizedDescription: String {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .noData:
            return "No data received"
        case .decodingError(let error):
            return "Decoding failed: \(error.localizedDescription)"
        case .encodingError(let error):
            return "Encoding failed: \(error.localizedDescription)"
        case .httpError(let code, let message):
            return "HTTP \(code): \(message ?? "Unknown error")"
        case .unauthorized:
            return "Unauthorized. Please login again"
        case .serverError:
            return "Server error. Please try again later"
        case .networkFailure(let error):
            return "Network failure: \(error.localizedDescription)"
        case .unknown:
            return "Unknown error occurred"
        }
    }
}

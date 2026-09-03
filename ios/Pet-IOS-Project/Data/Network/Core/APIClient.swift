//
//  APIClient.swift
//  Pet-IOS-Project
//
//  Generic API Client for FastAPI backend
//

import Foundation

class APIClient {
    static let shared = APIClient()
    
    private let baseURL = APIConfig.baseURL
    private let session: URLSession
    private var accessToken: String?
    
    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIConfig.timeout
        self.session = URLSession(configuration: config)
    }
    
    // MARK: - Token Management
    
    func setAccessToken(_ token: String) {
        self.accessToken = token
    }
    
    func clearAccessToken() {
        self.accessToken = nil
    }
    
    // MARK: - Generic Request
    
    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod = .get,
        body: Encodable? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        // Build URL
        guard let url = URL(string: baseURL + endpoint) else {
            throw NetworkError.invalidURL
        }
        
        // Create request
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Add auth header if needed
        if requiresAuth, let token = accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        
        // Encode body if present
        if let body = body {
            do {
                request.httpBody = try JSONEncoder().encode(body)
            } catch {
                throw NetworkError.encodingError(error)
            }
        }
        
        // Perform request
        do {
            let (data, response) = try await session.data(for: request)
            
            // Check HTTP response
            guard let httpResponse = response as? HTTPURLResponse else {
                throw NetworkError.unknown
            }
            
            // Handle different status codes
            switch httpResponse.statusCode {
            case 200...299:
                // 204 No Content (e.g. DELETE) — synthesize empty JSON so EmptyResponse decodes cleanly
                let decodeData = data.isEmpty ? Data("{}".utf8) : data
                do {
                    let decoder = JSONDecoder()
                    return try decoder.decode(T.self, from: decodeData)
                } catch {
                    throw NetworkError.decodingError(error)
                }
                
            case 401:
                throw NetworkError.unauthorized
                
            case 400...499:
                let message = String(data: data, encoding: .utf8)
                throw NetworkError.httpError(httpResponse.statusCode, message)
                
            case 500...599:
                throw NetworkError.serverError
                
            default:
                throw NetworkError.unknown
            }
            
        } catch let error as NetworkError {
            throw error
        } catch {
            throw NetworkError.networkFailure(error)
        }
    }
}

// MARK: - HTTP Methods

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

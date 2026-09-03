import Foundation
import Combine

// MARK: - DTOs

struct TokenResponse: Codable {
    let accessToken: String
    let tokenType: String
    
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
    }
}

/// Generic error response from backend
struct ErrorResponse: Codable {
    let detail: String?
}

// MARK: - Network Manager

@MainActor
class NetworkManager: ObservableObject {
    
    static let shared = NetworkManager()
    
    // Choose the right URL depending on the environment
    // Use http://127.0.0.1:8000 for local simulator or ngrok URL for physical device
    @Published var baseURL = "http://localhost:8000/api/v1"
    
    private let urlSession: URLSession
    
    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30.0
        configuration.timeoutIntervalForResource = 60.0
        self.urlSession = URLSession(configuration: configuration)
    }
    
    // MARK: - Core Request Method
    
    private func request<T: Decodable>(
        endpoint: String,
        method: String,
        body: Encodable? = nil,
        bodyData: Data? = nil,
        token: String? = nil,
        contentType: String = "application/json"
    ) async throws -> T {
        
        guard let url = URL(string: baseURL + endpoint) else {
            throw NetworkError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.addValue(contentType, forHTTPHeaderField: "Content-Type")
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        
        if let token = token {
            request.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        
        if let body = body {
            let encoder = JSONEncoder()
            request.httpBody = try? encoder.encode(body)
        } else if let bodyData = bodyData {
            request.httpBody = bodyData
        }
        
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch let error as URLError {
            throw NetworkError.networkFailure(error)
        } catch {
            throw NetworkError.unknown
        }
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.httpError(0, "Invalid response model")
        }
        
        // Handle HTTP Status Codes
        switch httpResponse.statusCode {
        case 200...299:
            // Success
            if data.isEmpty { throw NetworkError.noData }
            do {
                let decoder = JSONDecoder()
                return try decoder.decode(T.self, from: data)
            } catch {
                throw NetworkError.decodingError(error)
            }
            
        case 401:
            throw NetworkError.unauthorized
            
        case 422:
            // Usually FastAPI validation errors
            let errorMsg = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw NetworkError.httpError(422, errorMsg?.detail ?? "Validation failed")
            
        case 500...599:
            let errorMsg = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw NetworkError.httpError(httpResponse.statusCode, errorMsg?.detail ?? "Internal Server Error")
            
        default:
            let errorMsg = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw NetworkError.httpError(httpResponse.statusCode, errorMsg?.detail ?? "Unhandled status code")
        }
    }
    
    // MARK: - Public API Methods
    
    func register(email: String, password: String) async throws -> TokenResponse {
        struct RegisterRequest: Encodable { let email, password: String }
        return try await request(
            endpoint: "/auth/register",
            method: "POST",
            body: RegisterRequest(email: email, password: password)
        )
    }

    func login(email: String, password: String) async throws -> TokenResponse {
        struct LoginRequest: Encodable { let email, password: String }
        return try await request(
            endpoint: "/auth/login",
            method: "POST",
            body: LoginRequest(email: email, password: password)
        )
    }
    
    func getCurrentUser(token: String) async throws -> User {
        return try await request(
            endpoint: "/users/me",
            method: "GET",
            token: token
        )
    }
}

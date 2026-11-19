// HTTP client abstraction.

import Foundation

protocol NetworkServiceProtocol {
    func request<T: Decodable>(
        _ endpoint: String,
        method: HTTPMethod,
        body: Encodable?,
        requiresAuth: Bool,
        headers: [String: String]
    ) async throws -> T
}

extension APIClient: NetworkServiceProtocol {}

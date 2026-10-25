//
//  NetworkServiceProtocol.swift
//  Pet-IOS-Project
//
//  Abstracts the generic HTTP client so repositories/services depend on
//  a protocol rather than the concrete APIClient singleton.
//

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

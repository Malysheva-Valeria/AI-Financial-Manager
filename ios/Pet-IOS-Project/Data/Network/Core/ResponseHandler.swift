//
//  ResponseHandler.swift
//  Pet-IOS-Project
//
//  Single place that turns an HTTP status code + body into either a
//  decoded value or a NetworkError, shared by every request path.
//

import Foundation

enum ResponseHandler {

    /// Decodes a successful response body, or throws a NetworkError built
    /// from the status code and (when present) the backend's `detail` field.
    static func handle<T: Decodable>(data: Data, response: HTTPURLResponse) throws -> T {
        switch response.statusCode {
        case 200...299:
            // 204 No Content (e.g. DELETE) — synthesize empty JSON so decoding an
            // EmptyResponse-style type doesn't choke on a zero-byte body.
            let decodeData = data.isEmpty ? Data("{}".utf8) : data
            do {
                return try JSONDecoder().decode(T.self, from: decodeData)
            } catch {
                throw NetworkError.decodingError(error)
            }

        case 401:
            throw NetworkError.unauthorized

        case 429:
            let retryAfter = (response.value(forHTTPHeaderField: "Retry-After")).flatMap { Int($0) }
            throw NetworkError.rateLimited(retryAfter: retryAfter)

        case 500...599:
            throw NetworkError.httpError(response.statusCode, errorDetail(from: data))

        default:
            throw NetworkError.httpError(response.statusCode, errorDetail(from: data))
        }
    }

    /// Extracts a human-readable message from an API error body. Two shapes exist:
    /// - FastAPI: `detail` is a string (`HTTPException`) or `[{loc, msg, type}]` (request validation);
    /// - the app's own envelope: `{"error": "...", "details": {...}, "path": "..."}`
    ///   (domain rule violations, rate limiting, unexpected errors).
    static func errorDetail(from data: Data) -> String? {
        struct SimpleDetail: Decodable { let detail: String? }
        if let simple = try? JSONDecoder().decode(SimpleDetail.self, from: data), let detail = simple.detail {
            return userFacing(detail)
        }

        struct Envelope: Decodable { let error: String? }
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: data), let error = envelope.error {
            return userFacing(error)
        }

        struct ValidationItem: Decodable { let msg: String }
        struct ValidationDetail: Decodable { let detail: [ValidationItem] }
        if let validation = try? JSONDecoder().decode(ValidationDetail.self, from: data), !validation.detail.isEmpty {
            return validation.detail.map { userFacing($0.msg) }.joined(separator: "; ")
        }

        return nil
    }

    /// Pydantic prefixes custom validator messages with "Value error, "; known rule texts are
    /// translated, anything else is shown as the API wrote it.
    static func userFacing(_ message: String) -> String {
        var text = message
        if text.hasPrefix("Value error, ") { text.removeFirst("Value error, ".count) }
        if text.localizedCaseInsensitiveContains("cannot be in the future") {
            return "The date cannot be in the future.".localized
        }
        return text
    }
}

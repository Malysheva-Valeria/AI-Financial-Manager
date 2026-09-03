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

        case 500...599:
            throw NetworkError.httpError(response.statusCode, errorDetail(from: data) ?? "Server error. Please try again later")

        default:
            throw NetworkError.httpError(response.statusCode, errorDetail(from: data))
        }
    }

    /// Extracts a human-readable message from a FastAPI/Pydantic error body.
    /// `detail` is either a plain string (explicit `HTTPException(detail=...)`)
    /// or an array of `{loc, msg, type}` objects (automatic request validation).
    private static func errorDetail(from data: Data) -> String? {
        struct SimpleDetail: Decodable { let detail: String? }
        if let simple = try? JSONDecoder().decode(SimpleDetail.self, from: data), let detail = simple.detail {
            return detail
        }

        struct ValidationItem: Decodable { let msg: String }
        struct ValidationDetail: Decodable { let detail: [ValidationItem] }
        if let validation = try? JSONDecoder().decode(ValidationDetail.self, from: data), !validation.detail.isEmpty {
            return validation.detail.map(\.msg).joined(separator: "; ")
        }

        return nil
    }
}

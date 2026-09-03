//
//  StorageServiceProtocol.swift
//  Pet-IOS-Project
//
//  Abstracts secure token storage so callers don't depend on the concrete
//  KeychainManager singleton directly.
//

import Foundation

protocol StorageServiceProtocol {
    func saveToken(_ token: String)
    func loadToken() -> String?
    func deleteToken()

    func saveRefreshToken(_ token: String)
    func loadRefreshToken() -> String?
    func deleteRefreshToken()
}

extension KeychainManager: StorageServiceProtocol {}

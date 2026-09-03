//
//  AuthServiceProtocol.swift
//  Pet-IOS-Project
//
//  Abstracts login/register/refresh so ViewModels don't depend on the
//  concrete AuthEndpoint directly.
//

import Foundation

protocol AuthServiceProtocol {
    func login(email: String, password: String) async throws -> TokenResponse
    func register(email: String, password: String) async throws -> TokenResponse
    func refresh(refreshToken: String) async throws -> TokenResponse
}

extension AuthEndpoint: AuthServiceProtocol {}

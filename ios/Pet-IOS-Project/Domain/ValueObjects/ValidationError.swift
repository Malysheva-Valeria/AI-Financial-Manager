//
//  ValidationError.swift
//  Pet-IOS-Project
//

import Foundation

enum ValidationError: LocalizedError {
    case invalidEmail
    case weakPassword
    case emptyField

    var errorDescription: String? {
        switch self {
        case .invalidEmail: return "Invalid email format".localized
        case .weakPassword: return "Password must be at least 6 characters".localized
        case .emptyField: return "All fields are required".localized
        }
    }
}

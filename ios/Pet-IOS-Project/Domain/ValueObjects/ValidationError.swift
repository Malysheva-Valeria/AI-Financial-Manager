//
//  ValidationError.swift
//  Pet-IOS-Project
//

import Foundation

enum ValidationError: Error {
    case invalidEmail
    case weakPassword
    case emptyField

    var localizedDescription: String {
        switch self {
        case .invalidEmail: return "Invalid email format"
        case .weakPassword: return "Password must be at least 6 characters"
        case .emptyField: return "All fields are required"
        }
    }
}

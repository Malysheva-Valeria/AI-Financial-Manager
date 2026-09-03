//
//  AppAssembly.swift
//  Pet-IOS-Project
//
//  Dependency Injection Assembly
//

import Foundation

class AppAssembly {
    // MARK: - Singleton
    static let shared = AppAssembly()
    
    private init() {}
    
    // MARK: - Service Registration
    
    func registerServices() {
        // TODO: Register repositories, services, use cases
        print("Services registered")
    }
}

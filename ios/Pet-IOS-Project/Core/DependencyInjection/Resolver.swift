//
//  Resolver.swift
//  Pet-IOS-Project
//
//  Dependency Resolver
//

import Foundation

class Resolver {
    static let shared = Resolver()
    
    private init() {}
    
    func resolve<T>(_ type: T.Type) -> T? {
        // TODO: Implement dependency resolution
        return nil
    }
}

//
//  DIContainer.swift
//  Pet-IOS-Project
//
//  Minimal type-keyed service locator. Populated by
//  AppAssembly.shared.registerServices(), called once at app launch.
//

import Foundation

class DIContainer {
    static let shared = DIContainer()

    private var services: [String: Any] = [:]

    private init() {}

    func register<T>(_ type: T.Type, factory: @escaping () -> T) {
        let key = String(describing: type)
        services[key] = factory
    }
    
    func resolve<T>(_ type: T.Type) -> T? {
        let key = String(describing: type)
        guard let factory = services[key] as? () -> T else {
            return nil
        }
        return factory()
    }
}

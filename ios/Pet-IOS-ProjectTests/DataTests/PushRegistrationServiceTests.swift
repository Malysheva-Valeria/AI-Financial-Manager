//
//  PushRegistrationServiceTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

private final class MockDeviceTokenAPI: DeviceTokenAPI {
    var registered: [String] = []
    var unregistered: [String] = []
    var shouldFail = false

    func register(token: String) async throws {
        if shouldFail { throw NetworkError.serverError }
        registered.append(token)
    }

    func unregister(token: String) async throws {
        if shouldFail { throw NetworkError.serverError }
        unregistered.append(token)
    }
}

final class PushRegistrationServiceTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "PushRegistrationServiceTests")!
        defaults.removePersistentDomain(forName: "PushRegistrationServiceTests")
    }

    func test_hexString_isLowercaseZeroPadded() {
        XCTAssertEqual(PushRegistrationService.hexString(from: Data([0x0A, 0xFF, 0x00, 0x1B])), "0aff001b")
    }

    func test_didRegister_sendsHexTokenToBackend() async {
        let api = MockDeviceTokenAPI()
        let service = PushRegistrationService(api: api, defaults: defaults)

        await service.didRegister(deviceToken: Data([0xAB, 0xCD]))

        XCTAssertEqual(api.registered, ["abcd"])
    }

    func test_unregister_removesStoredTokenOnBackendAndLocally() async {
        let api = MockDeviceTokenAPI()
        let service = PushRegistrationService(api: api, defaults: defaults)
        await service.didRegister(deviceToken: Data([0xAB, 0xCD]))

        await service.unregister()
        await service.unregister()   // second call is a no-op: nothing stored

        XCTAssertEqual(api.unregistered, ["abcd"])
    }

    func test_backendFailure_doesNotCrash() async {
        let api = MockDeviceTokenAPI()
        api.shouldFail = true
        let service = PushRegistrationService(api: api, defaults: defaults)

        await service.didRegister(deviceToken: Data([0x01]))
        await service.unregister()

        XCTAssertTrue(api.registered.isEmpty)
    }
}

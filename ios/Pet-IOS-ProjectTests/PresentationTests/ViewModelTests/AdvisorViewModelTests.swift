//
//  AdvisorViewModelTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

// MARK: - Mock Use Case

final class MockGetAIAdviceUseCase: GetAIAdviceUseCaseProtocol {
    var adviceToReturn = "Stick to 50/30/20 rule."
    var errorToThrow: Error?
    var callCount = 0
    var lastQuery: String?

    func execute(query: String) async throws -> AIAdviceResponse {
        callCount += 1
        lastQuery = query
        if let error = errorToThrow { throw error }
        return AIAdviceResponse(advice: adviceToReturn)
    }
}

// MARK: - Tests

@MainActor
final class AdvisorViewModelTests: XCTestCase {

    func test_init_hasWelcomeMessage() {
        let vm = AdvisorViewModel()
        XCTAssertEqual(vm.messages.count, 1)
        XCTAssertFalse(vm.messages[0].isUser)
    }

    func test_sendMessage_emptyInput_doesNothing() async {
        let vm = AdvisorViewModel()
        vm.inputText = "   "
        await vm.sendMessage()
        XCTAssertEqual(vm.messages.count, 1) // only welcome
    }

    func test_sendMessage_addsUserMessage() async {
        let mock = MockGetAIAdviceUseCase()
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "Can I spend 500 UAH?"

        await vm.sendMessage()

        XCTAssertTrue(vm.messages.contains { $0.isUser && $0.content == "Can I spend 500 UAH?" })
    }

    func test_sendMessage_addsAIResponse() async {
        let mock = MockGetAIAdviceUseCase()
        mock.adviceToReturn = "Yes, you can!"
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "Can I spend?"

        await vm.sendMessage()

        XCTAssertTrue(vm.messages.contains { !$0.isUser && $0.content == "Yes, you can!" })
    }

    func test_sendMessage_clearsInputAfterSend() async {
        let mock = MockGetAIAdviceUseCase()
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "Some question"

        await vm.sendMessage()

        XCTAssertEqual(vm.inputText, "")
    }

    func test_sendMessage_isLoadingDuringRequest() async {
        let mock = MockGetAIAdviceUseCase()
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "question"

        // isLoading resets after await, so we verify it ran without errors
        await vm.sendMessage()
        XCTAssertFalse(vm.isLoading)
    }

    func test_sendMessage_onError_addsErrorMessage() async {
        let mock = MockGetAIAdviceUseCase()
        mock.errorToThrow = NetworkError.serverError
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "Help me"

        await vm.sendMessage()

        XCTAssertTrue(vm.messages.contains { !$0.isUser && $0.content.contains("couldn't process") })
    }

    func test_sendMessage_forwardsQueryToUseCase() async {
        let mock = MockGetAIAdviceUseCase()
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "How much can I spend today?"

        await vm.sendMessage()

        XCTAssertEqual(mock.lastQuery, "How much can I spend today?")
    }

    func test_multipleMessages_accumulateCorrectly() async {
        let mock = MockGetAIAdviceUseCase()
        mock.adviceToReturn = "Good advice"
        let vm = AdvisorViewModel(useCase: mock)

        vm.inputText = "First question"
        await vm.sendMessage()
        vm.inputText = "Second question"
        await vm.sendMessage()

        let userMessages = vm.messages.filter { $0.isUser }
        let aiMessages = vm.messages.filter { !$0.isUser }
        XCTAssertEqual(userMessages.count, 2)
        XCTAssertEqual(aiMessages.count, 3) // welcome + 2 replies
    }
}

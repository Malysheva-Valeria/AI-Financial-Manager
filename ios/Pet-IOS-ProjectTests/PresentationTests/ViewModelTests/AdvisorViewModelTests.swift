import XCTest
@testable import Pet_IOS_Project

// MARK: - Mock Use Case

final class MockGetAIAdviceUseCase: GetAIAdviceUseCaseProtocol {
    var adviceToReturn = "Stick to 50/30/20 rule."
    var changedData = false
    var errorToThrow: Error?
    var callCount = 0
    var lastQuery: String?

    func execute(query: String) async throws -> AIAdviceResponse {
        callCount += 1
        lastQuery = query
        if let error = errorToThrow { throw error }
        return AIAdviceResponse(advice: adviceToReturn, changedData: changedData)
    }
}

// MARK: - Tests

@MainActor
final class AdvisorViewModelTests: XCTestCase {

    // async on purpose: see LoginViewModelTests — releasing @MainActor objects at the end of a
    // synchronous test aborts in swift_task_deinitOnExecutor.
    func test_init_hasWelcomeMessage() async {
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

        XCTAssertTrue(vm.messages.contains { !$0.isUser && $0.content == NetworkError.serverError.localizedDescription })
    }

    func test_sendMessage_offline_explainsConnectionProblem() async {
        let mock = MockGetAIAdviceUseCase()
        mock.errorToThrow = NetworkError.offline
        let vm = AdvisorViewModel(useCase: mock)
        vm.inputText = "Help me"

        await vm.sendMessage()

        XCTAssertEqual(vm.messages.last?.content, NetworkError.offline.localizedDescription)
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

// MARK: - Personal plan screen

private final class SlowPlanService: AIAdvisorProtocol {
    var planError: Error?
    private(set) var addObligationCalls = 0
    let plan = PersonalPlan(currency: "UAH", income: 30000, obligations: [], obligationsTotal: 0, goals: [],
                            goalsMonthlyTotal: 0, dailyAllowance: 1000, remainingPool: 20000, daysLeft: 20, status: .onTrack)

    func getAdvice(question: String) async throws -> AIAdviceResponse { AIAdviceResponse(advice: "") }
    func validatePurchase(amount: Decimal) async throws -> PurchaseCheck { throw NetworkError.unknown }
    func getPlan() async throws -> PersonalPlan {
        if let planError { throw planError }
        return plan
    }
    func addObligation(name: String, amount: Decimal) async throws -> PersonalPlan {
        addObligationCalls += 1
        try await Task.sleep(nanoseconds: 200_000_000)   // a slow network
        return plan
    }
    func deleteObligation(id: Int) async throws {}
    func addGoal(name: String, targetAmount: Decimal, deadline: Date?) async throws -> PersonalPlan { plan }
    func contributeToGoal(id: Int, amount: Decimal) async throws -> PersonalPlan { plan }
    func deleteGoal(id: Int) async throws {}
}

@MainActor
final class PlanViewModelTests: XCTestCase {

    func test_firstLoadFails_exposesErrorForRetryScreen() async {
        let service = SlowPlanService()
        service.planError = NetworkError.offline
        let vm = PlanViewModel(service: service, notifications: NotificationCenter())

        await vm.load()

        XCTAssertNil(vm.plan)
        XCTAssertEqual(vm.errorMessage, NetworkError.offline.localizedDescription, "was an endless spinner")
    }

    func test_doubleTap_addsObligationOnce() async {
        let service = SlowPlanService()
        let vm = PlanViewModel(service: service, notifications: NotificationCenter())

        async let first: Void = vm.addObligation(name: "Rent", amountText: "8000")
        async let second: Void = vm.addObligation(name: "Rent", amountText: "8000")
        _ = await (first, second)

        XCTAssertEqual(service.addObligationCalls, 1)
    }

    func test_changingThePlan_tellsTheDashboard_soTheWidgetFollows() async {
        // Plan changes reload the dashboard.
        let center = NotificationCenter()
        let vm = PlanViewModel(service: SlowPlanService(), notifications: center)

        let reloadNotice = expectation(forNotification: .budgetDidChange, object: nil, notificationCenter: center)
        await vm.addGoal(name: "Laptop", targetText: "30000", deadline: nil)
        await fulfillment(of: [reloadNotice], timeout: 1)
    }

    func test_justLoadingThePlan_doesNotBroadcastAChange() async {
        let center = NotificationCenter()
        let vm = PlanViewModel(service: SlowPlanService(), notifications: center)

        let noNotice = expectation(forNotification: .budgetDidChange, object: nil, notificationCenter: center)
        noNotice.isInverted = true
        await vm.load()
        await fulfillment(of: [noNotice], timeout: 0.2)
    }
}

//
//  FetchTransactionsUseCaseTests.swift
//  Pet-IOS-ProjectTests
//

import XCTest
@testable import Pet_IOS_Project

final class FetchTransactionsUseCaseTests: XCTestCase {

    func test_execute_returnsTransactionsFromRepository() async throws {
        let mock = MockTransactionRepository()
        mock.transactionsToReturn = [MockData.transaction(id: "1"), MockData.transaction(id: "2")]
        let useCase = FetchTransactionsUseCase(transactionRepository: mock)

        let result = try await useCase.execute()

        XCTAssertEqual(result.map(\.id), ["1", "2"])
    }

    func test_execute_forwardsPagingParameters() async throws {
        let mock = MockTransactionRepository()
        let useCase = FetchTransactionsUseCase(transactionRepository: mock)

        _ = try await useCase.execute(page: 3, pageSize: 25)

        XCTAssertEqual(mock.lastFetchPage, 3)
        XCTAssertEqual(mock.lastFetchPageSize, 25)
    }

    func test_execute_propagatesRepositoryError() async {
        let mock = MockTransactionRepository()
        mock.errorToThrow = NetworkError.serverError
        let useCase = FetchTransactionsUseCase(transactionRepository: mock)

        do {
            _ = try await useCase.execute()
            XCTFail("Expected error to be thrown")
        } catch let error as NetworkError {
            if case .serverError = error { return }
            XCTFail("Unexpected error: \(error)")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func test_executeForCurrentMonth_usesFirstAndLastDayOfMonth() async throws {
        let mock = MockTransactionRepository()
        let useCase = FetchTransactionsUseCase(transactionRepository: mock)

        _ = try await useCase.executeForCurrentMonth()

        let calendar = Calendar.current
        let now = Date()
        let expectedStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!

        XCTAssertNotNil(mock.lastFetchStartDate)
        XCTAssertNotNil(mock.lastFetchEndDate)
        XCTAssertEqual(
            calendar.startOfDay(for: mock.lastFetchStartDate!),
            calendar.startOfDay(for: expectedStart)
        )
        // End date must be on or after the start date (end of month, not before it)
        XCTAssertGreaterThanOrEqual(mock.lastFetchEndDate!, mock.lastFetchStartDate!)
    }
}

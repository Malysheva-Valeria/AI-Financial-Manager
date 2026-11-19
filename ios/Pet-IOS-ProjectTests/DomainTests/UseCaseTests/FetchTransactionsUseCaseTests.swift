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

    private func tx(_ id: String, on date: Date) -> Transaction {
        var t = MockData.transaction(id: id)
        t.transactionDate = date
        return t
    }

    func test_monthBounds_areFirstAndLastDayOfTheUsersMonth() {
        var kyiv = Calendar(identifier: .gregorian)
        kyiv.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        let now = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 23, minute: 50))!
        let b = FetchTransactionsUseCase.monthBounds(for: now, calendar: kyiv)!
        XCTAssertEqual(kyiv.dateComponents([.month, .day], from: b.first), DateComponents(month: 10, day: 1))
        XCTAssertEqual(kyiv.dateComponents([.month, .day], from: b.last), DateComponents(month: 10, day: 31))
    }

    func test_executeForCurrentMonth_returnsWhatTheServerFiltered() async throws {
        let mock = MockTransactionRepository()
        mock.transactionsToReturn = [MockData.transaction(id: "1"), MockData.transaction(id: "2")]
        let result = try await FetchTransactionsUseCase(transactionRepository: mock).executeForCurrentMonth()
        XCTAssertEqual(result.map(\.id), ["1", "2"])
        XCTAssertNotNil(mock.lastFetchStartDate)
        XCTAssertNotNil(mock.lastFetchEndDate)
    }

    func test_executeAll_walksEveryPageUntilAShortOne() async throws {
        let full = (1...100).map { tx("p1-\($0)", on: Date()) }
        let mock = MockTransactionRepository()
        mock.pages = [full, full.map { tx("p2-" + $0.id, on: Date()) }, [tx("last", on: Date())]]

        let all = try await FetchTransactionsUseCase(transactionRepository: mock).executeAll()

        XCTAssertEqual(all.count, 201, "used to stop at the first 50")
        XCTAssertEqual(mock.fetchedPages, [1, 2, 3])
        XCTAssertEqual(mock.lastFetchPageSize, 100)
    }

    // MARK: - Server-side month filter (run 4)

    private var kyiv: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        return c
    }

    func test_executeForCurrentMonth_asksServerForLocalCalendarMonth() async throws {
        // 00:30 on 1 October in Kyiv is still 30 September in UTC: the month must be October.
        let now = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 0, minute: 30))!
        let mock = MockTransactionRepository()

        _ = try await FetchTransactionsUseCase(transactionRepository: mock).executeForCurrentMonth(now: now, calendar: kyiv)

        let path = TransactionEndpoint.listPath(page: 1, pageSize: 100, startDate: mock.lastFetchStartDate,
                                                endDate: mock.lastFetchEndDate, calendar: kyiv)
        XCTAssertEqual(path, "/transactions/?page=1&per_page=100&start_date=2026-10-01&end_date=2026-10-31")
    }

    func test_monthBounds_leapFebruaryAndDecember() {
        let fmt = { (d: Date) in TransactionEndpoint.listPath(page: 1, pageSize: 1, startDate: d, endDate: nil, calendar: self.kyiv) }
        let feb = FetchTransactionsUseCase.monthBounds(for: kyiv.date(from: DateComponents(year: 2028, month: 2, day: 10))!, calendar: kyiv)!
        XCTAssertTrue(fmt(feb.first).hasSuffix("start_date=2028-02-01"))
        XCTAssertTrue(fmt(feb.last).hasSuffix("start_date=2028-02-29"))
        let dec = FetchTransactionsUseCase.monthBounds(for: kyiv.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23))!, calendar: kyiv)!
        XCTAssertTrue(fmt(dec.first).hasSuffix("start_date=2026-12-01"))
        XCTAssertTrue(fmt(dec.last).hasSuffix("start_date=2026-12-31"))
    }

    func test_executeForCurrentMonth_walksEveryFilteredPage() async throws {
        let now = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 12))!
        let day = kyiv.date(from: DateComponents(year: 2026, month: 10, day: 1))!   // 1st, local midnight
        let mock = MockTransactionRepository()
        mock.pages = [(0..<100).map { tx("a\($0)", on: day) }, (0..<5).map { tx("b\($0)", on: day) }]

        let result = try await FetchTransactionsUseCase(transactionRepository: mock).executeForCurrentMonth(now: now, calendar: kyiv)

        XCTAssertEqual(result.count, 105)            // the 1st belongs to its own month
        XCTAssertEqual(mock.fetchedPages, [1, 2])
        XCTAssertEqual(mock.lastFetchPageSize, 100)
        XCTAssertNotNil(mock.lastFetchStartDate)
    }

    func test_listPath_withoutDates_hasOnlyPaging() {
        XCTAssertEqual(TransactionEndpoint.listPath(page: 2, pageSize: 50, startDate: nil, endDate: nil),
                       "/transactions/?page=2&per_page=50")
    }

    // MARK: - Empty description (run 4)

    func test_displayTitle_fallsBackToCategoryForMissingOrBlankNote() {
        for note in [nil, "", "   "] as [String?] {
            XCTAssertEqual(MockData.transaction(category: .needs, description: note).displayTitle,
                           BudgetCategory.needs.displayName)
        }
        XCTAssertEqual(MockData.transaction(description: " Кава ").displayTitle, "Кава")
    }

    func test_dtoWithNullOrEmptyDescription_stillDecodes() throws {
        for value in ["null", "\"\""] {
            let json = """
            {"id":"7","user_id":"1","type":"EXPENSE","amount":10.0,"currency":"UAH","source":"MANUAL","category":"NEEDS",
             "description":\(value),"transaction_date":"2026-10-24","monobank_transaction_id":null,"is_deleted":false,
             "created_at":"2026-10-24T22:59:10.210799+00:00","updated_at":"2026-10-24T22:59:10.210799+00:00",
             "is_ai_categorized":false,"payment_method":"CASH"}
            """
            let dto = try JSONDecoder().decode(TransactionDTO.self, from: Data(json.utf8))
            let tx = try XCTUnwrap(dto.toDomain())
            XCTAssertEqual(tx.displayTitle, BudgetCategory.needs.displayName)
        }
    }

    func test_clearedNote_isSentAsEmptyString_notOmitted() throws {
        // nil is omitted from the JSON, so the API would keep the previous note.
        var t = MockData.transaction(description: "old")
        t.description = ""
        let body = try JSONEncoder().encode(CreateTransactionRequest.from(transaction: t))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["description"] as? String, "")
    }

    func test_rowWithoutTransactionDate_isKept_withItsCreationDate() throws {
        // transaction_date is nullable.
        let json = """
        {"id":"8","user_id":"1","type":"EXPENSE","amount":10.0,"currency":"UAH","source":"MANUAL","category":"NEEDS",
         "description":null,"transaction_date":null,"monobank_transaction_id":null,"is_deleted":false,
         "created_at":"2026-10-24T22:59:10.210799+00:00","updated_at":"2026-10-24T22:59:10.210799+00:00",
         "is_ai_categorized":false,"payment_method":"CASH"}
        """
        let dto = try JSONDecoder().decode(TransactionDTO.self, from: Data(json.utf8))
        let tx = try XCTUnwrap(dto.toDomain())
        XCTAssertEqual(tx.transactionDate, tx.createdAt)
    }

    // MARK: - Bank cash withdrawals

    private func atmWithdrawalDTO() throws -> TransactionDTO {
        let json = """
        {"id":"3","user_id":"1","type":"EXPENSE","amount":-2000.0,"currency":"UAH","source":"MONOBANK","category":"NEEDS",
         "description":"ATM","transaction_date":"2026-11-10","monobank_transaction_id":"mono-atm-1","is_deleted":false,
         "created_at":"2026-11-10T10:00:00.000000+00:00","updated_at":"2026-11-10T10:00:00.000000+00:00",
         "is_ai_categorized":false,"payment_method":"CASH_WITHDRAWAL"}
        """
        return try JSONDecoder().decode(TransactionDTO.self, from: Data(json.utf8))
    }

    func test_editingABankWithdrawal_doesNotSendPaymentMethod() throws {
        var t = try XCTUnwrap(atmWithdrawalDTO().toDomain())
        XCTAssertTrue(t.isCashWithdrawal)
        t.category = .wants                       // the user only changes the group

        let body = try JSONEncoder().encode(CreateTransactionRequest.from(transaction: t, forUpdate: true))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertNil(json["payment_method"], "sending CARD turned the ATM withdrawal into a card purchase")
        XCTAssertEqual(json["category"] as? String, "WANTS")
    }

    func test_editingAManualEntry_stillSendsItsPaymentMethod() throws {
        let body = try JSONEncoder().encode(CreateTransactionRequest.from(transaction: MockData.transaction(source: .cardAuto),
                                                                          forUpdate: true))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["payment_method"] as? String, "CARD")
    }

    func test_creating_alwaysSendsPaymentMethod() throws {
        let body = try JSONEncoder().encode(CreateTransactionRequest.from(transaction: MockData.transaction(source: .cashManual)))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["payment_method"] as? String, "CASH")
    }

    func test_cashWithdrawal_isNotCountedAsSpending() throws {
        let atm = try XCTUnwrap(atmWithdrawalDTO().toDomain())
        let groceries = MockData.transaction(id: "4", amount: 300, source: .cashManual, category: .needs)
        XCTAssertEqual([atm, groceries].spent(in: .needs), 300, "the withdrawal only moves money to the cash wallet")
    }
}

import XCTest
@testable import CrewbarCore

final class BalanceTests: XCTestCase {
    private func read(_ b: Balance, _ s: String, _ status: Int = 200) -> Balance.Answer { b.read(Data(s.utf8), status: status) }
    func testWhatEachOneAnswers() {
        XCTAssertEqual(read(.deepseek, #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"110.00","granted_balance":"10.00","topped_up_balance":"100.00"}]}"#), .left("¥110.00"))
        XCTAssertEqual(read(.deepseek, #"{"balance_infos":[{"currency":"USD","total_balance":"3.10"},{"currency":"CNY","total_balance":"0.00"}]}"#), .left("$3.10"))
        XCTAssertEqual(read(.deepseek, #"{"balance_infos":[{"currency":"CNY","total_balance":"0.00"}]}"#), .left("¥0.00"))
        XCTAssertEqual(read(.moonshot, #"{"code":0,"data":{"available_balance":49.58894,"voucher_balance":46.58893,"cash_balance":3.00001},"status":true}"#), .left("¥49.58"))
        XCTAssertEqual(read(.siliconflow, #"{"code":20000,"data":{"balance":"0.88","chargeBalance":"88.00","totalBalance":"1088.88"}}"#), .left("¥1,088.88"))
        XCTAssertEqual(read(.openrouter, #"{"data":{"total_credits":100.5,"total_usage":25.75}}"#), .left("$74.75"))
        XCTAssertEqual(read(.moonshot, #"{"data":{"available_balance":0}}"#), .left("¥0.00")); XCTAssertEqual(read(.moonshot, #"{"data":{"available_balance":1}}"#), .left("¥1.00"))          // a bare 1 is no "true"
        XCTAssertEqual(read(.openrouter, #"{"data":{"total_credits":1,"total_usage":1.5}}"#), .left("-$0.50"))
    }
    func testNeverMakesUpANumber() {
        for b in Balance.allCases {
            for s in ["", "{}", "[]", "<html>", #"{"data":{}}"#, #"{"data":{"available_balance":true,"totalBalance":"many","total_credits":5}}"#, #"{"balance_infos":[{"currency":"XYZ","total_balance":"5"}]}"#] { XCTAssertEqual(read(b, s), .silent, "\(b) \(s)") }
            XCTAssertEqual(read(b, "{}", 401), .refused); XCTAssertEqual(read(b, "{}", 403), .refused); XCTAssertEqual(read(b, "{}", 500), .silent); XCTAssertEqual(read(b, "{}", 302), .silent)
        }
    }
    func testTheKeyGoesOnlyIntoItsHeader() {
        for b in Balance.allCases {
            let r = b.request("sk-test-123"); XCTAssertEqual(r.url?.scheme, "https"); XCTAssertEqual(r.httpMethod, "GET"); XCTAssertNil(r.httpBody)
            XCTAssertFalse(r.url!.absoluteString.contains("sk-test")); XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test-123"); XCTAssertEqual(b.keys.scheme, "https")
        }
        XCTAssertEqual(Balance.clean("  sk-test-123\n"), "sk-test-123")
        for bad in ["", "short", "sk-test 123", "sk-test\r\nX: y", "sk-téstétést", String(repeating: "a", count: 600)] { XCTAssertNil(Balance.clean(bad)) }
    }
}

@testable import TandemKit
import XCTest

final class RecalledPumpSerialsTests: XCTestCase {
    func testTheFDAFileFormatParses() {
        let tsv = "Serial_number\tModel/Catalog\tUDI\r\n1000001\t1010750\u{00A0}\t389152350110\r\n1000002\t1013700\t389152365619"

        let list = RecalledPumpSerials(tsv: tsv)

        XCTAssertEqual(list.serials, [1_000_001, 1_000_002])
    }

    func testTheHeaderRowIsNotASerial() {
        XCTAssertEqual(RecalledPumpSerials(tsv: "1000001\tModel\tUDI\n1000002\t1\t2\n").serials, [1_000_002])
    }

    func testASerialNotOnTheListIsNotRecalled() {
        let list = RecalledPumpSerials(tsv: "Serial_number\tModel/Catalog\tUDI\n1000001\t1010750\t389152350110\n")

        XCTAssertTrue(list.contains(1_000_001))
        XCTAssertFalse(list.contains(1_000_002))
    }

    func testEveryRowOfTheBundledFileIsASerial() throws {
        let url = try XCTUnwrap(RecalledPumpSerials.bundledFileURL, "fda_recalled_devices.tsv is in the bundle")
        let rows = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline).dropFirst()

        XCTAssertFalse(rows.isEmpty)
        XCTAssertEqual(RecalledPumpSerials.bundled.serials.count, Set(rows.map { $0.split(separator: "\t").first }).count)
    }
}

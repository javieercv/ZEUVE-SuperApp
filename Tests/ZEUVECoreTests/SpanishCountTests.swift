import XCTest
@testable import ZEUVECore

final class SpanishCountTests: XCTestCase {
    func testSingularPluralAndZero() {
        XCTAssertEqual(SpanishCount.files(1), "1 archivo")
        XCTAssertEqual(SpanishCount.files(0), "0 archivos")
        XCTAssertEqual(SpanishCount.operations(1), "1 operación")
        XCTAssertEqual(SpanishCount.operations(2), "2 operaciones")
        XCTAssertEqual(SpanishCount.elements(12_345), "12.345 elementos")
        XCTAssertEqual(SpanishCount.failed(1), "1 fallido")
    }
}

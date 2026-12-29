import SwiftUI
import XCTest
@testable import MyMoney

final class ColorHexTests: XCTestCase {
    func testColorHexRoundTripAccuracy() {
        let samples = ["#8E82E8", "#F97316", "#000000", "#FFFFFF", "#10B981", "#3B82F6"]
        for hex in samples {
            let color = Color(hex: hex)
            XCTAssertEqual(color.toHexString(), hex, "Round-trip mismatch for \(hex)")
        }
    }
}

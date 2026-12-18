import XCTest
@testable import Pomodoro

final class DialTickTierTests: XCTestCase {
    func testDivisionCountsAreFourEightFortyEight() {
        let tiers = (0..<60).map(DialTickTier.init(divisionIndex:))
        XCTAssertEqual(tiers.filter { $0 == .quarterDivision }.count, 4)
        XCTAssertEqual(tiers.filter { $0 == .everyFifthDivision }.count, 8)
        XCTAssertEqual(tiers.filter { $0 == .singleDivision }.count, 48)
    }

    func testQuarterAndFifthDivisionIndices() {
        for index in [0, 15, 30, 45] {
            XCTAssertEqual(DialTickTier(divisionIndex: index), .quarterDivision)
        }
        for index in [5, 10, 20, 25, 35, 40, 50, 55] {
            XCTAssertEqual(DialTickTier(divisionIndex: index), .everyFifthDivision)
        }
        for index in [1, 2, 3, 4, 14, 16, 59] {
            XCTAssertEqual(DialTickTier(divisionIndex: index), .singleDivision)
        }
    }

    func testTierVisualHierarchyIsStrictlyOrdered() {
        let size: CGFloat = 203
        XCTAssertGreaterThan(
            DialTickTier.quarterDivision.length(size: size),
            DialTickTier.everyFifthDivision.length(size: size)
        )
        XCTAssertGreaterThan(
            DialTickTier.everyFifthDivision.length(size: size),
            DialTickTier.singleDivision.length(size: size)
        )

        for increasedContrast in [false, true] {
            XCTAssertGreaterThan(
                DialTickTier.quarterDivision.lineWidth(increasedContrast: increasedContrast),
                DialTickTier.everyFifthDivision.lineWidth(increasedContrast: increasedContrast)
            )
            XCTAssertGreaterThan(
                DialTickTier.everyFifthDivision.lineWidth(increasedContrast: increasedContrast),
                DialTickTier.singleDivision.lineWidth(increasedContrast: increasedContrast)
            )
            XCTAssertGreaterThan(
                DialTickTier.quarterDivision.inkOpacity(increasedContrast: increasedContrast),
                DialTickTier.everyFifthDivision.inkOpacity(increasedContrast: increasedContrast)
            )
            XCTAssertGreaterThan(
                DialTickTier.everyFifthDivision.inkOpacity(increasedContrast: increasedContrast),
                DialTickTier.singleDivision.inkOpacity(increasedContrast: increasedContrast)
            )
        }
    }

    func testIncreasedContrastBoostsAllTiers() {
        for tier in [DialTickTier.quarterDivision, .everyFifthDivision, .singleDivision] {
            XCTAssertGreaterThan(
                tier.lineWidth(increasedContrast: true),
                tier.lineWidth(increasedContrast: false)
            )
            XCTAssertGreaterThan(
                tier.inkOpacity(increasedContrast: true),
                tier.inkOpacity(increasedContrast: false)
            )
        }
    }
}

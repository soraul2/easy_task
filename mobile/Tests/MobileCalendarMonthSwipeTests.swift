import UIKit
import XCTest
@testable import PlanBase

@MainActor
final class MobileCalendarMonthSwipeTests: XCTestCase {
    func testDragThresholdUsesCalendarColumnWidthAndMovesOneMonth() {
        XCTAssertEqual(step(-100, width: 400), 1)
        XCTAssertEqual(step(100, width: 400), -1)
        XCTAssertEqual(step(-100, width: 480), 0)
        XCTAssertEqual(step(86, width: 336), -1)
        XCTAssertEqual(step(-700, width: 320), 1)
        XCTAssertEqual(step(120, width: 0), 0)
    }

    func testVerticalAndDiagonalGesturesDoNotTurnThePage() {
        XCTAssertFalse(CalendarMonthSwipe.isHorizontal(.zero))
        XCTAssertFalse(CalendarMonthSwipe.isHorizontal(CGPoint(x: 40, y: -220)))
        XCTAssertFalse(CalendarMonthSwipe.isHorizontal(CGPoint(x: 110, y: 100)))
        XCTAssertTrue(CalendarMonthSwipe.isHorizontal(CGPoint(x: -160, y: 20)))
        XCTAssertEqual(step(-150, y: -180, velocityX: -800), 0)
        XCTAssertEqual(step(150, y: 140), 0)
    }

    func testFlickRequiresEnoughTravelAndMatchingDirection() {
        XCTAssertEqual(step(-45, velocityX: -880), 1)
        XCTAssertEqual(step(45, velocityX: 880), -1)
        XCTAssertEqual(step(-14, velocityX: -1_400), 0)
        XCTAssertEqual(step(45, velocityX: -800), 0)
        XCTAssertEqual(step(-45, velocityX: -180), 0)
        XCTAssertEqual(step(45, velocityX: 600, velocityY: 800), 0)
    }

    private func step(
        _ x: CGFloat, y: CGFloat = 0, velocityX: CGFloat = 0, velocityY: CGFloat = 0, width: CGFloat = 390
    ) -> Int {
        CalendarMonthSwipe.step(
            translation: CGPoint(x: x, y: y), velocity: CGPoint(x: velocityX, y: velocityY), width: width
        )
    }
}

import XCTest
@testable import Vinostoria

final class AchievementTests: XCTestCase {
    @MainActor
    func testBadgeRevealIsOncePerBadgeAcrossReadingAndSaving() {
        let history = StoryAchievement().badgeReveals

        XCTAssertEqual(history.consume([2]), [2])
        XCTAssertEqual(history.consume([1, 2, 6, 6]), [1, 6])
        XCTAssertTrue(history.consume([1, 2, 6]).isEmpty)
        XCTAssertTrue(history.consume([]).isEmpty)
    }
}

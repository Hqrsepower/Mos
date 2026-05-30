import XCTest
@testable import Mos_Debug

final class MouseGestureRecognizerTests: XCTestCase {

    private let trigger = MouseGestureTriggerKey(type: .mouse, code: 2, modifiers: 0)

    private func recognizer() -> MouseGestureRecognizer {
        MouseGestureRecognizer(thresholds: MouseGestureThresholds(
            holdThreshold: 0.35,
            dragDistanceThreshold: 12.0,
            directionLockThreshold: 6.0,
            scrollActivationThreshold: 1.0,
            doubleClickInterval: 0.30
        ))
    }

    func testSingleClickFiresImmediatelyWhenNoDoubleClickBindingExists() {
        let recognizer = recognizer()

        XCTAssertEqual(
            recognizer.handle(.buttonDown(
                trigger: trigger,
                availableGestures: [.singleClick],
                timestamp: 1.0
            )),
            [.consume]
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 1.05)),
            [.consume, .cancelTimer, .fire(.singleClick)]
        )
    }

    func testSingleClickWaitsForDoubleClickWhenDoubleClickBindingExists() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.singleClick, .doubleClick],
            timestamp: 1.0
        ))

        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 1.05)),
            [.consume, .cancelTimer, .scheduleTimer(1.35)]
        )

        XCTAssertEqual(
            recognizer.handle(.timer(trigger: trigger, timestamp: 1.35)),
            [.fire(.singleClick)]
        )
    }

    func testDoubleClickCancelsPendingSingleClickAndFiresDoubleClick() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.singleClick, .doubleClick],
            timestamp: 1.0
        ))
        _ = recognizer.handle(.buttonUp(trigger: trigger, timestamp: 1.05))

        XCTAssertEqual(
            recognizer.handle(.buttonDown(
                trigger: trigger,
                availableGestures: [.singleClick, .doubleClick],
                timestamp: 1.20
            )),
            [.consume, .cancelTimer]
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 1.24)),
            [.consume, .cancelTimer, .fire(.doubleClick)]
        )
    }

    func testHoldFiresAfterThresholdWhileButtonIsDown() {
        let recognizer = recognizer()

        XCTAssertEqual(
            recognizer.handle(.buttonDown(
                trigger: trigger,
                availableGestures: [.hold],
                timestamp: 2.0
            )),
            [.consume, .scheduleTimer(2.35)]
        )

        XCTAssertEqual(
            recognizer.handle(.timer(trigger: trigger, timestamp: 2.35)),
            [.fire(.hold)]
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 2.60)),
            [.consume, .cancelTimer]
        )
    }

    func testHoldReleaseFiresOnReleaseAfterHoldThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdRelease],
            timestamp: 3.0
        ))
        XCTAssertEqual(
            recognizer.handle(.timer(trigger: trigger, timestamp: 3.35)),
            [.consume]
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 3.50)),
            [.consume, .cancelTimer, .fire(.holdRelease)]
        )
    }

    func testHoldReleaseDoesNotFireWhenReleasedBeforeThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdRelease],
            timestamp: 4.0
        ))

        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 4.10)),
            [.consume, .cancelTimer]
        )
    }

    func testHoldScrollUpFiresAfterHoldThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdScrollUp],
            timestamp: 5.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .up,
                delta: 1.0,
                timestamp: 5.35
            )),
            [.consume, .fire(.holdScrollUp)]
        )
    }

    func testHoldScrollDownIgnoresNonMatchingDirection() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdScrollDown],
            timestamp: 6.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .up,
                delta: 1.0,
                timestamp: 6.35
            )),
            []
        )
    }

    func testHoldScrollDoesNotFireBeforeHoldThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdScrollUp],
            timestamp: 7.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .up,
                delta: 1.0,
                timestamp: 7.20
            )),
            []
        )
    }

    func testHoldScrollRepeatsForQualifyingScrollEvents() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdScrollUp],
            timestamp: 8.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .up,
                delta: 1.0,
                timestamp: 8.35
            )),
            [.consume, .fire(.holdScrollUp)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .up,
                delta: 2.0,
                timestamp: 8.40
            )),
            [.consume, .fire(.holdScrollUp)]
        )
    }

    func testHoldScrollLeftAndRightMapHorizontalDirections() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdScrollLeft, .holdScrollRight],
            timestamp: 9.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .left,
                delta: 1.0,
                timestamp: 9.35
            )),
            [.consume, .fire(.holdScrollLeft)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .right,
                delta: -1.0,
                timestamp: 9.40
            )),
            [.consume, .fire(.holdScrollRight)]
        )
    }

    func testHoldDragLeftFiresAfterDistanceAndDirectionLock() {
        XCTAssertEqual(
            fireDrag(availableGestures: [.holdDragLeft], deltaX: -12.0, deltaY: 0.0),
            [.consume, .fire(.holdDragLeft)]
        )
    }

    func testHoldDragRightFiresAfterDistanceAndDirectionLock() {
        XCTAssertEqual(
            fireDrag(availableGestures: [.holdDragRight], deltaX: 12.0, deltaY: 0.0),
            [.consume, .fire(.holdDragRight)]
        )
    }

    func testHoldDragUpFiresAfterDistanceAndDirectionLock() {
        XCTAssertEqual(
            fireDrag(availableGestures: [.holdDragUp], deltaX: 0.0, deltaY: 12.0),
            [.consume, .fire(.holdDragUp)]
        )
    }

    func testHoldDragDownFiresAfterDistanceAndDirectionLock() {
        XCTAssertEqual(
            fireDrag(availableGestures: [.holdDragDown], deltaX: 0.0, deltaY: -12.0),
            [.consume, .fire(.holdDragDown)]
        )
    }

    func testHoldDragDoesNotFireBelowDistanceThreshold() {
        XCTAssertEqual(
            fireDrag(availableGestures: [.holdDragRight], deltaX: 11.0, deltaY: 0.0),
            []
        )
    }

    func testHoldDragDoesNotFireBeforeHoldThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdDragRight],
            timestamp: 10.0
        ))

        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 12.0,
                deltaY: 0.0,
                timestamp: 10.20
            )),
            []
        )
    }

    func testHoldDragDirectionLockRejectsAmbiguousDiagonal() {
        XCTAssertEqual(
            fireDrag(availableGestures: [.holdDragRight], deltaX: 12.0, deltaY: 8.0),
            []
        )
    }

    func testHoldDragDiagonalResolvesAfterDominantDirectionIsClear() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdDragRight],
            timestamp: 11.0
        ))

        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 8.0,
                deltaY: 6.0,
                timestamp: 11.35
            )),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 8.0,
                deltaY: 0.0,
                timestamp: 11.40
            )),
            [.consume, .fire(.holdDragRight)]
        )
    }

    func testHoldDragFiresOnlyOncePerHeldGesture() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.holdDragRight],
            timestamp: 12.0
        ))

        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 12.0,
                deltaY: 0.0,
                timestamp: 12.35
            )),
            [.consume, .fire(.holdDragRight)]
        )
        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 12.0,
                deltaY: 0.0,
                timestamp: 12.40
            )),
            []
        )
    }

    func testHoldDragKeepsExistingClickHoldAndScrollPathsIntact() {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: [.singleClick, .hold, .holdScrollUp, .holdDragRight],
            timestamp: 13.0
        ))

        XCTAssertEqual(
            recognizer.handle(.timer(trigger: trigger, timestamp: 13.35)),
            [.fire(.hold)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(
                trigger: trigger,
                direction: .up,
                delta: 1.0,
                timestamp: 13.40
            )),
            [.consume, .fire(.holdScrollUp)]
        )
    }

    private func fireDrag(
        availableGestures: Set<MouseGestureType>,
        deltaX: Double,
        deltaY: Double
    ) -> [MouseGestureRecognizerDecision] {
        let recognizer = recognizer()

        _ = recognizer.handle(.buttonDown(
            trigger: trigger,
            availableGestures: availableGestures,
            timestamp: 10.0
        ))
        return recognizer.handle(.drag(
            trigger: trigger,
            deltaX: deltaX,
            deltaY: deltaY,
            timestamp: 10.35
        ))
    }
}

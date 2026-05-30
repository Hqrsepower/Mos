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

    private func buttonDown(
        availableGestures: Set<MouseGestureType>,
        configurations: [MouseGestureBindingConfiguration]? = nil,
        timestamp: TimeInterval
    ) -> MouseGestureRecognizerEvent {
        return .buttonDown(
            trigger: trigger,
            availableGestures: availableGestures,
            configurations: configurations ?? availableGestures.map {
                MouseGestureBindingConfiguration(gestureType: $0, parameters: nil)
            },
            timestamp: timestamp
        )
    }

    private func configuration(
        _ gestureType: MouseGestureType,
        parameters: MouseGestureParameters
    ) -> MouseGestureBindingConfiguration {
        MouseGestureBindingConfiguration(gestureType: gestureType, parameters: parameters)
    }

    func testSingleClickFiresImmediatelyWhenNoDoubleClickBindingExists() {
        let recognizer = recognizer()

        XCTAssertEqual(
            recognizer.handle(buttonDown(availableGestures: [.singleClick], timestamp: 1.0)),
            [.consume]
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 1.05)),
            [.consume, .cancelTimer, .fire(.singleClick)]
        )
    }

    func testSingleClickWaitsForDoubleClickWhenDoubleClickBindingExists() {
        let recognizer = recognizer()

        _ = recognizer.handle(buttonDown(availableGestures: [.singleClick, .doubleClick], timestamp: 1.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.singleClick, .doubleClick], timestamp: 1.0))
        _ = recognizer.handle(.buttonUp(trigger: trigger, timestamp: 1.05))

        XCTAssertEqual(
            recognizer.handle(buttonDown(availableGestures: [.singleClick, .doubleClick], timestamp: 1.20)),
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
            recognizer.handle(buttonDown(availableGestures: [.hold], timestamp: 2.0)),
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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdRelease], timestamp: 3.0))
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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdRelease], timestamp: 4.0))

        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 4.10)),
            [.consume, .cancelTimer]
        )
    }

    func testHoldScrollUpFiresAfterHoldThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(buttonDown(availableGestures: [.holdScrollUp], timestamp: 5.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdScrollDown], timestamp: 6.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdScrollUp], timestamp: 7.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdScrollUp], timestamp: 8.0))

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

    func testHoldScrollOncePerHoldFiresExactlyOnce() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            scrollActivationThreshold: 1.0,
            actionFiringMode: .oncePerHold
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollUp],
            configurations: [configuration(.holdScrollUp, parameters: parameters)],
            timestamp: 8.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 8.35)),
            [.consume, .fire(.holdScrollUp)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 5.0, timestamp: 8.40)),
            [.consume]
        )
    }

    func testHoldScrollOncePerHoldResetsAfterReleaseAndRehold() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(actionFiringMode: .oncePerHold)

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollUp],
            configurations: [configuration(.holdScrollUp, parameters: parameters)],
            timestamp: 8.0
        ))
        _ = recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 8.35))
        _ = recognizer.handle(.buttonUp(trigger: trigger, timestamp: 8.50))

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollUp],
            configurations: [configuration(.holdScrollUp, parameters: parameters)],
            timestamp: 9.0
        ))
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 9.35)),
            [.consume, .fire(.holdScrollUp)]
        )
    }

    func testHoldScrollRepeatByThresholdAccumulatesDeltas() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            scrollActivationThreshold: 1.0,
            scrollRepeatThreshold: 3.0,
            actionFiringMode: .repeatByThreshold
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollUp],
            configurations: [configuration(.holdScrollUp, parameters: parameters)],
            timestamp: 8.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 8.35)),
            [.consume, .fire(.holdScrollUp)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 2.0, timestamp: 8.40)),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 7.0, timestamp: 8.45)),
            [.consume, .fire(.holdScrollUp), .fire(.holdScrollUp), .fire(.holdScrollUp)]
        )
    }

    func testHoldScrollDirectionChangesUseSeparateDirectionalAccumulators() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            scrollActivationThreshold: 1.0,
            scrollRepeatThreshold: 3.0,
            scrollInterpretationMode: .verticalDirectional,
            actionFiringMode: .repeatByThreshold
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollUp, .holdScrollDown],
            configurations: [
                configuration(.holdScrollUp, parameters: parameters),
                configuration(.holdScrollDown, parameters: parameters),
            ],
            timestamp: 8.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 2.0, timestamp: 8.35)),
            [.consume, .fire(.holdScrollUp)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .down, delta: 2.0, timestamp: 8.40)),
            [.consume, .fire(.holdScrollDown)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 8.45)),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .down, delta: 1.0, timestamp: 8.50)),
            []
        )
    }

    func testHoldScrollHorizontalDirectionalIgnoresVerticalMovement() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            scrollInterpretationMode: .horizontalDirectional,
            actionFiringMode: .oncePerHold
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollLeft],
            configurations: [configuration(.holdScrollLeft, parameters: parameters)],
            timestamp: 8.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 8.35)),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .left, delta: 1.0, timestamp: 8.40)),
            [.consume, .fire(.holdScrollLeft)]
        )
    }

    func testHoldScrollAnyDirectionUsesSharedMappingSuppression() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            scrollInterpretationMode: .anyDirection,
            actionFiringMode: .oncePerHold,
            mappingID: "middle-any-scroll"
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdScrollUp, .holdScrollDown, .holdScrollLeft, .holdScrollRight],
            configurations: [
                configuration(.holdScrollUp, parameters: parameters),
                configuration(.holdScrollDown, parameters: parameters),
                configuration(.holdScrollLeft, parameters: parameters),
                configuration(.holdScrollRight, parameters: parameters),
            ],
            timestamp: 8.0
        ))

        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .right, delta: 1.0, timestamp: 8.35)),
            [.consume, .fire(.holdScrollRight)]
        )
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1.0, timestamp: 8.40)),
            [.consume]
        )
    }

    func testHoldScrollLeftAndRightMapHorizontalDirections() {
        let recognizer = recognizer()

        _ = recognizer.handle(buttonDown(availableGestures: [.holdScrollLeft, .holdScrollRight], timestamp: 9.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdDragRight], timestamp: 10.0))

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

    func testHoldDragFastPreHoldMovementContributesAfterHoldThreshold() {
        let recognizer = recognizer()

        _ = recognizer.handle(buttonDown(availableGestures: [.holdDragRight], timestamp: 10.0))
        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 12.0,
                deltaY: 0.0,
                timestamp: 10.10
            )),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 0.1,
                deltaY: 0.0,
                timestamp: 10.35
            )),
            [.consume, .fire(.holdDragRight)]
        )
    }

    func testReleaseTimeHoldDragFiresOnButtonUpWithoutPostThresholdMotion() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 12,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.hold, .holdDragRight],
            configurations: [
                configuration(.hold, parameters: parameters),
                configuration(.holdDragRight, parameters: parameters)
            ],
            timestamp: 10.0
        ))
        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 12.0,
                deltaY: 0.0,
                timestamp: 10.10
            )),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 10.15)),
            [.consume, .cancelTimer, .fire(.holdDragRight)]
        )
    }

    func testReleaseTimeHoldFallbackDoesNotPreemptDragOrScroll() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.20,
            dragDistanceThreshold: 12,
            dragInterpretationMode: .directional
        )

        XCTAssertEqual(
            recognizer.handle(buttonDown(
                availableGestures: [.hold, .holdDragRight, .holdScrollUp],
                configurations: [
                    configuration(.hold, parameters: parameters),
                    configuration(.holdDragRight, parameters: parameters),
                    configuration(.holdScrollUp, parameters: parameters)
                ],
                timestamp: 12.0
            )),
            [.consume]
        )
        XCTAssertEqual(recognizer.handle(.timer(trigger: trigger, timestamp: 12.35)), [])
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 12.50)),
            [.consume, .cancelTimer, .fire(.hold)]
        )
    }

    func testReleaseTimeScrollTakesPrecedenceOverDragAndHold() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.20,
            dragDistanceThreshold: 12,
            scrollActivationThreshold: 1,
            dragInterpretationMode: .directional,
            actionFiringMode: .oncePerHold
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.hold, .holdDragRight, .holdScrollUp],
            configurations: [
                configuration(.hold, parameters: parameters),
                configuration(.holdDragRight, parameters: parameters),
                configuration(.holdScrollUp, parameters: parameters)
            ],
            timestamp: 13.0
        ))
        XCTAssertEqual(
            recognizer.handle(.scroll(trigger: trigger, direction: .up, delta: 1, timestamp: 13.05)),
            [.consume, .fire(.holdScrollUp)]
        )
        XCTAssertEqual(
            recognizer.handle(.drag(trigger: trigger, deltaX: 20, deltaY: 0, timestamp: 13.10)),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 13.20)),
            [.consume, .cancelTimer]
        )
    }

    func testReleaseTimeClickThresholdControlsClickVersusHold() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(clickTimeThreshold: 0.20, dragInterpretationMode: .directional)

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .hold],
            configurations: [
                configuration(.singleClick, parameters: parameters),
                configuration(.hold, parameters: parameters)
            ],
            timestamp: 14.0
        ))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 14.19)),
            [.consume, .cancelTimer, .fire(.singleClick)]
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .hold],
            configurations: [
                configuration(.singleClick, parameters: parameters),
                configuration(.hold, parameters: parameters)
            ],
            timestamp: 15.0
        ))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 15.25)),
            [.consume, .cancelTimer, .fire(.hold)]
        )
    }

    func testReleaseTimeClickThresholdCanBeRaisedForSlowerClicks() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(clickTimeThreshold: 0.45, dragInterpretationMode: .directional)

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .hold],
            configurations: [
                configuration(.singleClick, parameters: parameters),
                configuration(.hold, parameters: parameters)
            ],
            timestamp: 15.0
        ))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 15.35)),
            [.consume, .cancelTimer, .fire(.singleClick)]
        )
    }

    func testReleaseTimeDoubleClickStillDelaysOnlyWhenDoubleClickBindingExists() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(clickTimeThreshold: 0.25, dragInterpretationMode: .directional)

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .doubleClick],
            configurations: [
                configuration(.singleClick, parameters: parameters),
                configuration(.doubleClick, parameters: parameters)
            ],
            timestamp: 16.0
        ))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 16.05)),
            [.consume, .cancelTimer, .scheduleTimer(16.35)]
        )
    }

    func testReleaseTimeClickDoubleClickAndDragCoexist() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 12,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )
        let configurations = [
            configuration(.singleClick, parameters: parameters),
            configuration(.doubleClick, parameters: parameters),
            configuration(.holdDragRight, parameters: parameters),
        ]

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .doubleClick, .holdDragRight],
            configurations: configurations,
            timestamp: 16.0
        ))
        XCTAssertEqual(
            recognizer.handle(.drag(trigger: trigger, deltaX: 4, deltaY: 0, timestamp: 16.03)),
            []
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 16.05)),
            [.consume, .cancelTimer, .scheduleTimer(16.35)]
        )
        XCTAssertEqual(
            recognizer.handle(.timer(trigger: trigger, timestamp: 16.35)),
            [.fire(.singleClick)]
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .doubleClick, .holdDragRight],
            configurations: configurations,
            timestamp: 17.0
        ))
        _ = recognizer.handle(.buttonUp(trigger: trigger, timestamp: 17.05))
        XCTAssertEqual(
            recognizer.handle(buttonDown(
                availableGestures: [.singleClick, .doubleClick, .holdDragRight],
                configurations: configurations,
                timestamp: 17.20
            )),
            [.consume, .cancelTimer]
        )
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 17.25)),
            [.consume, .cancelTimer, .fire(.doubleClick)]
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .doubleClick, .holdDragRight],
            configurations: configurations,
            timestamp: 18.0
        ))
        _ = recognizer.handle(.drag(trigger: trigger, deltaX: 12, deltaY: 0, timestamp: 18.03))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 18.05)),
            [.consume, .cancelTimer, .fire(.holdDragRight)]
        )
    }

    func testAnyDirectionHoldDragFiresWithoutDirectionDominance() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 12,
            directionLockThreshold: 20,
            dragInterpretationMode: .anyDirection,
            mappingID: "any-drag"
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdDragRight],
            configurations: [configuration(.holdDragRight, parameters: parameters)],
            timestamp: 17.0
        ))
        _ = recognizer.handle(.drag(trigger: trigger, deltaX: 12, deltaY: 12, timestamp: 17.05))

        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 17.10)),
            [.consume, .cancelTimer, .fire(.holdDragRight)]
        )
    }

    func testHoldDragUsesConfigurableDistanceThreshold() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(dragDistanceThreshold: 6.0)

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdDragRight],
            configurations: [configuration(.holdDragRight, parameters: parameters)],
            timestamp: 10.0
        ))

        XCTAssertEqual(
            recognizer.handle(.drag(
                trigger: trigger,
                deltaX: 6.0,
                deltaY: 0.0,
                timestamp: 10.35
            )),
            [.consume, .fire(.holdDragRight)]
        )
    }

    func testReleaseTimeDragUsesSavedHighDistanceThreshold() {
        let recognizer = recognizer()
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 120,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )
        let configurations = [
            configuration(.singleClick, parameters: parameters),
            configuration(.holdDragRight, parameters: parameters)
        ]

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .holdDragRight],
            configurations: configurations,
            timestamp: 22.0
        ))
        _ = recognizer.handle(.drag(trigger: trigger, deltaX: 40, deltaY: 0, timestamp: 22.05))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 22.10)),
            [.consume, .cancelTimer, .fire(.singleClick)]
        )

        _ = recognizer.handle(buttonDown(
            availableGestures: [.singleClick, .holdDragRight],
            configurations: configurations,
            timestamp: 23.0
        ))
        _ = recognizer.handle(.drag(trigger: trigger, deltaX: 120, deltaY: 0, timestamp: 23.05))
        XCTAssertEqual(
            recognizer.handle(.buttonUp(trigger: trigger, timestamp: 23.10)),
            [.consume, .cancelTimer, .fire(.holdDragRight)]
        )
    }

    func testHoldDragUsesConfigurableDirectionLockThreshold() {
        let recognizer = recognizer()
        let loose = MouseGestureParameters(directionLockThreshold: 2.0)
        let strict = MouseGestureParameters(directionLockThreshold: 8.0)

        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdDragRight],
            configurations: [configuration(.holdDragRight, parameters: strict)],
            timestamp: 10.0
        ))
        XCTAssertEqual(
            recognizer.handle(.drag(trigger: trigger, deltaX: 12.0, deltaY: 8.0, timestamp: 10.35)),
            []
        )

        _ = recognizer.handle(.buttonUp(trigger: trigger, timestamp: 10.40))
        _ = recognizer.handle(buttonDown(
            availableGestures: [.holdDragRight],
            configurations: [configuration(.holdDragRight, parameters: loose)],
            timestamp: 11.0
        ))
        XCTAssertEqual(
            recognizer.handle(.drag(trigger: trigger, deltaX: 12.0, deltaY: 8.0, timestamp: 11.35)),
            [.consume, .fire(.holdDragRight)]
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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdDragRight], timestamp: 11.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.holdDragRight], timestamp: 12.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: [.singleClick, .hold, .holdScrollUp, .holdDragRight], timestamp: 13.0))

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

        _ = recognizer.handle(buttonDown(availableGestures: availableGestures, timestamp: 10.0))
        return recognizer.handle(.drag(
            trigger: trigger,
            deltaX: deltaX,
            deltaY: deltaY,
            timestamp: 10.35
        ))
    }
}

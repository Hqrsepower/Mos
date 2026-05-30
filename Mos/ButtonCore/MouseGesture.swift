//
//  MouseGesture.swift
//  Mos
//

import Cocoa

enum MouseGestureType: String, Codable, CaseIterable, Equatable {
    case singleClick = "singleClick"
    case doubleClick = "doubleClick"
    case hold = "hold"
    case holdRelease = "holdRelease"
    case holdScrollUp = "holdScrollUp"
    case holdScrollDown = "holdScrollDown"
    case holdScrollLeft = "holdScrollLeft"
    case holdScrollRight = "holdScrollRight"
    case holdDragLeft = "holdDragLeft"
    case holdDragRight = "holdDragRight"
    case holdDragUp = "holdDragUp"
    case holdDragDown = "holdDragDown"
}

enum MouseGestureScrollDirection: Equatable {
    case up
    case down
    case left
    case right

    var gestureType: MouseGestureType {
        switch self {
        case .up: return .holdScrollUp
        case .down: return .holdScrollDown
        case .left: return .holdScrollLeft
        case .right: return .holdScrollRight
        }
    }
}

enum MouseGestureDragDirection: Equatable {
    case left
    case right
    case up
    case down

    var gestureType: MouseGestureType {
        switch self {
        case .left: return .holdDragLeft
        case .right: return .holdDragRight
        case .up: return .holdDragUp
        case .down: return .holdDragDown
        }
    }
}

struct MouseGestureParameters: Codable, Equatable {
    var holdThreshold: TimeInterval?
    var dragDistanceThreshold: Double?
    var directionLockThreshold: Double?
    var scrollActivationThreshold: Double?

    init(
        holdThreshold: TimeInterval? = nil,
        dragDistanceThreshold: Double? = nil,
        directionLockThreshold: Double? = nil,
        scrollActivationThreshold: Double? = nil
    ) {
        self.holdThreshold = holdThreshold
        self.dragDistanceThreshold = dragDistanceThreshold
        self.directionLockThreshold = directionLockThreshold
        self.scrollActivationThreshold = scrollActivationThreshold
    }
}

struct MouseGestureThresholds: Equatable {
    var holdThreshold: TimeInterval
    var dragDistanceThreshold: Double
    var directionLockThreshold: Double
    var scrollActivationThreshold: Double
    var doubleClickInterval: TimeInterval

    static let `default` = MouseGestureThresholds(
        holdThreshold: 0.35,
        dragDistanceThreshold: 12.0,
        directionLockThreshold: 6.0,
        scrollActivationThreshold: 1.0,
        doubleClickInterval: 0.30
    )
}

struct MouseGestureTriggerKey: Hashable {
    let type: EventType
    let code: UInt16
    let modifiers: UInt
}

enum MouseGestureRecognizerEvent {
    case buttonDown(
        trigger: MouseGestureTriggerKey,
        availableGestures: Set<MouseGestureType>,
        timestamp: TimeInterval
    )
    case buttonUp(
        trigger: MouseGestureTriggerKey,
        timestamp: TimeInterval
    )
    case timer(
        trigger: MouseGestureTriggerKey,
        timestamp: TimeInterval
    )
    case scroll(
        trigger: MouseGestureTriggerKey,
        direction: MouseGestureScrollDirection,
        delta: Double,
        timestamp: TimeInterval
    )
    case drag(
        trigger: MouseGestureTriggerKey,
        deltaX: Double,
        deltaY: Double,
        timestamp: TimeInterval
    )
    case cancel(trigger: MouseGestureTriggerKey)
}

enum MouseGestureRecognizerDecision: Equatable {
    case consume
    case fire(MouseGestureType)
    case scheduleTimer(TimeInterval)
    case cancelTimer
}

struct MouseGestureCapturedTrigger: Equatable {
    let triggerEvent: RecordedEvent
    let gestureType: MouseGestureType
    let gestureParameters: MouseGestureParameters?
}

enum MouseGestureCaptureMode: Equatable {
    /// Captures a single click after the double-click interval, or a double-click
    /// immediately after the second release.
    case click
    /// Captures hold as soon as the hold threshold is crossed.
    case hold
    /// Captures hold-and-release only when the button is released after the hold threshold.
    case holdRelease
    /// Captures hold + scroll and infers the scroll direction from the dominant axis.
    case holdScroll
    /// Captures hold + drag and infers the drag direction after distance and direction lock thresholds.
    case holdDrag
}

enum MouseGestureCaptureInput {
    case buttonDown(InputEvent, timestamp: TimeInterval)
    case buttonUp(InputEvent, timestamp: TimeInterval)
    case timer(timestamp: TimeInterval)
    case pointer(deltaX: Double, deltaY: Double, timestamp: TimeInterval)
    case scroll(deltaX: Double, deltaY: Double, timestamp: TimeInterval)
    case cancel
}

enum MouseGestureCaptureState: Equatable {
    case idle
    case armed
    case buttonDown
    case pendingSingleClick(deadline: TimeInterval)
    case held
    case captured(MouseGestureCapturedTrigger)
    case cancelled
}

final class MouseGestureCaptureRecorder {
    private struct ButtonSession {
        var event: RecordedEvent
        var downTime: TimeInterval
        var clickCount: Int
        var dragDeltaX: Double
        var dragDeltaY: Double
    }

    private let mode: MouseGestureCaptureMode
    private let thresholds: MouseGestureThresholds
    private let gestureParameters: MouseGestureParameters?
    private var session: ButtonSession?
    private(set) var state: MouseGestureCaptureState = .idle

    init(
        mode: MouseGestureCaptureMode,
        thresholds: MouseGestureThresholds = .default,
        gestureParameters: MouseGestureParameters? = nil
    ) {
        self.mode = mode
        self.thresholds = thresholds
        self.gestureParameters = gestureParameters
    }

    func start() {
        session = nil
        state = .armed
    }

    func reset() {
        session = nil
        state = .idle
    }

    @discardableResult
    func handle(_ input: MouseGestureCaptureInput) -> MouseGestureCapturedTrigger? {
        switch input {
        case .buttonDown(let event, let timestamp):
            return handleButtonDown(event, timestamp: timestamp)
        case .buttonUp(let event, let timestamp):
            return handleButtonUp(event, timestamp: timestamp)
        case .timer(let timestamp):
            return handleTimer(timestamp: timestamp)
        case .pointer(let deltaX, let deltaY, let timestamp):
            return handlePointer(deltaX: deltaX, deltaY: deltaY, timestamp: timestamp)
        case .scroll(let deltaX, let deltaY, let timestamp):
            return handleScroll(deltaX: deltaX, deltaY: deltaY, timestamp: timestamp)
        case .cancel:
            session = nil
            state = .cancelled
            return nil
        }
    }

    private func handleButtonDown(_ event: InputEvent, timestamp: TimeInterval) -> MouseGestureCapturedTrigger? {
        guard state == .armed || isPendingMatchingClick(event) else { return nil }

        let isSecondClick: Bool
        if case .pendingSingleClick(let deadline) = state {
            isSecondClick = timestamp <= deadline
        } else {
            isSecondClick = false
        }

        session = ButtonSession(
            event: RecordedEvent(from: event),
            downTime: timestamp,
            clickCount: isSecondClick ? 2 : 1,
            dragDeltaX: 0,
            dragDeltaY: 0
        )
        state = .buttonDown
        return nil
    }

    private func handleButtonUp(_ event: InputEvent, timestamp: TimeInterval) -> MouseGestureCapturedTrigger? {
        guard let current = session,
              current.event.matchesInput(event) else {
            return nil
        }

        switch mode {
        case .click:
            if current.clickCount >= 2 {
                return capture(.doubleClick, event: current.event)
            }
            let deadline = timestamp + thresholds.doubleClickInterval
            state = .pendingSingleClick(deadline: deadline)
            return nil

        case .hold:
            if timestamp >= current.downTime + thresholds.holdThreshold {
                return capture(.hold, event: current.event)
            }
            cancelBelowThreshold()
            return nil

        case .holdRelease:
            if state == .held || timestamp >= current.downTime + thresholds.holdThreshold {
                return capture(.holdRelease, event: current.event)
            }
            cancelBelowThreshold()
            return nil

        case .holdScroll, .holdDrag:
            cancelBelowThreshold()
            return nil
        }
    }

    private func handleTimer(timestamp: TimeInterval) -> MouseGestureCapturedTrigger? {
        guard let current = session else { return nil }

        switch mode {
        case .click:
            guard case .pendingSingleClick(let deadline) = state,
                  timestamp >= deadline else {
                return nil
            }
            return capture(.singleClick, event: current.event)

        case .hold:
            guard timestamp >= current.downTime + thresholds.holdThreshold else { return nil }
            return capture(.hold, event: current.event)

        case .holdRelease, .holdScroll, .holdDrag:
            guard timestamp >= current.downTime + thresholds.holdThreshold else { return nil }
            state = .held
            return nil
        }
    }

    private func handlePointer(
        deltaX: Double,
        deltaY: Double,
        timestamp: TimeInterval
    ) -> MouseGestureCapturedTrigger? {
        guard mode == .holdDrag,
              var current = session,
              timestamp >= current.downTime + thresholds.holdThreshold else {
            return nil
        }

        current.dragDeltaX += deltaX
        current.dragDeltaY += deltaY
        session = current
        guard let direction = resolvedDragDirection(
            deltaX: current.dragDeltaX,
            deltaY: current.dragDeltaY
        ) else {
            return nil
        }
        return capture(direction.gestureType, event: current.event)
    }

    private func handleScroll(
        deltaX: Double,
        deltaY: Double,
        timestamp: TimeInterval
    ) -> MouseGestureCapturedTrigger? {
        guard mode == .holdScroll,
              let current = session,
              timestamp >= current.downTime + thresholds.holdThreshold,
              let direction = resolvedScrollDirection(deltaX: deltaX, deltaY: deltaY) else {
            return nil
        }
        return capture(direction.gestureType, event: current.event)
    }

    private func capture(
        _ gestureType: MouseGestureType,
        event: RecordedEvent
    ) -> MouseGestureCapturedTrigger {
        let captured = MouseGestureCapturedTrigger(
            triggerEvent: event,
            gestureType: gestureType,
            gestureParameters: gestureParameters
        )
        session = nil
        state = .captured(captured)
        return captured
    }

    private func cancelBelowThreshold() {
        session = nil
        state = .cancelled
    }

    private func isPendingMatchingClick(_ event: InputEvent) -> Bool {
        guard mode == .click,
              case .pendingSingleClick = state,
              let current = session else {
            return false
        }
        return current.event.matchesInput(event)
    }

    private func resolvedScrollDirection(deltaX: Double, deltaY: Double) -> MouseGestureScrollDirection? {
        let absX = abs(deltaX)
        let absY = abs(deltaY)
        guard max(absX, absY) >= thresholds.scrollActivationThreshold else {
            return nil
        }
        if absY >= absX {
            return deltaY >= 0 ? .up : .down
        }
        return deltaX >= 0 ? .right : .left
    }

    private func resolvedDragDirection(deltaX: Double, deltaY: Double) -> MouseGestureDragDirection? {
        let absX = abs(deltaX)
        let absY = abs(deltaY)
        let dominantDistance = max(absX, absY)

        guard dominantDistance >= thresholds.dragDistanceThreshold,
              abs(absX - absY) >= thresholds.directionLockThreshold else {
            return nil
        }

        if absX > absY {
            return deltaX < 0 ? .left : .right
        }
        return deltaY < 0 ? .down : .up
    }
}

final class MouseGestureRecognizer {
    private struct Session {
        var availableGestures: Set<MouseGestureType>
        var isDown: Bool
        var downTime: TimeInterval
        var clickCount: Int
        var holdFired: Bool
        var dragFired: Bool
        var dragDeltaX: Double
        var dragDeltaY: Double
        var pendingSingleClickDeadline: TimeInterval?
    }

    private var sessions: [MouseGestureTriggerKey: Session] = [:]
    var thresholds: MouseGestureThresholds

    init(thresholds: MouseGestureThresholds = .default) {
        self.thresholds = thresholds
    }

    func reset() {
        sessions.removeAll()
    }

    func handle(_ event: MouseGestureRecognizerEvent) -> [MouseGestureRecognizerDecision] {
        switch event {
        case .buttonDown(let trigger, let availableGestures, let timestamp):
            return handleButtonDown(
                trigger: trigger,
                availableGestures: availableGestures,
                timestamp: timestamp
            )
        case .buttonUp(let trigger, let timestamp):
            return handleButtonUp(trigger: trigger, timestamp: timestamp)
        case .timer(let trigger, let timestamp):
            return handleTimer(trigger: trigger, timestamp: timestamp)
        case .scroll(let trigger, let direction, let delta, let timestamp):
            return handleScroll(
                trigger: trigger,
                direction: direction,
                delta: delta,
                timestamp: timestamp
            )
        case .drag(let trigger, let deltaX, let deltaY, let timestamp):
            return handleDrag(
                trigger: trigger,
                deltaX: deltaX,
                deltaY: deltaY,
                timestamp: timestamp
            )
        case .cancel(let trigger):
            sessions.removeValue(forKey: trigger)
            return [.cancelTimer]
        }
    }

    private func handleButtonDown(
        trigger: MouseGestureTriggerKey,
        availableGestures: Set<MouseGestureType>,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        var decisions: [MouseGestureRecognizerDecision] = [.consume]
        let previous = sessions[trigger]
        let isSecondClick = previous?.pendingSingleClickDeadline.map { timestamp <= $0 } ?? false

        if isSecondClick {
            decisions.append(.cancelTimer)
        }

        sessions[trigger] = Session(
            availableGestures: availableGestures,
            isDown: true,
            downTime: timestamp,
            clickCount: isSecondClick ? 2 : 1,
            holdFired: false,
            dragFired: false,
            dragDeltaX: 0.0,
            dragDeltaY: 0.0,
            pendingSingleClickDeadline: nil
        )

        if availableGestures.contains(.hold) || availableGestures.contains(.holdRelease) {
            decisions.append(.scheduleTimer(timestamp + thresholds.holdThreshold))
        }
        return decisions
    }

    private func handleButtonUp(
        trigger: MouseGestureTriggerKey,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        guard var session = sessions[trigger] else {
            return []
        }

        session.isDown = false
        sessions[trigger] = session

        if session.holdFired || session.dragFired {
            sessions.removeValue(forKey: trigger)
            if session.holdFired && !session.dragFired && session.availableGestures.contains(.holdRelease) {
                return [.consume, .cancelTimer, .fire(.holdRelease)]
            }
            return [.consume, .cancelTimer]
        }

        if session.clickCount >= 2 && session.availableGestures.contains(.doubleClick) {
            sessions.removeValue(forKey: trigger)
            return [.consume, .cancelTimer, .fire(.doubleClick)]
        }

        guard session.availableGestures.contains(.singleClick) else {
            sessions.removeValue(forKey: trigger)
            return [.consume, .cancelTimer]
        }

        if session.availableGestures.contains(.doubleClick) {
            let deadline = timestamp + thresholds.doubleClickInterval
            session.pendingSingleClickDeadline = deadline
            sessions[trigger] = session
            return [.consume, .cancelTimer, .scheduleTimer(deadline)]
        }

        sessions.removeValue(forKey: trigger)
        return [.consume, .cancelTimer, .fire(.singleClick)]
    }

    private func handleTimer(
        trigger: MouseGestureTriggerKey,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        guard var session = sessions[trigger] else {
            return []
        }

        if let deadline = session.pendingSingleClickDeadline, timestamp >= deadline {
            sessions.removeValue(forKey: trigger)
            return [.fire(.singleClick)]
        }

        guard session.isDown,
              !session.holdFired,
              timestamp >= session.downTime + thresholds.holdThreshold,
              session.availableGestures.contains(.hold) || session.availableGestures.contains(.holdRelease) else {
            return []
        }

        session.holdFired = true
        sessions[trigger] = session
        if session.availableGestures.contains(.hold) {
            return [.fire(.hold)]
        }
        return [.consume]
    }

    private func handleScroll(
        trigger: MouseGestureTriggerKey,
        direction: MouseGestureScrollDirection,
        delta: Double,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        guard var session = sessions[trigger],
              session.isDown,
              delta.magnitude >= thresholds.scrollActivationThreshold,
              timestamp >= session.downTime + thresholds.holdThreshold else {
            return []
        }

        let gestureType = direction.gestureType
        guard session.availableGestures.contains(gestureType) else {
            return []
        }

        session.holdFired = true
        sessions[trigger] = session
        return [.consume, .fire(gestureType)]
    }

    private func handleDrag(
        trigger: MouseGestureTriggerKey,
        deltaX: Double,
        deltaY: Double,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        guard var session = sessions[trigger],
              session.isDown,
              !session.dragFired else {
            return []
        }

        session.dragDeltaX += deltaX
        session.dragDeltaY += deltaY
        sessions[trigger] = session

        guard timestamp >= session.downTime + thresholds.holdThreshold,
              let direction = resolvedDragDirection(
                deltaX: session.dragDeltaX,
                deltaY: session.dragDeltaY
              ) else {
            return []
        }

        let gestureType = direction.gestureType
        guard session.availableGestures.contains(gestureType) else {
            return []
        }

        session.dragFired = true
        session.holdFired = true
        sessions[trigger] = session
        return [.consume, .fire(gestureType)]
    }

    private func resolvedDragDirection(deltaX: Double, deltaY: Double) -> MouseGestureDragDirection? {
        let absX = abs(deltaX)
        let absY = abs(deltaY)
        let dominantDistance = max(absX, absY)

        guard dominantDistance >= thresholds.dragDistanceThreshold,
              abs(absX - absY) >= thresholds.directionLockThreshold else {
            return nil
        }

        if absX > absY {
            return deltaX < 0 ? .left : .right
        }
        return deltaY < 0 ? .down : .up
    }
}

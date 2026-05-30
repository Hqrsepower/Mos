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

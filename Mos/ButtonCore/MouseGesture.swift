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

enum MouseGestureScrollInterpretationMode: String, Codable, Equatable {
    case verticalDirectional
    case horizontalDirectional
    case anyDirection
}

enum MouseGestureDragInterpretationMode: String, Codable, Equatable {
    case directional
    case anyDirection
}

enum MouseGestureActionFiringMode: String, Codable, Equatable {
    case oncePerHold
    case repeatByThreshold
}

struct MouseGestureParameters: Codable, Equatable {
    var holdThreshold: TimeInterval?
    var clickTimeThreshold: TimeInterval?
    var dragDistanceThreshold: Double?
    var directionLockThreshold: Double?
    var scrollActivationThreshold: Double?
    var scrollRepeatThreshold: Double?
    var scrollCooldown: TimeInterval?
    var scrollInterpretationMode: MouseGestureScrollInterpretationMode?
    var dragInterpretationMode: MouseGestureDragInterpretationMode?
    var actionFiringMode: MouseGestureActionFiringMode?
    var mappingID: String?

    init(
        holdThreshold: TimeInterval? = nil,
        clickTimeThreshold: TimeInterval? = nil,
        dragDistanceThreshold: Double? = nil,
        directionLockThreshold: Double? = nil,
        scrollActivationThreshold: Double? = nil,
        scrollRepeatThreshold: Double? = nil,
        scrollCooldown: TimeInterval? = nil,
        scrollInterpretationMode: MouseGestureScrollInterpretationMode? = nil,
        dragInterpretationMode: MouseGestureDragInterpretationMode? = nil,
        actionFiringMode: MouseGestureActionFiringMode? = nil,
        mappingID: String? = nil
    ) {
        self.holdThreshold = holdThreshold
        self.clickTimeThreshold = clickTimeThreshold
        self.dragDistanceThreshold = dragDistanceThreshold
        self.directionLockThreshold = directionLockThreshold
        self.scrollActivationThreshold = scrollActivationThreshold
        self.scrollRepeatThreshold = scrollRepeatThreshold
        self.scrollCooldown = scrollCooldown
        self.scrollInterpretationMode = scrollInterpretationMode
        self.dragInterpretationMode = dragInterpretationMode
        self.actionFiringMode = actionFiringMode
        self.mappingID = mappingID
    }

    mutating func applyNonNilValues(from other: MouseGestureParameters) {
        if let value = other.holdThreshold { holdThreshold = value }
        if let value = other.clickTimeThreshold { clickTimeThreshold = value }
        if let value = other.dragDistanceThreshold { dragDistanceThreshold = value }
        if let value = other.directionLockThreshold { directionLockThreshold = value }
        if let value = other.scrollActivationThreshold { scrollActivationThreshold = value }
        if let value = other.scrollRepeatThreshold { scrollRepeatThreshold = value }
        if let value = other.scrollCooldown { scrollCooldown = value }
        if let value = other.scrollInterpretationMode { scrollInterpretationMode = value }
        if let value = other.dragInterpretationMode { dragInterpretationMode = value }
        if let value = other.actionFiringMode { actionFiringMode = value }
        if let value = other.mappingID { mappingID = value }
    }
}

struct MouseGestureThresholds: Equatable {
    var holdThreshold: TimeInterval
    var clickTimeThreshold: TimeInterval
    var dragDistanceThreshold: Double
    var directionLockThreshold: Double
    var scrollActivationThreshold: Double
    var doubleClickInterval: TimeInterval

    init(
        holdThreshold: TimeInterval,
        clickTimeThreshold: TimeInterval? = nil,
        dragDistanceThreshold: Double,
        directionLockThreshold: Double,
        scrollActivationThreshold: Double,
        doubleClickInterval: TimeInterval
    ) {
        self.holdThreshold = holdThreshold
        self.clickTimeThreshold = clickTimeThreshold ?? holdThreshold
        self.dragDistanceThreshold = dragDistanceThreshold
        self.directionLockThreshold = directionLockThreshold
        self.scrollActivationThreshold = scrollActivationThreshold
        self.doubleClickInterval = doubleClickInterval
    }

    static let `default` = MouseGestureThresholds(
        holdThreshold: 0.35,
        clickTimeThreshold: 0.25,
        dragDistanceThreshold: 12.0,
        directionLockThreshold: 6.0,
        scrollActivationThreshold: 1.0,
        doubleClickInterval: 0.30
    )
}

struct MouseGestureBindingConfiguration: Equatable {
    let gestureType: MouseGestureType
    let parameters: MouseGestureParameters?
}

enum MouseGestureMappingSlot: String, CaseIterable, Equatable {
    case dragLeft
    case dragRight
    case dragUp
    case dragDown
    case dragAny
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight
    case scrollAny

    var gestureType: MouseGestureType {
        switch self {
        case .dragLeft: return .holdDragLeft
        case .dragRight: return .holdDragRight
        case .dragUp: return .holdDragUp
        case .dragDown: return .holdDragDown
        case .dragAny: return .holdDragRight
        case .scrollUp, .scrollAny: return .holdScrollUp
        case .scrollDown: return .holdScrollDown
        case .scrollLeft: return .holdScrollLeft
        case .scrollRight: return .holdScrollRight
        }
    }

    static func slot(for gestureType: MouseGestureType) -> MouseGestureMappingSlot? {
        switch gestureType {
        case .holdDragLeft: return .dragLeft
        case .holdDragRight: return .dragRight
        case .holdDragUp: return .dragUp
        case .holdDragDown: return .dragDown
        case .holdScrollUp: return .scrollUp
        case .holdScrollDown: return .scrollDown
        case .holdScrollLeft: return .scrollLeft
        case .holdScrollRight: return .scrollRight
        default: return nil
        }
    }

    var isDrag: Bool {
        switch self {
        case .dragLeft, .dragRight, .dragUp, .dragDown, .dragAny:
            return true
        default:
            return false
        }
    }
}

struct MouseGestureMappingAction: Equatable {
    var systemShortcutName: String
    var openTarget: OpenTargetPayload?

    static let unbound = MouseGestureMappingAction(systemShortcutName: "", openTarget: nil)

    var isBound: Bool {
        openTarget != nil || !systemShortcutName.isEmpty
    }

    init(systemShortcutName: String = "", openTarget: OpenTargetPayload? = nil) {
        self.systemShortcutName = systemShortcutName
        self.openTarget = openTarget
    }
}

struct MouseGestureButtonMapping: Equatable {
    var triggerEvent: RecordedEvent
    var mappingID: String
    var parameters: MouseGestureParameters
    var actions: [MouseGestureMappingSlot: MouseGestureMappingAction]

    static func defaultParameters(mappingID: String = UUID().uuidString) -> MouseGestureParameters {
        MouseGestureParameters(
            holdThreshold: MouseGestureThresholds.default.holdThreshold,
            clickTimeThreshold: MouseGestureThresholds.default.clickTimeThreshold,
            dragDistanceThreshold: MouseGestureThresholds.default.dragDistanceThreshold,
            directionLockThreshold: MouseGestureThresholds.default.directionLockThreshold,
            scrollActivationThreshold: MouseGestureThresholds.default.scrollActivationThreshold,
            scrollRepeatThreshold: 3.0,
            scrollCooldown: nil,
            scrollInterpretationMode: .verticalDirectional,
            dragInterpretationMode: .directional,
            actionFiringMode: .oncePerHold,
            mappingID: mappingID
        )
    }

    init(
        triggerEvent: RecordedEvent,
        mappingID: String = UUID().uuidString,
        parameters: MouseGestureParameters? = nil,
        actions: [MouseGestureMappingSlot: MouseGestureMappingAction] = [:]
    ) {
        self.triggerEvent = triggerEvent
        self.mappingID = mappingID
        var resolvedParameters = parameters ?? Self.defaultParameters(mappingID: mappingID)
        resolvedParameters.mappingID = mappingID
        self.parameters = resolvedParameters
        self.actions = actions
    }

    static func reconstruct(triggerEvent: RecordedEvent, from bindings: [ButtonBinding]) -> MouseGestureButtonMapping {
        let sameTrigger = bindings.filter { binding in
            samePhysicalTrigger(binding.triggerEvent, triggerEvent)
        }
        let related = sameTrigger.filter { binding in
            samePhysicalTrigger(binding.triggerEvent, triggerEvent) &&
                MouseGestureMappingSlot.slot(for: binding.effectiveGestureType) != nil
        }
        let mappingID = related.compactMap(\.gestureParameters?.mappingID).first ??
            sameTrigger.compactMap(\.gestureParameters?.mappingID).first ??
            UUID().uuidString
        let parameters = mergedParameters(from: sameTrigger, mappingID: mappingID)
        var actions: [MouseGestureMappingSlot: MouseGestureMappingAction] = [:]

        for binding in related {
            guard let slot = MouseGestureMappingSlot.slot(for: binding.effectiveGestureType) else { continue }
            let action = MouseGestureMappingAction(
                systemShortcutName: binding.systemShortcutName,
                openTarget: binding.openTarget
            )
            actions[slot] = action
            if !slot.isDrag,
               binding.gestureParameters?.scrollInterpretationMode == .anyDirection {
                actions[.scrollAny] = action
            }
            if slot.isDrag,
               binding.gestureParameters?.dragInterpretationMode == .anyDirection {
                actions[.dragAny] = action
            }
        }

        return MouseGestureButtonMapping(
            triggerEvent: triggerEvent,
            mappingID: mappingID,
            parameters: parameters,
            actions: actions
        )
    }

    func applying(to existing: [ButtonBinding]) -> [ButtonBinding] {
        let removeGestures: Set<MouseGestureType> = [
            .holdDragLeft, .holdDragRight, .holdDragUp, .holdDragDown,
            .holdScrollUp, .holdScrollDown, .holdScrollLeft, .holdScrollRight,
        ]
        var mappingParameters = parameters
        mappingParameters.mappingID = mappingID
        var result = existing.compactMap { binding -> ButtonBinding? in
            guard Self.samePhysicalTrigger(binding.triggerEvent, triggerEvent) else {
                return binding
            }
            guard !removeGestures.contains(binding.effectiveGestureType) else {
                return nil
            }
            return binding.withGestureParameters(mappingParameters)
        }

        let createdAt = Date()
        for (slot, action) in actions where action.isBound {
            guard shouldPersist(slot: slot) else { continue }
            if slot == .scrollAny {
                for gestureType in [MouseGestureType.holdScrollUp, .holdScrollDown, .holdScrollLeft, .holdScrollRight] {
                    result.append(binding(gestureType: gestureType, action: action, createdAt: createdAt))
                }
            } else if slot == .dragAny {
                for gestureType in [MouseGestureType.holdDragLeft, .holdDragRight, .holdDragUp, .holdDragDown] {
                    result.append(binding(gestureType: gestureType, action: action, createdAt: createdAt))
                }
            } else {
                result.append(binding(gestureType: slot.gestureType, action: action, createdAt: createdAt))
            }
        }
        return result
    }

    private static func mergedParameters(
        from bindings: [ButtonBinding],
        mappingID: String
    ) -> MouseGestureParameters {
        var merged = defaultParameters(mappingID: mappingID)
        let candidates = bindings
            .compactMap(\.gestureParameters)
            .sorted { lhs, rhs in
                (lhs.mappingID == mappingID ? 1 : 0) < (rhs.mappingID == mappingID ? 1 : 0)
            }
        for parameters in candidates {
            merged.applyNonNilValues(from: parameters)
        }
        merged.mappingID = mappingID
        return merged
    }

    private func shouldPersist(slot: MouseGestureMappingSlot) -> Bool {
        if slot.isDrag {
            switch parameters.dragInterpretationMode ?? .directional {
            case .directional:
                return slot == .dragLeft || slot == .dragRight || slot == .dragUp || slot == .dragDown
            case .anyDirection:
                return slot == .dragAny
            }
        }
        switch parameters.scrollInterpretationMode ?? .verticalDirectional {
        case .verticalDirectional:
            return slot == .scrollUp || slot == .scrollDown
        case .horizontalDirectional:
            return slot == .scrollLeft || slot == .scrollRight
        case .anyDirection:
            return slot == .scrollAny
        }
    }

    private func binding(
        gestureType: MouseGestureType,
        action: MouseGestureMappingAction,
        createdAt: Date
    ) -> ButtonBinding {
        var bindingParameters = parameters
        bindingParameters.mappingID = mappingID
        if let payload = action.openTarget {
            return ButtonBinding(
                triggerEvent: triggerEvent,
                openTarget: payload,
                isEnabled: true,
                createdAt: createdAt,
                gestureType: gestureType,
                gestureParameters: bindingParameters
            )
        }
        return ButtonBinding(
            triggerEvent: triggerEvent,
            systemShortcutName: action.systemShortcutName,
            isEnabled: true,
            createdAt: createdAt,
            gestureType: gestureType,
            gestureParameters: bindingParameters
        )
    }

    static func samePhysicalTrigger(_ lhs: RecordedEvent, _ rhs: RecordedEvent) -> Bool {
        lhs.type == rhs.type &&
            lhs.code == rhs.code &&
            lhs.modifiers == rhs.modifiers &&
            lhs.deviceFilter == rhs.deviceFilter
    }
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
        configurations: [MouseGestureBindingConfiguration],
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
    /// Infers click, double-click, hold, hold + scroll, or hold + drag without
    /// exposing hold-and-release as a new capture path.
    case automatic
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
        var scrollDeltaX: Double
        var scrollDeltaY: Double
    }

    private let mode: MouseGestureCaptureMode
    private let thresholds: MouseGestureThresholds
    private let gestureParameters: MouseGestureParameters?
    private let capturesDoubleClick: Bool
    private var session: ButtonSession?
    private(set) var state: MouseGestureCaptureState = .idle

    init(
        mode: MouseGestureCaptureMode,
        thresholds: MouseGestureThresholds = .default,
        gestureParameters: MouseGestureParameters? = nil,
        capturesDoubleClick: Bool = true
    ) {
        self.mode = mode
        self.thresholds = thresholds
        self.gestureParameters = gestureParameters
        self.capturesDoubleClick = capturesDoubleClick
    }

    func start() {
        session = nil
        state = .armed
    }

    func arm() {
        start()
    }

    func retry() {
        start()
    }

    func reset() {
        session = nil
        state = .idle
    }

    func cancel() {
        session = nil
        state = .cancelled
    }

    func confirmCapturedTrigger() -> MouseGestureCapturedTrigger? {
        guard case .captured(let captured) = state else { return nil }
        return captured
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
            cancel()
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
            dragDeltaY: 0,
            scrollDeltaX: 0,
            scrollDeltaY: 0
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
        case .automatic:
            if let direction = resolvedDragDirection(
                deltaX: current.dragDeltaX,
                deltaY: current.dragDeltaY
            ) {
                return capture(direction.gestureType, event: current.event)
            }
            if timestamp - current.downTime <= clickTimeThreshold {
                if current.clickCount >= 2, capturesDoubleClick {
                    return capture(.doubleClick, event: current.event)
                }
                if capturesDoubleClick {
                    let deadline = timestamp + thresholds.doubleClickInterval
                    state = .pendingSingleClick(deadline: deadline)
                    return nil
                }
                return capture(.singleClick, event: current.event)
            }
            return capture(.hold, event: current.event)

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
        case .automatic:
            guard case .pendingSingleClick(let deadline) = state,
                  timestamp >= deadline else {
                return nil
            }
            return capture(.singleClick, event: current.event)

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
        guard (mode == .holdDrag || mode == .automatic),
              var current = session else {
            return nil
        }

        current.dragDeltaX += deltaX
        current.dragDeltaY += deltaY
        session = current
        guard mode == .holdDrag else {
            return nil
        }
        guard timestamp >= current.downTime + thresholds.holdThreshold else {
            return nil
        }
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
        guard (mode == .holdScroll || mode == .automatic),
              var current = session else {
            return nil
        }
        current.scrollDeltaX += deltaX
        current.scrollDeltaY += deltaY
        session = current
        let requiresHoldThreshold = mode == .holdScroll
        guard (!requiresHoldThreshold || timestamp >= current.downTime + thresholds.holdThreshold),
              let direction = resolvedScrollDirection(deltaX: current.scrollDeltaX, deltaY: current.scrollDeltaY) else {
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
        guard (mode == .click || mode == .automatic),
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

        guard dominantDistance >= thresholds.dragDistanceThreshold else {
            return nil
        }

        if gestureParameters?.dragInterpretationMode != .anyDirection,
           abs(absX - absY) < thresholds.directionLockThreshold {
            return nil
        }

        if absX > absY {
            return deltaX < 0 ? .left : .right
        }
        return deltaY < 0 ? .down : .up
    }

    private var clickTimeThreshold: TimeInterval {
        gestureParameters?.clickTimeThreshold ?? thresholds.clickTimeThreshold
    }
}

final class MouseGestureRecognizer {
    private struct Session {
        var availableGestures: Set<MouseGestureType>
        var configurations: [MouseGestureBindingConfiguration]
        var isDown: Bool
        var downTime: TimeInterval
        var clickCount: Int
        var holdFired: Bool
        var dragFired: Bool
        var dragDeltaX: Double
        var dragDeltaY: Double
        var scrollAccumulators: [ScrollDispatchKey: Double]
        var scrollCooldownDeadlines: [ScrollDispatchKey: TimeInterval]
        var firedScrollMappings: Set<ScrollDispatchKey>
        var pendingSingleClickDeadline: TimeInterval?
    }

    private struct ScrollDispatchKey: Hashable {
        let value: String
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
        case .buttonDown(let trigger, let availableGestures, let configurations, let timestamp):
            return handleButtonDown(
                trigger: trigger,
                availableGestures: availableGestures,
                configurations: configurations,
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
        configurations: [MouseGestureBindingConfiguration],
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        var decisions: [MouseGestureRecognizerDecision] = [.consume]
        let previous = sessions[trigger]
        let isSecondClick = previous?.pendingSingleClickDeadline.map { timestamp <= $0 } ?? false

        if isSecondClick {
            decisions.append(.cancelTimer)
        }

        let newSession = Session(
            availableGestures: availableGestures,
            configurations: configurations,
            isDown: true,
            downTime: timestamp,
            clickCount: isSecondClick ? 2 : 1,
            holdFired: false,
            dragFired: false,
            dragDeltaX: 0.0,
            dragDeltaY: 0.0,
            scrollAccumulators: [:],
            scrollCooldownDeadlines: [:],
            firedScrollMappings: [],
            pendingSingleClickDeadline: nil
        )
        sessions[trigger] = newSession

        if (availableGestures.contains(.hold) && !usesReleaseTimeResolution(newSession)) ||
            availableGestures.contains(.holdRelease) {
            decisions.append(.scheduleTimer(timestamp + holdThreshold(for: newSession)))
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

        if usesReleaseTimeResolution(session),
           let configuration = resolvedDragConfiguration(
            session: session,
            deltaX: session.dragDeltaX,
            deltaY: session.dragDeltaY
           ) {
            sessions.removeValue(forKey: trigger)
            return [.consume, .cancelTimer, .fire(configuration.gestureType)]
        }

        if session.clickCount >= 2 && session.availableGestures.contains(.doubleClick) {
            sessions.removeValue(forKey: trigger)
            return [.consume, .cancelTimer, .fire(.doubleClick)]
        }

        let withinClickThreshold = timestamp - session.downTime <= clickTimeThreshold(for: session)
        if !withinClickThreshold,
           usesReleaseTimeResolution(session),
           session.availableGestures.contains(.hold) {
            sessions.removeValue(forKey: trigger)
            return [.consume, .cancelTimer, .fire(.hold)]
        }

        guard session.availableGestures.contains(.singleClick),
              withinClickThreshold || !usesReleaseTimeResolution(session) else {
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
              !usesReleaseTimeResolution(session),
              timestamp >= session.downTime + holdThreshold(for: session),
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
              session.isDown else {
            return []
        }

        guard usesReleaseTimeResolution(session) ||
              timestamp >= session.downTime + holdThreshold(for: session) else {
            return []
        }

        let decisions = scrollDecisions(
            session: &session,
            direction: direction,
            delta: delta,
            timestamp: timestamp
        )
        sessions[trigger] = session
        return decisions
    }

    private func handleDrag(
        trigger: MouseGestureTriggerKey,
        deltaX: Double,
        deltaY: Double,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        guard var session = sessions[trigger],
              session.isDown,
              !session.dragFired,
              !session.holdFired else {
            return []
        }

        session.dragDeltaX += deltaX
        session.dragDeltaY += deltaY
        sessions[trigger] = session

        guard !usesReleaseTimeResolution(session) else {
            return []
        }

        guard timestamp >= session.downTime + holdThreshold(for: session),
              let configuration = resolvedDragConfiguration(
                session: session,
                deltaX: session.dragDeltaX,
                deltaY: session.dragDeltaY
              ) else {
            return []
        }

        session.dragFired = true
        session.holdFired = true
        sessions[trigger] = session
        return [.consume, .fire(configuration.gestureType)]
    }

    private func scrollDecisions(
        session: inout Session,
        direction: MouseGestureScrollDirection,
        delta: Double,
        timestamp: TimeInterval
    ) -> [MouseGestureRecognizerDecision] {
        let candidates = scrollConfigurations(for: direction, in: session)
        guard !candidates.isEmpty else {
            return []
        }

        for configuration in candidates {
            let magnitude = abs(delta)
            let activationThreshold = scrollActivationThreshold(for: configuration)
            let key = scrollDispatchKey(for: configuration)
            let activationMagnitude: Double
            if usesReleaseTimeResolution(session) {
                activationMagnitude = (session.scrollAccumulators[key] ?? 0.0) + magnitude
            } else {
                activationMagnitude = magnitude
            }

            switch configuration.parameters?.actionFiringMode {
            case .oncePerHold:
                if session.firedScrollMappings.contains(key) {
                    return [.consume]
                }
                guard activationMagnitude >= activationThreshold else {
                    if usesReleaseTimeResolution(session) {
                        session.scrollAccumulators[key] = activationMagnitude
                    }
                    continue
                }
                session.firedScrollMappings.insert(key)
                session.scrollAccumulators[key] = 0
                session.holdFired = true
                return [.consume, .fire(configuration.gestureType)]

            case .repeatByThreshold:
                let accumulated = (session.scrollAccumulators[key] ?? 0.0) + magnitude
                if let cooldownDeadline = session.scrollCooldownDeadlines[key],
                   timestamp < cooldownDeadline {
                    return [.consume]
                }
                let repeatThreshold = scrollRepeatThreshold(for: configuration)
                let hasActivated = session.firedScrollMappings.contains(key)
                let requiredThreshold = hasActivated ? repeatThreshold : activationThreshold
                guard accumulated >= requiredThreshold else {
                    session.scrollAccumulators[key] = accumulated
                    continue
                }
                let overflow = accumulated - requiredThreshold
                let repeatSteps = hasActivated ? Int(accumulated / repeatThreshold) : Int(overflow / repeatThreshold) + 1
                let steps = min(repeatSteps, 8)
                let consumed = hasActivated ? Double(steps) * repeatThreshold : activationThreshold + (Double(steps - 1) * repeatThreshold)
                session.scrollAccumulators[key] = accumulated - consumed
                guard steps > 0 else {
                    return []
                }
                session.firedScrollMappings.insert(key)
                if let cooldown = configuration.parameters?.scrollCooldown, cooldown > 0 {
                    session.scrollCooldownDeadlines[key] = timestamp + cooldown
                }
                session.holdFired = true
                return [.consume] + Array(repeating: .fire(configuration.gestureType), count: steps)

            case nil:
                guard activationMagnitude >= activationThreshold else {
                    if usesReleaseTimeResolution(session) {
                        session.scrollAccumulators[key] = activationMagnitude
                    }
                    continue
                }
                session.scrollAccumulators[key] = 0
                session.holdFired = true
                return [.consume, .fire(configuration.gestureType)]
            }
        }

        return []
    }

    private func scrollConfigurations(
        for direction: MouseGestureScrollDirection,
        in session: Session
    ) -> [MouseGestureBindingConfiguration] {
        let exactGestureType = direction.gestureType
        let exact = session.configurations.filter { configuration in
            configuration.gestureType == exactGestureType &&
                scrollInterpretationAllows(direction, parameters: configuration.parameters)
        }
        if !exact.isEmpty {
            return exact
        }

        return session.configurations.filter { configuration in
            guard configuration.parameters?.scrollInterpretationMode == .anyDirection,
                  isScrollGesture(configuration.gestureType) else {
                return false
            }
            return session.availableGestures.contains(configuration.gestureType)
        }
    }

    private func scrollInterpretationAllows(
        _ direction: MouseGestureScrollDirection,
        parameters: MouseGestureParameters?
    ) -> Bool {
        switch parameters?.scrollInterpretationMode {
        case .verticalDirectional:
            return direction == .up || direction == .down
        case .horizontalDirectional:
            return direction == .left || direction == .right
        case .anyDirection, nil:
            return true
        }
    }

    private func scrollDispatchKey(for configuration: MouseGestureBindingConfiguration) -> ScrollDispatchKey {
        if let mappingID = configuration.parameters?.mappingID, !mappingID.isEmpty {
            return ScrollDispatchKey(value: "mapping:\(mappingID)")
        }
        if configuration.parameters?.scrollInterpretationMode == .anyDirection {
            return ScrollDispatchKey(value: "any:\(configuration.gestureType.rawValue)")
        }
        return ScrollDispatchKey(value: "gesture:\(configuration.gestureType.rawValue)")
    }

    private func isScrollGesture(_ gestureType: MouseGestureType) -> Bool {
        switch gestureType {
        case .holdScrollUp, .holdScrollDown, .holdScrollLeft, .holdScrollRight:
            return true
        default:
            return false
        }
    }

    private func resolvedDragConfiguration(
        session: Session,
        deltaX: Double,
        deltaY: Double
    ) -> MouseGestureBindingConfiguration? {
        let dragConfigurations = session.configurations.filter { configuration in
            isDragGesture(configuration.gestureType) &&
                session.availableGestures.contains(configuration.gestureType)
        }

        if let anyDirection = dragConfigurations.first(where: { configuration in
            configuration.parameters?.dragInterpretationMode == .anyDirection &&
                dragDistanceMet(deltaX: deltaX, deltaY: deltaY, parameters: configuration.parameters)
        }) {
            return anyDirection
        }

        for configuration in session.configurations where isDragGesture(configuration.gestureType) {
            guard session.availableGestures.contains(configuration.gestureType),
                  resolvedDragDirection(
                    deltaX: deltaX,
                    deltaY: deltaY,
                    parameters: configuration.parameters
                  )?.gestureType == configuration.gestureType else {
                continue
            }
            return configuration
        }
        return nil
    }

    private func isDragGesture(_ gestureType: MouseGestureType) -> Bool {
        switch gestureType {
        case .holdDragLeft, .holdDragRight, .holdDragUp, .holdDragDown:
            return true
        default:
            return false
        }
    }

    private func holdThreshold(for session: Session) -> TimeInterval {
        let configured = session.configurations.compactMap(\.parameters?.holdThreshold).filter { $0 >= 0 }
        return configured.min() ?? thresholds.holdThreshold
    }

    private func clickTimeThreshold(for session: Session) -> TimeInterval {
        let configured = session.configurations.compactMap(\.parameters?.clickTimeThreshold).filter { $0 >= 0 }
        return configured.min() ?? thresholds.clickTimeThreshold
    }

    private func usesReleaseTimeResolution(_ session: Session) -> Bool {
        session.configurations.contains { configuration in
            configuration.parameters?.clickTimeThreshold != nil ||
                configuration.parameters?.dragInterpretationMode != nil
        }
    }

    private func scrollActivationThreshold(for configuration: MouseGestureBindingConfiguration) -> Double {
        max(configuration.parameters?.scrollActivationThreshold ?? thresholds.scrollActivationThreshold, 0.0)
    }

    private func scrollRepeatThreshold(for configuration: MouseGestureBindingConfiguration) -> Double {
        max(configuration.parameters?.scrollRepeatThreshold ?? scrollActivationThreshold(for: configuration), 0.0001)
    }

    private func dragDistanceMet(
        deltaX: Double,
        deltaY: Double,
        parameters: MouseGestureParameters?
    ) -> Bool {
        let dominantDistance = max(abs(deltaX), abs(deltaY))
        let dragDistanceThreshold = parameters?.dragDistanceThreshold ?? thresholds.dragDistanceThreshold
        return dominantDistance >= dragDistanceThreshold
    }

    private func resolvedDragDirection(
        deltaX: Double,
        deltaY: Double,
        parameters: MouseGestureParameters?
    ) -> MouseGestureDragDirection? {
        let absX = abs(deltaX)
        let absY = abs(deltaY)
        let dominantDistance = max(absX, absY)
        let dragDistanceThreshold = parameters?.dragDistanceThreshold ?? thresholds.dragDistanceThreshold
        let directionLockThreshold = parameters?.directionLockThreshold ?? thresholds.directionLockThreshold

        guard dominantDistance >= dragDistanceThreshold else {
            return nil
        }

        if parameters?.dragInterpretationMode != .anyDirection,
           abs(absX - absY) < directionLockThreshold {
            return nil
        }

        if absX > absY {
            return deltaX < 0 ? .left : .right
        }
        return deltaY < 0 ? .down : .up
    }
}

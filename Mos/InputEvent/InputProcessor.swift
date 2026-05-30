//
//  InputProcessor.swift
//  Mos
//  统一事件处理器 - 接收 InputEvent, 匹配 ButtonBinding, 执行动作
//  Created by Mos on 2026/3/16.
//  Copyright © 2026 Caldis. All rights reserved.
//

import Cocoa

// MARK: - InputResult
/// 事件处理结果
enum InputResult: Equatable {
    case consumed     // 事件已处理,不再传递
    case passthrough  // 事件未匹配,继续传递
}

// MARK: - InputProcessor
/// 统一事件处理器
/// 从 ButtonUtils 获取绑定配置, 匹配 InputEvent, 执行 ShortcutExecutor
/// 使用 activeBindings 表跟踪按下中的绑定, 确保 Up 事件正确配对
class InputProcessor {
    static let shared = InputProcessor()
    init() { NSLog("Module initialized: InputProcessor") }

    private static let mosScrollTapReplayMovementTolerance: CGFloat = 8.0

    // MARK: - Active Bindings Table
    /// 跟踪当前按下中的 stateful 动作, 用于 Up 事件配对
    private var activeBindings: [TriggerKey: ActiveBindingSession] = [:]
    private var activeGestureSessions: [TriggerKey: ActiveGestureSession] = [:]
    private var activeHoldGestureBindings: [MouseGestureTriggerKey: ActiveBindingSession] = [:]
    private var gestureTimerWorkItems: [MouseGestureTriggerKey: DispatchWorkItem] = [:]
    private let gestureRecognizer = MouseGestureRecognizer()

    private struct TriggerKey: Hashable {
        let type: EventType
        let code: UInt16
    }

    private struct ActiveBindingSession {
        let action: ResolvedAction
        let mouseSessionID: UUID?
        var mosScrollTapReplay: MosScrollTapReplay?
    }

    private struct ActiveGestureSession {
        let recognizerTrigger: MouseGestureTriggerKey
        let downEvent: InputEvent
        let availableGestures: Set<MouseGestureType>
    }

    struct ScrollGestureResult: Equatable {
        var consumedVertical: Bool
        var consumedHorizontal: Bool

        var consumedAny: Bool {
            consumedVertical || consumedHorizontal
        }
    }

    struct DragGestureResult: Equatable {
        var consumedMotion: Bool
    }

    private struct MosScrollTapReplay {
        let context: MouseTapReplayContext
        /// 仅 CG 鼠标事件设置。HID++/Logi 按键不可靠更新 NSEvent.pressedMouseButtons,
        /// 不能用 AppKit 的物理按钮位图做兜底释放判断。
        let releaseCheckButtonNumber: Int64?
        var didScroll = false
    }

    /// 清空所有活跃绑定和虚拟修饰键状态 (ButtonCore disable 时调用, 防止状态残留)
    func clearActiveBindings() {
        for session in activeBindings.values where session.action.executionMode == .stateful {
            ShortcutExecutor.shared.execute(
                action: session.action,
                phase: .up,
                mouseSessionID: session.mouseSessionID
            )
        }
        for session in activeHoldGestureBindings.values where session.action.executionMode == .stateful {
            ShortcutExecutor.shared.execute(
                action: session.action,
                phase: .up,
                mouseSessionID: session.mouseSessionID
            )
        }
        for workItem in gestureTimerWorkItems.values {
            workItem.cancel()
        }
        activeBindings.removeAll()
        activeGestureSessions.removeAll()
        activeHoldGestureBindings.removeAll()
        gestureTimerWorkItems.removeAll()
        gestureRecognizer.reset()
        activeModifierFlags = 0
        MouseInteractionSessionController.shared.clearAllSessions()
        MouseInteractionSessionController.shared.refreshMotionTapState()
    }

    var hasActiveDragGestureSessions: Bool {
        activeGestureSessions.values.contains { session in
            Self.containsDragGesture(session.availableGestures)
        }
    }

    // MARK: - Virtual Modifier Flags
    /// 当前激活的虚拟修饰键 flags (从 activeBindings 中所有自定义修饰键绑定动态派生)
    /// ButtonCore 回调读取此值, 注入到 passthrough 的键盘事件中
    private(set) var activeModifierFlags: UInt64 = 0

    /// 从 activeBindings 表重新计算 activeModifierFlags
    private func recomputeActiveModifierFlags() {
        var flags: UInt64 = 0
        for session in activeBindings.values {
            guard case let .customKey(code, modifiers) = session.action,
                  KeyCode.modifierKeys.contains(code) else { continue }
            flags |= modifiers | KeyCode.getKeyMask(code).rawValue
        }
        activeModifierFlags = flags
        MouseInteractionSessionController.shared.refreshMotionTapState()
    }

    /// 合并当前物理修饰键与虚拟修饰键, 供 synthetic / rewritten 事件复用
    func combinedModifierFlags(physicalModifiers: CGEventFlags? = nil) -> CGEventFlags {
        let physicalFlags = physicalModifiers ?? CGEventSource.flagsState(.combinedSessionState)
        return CGEventFlags(rawValue: physicalFlags.rawValue | activeModifierFlags)
    }

    /// 处理输入事件
    /// - Parameter event: 统一输入事件
    /// - Returns: .consumed 表示事件已处理, .passthrough 表示未匹配
    func process(_ event: InputEvent) -> InputResult {
        updateGestureRecognizerThresholds()
        let key = TriggerKey(type: event.type, code: event.code)

        if event.phase == .up {
            if let session = activeGestureSessions.removeValue(forKey: key) {
                processGestureUp(event, session: session)
                return .consumed
            }
            // Up 事件: 按 (type, code) 查表, 忽略 modifiers (用户可能已松开修饰键)
            if releaseActiveBinding(for: event) {
                return .consumed
            }
            return .passthrough
        }

        let matchingBindings = ButtonUtils.shared.getMatchingBindings(for: event)
        let availableGestures = Set(matchingBindings.map(\.effectiveGestureType))
        if shouldUseGestureRecognizer(for: availableGestures) {
            processGestureDown(
                event,
                matchingBindings: matchingBindings,
                availableGestures: availableGestures,
                key: key
            )
            return .consumed
        }

        // Down 事件: 完整匹配 (type + code + modifiers + deviceFilter)
        guard let binding = ButtonUtils.shared.getBestMatchingBinding(for: event) else {
            return .passthrough
        }
        guard let action = ShortcutExecutor.shared.resolveAction(
                named: binding.systemShortcutName,
                binding: binding
              ) else {
            return .passthrough
        }

        if action.executionMode == .trigger {
            ShortcutExecutor.shared.execute(action: action, phase: .down, inputModifiers: event.modifiers)
            return .consumed
        }

        if let existing = activeBindings.removeValue(forKey: key) {
            ShortcutExecutor.shared.execute(
                action: existing.action,
                phase: .up,
                mouseSessionID: existing.mouseSessionID,
                inputModifiers: event.modifiers
            )
        }

        let executionResult = ShortcutExecutor.shared.execute(action: action, phase: .down, inputModifiers: event.modifiers)
        activeBindings[key] = ActiveBindingSession(
            action: action,
            mouseSessionID: executionResult.mouseSessionID,
            mosScrollTapReplay: mosScrollTapReplay(for: action, event: event)
        )
        recomputeActiveModifierFlags()
        return .consumed
    }

    private func shouldUseGestureRecognizer(for gestures: Set<MouseGestureType>) -> Bool {
        guard !gestures.isEmpty else { return false }
        return gestures != [.singleClick]
    }

    private func processGestureDown(
        _ event: InputEvent,
        matchingBindings: [ButtonBinding],
        availableGestures: Set<MouseGestureType>,
        key: TriggerKey
    ) {
        guard let recognizerTrigger = recognizerTriggerKey(for: event, matchingBindings: matchingBindings) else {
            return
        }
        activeGestureSessions[key] = ActiveGestureSession(
            recognizerTrigger: recognizerTrigger,
            downEvent: event,
            availableGestures: availableGestures
        )
        let decisions = gestureRecognizer.handle(.buttonDown(
            trigger: recognizerTrigger,
            availableGestures: availableGestures,
            configurations: gestureConfigurations(from: matchingBindings),
            timestamp: eventTimestamp(event)
        ))
        applyGestureDecisions(decisions, trigger: recognizerTrigger, event: event)
        MouseInteractionSessionController.shared.refreshMotionTapState()
    }

    private func processGestureUp(_ event: InputEvent, session: ActiveGestureSession) {
        let trigger = session.recognizerTrigger
        releaseActiveHoldGestureBinding(for: trigger, inputModifiers: event.modifiers)
        let decisions = gestureRecognizer.handle(.buttonUp(
            trigger: trigger,
            timestamp: eventTimestamp(event)
        ))
        applyGestureDecisions(decisions, trigger: trigger, event: session.downEvent)
        releaseActiveHoldGestureBinding(for: trigger, inputModifiers: event.modifiers)
        recomputeActiveModifierFlags()
    }

    private func releaseActiveHoldGestureBinding(for trigger: MouseGestureTriggerKey, inputModifiers: CGEventFlags) {
        guard let holdSession = activeHoldGestureBindings.removeValue(forKey: trigger),
              holdSession.action.executionMode == .stateful else {
            return
        }
        ShortcutExecutor.shared.execute(
            action: holdSession.action,
            phase: .up,
            mouseSessionID: holdSession.mouseSessionID,
            inputModifiers: inputModifiers
        )
    }

    private func applyGestureDecisions(
        _ decisions: [MouseGestureRecognizerDecision],
        trigger: MouseGestureTriggerKey,
        event: InputEvent
    ) {
        for decision in decisions {
            switch decision {
            case .consume:
                continue
            case .cancelTimer:
                cancelGestureTimer(for: trigger)
            case .scheduleTimer(let deadline):
                scheduleGestureTimer(for: trigger, deadline: deadline, event: event)
            case .fire(let gestureType):
                executeRecognizedGesture(gestureType, trigger: trigger, event: event)
            }
        }
    }

    private func executeRecognizedGesture(
        _ gestureType: MouseGestureType,
        trigger: MouseGestureTriggerKey,
        event: InputEvent
    ) {
        guard let binding = ButtonUtils.shared.getBestMatchingBinding(for: event, gestureType: gestureType),
              let action = ShortcutExecutor.shared.resolveAction(
                named: binding.systemShortcutName,
                binding: binding
              ) else {
            return
        }

        switch gestureType {
        case .hold:
            let result = ShortcutExecutor.shared.execute(
                action: action,
                phase: .down,
                inputModifiers: event.modifiers
            )
            if action.executionMode == .stateful {
                activeHoldGestureBindings[trigger] = ActiveBindingSession(
                    action: action,
                    mouseSessionID: result.mouseSessionID,
                    mosScrollTapReplay: nil
                )
                recomputeActiveModifierFlags()
            }
        case .singleClick,
             .doubleClick,
             .holdRelease,
             .holdScrollUp,
             .holdScrollDown,
             .holdScrollLeft,
             .holdScrollRight,
             .holdDragLeft,
             .holdDragRight,
             .holdDragUp,
             .holdDragDown:
            fireDiscreteGestureAction(action, inputModifiers: event.modifiers)
        }
    }

    private func fireDiscreteGestureAction(_ action: ResolvedAction, inputModifiers: CGEventFlags) {
        if action.executionMode == .stateful {
            let result = ShortcutExecutor.shared.execute(
                action: action,
                phase: .down,
                inputModifiers: inputModifiers
            )
            ShortcutExecutor.shared.execute(
                action: action,
                phase: .up,
                mouseSessionID: result.mouseSessionID,
                inputModifiers: inputModifiers
            )
            return
        }
        ShortcutExecutor.shared.execute(action: action, phase: .down, inputModifiers: inputModifiers)
    }

    private func scheduleGestureTimer(
        for trigger: MouseGestureTriggerKey,
        deadline: TimeInterval,
        event: InputEvent
    ) {
        cancelGestureTimer(for: trigger)
        let delay = max(0, deadline - CACurrentMediaTime())
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let decisions = self.gestureRecognizer.handle(.timer(
                trigger: trigger,
                timestamp: deadline
            ))
            self.applyGestureDecisions(decisions, trigger: trigger, event: event)
        }
        gestureTimerWorkItems[trigger] = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func cancelGestureTimer(for trigger: MouseGestureTriggerKey) {
        gestureTimerWorkItems.removeValue(forKey: trigger)?.cancel()
    }

    private func recognizerTriggerKey(
        for event: InputEvent,
        matchingBindings: [ButtonBinding]
    ) -> MouseGestureTriggerKey? {
        guard let binding = matchingBindings.max(by: { lhs, rhs in
            (lhs.triggerEvent.matchPriority(for: event) ?? Int.min) <
                (rhs.triggerEvent.matchPriority(for: event) ?? Int.min)
        }) else {
            return nil
        }
        return MouseGestureTriggerKey(
            type: binding.triggerEvent.type,
            code: binding.triggerEvent.code,
            modifiers: binding.triggerEvent.modifiers
        )
    }

    private func eventTimestamp(_ event: InputEvent) -> TimeInterval {
        if case .cgEvent(let cgEvent) = event.source {
            return Double(cgEvent.timestamp) / 1_000_000_000.0
        }
        return CACurrentMediaTime()
    }

    private func updateGestureRecognizerThresholds() {
        var thresholds = MouseGestureThresholds.default
        thresholds.doubleClickInterval = NSEvent.doubleClickInterval
        gestureRecognizer.thresholds = thresholds
    }

    private func gestureConfigurations(from bindings: [ButtonBinding]) -> [MouseGestureBindingConfiguration] {
        return bindings.map {
            MouseGestureBindingConfiguration(
                gestureType: $0.effectiveGestureType,
                parameters: $0.gestureParameters
            )
        }
    }

    private func releaseActiveBinding(for event: InputEvent) -> Bool {
        let key = TriggerKey(type: event.type, code: event.code)
        if let session = activeBindings.removeValue(forKey: key) {
            release(session, with: event)
            return true
        }
        return false
    }

    private func release(_ session: ActiveBindingSession, with event: InputEvent) {
        ShortcutExecutor.shared.execute(
            action: session.action,
            phase: .up,
            mouseSessionID: session.mouseSessionID,
            inputModifiers: event.modifiers
        )
        if let tapReplay = session.mosScrollTapReplay,
           shouldReplayMosScrollTap(tapReplay, releaseEvent: event) {
            ShortcutExecutor.shared.replayMouseTap(tapReplay.context)
        }
        recomputeActiveModifierFlags()
    }

    /// 标记 Mos Scroll 会话已经被真实滚动使用; 后续 mouseUp 不再重放原始点击。
    /// 已标记的会话不重复写回, 避免滚动高频路径上的无意义字典更新。
    func markMosScrollActionSessionsUsedForScroll() {
        for key in activeBindings.keys {
            guard var session = activeBindings[key],
                  var tapReplay = session.mosScrollTapReplay,
                  !tapReplay.didScroll else { continue }
            tapReplay.didScroll = true
            session.mosScrollTapReplay = tapReplay
            activeBindings[key] = session
        }
    }

    /// CG 鼠标按钮丢失 Up 事件时的兜底释放。
    /// 只在真实滚轮 delta 到达后调用, 因此不会给普通按键处理路径增加持续开销。
    func releaseMosScrollMouseSessionsIfPhysicalButtonsAreUp() {
        let releasedKeys = activeBindings.compactMap { key, session -> TriggerKey? in
            guard let tapReplay = session.mosScrollTapReplay,
                  let buttonNumber = tapReplay.releaseCheckButtonNumber,
                  !Self.isMouseButtonPressed(buttonNumber) else {
                return nil
            }
            return key
        }

        guard !releasedKeys.isEmpty else { return }

        for key in releasedKeys {
            guard let session = activeBindings.removeValue(forKey: key) else { continue }
            ShortcutExecutor.shared.execute(
                action: session.action,
                phase: .up,
                mouseSessionID: session.mouseSessionID
            )
        }
        recomputeActiveModifierFlags()
    }

    func processScrollGesture(
        verticalDelta: Double,
        horizontalDelta: Double,
        timestamp: TimeInterval,
        sourceEvent: CGEvent
    ) -> ScrollGestureResult {
        guard sourceEvent.getIntegerValueField(.eventSourceUserData) != MosEventMarker.syntheticCustom else {
            return ScrollGestureResult(consumedVertical: false, consumedHorizontal: false)
        }

        var result = ScrollGestureResult(consumedVertical: false, consumedHorizontal: false)
        let sessions = activeGestureSessions.values

        if verticalDelta != 0.0 {
            let direction: MouseGestureScrollDirection = verticalDelta > 0 ? .up : .down
            result.consumedVertical = processScrollGesture(
                direction: direction,
                delta: verticalDelta,
                timestamp: timestamp,
                sessions: sessions
            )
        }

        if horizontalDelta != 0.0 {
            let direction: MouseGestureScrollDirection = horizontalDelta > 0 ? .left : .right
            result.consumedHorizontal = processScrollGesture(
                direction: direction,
                delta: horizontalDelta,
                timestamp: timestamp,
                sessions: sessions
            )
        }

        return result
    }

    private func processScrollGesture(
        direction: MouseGestureScrollDirection,
        delta: Double,
        timestamp: TimeInterval,
        sessions: Dictionary<TriggerKey, ActiveGestureSession>.Values
    ) -> Bool {
        for session in sessions {
            let decisions = gestureRecognizer.handle(.scroll(
                trigger: session.recognizerTrigger,
                direction: direction,
                delta: delta,
                timestamp: timestamp
            ))
            guard decisions.contains(.consume) else {
                continue
            }
            applyGestureDecisions(
                decisions,
                trigger: session.recognizerTrigger,
                event: session.downEvent
            )
            return true
        }
        return false
    }

    func processDragGesture(
        deltaX: Double,
        deltaY: Double,
        timestamp: TimeInterval,
        sourceEvent: CGEvent
    ) -> DragGestureResult {
        guard sourceEvent.getIntegerValueField(.eventSourceUserData) != MosEventMarker.syntheticCustom,
              deltaX != 0.0 || deltaY != 0.0 else {
            return DragGestureResult(consumedMotion: false)
        }

        for session in activeGestureSessions.values where Self.containsDragGesture(session.availableGestures) {
            let decisions = gestureRecognizer.handle(.drag(
                trigger: session.recognizerTrigger,
                deltaX: deltaX,
                deltaY: deltaY,
                timestamp: timestamp
            ))
            guard decisions.contains(.consume) else {
                continue
            }
            applyGestureDecisions(
                decisions,
                trigger: session.recognizerTrigger,
                event: session.downEvent
            )
            return DragGestureResult(consumedMotion: true)
        }

        return DragGestureResult(consumedMotion: false)
    }

    private static func containsDragGesture(_ gestures: Set<MouseGestureType>) -> Bool {
        gestures.contains(.holdDragLeft) ||
            gestures.contains(.holdDragRight) ||
            gestures.contains(.holdDragUp) ||
            gestures.contains(.holdDragDown)
    }

    private func mosScrollTapReplay(for action: ResolvedAction, event: InputEvent) -> MosScrollTapReplay? {
        guard case .mosScroll = action,
              let context = ShortcutExecutor.shared.mouseTapReplayContext(for: event) else {
            return nil
        }
        return MosScrollTapReplay(
            context: context,
            releaseCheckButtonNumber: releaseCheckButtonNumber(for: event, context: context)
        )
    }

    private func releaseCheckButtonNumber(for event: InputEvent, context: MouseTapReplayContext) -> Int64? {
        guard event.type == .mouse,
              case .cgEvent = event.source else {
            return nil
        }
        return context.buttonNumber
    }

    private func shouldReplayMosScrollTap(_ tapReplay: MosScrollTapReplay, releaseEvent: InputEvent) -> Bool {
        guard !tapReplay.didScroll else {
            return false
        }
        guard let downLocation = tapReplay.context.location,
              case .cgEvent(let cgEvent) = releaseEvent.source else {
            return true
        }
        let upLocation = cgEvent.location
        let deltaX = downLocation.x - upLocation.x
        let deltaY = downLocation.y - upLocation.y
        let distance = hypot(deltaX, deltaY)
        return distance <= Self.mosScrollTapReplayMovementTolerance
    }

    private static func isMouseButtonPressed(_ buttonNumber: Int64) -> Bool {
        guard buttonNumber >= 0,
              buttonNumber < Int64(Int.bitWidth) else {
            return true
        }
        return (NSEvent.pressedMouseButtons & (1 << Int(buttonNumber))) != 0
    }
}

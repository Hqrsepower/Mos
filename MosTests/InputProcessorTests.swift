import XCTest
@testable import Mos_Debug

final class InputProcessorTests: XCTestCase {

    override func setUp() {
        super.setUp()
        Options.shared.buttons.binding = []
        ButtonUtils.shared.invalidateCache()
        MouseInteractionSessionController.shared.setTestingMotionTapHooks()
        MouseInteractionSessionController.shared.clearAllSessions()
        ShortcutExecutor.shared.setTestingMouseEventObserver()
        InputProcessor.shared.clearActiveBindings()
        ScrollCore.shared.dashScroll = false
        ScrollCore.shared.dashAmplification = 1.0
        ScrollCore.shared.toggleScroll = false
        ScrollCore.shared.blockSmooth = false
        ScrollCore.shared.dashKeyHeld = false
        ScrollCore.shared.toggleKeyHeld = false
        ScrollCore.shared.blockKeyHeld = false
    }

    override func tearDown() {
        InputProcessor.shared.clearActiveBindings()
        ScrollCore.shared.dashScroll = false
        ScrollCore.shared.dashAmplification = 1.0
        ScrollCore.shared.toggleScroll = false
        ScrollCore.shared.blockSmooth = false
        ScrollCore.shared.dashKeyHeld = false
        ScrollCore.shared.toggleKeyHeld = false
        ScrollCore.shared.blockKeyHeld = false
        MouseInteractionSessionController.shared.clearAllSessions()
        MouseInteractionSessionController.shared.clearTestingMotionTapHooks()
        ShortcutExecutor.shared.clearTestingMouseEventObserver()
        Options.shared.buttons.binding = []
        ButtonUtils.shared.invalidateCache()
        super.tearDown()
    }

    func testProcess_downEvent_consumedWhenBindingMatches() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let event = InputEvent(type: .mouse, code: 3, modifiers: CGEventFlags(rawValue: 0),
                               phase: .down, source: .hidPP, device: nil)
        let result = InputProcessor.shared.process(event)
        XCTAssertEqual(result, .consumed)
    }

    func testProcess_upEvent_consumedViaActiveBindings() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: CGEventFlags(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        _ = InputProcessor.shared.process(downEvent)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: CGEventFlags(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        let result = InputProcessor.shared.process(upEvent)
        XCTAssertEqual(result, .consumed)
    }

    func testProcess_logiStandardButtonEventDoesNotMatchNativeMouseBinding() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let event = InputEvent(
            type: .mouse,
            code: 1006,
            modifiers: CGEventFlags(rawValue: 0),
            phase: .down,
            source: .hidPP,
            device: nil
        )

        XCTAssertEqual(InputProcessor.shared.process(event), .passthrough)
    }

    func testProcess_nativeMouseButtonMatchesNativeMouseBinding() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedTypes: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedTypes.append(event.type)
        }

        let downEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDown,
            mouseCursorPosition: CGPoint(x: 40, y: 40),
            mouseButton: .center
        )!
        downEvent.setIntegerValueField(.mouseEventButtonNumber, value: 3)

        let upEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseUp,
            mouseCursorPosition: CGPoint(x: 40, y: 40),
            mouseButton: .center
        )!
        upEvent.setIntegerValueField(.mouseEventButtonNumber, value: 3)

        XCTAssertEqual(InputProcessor.shared.process(InputEvent(fromCGEvent: downEvent)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(InputEvent(fromCGEvent: upEvent)), .consumed)
        XCTAssertEqual(observedTypes, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_upEvent_passthroughWithoutPriorDown() {
        let event = InputEvent(type: .mouse, code: 99, modifiers: CGEventFlags(rawValue: 0),
                               phase: .up, source: .hidPP, device: nil)
        let result = InputProcessor.shared.process(event)
        XCTAssertEqual(result, .passthrough)
    }

    func testProcess_upEvent_matchesDespiteModifierChange() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: UInt(CGEventFlags.maskCommand.rawValue),
                                    displayComponents: ["⌘", "🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskCommand,
                                   phase: .down, source: .hidPP, device: nil)
        _ = InputProcessor.shared.process(downEvent)

        // Up with ⌘ already released (modifiers = 0)
        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: CGEventFlags(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        let result = InputProcessor.shared.process(upEvent)
        XCTAssertEqual(result, .consumed)
    }

    func testSystemShortcutExecutionModes_mouseActionsStateful_nonMouseTrigger() {
        XCTAssertEqual(SystemShortcut.mouseLeftClick.executionMode, .stateful)
        XCTAssertEqual(SystemShortcut.logiSmartShiftToggle.executionMode, .trigger)
    }

    func testProcess_upEvent_passthroughForTriggerShortcut() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "logiSmartShiftToggle", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .passthrough)
    }

    func testProcess_upEvent_consumedForStatefulMouseShortcut() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)
    }

    func testProcess_statefulMouseShortcut_doesNotSetVirtualModifierFlags() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, 0)
    }

    func testProcess_statefulMouseShortcut_startsAndStopsMouseInteractionSession() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 0)
    }

    func testProcess_virtualModifierShortcut_startsAndStopsMotionTapForMouseInteractionPropagation() {
        let trigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::58:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskAlternate.rawValue)

        let upEvent = InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, 0)
    }

    func testProcess_predefinedModifierShortcut_usesStatefulModifierFlow() {
        let trigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "modifierOption", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskAlternate.rawValue)

        let upEvent = InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, 0)
    }

    func testResolveAction_predefinedModifierShortcut_mapsToCustomModifierKey() {
        guard let action = ShortcutExecutor.shared.resolveAction(named: "modifierShift") else {
            return XCTFail("Expected predefined modifier shortcut to resolve")
        }

        switch action {
        case .customKey(let code, let modifiers):
            XCTAssertEqual(code, KeyCode.shiftL)
            XCTAssertEqual(modifiers, 0)
        default:
            XCTFail("Expected predefined modifier shortcut to reuse custom modifier execution")
        }
    }

    func testResolveAction_escapeShortcut_mapsToSystemShortcut() {
        guard let action = ShortcutExecutor.shared.resolveAction(named: "escapeKey") else {
            return XCTFail("Expected escape shortcut to resolve")
        }

        switch action {
        case .systemShortcut(let identifier):
            XCTAssertEqual(identifier, "escapeKey")
        default:
            XCTFail("Expected escape shortcut to use the system shortcut execution path")
        }
    }

    func testResolveAction_mosScrollActionsAreStateful() {
        for identifier in ["mosScrollDash", "mosScrollToggle", "mosScrollBlock"] {
            guard let action = ShortcutExecutor.shared.resolveAction(named: identifier) else {
                return XCTFail("Expected \(identifier) action to resolve")
            }

            XCTAssertEqual(action.executionMode, .stateful)
        }
    }

    func testProcess_mosScrollDash_downAndUpControlsDashState() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertTrue(ScrollCore.shared.dashScroll)
        XCTAssertEqual(ScrollCore.shared.dashAmplification, 5.0)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)
        XCTAssertFalse(ScrollCore.shared.dashScroll)
        XCTAssertEqual(ScrollCore.shared.dashAmplification, 1.0)
    }

    func testProcess_mosScrollMiddleTapWithoutScroll_replaysOriginalMouseClick() {
        let trigger = RecordedEvent(type: .mouse, code: 2, modifiers: 0, displayComponents: ["🖱M"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [(type: CGEventType, buttonNumber: Int64, userData: Int64)] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append((
                event.type,
                event.getIntegerValueField(.mouseEventButtonNumber),
                event.getIntegerValueField(.eventSourceUserData)
            ))
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(ScrollCore.shared.dashScroll)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )

        XCTAssertEqual(observedEvents.map(\.type), [.otherMouseDown, .otherMouseUp])
        XCTAssertEqual(observedEvents.map(\.buttonNumber), [2, 2])
        XCTAssertEqual(observedEvents.map(\.userData), [MosEventMarker.syntheticCustom, MosEventMarker.syntheticCustom])
        XCTAssertFalse(ScrollCore.shared.dashScroll)
    }

    func testProcess_mosScrollMiddleTapWithScrollUse_doesNotReplayOriginalMouseClick() {
        let trigger = RecordedEvent(type: .mouse, code: 2, modifiers: 0, displayComponents: ["🖱M"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        InputProcessor.shared.markMosScrollActionSessionsUsedForScroll()

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )

        XCTAssertTrue(observedEvents.isEmpty)
        XCTAssertFalse(ScrollCore.shared.dashScroll)
    }

    func testScrollCore_scrollWheelWhileMosScrollHeldSuppressesTapReplay() {
        let trigger = RecordedEvent(type: .mouse, code: 2, modifiers: 0, displayComponents: ["🖱M"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )

        guard let scrollEvent = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0) else {
            return XCTFail("Expected scroll wheel event to be creatable")
        }
        ScrollEvent.isTrackpadCallCount = ScrollEvent.isTrackpadCallSamplingRate - 1
        _ = ScrollCore.shared.scrollEventCallBack(CGEventTapProxy(bitPattern: 1)!, .scrollWheel, scrollEvent, nil)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )

        XCTAssertTrue(observedEvents.isEmpty)
        XCTAssertFalse(ScrollCore.shared.dashScroll)
    }

    func testScrollCore_scrollWheelReleasesCGMosScrollSessionWhenPhysicalButtonIsNoLongerDown() {
        let trigger = RecordedEvent(type: .mouse, code: 2, modifiers: 0, displayComponents: ["🖱M"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDown,
            mouseCursorPosition: CGPoint(x: 40, y: 40),
            mouseButton: .center
        )!
        downEvent.setIntegerValueField(.mouseEventButtonNumber, value: 2)

        XCTAssertEqual(InputProcessor.shared.process(InputEvent(fromCGEvent: downEvent)), .consumed)
        XCTAssertTrue(ScrollCore.shared.dashScroll)

        guard let scrollEvent = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0) else {
            return XCTFail("Expected scroll wheel event to be creatable")
        }
        ScrollEvent.isTrackpadCallCount = ScrollEvent.isTrackpadCallSamplingRate - 1
        _ = ScrollCore.shared.scrollEventCallBack(CGEventTapProxy(bitPattern: 1)!, .scrollWheel, scrollEvent, nil)

        XCTAssertFalse(ScrollCore.shared.dashScroll)
        XCTAssertEqual(ScrollCore.shared.dashAmplification, 1.0)
    }

    func testProcess_mosScrollCGMouseTapWithPointerMove_doesNotReplayOriginalMouseClick() {
        let trigger = RecordedEvent(type: .mouse, code: 2, modifiers: 0, displayComponents: ["🖱M"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        let downEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDown,
            mouseCursorPosition: CGPoint(x: 40, y: 40),
            mouseButton: .center
        )!
        downEvent.setIntegerValueField(.mouseEventButtonNumber, value: 2)

        let upEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseUp,
            mouseCursorPosition: CGPoint(x: 70, y: 40),
            mouseButton: .center
        )!
        upEvent.setIntegerValueField(.mouseEventButtonNumber, value: 2)

        XCTAssertEqual(InputProcessor.shared.process(InputEvent(fromCGEvent: downEvent)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(InputEvent(fromCGEvent: upEvent)), .consumed)

        XCTAssertTrue(observedEvents.isEmpty)
        XCTAssertFalse(ScrollCore.shared.dashScroll)
    }

    func testProcess_logiButtonCanTriggerMosScrollToggle() {
        let trigger = RecordedEvent(
            type: .mouse,
            code: 1007,
            modifiers: 0,
            displayComponents: ["[Logi]", "Forward Button"],
            deviceFilter: nil
        )
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollToggle", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 1007, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(ScrollCore.shared.toggleScroll)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 1007, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertFalse(ScrollCore.shared.toggleScroll)
    }

    func testProcess_logiMosScrollForwardTapWithoutScroll_replaysForwardButton() {
        let trigger = RecordedEvent(
            type: .mouse,
            code: 1007,
            modifiers: 0,
            displayComponents: ["[Logi]", "Forward Button"],
            deviceFilter: nil
        )
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollToggle", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [(type: CGEventType, buttonNumber: Int64)] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append((event.type, event.getIntegerValueField(.mouseEventButtonNumber)))
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 1007, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 1007, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )

        XCTAssertEqual(observedEvents.map(\.type), [.otherMouseDown, .otherMouseUp])
        XCTAssertEqual(observedEvents.map(\.buttonNumber), [4, 4])
        XCTAssertFalse(ScrollCore.shared.toggleScroll)
    }

    func testProcess_mosScrollBlock_downAndUpControlsBlockState() {
        let trigger = RecordedEvent(type: .mouse, code: 5, modifiers: 0, displayComponents: ["🖱6"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mosScrollBlock", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 5, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(ScrollCore.shared.blockSmooth)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 5, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertFalse(ScrollCore.shared.blockSmooth)
    }

    func testProcess_multipleMosScrollDashTriggers_releaseOneKeepsDashActive() {
        let firstTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let secondTrigger = RecordedEvent(type: .mouse, code: 4, modifiers: 0, displayComponents: ["🖱5"], deviceFilter: nil)
        let firstBinding = ButtonBinding(triggerEvent: firstTrigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        let secondBinding = ButtonBinding(triggerEvent: secondTrigger, systemShortcutName: "mosScrollDash", isEnabled: true)
        Options.shared.buttons.binding = [firstBinding, secondBinding]
        ButtonUtils.shared.invalidateCache()

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(ScrollCore.shared.dashScroll)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 4, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(ScrollCore.shared.dashScroll)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(ScrollCore.shared.dashScroll)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 4, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertFalse(ScrollCore.shared.dashScroll)
    }

    func testProcess_mosScrollBindingDoesNotLatchWhenLegacyScrollHotkeySeesOnlyDown() {
        struct Case {
            let shortcutName: String
            let configureLegacyHotkey: (ScrollHotkey) -> Void
            let isRoleActive: () -> Bool
        }

        let originalDash = Options.shared.scroll.dash
        let originalToggle = Options.shared.scroll.toggle
        let originalBlock = Options.shared.scroll.block
        defer {
            Options.shared.scroll.dash = originalDash
            Options.shared.scroll.toggle = originalToggle
            Options.shared.scroll.block = originalBlock
        }

        let cases: [Case] = [
            Case(
                shortcutName: "mosScrollDash",
                configureLegacyHotkey: { Options.shared.scroll.dash = $0 },
                isRoleActive: { ScrollCore.shared.dashScroll }
            ),
            Case(
                shortcutName: "mosScrollToggle",
                configureLegacyHotkey: { Options.shared.scroll.toggle = $0 },
                isRoleActive: { ScrollCore.shared.toggleScroll }
            ),
            Case(
                shortcutName: "mosScrollBlock",
                configureLegacyHotkey: { Options.shared.scroll.block = $0 },
                isRoleActive: { ScrollCore.shared.blockSmooth }
            ),
        ]

        for testCase in cases {
            InputProcessor.shared.clearActiveBindings()
            ScrollCore.shared.dashScroll = false
            ScrollCore.shared.dashAmplification = 1.0
            ScrollCore.shared.toggleScroll = false
            ScrollCore.shared.blockSmooth = false
            ScrollCore.shared.dashKeyHeld = false
            ScrollCore.shared.toggleKeyHeld = false
            ScrollCore.shared.blockKeyHeld = false
            Options.shared.scroll.dash = nil
            Options.shared.scroll.toggle = nil
            Options.shared.scroll.block = nil

            let trigger = RecordedEvent(type: .mouse, code: 2, modifiers: 0, displayComponents: ["🖱M"], deviceFilter: nil)
            let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: testCase.shortcutName, isEnabled: true)
            Options.shared.buttons.binding = [binding]
            ButtonUtils.shared.invalidateCache()
            testCase.configureLegacyHotkey(ScrollHotkey(type: .mouse, code: 2))

            let legacyDownEvent = CGEvent(
                mouseEventSource: nil,
                mouseType: .otherMouseDown,
                mouseCursorPosition: CGPoint(x: 40, y: 40),
                mouseButton: .center
            )!
            legacyDownEvent.setIntegerValueField(.mouseEventButtonNumber, value: 2)
            _ = ScrollCore.shared.hotkeyEventCallBack(CGEventTapProxy(bitPattern: 1)!, .otherMouseDown, legacyDownEvent, nil)

            XCTAssertEqual(
                InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
                .consumed
            )
            XCTAssertTrue(testCase.isRoleActive(), "\(testCase.shortcutName) should be active while held")

            XCTAssertEqual(
                InputProcessor.shared.process(InputEvent(type: .mouse, code: 2, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
                .consumed
            )
            XCTAssertFalse(testCase.isRoleActive(), "\(testCase.shortcutName) should release even if the legacy hotkey tap missed up")
        }
    }

    func testProcess_mouseSessionRemainsActiveAfterVirtualModifierReleasesUntilMouseUp() {
        let modifierTrigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let mouseTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let modifierBinding = ButtonBinding(triggerEvent: modifierTrigger, systemShortcutName: "custom::58:0", isEnabled: true)
        let mouseBinding = ButtonBinding(triggerEvent: mouseTrigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [modifierBinding, mouseBinding]
        ButtonUtils.shared.invalidateCache()

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskAlternate.rawValue)
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, 0)
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 0)
    }

    func testProcess_virtualModifierKeepsMotionTapRunningAfterMouseSessionEndsUntilModifierUp() {
        let modifierTrigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let mouseTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let modifierBinding = ButtonBinding(triggerEvent: modifierTrigger, systemShortcutName: "custom::58:0", isEnabled: true)
        let mouseBinding = ButtonBinding(triggerEvent: mouseTrigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [modifierBinding, mouseBinding]
        ButtonUtils.shared.invalidateCache()

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 0)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskAlternate.rawValue)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, 0)
    }

    func testProcess_multipleVirtualModifiers_applyToMappedMouseEvents() {
        let shiftTrigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let optionTrigger = RecordedEvent(type: .mouse, code: 7, modifiers: 0, displayComponents: ["🖱8"], deviceFilter: nil)
        let leftTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)

        let shiftBinding = ButtonBinding(triggerEvent: shiftTrigger, systemShortcutName: "custom::56:0", isEnabled: true)
        let optionBinding = ButtonBinding(triggerEvent: optionTrigger, systemShortcutName: "custom::58:0", isEnabled: true)
        let leftBinding = ButtonBinding(triggerEvent: leftTrigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [shiftBinding, optionBinding, leftBinding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [(type: CGEventType, flags: CGEventFlags)] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append((event.type, event.flags))
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 7, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskShift.rawValue | CGEventFlags.maskAlternate.rawValue)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )

        XCTAssertEqual(observedEvents.map(\.type), [.leftMouseDown, .leftMouseUp])
        XCTAssertTrue(observedEvents.allSatisfy { event in
            event.flags.contains(.maskShift) && event.flags.contains(.maskAlternate)
        })
    }

    func testProcess_doubleClickGestureDelaysSingleClickAndFiresDoubleClick() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let single = ButtonBinding(
            triggerEvent: trigger,
            systemShortcutName: "mouseRightClick",
            isEnabled: true,
            gestureType: .singleClick
        )
        let double = ButtonBinding(
            triggerEvent: trigger,
            systemShortcutName: "mouseLeftClick",
            isEnabled: true,
            gestureType: .doubleClick
        )
        Options.shared.buttons.binding = [single, double]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        let firstDown = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)
        let firstUp = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(firstDown), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(firstUp), .consumed)
        XCTAssertTrue(observedEvents.isEmpty)

        let secondDown = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)
        let secondUp = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(secondDown), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(secondUp), .consumed)

        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_singleClickGestureFiresAfterDoubleClickWindowExpires() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let single = ButtonBinding(
            triggerEvent: trigger,
            systemShortcutName: "mouseRightClick",
            isEnabled: true,
            gestureType: .singleClick
        )
        let double = ButtonBinding(
            triggerEvent: trigger,
            systemShortcutName: "mouseLeftClick",
            isEnabled: true,
            gestureType: .doubleClick
        )
        Options.shared.buttons.binding = [single, double]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )

        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.05))

        XCTAssertEqual(observedEvents, [.rightMouseDown, .rightMouseUp])
    }

    func testProcess_clickDoubleClickAndDragCoexistOnSameButton() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 12,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )
        Options.shared.buttons.binding = [
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseRightClick", isEnabled: true, gestureType: .singleClick, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .doubleClick, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseMiddleClick", isEnabled: true, gestureType: .holdDragRight, gestureParameters: parameters),
        ]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 30.0)), .consumed)
        XCTAssertFalse(InputProcessor.shared.processDragGesture(
            deltaX: 4,
            deltaY: 0,
            timestamp: 30.02,
            sourceEvent: dragMotionEvent(deltaX: 4, deltaY: 0, timestamp: 30.02)
        ).consumedMotion)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 30.05)), .consumed)
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.05))
        XCTAssertEqual(observedEvents, [.rightMouseDown, .rightMouseUp])

        observedEvents.removeAll()
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 31.0)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 31.05)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 31.20)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 31.25)), .consumed)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])

        observedEvents.removeAll()
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 32.0)), .consumed)
        XCTAssertFalse(InputProcessor.shared.processDragGesture(
            deltaX: 12,
            deltaY: 0,
            timestamp: 32.02,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 32.02)
        ).consumedMotion)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 32.05)), .consumed)
        XCTAssertEqual(observedEvents, [.otherMouseDown, .otherMouseUp])
    }

    func testProcess_holdGestureFiresAtThresholdAndReleasesOnMouseUp() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let hold = ButtonBinding(
            triggerEvent: trigger,
            systemShortcutName: "mouseLeftClick",
            isEnabled: true,
            gestureType: .hold
        )
        Options.shared.buttons.binding = [hold]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        RunLoop.main.run(until: Date().addingTimeInterval(MouseGestureThresholds.default.holdThreshold + 0.05))
        XCTAssertEqual(observedEvents, [.leftMouseDown])

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdReleaseGestureFiresOnMouseUpAfterThreshold() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let holdRelease = ButtonBinding(
            triggerEvent: trigger,
            systemShortcutName: "mouseLeftClick",
            isEnabled: true,
            gestureType: .holdRelease
        )
        Options.shared.buttons.binding = [holdRelease]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .down, source: .hidPP, device: nil)),
            .consumed
        )
        RunLoop.main.run(until: Date().addingTimeInterval(MouseGestureThresholds.default.holdThreshold + 0.05))
        XCTAssertTrue(observedEvents.isEmpty)

        XCTAssertEqual(
            InputProcessor.shared.process(InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0), phase: .up, source: .hidPP, device: nil)),
            .consumed
        )
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdScrollUpDispatchesMatchedActionAndConsumesVerticalAxis() {
        configureGestureBinding(gestureType: .holdScrollUp, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 10.0)), .consumed)
        let scrollEvent = scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 10.40)

        let result = ScrollCore.shared.scrollEventCallBack(
            CGEventTapProxy(bitPattern: 1)!,
            .scrollWheel,
            scrollEvent,
            nil
        )

        XCTAssertNil(result)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdScrollRepeatsForQualifyingScrollEvents() {
        configureGestureBinding(gestureType: .holdScrollUp, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 11.0)), .consumed)
        _ = ScrollCore.shared.scrollEventCallBack(
            CGEventTapProxy(bitPattern: 1)!,
            .scrollWheel,
            scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 11.40),
            nil
        )
        _ = ScrollCore.shared.scrollEventCallBack(
            CGEventTapProxy(bitPattern: 1)!,
            .scrollWheel,
            scrollWheelEvent(vertical: 2, horizontal: 0, timestamp: 11.45),
            nil
        )

        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdScrollOncePerHoldDispatchesOnceForManyScrollEvents() {
        configureGestureBinding(
            gestureType: .holdScrollUp,
            action: "mouseLeftClick",
            parameters: MouseGestureParameters(actionFiringMode: .oncePerHold)
        )

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 11.0)), .consumed)
        let first = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 11.40,
            sourceEvent: scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 11.40)
        )
        let second = InputProcessor.shared.processScrollGesture(
            verticalDelta: 2,
            horizontalDelta: 0,
            timestamp: 11.45,
            sourceEvent: scrollWheelEvent(vertical: 2, horizontal: 0, timestamp: 11.45)
        )

        XCTAssertTrue(first.consumedVertical)
        XCTAssertTrue(second.consumedVertical)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdScrollOncePerHoldResetsAfterRelease() {
        configureGestureBinding(
            gestureType: .holdScrollUp,
            action: "mouseLeftClick",
            parameters: MouseGestureParameters(actionFiringMode: .oncePerHold)
        )

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 11.0)), .consumed)
        _ = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 11.40,
            sourceEvent: scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 11.40)
        )
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 11.50)), .consumed)

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 12.0)), .consumed)
        _ = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 12.40,
            sourceEvent: scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 12.40)
        )

        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdScrollRepeatByThresholdControlsDispatchSteps() {
        configureGestureBinding(
            gestureType: .holdScrollUp,
            action: "mouseLeftClick",
            parameters: MouseGestureParameters(
                scrollRepeatThreshold: 3,
                actionFiringMode: .repeatByThreshold
            )
        )

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 11.0)), .consumed)
        let first = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 11.40,
            sourceEvent: scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 11.40)
        )
        let second = InputProcessor.shared.processScrollGesture(
            verticalDelta: 2,
            horizontalDelta: 0,
            timestamp: 11.45,
            sourceEvent: scrollWheelEvent(vertical: 2, horizontal: 0, timestamp: 11.45)
        )
        let third = InputProcessor.shared.processScrollGesture(
            verticalDelta: 7,
            horizontalDelta: 0,
            timestamp: 11.50,
            sourceEvent: scrollWheelEvent(vertical: 7, horizontal: 0, timestamp: 11.50)
        )

        XCTAssertTrue(first.consumedVertical)
        XCTAssertFalse(second.consumedAny)
        XCTAssertTrue(third.consumedVertical)
        XCTAssertEqual(
            observedEvents,
            [
                .leftMouseDown, .leftMouseUp,
                .leftMouseDown, .leftMouseUp,
                .leftMouseDown, .leftMouseUp,
                .leftMouseDown, .leftMouseUp
            ]
        )
    }

    func testProcess_holdScrollAnyDirectionSharedMappingSuppressesAllDirections() {
        let trigger = RecordedEvent(
            type: .mouse,
            code: 3,
            modifiers: 0,
            displayComponents: ["🖱4"],
            deviceFilter: nil
        )
        let parameters = MouseGestureParameters(
            scrollInterpretationMode: .anyDirection,
            actionFiringMode: .oncePerHold,
            mappingID: "shared-any-scroll"
        )
        Options.shared.buttons.binding = [
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdScrollUp, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdScrollDown, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdScrollLeft, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdScrollRight, gestureParameters: parameters),
        ]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 11.0)), .consumed)
        let horizontal = InputProcessor.shared.processScrollGesture(
            verticalDelta: 0,
            horizontalDelta: 1,
            timestamp: 11.40,
            sourceEvent: scrollWheelEvent(vertical: 0, horizontal: 1, timestamp: 11.40)
        )
        let vertical = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 11.45,
            sourceEvent: scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 11.45)
        )

        XCTAssertTrue(horizontal.consumedHorizontal)
        XCTAssertTrue(vertical.consumedVertical)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdScrollPassthroughWhenNoHoldScrollBindingExists() {
        configureGestureBinding(gestureType: .hold, action: "mouseLeftClick")

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 12.0)), .consumed)
        let scrollEvent = scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 12.40)

        let result = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 12.40,
            sourceEvent: scrollEvent
        )

        XCTAssertFalse(result.consumedAny)
    }

    func testProcess_holdScrollPassthroughForNonMatchingScrollDirection() {
        configureGestureBinding(gestureType: .holdScrollDown, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 13.0)), .consumed)
        let scrollEvent = scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 13.40)

        let result = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 13.40,
            sourceEvent: scrollEvent
        )

        XCTAssertFalse(result.consumedAny)
        XCTAssertTrue(observedEvents.isEmpty)
    }

    func testProcess_holdScrollHorizontalConsumesOnlyMatchedAxis() {
        configureGestureBinding(gestureType: .holdScrollLeft, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 14.0)), .consumed)
        let scrollEvent = scrollWheelEvent(vertical: 3, horizontal: 1, timestamp: 14.40)

        let result = InputProcessor.shared.processScrollGesture(
            verticalDelta: 3,
            horizontalDelta: 1,
            timestamp: 14.40,
            sourceEvent: scrollEvent
        )

        XCTAssertFalse(result.consumedVertical)
        XCTAssertTrue(result.consumedHorizontal)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_ordinaryScrollingUnaffectedWithoutHeldButtonGesture() {
        let scrollEvent = scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 15.0)

        let result = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 15.0,
            sourceEvent: scrollEvent
        )

        XCTAssertFalse(result.consumedAny)
    }

    func testProcess_holdScrollIgnoresSyntheticCustomScrollEvents() {
        configureGestureBinding(gestureType: .holdScrollUp, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 16.0)), .consumed)
        let scrollEvent = scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 16.40)
        scrollEvent.setIntegerValueField(.eventSourceUserData, value: MosEventMarker.syntheticCustom)

        let result = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 16.40,
            sourceEvent: scrollEvent
        )

        XCTAssertFalse(result.consumedAny)
        XCTAssertTrue(observedEvents.isEmpty)
    }

    func testProcess_holdDragRightDispatchesMatchedActionAndConsumesMotion() {
        configureGestureBinding(gestureType: .holdDragRight, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 17.0)), .consumed)
        XCTAssertTrue(MouseInteractionSessionController.shared.isMotionTapRunning)

        let result = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 17.40,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 17.40)
        )

        XCTAssertTrue(result.consumedMotion)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 17.50)), .consumed)
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
    }

    func testProcess_holdDragFastPreHoldMotionContributesAfterHoldActivation() {
        configureGestureBinding(gestureType: .holdDragRight, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 17.0)), .consumed)
        let early = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 17.10,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 17.10)
        )
        let afterHold = InputProcessor.shared.processDragGesture(
            deltaX: 1.0,
            deltaY: 0.0,
            timestamp: 17.40,
            sourceEvent: dragMotionEvent(deltaX: 1, deltaY: 0, timestamp: 17.40)
        )

        XCTAssertFalse(early.consumedMotion)
        XCTAssertTrue(afterHold.consumedMotion)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_releaseTimeHoldDragFiresOnButtonUpWithoutPostThresholdMotion() {
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 12,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        Options.shared.buttons.binding = [
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .hold, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragRight, gestureParameters: parameters),
        ]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 17.0)), .consumed)
        let early = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 17.10,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 17.10)
        )
        XCTAssertFalse(early.consumedMotion)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 17.15)), .consumed)

        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_releaseTimeHoldFallbackFiresOnReleaseWhenNoDragOrScrollWins() {
        configureGestureBinding(
            gestureType: .hold,
            action: "mouseLeftClick",
            parameters: MouseGestureParameters(clickTimeThreshold: 0.20, dragInterpretationMode: .directional)
        )

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 23.0)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 23.30)), .consumed)

        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_anyDirectionHoldDragFiresOnceOnRelease() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 12,
            directionLockThreshold: 30,
            dragInterpretationMode: .anyDirection,
            mappingID: "any-drag"
        )
        Options.shared.buttons.binding = [
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragLeft, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragRight, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragUp, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragDown, gestureParameters: parameters),
        ]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 24.0)), .consumed)
        XCTAssertFalse(InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 12.0,
            timestamp: 24.05,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 12, timestamp: 24.05)
        ).consumedMotion)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 24.10)), .consumed)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 24.15)), .passthrough)

        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_releaseTimeScrollPreventsDragAndHoldFallback() {
        let parameters = MouseGestureParameters(
            clickTimeThreshold: 0.20,
            dragDistanceThreshold: 12,
            scrollActivationThreshold: 1,
            dragInterpretationMode: .directional,
            actionFiringMode: .oncePerHold
        )
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        Options.shared.buttons.binding = [
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .hold, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragRight, gestureParameters: parameters),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdScrollUp, gestureParameters: parameters),
        ]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 25.0)), .consumed)
        let scroll = InputProcessor.shared.processScrollGesture(
            verticalDelta: 1,
            horizontalDelta: 0,
            timestamp: 25.05,
            sourceEvent: scrollWheelEvent(vertical: 1, horizontal: 0, timestamp: 25.05)
        )
        let drag = InputProcessor.shared.processDragGesture(
            deltaX: 20.0,
            deltaY: 0.0,
            timestamp: 25.10,
            sourceEvent: dragMotionEvent(deltaX: 20, deltaY: 0, timestamp: 25.10)
        )
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 25.30)), .consumed)

        XCTAssertTrue(scroll.consumedVertical)
        XCTAssertFalse(drag.consumedMotion)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdDragUsesConfigurableSensitivity() {
        configureGestureBinding(
            gestureType: .holdDragRight,
            action: "mouseLeftClick",
            parameters: MouseGestureParameters(
                dragDistanceThreshold: 6,
                directionLockThreshold: 2
            )
        )

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 17.0)), .consumed)
        let result = InputProcessor.shared.processDragGesture(
            deltaX: 6.0,
            deltaY: 3.0,
            timestamp: 17.40,
            sourceEvent: dragMotionEvent(deltaX: 6, deltaY: 3, timestamp: 17.40)
        )

        XCTAssertTrue(result.consumedMotion)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_releaseTimeDragUsesSavedHighDistanceThresholdImmediatelyAfterSave() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let highThreshold = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 120,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )
        let lowThreshold = MouseGestureParameters(
            clickTimeThreshold: 0.25,
            dragDistanceThreshold: 4,
            directionLockThreshold: 6,
            dragInterpretationMode: .directional
        )
        ButtonBindingSaveTarget.global.save([
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseRightClick", isEnabled: true, gestureType: .singleClick, gestureParameters: highThreshold),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragRight, gestureParameters: highThreshold),
        ])

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 27.0)), .consumed)
        XCTAssertFalse(InputProcessor.shared.processDragGesture(
            deltaX: 40,
            deltaY: 0,
            timestamp: 27.05,
            sourceEvent: dragMotionEvent(deltaX: 40, deltaY: 0, timestamp: 27.05)
        ).consumedMotion)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 27.10)), .consumed)
        XCTAssertEqual(observedEvents, [.rightMouseDown, .rightMouseUp])

        observedEvents.removeAll()
        ButtonBindingSaveTarget.global.save([
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseRightClick", isEnabled: true, gestureType: .singleClick, gestureParameters: lowThreshold),
            ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true, gestureType: .holdDragRight, gestureParameters: lowThreshold),
        ])

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 28.0)), .consumed)
        XCTAssertFalse(InputProcessor.shared.processDragGesture(
            deltaX: 40,
            deltaY: 0,
            timestamp: 28.05,
            sourceEvent: dragMotionEvent(deltaX: 40, deltaY: 0, timestamp: 28.05)
        ).consumedMotion)
        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .up, timestamp: 28.10)), .consumed)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdDragFiresOnceAndSubsequentMotionPassesThrough() {
        configureGestureBinding(gestureType: .holdDragRight, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 18.0)), .consumed)

        let first = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 18.40,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 18.40)
        )
        let second = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 18.45,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 18.45)
        )

        XCTAssertTrue(first.consumedMotion)
        XCTAssertFalse(second.consumedMotion)
        XCTAssertEqual(observedEvents, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_holdDragBelowThresholdDoesNotDispatchOrConsumeMotion() {
        configureGestureBinding(gestureType: .holdDragRight, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 19.0)), .consumed)
        let result = InputProcessor.shared.processDragGesture(
            deltaX: 8.0,
            deltaY: 0.0,
            timestamp: 19.40,
            sourceEvent: dragMotionEvent(deltaX: 8, deltaY: 0, timestamp: 19.40)
        )

        XCTAssertFalse(result.consumedMotion)
        XCTAssertTrue(observedEvents.isEmpty)
    }

    func testProcess_holdDragNonMatchingDirectionPassesThrough() {
        configureGestureBinding(gestureType: .holdDragLeft, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 20.0)), .consumed)
        let result = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 20.40,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 20.40)
        )

        XCTAssertFalse(result.consumedMotion)
        XCTAssertTrue(observedEvents.isEmpty)
    }

    func testProcess_ordinaryPointerMotionUnaffectedWithoutDragBinding() {
        let result = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 21.0,
            sourceEvent: dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 21.0)
        )

        XCTAssertFalse(result.consumedMotion)
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
    }

    func testProcess_holdDragIgnoresSyntheticCustomMotionEvents() {
        configureGestureBinding(gestureType: .holdDragRight, action: "mouseLeftClick")

        var observedEvents: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append(event.type)
        }

        XCTAssertEqual(InputProcessor.shared.process(mouseButtonEvent(phase: .down, timestamp: 22.0)), .consumed)
        let event = dragMotionEvent(deltaX: 12, deltaY: 0, timestamp: 22.40)
        event.setIntegerValueField(.eventSourceUserData, value: MosEventMarker.syntheticCustom)

        let result = InputProcessor.shared.processDragGesture(
            deltaX: 12.0,
            deltaY: 0.0,
            timestamp: 22.40,
            sourceEvent: event
        )

        XCTAssertFalse(result.consumedMotion)
        XCTAssertTrue(observedEvents.isEmpty)
    }

    func testProcess_statefulMouseShortcut_preservesPhysicalModifierFlagsOnSyntheticMouseEvents() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: UInt(CGEventFlags.maskShift.rawValue), displayComponents: ["⇧", "🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedEvents: [(type: CGEventType, flags: CGEventFlags)] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedEvents.append((event.type, event.flags))
        }

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskShift,
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskShift,
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)

        XCTAssertEqual(observedEvents.map(\.type), [.leftMouseDown, .leftMouseUp])
        XCTAssertTrue(observedEvents.allSatisfy { $0.flags.contains(.maskShift) })
    }

    func testProcess_mouseTriggerWithoutModifiers_matchesWhenAdditionalModifiersHeld() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        var observedTypes: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedTypes.append(event.type)
        }

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskShift,
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskShift,
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)

        XCTAssertEqual(observedTypes, [.leftMouseDown, .leftMouseUp])
    }

    func testProcess_mouseTriggerPrefersExactModifierBindingOverBaseBinding() {
        let baseTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let exactTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: UInt(CGEventFlags.maskShift.rawValue), displayComponents: ["⇧", "🖱4"], deviceFilter: nil)
        let baseBinding = ButtonBinding(triggerEvent: baseTrigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        let exactBinding = ButtonBinding(triggerEvent: exactTrigger, systemShortcutName: "mouseRightClick", isEnabled: true)
        Options.shared.buttons.binding = [baseBinding, exactBinding]
        ButtonUtils.shared.invalidateCache()

        var observedTypes: [CGEventType] = []
        ShortcutExecutor.shared.setTestingMouseEventObserver { event in
            observedTypes.append(event.type)
        }

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskShift,
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)

        let upEvent = InputEvent(type: .mouse, code: 3, modifiers: .maskShift,
                                 phase: .up, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(upEvent), .consumed)

        XCTAssertEqual(observedTypes, [.rightMouseDown, .rightMouseUp])
    }

    func testProcess_repeatedDownForSameTrigger_replacesPreviousMouseInteractionSession() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)

        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)
    }

    func testClearActiveBindings_clearsVirtualModifierFlags() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, KeyCode.getKeyMask(56).rawValue)

        InputProcessor.shared.clearActiveBindings()
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, 0)
    }

    func testClearActiveBindings_clearsActiveMouseInteractionSessions() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let downEvent = InputEvent(type: .mouse, code: 3, modifiers: .init(rawValue: 0),
                                   phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(downEvent), .consumed)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 1)

        InputProcessor.shared.clearActiveBindings()
        XCTAssertFalse(MouseInteractionSessionController.shared.isMotionTapRunning)
        XCTAssertEqual(MouseInteractionSessionController.shared.activeSessionCount, 0)
    }

    func testButtonCore_passthroughKeyboardEvent_appliesVirtualModifierFlags() {
        let modifierTrigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let modifierBinding = ButtonBinding(triggerEvent: modifierTrigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [modifierBinding]
        ButtonUtils.shared.invalidateCache()

        let modifierDown = InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0),
                                      phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(modifierDown), .consumed)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskShift.rawValue)

        let event = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0,
            keyDown: true
        )!

        let proxy = CGEventTapProxy(bitPattern: 1)!
        let output = ButtonCore.shared.buttonEventCallBack(proxy, .keyDown, event, nil)

        XCTAssertNotNil(output)
        XCTAssertTrue(event.flags.contains(.maskShift))
    }

    func testButtonCore_passthroughRealLeftMouseEvent_doesNotApplyVirtualModifierFlags() {
        let modifierTrigger = RecordedEvent(type: .mouse, code: 6, modifiers: 0, displayComponents: ["🖱7"], deviceFilter: nil)
        let modifierBinding = ButtonBinding(triggerEvent: modifierTrigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [modifierBinding]
        ButtonUtils.shared.invalidateCache()

        let modifierDown = InputEvent(type: .mouse, code: 6, modifiers: .init(rawValue: 0),
                                      phase: .down, source: .hidPP, device: nil)
        XCTAssertEqual(InputProcessor.shared.process(modifierDown), .consumed)
        XCTAssertEqual(InputProcessor.shared.activeModifierFlags, CGEventFlags.maskShift.rawValue)

        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: CGPoint(x: 16, y: 24),
            mouseButton: .left
        )!
        event.flags = CGEventFlags(rawValue: 0)

        let proxy = CGEventTapProxy(bitPattern: 1)!
        let output = ButtonCore.shared.primaryMouseObservationCallBack(proxy, .leftMouseDown, event, nil)

        XCTAssertNotNil(output)
        XCTAssertFalse(event.flags.contains(.maskShift))
    }

    func testCGEventExtensions_otherMouseDraggedIsRecognizedForDiagnostics() {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDragged,
            mouseCursorPosition: CGPoint(x: 120, y: 80),
            mouseButton: .center
        )!
        event.setIntegerValueField(.mouseEventButtonNumber, value: 3)

        XCTAssertFalse(event.isMouseEvent)
        XCTAssertTrue(event.isMouseDragEvent)
        XCTAssertTrue(event.isMouseInteractionEvent)
        XCTAssertEqual(event.mouseCode, 3)
        XCTAssertEqual(event.eventTypeName, "otherMouseDragged")
    }

    func testCGEventExtensions_mouseMovedIsRecognizedForDiagnostics() {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: CGPoint(x: 12, y: 34),
            mouseButton: .left
        )!

        XCTAssertFalse(event.isMouseEvent)
        XCTAssertFalse(event.isMouseDragEvent)
        XCTAssertTrue(event.isMouseMoveEvent)
        XCTAssertTrue(event.isMouseInteractionEvent)
        XCTAssertEqual(event.eventTypeName, "mouseMoved")
    }

    func testInputEventFromCGEvent_otherMouseDraggedPreservesMouseCode() {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDragged,
            mouseCursorPosition: CGPoint(x: 90, y: 45),
            mouseButton: .center
        )!
        event.setIntegerValueField(.mouseEventButtonNumber, value: 3)

        let inputEvent = InputEvent(fromCGEvent: event)
        XCTAssertEqual(inputEvent.type, .mouse)
        XCTAssertEqual(inputEvent.code, 3)
    }

    func testMonitorLogStore_previewShowsNewestLinesWithoutDroppingExportHistory() {
        let store = MonitorLogStore(previewLineLimit: 2)

        store.append("first", to: .buttonEvent)
        store.append("second", to: .buttonEvent)
        store.append("third", to: .buttonEvent)

        XCTAssertEqual(store.previewText(for: .buttonEvent), "third\nsecond")
        XCTAssertEqual(store.exportText(for: .buttonEvent), "first\nsecond\nthird")
    }

    func testMonitorLogStore_clearChannelRemovesPreviewAndHistory() {
        let store = MonitorLogStore(previewLineLimit: 3)

        store.append("one", to: .buttonEvent)
        store.append("two", to: .buttonEvent)
        store.clear(.buttonEvent)

        XCTAssertEqual(store.previewText(for: .buttonEvent), "")
        XCTAssertEqual(store.exportText(for: .buttonEvent), "")
    }

    func testMonitorButtonEventLogLine_includesMouseModifierFlags() {
        let controller = MonitorViewController()

        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: CGPoint(x: 32, y: 48),
            mouseButton: .left
        )!
        event.flags = [.maskShift, .maskCommand]
        event.setIntegerValueField(.mouseEventDeltaX, value: 4)
        event.setIntegerValueField(.mouseEventDeltaY, value: -2)
        event.setIntegerValueField(.eventSourceUserData, value: 42)

        let rendered = controller.buttonEventLogLine(for: event)
        XCTAssertTrue(rendered.contains("mods:[⇧ ⌘]"))
        XCTAssertTrue(rendered.contains("flags:0x"))
        XCTAssertTrue(rendered.contains("userData: 42"))
    }

    func testMonitorButtonEventLogLine_includesFlagsChangedPhaseAndModifierFlags() {
        let controller = MonitorViewController()

        let event = CGEvent(source: nil)!
        event.type = .flagsChanged
        event.setIntegerValueField(.keyboardEventKeycode, value: Int64(KeyCode.optionL))
        event.flags = [.maskAlternate, .maskShift]

        let rendered = controller.buttonEventLogLine(for: event)
        XCTAssertTrue(rendered.contains("flagsChanged"))
        XCTAssertTrue(rendered.contains("phase: down"))
        XCTAssertTrue(rendered.contains("mods:[⇧ ⌥]"))
        XCTAssertTrue(rendered.contains("flags:0x"))
    }

    func testMonitorButtonEventLogLine_includesKeyDownModifiersAndKeyName() {
        let controller = MonitorViewController()

        let event = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 0,
            keyDown: true
        )!
        event.flags = [.maskCommand, .maskShift]

        let rendered = controller.buttonEventLogLine(for: event)
        XCTAssertTrue(rendered.contains("keyDown"))
        XCTAssertTrue(rendered.contains("key:"))
        XCTAssertTrue(rendered.contains("keyCode: 0"))
        XCTAssertTrue(rendered.contains("mods:[⇧ ⌘]"))
        XCTAssertTrue(rendered.contains("flags:0x"))
    }

    func testButtonUtilsIndex_returnsOnlyMatchingTypeAndCodeCandidates() {
        let matchingTrigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let matchingWithDifferentModifiers = RecordedEvent(type: .mouse, code: 3, modifiers: UInt(CGEventFlags.maskCommand.rawValue), displayComponents: ["⌘", "🖱4"], deviceFilter: nil)
        let wrongTypeTrigger = RecordedEvent(type: .keyboard, code: 3, modifiers: 0, displayComponents: ["F"], deviceFilter: nil)
        let wrongCodeTrigger = RecordedEvent(type: .mouse, code: 4, modifiers: 0, displayComponents: ["🖱5"], deviceFilter: nil)

        let matchingBinding = ButtonBinding(triggerEvent: matchingTrigger, systemShortcutName: "mouseLeftClick", isEnabled: true)
        let matchingWithDifferentModifiersBinding = ButtonBinding(triggerEvent: matchingWithDifferentModifiers, systemShortcutName: "custom::56:0", isEnabled: true)
        let wrongTypeBinding = ButtonBinding(triggerEvent: wrongTypeTrigger, systemShortcutName: "mouseRightClick", isEnabled: true)
        let wrongCodeBinding = ButtonBinding(triggerEvent: wrongCodeTrigger, systemShortcutName: "mouseMiddleClick", isEnabled: true)

        Options.shared.buttons.binding = [
            matchingBinding,
            matchingWithDifferentModifiersBinding,
            wrongTypeBinding,
            wrongCodeBinding,
        ]
        ButtonUtils.shared.invalidateCache()

        let candidates = ButtonUtils.shared.getButtonBindings(for: .mouse, code: 3)

        XCTAssertEqual(
            Set(candidates.map(\.id)),
            Set([matchingBinding.id, matchingWithDifferentModifiersBinding.id])
        )
    }

    func testButtonCore_dispatchEventMask_excludesPrimaryMouseButtons() {
        let core = ButtonCore.shared

        func contains(_ type: CGEventType, in mask: CGEventMask) -> Bool {
            let typeMask = CGEventMask(1 << type.rawValue)
            return mask & typeMask != 0
        }

        XCTAssertFalse(contains(.leftMouseDown, in: core.dispatchEventMask))
        XCTAssertFalse(contains(.leftMouseUp, in: core.dispatchEventMask))
        XCTAssertFalse(contains(.rightMouseDown, in: core.dispatchEventMask))
        XCTAssertFalse(contains(.rightMouseUp, in: core.dispatchEventMask))
        XCTAssertTrue(contains(.otherMouseDown, in: core.dispatchEventMask))
        XCTAssertTrue(contains(.otherMouseUp, in: core.dispatchEventMask))
        XCTAssertTrue(contains(.keyDown, in: core.dispatchEventMask))
        XCTAssertTrue(contains(.keyUp, in: core.dispatchEventMask))
    }

    func testButtonCore_primaryObservationMask_includesPrimaryMouseButtons() {
        let core = ButtonCore.shared

        func contains(_ type: CGEventType, in mask: CGEventMask) -> Bool {
            let typeMask = CGEventMask(1 << type.rawValue)
            return mask & typeMask != 0
        }

        XCTAssertTrue(contains(.leftMouseDown, in: core.primaryObservationEventMask))
        XCTAssertTrue(contains(.leftMouseUp, in: core.primaryObservationEventMask))
        XCTAssertTrue(contains(.rightMouseDown, in: core.primaryObservationEventMask))
        XCTAssertTrue(contains(.rightMouseUp, in: core.primaryObservationEventMask))
        XCTAssertFalse(contains(.otherMouseDown, in: core.primaryObservationEventMask))
        XCTAssertFalse(contains(.otherMouseUp, in: core.primaryObservationEventMask))
        XCTAssertFalse(contains(.keyDown, in: core.primaryObservationEventMask))
        XCTAssertFalse(contains(.keyUp, in: core.primaryObservationEventMask))
    }

    private func configureGestureBinding(
        gestureType: MouseGestureType,
        action: String,
        code: UInt16 = 3,
        parameters: MouseGestureParameters? = nil
    ) {
        let trigger = RecordedEvent(
            type: .mouse,
            code: code,
            modifiers: 0,
            displayComponents: ["🖱4"],
            deviceFilter: nil
        )
        Options.shared.buttons.binding = [
            ButtonBinding(
                triggerEvent: trigger,
                systemShortcutName: action,
                isEnabled: true,
                gestureType: gestureType,
                gestureParameters: parameters
            )
        ]
        ButtonUtils.shared.invalidateCache()
    }

    private func mouseButtonEvent(
        phase: InputPhase,
        timestamp: TimeInterval,
        code: UInt16 = 3
    ) -> InputEvent {
        let type: CGEventType = phase == .down ? .otherMouseDown : .otherMouseUp
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: CGPoint(x: 40, y: 40),
            mouseButton: .center
        )!
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(code))
        event.timestamp = UInt64(timestamp * 1_000_000_000.0)
        return InputEvent(fromCGEvent: event)
    }

    private func scrollWheelEvent(
        vertical: Int32,
        horizontal: Int32,
        timestamp: TimeInterval
    ) -> CGEvent {
        let wheelCount: UInt32 = horizontal == 0 ? 1 : 2
        let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: wheelCount,
            wheel1: vertical,
            wheel2: horizontal,
            wheel3: 0
        )!
        event.timestamp = UInt64(timestamp * 1_000_000_000.0)
        ScrollEvent.isTrackpadCallCount = ScrollEvent.isTrackpadCallSamplingRate - 1
        return event
    }

    private func dragMotionEvent(
        deltaX: Int64,
        deltaY: Int64,
        timestamp: TimeInterval
    ) -> CGEvent {
        let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDragged,
            mouseCursorPosition: CGPoint(x: 40 + CGFloat(deltaX), y: 40 + CGFloat(deltaY)),
            mouseButton: .center
        )!
        event.setIntegerValueField(.mouseEventButtonNumber, value: 3)
        event.setIntegerValueField(.mouseEventDeltaX, value: deltaX)
        event.setIntegerValueField(.mouseEventDeltaY, value: deltaY)
        event.timestamp = UInt64(timestamp * 1_000_000_000.0)
        return event
    }

}

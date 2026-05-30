import XCTest
@testable import Mos_Debug

final class ButtonUtilsCacheTests: XCTestCase {

    override func setUp() {
        super.setUp()
        Options.shared.buttons.binding = []
        ButtonUtils.shared.clearTestingTargetApplicationProvider()
        ButtonUtils.shared.invalidateCache()
    }

    override func tearDown() {
        Options.shared.buttons.binding = []
        ButtonUtils.shared.clearTestingTargetApplicationProvider()
        ButtonUtils.shared.invalidateCache()
        super.tearDown()
    }

    func testInvalidateCache_causesFreshLoad() {
        ButtonUtils.shared.invalidateCache()
        let bindings = ButtonUtils.shared.getButtonBindings()
        XCTAssertNotNil(bindings)
    }

    func testGetButtonBindings_preparesCustomCache() {
        let trigger = RecordedEvent(type: .mouse, code: 3, modifiers: 0, displayComponents: ["🖱4"], deviceFilter: nil)
        let binding = ButtonBinding(triggerEvent: trigger, systemShortcutName: "custom::56:0", isEnabled: true)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let loaded = ButtonUtils.shared.getButtonBindings()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].cachedCustomCode, 56)
        XCTAssertEqual(loaded[0].cachedCustomModifiers, 0)

    }

    func testProfileResolver_noApplicationUsesGlobalBindings() {
        let global = [Self.binding(code: 3, action: "missionControl")]

        let resolution = ButtonBindingProfileResolver.resolve(
            globalBindings: global,
            application: nil
        )

        XCTAssertEqual(resolution.bindings.map(\.id), global.map(\.id))
        XCTAssertEqual(resolution.scopeKey, .global)
    }

    func testProfileResolver_inheritedApplicationUsesGlobalBindings() {
        let global = [Self.binding(code: 3, action: "missionControl")]
        let app = Application(path: "/Applications/Inherited.app")
        app.inherit = true
        app.buttons = Self.buttons([Self.binding(code: 4, action: "launchpad")])

        let resolution = ButtonBindingProfileResolver.resolve(
            globalBindings: global,
            application: app
        )

        XCTAssertEqual(resolution.bindings.map(\.id), global.map(\.id))
        XCTAssertEqual(resolution.scopeKey, .global)
    }

    func testProfileResolver_customApplicationButtonsOverrideGlobalBindings() {
        let global = [Self.binding(code: 3, action: "missionControl")]
        let appBinding = Self.binding(code: 4, action: "launchpad")
        let app = Application(path: "/Applications/Custom.app")
        app.inherit = false
        app.buttons = Self.buttons([appBinding])

        let resolution = ButtonBindingProfileResolver.resolve(
            globalBindings: global,
            application: app
        )

        XCTAssertEqual(resolution.bindings.map(\.id), [appBinding.id])
        XCTAssertEqual(resolution.scopeKey, .application(path: app.path))
    }

    func testProfileResolver_emptyApplicationButtonsSuppressGlobalBindings() {
        let global = [Self.binding(code: 3, action: "missionControl")]
        let app = Application(path: "/Applications/Empty.app")
        app.inherit = false
        app.buttons = Self.buttons([])

        let resolution = ButtonBindingProfileResolver.resolve(
            globalBindings: global,
            application: app
        )

        XCTAssertTrue(resolution.bindings.isEmpty)
        XCTAssertEqual(resolution.scopeKey, .application(path: app.path))
    }

    func testProfileResolver_legacyScrollOnlyApplicationFallsBackToGlobalBindings() {
        let global = [Self.binding(code: 3, action: "missionControl")]
        let app = Application(path: "/Applications/LegacyScrollOnly.app")
        app.inherit = false
        app.buttons = nil

        let resolution = ButtonBindingProfileResolver.resolve(
            globalBindings: global,
            application: app
        )

        XCTAssertEqual(resolution.bindings.map(\.id), global.map(\.id))
        XCTAssertEqual(resolution.scopeKey, .global)
    }

    func testGetButtonBindings_refreshesWhenApplicationScopeChanges() {
        let globalBinding = Self.binding(code: 3, action: "missionControl")
        let appBinding = Self.binding(code: 4, action: "launchpad")
        let app = Application(path: "/Applications/Scoped.app")
        app.inherit = false
        app.buttons = Self.buttons([appBinding])
        var currentApplication: Application?

        Options.shared.buttons.binding = [globalBinding]
        ButtonUtils.shared.setTestingTargetApplicationProvider {
            currentApplication
        }

        XCTAssertEqual(ButtonUtils.shared.getButtonBindings().map(\.id), [globalBinding.id])

        currentApplication = app
        XCTAssertEqual(ButtonUtils.shared.getButtonBindings().map(\.id), [appBinding.id])

        currentApplication = nil
        XCTAssertEqual(ButtonUtils.shared.getButtonBindings().map(\.id), [globalBinding.id])
    }

    func testGetBestMatchingBinding_legacyBindingWithoutGestureTypeMatchesSingleClick() {
        let binding = Self.binding(code: 3, action: "missionControl", gestureType: nil)
        Options.shared.buttons.binding = [binding]
        ButtonUtils.shared.invalidateCache()

        let event = InputEvent(
            type: .mouse,
            code: 3,
            modifiers: [],
            phase: .down,
            source: .hidPP,
            device: nil
        )

        XCTAssertEqual(
            ButtonUtils.shared.getBestMatchingBinding(for: event, gestureType: .singleClick)?.id,
            binding.id
        )
    }

    private static func binding(
        code: UInt16,
        action: String,
        gestureType: MouseGestureType? = .singleClick
    ) -> ButtonBinding {
        return ButtonBinding(
            triggerEvent: RecordedEvent(
                type: .mouse,
                code: code,
                modifiers: 0,
                displayComponents: ["Mouse \(code)"],
                deviceFilter: nil
            ),
            systemShortcutName: action,
            isEnabled: true,
            gestureType: gestureType
        )
    }

    private static func buttons(_ bindings: [ButtonBinding]) -> OPTIONS_BUTTONS_DEFAULT {
        let options = OPTIONS_BUTTONS_DEFAULT()
        options.binding = bindings
        return options
    }
}

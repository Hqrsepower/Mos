//
//  ButtonUtils.swift
//  Mos
//  按钮绑定工具类 - 获取配置和管理绑定 (带缓存)
//  Created by Claude on 2025/8/10.
//  Copyright © 2025年 Caldis. All rights reserved.
//

import Cocoa

struct ButtonBindingTriggerKey: Hashable {
    let type: EventType
    let code: UInt16
}

struct ButtonBindingProfileResolution {
    let bindings: [ButtonBinding]
    let scopeKey: ButtonBindingScopeKey
}

enum ButtonBindingScopeKey: Equatable {
    case global
    case application(path: String)
}

enum ButtonBindingProfileResolver {
    static func resolve(
        globalBindings: [ButtonBinding],
        application: Application?
    ) -> ButtonBindingProfileResolution {
        guard let application = application else {
            return ButtonBindingProfileResolution(bindings: globalBindings, scopeKey: .global)
        }

        guard !application.inherit else {
            return ButtonBindingProfileResolution(bindings: globalBindings, scopeKey: .global)
        }

        guard let appButtons = application.buttons else {
            return ButtonBindingProfileResolution(bindings: globalBindings, scopeKey: .global)
        }

        return ButtonBindingProfileResolution(
            bindings: appButtons.binding,
            scopeKey: .application(path: application.path)
        )
    }
}

enum ButtonBindingSaveTarget {
    case global
    case application(Application)

    var bindings: [ButtonBinding] {
        switch self {
        case .global:
            return Options.shared.buttons.binding
        case .application(let application):
            return application.buttons?.binding ?? []
        }
    }

    func save(_ bindings: [ButtonBinding]) {
        switch self {
        case .global:
            Options.shared.buttons.binding = bindings
        case .application(let application):
            let buttons = application.buttons ?? OPTIONS_BUTTONS_DEFAULT()
            buttons.binding = bindings
            application.buttons = buttons
        }
        ButtonUtils.shared.invalidateCache()
    }
}

class ButtonUtils {

    // 单例
    static let shared = ButtonUtils()
    init() {}

    // MARK: - 缓存

    /// 缓存的绑定列表 (已预解析 custom:: 字段)
    private var cachedBindings: [ButtonBinding] = []
    private var cachedBindingsByTriggerKey: [ButtonBindingTriggerKey: [ButtonBinding]] = [:]
    private var isDirty = true
    private var cachedScopeKey: ButtonBindingScopeKey?
    private var testingTargetApplicationProvider: (() -> Application?)?

    // MARK: - 获取按钮绑定配置

    /// 获取当前应用的按钮绑定配置 (带缓存和预解析)
    /// - Returns: 按钮绑定列表
    func getButtonBindings() -> [ButtonBinding] {
        refreshCacheIfNeeded()
        return cachedBindings
    }

    func getButtonBindings(for type: EventType, code: UInt16) -> [ButtonBinding] {
        refreshCacheIfNeeded()
        return cachedBindingsByTriggerKey[ButtonBindingTriggerKey(type: type, code: code)] ?? []
    }

    func getBestMatchingBinding(
        for event: InputEvent,
        where predicate: ((ButtonBinding) -> Bool)? = nil
    ) -> ButtonBinding? {
        let candidates = getMatchingBindings(for: event)
        var bestBinding: ButtonBinding?
        var bestPriority = Int.min

        for binding in candidates {
            if let predicate, !predicate(binding) {
                continue
            }
            guard let priority = binding.triggerEvent.matchPriority(for: event) else { continue }
            if priority > bestPriority {
                bestBinding = binding
                bestPriority = priority
            }
        }

        return bestBinding
    }

    func getMatchingBindings(for event: InputEvent) -> [ButtonBinding] {
        return getButtonBindings(for: event.type, code: event.code).filter { binding in
            guard binding.isEnabled else { return false }
            return binding.triggerEvent.matchPriority(for: event) != nil
        }
    }

    func getBestMatchingBinding(
        for event: InputEvent,
        gestureType: MouseGestureType
    ) -> ButtonBinding? {
        return getBestMatchingBinding(for: event) { binding in
            binding.effectiveGestureType == gestureType
        }
    }

    func availableGestureTypes(for event: InputEvent) -> Set<MouseGestureType> {
        return Set(getMatchingBindings(for: event).map(\.effectiveGestureType))
    }

    /// 标记缓存失效 (绑定变更后调用)
    func invalidateCache() {
        isDirty = true
        cachedScopeKey = nil
    }

    private func refreshCacheIfNeeded() {
        let resolution = ButtonBindingProfileResolver.resolve(
            globalBindings: Options.shared.buttons.binding,
            application: getTargetApplication()
        )
        guard isDirty || cachedScopeKey != resolution.scopeKey else { return }

        cachedBindings = resolution.bindings.map { binding in
            var b = binding
            b.prepareCustomCache()
            return b
        }

        cachedBindingsByTriggerKey = Dictionary(grouping: cachedBindings) { binding in
            ButtonBindingTriggerKey(
                type: binding.triggerEvent.type,
                code: binding.triggerEvent.code
            )
        }

        cachedScopeKey = resolution.scopeKey
        isDirty = false
    }

    // MARK: - 分应用支持

    /// 获取当前焦点应用的配置对象
    /// - Returns: Application 对象或 nil
    private func getTargetApplication() -> Application? {
        if let testingTargetApplicationProvider {
            return testingTargetApplicationProvider()
        }
        return ScrollUtils.shared.getTargetApplication(from: NSWorkspace.shared.frontmostApplication)
    }

    func setTestingTargetApplicationProvider(_ provider: @escaping () -> Application?) {
        testingTargetApplicationProvider = provider
        invalidateCache()
    }

    func clearTestingTargetApplicationProvider() {
        testingTargetApplicationProvider = nil
        invalidateCache()
    }
}

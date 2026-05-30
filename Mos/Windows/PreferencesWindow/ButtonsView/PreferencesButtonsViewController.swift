//
//  PreferencesButtonsViewController.swift
//  Mos
//  按钮绑定配置界面
//  Created by Claude on 2025/8/10.
//  Copyright © 2025年 Caldis. All rights reserved.
//

import Cocoa

class PreferencesButtonsViewController: NSViewController {

    // MARK: - Recorder
    private var recorder = KeyRecorder()
    private var gestureRecorderPopover: MouseGestureCapturePopoverController?

    // MARK: - Data
    private var buttonBindings: [ButtonBinding] = []
    private var currentOpenTargetPopover: OpenTargetConfigPopover?
    var bindingSaveTarget: ButtonBindingSaveTarget = .global {
        didSet {
            guard isViewLoaded else { return }
            loadOptionsToView()
        }
    }
    var isBindingEditingEnabled = true {
        didSet {
            guard isViewLoaded else { return }
            updateEditingAvailability()
        }
    }

    // MARK: - UI Elements
    // 表格
    @IBOutlet weak var tableHead: NSVisualEffectView!
    @IBOutlet weak var tableView: NSTableView!
    @IBOutlet weak var tableEmpty: NSView!
    @IBOutlet weak var tableFoot: NSView!
    // 按钮
    @IBOutlet weak var createButton: PrimaryButton!
    @IBOutlet weak var addButton: NSButton!
    @IBOutlet weak var delButton: NSButton!
    // Logi HID 活动指示器 (底部右下角 spinner, 仅与 UI 呈现相关, 不参与业务逻辑判定)
    @IBOutlet weak var activityIndicator: NSProgressIndicator!
    private var latencyWarningLabel: NSTextField?
    private var advancedMappingButton: NSButton?
    private var advancedMappingPopover: MouseGestureMappingPopoverController?

    // MARK: - Activity Indicator State (UI-only)
    /// 最短可见时长 (秒): 防止快速结束的查询让 spinner 只闪一下造成困惑.
    private static let activityIndicatorMinVisibleDuration: TimeInterval = 0.5
    /// popover 可见时的轮询间隔 (秒); 只在 popover show 期间开启, 关闭即停.
    private static let activityPopoverPollInterval: TimeInterval = 0.25
    /// 热区 overlay 尺寸 (pt). spinner 本身只有 12pt, 直接作为 hover 热区太小;
    /// 和冲突图标 ButtonTableCellView.conflictHitSize=28 取齐, hover 体验一致.
    private static let activityHitSize: CGFloat = 28
    /// 透明热区容器, 覆盖在 spinner 中心位置, 承担 tracking area — spinner 本身不做事件.
    private var activityHitOverlay: NSView?
    /// spinner 开始动画的时间戳 (主线程读写).
    private var activityIndicatorShownAt: Date?
    /// busy 翻回 false 但未满最短时长时的延迟停止任务; 若中途再次 busy=true 则取消.
    private var pendingActivityStopWorkItem: DispatchWorkItem?
    /// hover popover 与其 content VC (懒创建, 仅在首次 hover 时产生).
    /// content VC 复用 AdaptivePopover, 自动算尺寸 — 本 VC 只管文案更新.
    private var activityPopover: NSPopover?
    private var activityPopoverContent: ActivityPopoverViewController?
    /// popover 展示期间的轮询 timer; 关闭时必须 invalidate.
    private var activityPopoverPollTimer: Timer?
    /// spinner 上的 tracking area, bounds 变化时需重建.
    private var activityTrackingArea: NSTrackingArea?

    override func viewDidLoad() {
        super.viewDidLoad()
        // 设置代理
        recorder.delegate = self
        tableView.delegate = self
        tableView.dataSource = self
        // 读取设置
        loadOptionsToView()
        setupAdvancedMappingButton()
        setupLatencyWarningLabel()
        updateLatencyWarning()
        // 指示器: tooltip + 订阅 Manager 活动状态变化通知
        setupActivityIndicator()
    }

    override func viewWillAppear() {
        // 检查表格数据
        toggleNoDataHint()
        // 设置录制按钮回调
        setupRecordButtonCallback()
        // 触发一次冲突状态刷新 (30s 内最多跑一次,异步)
        LogiCenter.shared.refreshReportingStates()
        // 面板出现时同步一次当前 busy 状态, 避免错过此前发出的通知
        syncActivityIndicatorWithManager()
    }

    override func viewWillDisappear() {
        // 切 tab / 关窗时彻底收敛 popover + 轮询, 避免后台空转.
        closeActivityPopoverIfNeeded()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        pendingActivityStopWorkItem?.cancel()
        activityPopoverPollTimer?.invalidate()
        activityPopover?.performClose(nil)
    }

    // 添加
    @IBAction func addItemClick(_ sender: NSButton) {
        presentGestureRecorder(from: sender, replacing: nil)
    }
    // 删除
    @IBAction func removeItemClick(_ sender: NSButton) {
        // 确保选择了行
        guard tableView.selectedRow != -1 else { return }
        // 统一通过 removeButtonBinding 处理删除逻辑
        let binding = buttonBindings[tableView.selectedRow]
        removeButtonBinding(id: binding.id)
        // 更新删除按钮状态
        updateDelButtonState()
    }
}

/**
 * 数据持久化
 **/
extension PreferencesButtonsViewController {
    // 从 Options 加载到界面
    func loadOptionsToView() {
        buttonBindings = bindingSaveTarget.bindings
        tableView.reloadData()
        toggleNoDataHint()
        updateEditingAvailability()
        updateLatencyWarning()
    }

    private func collectButtonBindingCodes() -> Set<UInt16> {
        var codes = Set<UInt16>()
        for binding in ButtonUtils.shared.getButtonBindings() where binding.isEnabled && binding.triggerEvent.type == .mouse {
            codes.insert(binding.triggerEvent.code)
        }
        return codes
    }

    // 保存界面到 Options, 并同步 divert 状态
    func syncViewWithOptions() {
        bindingSaveTarget.save(buttonBindings)
        // 绑定变更后同步 HID++ divert: 只 divert 有绑定的按键
        if case .global = bindingSaveTarget {
            let codes = collectButtonBindingCodes()
            LogiCenter.shared.setUsage(source: .buttonBinding, codes: codes)
        }
        updateLatencyWarning()
    }

    // 更新删除按钮状态
    func updateDelButtonState() {
        delButton.isEnabled = isBindingEditingEnabled && tableView.selectedRow != -1
        advancedMappingButton?.isEnabled = isBindingEditingEnabled && selectedMouseTriggerEvent() != nil
    }

    // 设置录制按钮回调
    private func setupRecordButtonCallback() {
        createButton.onMouseDown = { [weak self] target in
            self?.presentGestureRecorder(from: target, replacing: nil)
        }
    }
    
    private func addRecordedEvent(
        _ event: InputEvent,
        gestureType: MouseGestureType = .singleClick,
        gestureParameters: MouseGestureParameters? = nil
    ) {
        let recordedEvent = normalizedRecordedEventForButtonBinding(from: event)
        let candidate = ButtonBinding(
            triggerEvent: recordedEvent,
            systemShortcutName: "",
            isEnabled: false,
            gestureType: gestureType,
            gestureParameters: gestureParameters
        )
        let normalizedDuplicate = buttonBindings.contains(where: { $0.triggerIdentity == candidate.triggerIdentity })

        if normalizedDuplicate {
            if let existing = buttonBindings.first(where: { $0.triggerIdentity == candidate.triggerIdentity }) {
                highlightExistingRow(with: existing.id)
            }
            return
        }

        buttonBindings.append(candidate)
        tableView.reloadData()
        toggleNoDataHint()
        notifyBLEHIDPPUnstableIfNeeded(for: recordedEvent)
        syncViewWithOptions()
        updateLatencyWarning()
    }

    private func notifyBLEHIDPPUnstableIfNeeded(for event: RecordedEvent) {
        guard event.type == .mouse,
              LogiCenter.shared.isLogiCode(event.code) else { return }
        let status = ButtonCapturePresentationStatus.from(
            LogiCenter.shared.buttonCaptureDiagnosis(forMosCode: event.code)
        )
        guard status == .bleHIDPPUnstable else { return }
        LogiCenter.shared.showBLEHIDPPUnstableToast(forMosCode: event.code)
    }

    // 高亮已存在的行 (用于重复录制的视觉反馈)
    private func highlightExistingRow(with id: UUID) {
        guard let row = buttonBindings.firstIndex(where: { $0.id == id }) else { return }
        tableView.deselectAll(nil)
        tableView.scrollRowToVisible(row)
        if let cellView = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ButtonTableCellView {
            cellView.highlight()
        }
    }

    // 删除按钮绑定
    func removeButtonBinding(id: UUID) {
        buttonBindings.removeAll(where: { $0.id == id })
        tableView.reloadData()
        toggleNoDataHint()
        syncViewWithOptions()
    }

    /// 更新按钮绑定
    /// - Parameters:
    ///   - id: 绑定记录的唯一标识
    ///   - shortcut: 系统快捷键对象,nil 表示清除绑定
    func updateButtonBinding(id: UUID, with shortcut: SystemShortcut.Shortcut?) {
        guard let index = buttonBindings.firstIndex(where: { $0.id == id }) else { return }

        let oldBinding = buttonBindings[index]

        let updatedBinding: ButtonBinding
        if let shortcut = shortcut {
            // 绑定快捷键:直接使用快捷键的 identifier
            updatedBinding = ButtonBinding(
                id: oldBinding.id,
                triggerEvent: oldBinding.triggerEvent,
                systemShortcutName: shortcut.identifier,
                isEnabled: true,
                createdAt: oldBinding.createdAt,
                gestureType: oldBinding.gestureType,
                gestureParameters: oldBinding.gestureParameters
            )
        } else {
            // 清除绑定:保持触发事件,清空快捷键名称并禁用
            updatedBinding = ButtonBinding(
                id: oldBinding.id,
                triggerEvent: oldBinding.triggerEvent,
                systemShortcutName: "",
                isEnabled: false,
                createdAt: oldBinding.createdAt,
                gestureType: oldBinding.gestureType,
                gestureParameters: oldBinding.gestureParameters
            )
        }

        buttonBindings[index] = updatedBinding
        syncViewWithOptions()
    }

    /// 更新按钮绑定 (自定义快捷键)
    func updateButtonBinding(id: UUID, withCustomName name: String) {
        guard let index = buttonBindings.firstIndex(where: { $0.id == id }) else { return }
        let old = buttonBindings[index]
        buttonBindings[index] = ButtonBinding(
            id: old.id,
            triggerEvent: old.triggerEvent,
            systemShortcutName: name,
            isEnabled: true,
            createdAt: old.createdAt,
            gestureType: old.gestureType,
            gestureParameters: old.gestureParameters
        )
        syncViewWithOptions()
    }

    /// 更新按钮绑定 ("打开应用" 动作)
    func updateButtonBinding(id: UUID, withOpenTarget payload: OpenTargetPayload) {
        guard let index = buttonBindings.firstIndex(where: { $0.id == id }) else { return }
        let old = buttonBindings[index]
        buttonBindings[index] = ButtonBinding(
            id: old.id,
            triggerEvent: old.triggerEvent,
            openTarget: payload,
            isEnabled: true,
            createdAt: old.createdAt,
            gestureType: old.gestureType,
            gestureParameters: old.gestureParameters
        )
        syncViewWithOptions()
        tableView.reloadData()
    }

    func replaceButtonBinding(_ binding: ButtonBinding) {
        guard buttonBindings.contains(where: { $0.id == binding.id }) else { return }
        buttonBindings = ButtonBindingReplacement.replacing(binding, in: buttonBindings)
        tableView.reloadData()
        toggleNoDataHint()
        syncViewWithOptions()
        updateLatencyWarning()
    }

    private func replaceTrigger(for id: UUID, with captured: MouseGestureCapturedTrigger) {
        guard let index = buttonBindings.firstIndex(where: { $0.id == id }) else { return }
        let old = buttonBindings[index]
        let normalizedTrigger = normalizedRecordedEventForButtonBinding(from: captured.triggerEvent)

        let updated: ButtonBinding
        if let payload = old.openTarget {
            updated = ButtonBinding(
                id: old.id,
                triggerEvent: normalizedTrigger,
                openTarget: payload,
                isEnabled: old.isEnabled,
                createdAt: old.createdAt,
                gestureType: captured.gestureType,
                gestureParameters: captured.gestureParameters
            )
        } else {
            updated = ButtonBinding(
                id: old.id,
                triggerEvent: normalizedTrigger,
                systemShortcutName: old.systemShortcutName,
                isEnabled: old.isEnabled,
                createdAt: old.createdAt,
                gestureType: captured.gestureType,
                gestureParameters: captured.gestureParameters
            )
        }

        buttonBindings = ButtonBindingReplacement.replacing(updated, in: buttonBindings)
        tableView.reloadData()
        toggleNoDataHint()
        notifyBLEHIDPPUnstableIfNeeded(for: normalizedTrigger)
        syncViewWithOptions()
        updateLatencyWarning()
    }

    private func presentGestureRecorder(from sourceView: NSView, replacing binding: ButtonBinding?) {
        guard isBindingEditingEnabled else { return }
        let popover = MouseGestureCapturePopoverController()
        gestureRecorderPopover = popover
        popover.onCommit = { [weak self] captured in
            guard let self = self else { return }
            if let binding {
                self.replaceTrigger(for: binding.id, with: captured)
            } else {
                let event = InputEvent(
                    type: captured.triggerEvent.type,
                    code: captured.triggerEvent.code,
                    modifiers: CGEventFlags(rawValue: UInt64(captured.triggerEvent.modifiers)),
                    phase: .down,
                    source: .hidPP,
                    device: nil
                )
                self.addRecordedEvent(
                    event,
                    gestureType: captured.gestureType,
                    gestureParameters: captured.gestureParameters
                )
            }
            self.gestureRecorderPopover = nil
        }
        popover.onCancel = { [weak self] in
            self?.gestureRecorderPopover = nil
        }
        popover.show(at: sourceView)
    }

    private func normalizedRecordedEventForButtonBinding(from event: RecordedEvent) -> RecordedEvent {
        guard event.type == .mouse,
              LogiCenter.shared.isLogiCode(event.code) else { return event }
        return event.normalizedForButtonBinding(
            diagnosis: LogiCenter.shared.buttonCaptureDiagnosis(forMosCode: event.code)
        )
    }

    private func updateEditingAvailability() {
        createButton?.isEnabled = isBindingEditingEnabled
        addButton?.isEnabled = isBindingEditingEnabled
        delButton?.isEnabled = isBindingEditingEnabled && tableView?.selectedRow != -1
        tableView?.isEnabled = isBindingEditingEnabled
    }

    private func updateLatencyWarning() {
        latencyWarningLabel?.isHidden = !ButtonBindingLatencyWarning.hasSingleClickLatency(in: buttonBindings)
    }

    private func setupAdvancedMappingButton() {
        guard advancedMappingButton == nil else { return }
        let button = NSButton(
            title: NSLocalizedString("Advanced…", comment: "Open advanced mouse gesture mapping editor"),
            target: self,
            action: #selector(openAdvancedMappingEditor(_:))
        )
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        button.translatesAutoresizingMaskIntoConstraints = false
        tableFoot.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: delButton.trailingAnchor, constant: 8),
            button.centerYAnchor.constraint(equalTo: delButton.centerYAnchor),
        ])
        advancedMappingButton = button
        updateDelButtonState()
    }

    private func setupLatencyWarningLabel() {
        guard latencyWarningLabel == nil else { return }
        let label = NSTextField(wrappingLabelWithString: NSLocalizedString("Single-click actions may be delayed slightly while Mos waits to see whether a second click occurs.", comment: "Mouse gesture single/double click latency warning"))
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = NSColor.secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isHidden = true
        tableFoot.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: (advancedMappingButton ?? addButton).trailingAnchor, constant: 12),
            label.trailingAnchor.constraint(lessThanOrEqualTo: tableFoot.trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
        ])
        latencyWarningLabel = label
    }

    private func selectedMouseTriggerEvent() -> RecordedEvent? {
        guard tableView.selectedRow >= 0,
              tableView.selectedRow < buttonBindings.count else { return nil }
        let trigger = buttonBindings[tableView.selectedRow].triggerEvent
        guard trigger.type == .mouse else { return nil }
        return trigger
    }

    @objc private func openAdvancedMappingEditor(_ sender: NSButton) {
        guard let trigger = selectedMouseTriggerEvent(),
              isBindingEditingEnabled else { return }
        let mapping = MouseGestureButtonMapping.reconstruct(triggerEvent: trigger, from: buttonBindings)
        let popover = MouseGestureMappingPopoverController(mapping: mapping)
        advancedMappingPopover = popover
        popover.onCommit = { [weak self] mapping in
            guard let self = self else { return }
            self.buttonBindings = mapping.applying(to: self.buttonBindings)
            self.tableView.reloadData()
            self.toggleNoDataHint()
            self.syncViewWithOptions()
            self.updateDelButtonState()
            self.advancedMappingPopover = nil
        }
        popover.onCancel = { [weak self] in
            self?.advancedMappingPopover = nil
        }
        popover.show(at: sender)
    }

    private func presentOpenTargetPopover(forBindingID id: UUID) {
        guard let index = buttonBindings.firstIndex(where: { $0.id == id }) else { return }
        guard let row = tableView.row(forBinding: id, in: buttonBindings) else { return }
        guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ButtonTableCellView else { return }

        let existing = buttonBindings[index].openTarget

        let popover = OpenTargetConfigPopover()
        currentOpenTargetPopover = popover
        popover.onCommit = { [weak self] payload in
            self?.updateButtonBinding(id: id, withOpenTarget: payload)
            self?.currentOpenTargetPopover = nil
        }
        popover.onCancel = { [weak self] in
            self?.currentOpenTargetPopover = nil
        }
        popover.show(at: cell.actionPopUpButton, existing: existing)
    }
}

final class MouseGestureCapturePopoverController: NSObject, NSPopoverDelegate {
    private static let eventNotification = Notification.Name("MouseGestureCapturePopoverController.event")
    private static let cancelNotification = Notification.Name("MouseGestureCapturePopoverController.cancel")

    static let visibleCaptureModes: [MouseGestureCaptureMode] = [.automatic]
    static let recorderInstructionText = NSLocalizedString(
        "Perform a mouse gesture:\n• Click\n• Double-click\n• Hold\n• Hold + Scroll\n• Hold + Drag",
        comment: "Automatic mouse gesture recorder instruction"
    )

    var onCommit: ((MouseGestureCapturedTrigger) -> Void)?
    var onCancel: (() -> Void)?

    private let popover = NSPopover()
    private var recorder = MouseGestureCaptureRecorder(mode: .automatic)
    private var captured: MouseGestureCapturedTrigger?
    private var interceptor: Interceptor?
    private var holdTimer: Timer?
    private var clickTimer: Timer?
    private var didComplete = false

    private let statusLabel = NSTextField(labelWithString: "")
    private let capturedLabel = NSTextField(labelWithString: "")
    private let confirmButton = NSButton(title: NSLocalizedString("Use Gesture", comment: "Confirm captured mouse gesture"), target: nil, action: nil)
    private let retryButton = NSButton(title: NSLocalizedString("Try Again", comment: "Retry captured mouse gesture"), target: nil, action: nil)

    deinit {
        stopRecording()
    }

    func show(at sourceView: NSView) {
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = buildContentViewController()
        popover.show(relativeTo: sourceView.bounds, of: sourceView, preferredEdge: .maxY)
        startRecording()
    }

    func popoverDidClose(_ notification: Notification) {
        stopRecording()
        if !didComplete {
            onCancel?()
        }
    }

    private func buildContentViewController() -> NSViewController {
        let controller = NSViewController()
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: NSLocalizedString("Record Action", comment: "Mouse gesture capture popover title"))
        title.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(title)

        let instructionLabel = NSTextField(wrappingLabelWithString: Self.recorderInstructionText)
        instructionLabel.textColor = NSColor.secondaryLabelColor
        instructionLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(instructionLabel)

        statusLabel.stringValue = NSLocalizedString("Waiting for mouse input…", comment: "Mouse gesture recorder armed status")
        statusLabel.textColor = NSColor.secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(statusLabel)

        capturedLabel.stringValue = ""
        capturedLabel.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        capturedLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(capturedLabel)

        let cancelButton = NSButton(title: NSLocalizedString("Cancel", comment: "Cancel mouse gesture recording"), target: self, action: #selector(cancel))
        cancelButton.bezelStyle = .rounded
        retryButton.target = self
        retryButton.action = #selector(retry)
        retryButton.bezelStyle = .rounded
        retryButton.isHidden = true
        confirmButton.target = self
        confirmButton.action = #selector(confirm)
        confirmButton.bezelStyle = .rounded
        confirmButton.isEnabled = false

        let buttons = NSStackView(views: [cancelButton, retryButton, confirmButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(buttons)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 320),
            title.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            title.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),

            instructionLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),
            instructionLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            instructionLabel.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            statusLabel.topAnchor.constraint(equalTo: instructionLabel.bottomAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            capturedLabel.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
            capturedLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            capturedLabel.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            buttons.topAnchor.constraint(equalTo: capturedLabel.bottomAnchor, constant: 14),
            buttons.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
        ])

        controller.view = container
        return controller
    }

    private func startRecording() {
        stopRecording()
        recorder = MouseGestureCaptureRecorder(mode: .automatic)
        recorder.arm()
        captured = nil
        capturedLabel.stringValue = ""
        retryButton.isHidden = true
        confirmButton.isEnabled = false
        statusLabel.stringValue = NSLocalizedString("Waiting for mouse input…", comment: "Mouse gesture recorder armed status")
        NotificationCenter.default.addObserver(self, selector: #selector(handleCaptureEvent(_:)), name: Self.eventNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleCancelEvent(_:)), name: Self.cancelNotification, object: nil)
        scheduleHoldTimer()

        do {
            interceptor = try Interceptor(
                event: eventMask,
                handleBy: { _, type, event, _ in
                    if event.getIntegerValueField(.eventSourceUserData) == MosEventMarker.syntheticCustom {
                        return nil
                    }
                    if type == .keyDown, event.keyCode == KeyCode.escape {
                        DispatchQueue.main.async {
                            NotificationCenter.default.post(name: MouseGestureCapturePopoverController.cancelNotification, object: nil)
                        }
                        return nil
                    }
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: MouseGestureCapturePopoverController.eventNotification,
                            object: event,
                            userInfo: ["type": type.rawValue]
                        )
                    }
                    return nil
                },
                listenOn: .cgSessionEventTap,
                placeAt: .headInsertEventTap,
                for: .defaultTap
            )
        } catch {
            statusLabel.stringValue = NSLocalizedString("Unable to start recording. Check Accessibility permission.", comment: "Mouse gesture recorder accessibility error")
        }
    }

    private func stopRecording() {
        interceptor?.stop()
        interceptor = nil
        holdTimer?.invalidate()
        clickTimer?.invalidate()
        holdTimer = nil
        clickTimer = nil
        NotificationCenter.default.removeObserver(self, name: Self.eventNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: Self.cancelNotification, object: nil)
    }

    private var eventMask: CGEventMask {
        return CGEventMask(1 << CGEventType.otherMouseDown.rawValue) |
            CGEventMask(1 << CGEventType.otherMouseUp.rawValue) |
            CGEventMask(1 << CGEventType.otherMouseDragged.rawValue) |
            CGEventMask(1 << CGEventType.scrollWheel.rawValue) |
            CGEventMask(1 << CGEventType.keyDown.rawValue)
    }

    @objc private func handleCaptureEvent(_ notification: Notification) {
        guard let rawType = notification.userInfo?["type"] as? UInt32,
              let type = CGEventType(rawValue: rawType) else { return }
        let event = notification.object as! CGEvent

        let timestamp = ProcessInfo.processInfo.systemUptime
        let captured: MouseGestureCapturedTrigger?
        switch type {
        case .otherMouseDown:
            captured = recorder.handle(.buttonDown(InputEvent(fromCGEvent: event), timestamp: timestamp))
            scheduleHoldTimer()
        case .otherMouseUp:
            captured = recorder.handle(.buttonUp(InputEvent(fromCGEvent: event), timestamp: timestamp))
            scheduleClickTimerIfNeeded()
        case .otherMouseDragged:
            captured = recorder.handle(.pointer(
                deltaX: Double(event.getIntegerValueField(.mouseEventDeltaX)),
                deltaY: Double(-event.getIntegerValueField(.mouseEventDeltaY)),
                timestamp: timestamp
            ))
        case .scrollWheel:
            captured = recorder.handle(.scroll(
                deltaX: Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2)),
                deltaY: Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1)),
                timestamp: timestamp
            ))
        default:
            captured = nil
        }
        if let captured {
            capture(captured)
        }
    }

    private func scheduleHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: MouseGestureThresholds.default.holdThreshold, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if let captured = self.recorder.handle(.timer(timestamp: ProcessInfo.processInfo.systemUptime)) {
                self.capture(captured)
            }
        }
    }

    private func scheduleClickTimerIfNeeded() {
        guard case .pendingSingleClick = recorder.state else { return }
        clickTimer?.invalidate()
        clickTimer = Timer.scheduledTimer(withTimeInterval: MouseGestureThresholds.default.doubleClickInterval, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if let captured = self.recorder.handle(.timer(timestamp: ProcessInfo.processInfo.systemUptime)) {
                self.capture(captured)
            }
        }
    }

    private func capture(_ captured: MouseGestureCapturedTrigger) {
        self.captured = captured
        capturedLabel.stringValue = String(
            format: NSLocalizedString("Detected: %@", comment: "Mouse gesture recorder detected result"),
            ButtonBindingTriggerLabelFormatter.label(for: captured)
        )
        statusLabel.stringValue = NSLocalizedString("Review the detected gesture before saving.", comment: "Mouse gesture recorder captured status")
        retryButton.isHidden = false
        confirmButton.isEnabled = true
        stopRecording()
    }

    @objc private func cancel() {
        didComplete = true
        recorder.handle(.cancel)
        stopRecording()
        popover.performClose(nil)
        onCancel?()
    }

    @objc private func handleCancelEvent(_ notification: Notification) {
        cancel()
    }

    @objc private func retry() {
        recorder.retry()
        startRecording()
    }

    @objc private func confirm() {
        guard let captured = recorder.confirmCapturedTrigger() ?? captured else { return }
        didComplete = true
        onCommit?(captured)
        popover.performClose(nil)
    }
}

final class MouseGestureMappingPopoverController: NSObject, NSPopoverDelegate {
    static let dragDistanceSliderMinimum: Double = 4
    static let dragDistanceSliderMaximum: Double = 240

    enum SliderKind: CaseIterable {
        case clickTime
        case dragDistance
        case scrollActivation
        case scrollRepeat
        case directionLock
    }

    struct SliderSpec: Equatable {
        let title: String
        let leadingHint: String
        let trailingHint: String
        let tooltip: String
    }

    var onCommit: ((MouseGestureButtonMapping) -> Void)?
    var onCancel: (() -> Void)?

    private let popover = NSPopover()
    private var mapping: MouseGestureButtonMapping
    private var actionPopUps: [MouseGestureMappingSlot: NSPopUpButton] = [:]
    private let dragModePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let scrollModePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let firingModePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let dragStack = NSStackView()
    private let scrollStack = NSStackView()
    private let clickSlider = NSSlider(value: 0.25, minValue: 0.08, maxValue: 0.60, target: nil, action: nil)
    private let dragSlider = NSSlider(
        value: MouseGestureThresholds.default.dragDistanceThreshold,
        minValue: MouseGestureMappingPopoverController.dragDistanceSliderMinimum,
        maxValue: MouseGestureMappingPopoverController.dragDistanceSliderMaximum,
        target: nil,
        action: nil
    )
    private let directionSlider = NSSlider(value: 6, minValue: 0, maxValue: 24, target: nil, action: nil)
    private let scrollActivationSlider = NSSlider(value: 1, minValue: 0.5, maxValue: 12, target: nil, action: nil)
    private let scrollRepeatSlider = NSSlider(value: 3, minValue: 1, maxValue: 24, target: nil, action: nil)
    private let advancedDisclosureButton = NSButton(title: NSLocalizedString("Advanced", comment: "Gesture mapping advanced section toggle"), target: nil, action: nil)
    private let advancedStack = NSStackView()
    private var didComplete = false
    private var didManuallyChangeFiringMode = false

    init(mapping: MouseGestureButtonMapping) {
        self.mapping = mapping
        super.init()
    }

    static func sliderSpec(for kind: SliderKind) -> SliderSpec {
        switch kind {
        case .clickTime:
            return SliderSpec(
                title: NSLocalizedString("Click time threshold", comment: "Gesture mapping click time setting"),
                leadingHint: NSLocalizedString("Shorter", comment: "Gesture mapping slider low endpoint"),
                trailingHint: NSLocalizedString("Longer", comment: "Gesture mapping slider high endpoint"),
                tooltip: NSLocalizedString("Defines how long a press can be held before becoming a Hold gesture. Longer values give more time to release and still count as a click; very short values make slower clicks become holds.", comment: "Gesture mapping click threshold help")
            )
        case .dragDistance:
            return SliderSpec(
                title: NSLocalizedString("Drag distance threshold", comment: "Gesture mapping drag distance setting"),
                leadingHint: NSLocalizedString("More sensitive", comment: "Gesture mapping slider low endpoint"),
                trailingHint: NSLocalizedString("Less sensitive", comment: "Gesture mapping slider high endpoint"),
                tooltip: NSLocalizedString("Pointer distance required before a held-button movement becomes a drag gesture. Lower values trigger with less movement; higher values require dragging farther.", comment: "Gesture mapping drag threshold help")
            )
        case .scrollActivation:
            return SliderSpec(
                title: NSLocalizedString("Scroll activation threshold", comment: "Gesture mapping scroll activation setting"),
                leadingHint: NSLocalizedString("More sensitive", comment: "Gesture mapping slider low endpoint"),
                trailingHint: NSLocalizedString("More deliberate", comment: "Gesture mapping slider high endpoint"),
                tooltip: NSLocalizedString("Wheel movement required before the first Hold + Scroll action runs. Lower values trigger with less scrolling; higher values require a more deliberate scroll.", comment: "Gesture mapping scroll activation help")
            )
        case .scrollRepeat:
            return SliderSpec(
                title: NSLocalizedString("Scroll action repeat threshold", comment: "Gesture mapping scroll repeat setting"),
                leadingHint: NSLocalizedString("Faster repeat", comment: "Gesture mapping slider low endpoint"),
                trailingHint: NSLocalizedString("Slower repeat", comment: "Gesture mapping slider high endpoint"),
                tooltip: NSLocalizedString("Additional wheel movement required before a repeating scroll action runs again while the button remains held. Releasing the button stops the repeat.", comment: "Gesture mapping scroll repeat help")
            )
        case .directionLock:
            return SliderSpec(
                title: NSLocalizedString("Direction lock", comment: "Gesture mapping direction lock setting"),
                leadingHint: NSLocalizedString("Flexible", comment: "Gesture mapping slider low endpoint"),
                trailingHint: NSLocalizedString("Strict", comment: "Gesture mapping slider high endpoint"),
                tooltip: NSLocalizedString("How strongly one direction must dominate before directional drag is recognized. Higher values reduce accidental diagonal recognition.", comment: "Gesture mapping direction lock help")
            )
        }
    }

    static func visibleDragSlots(for mode: MouseGestureDragInterpretationMode) -> [MouseGestureMappingSlot] {
        switch mode {
        case .directional:
            return [.dragLeft, .dragRight, .dragUp, .dragDown]
        case .anyDirection:
            return [.dragAny]
        }
    }

    static func visibleScrollSlots(for mode: MouseGestureScrollInterpretationMode) -> [MouseGestureMappingSlot] {
        switch mode {
        case .verticalDirectional:
            return [.scrollUp, .scrollDown]
        case .horizontalDirectional:
            return [.scrollLeft, .scrollRight]
        case .anyDirection:
            return [.scrollAny]
        }
    }

    func show(at sourceView: NSView) {
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = buildContentViewController()
        popover.show(relativeTo: sourceView.bounds, of: sourceView, preferredEdge: .maxY)
    }

    func popoverDidClose(_ notification: Notification) {
        if !didComplete {
            onCancel?()
        }
    }

    private func buildContentViewController() -> NSViewController {
        let controller = NSViewController()
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: String(
            format: NSLocalizedString("%@ Mapping", comment: "Mouse gesture mapping editor title"),
            mouseButtonName(for: mapping.triggerEvent)
        ))
        title.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(title)

        let sensitivity = NSStackView()
        sensitivity.orientation = .vertical
        sensitivity.spacing = 8
        sensitivity.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(sensitivity)
        configureSliders()
        sensitivity.addArrangedSubview(sliderRow(
            kind: .clickTime,
            slider: clickSlider
        ))
        sensitivity.addArrangedSubview(sliderRow(
            kind: .dragDistance,
            slider: dragSlider
        ))
        sensitivity.addArrangedSubview(sliderRow(
            kind: .scrollActivation,
            slider: scrollActivationSlider
        ))
        sensitivity.addArrangedSubview(sliderRow(
            kind: .scrollRepeat,
            slider: scrollRepeatSlider
        ))

        advancedDisclosureButton.setButtonType(.switch)
        advancedDisclosureButton.state = .off
        advancedDisclosureButton.target = self
        advancedDisclosureButton.action = #selector(advancedDisclosureChanged(_:))
        advancedDisclosureButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(advancedDisclosureButton)

        advancedStack.orientation = .vertical
        advancedStack.spacing = 8
        advancedStack.isHidden = true
        advancedStack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(advancedStack)
        advancedStack.addArrangedSubview(sliderRow(kind: .directionLock, slider: directionSlider))

        let dragTitle = sectionTitle(NSLocalizedString("Drag actions", comment: "Gesture mapping drag actions section"))
        container.addSubview(dragTitle)
        let dragModeRow = popupRow(
            title: NSLocalizedString("Drag mode", comment: "Gesture mapping drag mode setting"),
            popUp: dragModePopUp
        )
        dragModeRow.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(dragModeRow)
        dragStack.orientation = .vertical
        dragStack.spacing = 6
        dragStack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(dragStack)

        let scrollTitle = sectionTitle(NSLocalizedString("Scroll actions", comment: "Gesture mapping scroll actions section"))
        container.addSubview(scrollTitle)
        let modeRow = popupRow(
            title: NSLocalizedString("Scroll mode", comment: "Gesture mapping scroll mode setting"),
            popUp: scrollModePopUp
        )
        let firingRow = popupRow(
            title: NSLocalizedString("Firing mode", comment: "Gesture mapping firing mode setting"),
            popUp: firingModePopUp
        )
        modeRow.translatesAutoresizingMaskIntoConstraints = false
        firingRow.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(modeRow)
        container.addSubview(firingRow)

        scrollStack.orientation = .vertical
        scrollStack.spacing = 6
        scrollStack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scrollStack)
        configureModePopUps()
        rebuildDragActions()
        rebuildScrollActions()

        let cancelButton = NSButton(title: NSLocalizedString("Cancel", comment: "Cancel gesture mapping editor"), target: self, action: #selector(cancel))
        let saveButton = NSButton(title: NSLocalizedString("Save", comment: "Save gesture mapping editor"), target: self, action: #selector(save))
        for button in [cancelButton, saveButton] {
            button.bezelStyle = .rounded
        }
        let buttons = NSStackView(views: [cancelButton, saveButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(buttons)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 520),
            title.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            title.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),

            sensitivity.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            sensitivity.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            sensitivity.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            advancedDisclosureButton.topAnchor.constraint(equalTo: sensitivity.bottomAnchor, constant: 10),
            advancedDisclosureButton.leadingAnchor.constraint(equalTo: title.leadingAnchor),

            advancedStack.topAnchor.constraint(equalTo: advancedDisclosureButton.bottomAnchor, constant: 8),
            advancedStack.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            advancedStack.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            dragTitle.topAnchor.constraint(equalTo: advancedStack.bottomAnchor, constant: 14),
            dragTitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            dragTitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            dragModeRow.topAnchor.constraint(equalTo: dragTitle.bottomAnchor, constant: 8),
            dragModeRow.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            dragModeRow.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            dragStack.topAnchor.constraint(equalTo: dragModeRow.bottomAnchor, constant: 8),
            dragStack.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            dragStack.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            scrollTitle.topAnchor.constraint(equalTo: dragStack.bottomAnchor, constant: 14),
            scrollTitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            scrollTitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            modeRow.topAnchor.constraint(equalTo: scrollTitle.bottomAnchor, constant: 8),
            modeRow.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            modeRow.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            firingRow.topAnchor.constraint(equalTo: modeRow.bottomAnchor, constant: 8),
            firingRow.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            firingRow.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            scrollStack.topAnchor.constraint(equalTo: firingRow.bottomAnchor, constant: 8),
            scrollStack.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            scrollStack.trailingAnchor.constraint(equalTo: title.trailingAnchor),

            buttons.topAnchor.constraint(equalTo: scrollStack.bottomAnchor, constant: 14),
            buttons.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
        ])

        controller.view = container
        return controller
    }

    private func configureSliders() {
        clickSlider.doubleValue = mapping.parameters.clickTimeThreshold ?? MouseGestureThresholds.default.clickTimeThreshold
        dragSlider.doubleValue = mapping.parameters.dragDistanceThreshold ?? MouseGestureThresholds.default.dragDistanceThreshold
        directionSlider.doubleValue = mapping.parameters.directionLockThreshold ?? MouseGestureThresholds.default.directionLockThreshold
        scrollActivationSlider.doubleValue = mapping.parameters.scrollActivationThreshold ?? MouseGestureThresholds.default.scrollActivationThreshold
        scrollRepeatSlider.doubleValue = mapping.parameters.scrollRepeatThreshold ?? 3.0
        for slider in [clickSlider, dragSlider, directionSlider, scrollActivationSlider, scrollRepeatSlider] {
            slider.target = self
            slider.action = #selector(sliderChanged(_:))
        }
    }

    private func configureModePopUps() {
        dragModePopUp.removeAllItems()
        let dragModes: [(String, MouseGestureDragInterpretationMode)] = [
            (NSLocalizedString("Directional", comment: "Gesture mapping drag mode"), .directional),
            (NSLocalizedString("Any direction", comment: "Gesture mapping drag mode"), .anyDirection),
        ]
        for mode in dragModes {
            dragModePopUp.addItem(withTitle: mode.0)
            dragModePopUp.lastItem?.representedObject = mode.1
        }
        selectRepresentedObject(mapping.parameters.dragInterpretationMode ?? .directional, in: dragModePopUp)
        dragModePopUp.target = self
        dragModePopUp.action = #selector(dragModeChanged(_:))

        scrollModePopUp.removeAllItems()
        let modes: [(String, MouseGestureScrollInterpretationMode)] = [
            (NSLocalizedString("Vertical", comment: "Gesture mapping scroll mode"), .verticalDirectional),
            (NSLocalizedString("Horizontal", comment: "Gesture mapping scroll mode"), .horizontalDirectional),
            (NSLocalizedString("Any direction", comment: "Gesture mapping scroll mode"), .anyDirection),
        ]
        for mode in modes {
            scrollModePopUp.addItem(withTitle: mode.0)
            scrollModePopUp.lastItem?.representedObject = mode.1
        }
        selectRepresentedObject(mapping.parameters.scrollInterpretationMode ?? .verticalDirectional, in: scrollModePopUp)
        scrollModePopUp.target = self
        scrollModePopUp.action = #selector(scrollModeChanged(_:))

        firingModePopUp.removeAllItems()
        let firingModes: [(String, MouseGestureActionFiringMode)] = [
            (NSLocalizedString("Once per hold", comment: "Gesture mapping action firing mode"), .oncePerHold),
            (NSLocalizedString("Repeat by threshold", comment: "Gesture mapping action firing mode"), .repeatByThreshold),
        ]
        for mode in firingModes {
            firingModePopUp.addItem(withTitle: mode.0)
            firingModePopUp.lastItem?.representedObject = mode.1
        }
        selectRepresentedObject(mapping.parameters.actionFiringMode ?? .oncePerHold, in: firingModePopUp)
        firingModePopUp.target = self
        firingModePopUp.action = #selector(firingModeChanged(_:))
    }

    private func sliderRow(kind: SliderKind, slider: NSSlider) -> NSView {
        let spec = Self.sliderSpec(for: kind)
        let titleLabel = NSTextField(labelWithString: spec.title)
        titleLabel.widthAnchor.constraint(equalToConstant: 140).isActive = true
        titleLabel.toolTip = spec.tooltip
        slider.toolTip = spec.tooltip
        let leadingLabel = endpointLabel(spec.leadingHint, tooltip: spec.tooltip)
        let trailingLabel = endpointLabel(spec.trailingHint, tooltip: spec.tooltip)
        let row = NSStackView(views: [titleLabel, leadingLabel, slider, trailingLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.toolTip = spec.tooltip
        return row
    }

    private func endpointLabel(_ text: String, tooltip: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = NSColor.secondaryLabelColor
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.alignment = .center
        label.widthAnchor.constraint(equalToConstant: 82).isActive = true
        label.toolTip = tooltip
        return label
    }

    private func popupRow(title: String, popUp: NSPopUpButton) -> NSStackView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.widthAnchor.constraint(equalToConstant: 140).isActive = true
        let row = NSStackView(views: [titleLabel, popUp])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func actionRow(slot: MouseGestureMappingSlot, label: String) -> NSView {
        let titleLabel = NSTextField(labelWithString: label)
        titleLabel.widthAnchor.constraint(equalToConstant: 80).isActive = true
        let popUp = makeActionPopUp(slot: slot)
        actionPopUps[slot] = popUp
        let row = NSStackView(views: [titleLabel, popUp])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func makeActionPopUp(slot: MouseGestureMappingSlot) -> NSPopUpButton {
        let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
        popUp.identifier = NSUserInterfaceItemIdentifier(rawValue: slot.rawValue)
        popUp.removeAllItems()
        popUp.addItem(withTitle: NSLocalizedString("Unbound", comment: "Gesture mapping unbound action"))
        popUp.lastItem?.representedObject = ""
        for name in SystemShortcut.allShortcutNames {
            guard let shortcut = SystemShortcut.getShortcut(named: name),
                  shortcut.isAvailable else { continue }
            popUp.addItem(withTitle: shortcut.localizedName)
            popUp.lastItem?.representedObject = shortcut.identifier
        }
        let current = mapping.actions[slot]?.systemShortcutName ?? ""
        selectRepresentedObject(current, in: popUp)
        popUp.target = self
        popUp.action = #selector(actionChanged(_:))
        return popUp
    }

    private func rebuildDragActions() {
        dragStack.arrangedSubviews.forEach {
            dragStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for key in [MouseGestureMappingSlot.dragLeft, .dragRight, .dragUp, .dragDown, .dragAny] {
            actionPopUps[key] = nil
        }

        let slots = Self.visibleDragSlots(for: mapping.parameters.dragInterpretationMode ?? .directional)
        for slot in slots {
            dragStack.addArrangedSubview(actionRow(slot: slot, label: slot == .dragAny ? NSLocalizedString("Drag", comment: "Any direction drag action slot") : label(for: slot)))
        }
    }

    private func rebuildScrollActions() {
        scrollStack.arrangedSubviews.forEach {
            scrollStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for key in [MouseGestureMappingSlot.scrollUp, .scrollDown, .scrollLeft, .scrollRight, .scrollAny] {
            actionPopUps[key] = nil
        }

        let slots = Self.visibleScrollSlots(for: mapping.parameters.scrollInterpretationMode ?? .verticalDirectional)
        for slot in slots {
            scrollStack.addArrangedSubview(actionRow(slot: slot, label: slot == .scrollAny ? NSLocalizedString("Scroll", comment: "Any direction scroll action slot") : label(for: slot)))
        }
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func label(for slot: MouseGestureMappingSlot) -> String {
        switch slot {
        case .dragAny:
            return NSLocalizedString("Any", comment: "Any direction drag action slot")
        case .dragLeft, .scrollLeft: return NSLocalizedString("Left", comment: "Gesture mapping direction label")
        case .dragRight, .scrollRight: return NSLocalizedString("Right", comment: "Gesture mapping direction label")
        case .dragUp, .scrollUp: return NSLocalizedString("Up", comment: "Gesture mapping direction label")
        case .dragDown, .scrollDown: return NSLocalizedString("Down", comment: "Gesture mapping direction label")
        case .scrollAny: return NSLocalizedString("Any", comment: "Any direction scroll action slot")
        }
    }

    private func mouseButtonName(for triggerEvent: RecordedEvent) -> String {
        guard triggerEvent.type == .mouse else {
            return triggerEvent.displayComponents.joined(separator: " ")
        }
        switch triggerEvent.code {
        case 2:
            return NSLocalizedString("Middle Button", comment: "Mouse button label")
        case 3:
            return NSLocalizedString("Back Button", comment: "Mouse button label")
        case 4:
            return NSLocalizedString("Forward Button", comment: "Mouse button label")
        default:
            return String(
                format: NSLocalizedString("Mouse Button %@", comment: "Mouse button label"),
                "\(triggerEvent.code)"
            )
        }
    }

    private func selectRepresentedObject<T: Equatable>(_ value: T, in popUp: NSPopUpButton) {
        for (index, item) in popUp.itemArray.enumerated() {
            if item.representedObject as? T == value {
                popUp.selectItem(at: index)
                return
            }
        }
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        mapping.parameters.clickTimeThreshold = clickSlider.doubleValue
        mapping.parameters.dragDistanceThreshold = dragSlider.doubleValue
        mapping.parameters.directionLockThreshold = directionSlider.doubleValue
        mapping.parameters.scrollActivationThreshold = scrollActivationSlider.doubleValue
        mapping.parameters.scrollRepeatThreshold = scrollRepeatSlider.doubleValue
        mapping.parameters.mappingID = mapping.mappingID
    }

    @objc private func advancedDisclosureChanged(_ sender: NSButton) {
        advancedStack.isHidden = sender.state != .on
    }

    @objc private func dragModeChanged(_ sender: NSPopUpButton) {
        guard let mode = sender.selectedItem?.representedObject as? MouseGestureDragInterpretationMode else { return }
        mapping.parameters.dragInterpretationMode = mode
        if mode == .anyDirection,
           mapping.actions[.dragAny] == nil {
            mapping.actions[.dragAny] = mapping.actions[.dragLeft] ?? mapping.actions[.dragRight] ?? mapping.actions[.dragUp] ?? mapping.actions[.dragDown] ?? .unbound
        }
        rebuildDragActions()
    }

    @objc private func scrollModeChanged(_ sender: NSPopUpButton) {
        guard let mode = sender.selectedItem?.representedObject as? MouseGestureScrollInterpretationMode else { return }
        mapping.parameters.scrollInterpretationMode = mode
        if mode == .anyDirection,
           mapping.actions[.scrollAny] == nil {
            mapping.actions[.scrollAny] = mapping.actions[.scrollUp] ?? mapping.actions[.scrollDown] ?? mapping.actions[.scrollLeft] ?? mapping.actions[.scrollRight] ?? .unbound
        }
        rebuildScrollActions()
    }

    @objc private func firingModeChanged(_ sender: NSPopUpButton) {
        guard let mode = sender.selectedItem?.representedObject as? MouseGestureActionFiringMode else { return }
        didManuallyChangeFiringMode = true
        mapping.parameters.actionFiringMode = mode
    }

    @objc private func actionChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.identifier?.rawValue,
              let slot = MouseGestureMappingSlot(rawValue: raw) else { return }
        let shortcutName = sender.selectedItem?.representedObject as? String ?? ""
        mapping.actions[slot] = shortcutName.isEmpty ? .unbound : MouseGestureMappingAction(systemShortcutName: shortcutName)
        if !shortcutName.isEmpty,
           slot == .scrollAny || !slot.isDrag,
           !didManuallyChangeFiringMode {
            mapping.parameters.actionFiringMode = suggestedFiringMode(for: shortcutName)
            selectRepresentedObject(mapping.parameters.actionFiringMode ?? .oncePerHold, in: firingModePopUp)
        }
    }

    private func suggestedFiringMode(for shortcutName: String) -> MouseGestureActionFiringMode {
        let stepLike = [
            "volumeUp", "volumeDown", "brightnessUp", "brightnessDown",
            "nextTrack", "previousTrack", "nextTab", "previousTab",
            "moveSpaceLeft", "moveSpaceRight",
        ]
        return stepLike.contains(shortcutName) ? .repeatByThreshold : .oncePerHold
    }

    @objc private func cancel() {
        didComplete = true
        popover.performClose(nil)
        onCancel?()
    }

    @objc private func save() {
        sliderChanged(clickSlider)
        mapping.parameters.mappingID = mapping.mappingID
        didComplete = true
        onCommit?(mapping)
        popover.performClose(nil)
    }
}

final class PreferencesButtonsWithApplicationViewController: NSViewController {
    private var currentTargetApplication: Application?
    private var buttonsViewController: PreferencesButtonsViewController?
    private let inheritGlobalButton = NSButton(checkboxWithTitle: NSLocalizedString("Inherit Global Bindings", comment: "App-specific button bindings inherit checkbox"), target: nil, action: nil)
    private let customChoiceStack = NSStackView()
    private let contentContainer = NSView()
    private let appIconView = NSImageView()
    private let appNameField = NSTextField(labelWithString: "")
    private let modeHintField = NSTextField(wrappingLabelWithString: "")

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 430))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildView()
        embedButtonsViewController()
        reloadMode()
    }

    func updateTargetApplication(with target: Application?) {
        currentTargetApplication = target
        guard isViewLoaded else { return }
        reloadMode()
    }

    private func buildView() {
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 10
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        appIconView.imageScaling = .scaleProportionallyUpOrDown
        appIconView.translatesAutoresizingMaskIntoConstraints = false
        header.addArrangedSubview(appIconView)
        appNameField.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        header.addArrangedSubview(appNameField)

        inheritGlobalButton.target = self
        inheritGlobalButton.action = #selector(inheritGlobalButtonChanged(_:))
        inheritGlobalButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(inheritGlobalButton)

        modeHintField.textColor = NSColor.secondaryLabelColor
        modeHintField.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        modeHintField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(modeHintField)

        customChoiceStack.orientation = .horizontal
        customChoiceStack.alignment = .centerY
        customChoiceStack.spacing = 8
        customChoiceStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(customChoiceStack)

        let copyButton = NSButton(
            title: NSLocalizedString("Copy Global Bindings", comment: "App-specific button bindings copy global action"),
            target: self,
            action: #selector(copyGlobalBindings)
        )
        let emptyButton = NSButton(
            title: NSLocalizedString("Start Empty", comment: "App-specific button bindings empty custom action"),
            target: self,
            action: #selector(startEmptyBindings)
        )
        for button in [copyButton, emptyButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            customChoiceStack.addArrangedSubview(button)
        }

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentContainer)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            appIconView.widthAnchor.constraint(equalToConstant: 28),
            appIconView.heightAnchor.constraint(equalToConstant: 28),

            inheritGlobalButton.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            inheritGlobalButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),

            modeHintField.topAnchor.constraint(equalTo: inheritGlobalButton.bottomAnchor, constant: 6),
            modeHintField.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            modeHintField.trailingAnchor.constraint(equalTo: header.trailingAnchor),

            customChoiceStack.topAnchor.constraint(equalTo: modeHintField.bottomAnchor, constant: 8),
            customChoiceStack.leadingAnchor.constraint(equalTo: header.leadingAnchor),

            contentContainer.topAnchor.constraint(equalTo: customChoiceStack.bottomAnchor, constant: 10),
            contentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func embedButtonsViewController() {
        let controller = Utils.instantiateControllerFromStoryboard(withIdentifier: PANEL_IDENTIFIER.buttons) as PreferencesButtonsViewController
        addChild(controller)
        contentContainer.addSubview(controller.view)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            controller.view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            controller.view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
        buttonsViewController = controller
    }

    private func reloadMode() {
        guard let application = currentTargetApplication else { return }
        appIconView.image = application.getIcon()
        appIconView.toolTip = application.path
        appNameField.stringValue = application.getName()

        let hasCustomButtons = application.buttons != nil && !application.inherit
        inheritGlobalButton.state = hasCustomButtons ? .off : .on
        customChoiceStack.isHidden = hasCustomButtons || inheritGlobalButton.state == .on

        if hasCustomButtons {
            modeHintField.stringValue = NSLocalizedString("This app uses custom button gesture bindings.", comment: "App-specific button bindings custom mode hint")
            buttonsViewController?.bindingSaveTarget = .application(application)
            buttonsViewController?.isBindingEditingEnabled = true
        } else {
            modeHintField.stringValue = NSLocalizedString("This app uses global button gesture bindings.", comment: "App-specific button bindings inherited mode hint")
            buttonsViewController?.bindingSaveTarget = .global
            buttonsViewController?.isBindingEditingEnabled = false
        }
    }

    @objc private func inheritGlobalButtonChanged(_ sender: NSButton) {
        guard let application = currentTargetApplication else { return }
        if sender.state == .on {
            application.inherit = true
            ButtonUtils.shared.invalidateCache()
            reloadMode()
            return
        }

        modeHintField.stringValue = NSLocalizedString("Choose how to start custom button bindings for this app.", comment: "App-specific button bindings choice hint")
        customChoiceStack.isHidden = false
        buttonsViewController?.isBindingEditingEnabled = false
    }

    @objc private func copyGlobalBindings() {
        guard let application = currentTargetApplication else { return }
        application.inherit = false
        ButtonBindingSaveTarget.application(application).save(Options.shared.buttons.binding)
        reloadMode()
    }

    @objc private func startEmptyBindings() {
        guard let application = currentTargetApplication else { return }
        application.inherit = false
        ButtonBindingSaveTarget.application(application).save([])
        reloadMode()
    }
}

/**
 * 表格区域渲染及操作
 **/
extension PreferencesButtonsViewController: NSTableViewDelegate, NSTableViewDataSource {
    // 无数据
    func toggleNoDataHint() {
        let hasData = buttonBindings.count != 0
        updateViewVisibility(view: createButton, visible: !hasData)
        updateViewVisibility(view: tableEmpty, visible: !hasData)
        updateViewVisibility(view: tableHead, visible: hasData)
        updateViewVisibility(view: tableFoot, visible: hasData)
    }
    private func updateViewVisibility(view: NSView, visible: Bool) {
        view.isHidden = !visible
        view.animator().alphaValue = visible ? 1 : 0
    }
    
    // 表格数据源
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumnIdentifier = tableColumn?.identifier else { return nil }

        // 创建 Cell
        if let cell = tableView.makeView(withIdentifier: tableColumnIdentifier, owner: self) as? ButtonTableCellView {
            let binding = buttonBindings[row]

            cell.configure(
                with: binding,
                onShortcutSelected: { [weak self] shortcut in
                    self?.updateButtonBinding(id: binding.id, with: shortcut)
                },
                onCustomShortcutRecorded: { [weak self] customName in
                    self?.updateButtonBinding(id: binding.id, withCustomName: customName)
                },
                onOpenTargetSelectionRequested: { [weak self] in
                    self?.presentOpenTargetPopover(forBindingID: binding.id)
                },
                onTriggerRecordingRequested: { [weak self, weak cell] in
                    guard let self = self else { return }
                    self.presentGestureRecorder(
                        from: cell?.keyDisplayContainerView ?? self.view,
                        replacing: binding
                    )
                },
                onDeleteRequested: { [weak self] in
                    self?.removeButtonBinding(id: binding.id)
                },
                onBindingUpdated: { [weak self] updated in
                    self?.replaceButtonBinding(updated)
                }
            )
            return cell
        }

        return nil
    }
    
    // 行高
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        return 44
    }
    
    // 行数
    func numberOfRows(in tableView: NSTableView) -> Int {
        return buttonBindings.count
    }

    // 选择变化
    func tableViewSelectionDidChange(_ notification: Notification) {
        updateDelButtonState()
        updateEditingAvailability()
    }

    // Type Selection 支持
    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        guard row < buttonBindings.count else { return nil }
        let components = buttonBindings[row].triggerEvent.displayComponents
        // 去掉第一项（修饰键），只保留实际按键用于匹配
        let keyOnly = components.count > 1 ? Array(components.dropFirst()) : components
        return keyOnly.joined(separator: " ")
    }
}

// MARK: - Logi Activity Indicator
extension PreferencesButtonsViewController {
    /// 一次性配置: tooltip + tracking area + 订阅 Manager 的活动状态通知.
    /// 通知回调 (main-thread post) 直接驱动 NSProgressIndicator, 不做任何 HID 查询,
    /// 保证视图层与检测逻辑彻底解耦.
    fileprivate func setupActivityIndicator() {
        // 不设 toolTip: 自定义 NSPopover 信息更丰富 (phase / 设备 / 进度),
        // 两者并存会在 hover 时同时弹出系统黄色 tooltip + popover, 视觉冲突.
        activityIndicator.isDisplayedWhenStopped = false
        // 程序化加一个 28pt 透明热区 overlay 覆盖 spinner 中心 (对齐 ButtonTableCellView 的 conflictHitSize=28).
        // spinner 改 mini (12pt) 后热区需独立外扩, 否则 hover 很难命中.
        setupActivityHitOverlay()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleActivityStateChanged(_:)),
            name: LogiCenter.activityChanged,
            object: nil
        )
    }

    /// 在 spinner 中心覆盖一个不绘制内容的 NSView 做热区载体, tracking area 挂它上面.
    /// overlay 一次性加入 root view, 约束跟随 spinner center, 生命周期与 VC 一致, 无需 layout 回调重建.
    private func setupActivityHitOverlay() {
        let overlay = NSView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.centerXAnchor.constraint(equalTo: activityIndicator.centerXAnchor),
            overlay.centerYAnchor.constraint(equalTo: activityIndicator.centerYAnchor),
            overlay.widthAnchor.constraint(equalToConstant: Self.activityHitSize),
            overlay.heightAnchor.constraint(equalToConstant: Self.activityHitSize)
        ])
        activityHitOverlay = overlay

        let area = NSTrackingArea(
            rect: .zero,  // .inVisibleRect 模式下忽略 rect, 自动用 overlay 可见区域
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        overlay.addTrackingArea(area)
        activityTrackingArea = area
    }

    @objc private func handleActivityStateChanged(_ note: Notification) {
        syncActivityIndicatorWithManager()
    }

    /// 把当前 Manager.isBusy 映射到 spinner 的可见性, 带 500ms 最短显示;
    /// 同时把 busy=false 同步到 popover (若正在展示, 立即关闭).
    fileprivate func syncActivityIndicatorWithManager() {
        let busy = LogiCenter.shared.isBusy
        if busy {
            pendingActivityStopWorkItem?.cancel()
            pendingActivityStopWorkItem = nil
            if activityIndicatorShownAt == nil {
                activityIndicatorShownAt = Date()
                activityIndicator.startAnimation(nil)
            }
        } else {
            // 用户要求: loading 结束时 popover 同步回收 (即使还在 hover).
            closeActivityPopoverIfNeeded()
            scheduleActivityIndicatorStop()
        }
    }

    private func scheduleActivityIndicatorStop() {
        guard let shownAt = activityIndicatorShownAt else { return }
        let elapsed = Date().timeIntervalSince(shownAt)
        let minDuration = Self.activityIndicatorMinVisibleDuration
        if elapsed >= minDuration {
            stopActivityIndicatorNow()
            return
        }
        pendingActivityStopWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.stopActivityIndicatorNow()
        }
        pendingActivityStopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (minDuration - elapsed), execute: work)
    }

    private func stopActivityIndicatorNow() {
        pendingActivityStopWorkItem = nil
        activityIndicatorShownAt = nil
        activityIndicator.stopAnimation(nil)
    }

    // MARK: - Hover Popover

    override func mouseEntered(with event: NSEvent) {
        // 只对 spinner 的 tracking area 响应; 其他未来可能加的 tracking 不干扰.
        guard event.trackingArea === activityTrackingArea else {
            super.mouseEntered(with: event)
            return
        }
        // 不忙时不弹 (即便 tracking area 理论上已 hidden 了也兜一层)
        guard LogiCenter.shared.isBusy else { return }
        showActivityPopover()
    }

    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea === activityTrackingArea else {
            super.mouseExited(with: event)
            return
        }
        closeActivityPopoverIfNeeded()
    }

    /// 参考 `ButtonTableCellView.showConflictPopover` 的极简模式:
    /// - 每次 hover 进入新建一个 NSPopover, 不复用;
    /// - 用 `conflictPopover == nil` 作为互斥守卫;
    /// - hide 时同步 `close() + popover = nil`, 不依赖 delegate 回调.
    /// 这样避免 `performClose` 关闭动画或 `.transient` 自动行为引入的中间态,
    /// 用户 mouseExit 后立即重入时 guard 放行, popover 能即刻出现.
    private func showActivityPopover() {
        guard activityPopover == nil else { return }
        let popover = makeActivityPopover()
        activityPopover = popover
        refreshActivityPopoverContent()
        popover.show(relativeTo: activityIndicator.bounds,
                     of: activityIndicator,
                     preferredEdge: .maxY)
        // 打开轮询 (main RunLoop .common, menu tracking 期间也保持节奏);
        // 关闭由 closeActivityPopoverIfNeeded 统一收口, 不依赖 popoverDidClose.
        let timer = Timer(timeInterval: Self.activityPopoverPollInterval, repeats: true) { [weak self] _ in
            self?.refreshActivityPopoverContent()
        }
        RunLoop.main.add(timer, forMode: .common)
        activityPopoverPollTimer = timer
    }

    private func closeActivityPopoverIfNeeded() {
        activityPopoverPollTimer?.invalidate()
        activityPopoverPollTimer = nil
        activityPopover?.close()
        activityPopover = nil
        activityPopoverContent = nil
    }

    /// 从 Manager 拉快照并渲染. 没有活跃 session 时展示兜底文案 (过渡态).
    /// 尺寸自适应完全由 AdaptivePopover (content VC 的父类) 负责, 本方法只推文案.
    private func refreshActivityPopoverContent() {
        guard let content = activityPopoverContent else { return }
        let summary = LogiCenter.shared.currentActivitySummary
        content.setMessage(Self.formatActivitySummary(summary))
    }

    /// 聚合多个 session 成一行或多行简短文字.
    /// 单设备: "正在刷新冲突状态 · MX Master 3S · 5/12"
    /// 多设备: 每个设备一行
    private static func formatActivitySummary(_ summary: [SessionActivityStatus]) -> String {
        guard !summary.isEmpty else {
            return NSLocalizedString("button_activity_popover_fallback",
                                     comment: "Shown when busy state ends while popover is closing")
        }
        return summary.map { status -> String in
            let phaseLabel: String
            switch status.phase {
            case .discovery:
                phaseLabel = NSLocalizedString("button_activity_phase_discovery",
                                               comment: "Phase: initial handshake / feature discovery")
            case .reportingQuery:
                phaseLabel = NSLocalizedString("button_activity_phase_reporting",
                                               comment: "Phase: refreshing per-button conflict state")
            }
            var line = "\(phaseLabel) · \(status.deviceName)"
            if let progress = status.progress {
                line += " · \(progress.current)/\(progress.total)"
            }
            return line
        }.joined(separator: "\n")
    }

    private func makeActivityPopover() -> NSPopover {
        let popover = NSPopover()
        // .applicationDefined: 开合完全由 mouseEnter/Exit 控制, 无点击外部自动关闭的副作用,
        // 和 ButtonTableCellView 冲突图标 popover 行为对齐.
        popover.behavior = .applicationDefined
        popover.animates = true
        let content = ActivityPopoverViewController()
        popover.contentViewController = content
        activityPopoverContent = content
        return popover
    }
}

private extension NSTableView {
    func row(forBinding id: UUID, in bindings: [ButtonBinding]) -> Int? {
        return bindings.firstIndex(where: { $0.id == id })
    }
}

// MARK: - EventRecorderDelegate
extension PreferencesButtonsViewController: KeyRecorderDelegate {
    func validateRecordedEvent(_ recorder: KeyRecorder, event: InputEvent) -> Bool {
        let recordedEvent = normalizedRecordedEventForButtonBinding(from: event)
        let candidate = ButtonBinding(triggerEvent: recordedEvent, systemShortcutName: "", isEnabled: false)
        return !buttonBindings.contains(where: { $0.triggerIdentity == candidate.triggerIdentity })
    }

    func onEventRecorded(_ recorder: KeyRecorder, didRecordEvent event: InputEvent, isDuplicate: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + KeyRecorder.recordingFeedbackDelay(isDuplicate: isDuplicate)) { [weak self] in
            self?.addRecordedEvent(event)
        }
    }

    private func normalizedRecordedEventForButtonBinding(from event: InputEvent) -> RecordedEvent {
        let recordedEvent = RecordedEvent(from: event)
        let diagnosis = LogiCenter.shared.buttonCaptureDiagnosis(forMosCode: event.code)
        return recordedEvent.normalizedForButtonBinding(diagnosis: diagnosis)
    }
}

import AppKit
import Combine
import SwiftUI

final class FloatingRecorderPanel: NSPanel {
    var onEscape: (() -> Void)?
    var acceptsMainWindow = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { acceptsMainWindow }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

@MainActor
final class DropletApp: NSObject, NSApplicationDelegate {
    private let recorder: Recorder
    private let presentation = LiquidPresentation()
    private let settingsPresentation = LiquidPresentation(
        canvasWidth: WaveSettings.panelWidth / LiquidPresentation.scale, expandsOnOpen: true
    )
    private let appearance = WaveAppearance()
    private var statusItem: NSStatusItem?
    private var badge: FloatingRecorderPanel?
    private var waveSettings: FloatingRecorderPanel?
    private var restoreBadge = false
    private var library: NSPopover?
    private var phaseObserver: AnyCancellable?
    private var paletteObserver: AnyCancellable?
    private var closeTask: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private var settingsCloseTask: Task<Void, Never>?
    private var settingsResizeTask: Task<Void, Never>?
    private var badgeHandoffTask: Task<Void, Never>?
    private var quittingAfterSave = false
    private var screenObserver: NSObjectProtocol?

    override init() {
        #if DEBUG
        if let location = ProcessInfo.processInfo.environment["DROPLET_TEST_RECORDINGS"] {
            recorder = Recorder(store: NoteStore(directory: URL(fileURLWithPath: location, isDirectory: true)))
        } else {
            recorder = Recorder()
        }
        #else
        recorder = Recorder()
        #endif
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureTextEditingMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        item.autosaveName = "DropletMicrophone"
        item.button?.target = self
        item.button?.action = #selector(menuBarPressed(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        phaseObserver = recorder.$phase.removeDuplicates().sink { [weak self] phase in
            self?.phaseChanged(phase)
        }
        paletteObserver = appearance.$palette.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] palette in self?.positionWaveSettings(for: palette) }
        recorder.didFinalize = { [weak self] in
            guard let self, self.quittingAfterSave else { return }
            self.quittingAfterSave = false
            NSApp.reply(toApplicationShouldTerminate: true)
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: NSApp, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.badge != nil, let placement = self.panelPlacement() {
                    self.badge?.setFrame(placement.frame, display: true)
                    self.presentation.moveAnchor(to: placement.anchorX)
                }
                self.positionWaveSettings(for: self.appearance.palette, allowShrinkDelay: false)
            }
        }

        #if DEBUG
        if CommandLine.arguments.contains("--motion-preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.toggleBadge()
            }
        } else if CommandLine.arguments.contains("--library-preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.showLibrary()
                if let popover = self?.library {
                    popover.behavior = .applicationDefined
                    NSApp.activate()
                    popover.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
                    print("Library visible: \(popover.isShown), size: \(popover.contentSize)")
                    fflush(stdout)
                }
            }
        }
        if CommandLine.arguments.contains("--palette-preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.showWaveSettings()
            }
        }
        #endif
    }

    private func configureTextEditingMenu() {
        let mainMenu = NSMenu()
        mainMenu.addItem(NSMenuItem())
        let entry = NSMenuItem(title: "Правка", action: nil, keyEquivalent: "")
        let edit = NSMenu(title: "Правка")
        for (title, action, key) in [
            ("Вырезать", #selector(NSText.cut(_:)), "x"),
            ("Копировать", #selector(NSText.copy(_:)), "c"),
            ("Вставить", #selector(NSText.paste(_:)), "v"),
            ("Выбрать всё", #selector(NSText.selectAll(_:)), "a")
        ] {
            edit.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))
        }
        entry.submenu = edit
        mainMenu.addItem(entry)
        NSApp.mainMenu = mainMenu
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if recorder.phase == .recording || recorder.phase == .saving {
            quittingAfterSave = true
            recorder.stop()
            return .terminateLater
        }
        recorder.cancelPreparation()
        return .terminateNow
    }

    @objc private func menuBarPressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu(from: sender)
        } else if event?.modifierFlags.contains(.option) == true {
            showLibrary()
        } else if waveSettings?.isVisible == true {
            closeWaveSettings()
        } else {
            toggleBadge()
        }
    }

    @objc private func toggleBadge() {
        switch recorder.phase {
        case .preparing:
            dismissBadge()
        case .recording:
            stopRecording()
        case .saving:
            break
        case .idle, .saved, .failure:
            if waveSettings != nil { finishClosingWaveSettings(restoreRecorder: false) }
            if badge?.isVisible == true, presentation.returnAt == nil {
                dismissBadge()
            } else {
                library?.performClose(nil)
                showBadge()
            }
        }
    }

    private func startRecording() {
        guard badge?.isVisible == true, presentation.returnAt == nil, recorder.phase == .idle else { return }
        #if DEBUG
        if CommandLine.arguments.contains("--motion-preview") {
            recorder.preview()
            return
        }
        #endif
        recorder.start()
    }

    private func stopRecording() {
        #if DEBUG
        if CommandLine.arguments.contains("--motion-preview") {
            recorder.finishPreview()
            return
        }
        #endif
        recorder.stop()
    }

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let current = recorder.phase
        if current == .recording || current == .preparing {
            addItem(current == .recording ? "Остановить и сохранить" : "Отменить", to: menu,
                    action: #selector(toggleBadge))
        } else if current == .saving {
            let item = NSMenuItem(title: "Сохраняю…", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            let open = badge?.isVisible == true && presentation.returnAt == nil
            addItem(open ? "Скрыть диктофон" : "Показать диктофон", to: menu, action: #selector(toggleBadge))
            addItem("Голосовые заметки", to: menu, action: #selector(showLibrary))
        }
        addItem("Открыть папку записей", to: menu, action: #selector(revealFolder))
        addItem("Цвет волны…", to: menu, action: #selector(showWaveSettings))
        menu.addItem(.separator())
        addItem("Выйти из Droplet", to: menu, action: #selector(quit), key: "q")
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: button.bounds.minY), in: button)
    }

    private func addItem(_ title: String, to menu: NSMenu, action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func showLibrary() {
        guard let button = statusItem?.button else { return }
        guard recorder.phase != .recording && recorder.phase != .preparing && recorder.phase != .saving else { return }
        if library?.isShown == true {
            library?.performClose(nil)
            return
        }
        if waveSettings != nil { finishClosingWaveSettings(restoreRecorder: false) }
        if badge?.isVisible == true { dismissBadge() }
        recorder.reloadNotes()
        let popover = library ?? makeLibrary()
        library = popover
        if let content = popover.contentViewController {
            popover.contentSize = content.view.fittingSize
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func makeLibrary() -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        let controller = NSHostingController(rootView: NoteLibrary(
            recorder: recorder,
            revealFolder: { [weak self] in self?.revealFolder() },
            close: { [weak self] in self?.library?.performClose(nil) }
        ))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        return popover
    }

    @objc private func showWaveSettings() {
        if waveSettings?.isVisible == true, settingsPresentation.returnAt == nil {
            closeWaveSettings()
            return
        }
        if badgeHandoffTask != nil {
            finishClosingWaveSettings(restoreRecorder: true)
            return
        }
        guard let placement = panelPlacement(size: WaveSettings.panelSize(for: appearance.palette)) else { return }
        settingsCloseTask?.cancel()
        settingsResizeTask?.cancel()
        library?.performClose(nil)
        let window = waveSettings ?? makeWaveSettings()
        waveSettings = window
        if let badge, badge.isVisible, presentation.returnAt == nil {
            restoreBadge = true
            presentation.close()
            let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let duration = reduced ? 0.14 : LiquidPresentation.returnDuration
            badgeHandoffTask = Task { [weak self, weak badge, weak window] in
                try? await Task.sleep(for: .seconds(duration))
                guard !Task.isCancelled, let self, let window, self.waveSettings === window else { return }
                self.badgeHandoffTask = nil
                badge?.orderOut(nil)
                let updated = self.panelPlacement(size: WaveSettings.panelSize(for: self.appearance.palette))
                self.presentWaveSettings(window, at: updated ?? placement)
            }
        } else {
            presentWaveSettings(window, at: placement)
        }
    }

    private func presentWaveSettings(_ window: FloatingRecorderPanel, at placement: (frame: NSRect, anchorX: CGFloat)) {
        window.setFrame(placement.frame, display: true)
        settingsPresentation.open(at: placement.anchorX)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWaveSettings() -> FloatingRecorderPanel {
        let window = FloatingRecorderPanel(
            contentRect: NSRect(origin: .zero, size: WaveSettings.panelSize(for: appearance.palette)),
            styleMask: [.borderless], backing: .buffered, defer: true
        )
        window.title = "Цвет волны"
        window.acceptsMainWindow = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isFloatingPanel = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.onEscape = { [weak self] in self?.closeWaveSettings() }
        window.contentView = NSHostingView(rootView: WaveSettings(
            appearance: appearance, presentation: settingsPresentation,
            close: { [weak self] in self?.closeWaveSettings() }
        ))
        return window
    }

    private func positionWaveSettings(for palette: WavePalette, allowShrinkDelay: Bool = true) {
        settingsResizeTask?.cancel()
        guard let window = waveSettings,
              let placement = panelPlacement(size: WaveSettings.panelSize(for: palette)) else { return }
        settingsPresentation.moveAnchor(to: placement.anchorX)
        if allowShrinkDelay, window.frame.height > placement.frame.height,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            settingsResizeTask = Task { [weak self, weak window] in
                try? await Task.sleep(for: .seconds(WaveSettings.resizeDuration + 0.02))
                guard !Task.isCancelled, let self, self.waveSettings === window else { return }
                window?.setFrame(placement.frame, display: true)
            }
        } else {
            window.setFrame(placement.frame, display: true)
        }
    }

    private func closeWaveSettings() {
        guard waveSettings != nil, settingsPresentation.returnAt == nil else { return }
        settingsPresentation.close()
        settingsCloseTask?.cancel()
        settingsCloseTask = Task { [weak self] in
            let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            try? await Task.sleep(for: .seconds(reduced ? 0.14 : LiquidPresentation.returnDuration))
            guard !Task.isCancelled else { return }
            self?.finishClosingWaveSettings(restoreRecorder: true)
        }
    }

    private func finishClosingWaveSettings(restoreRecorder: Bool) {
        settingsCloseTask?.cancel()
        settingsCloseTask = nil
        settingsResizeTask?.cancel()
        settingsResizeTask = nil
        badgeHandoffTask?.cancel()
        badgeHandoffTask = nil
        waveSettings?.orderOut(nil)
        waveSettings = nil
        if restoreBadge, let badge {
            if restoreRecorder, let placement = panelPlacement() {
                badge.setFrame(placement.frame, display: true)
                presentation.open(at: placement.anchorX)
                presentation.setExpanded(recorder.phase != .idle, delay: 0.23)
                badge.makeKeyAndOrderFront(nil)
            } else {
                badge.orderOut(nil)
            }
        }
        restoreBadge = false
    }

    @objc private func revealFolder() {
        recorder.reloadNotes()
        guard recorder.libraryError == nil else {
            let alert = NSAlert()
            alert.messageText = "Папка записей недоступна"
            alert.informativeText = recorder.libraryError ?? ""
            alert.runModal()
            return
        }
        NSWorkspace.shared.open(recorder.store.directory)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func updateIcon(_ phase: Recorder.Phase) {
        let active = phase == .recording
        let icon = NSImage(systemSymbolName: active ? "mic.fill" : "mic", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
        icon?.isTemplate = true
        let button = statusItem?.button
        button?.image = icon
        button?.contentTintColor = active ? .systemRed : nil

        let label = active ? "Droplet — идёт запись" : "Droplet — голосовые заметки"
        button?.setAccessibilityLabel(label)
        button?.setAccessibilityHelp(active
            ? "Нажмите, чтобы остановить и сохранить."
            : "Нажмите, чтобы показать или скрыть диктофон. Правый клик открывает меню.")
        button?.toolTip = active ? "Остановить и сохранить" : "Droplet · Показать диктофон"
    }

    private func phaseChanged(_ phase: Recorder.Phase) {
        updateIcon(phase)
        presentation.setExpanded(phase != .idle)
        if phase == .saved {
            settleTask?.cancel()
            settleTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(760))
                guard !Task.isCancelled, let self, self.recorder.phase == .saved else { return }
                self.presentation.setExpanded(false)
                if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    try? await Task.sleep(for: .milliseconds(350))
                }
                guard !Task.isCancelled else { return }
                self.recorder.reset()
            }
            if let badge {
                NSAccessibility.post(element: badge, notification: .announcementRequested,
                                     userInfo: [.announcement: "Голосовая заметка сохранена",
                                                .priority: NSAccessibilityPriorityLevel.medium.rawValue])
            }
        }
    }

    private func panelPlacement(size requestedSize: CGSize? = nil) -> (frame: NSRect, anchorX: CGFloat)? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) })
            ?? window.screen ?? NSScreen.main else { return nil }
        let size = requestedSize ?? LiquidPresentation.panelSize
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + 6), screen.frame.maxX - size.width - 6)
        let y = anchor.minY - size.height
        return (NSRect(origin: NSPoint(x: x, y: y), size: size), (anchor.midX - x) / LiquidPresentation.scale)
    }

    private func showBadge() {
        guard let placement = panelPlacement() else { return }
        closeTask?.cancel()
        settleTask?.cancel()
        recorder.reset()

        let panel = badge ?? makeBadge()
        badge = panel
        panel.setFrame(placement.frame, display: true)
        presentation.open(at: placement.anchorX)
        panel.makeKeyAndOrderFront(nil)
    }

    private func makeBadge() -> FloatingRecorderPanel {
        let panel = FloatingRecorderPanel(
            contentRect: NSRect(origin: .zero, size: LiquidPresentation.panelSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        panel.title = "Запись голосовой заметки"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.onEscape = { [weak self] in
            guard let self else { return }
            if self.recorder.phase == .recording {
                self.stopRecording()
            } else {
                self.dismissBadge()
            }
        }
        panel.contentView = NSHostingView(rootView: RecorderPanelView(
            recorder: recorder, presentation: presentation, appearance: appearance,
            onStart: { [weak self] in self?.startRecording() },
            onStop: { [weak self] in self?.stopRecording() },
            onDismiss: { [weak self] in self?.dismissBadge() },
            openSettings: { [weak self] in self?.showMicSettings() }
        ))
        return panel
    }

    private func dismissBadge() {
        guard badge?.isVisible == true, presentation.returnAt == nil,
              recorder.phase != .recording, recorder.phase != .saving else { return }
        settleTask?.cancel()
        recorder.cancelPreparation()
        presentation.close()
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let duration = reduced ? 0.14 : LiquidPresentation.returnDuration
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self else { return }
            self.badge?.orderOut(nil)
            self.badge = nil
            self.recorder.reset()
        }
    }

    private func showMicSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
        dismissBadge()
    }
}

MainActor.assumeIsolated {
    #if DEBUG
    if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--verify-storage" {
        do {
            try verifyStorage(at: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
            return
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    #endif

    let app = NSApplication.shared
    let delegate = DropletApp()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

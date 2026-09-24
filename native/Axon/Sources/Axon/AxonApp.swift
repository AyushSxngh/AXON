import SwiftUI
import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var store: Store?
    var hotkeyError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "waveform.path", accessibilityDescription: "AXON Quick Triage")
            button.toolTip = "AXON Quick Triage"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: AXLayout.hudWidth, height: AXLayout.hudMaxHeight)
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let store = self.store {
            popover.contentViewController = NSHostingController(rootView: HudView(store: store))
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsDidChange),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )

        setupHotkey()
    }

    @objc private func accessibilityDisplayOptionsDidChange() {
        popover?.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func setup(with store: Store) {
        self.store = store
        store.onShowHud = { [weak self] in
            DispatchQueue.main.async {
                self?.showPopover()
            }
        }
        if popover != nil && popover.contentViewController == nil {
            popover.contentViewController = NSHostingController(rootView: HudView(store: store))
        }
    }

    func setupHotkey() {
        let savedKey = UserDefaults.standard.string(forKey: "hotkeyPreset") ?? HotkeyManager.Preset.ctrlOptL.rawValue
        let preset = HotkeyManager.Preset(rawValue: savedKey) ?? .ctrlOptL
        _ = updateHotkey(preset: preset)
    }

    func updateHotkey(preset: HotkeyManager.Preset) -> (Bool, String?) {
        let result = HotkeyManager.shared.register(preset: preset) { [weak self] in
            self?.togglePopover(nil)
        }
        self.hotkeyError = result.error
        return (result.success, result.error)
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover != nil && popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem?.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        if popover != nil && !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover?.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
    }

    @objc func triageService(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            error.pointee = "No text provided for triage." as NSString
            return
        }
        store?.handleServiceTriage(text)
    }
}

@main struct AxonApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var store: Store
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("accent") private var accent = "blue"

    init() {
        let s = Store()
        _store = State(wrappedValue: s)
        appDelegate.setup(with: s)
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            Workspace(store: store)
                .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
                .tint(axonAccentColor(accent))
                .frame(minWidth: AXLayout.windowMinWidth, minHeight: AXLayout.windowMinHeight)
                .task { await store.monitor() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.stopService() }
                .onOpenURL { url in store.handleOpenURL(url) }
        }
        .defaultSize(width: AXLayout.windowDefaultWidth, height: AXLayout.windowDefaultHeight)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) { Button("New Conversation") { store.newConversation() }.keyboardShortcut("n") }
            CommandMenu("Conversation") {
                Button("Send") { Task { await store.send() } }.keyboardShortcut(.return, modifiers: .command).disabled(store.busy || !store.online)
                Button("Clear Conversation") { store.clear() }.keyboardShortcut("k").disabled(store.busy)
                Divider()
                ForEach(Array(store.presets.enumerated()), id: \.element.id) { index, preset in
                    Button(preset.title) { store.choosePreset(preset.id) }.keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
            }
        }
        Settings { SettingsView(store: store) }
    }
}

struct SettingsView: View {
    let store: Store
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("accent") private var accent = "blue"
    @AppStorage("projectPath") private var projectPath = ""
    @AppStorage("hotkeyPreset") private var hotkeyPreset = HotkeyManager.Preset.ctrlOptL.rawValue
    @State private var hotkeyError: String?

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                Picker("Accent color", selection: $accent) {
                    Text("System").tag("system")
                    ForEach(["blue", "teal", "orange", "pink", "graphite"], id: \.self) {
                        Text($0.capitalized).tag($0)
                    }
                }
            }
            Section("Global Hotkey") {
                Picker("Shortcut", selection: $hotkeyPreset) {
                    ForEach(HotkeyManager.Preset.allCases) { preset in
                        Text(preset.title).tag(preset.rawValue)
                    }
                }
                .onChange(of: hotkeyPreset) { _, newValue in
                    if let p = HotkeyManager.Preset(rawValue: newValue),
                       let delegate = NSApp.delegate as? AppDelegate {
                        let (_, err) = delegate.updateHotkey(preset: p)
                        hotkeyError = err
                    }
                }
                if let error = hotkeyError {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    Text("Opens the Quick Triage HUD from anywhere without leaving your current app.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Local engine") {
                TextField("Project folder", text: $projectPath, prompt: Text("Select your AXON repository"))
                HStack {
                    Button("Choose Folder…") {
                        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
                        if panel.runModal() == .OK { projectPath = panel.url?.path ?? "" }
                    }
                    Button("Restart Engine") { store.restartService() }.disabled(store.busy || (store.online && store.service == nil))
                }
                Text("The app starts a Python MLX engine automatically and talks to it through localhost on this Mac. Nothing is sent to a cloud service. Engine logs are in ~/Library/Application Support/Axon/engine.log.").font(.caption).foregroundStyle(.secondary)
            }
            Section("About") {
                LabeledContent("Version") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
                }
                LabeledContent("Build") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev")
                        .monospaced()
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 460)
        .onAppear {
            if let delegate = NSApp.delegate as? AppDelegate {
                hotkeyError = delegate.hotkeyError
            }
        }
    }
}

extension View {
    @ViewBuilder func axonGlass() -> some View {
        if #available(macOS 26.0, *) { self.glassEffect(.regular, in: .rect(cornerRadius: 22)) }
        else { self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22)) }
    }
    @ViewBuilder func layaGlass() -> some View {
        self.axonGlass()
    }
}

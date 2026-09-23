import SwiftUI
import AppKit

@main struct LayaApp: App {
    @State private var store = Store()
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("accent") private var accent = "blue"
    var body: some Scene {
        WindowGroup {
            Workspace(store: store)
                .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
                .tint(accentColor(accent))
                .frame(minWidth: 900, minHeight: 620)
                .task { await store.monitor() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.stopService() }
        }
        .defaultSize(width: 1260, height: 820)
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
func accentColor(_ name: String) -> Color {
    switch name { case "teal": .teal; case "orange": .orange; case "pink": .pink; case "graphite": .gray; default: .blue }
}
struct SettingsView: View {
    let store: Store
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("accent") private var accent = "blue"
    @AppStorage("projectPath") private var projectPath = ""
    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) { Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") }
                Picker("Accent color", selection: $accent) { ForEach(["blue", "teal", "orange", "pink", "graphite"], id: \.self) { Text($0.capitalized).tag($0) } }
            }
            Section("Local engine") {
                TextField("Project folder", text: $projectPath, prompt: Text("Select your Laya repository"))
                HStack {
                    Button("Choose Folder…") {
                        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
                        if panel.runModal() == .OK { projectPath = panel.url?.path ?? "" }
                    }
                    Button("Restart Engine") { store.restartService() }.disabled(store.busy || (store.online && store.service == nil))
                }
                Text("The app starts a Python MLX engine automatically and talks to it through localhost on this Mac. Nothing is sent to a cloud service. Engine logs are in ~/Library/Application Support/Laya/engine.log.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).frame(width: 540, height: 340)
    }
}
extension View {
    @ViewBuilder func layaGlass() -> some View {
        if #available(macOS 26.0, *) { self.glassEffect(.regular, in: .rect(cornerRadius: 22)) }
        else { self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22)) }
    }
}

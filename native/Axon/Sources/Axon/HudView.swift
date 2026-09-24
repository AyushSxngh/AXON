import SwiftUI
import AppKit

struct HudView: View {
    @Bindable var store: Store
    @State private var text = ""
    @State private var answersContentHeight: CGFloat = 0
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("accent") private var accent = "blue"

    var body: some View {
        VStack(spacing: AXSpacing.medium) {
            // Header row
            HStack(spacing: AXSpacing.small) {
                Image(systemName: "waveform.path")
                    .font(.headline)
                    .foregroundStyle(.tint)
                Text("AXON Quick Triage")
                    .font(.headline.weight(.semibold))
                Spacer()
                Circle()
                    .fill(store.online ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                    .axAnimation(AXMotion.quick, value: store.online, reduceMotion: reduceMotion)
                Text(store.online ? "Online" : "Offline")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            // Input Area
            VStack(alignment: .leading, spacing: AXSpacing.xSmall) {
                TextField("Write or paste a message to triage…", text: $text, axis: .vertical)
                    .focused($isFocused)
                    .textFieldStyle(.plain)
                    .lineLimit(3...6)
                    .font(.body)
                    .padding(AXSpacing.small)
                    .background(AXColor.card, in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous)
                            .stroke(
                                isFocused ? Color.accentColor.opacity(0.40) : AXColor.border,
                                lineWidth: AXSpacing.hairline
                            )
                    )
                    .accessibilityLabel("Message to triage")

                HStack {
                    Button(action: pasteFromClipboard) {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Paste from clipboard and analyze")
                    .accessibilityLabel("Paste from clipboard")

                    if !text.isEmpty {
                        Button("Clear") {
                            text = ""
                            store.hudMessage = nil
                            store.hudError = nil
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear text")
                    }

                    Spacer()

                    Picker("Workflow Preset", selection: $store.hudPreset) {
                        ForEach(store.presets) { preset in
                            Text(preset.title).tag(preset.id)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 140)
                    .accessibilityLabel("Workflow preset")

                    Button(action: runTriage) {
                        if store.hudBusy {
                            HStack(spacing: AXSpacing.xxSmall) {
                                ProgressView().controlSize(.small)
                                Text("Analyzing…")
                            }
                        } else {
                            Text("Triage")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(store.hudBusy || !store.online || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Run triage (Command-Return)")
                }
            }

            // Error display
            if let error = store.hudError {
                HStack(spacing: AXSpacing.small) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                        .font(.caption)
                    Spacer()
                }
                .foregroundStyle(.red)
                .padding(AXSpacing.small)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
                .transition(.opacity)
            }

            // Result Card
            if let message = store.hudMessage, let pred = message.prediction {
                compactCard(message: message, prediction: pred)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity
                    ))
            }
        }
        .padding(AXSpacing.regular)
        .frame(width: AXLayout.hudWidth)
        .background(AXColor.canvas)
        .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
        .tint(axonAccentColor(accent))
        .onAppear {
            isFocused = true
            if !store.hudText.isEmpty {
                text = store.hudText
            }
        }
        .onChange(of: store.hudText) { _, newText in
            if !newText.isEmpty {
                text = newText
            }
        }
    }

    private func compactCard(message: Message, prediction: Prediction) -> some View {
        AXCard(radius: AXRadius.small, padding: AXSpacing.compact) {
            HStack {
                Text("VERDICT")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Spacer()
                LatencyReadout(milliseconds: prediction.latency_ms)
            }

            Divider()

            // Flow of answers inside a bounded ScrollView sized to its content up to max 220 pt
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: AXSpacing.small) {
                    ForEach(prediction.answers.keys.sorted(), id: \.self) { key in
                        if let answer = prediction.answers[key] {
                            SharedAnswerView(name: key, answer: answer, isCompact: true)
                            if key != prediction.answers.keys.sorted().last {
                                Divider()
                            }
                        }
                    }
                }
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: HudContentHeightKey.self, value: proxy.size.height)
                    }
                )
            }
            .onPreferenceChange(HudContentHeightKey.self) { height in
                answersContentHeight = height
            }
            .frame(height: answersContentHeight > 0 ? min(answersContentHeight, 220) : nil)

            Divider()

            // Quick actions
            HStack {
                AXCopyButton(
                    textToCopy: (try? VerdictExport.markdown(for: message)) ?? "",
                    label: "Copy Summary",
                    isBordered: false
                ) {
                    store.copyMarkdownSummary(for: message)
                }

                AXCopyButton(
                    textToCopy: (try? VerdictExport.json(for: message)) ?? "",
                    label: "Copy JSON",
                    isBordered: false
                ) {
                    store.copyJSON(for: message)
                }

                Spacer()

                Button("Open in AXON") {
                    store.openInMainConversation(text: message.text, prediction: prediction)
                    openFullApp()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(.tint)
                .accessibilityLabel("Open result in main AXON window")
            }
        }
    }

    private func pasteFromClipboard() {
        if let clip = NSPasteboard.general.string(forType: .string) {
            let capped = String(clip.prefix(2000))
            text = capped
            runTriage()
        }
    }

    private func runTriage() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        Task {
            await store.runHudTriage(text: clean)
        }
    }

    /// Stable window identity: finds window by identifier "mainWindow" or uses openWindow(id: "main")
    private func openFullApp() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "mainWindow" }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}

private struct HudContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}


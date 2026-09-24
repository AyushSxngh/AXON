import SwiftUI
import AppKit

struct HudView: View {
    @Bindable var store: Store
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("accent") private var accent = "blue"

    var body: some View {
        VStack(spacing: AXSpacing.medium) {
            // Header
            HStack {
                Image(systemName: "waveform.path")
                    .font(.headline)
                    .foregroundStyle(.tint)
                Text("AXON Quick Triage")
                    .font(.headline.weight(.semibold))
                Spacer()
                Circle()
                    .fill(store.online ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                Text(store.online ? "Online" : "Offline")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button("Open AXON") {
                    openFullApp()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            // Input Area
            VStack(alignment: .leading, spacing: AXSpacing.xSmall) {
                TextEditor(text: $text)
                    .focused($isFocused)
                    .font(.body)
                    .frame(minHeight: 70, maxHeight: 110)
                    .scrollContentBackground(.hidden)
                    .padding(AXSpacing.small)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous)
                            .stroke(AXColor.border, lineWidth: AXSpacing.hairline)
                    )

                HStack {
                    Button(action: pasteFromClipboard) {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)

                    if !text.isEmpty {
                        Button("Clear") {
                            text = ""
                            store.hudMessage = nil
                            store.hudError = nil
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Picker("", selection: $store.hudPreset) {
                        ForEach(store.presets) { preset in
                            Text(preset.title).tag(preset.id)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 140)

                    Button(action: runTriage) {
                        if store.hudBusy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Triage")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(store.hudBusy || !store.online || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            // Error display
            if let error = store.hudError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                        .font(.caption)
                    Spacer()
                }
                .foregroundStyle(.red)
                .padding(AXSpacing.small)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
            }

            // Result Card
            if let message = store.hudMessage, let pred = message.prediction {
                compactCard(message: message, prediction: pred)
            }
        }
        .padding(AXSpacing.regular)
        .frame(width: AXLayout.hudWidth)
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

            // Flow of answers using unified SharedAnswerView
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

            Divider()

            // Quick actions
            HStack {
                Button(action: { store.copyMarkdownSummary(for: message) }) {
                    Label("Copy Summary", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)

                Spacer()

                Button("Open in Main Window") {
                    store.openInMainConversation(text: message.text, prediction: prediction)
                    openFullApp()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(.tint)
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

    private func openFullApp() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: {
            $0.title == "AXON" || $0.title.hasPrefix("AXON") || $0.title == "Axon" || $0.title.hasPrefix("Axon") || $0.title == "Laya" || $0.identifier?.rawValue == "main"
        }) {
            window.makeKeyAndOrderFront(nil)
        }
    }
}

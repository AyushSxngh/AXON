import SwiftUI
import AppKit

struct HudView: View {
    @Bindable var store: Store
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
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
            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: $text)
                    .focused($isFocused)
                    .font(.body)
                    .frame(minHeight: 70, maxHeight: 110)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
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
                .padding(8)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            }

            // Result Card
            if let message = store.hudMessage, let pred = message.prediction {
                compactCard(message: message, prediction: pred)
            }
        }
        .padding(14)
        .frame(width: 420)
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
        VStack(alignment: .leading, spacing: 10) {
            Divider()

            HStack {
                Text("VERDICT")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(prediction.latency_ms)) ms")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }

            // Flow of answers
            VStack(alignment: .leading, spacing: 6) {
                ForEach(prediction.answers.keys.sorted(), id: \.self) { key in
                    if let answer = prediction.answers[key] {
                        answerRow(key: key, answer: answer)
                    }
                }
            }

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
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
    }

    private func answerRow(key: String, answer: Answer) -> some View {
        HStack {
            Text(key.replacingOccurrences(of: "_", with: " ").capitalized)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            if let choice = answer.choice {
                Text(choice.capitalized)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
            } else if let noul = answer.noul {
                Text(noul > 0.5 ? "Yes" : "No")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(noul > 0.5 ? Color.primary : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background((noul > 0.5 ? Color.orange : Color.secondary).opacity(0.15), in: Capsule())
            } else if let score = answer.score {
                Text(String(format: "%.1f", score))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.15), in: Capsule())
            }
            if let conf = answer.confidence {
                Text("\(Int(conf * 100))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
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

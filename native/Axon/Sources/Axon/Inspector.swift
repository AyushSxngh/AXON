import SwiftUI
import AppKit
import Charts
struct Inspector: View {
    @Bindable var store: Store
    @State private var showQuestionBuilder = false
    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Inspector").font(.headline)
                    Spacer()
                    Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
                }
                Picker("Inspector", selection: $store.inspectorTab) {
                    Text("Decisions").tag("Decisions")
                    Text("Schema").tag("Schema")
                    Text("JSON").tag("JSON")
                }
                .pickerStyle(.segmented)
                if store.inspectorTab == "Schema" {
                    schemaPane(editorHeight: max(220, geometry.size.height - 255))
                } else if store.inspectorTab == "JSON" {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView {
                            Text(store.latest?.raw ?? "Run a decision to inspect the response.")
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button("Copy Response", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(store.latest?.raw ?? "", forType: .string)
                        }.disabled(store.latest?.raw == nil)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    decisionsPane
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .padding(20)
        .background(.background)
        .sheet(isPresented: $showQuestionBuilder) {
            QuestionBuilder { id, definition in try store.addQuestion(id: id, definition: definition) }
        }
    }
    private func schemaPane(editorHeight: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Label("AI Schema Generator", systemImage: "wand.and.stars")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)

                    HStack(spacing: 8) {
                        TextField("e.g. Check refund, urgency 1-3, route team...", text: $store.schemaPrompt)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .onSubmit {
                                Task { await store.generateSchema() }
                            }

                        Button {
                            Task { await store.generateSchema() }
                        } label: {
                            if store.isGeneratingSchema {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.body)
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.isGeneratingSchema || store.schemaPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !store.online)
                        .help("Generate Axon question schema with local Qwen model")
                    }

                    if let error = store.schemaGenerationError {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Tell Axon what to decide").font(.callout.weight(.semibold))
                    Text("Pick a workflow, or add your own question. Then paste the message in the chat and press Analyze.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Add Question…", systemImage: "plus") { showQuestionBuilder = true }
                        .buttonStyle(.borderedProminent)
                }
                Toggle("Use custom questions", isOn: Binding(
                    get: { store.customSchema }, set: { store.setCustomSchemaEnabled($0) }
                )).font(.callout)
                if store.customSchema {
                    TextEditor(text: $store.schema)
                        .font(.system(size: 11, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .onChange(of: store.schema) { _, _ in store.saveCustomSchema() }
                        .frame(height: editorHeight)
                        .accessibilityLabel("Editable question schema")
                } else {
                    ScrollView {
                        Text(store.schema)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: editorHeight)
                    .accessibilityLabel("Preset question schema")
                }
                HStack {
                    Button("Start blank") { store.schema = "{}"; store.setCustomSchemaEnabled(true) }
                    Spacer()
                    Button("Restore preset") { store.setCustomSchemaEnabled(false) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private var decisionsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Label("ON-DEVICE ENGINE", systemImage: "cpu").font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(.secondary)
                    Text("Apple MLX").font(.title2.weight(.semibold))
                    Text("Native Metal acceleration").font(.caption).foregroundStyle(.secondary)
                    Divider().padding(.vertical, 4)
                    metric("Status", store.online ? "Ready" : "Offline")
                    metric("Active memory", store.memory)
                    metric("Checkpoint", store.checkpoint)
                }.padding(16).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                latencyPanel
                if let result = store.latest?.prediction {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("LAST DECISION").font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(.secondary)
                        Text("\(result.latency_ms, specifier: "%.1f")").font(.system(size: 38, weight: .light, design: .rounded)).monospacedDigit() + Text(" ms").font(.callout).foregroundStyle(.secondary)
                        metric("Input tokens", String(result.usage["input_tokens"] ?? 0))
                        metric("Questions", String(result.answers.count))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "chart.bar.xaxis").font(.title).foregroundStyle(.tertiary)
                        Text("See the reasoning signals").font(.callout.weight(.medium))
                        Text("Latency, confidence, and the full response appear here after your first decision.").font(.caption).foregroundStyle(.secondary).lineSpacing(3)
                    }.padding(.vertical, 8)
                }
                Divider()
                Label("Built for privacy", systemImage: "lock.shield").font(.callout.weight(.medium))
                Text("Inference runs locally. Conversations are saved in your Mac’s Application Support folder.")
                    .font(.caption).foregroundStyle(.secondary).lineSpacing(3)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    @ViewBuilder private var latencyPanel: some View {
        if let summary = LatencySummary(store.latencyHistory) {
            VStack(alignment: .leading, spacing: 12) {
                Text("RECENT LATENCY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                HStack {
                    latencyBadge("Min", summary.minimum)
                    latencyBadge("Average", summary.average)
                    latencyBadge("Max", summary.maximum)
                }
                Chart(Array(store.latencyHistory.enumerated()), id: \.offset) { sample in
                    LineMark(x: .value("Prediction", sample.offset + 1), y: .value("Milliseconds", sample.element))
                        .foregroundStyle(Color.accentColor)
                    PointMark(x: .value("Prediction", sample.offset + 1), y: .value("Milliseconds", sample.element))
                        .foregroundStyle(Color.accentColor).symbolSize(12)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 44)
                .accessibilityLabel("Recent prediction latency in milliseconds, oldest to newest")
                Text("Last \(store.latencyHistory.count) predictions · this session")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func latencyBadge(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Text("\(value, specifier: "%.1f") ms").monospacedDigit()
        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            .padding(8).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }
    private func metric(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.caption)
    }
}

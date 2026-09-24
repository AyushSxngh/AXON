import SwiftUI
import AppKit
import Charts

struct Inspector: View {
    @Bindable var store: Store
    @State private var showQuestionBuilder = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: AXSpacing.regular) {
                HStack {
                    Text("Inspector")
                        .font(.headline)
                    Spacer()
                }

                Picker("Inspector tabs", selection: $store.inspectorTab) {
                    Text("Decisions").tag("Decisions")
                    Text("Schema").tag("Schema")
                    Text("JSON").tag("JSON")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Inspector tabs")

                if store.inspectorTab == "Schema" {
                    schemaPane
                } else if store.inspectorTab == "JSON" {
                    jsonPane
                } else {
                    decisionsPane
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .padding(AXSpacing.regular)
        .background(AXColor.canvas)
        .sheet(isPresented: $showQuestionBuilder) {
            QuestionBuilder { id, definition in try store.addQuestion(id: id, definition: definition) }
        }
    }

    private var schemaPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AXSpacing.regular) {
                // AI Schema Generator
                AXCard {
                    Label("AI Schema Generator", systemImage: "wand.and.stars")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)

                    TextField("e.g. Check refund, urgency 1-3, route team…", text: $store.schemaPrompt, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...3)
                        .font(.caption)
                        .onSubmit {
                            if !store.schemaPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.isGeneratingSchema && store.online {
                                Task { await store.generateSchema() }
                            }
                        }
                        .accessibilityLabel("AI schema prompt")

                    HStack {
                        Spacer()
                        Button {
                            Task { await store.generateSchema() }
                        } label: {
                            if store.isGeneratingSchema {
                                HStack(spacing: AXSpacing.xxSmall) {
                                    ProgressView().controlSize(.small)
                                    Text("Generating…")
                                }
                            } else {
                                Label("Generate", systemImage: "arrow.up.circle.fill")
                                    .labelStyle(.titleAndIcon)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(store.isGeneratingSchema || store.schemaPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !store.online)
                        .help("Generate question schema with local Qwen model")
                        .accessibilityLabel("Generate schema")
                    }

                    if let error = store.schemaGenerationError {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                }

                // Questions Workflow & Custom Questions Toggle
                AXCard {
                    VStack(alignment: .leading, spacing: AXSpacing.small) {
                        Text("Tell AXON what to decide")
                            .font(.callout.weight(.semibold))
                        Text("Pick a workflow or add custom questions to analyze.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            showQuestionBuilder = true
                        } label: {
                            Label("Add Question…", systemImage: "plus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Divider()

                    Toggle(isOn: Binding(
                        get: { store.customSchema },
                        set: { store.setCustomSchemaEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Use custom questions")
                                .font(.callout.weight(.medium))
                            Text("Edit or write your question schema in JSON")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }

                // Schema JSON Card
                AXCard(padding: AXSpacing.compact) {
                    HStack {
                        Text("SCHEMA JSON")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        AXCopyButton(textToCopy: store.schema, label: "Copy", isBordered: false)
                    }

                    // Editable TextEditor (word-wrapping preserved) when customSchema is true;
                    // read-only Text with horizontal scrollbar when preset.
                    if store.customSchema {
                        TextEditor(text: $store.schema)
                            .font(.system(size: 11, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .onChange(of: store.schema) { _, _ in store.saveCustomSchema() }
                            .frame(minHeight: 120, maxHeight: 280)
                            .accessibilityLabel("Editable question schema in JSON")
                    } else {
                        ScrollView(.vertical) {
                            Text(store.schema)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .scrollIndicators(.visible)
                        .frame(maxHeight: 280)
                        .accessibilityLabel("Preset question schema in JSON")
                    }

                    Divider()

                    // Card footer actions enclosed inside the card
                    HStack {
                        Button("Start Blank") {
                            store.schema = "{}"
                            store.setCustomSchemaEnabled(true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Start with blank custom schema")

                        Spacer()

                        Button("Restore Preset") {
                            store.setCustomSchemaEnabled(false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Restore preset question schema")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var jsonPane: some View {
        VStack(alignment: .leading, spacing: AXSpacing.medium) {
            AXCard(padding: AXSpacing.compact) {
                HStack {
                    Text("RAW JSON RESPONSE")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    AXCopyButton(textToCopy: store.latest?.raw ?? "", label: "Copy", isBordered: false)
                        .disabled(store.latest?.raw == nil)
                }

                ScrollView([.horizontal, .vertical]) {
                    Text(VerdictExport.formatJSONForDisplay(store.latest?.raw ?? "Run a decision to inspect the response."))
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.trailing, AXSpacing.large)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.visible)
                .frame(maxHeight: 380)
                .overlay(alignment: .trailing) {
                    LinearGradient(
                        colors: [AXColor.card.opacity(0), AXColor.card],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 24)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var decisionsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AXSpacing.regular) {
                // Compact Engine section
                AXCard {
                    HStack(spacing: AXSpacing.small) {
                        Circle()
                            .fill(store.online ? Color.green : Color.secondary)
                            .frame(width: 8, height: 8)
                            .axAnimation(AXMotion.quick, value: store.online, reduceMotion: reduceMotion)
                        Text(store.online ? "Apple MLX Metal" : "Local Engine")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(store.online ? "Online" : "Offline")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(store.online ? Color.secondary : Color.orange)
                    }
                    Divider()
                    MetricRow(label: "Active memory", value: store.memory)
                    MetricRow(label: "Checkpoint", value: store.checkpoint)
                }

                // Consolidated Latency section
                AXCard {
                    Text("LATENCY")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)

                    if let result = store.latest?.prediction {
                        HStack(alignment: .firstTextBaseline, spacing: AXSpacing.xxSmall) {
                            Text("\(result.latency_ms, specifier: "%.1f")")
                                .font(.system(size: 28, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: result.latency_ms))
                            Text("ms").font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Text(pluralized(result.answers.count, "decision"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .help("Server processing time, including queue wait.")
                        .accessibilityLabel("Latest prediction latency \(String(format: "%.1f", result.latency_ms)) milliseconds")

                        Divider()
                        MetricRow(label: "Input tokens", value: String(result.usage["input_tokens"] ?? 0))
                    }

                    if let summary = LatencySummary(store.latencyHistory), summary.hasSufficientSamples {
                        if store.latest?.prediction != nil {
                            Divider()
                        }
                        HStack(spacing: AXSpacing.small) {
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

                        Text("Last \(pluralized(store.latencyHistory.count, "prediction"))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if store.latest?.prediction == nil {
                        Text("Latency metrics and charts appear after predictions are made.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func latencyBadge(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: AXSpacing.xxSmall) {
            Text(title).foregroundStyle(.secondary)
            Text("\(value, specifier: "%.1f") ms")
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AXSpacing.small)
        .background(AXColor.subtleSurface, in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous)
                .strokeBorder(AXColor.border, lineWidth: AXSpacing.hairline)
        )
    }
}

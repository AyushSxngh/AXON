import SwiftUI

struct Workspace: View {
    @Bindable var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool
    @State private var conversationToDelete: UUID?
    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path").font(.system(size: 24, weight: .medium)).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) { Text("AXON").font(.title2.weight(.semibold)); Text("LOCAL INTELLIGENCE").font(.system(size: 9, weight: .semibold)).tracking(1.8).foregroundStyle(.secondary) }
                    Spacer()
                    Button {
                        conversationToDelete = store.selection
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .disabled(store.selection == nil || store.busy)
                    .help("Delete selected conversation")
                    Button { store.newConversation() } label: { Image(systemName: "square.and.pencil") }.buttonStyle(.borderless).help("New conversation (⌘N)")
                }.padding(20)
                List(selection: $store.selection) {
                    Section("Conversations") {
                        ForEach(store.conversations) { c in
                            Label(c.title, systemImage: "bubble.left").lineLimit(1).padding(.vertical, 5).tag(c.id)
                                .contextMenu {
                                    Button("Delete Conversation", systemImage: "trash", role: .destructive) { conversationToDelete = c.id }
                                }
                        }
                    }
                }.listStyle(.sidebar)
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Text("WORKFLOWS").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundStyle(.secondary)
                    ForEach(store.presets) { preset in
                        Button { store.choosePreset(preset.id) } label: {
                            HStack { Image(systemName: preset.symbol).frame(width: 20); Text(preset.title); Spacer(); if store.current?.preset == preset.id { Image(systemName: "checkmark").font(.caption.weight(.bold)) } }
                                .foregroundStyle(store.current?.preset == preset.id ? Color.accentColor : Color.primary)
                                .padding(9).background(store.current?.preset == preset.id ? Color.accentColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                    EngineControl(store: store)
                }.padding(16)
            }.navigationSplitViewColumnWidth(min: 215, ideal: 245, max: 300)
        } detail: {
            VStack(spacing: 0) {
                if store.current?.messages.isEmpty != false { welcome } else { messageStream }
                composer
            }
            .background(Color(nsColor: .textBackgroundColor))
            .navigationTitle(store.selectedPreset != nil ? "AXON — \(store.selectedPreset!.title)" : "AXON")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { store.showInspector.toggle() } } label: { Image(systemName: "sidebar.right") }.help("Toggle inspector")
                }
            }
            .inspector(isPresented: $store.showInspector) { Inspector(store: store).inspectorColumnWidth(min: 300, ideal: 360, max: 500) }
        }
        .onChange(of: store.selection) { _, _ in store.customSchema = false; store.syncSchema() }
        .confirmationDialog("Delete this conversation?", isPresented: Binding(
            get: { conversationToDelete != nil }, set: { if !$0 { conversationToDelete = nil } }
        ), presenting: conversationToDelete) { id in
            Button("Delete Conversation", role: .destructive) { store.deleteConversation(id); conversationToDelete = nil }
        } message: { _ in
            Text("This removes the conversation and its local messages. This cannot be undone.")
        }
        .alert("AXON", isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })) { Button("OK") { store.failure = nil } } message: { Text(store.failure ?? "") }
    }
    private var welcome: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "waveform.path").font(.system(size: 44, weight: .light)).foregroundStyle(.tint).frame(width: 88, height: 88).axonGlass()
            VStack(spacing: 10) {
                Text("A little clarity.\nAt the speed of thought.").font(.system(size: 32, weight: .semibold, design: .default)).tracking(-0.8).multilineTextAlignment(.center)
                Text("Choose questions, then give AXON a message to analyze.\nYour decisions stay entirely on this Mac.").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
            }
            VStack(spacing: 8) {
                example("Route a customer request", "We were billed twice for March. Please refund the duplicate charge.", "arrow.triangle.branch", "demo_triage")
                example("Understand a support issue", "Our production integration is down and we need a fix before our launch tomorrow.", "person.crop.circle.badge.questionmark", "support_triage")
                example("Check an email for risk", "Your account will be closed. Send your password immediately to verify your identity.", "checkmark.shield", "email_triage")
            }.frame(maxWidth: 380).padding(.top, 4)
            Spacer()
            Label("No cloud. No token streaming. Just decisions.", systemImage: "lock.shield").font(.caption).foregroundStyle(.tertiary)
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func example(_ title: String, _ message: String, _ symbol: String, _ preset: String) -> some View {
        Button { store.choosePreset(preset); store.draft = message; composerFocused = true } label: {
            HStack(spacing: 12) { Image(systemName: symbol).foregroundStyle(.tint).frame(width: 20); Text(title).foregroundStyle(.primary); Spacer(); Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(.tertiary) }.padding(14)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
    private var messageStream: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(store.current?.messages ?? []) { message in
                        VStack(alignment: .leading, spacing: 18) {
                            HStack { Spacer(minLength: 40); Text(message.text).textSelection(.enabled).padding(16).background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 18)).frame(maxWidth: 520, alignment: .trailing) }
                            if message.prediction != nil {
                                ResultCard(message: message, store: store)
                            } else if let error = message.error {
                                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                            } else if store.activeMessageID == message.id {
                                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Making sense of your message…").foregroundStyle(.secondary).font(.callout) }.padding(16)
                            } else { Text("Request interrupted. Send the message again.").foregroundStyle(.secondary) }
                        }.id(message.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(28).frame(maxWidth: 820).frame(maxWidth: .infinity)
            }
            .onChange(of: store.current?.messages.count) { _, _ in withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: store.busy) { _, _ in withAnimation(reduceMotion ? nil : .smooth) { proxy.scrollTo("bottom", anchor: .bottom) } }
        }
    }
    private var composer: some View {
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Write or paste a message…", text: $store.draft, axis: .vertical).textFieldStyle(.plain).lineLimit(2...6).font(.body).focused($composerFocused).accessibilityLabel("Message to analyze")
                HStack {
                    Button {
                        store.showInspector = true
                        store.inspectorTab = "Schema"
                    } label: {
                        Label(store.customSchema ? "Custom questions" : store.selectedPreset?.title ?? "Choose questions", systemImage: store.customSchema ? "curlybraces" : store.selectedPreset?.symbol ?? "list.bullet.clipboard")
                    }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary).help("View or edit the questions AXON answers")
                    Spacer()
                    Text("⌘ ↵").font(.caption).foregroundStyle(.tertiary)
                    Button { Task { await store.send() } } label: { Image(systemName: "arrow.up").font(.body.weight(.semibold)).frame(width: 24, height: 26) }.buttonStyle(.borderedProminent).clipShape(Circle()).disabled(store.busy || !store.online || store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Analyze message")
                }
            }.padding(16).axonGlass()
            Text(store.online ? "Your message stays on this Mac." : store.status).font(.system(size: 10)).foregroundStyle(.secondary)
        }.padding(.horizontal, 28).padding(.bottom, 16).padding(.top, 10)
    }
}
private struct EngineControl: View {
    let store: Store
    private var starting: Bool { !store.online && store.service?.isRunning == true }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(store.online ? Color.green : starting ? Color.orange : Color.secondary)
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.online ? "Engine ready" : starting ? "Starting engine…" : "Engine offline")
                        .font(.caption.weight(.semibold))
                    Text(store.online ? "Apple Silicon · Metal" : store.status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if starting {
                    ProgressView().controlSize(.mini)
                } else if store.online {
                    Menu {
                        Button("Restart Engine", systemImage: "arrow.clockwise") {
                            store.restartService()
                        }
                        .disabled(store.busy || store.service == nil)
                        if store.needsProjectFolder {
                            Button("Choose Project Folder…", systemImage: "folder") {
                                store.chooseProjectFolder()
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Engine options")
                    .accessibilityLabel("Engine options")
                }
            }
            if !store.online && !starting {
                Button {
                    if store.needsProjectFolder {
                        store.chooseProjectFolder()
                    } else {
                        store.restartService()
                    }
                } label: {
                    Label(store.needsProjectFolder ? "Choose Project Folder…" : "Start Engine",
                          systemImage: store.needsProjectFolder ? "folder" : "power")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.busy)
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11))
        .accessibilityElement(children: .contain)
    }
}
struct AnswerCard: View {
    let name: String
    let answer: Answer
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(name.replacingOccurrences(of: "_", with: " ").capitalized).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text(answer.value).font(.callout.weight(.semibold)).foregroundStyle(.primary).monospacedDigit()
            }
            if let prob = answer.displayedOutcomeProbability, let label = answer.displayedOutcomeLabel {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(label)
                        Spacer()
                        Text(prob, format: .percent.precision(.fractionLength(1))).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                    ProgressView(value: max(0, min(1, prob))).tint(.accentColor)
                        .accessibilityLabel(label)
                        .accessibilityValue(prob.formatted(.percent.precision(.fractionLength(1))))
                }.help("Probability of the displayed outcome (\(answer.value)). Full distribution in disclosure below.")
            } else if let confidence = answer.displayedConfidence {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(answer.confidenceLabel)
                        Spacer()
                        Text(confidence, format: .percent.precision(.fractionLength(1))).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                    ProgressView(value: max(0, min(1, confidence))).tint(.accentColor)
                        .accessibilityLabel(answer.confidenceLabel)
                        .accessibilityValue(confidence.formatted(.percent.precision(.fractionLength(1))))
                }.help(answer.confidenceExplanation)
            }
            if !answer.displayedProbabilities.isEmpty {
                DisclosureGroup("Probability distribution") {
                    VStack(spacing: 8) {
                        ForEach(answer.probabilityKeys, id: \.self) { key in
                            HStack { Text(answer.legend?[key]?.displayText ?? key.replacingOccurrences(of: "_", with: " ")).lineLimit(2); Spacer(); Text(answer.displayedProbabilities[key] ?? 0, format: .percent.precision(.fractionLength(1))).monospacedDigit() }.font(.caption)
                            ProgressView(value: max(0, min(1, answer.displayedProbabilities[key] ?? 0))).tint(.accentColor)
                        }
                    }.padding(.top, 8)
                }.font(.caption).foregroundStyle(.secondary)
            }
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ResultCard: View {
    let message: Message
    var store: Store? = nil
    var includeMessage = false
    var body: some View {
        if let result = message.prediction {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("AXON", systemImage: "waveform.path").font(.headline)
                    Spacer()
                }
                if includeMessage { Text(message.text).font(.callout).fixedSize(horizontal: false, vertical: true) }
                ForEach(result.answers.keys.sorted(), id: \.self) { key in
                    if let answer = result.answers[key] { AnswerCard(name: key, answer: answer) }
                }
                HStack {
                    Text("\(result.latency_ms, specifier: "%.1f") ms")
                        .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        .help("Server processing time, including queue wait.")
                    Spacer()
                    if let store {
                        Button("Draft Reply", systemImage: "text.bubble") { store.startDraftReply(for: message) }
                            .disabled(!store.online || store.isDraftingReply.values.contains(true))
                            .controlSize(.small)
                        Menu {
                            Button("Copy Markdown Summary", systemImage: "text.alignleft") { store.copyMarkdownSummary(for: message) }
                            Button("Copy JSON", systemImage: "curlybraces") { store.copyJSON(for: message) }
                            Button("Copy Card Image", systemImage: "photo") { store.copyCardImage(for: message) }
                        } label: { Image(systemName: "square.and.arrow.up") }
                        .menuStyle(.borderlessButton).fixedSize()
                        .accessibilityLabel("Export result").help("Export this message’s result")
                    }
                }
                if let store { DraftReplyPanel(message: message, store: store) }
            }.padding(18).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

private struct DraftReplyPanel: View {
    let message: Message
    @Bindable var store: Store
    @State private var expanded = true
    @State private var confirmInsert = false
    private var loading: Bool { store.isDraftingReply[message.id] == true }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Reply tone", selection: $store.selectedTone) {
                ForEach(ReplyTone.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }.pickerStyle(.segmented).disabled(loading)
            if loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(store.draftReplyPhase[message.id] ?? "Drafting…").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { store.cancelDraftReply(for: message.id) }.controlSize(.small)
                }
            }
            if let error = store.draftReplyErrors[message.id] {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                .padding(8)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            if let text = store.draftReplyText[message.id] {
                DisclosureGroup("Draft - review before sending", isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(text).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Copy", systemImage: "doc.on.doc") { store.copyDraftReply(for: message.id) }
                            Button("Insert into Composer", systemImage: "square.and.pencil") {
                                if store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { store.draft = text }
                                else { confirmInsert = true }
                            }
                        }.controlSize(.small)
                    }.padding(.top, 8)
                }.font(.caption.weight(.semibold))
            }
        }
        .onChange(of: store.draftReplyText[message.id]) { _, _ in expanded = true }
        .confirmationDialog("Replace the text in your composer?", isPresented: $confirmInsert) {
            Button("Replace Composer Text") { store.draft = store.draftReplyText[message.id] ?? store.draft }
        }
    }
}

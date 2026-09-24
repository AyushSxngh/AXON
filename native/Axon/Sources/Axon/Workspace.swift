import SwiftUI

struct Workspace: View {
    @Bindable var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool
    @State private var conversationToDelete: UUID?
    @AppStorage("showInspector") private var showInspector: Bool = true
    @AppStorage("sidebarVisibility") private var sidebarVisibility: String = "all"
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            VStack(spacing: 0) {
                HStack(spacing: AXSpacing.compact) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.tint)
                    Text("AXON")
                        .font(.title2.weight(.semibold))
                        .tracking(0.5)
                    Spacer()
                    Button {
                        conversationToDelete = store.selection
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .disabled(store.selection == nil || store.busy)
                    .help("Delete selected conversation")
                    .accessibilityLabel("Delete selected conversation")

                    Button {
                        store.newConversation()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("New conversation (⌘N)")
                    .accessibilityLabel("New conversation")
                }
                .padding(AXSpacing.regular)

                List(selection: $store.selection) {
                    Section("Conversations") {
                        ForEach(store.conversations) { c in
                            Label(c.title, systemImage: "bubble.left")
                                .lineLimit(1)
                                .padding(.vertical, AXSpacing.xxSmall)
                                .tag(c.id)
                                .contextMenu {
                                    Button("Delete Conversation", systemImage: "trash", role: .destructive) {
                                        conversationToDelete = c.id
                                    }
                                }
                        }
                    }
                }
                .listStyle(.sidebar)

                Divider()

                VStack(alignment: .leading, spacing: AXSpacing.medium) {
                    Text("WORKFLOWS")
                        .font(.caption2.weight(.semibold))
                        .tracking(1.0)
                        .foregroundStyle(.secondary)
                    ForEach(store.presets) { preset in
                        Button {
                            store.choosePreset(preset.id)
                        } label: {
                            HStack(spacing: AXSpacing.small) {
                                Image(systemName: preset.symbol)
                                    .frame(width: 20)
                                Text(preset.title)
                                    .font(.callout)
                                Spacer()
                                if store.current?.preset == preset.id {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                }
                            }
                            .foregroundStyle(store.current?.preset == preset.id ? Color.accentColor : Color.primary)
                            .padding(AXSpacing.small)
                            .background(
                                store.current?.preset == preset.id ? Color.accentColor.opacity(0.10) : Color.clear,
                                in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    EngineControl(store: store)
                }
                .padding(AXSpacing.regular)
            }
            .navigationSplitViewColumnWidth(min: AXLayout.sidebarMinWidth, ideal: AXLayout.sidebarIdealWidth, max: AXLayout.sidebarMaxWidth)
        } detail: {
            ZStack {
                if store.current?.messages.isEmpty != false {
                    welcome
                } else {
                    messageStream
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AXColor.canvas)
            .background(MainWindowAccessor())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composer
                    .background(AXColor.canvas.opacity(0.96))
            }
            .navigationTitle(store.selectedPreset != nil ? "AXON — \(store.selectedPreset!.title)" : "AXON")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation(AXMotion.resolved(AXMotion.standard, reduceMotion: reduceMotion)) {
                            showInspector.toggle()
                            store.showInspector = showInspector
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                    }
                    .help("Toggle inspector")
                    .accessibilityLabel("Toggle inspector")
                }
            }
            .inspector(isPresented: Binding(
                get: { showInspector },
                set: {
                    showInspector = $0
                    store.showInspector = $0
                }
            )) {
                Inspector(store: store)
                    .inspectorColumnWidth(min: AXLayout.inspectorMinWidth, ideal: AXLayout.inspectorIdealWidth, max: AXLayout.inspectorMaxWidth)
            }
        }
        .onAppear {
            columnVisibility = (sidebarVisibility == "detailOnly" ? .detailOnly : .all)
            store.showInspector = showInspector
        }
        .onChange(of: columnVisibility) { _, newVis in
            sidebarVisibility = (newVis == .detailOnly ? "detailOnly" : "all")
        }
        .onChange(of: store.showInspector) { _, newShow in
            if showInspector != newShow {
                showInspector = newShow
            }
        }
        .onChange(of: store.selection) { _, _ in
            store.customSchema = false
            store.syncSchema()
        }
        .confirmationDialog("Delete this conversation?", isPresented: Binding(
            get: { conversationToDelete != nil },
            set: { if !$0 { conversationToDelete = nil } }
        ), presenting: conversationToDelete) { id in
            Button("Delete Conversation", role: .destructive) {
                store.deleteConversation(id)
                conversationToDelete = nil
            }
        } message: { _ in
            Text("This removes the conversation and its local messages. This cannot be undone.")
        }
        .alert("AXON", isPresented: Binding(
            get: { store.failure != nil },
            set: { if !$0 { store.failure = nil } }
        )) {
            Button("OK") { store.failure = nil }
        } message: {
            Text(store.failure ?? "")
        }
    }

    private var welcome: some View {
        AXEmptyState(
            title: "Clarity at the speed of thought.",
            subtitle: "Choose questions, then provide a message to analyze.\nDecisions stay entirely on this Mac.",
            examples: [
                AXEmptyStateItem(
                    title: "Route a customer request",
                    message: "We were billed twice for March. Please refund the duplicate charge.",
                    symbol: "arrow.triangle.branch",
                    preset: "demo_triage"
                ),
                AXEmptyStateItem(
                    title: "Understand a support issue",
                    message: "Our production integration is down and we need a fix before our launch tomorrow.",
                    symbol: "person.crop.circle.badge.questionmark",
                    preset: "support_triage"
                ),
                AXEmptyStateItem(
                    title: "Check an email for risk",
                    message: "Your account will be closed. Send your password immediately to verify your identity.",
                    symbol: "checkmark.shield",
                    preset: "email_triage"
                )
            ],
            onSelectExample: { item in
                store.choosePreset(item.preset)
                store.draft = item.message
                composerFocused = true
            }
        )
    }

    private var messageStream: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: AXSpacing.large) {
                    ForEach(store.current?.messages ?? []) { message in
                        VStack(alignment: .leading, spacing: AXSpacing.regular) {
                            HStack {
                                Spacer(minLength: AXSpacing.xxLarge)
                                Text(message.text)
                                    .font(.body)
                                    .textSelection(.enabled)
                                    .padding(AXSpacing.regular)
                                    .background(
                                        Color.accentColor.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: AXRadius.regular, style: .continuous)
                                    )
                                    .frame(maxWidth: 520, alignment: .trailing)
                            }

                            if message.prediction != nil {
                                ResultCard(message: message, store: store)
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .offset(y: 8)),
                                        removal: .opacity
                                    ))
                            } else if let error = message.error {
                                Label(error, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                                    .textSelection(.enabled)
                            } else if store.activeMessageID == message.id {
                                HStack(spacing: AXSpacing.compact) {
                                    ProgressView().controlSize(.small)
                                    Text("Making sense of your message…")
                                        .foregroundStyle(.secondary)
                                        .font(.callout)
                                }
                                .padding(AXSpacing.regular)
                                .transition(.opacity)
                            } else {
                                Text("Request interrupted. Send the message again.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .id(message.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: AXLayout.contentMaxReadingWidth)
                .padding(.horizontal, AXSpacing.large)
                .padding(.top, AXSpacing.large)
                .padding(.bottom, AXSpacing.regular)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: store.current?.messages.count) { _, _ in
                withAnimation(AXMotion.resolved(.smooth(duration: 0.25), reduceMotion: reduceMotion)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: store.busy) { _, _ in
                withAnimation(AXMotion.resolved(.smooth(duration: 0.25), reduceMotion: reduceMotion)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
    }

    private var composer: some View {
        VStack(spacing: AXSpacing.small) {
            VStack(alignment: .leading, spacing: AXSpacing.medium) {
                TextField("Write or paste a message…", text: $store.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...6)
                    .font(.body)
                    .focused($composerFocused)
                    .accessibilityLabel("Message to analyze")

                HStack {
                    Button {
                        showInspector = true
                        store.showInspector = true
                        store.inspectorTab = "Schema"
                    } label: {
                        Label(store.customSchema ? "Custom questions" : store.selectedPreset?.title ?? "Choose questions",
                              systemImage: store.customSchema ? "curlybraces" : store.selectedPreset?.symbol ?? "list.bullet.clipboard")
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("View or edit the questions AXON answers")

                    Spacer()

                    Text("⌘ ↵")
                        .font(.caption)
                        .foregroundStyle(.tertiary)

                    Button {
                        Task { await store.send() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.body.weight(.semibold))
                            .frame(width: 24, height: 26)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Circle())
                    .disabled(store.busy || !store.online || store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Analyze message")
                }
            }
            .padding(AXSpacing.regular)
            .background(AXColor.card, in: RoundedRectangle(cornerRadius: AXRadius.medium, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AXRadius.medium, style: .continuous)
                    .strokeBorder(
                        composerFocused ? Color.accentColor.opacity(0.40) : AXColor.border,
                        lineWidth: AXSpacing.hairline
                    )
            )

            Text(store.online ? "Your message stays on this Mac." : store.status)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: AXLayout.contentMaxReadingWidth)
        .padding(.horizontal, AXSpacing.large)
        .padding(.top, AXSpacing.small)
        .padding(.bottom, AXSpacing.regular)
        .frame(maxWidth: .infinity)
    }
}

private struct EngineControl: View {
    let store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var starting: Bool { !store.online && store.service?.isRunning == true }

    var body: some View {
        VStack(alignment: .leading, spacing: AXSpacing.small) {
            HStack(spacing: AXSpacing.small) {
                Circle()
                    .fill(store.online ? Color.green : starting ? Color.orange : Color.secondary)
                    .frame(width: 7, height: 7)
                    .axAnimation(AXMotion.quick, value: store.online, reduceMotion: reduceMotion)
                    .axAnimation(AXMotion.quick, value: starting, reduceMotion: reduceMotion)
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
        .padding(AXSpacing.compact)
        .background(AXColor.subtleSurface, in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous)
                .strokeBorder(AXColor.border, lineWidth: AXSpacing.hairline)
        )
        .accessibilityElement(children: .contain)
    }
}

struct ResultCard: View {
    let message: Message
    var store: Store? = nil
    var includeMessage = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exportFeedback: String? = nil

    var body: some View {
        if let result = message.prediction {
            AXCard(radius: AXRadius.medium, padding: AXSpacing.regular) {
                HStack {
                    Label("AXON", systemImage: "waveform.path")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                    Spacer()
                }

                if includeMessage {
                    Text(message.text)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: AXSpacing.medium) {
                    ForEach(result.answers.keys.sorted(), id: \.self) { key in
                        if let answer = result.answers[key] {
                            SharedAnswerView(name: key, answer: answer, isCompact: false)
                            if key != result.answers.keys.sorted().last {
                                Divider()
                            }
                        }
                    }
                }

                Divider()

                ViewThatFits(in: .horizontal) {
                    HStack {
                        LatencyReadout(milliseconds: result.latency_ms)
                        Spacer()
                        footerActions(result: result)
                    }
                    VStack(alignment: .leading, spacing: AXSpacing.small) {
                        LatencyReadout(milliseconds: result.latency_ms)
                        footerActions(result: result)
                    }
                }

                if let store {
                    DraftReplyPanel(message: message, store: store)
                }
            }
        }
    }

    @ViewBuilder
    private func footerActions(result: Prediction) -> some View {
        if let store {
            HStack(spacing: AXSpacing.small) {
                Button {
                    store.startDraftReply(for: message)
                } label: {
                    Label("Draft Reply", systemImage: "text.bubble")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!store.online || store.isDraftingReply.values.contains(true))

                Menu {
                    Button("Copy Markdown Summary", systemImage: "text.alignleft") {
                        store.copyMarkdownSummary(for: message)
                        showFeedback("Summary copied")
                    }
                    Button("Copy JSON", systemImage: "curlybraces") {
                        store.copyJSON(for: message)
                        showFeedback("JSON copied")
                    }
                    Button("Copy Card Image", systemImage: "photo") {
                        store.copyCardImage(for: message)
                        showFeedback("Image copied")
                    }
                } label: {
                    HStack(spacing: AXSpacing.xxSmall) {
                        Image(systemName: exportFeedback != nil ? "checkmark" : "square.and.arrow.up")
                        if let feedback = exportFeedback {
                            Text(feedback)
                                .font(.caption2)
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(exportFeedback ?? "Export result")
                .help("Export this message’s result")
            }
        }
    }

    private func showFeedback(_ text: String) {
        withAnimation(AXMotion.resolved(AXMotion.quick, reduceMotion: reduceMotion)) {
            exportFeedback = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(AXMotion.resolved(AXMotion.quick, reduceMotion: reduceMotion)) {
                exportFeedback = nil
            }
        }
    }
}

private struct DraftReplyPanel: View {
    let message: Message
    @Bindable var store: Store
    @State private var confirmInsert = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var loading: Bool { store.isDraftingReply[message.id] == true }
    private var hasContent: Bool {
        loading || store.draftReplyText[message.id] != nil || store.draftReplyErrors[message.id] != nil
    }

    var body: some View {
        if hasContent {
            VStack(alignment: .leading, spacing: AXSpacing.compact) {
                Divider()

                // Header row: "Draft" leading, tone picker trailing
                HStack(alignment: .firstTextBaseline) {
                    Text("Draft")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    ViewThatFits(in: .horizontal) {
                        Picker("Reply tone", selection: $store.selectedTone) {
                            ForEach(ReplyTone.allCases, id: \.self) {
                                Text($0.rawValue.capitalized).tag($0)
                            }
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                        .labelsHidden()
                        .accessibilityLabel("Reply tone")
                        .frame(width: 210)
                        .disabled(loading)

                        Picker("Reply tone", selection: $store.selectedTone) {
                            ForEach(ReplyTone.allCases, id: \.self) {
                                Text($0.rawValue.capitalized).tag($0)
                            }
                        }
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .labelsHidden()
                        .accessibilityLabel("Reply tone")
                        .disabled(loading)
                    }
                }

                if loading {
                    HStack(spacing: AXSpacing.small) {
                        ProgressView().controlSize(.small)
                        Text(store.draftReplyPhase[message.id] ?? "Preparing draft…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel") {
                            store.cancelDraftReply(for: message.id)
                        }
                        .controlSize(.small)
                    }
                }

                if let error = store.draftReplyErrors[message.id] {
                    HStack(alignment: .top, spacing: AXSpacing.xSmall) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }
                    .padding(AXSpacing.small)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
                }

                if let text = store.draftReplyText[message.id] {
                    VStack(alignment: .leading, spacing: AXSpacing.small) {
                        Text("Review before sending")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text(text)
                            .font(.callout)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: AXSpacing.small) {
                            AXCopyButton(textToCopy: text, label: "Copy", isBordered: true) {
                                store.copyDraftReply(for: message.id)
                            }

                            Button {
                                if store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    store.draft = text
                                } else {
                                    confirmInsert = true
                                }
                            } label: {
                                Label("Insert into Composer", systemImage: "square.and.pencil")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Insert draft into composer")
                        }
                        .padding(.top, AXSpacing.xxSmall)
                    }
                    .padding(.top, AXSpacing.xxSmall)
                }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
            .confirmationDialog("Replace the text in your composer?", isPresented: $confirmInsert) {
                Button("Replace Composer Text") {
                    store.draft = store.draftReplyText[message.id] ?? store.draft
                }
            }
        }
    }
}

// MARK: - Stable Window Accessor
struct MainWindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.identifier = NSUserInterfaceItemIdentifier("mainWindow")
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            nsView.window?.identifier = NSUserInterfaceItemIdentifier("mainWindow")
        }
    }
}

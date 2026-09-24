import SwiftUI
import AppKit

@MainActor @Observable final class Store {
    var conversations: [Conversation] = []
    var selection: UUID? {
        didSet {
            guard selection != oldValue else { return }
            if oldValue != nil {
                cleanupEmptyConversations(except: selection)
            }
            syncSchema()
            save()
        }
    }
    var presets: [Preset] = []
    var draft = ""
    var busy = false
    var activeMessageID: UUID?
    var online = false
    var status = "Connecting to local engine…"
    var needsProjectFolder = false
    var latencyHistory: [Double] = []
    var memory = "—"
    var checkpoint = "—"
    var failure: String?
    var showInspector = true
    var inspectorTab = "Decisions"
    var schema = ""
    var customSchema = false
    var draftReplyText: [UUID: String] = [:]
    var isDraftingReply: [UUID: Bool] = [:]
    var draftReplyPhase: [UUID: String] = [:]
    var draftReplyErrors: [UUID: String] = [:]
    var replyModelLoaded = false
    var selectedTone = ReplyTone.professional
    @ObservationIgnored private var replyTasks: [UUID: Task<Void, Never>] = [:]
    var schemaPrompt = ""
    var isGeneratingSchema = false
    var schemaGenerationError: String?
    var service: Process?
    private var serviceLog: FileHandle?
    private var lastStartAttempt = Date.distantPast
    var port = 7861
    var endpoint: URL { URL(string: "http://127.0.0.1:\(port)")! }
    private(set) var authToken: String?
    var hudText = ""
    var hudPreset = "demo_triage"
    var hudMessage: Message?
    var hudBusy = false
    var hudError: String?
    var onShowHud: (() -> Void)?
    static let defaultStorage: URL = {
        let appSupport = URL.applicationSupportDirectory
        let axonStorage = appSupport.appending(path: "Axon/conversations.json")
        let legacyStorage = appSupport.appending(path: "Laya/conversations.json")
        if !FileManager.default.fileExists(atPath: axonStorage.path) && FileManager.default.fileExists(atPath: legacyStorage.path) {
            try? FileManager.default.createDirectory(at: axonStorage.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: legacyStorage, to: axonStorage)
        }
        return axonStorage
    }()
    private let storage: URL
    var current: Conversation? { conversations.first { $0.id == selection } }
    var selectedPreset: Preset? { presets.first { $0.id == current?.preset } }
    var latest: Message? { current?.messages.last }
    init(storageURL: URL? = nil) {
        let storeURL = storageURL ?? Self.defaultStorage
        self.storage = storeURL
        authToken = Self.generateAuthToken()
        if let data = try? Data(contentsOf: storeURL), let saved = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = saved
        }
        // Clean up excess empty conversations loaded from previous sessions
        if conversations.filter({ !$0.messages.isEmpty }).isEmpty {
            let first = conversations.first ?? Conversation()
            conversations = [first]
            selection = first.id
        } else {
            let firstHasMessages = conversations.first?.messages.isEmpty == false
            if !firstHasMessages {
                let first = conversations.first!
                conversations = [first] + conversations.dropFirst().filter { !$0.messages.isEmpty }
            } else {
                conversations.removeAll { $0.messages.isEmpty }
            }
            selection = conversations.first?.id
        }
        if conversations.isEmpty { newConversation() }
        else { syncSchema() }
    }
    nonisolated static func generateAuthToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }
    func signRequest(_ request: inout URLRequest) {
        if let token = authToken, !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-Axon-Token")
            request.setValue(token, forHTTPHeaderField: "X-Laya-Token")
        }
    }
    func startDraftReply(for message: Message) {
        guard replyTasks[message.id] == nil else { return }
        replyTasks[message.id] = Task {
            await draftReply(for: message)
            replyTasks[message.id] = nil
        }
    }
    func cancelDraftReply(for id: UUID) { replyTasks[id]?.cancel() }
    func draftReply(for message: Message) async {
        guard online, let prediction = message.prediction, isDraftingReply[message.id] != true else { return }
        isDraftingReply[message.id] = true
        draftReplyErrors[message.id] = nil
        draftReplyPhase[message.id] = "Preparing draft…"
        defer {
            isDraftingReply[message.id] = nil
            draftReplyPhase[message.id] = nil
        }
        do {
            try Task.checkCancellation()
            var request = URLRequest(url: endpoint.appending(path: "api/reply/draft"))
            request.httpMethod = "POST"
            request.timeoutInterval = 40
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            signRequest(&request)
            request.httpBody = try JSONEncoder().encode(ReplyRequest(message: message.text, answers: prediction.answers, tone: selectedTone.rawValue))
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            let reply = try JSONDecoder().decode(ReplyResponse.self, from: data)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  reply.status == "success", let text = reply.draft, !text.isEmpty else {
                throw NSError(domain: "Axon", code: 1, userInfo: [NSLocalizedDescriptionKey: reply.error ?? "Could not generate a draft."])
            }
            replyModelLoaded = true
            draftReplyText[message.id] = text
        } catch {
            if !Task.isCancelled { draftReplyErrors[message.id] = error.localizedDescription }
        }
    }
    private func discardDrafts(for messages: [Message]) {
        for message in messages {
            cancelDraftReply(for: message.id)
            draftReplyText[message.id] = nil
            draftReplyPhase[message.id] = nil
            draftReplyErrors[message.id] = nil
        }
    }
    func copyDraftReply(for id: UUID) {
        guard let text = draftReplyText[id] else { return }
        do { try copyText(text) } catch { failure = error.localizedDescription }
    }
    func copyMarkdownSummary(for message: Message) {
        do { try copyText(VerdictExport.markdown(for: message)) }
        catch { failure = "Could not copy summary: \(error.localizedDescription)" }
    }
    func copyJSON(for message: Message) {
        do { try copyText(VerdictExport.json(for: message)) }
        catch { failure = "Could not copy JSON: \(error.localizedDescription)" }
    }
    private func copyText(_ text: String) throws {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else { throw VerdictExport.ExportError.clipboard }
    }
    func copyCardImage(for message: Message) {
        guard message.prediction != nil else { failure = "There is no result to export."; return }
        let renderer = ImageRenderer(content: ResultCard(message: message, includeMessage: true)
            .frame(width: 640)
            .environment(\.colorScheme, .light)
            .tint(axonAccentColor(UserDefaults.standard.string(forKey: "accent") ?? "blue"))
            .background(Color(nsColor: .textBackgroundColor)))
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            failure = "Could not render the result card."; return
        }
        NSPasteboard.general.clearContents()
        if !NSPasteboard.general.setData(png, forType: .png) { failure = "Could not copy the card image." }
    }
    func save() {
        do {
            try FileManager.default.createDirectory(at: storage.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(conversations).write(to: storage, options: .atomic)
        } catch { failure = "Could not save conversations: \(error.localizedDescription)" }
    }
    func newConversation() {
        if let curr = current, curr.messages.isEmpty {
            draft = ""
            customSchema = false
            syncSchema()
            save()
            return
        }
        cleanupEmptyConversations(except: nil)
        let c = Conversation()
        conversations.insert(c, at: 0)
        selection = c.id
        draft = ""
        customSchema = false
        syncSchema()
        save()
    }
    func cleanupEmptyConversations(except keepId: UUID? = nil) {
        conversations.removeAll { conv in
            conv.id != keepId && conv.messages.isEmpty
        }
    }
    func deleteConversation(_ id: UUID) {
        guard !busy else { return }
        discardDrafts(for: conversations.first(where: { $0.id == id })?.messages ?? [])
        conversations.removeAll { $0.id == id }
        if selection == id {
            selection = conversations.first?.id
            if selection == nil { newConversation() }
            else { syncSchema(); save() }
        } else { save() }
    }
    func clear() {
        guard !busy, let i = conversations.firstIndex(where: { $0.id == selection }) else { return }
        discardDrafts(for: conversations[i].messages)
        conversations[i].messages = []; conversations[i].title = "New conversation"; save()
    }
    func choosePreset(_ id: String) {
        guard let i = conversations.firstIndex(where: { $0.id == selection }) else { return }
        conversations[i].preset = id; conversations[i].customQuestionsJSON = nil; customSchema = false; syncSchema(); save()
    }
    func syncSchema() {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let saved = current?.customQuestionsJSON { customSchema = true; schema = saved }
        else {
            customSchema = false
            schema = selectedPreset.flatMap { try? encoder.encode($0.questions) }.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        }
    }
    func setCustomSchemaEnabled(_ enabled: Bool) {
        guard let i = conversations.firstIndex(where: { $0.id == selection }) else { return }
        customSchema = enabled
        conversations[i].customQuestionsJSON = enabled ? schema : nil
        if !enabled { syncSchema() }
        save()
    }
    func saveCustomSchema() {
        guard customSchema, let i = conversations.firstIndex(where: { $0.id == selection }) else { return }
        conversations[i].customQuestionsJSON = schema
        save()
    }
    func addQuestion(id: String, definition: JSONValue) throws {
        guard let data = schema.data(using: .utf8) else { throw QuestionBuilderError("The current schema is not valid JSON.") }
        var questions = try JSONDecoder().decode([String: JSONValue].self, from: data)
        if questions[id] != nil { throw QuestionBuilderError("A question with this ID already exists.") }
        questions[id] = definition
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        schema = String(decoding: try encoder.encode(questions), as: UTF8.self)
        setCustomSchemaEnabled(true)
    }
    func generateSchema() async {
        let prompt = schemaPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isGeneratingSchema, online else { return }
        isGeneratingSchema = true
        schemaGenerationError = nil
        defer { isGeneratingSchema = false }
        do {
            var request = URLRequest(url: endpoint.appending(path: "api/schema/generate"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 60
            signRequest(&request)
            request.httpBody = try JSONSerialization.data(withJSONObject: ["prompt": prompt])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let questions = json["questions"] as? [String: Any] else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw NSError(domain: "Axon", code: 1, userInfo: [NSLocalizedDescriptionKey: errObj?["error"] as? String ?? "Failed to generate schema"])
            }
            let prettyData = try JSONSerialization.data(withJSONObject: questions, options: [.prettyPrinted, .sortedKeys])
            if let prettyString = String(data: prettyData, encoding: .utf8) {
                schema = prettyString
                setCustomSchemaEnabled(true)
                schemaPrompt = ""
            }
        } catch {
            schemaGenerationError = error.localizedDescription
        }
    }
    func startService() {
        guard service == nil else { return }
        lastStartAttempt = Date()
        let configured = UserDefaults.standard.string(forKey: "projectPath") ?? ""
        let root = configured.isEmpty ? (Bundle.main.object(forInfoDictionaryKey: "AxonProjectPath") as? String ?? Bundle.main.object(forInfoDictionaryKey: "LayaProjectPath") as? String ?? "") : configured
        let folder = URL(fileURLWithPath: root)
        let python = folder.appending(path: ".venv/bin/python")
        guard !root.isEmpty, FileManager.default.isExecutableFile(atPath: python.path), FileManager.default.fileExists(atPath: folder.appending(path: "chat_server_mlx.py").path) else {
            needsProjectFolder = true
            status = "Choose the Axon project folder"; return
        }
        needsProjectFolder = false
        let targetPort = findAvailablePort(startingAt: 7861)
        self.port = targetPort
        let process = Process(); process.executableURL = python
        process.arguments = ["-u", folder.appending(path: "chat_server_mlx.py").path, "--port", "\(targetPort)"]
        process.currentDirectoryURL = folder
        var env = ProcessInfo.processInfo.environment
        if let token = authToken {
            env["AXON_AUTH_TOKEN"] = token
            env["LAYA_AUTH_TOKEN"] = token
        }
        env["AXON_WATCH_PARENT"] = "1"
        env["LAYA_WATCH_PARENT"] = "1"
        process.environment = env
        do {
            let logs = URL.applicationSupportDirectory.appending(path: "Axon")
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
            let log = logs.appending(path: "engine.log")
            if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
            let handle = try FileHandle(forWritingTo: log); try handle.seekToEnd()
            process.standardOutput = handle; process.standardError = handle
            process.terminationHandler = { [weak self] proc in
                DispatchQueue.main.async {
                    if proc.terminationStatus == 48 {
                        self?.failure = "Port \(targetPort) is already in use by another process."
                    }
                }
            }
            try process.run(); service = process; serviceLog = handle
            status = "Loading MLX checkpoint…"
        } catch { failure = "Engine could not start: \(error.localizedDescription)" }
    }
    private func isPortAvailable(_ port: Int) -> Bool {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }
        var opt: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &opt, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = __uint8_t(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr)
        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return bindResult == 0
    }
    private func findAvailablePort(startingAt initialPort: Int) -> Int {
        if isPortAvailable(initialPort) {
            return initialPort
        }
        for p in (initialPort + 1)...(initialPort + 5) {
            if isPortAvailable(p) {
                return p
            }
        }
        return initialPort
    }
    func stopService() {
        for task in replyTasks.values { task.cancel() }
        if service?.isRunning == true { service?.terminate() }
        service = nil; try? serviceLog?.close(); serviceLog = nil
    }
    func restartService() {
        guard !busy else { return }
        if service == nil && online {
            failure = "This engine was started outside Axon. Restart it from the process that launched it."
            return
        }
        stopService()
        online = false
        status = "Starting local engine…"
        startService()
    }
    func chooseProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose Axon"
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: "projectPath")
            restartService()
        }
    }
    func monitor() async {
        while !Task.isCancelled {
            await refresh()
            if !online && service == nil && Date().timeIntervalSince(lastStartAttempt) >= 8 {
                startService()
            }
            try? await Task.sleep(for: .seconds(4))
        }
    }
    func refresh() async {
        guard !busy else { return }
        do {
            var request = URLRequest(url: endpoint.appending(path: "api/status")); request.timeoutInterval = 2
            signRequest(&request)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["device"] as? String == "MLX Metal" else { throw URLError(.badServerResponse) }
            online = true; status = "MLX Metal · On device"
            checkpoint = object["model"] as? String ?? "—"
            if let value = object["active_memory_mb"] as? Double { memory = "\(Int(value)) MB" }
            if let loaded = object["reply_model_loaded"] as? Bool { replyModelLoaded = loaded }
            if presets.isEmpty {
                var presetReq = URLRequest(url: endpoint.appending(path: "api/presets"))
                presetReq.timeoutInterval = 5
                signRequest(&presetReq)
                let (data, _) = try await URLSession.shared.data(for: presetReq)
                let decoded = try JSONDecoder().decode([String: Preset].self, from: data)
                let order = ["demo_triage", "support_triage", "guardrails", "email_triage"]
                presets = order.compactMap { id in guard var p = decoded[id] else { return nil }; p.id = id; return p }
                syncSchema()
            }
        } catch {
            online = false
            if service?.isRunning == true { status = "Waiting for MLX engine…" }
            else { status = "Engine offline · Check Settings"; if service != nil { stopService() } }
        }
    }
    func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy, online, let cid = selection, let i = conversations.firstIndex(where: { $0.id == cid }) else { return }
        var payload: [String: Any] = ["message": text, "preset": conversations[i].preset]
        if customSchema {
            do {
                guard let data = schema.data(using: .utf8), let questions = try JSONSerialization.jsonObject(with: data) as? [String: Any], !questions.isEmpty else { throw URLError(.cannotParseResponse) }
                payload["questions"] = questions
            } catch { failure = "The question schema must be a nonempty JSON object."; return }
        }
        let message = Message(text: text)
        conversations[i].messages.append(message)
        if conversations[i].messages.count == 1 { conversations[i].title = String(text.prefix(44)) }
        draft = ""; busy = true; activeMessageID = message.id; save()
        defer { busy = false; activeMessageID = nil; save() }
        do {
            var request = URLRequest(url: endpoint.appending(path: "api/predict")); request.httpMethod = "POST"; request.timeoutInterval = 120
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            signRequest(&request)
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                let error = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw NSError(domain: "Axon", code: 1, userInfo: [NSLocalizedDescriptionKey: error?["error"] as? String ?? "Engine request failed"])
            }
            let result = try JSONDecoder().decode(Prediction.self, from: data)
            latencyHistory = LatencySummary.appending(result.latency_ms, to: latencyHistory)
            if let value = result.active_memory_mb, value.isFinite, value >= 0 { memory = "\(Int(value)) MB" }
            if let i = conversations.firstIndex(where: { $0.id == cid }), let j = conversations[i].messages.firstIndex(where: { $0.id == message.id }) {
                conversations[i].messages[j].prediction = result
                let object = try JSONSerialization.jsonObject(with: data)
                conversations[i].messages[j].raw = String(data: try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)
            }
        } catch {
            if let i = conversations.firstIndex(where: { $0.id == cid }), let j = conversations[i].messages.firstIndex(where: { $0.id == message.id }) { conversations[i].messages[j].error = error.localizedDescription }
        }
    }
    func runHudTriage(text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, online else {
            if !online { hudError = "Local engine is offline." }
            return
        }
        hudBusy = true
        hudError = nil
        defer { hudBusy = false }
        do {
            var request = URLRequest(url: endpoint.appending(path: "api/predict"))
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            signRequest(&request)
            let payload: [String: Any] = ["message": clean, "preset": hudPreset]
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw NSError(domain: "Axon", code: 1, userInfo: [NSLocalizedDescriptionKey: errObj?["error"] as? String ?? "Triage request failed"])
            }
            let result = try JSONDecoder().decode(Prediction.self, from: data)
            var msg = Message(text: clean)
            msg.prediction = result
            hudMessage = msg
        } catch {
            hudError = error.localizedDescription
        }
    }
    func openInMainConversation(text: String, prediction: Prediction) {
        var msg = Message(text: text)
        msg.prediction = prediction
        if let curr = current, curr.messages.isEmpty, let idx = conversations.firstIndex(where: { $0.id == curr.id }) {
            conversations[idx].title = String(text.prefix(44))
            conversations[idx].preset = hudPreset
            conversations[idx].messages = [msg]
            conversations[idx].customQuestionsJSON = nil
            customSchema = false
            syncSchema()
            save()
            return
        }
        cleanupEmptyConversations(except: nil)
        var conv = Conversation()
        conv.title = String(text.prefix(44))
        conv.preset = hudPreset
        conv.messages.append(msg)
        conversations.insert(conv, at: 0)
        selection = conv.id
        syncSchema()
        save()
    }
    nonisolated static func parseTriageURL(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "axon" || scheme == "laya" else { return nil }
        guard let host = url.host?.lowercased(), host == "triage" else { return nil }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        guard let text = components.queryItems?.first(where: { $0.name == "text" })?.value, !text.isEmpty else { return nil }
        let capped = String(text.prefix(2000))
        return capped.isEmpty ? nil : capped
    }
    func handleOpenURL(_ url: URL) {
        guard let text = Self.parseTriageURL(url) else { return }
        hudText = text
        onShowHud?()
        Task {
            await runHudTriage(text: text)
        }
    }
    func handleServiceTriage(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let capped = String(clean.prefix(2000))
        hudText = capped
        onShowHud?()
        Task {
            await runHudTriage(text: capped)
        }
    }
}

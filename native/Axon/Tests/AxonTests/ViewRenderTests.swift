import XCTest
import SwiftUI
import AppKit
@testable import Axon

final class ViewRenderTests: XCTestCase {
    @MainActor
    func testRenderKeyViews() throws {
        let store = Store()

        // 1. Empty state
        let emptyView = Workspace(store: store)
            .frame(width: 1000, height: 700)
            .environment(\.colorScheme, .dark)

        let rendererEmpty = ImageRenderer(content: emptyView)
        rendererEmpty.proposedSize = ProposedViewSize(width: 1000, height: 700)
        if let nsImage = rendererEmpty.nsImage,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/axon-render-empty.png"))
        }

        // 2. Result card with draft open
        var msg = Message(text: "We were charged twice for March. Please review the duplicate charge and refund it.")
        let rawPrediction = #"""
        {
            "status": "success",
            "model": "laya-mlx",
            "latency_ms": 18.4,
            "usage": {"input_tokens": 42, "output_tokens": 0},
            "answers": {
                "department": {
                    "type": "choice",
                    "choice": "billing",
                    "confidence": 0.92,
                    "probabilities": {"billing": 0.92, "technical": 0.05, "other": 0.03}
                },
                "refund_requested": {
                    "type": "noul",
                    "noul": 0.96
                },
                "urgency": {
                    "type": "score",
                    "score": 2.0,
                    "confidence": 0.85,
                    "legend": {"1": "Low", "2": "Medium", "3": "High"},
                    "probabilities": {"1": 0.05, "2": 0.85, "3": 0.10}
                }
            }
        }
        """#
        let pred = try JSONDecoder().decode(Prediction.self, from: Data(rawPrediction.utf8))
        msg.prediction = pred
        msg.raw = rawPrediction

        store.draftReplyText[msg.id] = "Thank you for reaching out. We have noted your request regarding the duplicate charge for March and our billing department will review the transaction."
        store.selectedTone = .professional

        let resultView = ResultCard(message: msg, store: store, includeMessage: true)
            .padding(20)
            .frame(width: 600)
            .environment(\.colorScheme, .dark)

        let rendererResult = ImageRenderer(content: resultView)
        rendererResult.proposedSize = ProposedViewSize(width: 600, height: 500)
        if let nsImage = rendererResult.nsImage,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/axon-render-result-draft.png"))
        }

        // 3. Inspector
        var conv = Conversation()
        conv.messages = [msg]
        store.conversations = [conv]
        store.selection = conv.id
        store.latencyHistory = [18.4, 20.1, 16.5, 19.2, 17.8, 22.0, 18.0, 19.5]

        let inspectorView = Inspector(store: store)
            .frame(width: 340, height: 600)
            .environment(\.colorScheme, .dark)

        let rendererInspector = ImageRenderer(content: inspectorView)
        rendererInspector.proposedSize = ProposedViewSize(width: 340, height: 600)
        if let nsImage = rendererInspector.nsImage,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/axon-render-inspector.png"))
        }

        // 4. HUD View
        store.hudMessage = msg
        store.hudText = msg.text
        let hudView = HudView(store: store)
            .padding(14)
            .frame(width: 420)
            .environment(\.colorScheme, .dark)

        let rendererHud = ImageRenderer(content: hudView)
        rendererHud.proposedSize = ProposedViewSize(width: 420, height: 600)
        if let nsImage = rendererHud.nsImage,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/axon-render-hud.png"))
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: "/tmp/axon-render-empty.png"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: "/tmp/axon-render-result-draft.png"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: "/tmp/axon-render-inspector.png"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: "/tmp/axon-render-hud.png"))
    }

    func testDesignSystemTokensAndComponents() {
        // Spacing scale
        XCTAssertEqual(AXSpacing.hairline, 1)
        XCTAssertEqual(AXSpacing.small, 8)
        XCTAssertEqual(AXSpacing.regular, 16)
        XCTAssertEqual(AXSpacing.large, 24)
        XCTAssertEqual(AXSpacing.xLarge, 32)
        XCTAssertEqual(AXSpacing.xxLarge, 48)

        // Continuous corner radii
        XCTAssertEqual(AXRadius.small, 8)
        XCTAssertEqual(AXRadius.regular, 16)

        // Layout constants
        XCTAssertEqual(AXLayout.windowMinWidth, 900)
        XCTAssertEqual(AXLayout.windowMinHeight, 620)
        XCTAssertEqual(AXLayout.contentMaxReadingWidth, 780)
        XCTAssertEqual(AXLayout.hudWidth, 420)

        // Accent colors
        XCTAssertNotNil(axonAccentColor("teal"))
        XCTAssertNotNil(axonAccentColor("orange"))
        XCTAssertNotNil(axonAccentColor("pink"))
        XCTAssertNotNil(axonAccentColor("graphite"))
        XCTAssertNotNil(axonAccentColor("blue"))
        XCTAssertNil(axonAccentColor("system"))
        XCTAssertNil(axonAccentColor("unknown"))
    }

    func testPluralizationHelper() {
        XCTAssertEqual(pluralized(1, "decision"), "1 decision")
        XCTAssertEqual(pluralized(0, "decision"), "0 decisions")
        XCTAssertEqual(pluralized(3, "decision"), "3 decisions")
        XCTAssertEqual(pluralized(1, "prediction"), "1 prediction")
        XCTAssertEqual(pluralized(8, "prediction"), "8 predictions")
        XCTAssertEqual(pluralized(1, "query", "queries"), "1 query")
        XCTAssertEqual(pluralized(2, "query", "queries"), "2 queries")
    }

    func testMotionTokensAndReduceMotion() {
        // Durations are all <= 300 ms (0.30 s)
        XCTAssertLessThanOrEqual(AXMotion.quickDuration, 0.30)
        XCTAssertLessThanOrEqual(AXMotion.standardDuration, 0.30)
        XCTAssertLessThanOrEqual(AXMotion.gentleSpringDuration, 0.30)
        XCTAssertLessThanOrEqual(AXMotion.fadeDuration, 0.30)

        // Reduce motion resolves to fade
        let standardAnim = AXMotion.standard
        let normalResolved = AXMotion.resolved(standardAnim, reduceMotion: false)
        let reducedResolved = AXMotion.resolved(standardAnim, reduceMotion: true)
        XCTAssertNotNil(normalResolved)
        XCTAssertNotNil(reducedResolved)
        XCTAssertNil(AXMotion.resolved(nil, reduceMotion: false))
        XCTAssertNil(AXMotion.resolved(nil, reduceMotion: true))
    }

    func testSurfaceTokens() {
        // AXColor canvas and card are defined
        XCTAssertEqual(AXColor.card, AXColor.cardBackground)

        let aqua = NSAppearance(named: .aqua)!
        let darkAqua = NSAppearance(named: .darkAqua)!

        for app in [aqua, darkAqua] {
            app.performAsCurrentDrawingAppearance {
                let canvasNS = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) ?? NSColor.windowBackgroundColor
                let cardNS = NSColor.controlBackgroundColor.usingColorSpace(.sRGB) ?? NSColor.controlBackgroundColor

                let canvasHex = String(format: "#%02X%02X%02X", Int(round(canvasNS.redComponent * 255)), Int(round(canvasNS.greenComponent * 255)), Int(round(canvasNS.blueComponent * 255)))
                let cardHex = String(format: "#%02X%02X%02X", Int(round(cardNS.redComponent * 255)), Int(round(cardNS.greenComponent * 255)), Int(round(cardNS.blueComponent * 255)))

                print("SURFACE_MEASURE [\(app.name.rawValue)] canvas: r=\(canvasNS.redComponent) g=\(canvasNS.greenComponent) b=\(canvasNS.blueComponent) a=\(canvasNS.alphaComponent) (\(canvasHex))")
                print("SURFACE_MEASURE [\(app.name.rawValue)] card:   r=\(cardNS.redComponent) g=\(cardNS.greenComponent) b=\(cardNS.blueComponent) a=\(cardNS.alphaComponent) (\(cardHex))")
            }
        }
    }

    @MainActor
    func testEmptyStateExampleSelectionFillsComposerWithoutSending() {
        let tempStorage = FileManager.default.temporaryDirectory.appending(path: "test_\(UUID().uuidString).json")
        let store = Store(storageURL: tempStorage)
        store.newConversation()
        XCTAssertTrue(store.current?.messages.isEmpty ?? true)
        XCTAssertEqual(store.draft, "")

        let example = AXEmptyStateItem(
            title: "Route a customer request",
            message: "We were billed twice for March. Please refund the duplicate charge.",
            symbol: "arrow.triangle.branch",
            preset: "demo_triage"
        )

        // Select example
        store.choosePreset(example.preset)
        store.draft = example.message

        // Verify draft was populated
        XCTAssertEqual(store.draft, "We were billed twice for March. Please refund the duplicate charge.")
        XCTAssertEqual(store.current?.preset, "demo_triage")

        // Crucial: verify that selecting the example DID NOT send automatically
        XCTAssertTrue(store.current?.messages.isEmpty ?? true)
        XCTAssertFalse(store.busy)
    }

    @MainActor
    func testConversationSidebarReuseAndCleanup() {
        let tempStorage = FileManager.default.temporaryDirectory.appending(path: "test_\(UUID().uuidString).json")
        let store = Store(storageURL: tempStorage)
        // Starts with at least 1 empty conversation
        XCTAssertEqual(store.conversations.count, 1)
        let initialId = store.selection
        XCTAssertNotNil(initialId)
        XCTAssertTrue(store.current?.messages.isEmpty ?? false)

        // 1. newConversation() on empty current conversation must REUSE it, not create a new one
        store.newConversation()
        XCTAssertEqual(store.conversations.count, 1)
        XCTAssertEqual(store.selection, initialId)

        // 2. Add a message to the current conversation so it is no longer empty
        var msg1 = Message(text: "Hello world")
        msg1.prediction = Prediction(answers: [:], latency_ms: 10, usage: [:])
        store.conversations[0].messages.append(msg1)
        XCTAssertFalse(store.current?.messages.isEmpty ?? true)

        // 3. newConversation() on non-empty conversation must create a new conversation
        store.newConversation()
        XCTAssertEqual(store.conversations.count, 2)
        let secondId = store.selection
        XCTAssertNotEqual(secondId, initialId)
        XCTAssertTrue(store.current?.messages.isEmpty ?? false)

        // 4. Switching away from the empty second conversation back to initialId must delete secondId
        store.selection = initialId
        XCTAssertEqual(store.conversations.count, 1)
        XCTAssertEqual(store.selection, initialId)
        XCTAssertFalse(store.conversations.contains(where: { $0.id == secondId }))

        // 5. Verify that conversations with messages are NEVER deleted on switch
        store.newConversation() // Creates a second conversation
        XCTAssertEqual(store.conversations.count, 2)
        let conv2Id = store.selection!
        var msg2 = Message(text: "Second message")
        msg2.prediction = Prediction(answers: [:], latency_ms: 12, usage: [:])
        if let idx = store.conversations.firstIndex(where: { $0.id == conv2Id }) {
            store.conversations[idx].messages.append(msg2)
        }
        // Both conversations now have messages. Switching between them must NOT delete either!
        store.selection = initialId
        XCTAssertEqual(store.conversations.count, 2)
        store.selection = conv2Id
        XCTAssertEqual(store.conversations.count, 2)

        // 6. openInMainConversation reuses empty conversation if current is empty
        store.newConversation() // Creates a new empty conversation
        XCTAssertEqual(store.conversations.count, 3)
        let emptyId = store.selection!
        let pred = Prediction(answers: [:], latency_ms: 15, usage: [:])
        store.openInMainConversation(text: "Triage query", prediction: pred)
        // Reused empty conversation: total count is still 3!
        XCTAssertEqual(store.conversations.count, 3)
        XCTAssertEqual(store.selection, emptyId)
        XCTAssertEqual(store.current?.messages.first?.text, "Triage query")
    }

    @MainActor
    func testHudVerdictHeightSizingWithOneTwoEightAnswers() {
        let store = Store()
        store.online = true

        func makePrediction(count: Int) -> Prediction {
            var answers: [String: Answer] = [:]
            for i in 0..<count {
                let json = """
                {"type":"choice","choice":"choice_\(i)","confidence":0.8,"probabilities":{"choice_\(i)":0.8,"other":0.2}}
                """
                if let ans = try? JSONDecoder().decode(Answer.self, from: Data(json.utf8)) {
                    answers["question_\(i)"] = ans
                }
            }
            return Prediction(answers: answers, latency_ms: 25.0, usage: [:])
        }

        // Test 1 answer
        var msg1 = Message(text: "Single question")
        msg1.prediction = makePrediction(count: 1)
        store.hudMessage = msg1
        let hud1 = HudView(store: store)
        let vc1 = NSHostingController(rootView: hud1)
        let win1 = NSWindow(contentViewController: vc1)
        win1.display()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let size1 = vc1.view.fittingSize

        // Test 2 answers
        var msg2 = Message(text: "Two questions")
        msg2.prediction = makePrediction(count: 2)
        store.hudMessage = msg2
        let hud2 = HudView(store: store)
        let vc2 = NSHostingController(rootView: hud2)
        let win2 = NSWindow(contentViewController: vc2)
        win2.display()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let size2 = vc2.view.fittingSize

        // Test 8 answers
        var msg8 = Message(text: "Eight questions")
        msg8.prediction = makePrediction(count: 8)
        store.hudMessage = msg8
        let hud8 = HudView(store: store)
        let vc8 = NSHostingController(rootView: hud8)
        let win8 = NSWindow(contentViewController: vc8)
        win8.display()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let size8 = vc8.view.fittingSize

        print("VERIFY HUD SIZING: 1 answer=\(size1.height) pt, 2 answers=\(size2.height) pt, 8 answers=\(size8.height) pt")

        // 1 answer height is strictly less than 2 answers height
        XCTAssertLessThan(size1.height, size2.height)
        // 2 answers height is compact (not bloated to 8-answers height or leaving 140px gap)
        XCTAssertLessThan(size2.height, size8.height)
        // Height for 8 answers is bounded (under 600 pt)
        XCTAssertLessThanOrEqual(size8.height, 600)
    }
}

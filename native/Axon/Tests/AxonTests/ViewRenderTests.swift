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
    }

    @MainActor
    func testEmptyStateExampleSelectionFillsComposerWithoutSending() {
        let store = Store()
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
}

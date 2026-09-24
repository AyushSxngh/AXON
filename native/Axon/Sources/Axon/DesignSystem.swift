import SwiftUI
import AppKit

// MARK: - Spacing Scale
enum AXSpacing {
    /// 1 pt hairline separator
    static let hairline: CGFloat = 1
    /// 4 pt compact spacing
    static let xxSmall: CGFloat = 4
    /// 6 pt micro padding
    static let xSmall: CGFloat = 6
    /// 8 pt base spacing unit
    static let small: CGFloat = 8
    /// 10 pt intermediate spacing
    static let compact: CGFloat = 10
    /// 12 pt medium spacing
    static let medium: CGFloat = 12
    /// 16 pt standard padding
    static let regular: CGFloat = 16
    /// 20 pt section padding
    static let section: CGFloat = 20
    /// 24 pt generous layout spacing
    static let large: CGFloat = 24
    /// 32 pt major division
    static let xLarge: CGFloat = 32
    /// 48 pt broad layout break
    static let xxLarge: CGFloat = 48
}

// MARK: - Corner Radii
enum AXRadius {
    /// 8 pt continuous corner radius for compact elements & chips
    static let small: CGFloat = 8
    /// 12 pt continuous corner radius for cards and containers
    static let medium: CGFloat = 12
    /// 16 pt continuous corner radius for windows and panels
    static let regular: CGFloat = 16
}

// MARK: - Layout Constants
enum AXLayout {
    static let windowMinWidth: CGFloat = 900
    static let windowMinHeight: CGFloat = 620
    static let windowDefaultWidth: CGFloat = 1260
    static let windowDefaultHeight: CGFloat = 820

    static let sidebarMinWidth: CGFloat = 210
    static let sidebarIdealWidth: CGFloat = 240
    static let sidebarMaxWidth: CGFloat = 280

    static let inspectorMinWidth: CGFloat = 280
    static let inspectorIdealWidth: CGFloat = 320
    static let inspectorMaxWidth: CGFloat = 420

    static let contentMaxReadingWidth: CGFloat = 780
    static let hudWidth: CGFloat = 420
    static let hudMaxHeight: CGFloat = 460
}

// MARK: - Semantic Color Helpers
enum AXColor {
    static let border = Color(nsColor: .separatorColor).opacity(0.25)
    static let subtleSurface = Color.primary.opacity(0.03)
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
}

// MARK: - Accent Color Helper
func axonAccentColor(_ name: String) -> Color? {
    switch name {
    case "teal": .teal
    case "orange": .orange
    case "pink": .pink
    case "graphite": .gray
    case "blue": .blue
    case "system": nil
    default: nil
    }
}

func accentColor(_ name: String) -> Color? {
    axonAccentColor(name)
}

// MARK: - Reusable AXCard
struct AXCard<Content: View>: View {
    var radius: CGFloat = AXRadius.medium
    var padding: CGFloat = AXSpacing.regular
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: AXSpacing.medium) {
            content()
        }
        .padding(padding)
        .background(AXColor.cardBackground, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(AXColor.border, lineWidth: AXSpacing.hairline)
        )
    }
}

// MARK: - MetricRow
struct MetricRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.primary)
        }
        .font(.caption)
    }
}

// MARK: - String Formatting Helpers
func pluralized(_ count: Int, _ singular: String, _ plural: String? = nil) -> String {
    if count == 1 {
        return "\(count) \(singular)"
    }
    return "\(count) \(plural ?? (singular + "s"))"
}

// MARK: - ConfidenceBar (Slim Capsule)
struct ConfidenceBar: View {
    let value: Double
    var label: String = "Confidence"

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(nsColor: .quaternaryLabelColor))
                    .frame(height: 4)
                Capsule()
                    .fill(Color.accentColor.opacity(0.72))
                    .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(max(0, min(1, value))))), height: 4)
            }
        }
        .frame(height: 4)
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(1))))
    }
}

// MARK: - StatusPill
struct StatusPill: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, AXSpacing.small)
            .padding(.vertical, AXSpacing.xxSmall)
            .background(tint.opacity(0.12), in: Capsule())
            .foregroundStyle(tint)
    }
}

// MARK: - LatencyReadout
struct LatencyReadout: View {
    let milliseconds: Double

    var body: some View {
        Text("\(milliseconds, specifier: "%.1f") ms")
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .help("Server processing time, including queue wait.")
            .accessibilityLabel("Latency \(String(format: "%.1f", milliseconds)) milliseconds")
    }
}

// MARK: - Shared Unified Answer View
struct SharedAnswerView: View {
    let name: String
    let answer: Answer
    var isCompact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: AXSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                Text(name.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(isCompact ? .caption.weight(.medium) : .callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if let choice = answer.choice {
                    StatusPill(text: choice.capitalized, tint: .primary)
                } else if answer.noul != nil {
                    let isYes = answer.value == "Yes"
                    let isUncertain = answer.value == "Uncertain"
                    StatusPill(
                        text: answer.value,
                        tint: isUncertain ? .secondary : isYes ? .orange : .secondary
                    )
                } else if let score = answer.score {
                    StatusPill(text: String(format: "%.2f", score), tint: .blue)
                } else {
                    Text(answer.value)
                        .font(isCompact ? .caption.weight(.semibold) : .callout.weight(.semibold))
                        .monospacedDigit()
                }
            }

            if let prob = answer.displayedOutcomeProbability, let label = answer.displayedOutcomeLabel {
                VStack(alignment: .leading, spacing: AXSpacing.xxSmall) {
                    HStack {
                        Text(label)
                        Spacer()
                        Text(prob, format: .percent.precision(.fractionLength(1)))
                            .monospacedDigit()
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                    ConfidenceBar(value: prob, label: label)
                }
                .help("Probability of the displayed outcome (\(answer.value)). Full distribution in disclosure below.")
            } else if let confidence = answer.displayedConfidence {
                VStack(alignment: .leading, spacing: AXSpacing.xxSmall) {
                    HStack {
                        Text(answer.confidenceLabel)
                        Spacer()
                        Text(confidence, format: .percent.precision(.fractionLength(1)))
                            .monospacedDigit()
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                    ConfidenceBar(value: confidence, label: answer.confidenceLabel)
                }
                .help(answer.confidenceExplanation)
            }

            if !isCompact && !answer.displayedProbabilities.isEmpty {
                DisclosureGroup("Probability distribution") {
                    VStack(spacing: AXSpacing.small) {
                        ForEach(answer.probabilityKeys, id: \.self) { key in
                            HStack {
                                Text(answer.legend?[key]?.displayText ?? key.replacingOccurrences(of: "_", with: " "))
                                    .lineLimit(2)
                                Spacer()
                                Text(answer.displayedProbabilities[key] ?? 0, format: .percent.precision(.fractionLength(1)))
                                    .monospacedDigit()
                            }
                            .font(.caption2)
                            ConfidenceBar(
                                value: answer.displayedProbabilities[key] ?? 0,
                                label: key
                            )
                        }
                    }
                    .padding(.top, AXSpacing.xxSmall)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - AXEmptyState
struct AXEmptyStateItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let symbol: String
    let preset: String
}

struct AXEmptyState: View {
    let title: String
    let subtitle: String
    let examples: [AXEmptyStateItem]
    let onSelectExample: (AXEmptyStateItem) -> Void

    var body: some View {
        VStack(spacing: AXSpacing.large) {
            Spacer()
            Image(systemName: "waveform.path")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.tint)
                .frame(width: 76, height: 76)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: AXRadius.regular, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AXRadius.regular, style: .continuous)
                        .strokeBorder(AXColor.border, lineWidth: AXSpacing.hairline)
                )

            VStack(spacing: AXSpacing.small) {
                Text(title)
                    .font(.system(size: 28, weight: .semibold))
                    .tracking(-0.5)
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(AXSpacing.xxSmall)
            }

            VStack(spacing: AXSpacing.small) {
                ForEach(examples) { item in
                    Button {
                        onSelectExample(item)
                    } label: {
                        HStack(spacing: AXSpacing.medium) {
                            Image(systemName: item.symbol)
                                .foregroundStyle(.tint)
                                .frame(width: 20)
                            Text(item.title)
                                .font(.callout)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.left")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(AXSpacing.medium)
                        .background(AXColor.subtleSurface, in: RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: AXRadius.small, style: .continuous)
                                .strokeBorder(AXColor.border, lineWidth: AXSpacing.hairline)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 420)
            .padding(.top, AXSpacing.xxSmall)

            Spacer()
            Label("No cloud. No token streaming. Local decisions.", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(AXSpacing.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

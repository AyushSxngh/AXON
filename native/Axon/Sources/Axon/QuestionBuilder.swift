import SwiftUI

struct QuestionBuilderError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct QuestionBuilder: View {
    let onCreate: (String, JSONValue) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var questionID = ""
    @State private var instructions = ""
    @State private var kind = "noul"
    @State private var options = ""
    @State private var errorMessage = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "text.badge.plus").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("New question").font(.title2.weight(.semibold))
                    Text("Choose what Axon should decide about each message.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding([.horizontal, .top], 24).padding(.bottom, 8)
            Form {
                Section("Question") {
                    TextField("ID", text: $questionID, prompt: Text("refund_requested"))
                        .help("A short name made of letters, numbers, and underscores")
                    TextField("Instruction", text: $instructions, prompt: Text("Does the message explicitly request a refund?"), axis: .vertical)
                        .lineLimit(2...4)
                    Picker("Answer type", selection: $kind) {
                        Text("Yes or No").tag("noul")
                        Text("Choose one").tag("choice")
                        Text("Ordered score").tag("score")
                    }
                }
                if kind != "noul" {
                    Section(kind == "choice" ? "Choices" : "Score levels") {
                        TextField("One per line", text: $options, axis: .vertical)
                            .lineLimit(4...8)
                            .font(.system(.body, design: .monospaced))
                        Text(kind == "choice"
                             ? "One choice per line: billing | invoices and refunds. Add at least two."
                             : "One level per line, from lowest to highest: calm, concerned, angry. Add at least two.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        Label("Axon will return a Yes probability and the more likely outcome.", systemImage: "checkmark.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.formStyle(.grouped)
            if !errorMessage.isEmpty {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.red).padding(.horizontal, 24)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Add Question") { addQuestion() }
                    .buttonStyle(.borderedProminent)
                    .disabled(questionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(20)
        }
        .frame(width: 540, height: kind == "noul" ? 390 : 510)
    }

    private func addQuestion() {
        do {
            let id = questionID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard id.range(of: "^[A-Za-z][A-Za-z0-9_]*$", options: .regularExpression) != nil else {
                throw QuestionBuilderError("Use a letter first, then letters, numbers, or underscores for the ID.")
            }
            let prompt = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { throw QuestionBuilderError("Write a question instruction.") }
            var fields: [String: JSONValue] = ["type": .string(kind), "instructions": .string(prompt)]
            let lines = options.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if kind == "choice" {
                var criteria: [String: JSONValue] = [:]
                for line in lines {
                    let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                    let key = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { throw QuestionBuilderError("Every choice needs a name.") }
                    guard criteria[key] == nil else { throw QuestionBuilderError("Each choice name must be unique.") }
                    let detail = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    criteria[key] = detail.isEmpty ? .null : .string(detail)
                }
                guard criteria.count >= 2 else { throw QuestionBuilderError("Add at least two choices.") }
                fields["criteria"] = .object(criteria)
            } else if kind == "score" {
                guard lines.count >= 2 else { throw QuestionBuilderError("Add at least two ordered levels.") }
                fields["criteria"] = .array(lines.map { .string($0) })
            }
            try onCreate(id, .object(fields))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

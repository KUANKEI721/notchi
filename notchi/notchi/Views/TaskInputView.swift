import SwiftUI

struct TaskInputView: View {
    @State private var inputText = ""
    @State private var isProcessing = false
    let onTasksCreated: ([TaskItem]) -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("Dump tasks here...", text: $inputText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(TerminalColors.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(TerminalColors.subtleBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onSubmit {
                    submitTasks()
                }

            if isProcessing {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white.opacity(0.5))
            } else {
                Button(action: submitTasks) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(inputText.isEmpty ? TerminalColors.dimmedText : TerminalColors.claudeOrange)
                }
                .buttonStyle(.plain)
                .disabled(inputText.isEmpty)
            }
        }
        .padding(.horizontal, 4)
    }

    private func submitTasks() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        isProcessing = true
        let captured = text
        inputText = ""

        Task {
            let tasks = await TaskAIService.shared.parseTasks(from: captured)
            isProcessing = false
            onTasksCreated(tasks)
        }
    }
}

import SwiftUI

enum PanelTab: String, CaseIterable {
    case activity, tasks, focus

    var displayName: String {
        switch self {
        case .activity: return "Activity"
        case .tasks: return "Tasks"
        case .focus: return "Focus"
        }
    }

    var sfSymbol: String {
        switch self {
        case .activity: return "waveform"
        case .tasks: return "checklist"
        case .focus: return "timer"
        }
    }
}

enum ActivityItem: Identifiable {
    case tool(SessionEvent)
    case assistant(AssistantMessage)

    var id: String {
        switch self {
        case .tool(let event): return "tool-\(event.id.uuidString)"
        case .assistant(let msg): return "assistant-\(msg.id)"
        }
    }

    var timestamp: Date {
        switch self {
        case .tool(let event): return event.timestamp
        case .assistant(let msg): return msg.timestamp
        }
    }
}

struct ExpandedPanelView: View {
    let sessionStore: SessionStore
    let usageService: ClaudeUsageService
    @Binding var showingSettings: Bool
    @Binding var showingSessionActivity: Bool
    @Binding var isActivityCollapsed: Bool
    @Binding var selectedTab: PanelTab

    private var effectiveSession: SessionData? {
        sessionStore.effectiveSession
    }

    private var state: NotchiState {
        effectiveSession?.state ?? .idle
    }

    private var showIndicator: Bool {
        state.task == .working || state.task == .compacting || state.task == .waiting
    }

    private var hasActivity: Bool {
        guard let session = effectiveSession else { return false }
        return !session.recentEvents.isEmpty ||
               !session.recentAssistantMessages.isEmpty ||
               session.isProcessing ||
               showIndicator ||
               session.lastUserPrompt != nil
    }

    private var unifiedActivityItems: [ActivityItem] {
        guard let session = effectiveSession else { return [] }
        let toolItems = session.recentEvents.map { ActivityItem.tool($0) }
        let messageItems = session.recentAssistantMessages.map { ActivityItem.assistant($0) }
        return (toolItems + messageItems).sorted { $0.timestamp < $1.timestamp }
    }

    private var shouldShowSessionPicker: Bool {
        sessionStore.activeSessionCount >= 2 && !showingSessionActivity
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if !showingSettings {
                    VStack(spacing: 0) {
                        // Tab bar
                        if !isActivityCollapsed {
                            tabBar
                                .padding(.top, geometry.size.height * 0.3)
                        } else {
                            tabBar
                                .padding(.top, 8)
                        }

                        // Tab content
                        switch selectedTab {
                        case .activity:
                            if shouldShowSessionPicker {
                                sessionPickerContentInner(geometry: geometry)
                                    .transition(.move(edge: .leading).combined(with: .opacity))
                            } else {
                                activityContentInner(geometry: geometry)
                                    .transition(.move(edge: .leading).combined(with: .opacity))
                            }
                        case .tasks:
                            taskContent(geometry: geometry)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        case .focus:
                            focusContent(geometry: geometry)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                }

                PanelSettingsView()
                    .frame(width: geometry.size.width)
                    .offset(x: showingSettings ? 0 : geometry.size.width)
                    .opacity(showingSettings ? 1 : 0)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: showingSettings)
        .animation(.easeInOut(duration: 0.25), value: shouldShowSessionPicker)
        .animation(.easeInOut(duration: 0.2), value: selectedTab)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PanelTab.allCases, id: \.self) { tab in
                tabButton(tab)
            }
        }
        .padding(.horizontal, 12)
    }

    private func tabButton(_ tab: PanelTab) -> some View {
        Button(action: { selectedTab = tab }) {
            HStack(spacing: 4) {
                Image(systemName: tab.sfSymbol)
                    .font(.system(size: 10, weight: .medium))
                Text(tab.displayName)
                    .font(.system(size: 11, weight: .medium))
                if tab == .tasks {
                    let count = TaskStore.shared.pendingCount
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(TerminalColors.claudeOrange)
                            .clipShape(Capsule())
                    }
                }
                if tab == .focus && PomodoroTimer.shared.phase != .idle {
                    Text(PomodoroTimer.shared.compactTime)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(TerminalColors.green)
                        .clipShape(Capsule())
                }
            }
            .foregroundColor(selectedTab == tab ? TerminalColors.primaryText : TerminalColors.dimmedText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selectedTab == tab ? TerminalColors.subtleBackground : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sessionPickerContentInner(geometry: GeometryProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isActivityCollapsed {
                Divider().background(Color.white.opacity(0.08))

                SessionListView(
                    sessions: sessionStore.sortedSessions,
                    selectedSessionId: sessionStore.selectedSessionId,
                    onSelectSession: { sessionId in
                        sessionStore.selectSession(sessionId)
                        showingSessionActivity = true
                    },
                    onDeleteSession: { sessionId in
                        sessionStore.dismissSession(sessionId)
                    }
                )
            }

            Spacer()

            UsageBarView(
                usage: usageService.currentUsage,
                isLoading: usageService.isLoading,
                error: usageService.error,
                onConnect: { ClaudeUsageService.shared.connectAndStartPolling() },
                onRetry: { ClaudeUsageService.shared.retryNow() }
            )
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func activityContentInner(geometry: GeometryProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasActivity {
                Divider().background(Color.white.opacity(0.08))
                activitySection
            } else if !isActivityCollapsed {
                Spacer()
                emptyState
            }

            if !isActivityCollapsed {
                Spacer()
            }

            if showIndicator && !isActivityCollapsed {
                WorkingIndicatorView(state: state)
            }

            UsageBarView(
                usage: usageService.currentUsage,
                isLoading: usageService.isLoading,
                error: usageService.error,
                compact: isActivityCollapsed,
                onConnect: { ClaudeUsageService.shared.connectAndStartPolling() },
                onRetry: { ClaudeUsageService.shared.retryNow() }
            )
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func taskContent(geometry: GeometryProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().background(Color.white.opacity(0.08))

            TaskPanelView()
                .padding(.horizontal, 12)

            Spacer(minLength: 0)
        }
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func focusContent(geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            Divider().background(Color.white.opacity(0.08))

            PomodoroView()
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.bottom, 5)
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isActivityCollapsed {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        if let session = effectiveSession {
                            Text("\(session.projectName) #\(session.sessionNumber)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(TerminalColors.secondaryText)
                        }

                        Spacer()

                        if let mode = effectiveSession?.currentModeDisplay {
                            ModeBadgeView(mode: mode)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                if let prompt = effectiveSession?.lastUserPrompt {
                                    UserPromptBubbleView(text: prompt)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                        .padding(.bottom, 8)
                                }

                                ForEach(unifiedActivityItems) { item in
                                    switch item {
                                    case .tool(let event):
                                        ActivityRowView(event: event)
                                            .id(item.id)
                                    case .assistant(let message):
                                        AssistantTextRowView(message: message)
                                            .id(item.id)
                                    }
                                }

                                let questions = effectiveSession?.pendingQuestions ?? []
                                if !questions.isEmpty {
                                    QuestionPromptView(questions: questions)
                                        .id("question-prompt")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 200)
                        .onAppear {
                            if let lastItem = unifiedActivityItems.last {
                                proxy.scrollTo(lastItem.id, anchor: .bottom)
                            }
                        }
                        .onChange(of: unifiedActivityItems.last?.id) { _, newId in
                            if let id = newId {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    proxy.scrollTo(id, anchor: .bottom)
                                }
                            }
                        }
                        .onChange(of: effectiveSession?.pendingQuestions.isEmpty) { _, isEmpty in
                            if isEmpty == false {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    proxy.scrollTo("question-prompt", anchor: .bottom)
                                }
                            }
                        }
                    }

                }
                .transition(.opacity)
            }
        }
    }

    private var emptyState: some View {
        let hooksInstalled = HookInstaller.isInstalled()
        let title = hooksInstalled ? "Waiting for activity" : "Hooks not installed"
        let subtitle = hooksInstalled
            ? "Send a message in Claude Code to start tracking"
            : "Open settings to set up Claude Code integration"

        return VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(TerminalColors.secondaryText)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(TerminalColors.dimmedText)
        }
        .frame(maxWidth: .infinity)
    }
}

struct PanelHeaderButton: View {
    let sfSymbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: sfSymbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white.opacity(0.7))
                .frame(width: 32, height: 32)
                .background(isHovered ? TerminalColors.hoverBackground : TerminalColors.subtleBackground)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct ModeBadgeView: View {
    let mode: String

    var color: Color {
        switch mode {
        case "Plan Mode": TerminalColors.planMode
        case "Accept Edits": TerminalColors.acceptEdits
        default: TerminalColors.secondaryText
        }
    }

    var body: some View {
        Text(mode)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(color)
    }
}

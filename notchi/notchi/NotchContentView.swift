import SwiftUI

enum NotchConstants {
    static let expandedPanelSize = CGSize(width: 450, height: 450)
    static let expandedPanelHorizontalPadding: CGFloat = 19 * 2
}

extension Notification.Name {
    static let notchiShouldCollapse = Notification.Name("notchiShouldCollapse")
}

private let cornerRadiusInsets = (
    opened: (top: CGFloat(19), bottom: CGFloat(24)),
    closed: (top: CGFloat(6), bottom: CGFloat(14))
)

struct NotchContentView: View {
    var stateMachine: NotchiStateMachine = .shared
    var panelManager: NotchPanelManager = .shared
    var usageService: ClaudeUsageService = .shared
    @State private var showingPanelSettings = false
    @State private var showingSessionActivity = false
    @State private var isMuted = AppSettings.isMuted
    @State private var isActivityCollapsed = false
    @State private var hoveredSessionId: String?
    @State private var selectedTab: PanelTab = .activity

    private var sessionStore: SessionStore {
        stateMachine.sessionStore
    }

    private var notchSize: CGSize { panelManager.notchSize }
    private var isExpanded: Bool { panelManager.isExpanded }

    private var panelAnimation: Animation {
        isExpanded
            ? .spring(response: 0.42, dampingFraction: 0.8)
            : .spring(response: 0.45, dampingFraction: 1.0)
    }

    private var sideWidth: CGFloat {
        max(0, notchSize.height - 12) + 24
    }

    private var topCornerRadius: CGFloat {
        isExpanded ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.top
    }

    private var bottomCornerRadius: CGFloat {
        isExpanded ? cornerRadiusInsets.opened.bottom : cornerRadiusInsets.closed.bottom
    }

    private var grassHeight: CGFloat {
        let expandedPanelHeight = NotchConstants.expandedPanelSize.height - notchSize.height - 24
        return expandedPanelHeight * 0.3 + notchSize.height
    }

    private var shouldShowBackButton: Bool {
        showingPanelSettings ||
        (sessionStore.activeSessionCount >= 2 && showingSessionActivity)
    }

    private var expandedPanelHeight: CGFloat {
        let fullHeight = NotchConstants.expandedPanelSize.height - notchSize.height - 24
        let collapsedHeight: CGFloat = 155
        return isActivityCollapsed ? collapsedHeight : fullHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            notchLayout
        }
        .padding(.horizontal, isExpanded ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.bottom)
        .padding(.bottom, isExpanded ? 12 : 0)
        .background {
            ZStack(alignment: .top) {
                Color.black
                GrassIslandView(sessions: sessionStore.sortedSessions, selectedSessionId: sessionStore.selectedSessionId, hoveredSessionId: hoveredSessionId)
                    .frame(height: grassHeight, alignment: .bottom)
                    .opacity(isExpanded && !showingPanelSettings ? 1 : 0)
            }
        }
        .overlay(alignment: .top) {
            if isExpanded && !showingPanelSettings {
                GrassTapOverlay(
                    sessions: sessionStore.sortedSessions,
                    selectedSessionId: sessionStore.selectedSessionId,
                    hoveredSessionId: $hoveredSessionId,
                    onSelectSession: { sessionId in
                        guard sessionStore.activeSessionCount >= 2 else { return }
                        sessionStore.selectSession(sessionId)
                        showingSessionActivity = true
                    }
                )
                .frame(height: grassHeight, alignment: .bottom)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isExpanded && !showingPanelSettings {
                Button(action: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        isActivityCollapsed.toggle()
                    }
                }) {
                    Image(systemName: isActivityCollapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                        .padding(8)
                }
                .buttonStyle(.plain)
                .offset(y: grassHeight - 30)
                .padding(.trailing, 30)
            }
        }
        .clipShape(NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: bottomCornerRadius
        ))
        .shadow(
            color: isExpanded ? .black.opacity(0.7) : .clear,
            radius: 6
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(panelAnimation, value: isExpanded)
        .onReceive(NotificationCenter.default.publisher(for: .notchiShouldCollapse)) { _ in
            panelManager.collapse()
        }
        .onChange(of: isExpanded) { _, expanded in
            if !expanded {
                showingPanelSettings = false
                showingSessionActivity = false
                hoveredSessionId = nil
                selectedTab = .activity
            }
        }
        .onChange(of: sessionStore.activeSessionCount) { _, count in
            if count < 2 {
                showingSessionActivity = false
            }
        }
    }

    @ViewBuilder
    private var notchLayout: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow
                    .frame(height: notchSize.height)

                if isExpanded {
                    ExpandedPanelView(
                        sessionStore: sessionStore,
                        usageService: usageService,
                        showingSettings: $showingPanelSettings,
                        showingSessionActivity: $showingSessionActivity,
                        isActivityCollapsed: $isActivityCollapsed,
                        selectedTab: $selectedTab
                    )
                    .frame(
                        width: NotchConstants.expandedPanelSize.width - 48,
                        height: expandedPanelHeight
                    )
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.8, anchor: .top)
                                .combined(with: .opacity)
                                .animation(.smooth(duration: 0.35)),
                            removal: .opacity.animation(.easeOut(duration: 0.15))
                        )
                    )
                }
            }

            if isExpanded {
                HStack {
                    if shouldShowBackButton {
                        backButton
                            .padding(.leading, 15)
                    } else {
                        HStack(spacing: 8) {
                            PanelHeaderButton(
                                sfSymbol: panelManager.isPinned ? "pin.fill" : "pin",
                                action: { panelManager.togglePin() }
                            )
                            PanelHeaderButton(
                                sfSymbol: isMuted ? "bell.slash" : "bell",
                                action: toggleMute
                            )
                        }
                        .padding(.leading, 12)
                    }
                    Spacer()
                    headerButtons
                }
                .padding(.top, 4)
                .padding(.horizontal, 8)
                .frame(width: NotchConstants.expandedPanelSize.width - 48)
            }
        }
    }

    private var headerButtons: some View {
        HStack(spacing: 8) {
            PanelHeaderButton(sfSymbol: "gearshape", action: { showingPanelSettings = true })
            PanelHeaderButton(sfSymbol: "xmark", action: { panelManager.collapse() })
        }
        .padding(.trailing, 8)
    }

    private var backButton: some View {
        Button(action: goBack) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                Text("Back")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(.white.opacity(0.7))
        }
        .buttonStyle(.plain)
    }

    private func goBack() {
        if showingPanelSettings {
            showingPanelSettings = false
        } else if showingSessionActivity {
            showingSessionActivity = false
            sessionStore.selectSession(nil)
        }
    }

    @ViewBuilder
    private var headerRow: some View {
        HStack(spacing: 0) {
            // LEFT side of notch: Pomodoro timer + task count
            headerLeftInfo
                .frame(width: sideWidth)
                .offset(x: -15, y: -2)
                .opacity(isExpanded ? 0 : 1)
                .animation(.none, value: isExpanded)

            Color.clear
                .frame(width: notchSize.width - cornerRadiusInsets.closed.top)

            // RIGHT side of notch: sprite
            headerSprites
                .offset(x: 15, y: -2)
                .frame(width: sideWidth)
                .opacity(isExpanded ? 0 : 1)
                .animation(.none, value: isExpanded)
        }
    }

    @ViewBuilder
    private var headerLeftInfo: some View {
        let pomodoro = PomodoroTimer.shared
        let store = TaskStore.shared

        HStack(spacing: 4) {
            if pomodoro.phase != .idle {
                // Pomodoro countdown — highest priority display
                HStack(spacing: 3) {
                    Circle()
                        .fill(pomodoro.phase == .focus ? TerminalColors.claudeOrange : TerminalColors.green)
                        .frame(width: 5, height: 5)

                    Text(pomodoro.formattedTime)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(pomodoro.phase == .focus ? TerminalColors.claudeOrange : TerminalColors.green)
                }
            } else if store.todayAllDone {
                // All today tasks done — gentle positive feedback
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(TerminalColors.green.opacity(0.7))
            } else if store.hasOverdue {
                // Overdue tasks — red pulsing dot (distinct from must-today)
                Circle()
                    .fill(TerminalColors.red.opacity(0.8))
                    .frame(width: 6, height: 6)
            } else if store.hasMustToday {
                // Has must-do today — warm orange dot
                Circle()
                    .fill(TerminalColors.claudeOrange.opacity(0.7))
                    .frame(width: 5, height: 5)
            }
            // wantToday / thisWeek / later only → show nothing (no pressure)
        }
    }

    @ViewBuilder
    private var headerSprites: some View {
        let topSession = sessionStore.sortedSessions.first
        let alertShowing = NotchiAlertService.shared.isShowing
        SessionSpriteView(
            state: topSession?.state ?? .idle,
            isSelected: true
        )
        .opacity(alertShowing ? 0 : 1)
        .animation(.easeInOut(duration: 0.25), value: alertShowing)
    }

    private func openSettings() {
        showingPanelSettings = true
    }

    private func toggleMute() {
        AppSettings.toggleMute()
        isMuted = AppSettings.isMuted
    }
}

#Preview {
    NotchContentView()
        .frame(width: 400, height: 200)
}

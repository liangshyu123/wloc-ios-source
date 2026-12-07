import SwiftUI

@main
struct RoamControlApp: App {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var appModel = AppModel.shared
    @StateObject private var license = LicenseGate.shared
    @State private var showRevokeNotice = false

    var body: some Scene {
        WindowGroup {
            Group {
                if license.isVerified {
                    mainContent
                        // 常驻顶部倒计时（激活后一直显示）
                        .overlay(alignment: .top) {
                            TopCountdownBar(gate: license)
                        }
                } else {
                    LicenseView(gate: license)
                        .transition(.opacity)
                }
            }
            // 第一层：终止原因 + 联系方式（可关闭）
            .overlay {
                if let reason = license.revokeReason, showRevokeNotice {
                    RevokeNoticeView(
                        reason: reason,
                        serverMessage: license.revokeMessage
                    ) {
                        withAnimation(.easeOut(duration: 0.2)) { showRevokeNotice = false }
                    }
                    .transition(.opacity)
                    .zIndex(100)
                }
            }
            .onChange(of: license.revokeReason?.rawValue) { _ in
                if license.revokeReason != nil { showRevokeNotice = true }
            }
            // 后台解绑 / 封禁 / 删卡 / 踢下线：立刻停掉定位会话，避免“卡片锁了但模拟还在跑”
            .onChange(of: license.isVerified) { _, verified in
                if !verified { appModel.stopLocationSession() }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: license.isVerified)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        Group {
            if appModel.hasCompletedOnboarding || shouldBypassOnboarding {
                HomeView(
                    showDeviceSetupInitially: appModel.shouldPresentDeviceSetup
                        || shouldShowDeviceSetupInitially,
                    showSettingsInitially: shouldShowSettingsInitially
                )
                .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .environment(appModel)
        .preferredColorScheme(preferredColorScheme)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.25),
            value: appModel.hasCompletedOnboarding
        )
        .onOpenURL { url in
            appModel.handleOpenURL(url)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appModel.appBecameActive()
            license.loadUIConfig()
            license.refreshExpiry()
        }
    }

    private var preferredColorScheme: ColorScheme? {
        switch appModel.appearance {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var shouldBypassOnboarding: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("--skip-onboarding")
            || shouldShowDeviceSetupInitially
            || shouldShowSettingsInitially
#else
        false
#endif
    }

    private var shouldShowDeviceSetupInitially: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("--show-device-setup")
#else
        false
#endif
    }

    private var shouldShowSettingsInitially: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("--show-settings")
#else
        false
#endif
    }
}

// MARK: - 顶部常驻倒计时条

struct TopCountdownBar: View {
    @ObservedObject var gate: LicenseGate

    var body: some View {
        // TimelineView 每秒自动重绘，不依赖 Combine
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            bar(now: context.date)
        }
        .ignoresSafeArea(edges: .top)
    }

    private func bar(now: Date) -> some View {
        let left = gate.expiresAt - now.timeIntervalSince1970
        let isPermanent = left > 3650 * 86400.0
        let expired = left <= 0
        let urgent = !expired && left < 86400

        let label: String = {
            if expired { return "已到期" }
            if isPermanent { return "永久有效" }
            let total = Int(max(0, left))
            let d = total / 86400
            let h = (total % 86400) / 3600
            let m = (total % 3600) / 60
            let s = total % 60
            if d > 0 {
                return "\(d)天 \(h)时 \(m)分 \(s)秒"
            } else if h > 0 {
                return "\(h)时 \(m)分 \(s)秒"
            } else {
                return "\(m)分 \(s)秒"
            }
        }()

        let bg: Color = expired
            ? Color(red: 0.55, green: 0.15, blue: 0.12)
            : (urgent ? Color(red: 0.85, green: 0.28, blue: 0.24)
                      : Color(red: 0.13, green: 0.42, blue: 0.85))

        return HStack(spacing: 6) {
            Image(systemName: expired ? "exclamationmark.triangle.fill" : "clock.fill")
                .font(.system(size: 11, weight: .semibold))
            Text(expired ? "授权已到期" : "剩余 \(label)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
            if !isPermanent && !expired {
                Spacer(minLength: 0)
                Text("到期 \(formattedDate(gate.expiresAt))")
                    .font(.system(size: 11))
                    .opacity(0.85)
                    .monospacedDigit()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(bg)
        .animation(.easeInOut(duration: 0.2), value: urgent)
        .animation(.easeInOut(duration: 0.2), value: expired)
    }

    private func formattedDate(_ ts: TimeInterval) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: Date(timeIntervalSince1970: ts))
    }
}

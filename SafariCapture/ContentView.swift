import SwiftUI
import SafariServices
import AppKit
import Combine

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var extensionState: ExtensionState = .checking
    @State private var isOpeningSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            statusCard
            stepsCard
            footer
        }
        .padding(28)
        .frame(width: 560)
        .background(
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color(nsColor: .windowBackgroundColor).opacity(0.92)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .onAppear { refreshState() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { refreshState() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshState()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)

            VStack(alignment: .leading, spacing: 5) {
                Text("Safari 长截图")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text("点击 Safari 工具栏按钮，一键截取完整网页并复制到剪贴板。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(statusTitle)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                if case .checking = extensionState {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        refreshState()
                    } label: {
                        Label("刷新状态", systemImage: "arrow.clockwise")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("刷新扩展状态")
                }
            }

            Text(statusDetail)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button {
                    openExtensionSettings()
                } label: {
                    Label(isOpeningSettings ? "正在打开…" : settingsButtonTitle, systemImage: "gearshape")
                        .frame(minWidth: 150)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isOpeningSettings || extensionBundleIdentifier == nil)

                if case .enabled = extensionState {
                    Label("已就绪，回到网页点击工具栏图标即可截图", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.green)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        )
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("使用方法")
                .font(.system(size: 14, weight: .semibold))

            VStack(alignment: .leading, spacing: 11) {
                stepRow(number: 1, icon: "puzzlepiece.extension", title: "启用扩展", detail: "点击上方按钮打开 Safari 扩展设置，勾选「Safari 长截图」，并允许其访问所有网站。")
                stepRow(number: 2, icon: "pin", title: "固定工具栏图标", detail: "在 Safari 的「显示 > 自定义工具栏」中把扩展图标拖到工具栏（可选）。")
                stepRow(number: 3, icon: "camera.viewfinder", title: "一键截取整页", detail: "打开要截图的网页，点击工具栏上的图标，长图会自动复制到剪贴板。")
            }

            Divider()

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
                Text("所有截图均在本地生成和处理，不会上传到任何服务器。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        )
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            Text("如果是从 Xcode 直接运行本应用（本地签名），Safari 默认会忽略未签名的扩展：请先在 Safari 的「设置 > 高级」中勾选「显示网页开发者功能」，再到「设置 > 开发者」中勾选「允许未签名的扩展」（退出 Safari 后该选项会重置）。也可以在 Xcode 的 Signing & Capabilities 中为两个 Target 选择你的开发者 Team，这样无需允许未签名扩展。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stepRow(number: Int, icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 24, height: 24)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(number). \(title)")
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - State

    private enum ExtensionState {
        case checking
        case missing
        case enabled
        case disabled
        case notRegistered
        case failed(String)
    }

    private var statusColor: Color {
        switch extensionState {
        case .checking: return .orange
        case .missing: return .red
        case .enabled: return .green
        case .disabled: return .orange
        case .notRegistered: return .orange
        case .failed: return .red
        }
    }

    private var statusTitle: String {
        switch extensionState {
        case .checking: return "正在检查扩展状态…"
        case .missing: return "未找到扩展组件"
        case .enabled: return "Safari 扩展已启用"
        case .disabled: return "Safari 扩展尚未启用"
        case .notRegistered: return "Safari 尚未发现这个扩展"
        case .failed: return "无法获取扩展状态"
        }
    }

    private var statusDetail: String {
        switch extensionState {
        case .checking:
            return "正在向 Safari 查询「Safari 长截图」的启用状态。"
        case .missing:
            return "应用包内没有找到 Safari 扩展（.appex）。请通过 Xcode 重新构建并完整运行应用。"
        case .enabled:
            return "扩展已正常工作。打开任意网页，点击工具栏上的扩展图标即可截取整页。"
        case .disabled:
            return "请在 Safari 扩展设置中勾选「Safari 长截图」。如果列表中没有显示该扩展，请先打开一次 Safari 再回来刷新。"
        case .notRegistered:
            return "Safari 返回了 SFErrorDomain error 1（未找到扩展）。使用本地签名（Sign to Run Locally）时，请先在 Safari 的「设置 > 高级」中勾选「显示网页开发者功能」，再到「设置 > 开发者」中勾选「允许未签名的扩展」，然后回到这里点击「刷新状态」。如果列表里仍然没有，请退出 Safari 后重新打开再试。"
        case .failed(let message):
            return "Safari 返回了错误：\(message)"
        }
    }

    private var settingsButtonTitle: String {
        switch extensionState {
        case .enabled: return "打开 Safari 扩展设置"
        case .disabled, .notRegistered: return "打开 Safari 设置"
        case .missing, .failed: return "打开 Safari 扩展设置"
        case .checking: return "打开 Safari 扩展设置"
        }
    }

    private var extensionBundleIdentifier: String? {
        guard let pluginsURL = Bundle.main.builtInPlugInsURL,
              let contents = try? FileManager.default.contentsOfDirectory(
                at: pluginsURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return nil
        }

        for url in contents where url.pathExtension == "appex" {
            if let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty {
                return id
            }
        }
        return nil
    }

    private func refreshState() {
        guard let identifier = extensionBundleIdentifier else {
            extensionState = .missing
            return
        }

        if case .checking = extensionState {
            // keep showing the spinner
        } else {
            extensionState = .checking
        }

        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: identifier) { state, error in
            Task { @MainActor in
                if let state {
                    extensionState = state.isEnabled ? .enabled : .disabled
                } else if let error {
                    extensionState = Self.mapError(error)
                } else {
                    extensionState = .disabled
                }
            }
        }
    }

    private static func mapError(_ error: Error) -> ExtensionState {
        let nsError = error as NSError
        // SFErrorDomain code 1 == SFErrorNoExtensionFound: Safari has not accepted
        // or discovered the embedded web extension yet.
        if nsError.domain == "SFErrorDomain" && nsError.code == 1 {
            return .notRegistered
        }
        if nsError.domain == "SFErrorDomain" {
            return .notRegistered
        }
        return .failed(error.localizedDescription)
    }

    private func openExtensionSettings() {
        guard let identifier = extensionBundleIdentifier else {
            extensionState = .missing
            return
        }

        isOpeningSettings = true
        SFSafariApplication.showPreferencesForExtension(withIdentifier: identifier) { error in
            Task { @MainActor in
                isOpeningSettings = false
                if let error {
                    // When Safari doesn't recognize the extension yet, it can't
                    // deep-link into Safari settings. Bring Safari to the front so
                    // the user can follow the onboarding steps manually.
                    let mapped = Self.mapError(error)
                    extensionState = mapped
                    if case .notRegistered = mapped {
                        openSafari()
                    }
                }
            }
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            refreshState()
        }
    }

    private func openSafari() {
        guard let safariURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") else {
            return
        }
        NSWorkspace.shared.openApplication(at: safariURL, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }
}

#Preview {
    ContentView()
}

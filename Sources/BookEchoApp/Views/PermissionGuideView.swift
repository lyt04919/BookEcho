import SwiftUI

/// 1:1 还原 Electron 版 `PermissionGuide.tsx`（图二视觉样式）
struct PermissionGuideView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "exclamationmark.shield")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.orange)
                .frame(width: 64, height: 64)
                .background(Color.orange.opacity(0.12), in: Circle())
                .padding(.bottom, 16)

            Text("需要 Apple Books 数据读取权限")
                .font(BookEchoTheme.quoteFont(size: 24))
                .fontWeight(.bold)
                .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                .padding(.bottom, 8)

            subtitleText
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 512)
                .padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 11) {
                stepRow(num: "1", text: step1Text)
                stepRow(num: "2", text: step2Text)
                stepRow(num: "3", text: step3Text)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 512, alignment: .leading)
            .background(
                scheme == .dark ? BookEchoTheme.cardBg(scheme).opacity(0.75) : Color.white.opacity(0.85),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(BookEchoTheme.border(scheme), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.2 : 0.04), radius: 4, y: 2)
            .padding(.bottom, 24)

            HStack(spacing: 12) {
                Button {
                    appState.openSystemPrivacySettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 14))
                        Text("打开系统隐私设置")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                    .shadow(color: Color.black.opacity(0.08), radius: 2, y: 1)
                }
                .buttonStyle(.plain)

                secondaryButton(title: "重新检测系统权限", icon: "arrow.clockwise") {
                    appState.loadInitialData()
                }

                secondaryButton(title: "手动选择 iBooks 目录或备份", icon: "folder") {
                    appState.selectCustomDataDir()
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func secondaryButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
            }
            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                scheme == .dark ? BookEchoTheme.cardBg(scheme) : Color.white,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(BookEchoTheme.border(scheme), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func stepRow(num: String, text: AttributedString) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(BookEchoTheme.accent(scheme))
                .frame(width: 20, height: 20)
                .background(BookEchoTheme.accent(scheme).opacity(0.15), in: Circle())
                .padding(.top, 1)

            Text(text)
                .font(.system(size: 13))
                .lineSpacing(3.5)
                .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var codeBg: Color {
        scheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.055)
    }

    private var subtitleText: Text {
        var str = AttributedString("macOS 对 Apple Books 容器（~/Library/Containers/com.apple.iBooksX）进行了系统沙盒隔离；由于系统安全机制，“完全磁盘访问权限”列表不会自动弹出或自动添加新软件，需要按以下三步手动授权：")
        if let r1 = str.range(of: "~/Library/Containers/com.apple.iBooksX") {
            str[r1].font = .system(size: 12, design: .monospaced)
            str[r1].backgroundColor = codeBg
        }
        if let r2 = str.range(of: "“完全磁盘访问权限”列表不会自动弹出或自动添加新软件") {
            str[r2].font = .system(size: 13.5, weight: .semibold)
        }
        return Text(str)
    }

    private var step1Text: AttributedString {
        var str = AttributedString("确认已将 BookEcho.app 放入 应用程序（/Applications） 文件夹。")
        if let r1 = str.range(of: "BookEcho.app") {
            str[r1].font = .system(size: 12, design: .monospaced)
            str[r1].backgroundColor = codeBg
        }
        if let r2 = str.range(of: "应用程序（/Applications）") {
            str[r2].font = .system(size: 13, weight: .semibold)
        }
        return str
    }

    private var step2Text: AttributedString {
        var str = AttributedString("点击下方「打开系统隐私设置」，在列表左下角点击 + 按钮，手动选中 应用程序 → BookEcho.app 并开启开关。")
        if let r1 = str.range(of: "左下角点击 + 按钮") {
            str[r1].font = .system(size: 13, weight: .semibold)
        }
        if let rPlus = str.range(of: " + ") {
            str[rPlus].font = .system(size: 12, weight: .semibold, design: .monospaced)
            str[rPlus].backgroundColor = codeBg
        }
        if let r2 = str.range(of: "应用程序 → BookEcho.app") {
            str[r2].font = .system(size: 12, design: .monospaced)
            str[r2].backgroundColor = codeBg
        }
        return str
    }

    private var step3Text: AttributedString {
        var str = AttributedString("开启后完全退出并重新打开 BookEcho 即可自动同步；若暂不授予全局权限，也可点击「手动选择 iBooks 目录或备份」。")
        if let r1 = str.range(of: "完全退出并重新打开 BookEcho") {
            str[r1].font = .system(size: 13, weight: .semibold)
        }
        return str
    }
}

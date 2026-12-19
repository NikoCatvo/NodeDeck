import SwiftUI

// MARK: - 色板

enum NDColor {
    static let accent = Color(red: 0.36, green: 0.55, blue: 1.00)
    static let cyan = Color(red: 0.20, green: 0.78, blue: 0.92)
    static let violet = Color(red: 0.62, green: 0.42, blue: 1.00)
    static let pink = Color(red: 1.00, green: 0.42, blue: 0.62)
    static let green = Color(red: 0.18, green: 0.80, blue: 0.55)
    static let orange = Color(red: 1.00, green: 0.66, blue: 0.22)
    static let red = Color(red: 1.00, green: 0.33, blue: 0.38)
    static let gray = Color(red: 0.55, green: 0.60, blue: 0.68)
}

extension SvcStatus {
    var color: Color {
        switch self {
        case .running: return NDColor.green
        case .stopped: return NDColor.gray
        case .error: return NDColor.red
        case .degraded: return NDColor.orange
        case .unknown: return NDColor.violet
        }
    }

    var label: String {
        switch self {
        case .running: return "运行中"
        case .stopped: return "已停止"
        case .error: return "异常"
        case .degraded: return "降级"
        case .unknown: return "未知"
        }
    }

    var shortLabel: String {
        switch self {
        case .running: return "运行"
        case .stopped: return "停止"
        case .error: return "异常"
        case .degraded: return "降级"
        case .unknown: return "未知"
        }
    }

    var icon: String {
        switch self {
        case .running: return "checkmark.circle.fill"
        case .stopped: return "stop.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .degraded: return "exclamationmark.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
}

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - 格式化

enum Fmt {
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }

    static func ago(_ date: Date?) -> String {
        guard let date else { return "尚未同步" }
        let seconds = max(0, Int(Date().timeIntervalSince(date)))
        if seconds < 3 { return "刚刚" }
        if seconds < 60 { return "\(seconds) 秒前" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前" }
        return "\(seconds / 3600) 小时前"
    }

    static func uptime(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "—" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分" }
        return "\(minutes) 分钟"
    }

    static func mb(_ value: Double?) -> String {
        guard let value else { return "—" }
        if value >= 1024 { return String(format: "%.2f GB", value / 1024) }
        if value >= 100 { return String(format: "%.0f MB", value) }
        return String(format: "%.1f MB", value)
    }

    static func gb(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f GB", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f%%", value)
    }

    static func oneDecimal(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f", value)
    }

    static func load(_ load: [Double]) -> String {
        guard !load.isEmpty else { return "—" }
        return load.prefix(3).map { String(format: "%.2f", $0) }.joined(separator: "  ")
    }

    /// "docker:zipline" -> "Docker"; "systemd:nginx.service" -> "Systemd"; "pm2:qqbot" -> "PM2"
    static func kindLabel(_ kind: String) -> String {
        switch kind.lowercased() {
        case "docker": return "Docker"
        case "pm2": return "PM2"
        case "systemd": return "Systemd"
        default: return kind
        }
    }
}

// MARK: - Liquid Glass 材质画布

/// 卡片/胶囊的玻璃底。iOS 26+ 使用系统 Liquid Glass（Xcode 26 / Swift 6.2 编译时启用），
/// 旧系统回退到超薄材质 + 高光渐变 + 折射感色调叠加。
struct GlassCanvas: View {
    var radius: CGFloat = 26
    var tint: Color? = nil
    var interactive: Bool = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeGlass
        } else {
            legacyGlass
        }
        #else
        legacyGlass
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeGlass: some View {
        Color.clear
            .glassEffect(glassValue, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    @available(iOS 26.0, *)
    private var glassValue: Glass {
        let tintColor = tint.map { $0.opacity(interactive ? 0.30 : 0.20) }
        if interactive {
            return Glass.regular.tint(tintColor).interactive()
        }
        return Glass.regular.tint(tintColor)
    }
    #endif

    private var legacyGlass: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape
            .fill(.ultraThinMaterial)
            .overlay {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(scheme == .dark ? 0.13 : 0.46),
                            Color.white.opacity(scheme == .dark ? 0.02 : 0.08),
                            (tint ?? Color.clear).opacity(scheme == .dark ? 0.16 : 0.13)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.fill(
                    RadialGradient(
                        colors: [
                            (tint ?? Color.white).opacity(scheme == .dark ? 0.18 : 0.16),
                            Color.clear
                        ],
                        center: .topTrailing,
                        startRadius: 2,
                        endRadius: 190
                    )
                )
            }
            .clipShape(shape)
    }
}

struct GlassCardModifier: ViewModifier {
    var radius: CGFloat = 26
    var tint: Color? = nil
    var interactive: Bool = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                GlassCanvas(radius: radius, tint: tint, interactive: interactive)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(scheme == .dark ? 0.30 : 0.85),
                            Color.white.opacity(scheme == .dark ? 0.05 : 0.18),
                            (tint ?? Color.clear).opacity(scheme == .dark ? 0.30 : 0.28)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            .overlay(alignment: .topLeading) {
                // 顶部高光条：模拟玻璃边缘的折射
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? 0.32 : 0.75),
                                Color.white.opacity(0.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1.2)
                    .padding(.leading, radius * 0.7)
                    .padding(.trailing, radius * 1.8)
                    .padding(.top, 0.6)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.38 : 0.10), radius: 18, x: 0, y: 10)
            .shadow(color: (tint ?? Color.clear).opacity(scheme == .dark ? 0.22 : 0.14), radius: 22, x: 0, y: 6)
    }
}

extension View {
    func glassCard(radius: CGFloat = 26, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassCardModifier(radius: radius, tint: tint, interactive: interactive))
    }
}

// MARK: - 背景

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            (dark
                ? Color(red: 0.035, green: 0.045, blue: 0.095)
                : Color(red: 0.895, green: 0.925, blue: 0.988))
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                // 左上：靛蓝主光
                RadialGradient(
                    colors: [NDColor.accent.opacity(dark ? 0.66 : 0.46), NDColor.accent.opacity(dark ? 0.20 : 0.12), Color.clear],
                    center: .center, startRadius: 0, endRadius: w * 0.95
                )
                .frame(width: w * 1.9, height: w * 1.9)
                .position(x: w * 0.08, y: h * 0.05)
                // 右上：青色
                RadialGradient(
                    colors: [NDColor.cyan.opacity(dark ? 0.36 : 0.34), Color.clear],
                    center: .center, startRadius: 0, endRadius: w * 0.80
                )
                .frame(width: w * 1.6, height: w * 1.6)
                .position(x: w * 0.97, y: h * 0.20)
                // 左下：紫罗兰
                RadialGradient(
                    colors: [NDColor.violet.opacity(dark ? 0.48 : 0.36), Color.clear],
                    center: .center, startRadius: 0, endRadius: w * 0.95
                )
                .frame(width: w * 1.9, height: w * 1.9)
                .position(x: w * 0.12, y: h * 0.74)
                // 右下：粉色
                RadialGradient(
                    colors: [NDColor.pink.opacity(dark ? 0.22 : 0.22), Color.clear],
                    center: .center, startRadius: 0, endRadius: w * 0.72
                )
                .frame(width: w * 1.45, height: w * 1.45)
                .position(x: w * 0.94, y: h * 0.96)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 通用小样式

struct PageTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}

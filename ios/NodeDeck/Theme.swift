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

/// 旧系统（iOS < 26）的玻璃回退底：超薄材质。
/// iOS 26+ 走系统 `glassEffect`，不再用这个画布。
struct GlassCanvas: View {
    var radius: CGFloat = 26
    var tint: Color? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(.ultraThinMaterial)
            .clipShape(shape)
    }
}

struct GlassCardModifier: ViewModifier {
    var radius: CGFloat = 26
    var tint: Color? = nil
    var interactive: Bool = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeGlass(content)
        } else {
            legacyGlass(content)
        }
        #else
        legacyGlass(content)
        #endif
    }

    #if compiler(>=6.2)
    /// 原生 Liquid Glass：纯系统材质（不染色、不加描边、不加高光条、不加投影），
    /// 折射、边缘高光、环境阴影全部由系统按 iOS 26 规范渲染。
    @available(iOS 26.0, *)
    private func nativeGlass(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glass: Glass = interactive ? Glass.regular.interactive() : Glass.regular
        return content.glassEffect(glass, in: shape)
    }
    #endif

    private func legacyGlass(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .background {
                GlassCanvas(radius: radius)
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.12 : 0.08), lineWidth: 0.5)
            }
    }
}

extension View {
    func glassCard(radius: CGFloat = 26, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassCardModifier(radius: radius, tint: tint, interactive: interactive))
    }
}

// MARK: - 背景

struct AppBackground: View {
    var body: some View {
        // 纯系统背景，无装饰渐变：让原生玻璃的折射与层次自己说话
        Color(.systemGroupedBackground)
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

import SwiftUI

// MARK: - 状态点 / 徽标

struct StatusDot: View {
    var status: SvcStatus
    var size: CGFloat = 10

    var body: some View {
        ZStack {
            Circle()
                .fill(status.color.opacity(0.22))
                .frame(width: size * 2.1, height: size * 2.1)
            Circle()
                .fill(status.color)
                .frame(width: size, height: size)
                .shadow(color: status.color.opacity(0.75), radius: size * 0.5, x: 0, y: 0)
        }
        .frame(width: size * 2.1, height: size * 2.1)
    }
}

struct StatusBadge: View {
    let status: SvcStatus

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(status.color).frame(width: 6, height: 6)
            Text(status.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(status.color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background {
            Capsule().fill(status.color.opacity(0.16))
                .overlay { Capsule().strokeBorder(status.color.opacity(0.34), lineWidth: 0.6) }
        }
    }
}

struct OnlinePill: View {
    let online: Bool
    let isDemo: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isDemo ? NDColor.violet : (online ? NDColor.green : NDColor.red))
                .frame(width: 6, height: 6)
                .shadow(color: (online ? NDColor.green : NDColor.red).opacity(online ? 0.8 : 0), radius: 3)
            Text(isDemo ? "演示" : (online ? "在线" : "离线"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isDemo ? NDColor.violet : (online ? NDColor.green : NDColor.red))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            Capsule().fill(Color.primary.opacity(0.07))
                .overlay { Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5) }
        }
    }
}

// MARK: - 指标条 / 环形仪表

struct MetricBar: View {
    let label: String
    let value: Double // 0...100
    var detail: String? = nil
    var tint: Color = NDColor.accent
    var valueText: String? = nil

    var body: some View {
        let v = min(max(value, 0), 100)
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if let detail {
                    Text(detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Text(valueText ?? Fmt.percent(v))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(LinearGradient(colors: [tint.opacity(0.60), tint], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * v / 100))
                        .overlay {
                            Capsule().fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.45), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        }
                        .shadow(color: tint.opacity(0.45), radius: 4, x: 0, y: 1)
                }
            }
            .frame(height: 7)
        }
        .animation(.easeInOut(duration: 0.5), value: v)
    }
}

struct RingGauge: View {
    var value: Double // 0...1
    var tint: Color
    var size: CGFloat = 96
    var lineWidth: CGFloat = 9
    var title: String
    var caption: String

    var body: some View {
        let v = min(max(value, 0), 1)
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.004, v))
                .stroke(
                    AngularGradient(
                        colors: [tint.opacity(0.55), tint, tint.opacity(0.8), tint.opacity(0.55)],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.5), radius: 4, x: 0, y: 0)
            VStack(spacing: 1) {
                Text(title)
                    .font(.system(size: size * 0.23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(caption)
                    .font(.system(size: max(9, size * 0.105), weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, size * 0.14)
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.5), value: v)
    }
}

struct MiniCount: View {
    let color: Color
    let label: String
    let value: Int

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(value)")
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background {
            Capsule().fill(isZero ? Color.primary.opacity(0.05) : color.opacity(0.12))
        }
    }

    private var isZero: Bool { value == 0 }
}

struct InfoTile: View {
    let label: String
    let value: String
    var icon: String? = nil
    var mono: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(mono ? .system(.subheadline, design: .monospaced).weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.055))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
                }
        }
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var mono: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .leading)
            Spacer(minLength: 0)
            Text(value)
                .font(mono ? .system(.footnote, design: .monospaced) : .footnote.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: - 流式布局（端口、标签）

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            sv.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 顶部栏与按钮

struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .glassCard(radius: 20, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("返回")
    }
}

struct DetailTopBar<Trailing: View>: View {
    let title: String
    let subtitle: String
    let onBack: () -> Void
    let trailing: Trailing

    init(title: String, subtitle: String, onBack: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            BackButton(action: onBack)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            trailing
        }
    }
}

extension DetailTopBar where Trailing == EmptyView {
    init(title: String, subtitle: String, onBack: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, onBack: onBack, trailing: { EmptyView() })
    }
}

struct RefreshButton: View {
    let isRefreshing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 40, height: 40)
            .glassCard(radius: 20, tint: NDColor.accent, interactive: true)
        }
        .buttonStyle(.plain)
        .disabled(isRefreshing)
        .accessibilityLabel("刷新")
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String
    let isRefreshing: Bool
    let onRefresh: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            PageTitle(title: title, subtitle: subtitle)
            RefreshButton(isRefreshing: isRefreshing, action: onRefresh)
        }
    }
}

struct GlassActionButton: View {
    let action: ServiceAction
    let isBusy: Bool
    let disabled: Bool
    let onTap: () -> Void

    private var tint: Color {
        switch action {
        case .start: return NDColor.green
        case .stop: return NDColor.red
        case .restart: return NDColor.orange
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                if isBusy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: action.icon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(disabled ? Color.secondary : tint)
                }
                Text(action.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(disabled ? Color.secondary : Color.primary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .glassCard(radius: 23, tint: disabled ? nil : tint, interactive: !disabled)
            .opacity(disabled ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled || isBusy)
        .accessibilityLabel("\(action.label)服务")
    }
}

struct FilterChip: View {
    let title: String
    var dotColor: Color? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotColor {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.footnote.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    Capsule()
                        .fill(NDColor.accent.opacity(0.22))
                        .overlay { Capsule().strokeBorder(NDColor.accent.opacity(0.50), lineWidth: 0.8) }
                } else {
                    Capsule()
                        .fill(Color.primary.opacity(0.06))
                        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct DemoBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(NDColor.violet)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text("演示模式")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("当前展示的是内置示例数据。在「设置」中填写节点地址与访问令牌即可接入真实服务器。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassCard(radius: 20, tint: NDColor.violet)
    }
}

struct ToastView: View {
    let message: ToastMessage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(message.isError ? NDColor.red : NDColor.green)
            Text(message.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassCard(radius: 24, tint: message.isError ? NDColor.red : NDColor.green)
        .padding(.horizontal, 24)
    }
}

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .glassCard(radius: 26)
    }
}

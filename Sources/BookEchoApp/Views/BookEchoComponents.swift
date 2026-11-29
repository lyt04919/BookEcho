import SwiftUI

/// 水平自动换行流式布局（供标签胶囊流、筛选胶囊流复用）
struct BookEchoFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                usedWidth = max(usedWidth, x - spacing)
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        usedWidth = max(usedWidth, max(0, x - spacing))
        let finalWidth = maxWidth.isFinite ? maxWidth : usedWidth
        return CGSize(width: finalWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 通用双子视图自适应布局：宽屏时左右两端对齐，窄屏时自动上下换行且保持子视图标识稳定（不丢失输入焦点或打断动画）
struct BookEchoAdaptiveRowLayout: Layout {
    var horizontalSpacing: CGFloat = 12
    var verticalSpacing: CGFloat = 10
    var expandTrailingWhenStacked: Bool = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        if subviews.count == 1 {
            return subviews[0].sizeThatFits(proposal)
        }

        let maxWidth = proposal.width ?? .infinity
        let leadingIdeal = subviews[0].sizeThatFits(.unspecified)
        let trailingIdeal = subviews[1].sizeThatFits(.unspecified)

        if leadingIdeal.width + horizontalSpacing + trailingIdeal.width <= maxWidth {
            let finalWidth = maxWidth.isFinite ? maxWidth : (leadingIdeal.width + horizontalSpacing + trailingIdeal.width)
            return CGSize(width: finalWidth, height: max(leadingIdeal.height, trailingIdeal.height))
        }

        let leadingSize = subviews[0].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        let trailingSize = expandTrailingWhenStacked
            ? subviews[1].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            : trailingIdeal
        return CGSize(width: maxWidth, height: leadingSize.height + verticalSpacing + trailingSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        if subviews.count == 1 {
            subviews[0].place(at: bounds.origin, proposal: proposal)
            return
        }

        let leadingIdeal = subviews[0].sizeThatFits(.unspecified)
        let trailingIdeal = subviews[1].sizeThatFits(.unspecified)

        if leadingIdeal.width + horizontalSpacing + trailingIdeal.width <= bounds.width {
            let rowHeight = max(leadingIdeal.height, trailingIdeal.height)
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + (rowHeight - leadingIdeal.height) / 2),
                proposal: ProposedViewSize(leadingIdeal)
            )
            subviews[1].place(
                at: CGPoint(x: bounds.maxX - trailingIdeal.width, y: bounds.minY + (rowHeight - trailingIdeal.height) / 2),
                proposal: ProposedViewSize(trailingIdeal)
            )
        } else {
            let leadingSize = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let trailingSize = expandTrailingWhenStacked
                ? subviews[1].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                : trailingIdeal
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                proposal: ProposedViewSize(width: bounds.width, height: leadingSize.height)
            )
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + leadingSize.height + verticalSpacing),
                proposal: expandTrailingWhenStacked
                    ? ProposedViewSize(width: bounds.width, height: trailingSize.height)
                    : ProposedViewSize(trailingIdeal)
            )
        }
    }
}

/// 统一下拉选择器选项模型（对齐 Electron `CustomSelect.tsx`）
struct BookEchoSelectOption: Identifiable, Hashable {
    var id: String { value }
    let value: String
    let label: String
    var subLabel: String? = nil
    var count: Int? = nil
}

/// 1:1 还原 Electron `CustomSelect.tsx` 的纸质美学下拉选择器
struct BookEchoSelect: View {
    @Environment(\.colorScheme) private var scheme

    @Binding var selection: String
    let options: [BookEchoSelectOption]
    var placeholder: String = "请选择"
    var systemImage: String? = nil
    var searchable: Bool = true
    var searchPlaceholder: String = "搜索选项..."
    var dropdownWidth: CGFloat = 240

    @State private var isOpen = false
    @State private var searchQuery = ""
    @State private var isTriggerHovered = false

    private var selectedOption: BookEchoSelectOption? {
        options.first(where: { $0.value == selection })
    }

    private var filteredOptions: [BookEchoSelectOption] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return options }
        return options.filter { opt in
            opt.label.lowercased().contains(q)
                || (opt.subLabel ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        Button {
            searchQuery = ""
            isOpen.toggle()
        } label: {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }

                Text(selectedOption?.label ?? placeholder)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: 130, alignment: .leading)

                if let count = selectedOption?.count {
                    Text("\(count)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isOpen ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(.easeOut(duration: 0.16), value: isOpen)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isOpen
                            ? BookEchoTheme.accent(scheme)
                            : (isTriggerHovered ? BookEchoTheme.accent(scheme).opacity(0.6) : BookEchoTheme.border(scheme)),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.18 : 0.04), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .onHover { isTriggerHovered = $0 }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(spacing: 6) {
                if searchable && options.count > 6 {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        TextField(searchPlaceholder, text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(BookEchoTheme.border(scheme).opacity(0.7), lineWidth: 1)
                    )
                }

                ScrollView {
                    LazyVStack(spacing: 2) {
                        if filteredOptions.isEmpty {
                            Text("未找到匹配结果")
                                .font(.system(size: 12))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        } else {
                            ForEach(filteredOptions) { opt in
                                let isSelected = opt.value == selection
                                SelectOptionRow(option: opt, isSelected: isSelected) {
                                    selection = opt.value
                                    isOpen = false
                                    searchQuery = ""
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
            .padding(8)
            .frame(width: dropdownWidth)
            .background(BookEchoTheme.cardBg(scheme))
        }
    }
}

private struct SelectOptionRow: View {
    @Environment(\.colorScheme) private var scheme
    let option: BookEchoSelectOption
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.label)
                        .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(
                            isSelected || isHovered
                                ? BookEchoTheme.accent(scheme)
                                : BookEchoTheme.textPrimary(scheme)
                        )
                        .lineLimit(1)
                    if let sub = option.subLabel, !sub.isEmpty {
                        Text(sub)
                            .font(.system(size: 10))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.85))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let count = option.count {
                    Text("\(count)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }

                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                    .opacity(isSelected ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isSelected
                    ? BookEchoTheme.accent(scheme).opacity(0.1)
                    : (isHovered ? BookEchoTheme.textPrimary(scheme).opacity(0.05) : Color.clear),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(BookEchoPressableStyle())
        .onHover { isHovered = $0 }
    }
}

/// 统一纸质/夜读按钮样式（彻底替代 macOS 原生灰色 `.bordered`）
enum BookEchoButtonVariant {
    case primary
    case secondary
    case subtle
}

struct BookEchoButton: View {
    @Environment(\.colorScheme) private var scheme

    let title: String
    var systemImage: String? = nil
    var iconColor: Color? = nil
    var variant: BookEchoButtonVariant = .secondary
    var horizontalPadding: CGFloat = 12
    var verticalPadding: CGFloat = 6
    var cornerRadius: CGFloat = 8
    var fontSize: CGFloat = 12
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: fontSize))
                        .foregroundStyle(resolvedIconColor)
                }
                Text(title)
                    .font(.system(size: fontSize, weight: variant == .primary ? .medium : .medium))
                    .foregroundStyle(resolvedTextColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .fixedSize(horizontal: true, vertical: true)
            .background(resolvedBg, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(resolvedBorder, lineWidth: variant == .secondary ? 1 : 0)
            )
            .shadow(
                color: variant == .subtle ? .clear : Color.black.opacity(scheme == .dark ? 0.16 : 0.04),
                radius: 2,
                y: 1
            )
            .opacity(variant == .primary && isHovered ? 0.92 : 1)
        }
        .buttonStyle(BookEchoPressableStyle())
        .onHover { isHovered = $0 }
    }

    private var resolvedTextColor: Color {
        switch variant {
        case .primary: return .white
        case .secondary: return isHovered ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme)
        case .subtle: return isHovered ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme)
        }
    }

    private var resolvedIconColor: Color {
        if let iconColor { return iconColor }
        return resolvedTextColor
    }

    private var resolvedBg: Color {
        switch variant {
        case .primary: return BookEchoTheme.accent(scheme)
        case .secondary: return BookEchoTheme.cardBg(scheme)
        case .subtle: return BookEchoTheme.drawerBg(scheme)
        }
    }

    private var resolvedBorder: Color {
        switch variant {
        case .secondary:
            return isHovered ? BookEchoTheme.accent(scheme) : BookEchoTheme.border(scheme)
        default:
            return .clear
        }
    }
}

/// 物理按压手感按钮样式（遵循系统 Reduce Motion 无障碍设置）
private struct BookEchoPressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1.0 : (configuration.isPressed ? 0.97 : 1.0))
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 悬停时显现柔和圆角底块的图标按钮
struct BookEchoHoverIconButton: View {
    @Environment(\.colorScheme) private var scheme

    let systemImage: String
    var baseColor: Color? = nil
    var hoverColor: Color? = nil
    var activeBackground: Color? = nil
    var fontSize: CGFloat = 13
    var helpText: String? = nil
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: fontSize))
                .foregroundStyle(resolvedColor)
                .padding(5)
                .background(
                    activeBackground ?? (isHovered ? BookEchoTheme.textPrimary(scheme).opacity(0.06) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 6)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText ?? "")
    }

    private var resolvedColor: Color {
        if isHovered, let hoverColor { return hoverColor }
        return baseColor ?? BookEchoTheme.textMuted(scheme)
    }
}

/// 纸质扫光骨架屏修饰器（遵循 Reduce Motion 降级为静态占位）
private struct BookEchoShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var phase: CGFloat = -0.6

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .overlay {
                    GeometryReader { geo in
                        let w = max(120, geo.size.width)
                        LinearGradient(
                            colors: [
                                .clear,
                                (scheme == .dark ? Color.white : Color.white).opacity(scheme == .dark ? 0.08 : 0.45),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: w * 0.55)
                        .offset(x: phase * w * 1.6)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                        phase = 1.2
                    }
                }
        }
    }
}

/// 纸质书卷段落扫光骨架屏（用于语境弹窗与章节原文加载）
struct BookEchoParagraphSkeleton: View {
    @Environment(\.colorScheme) private var scheme

    var caption: String = "正在解析本地 EPUB 原文..."
    var compact: Bool = false

    private var barFill: Color {
        BookEchoTheme.drawerBg(scheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            if !compact {
                VStack(alignment: .leading, spacing: 8) {
                    skeletonLine(trailingInset: 28, height: 12)
                    skeletonLine(trailingInset: 110, height: 12)
                }
                .opacity(0.65)
            }

            VStack(alignment: .leading, spacing: 9) {
                skeletonLine(trailingInset: 12, height: 13)
                skeletonLine(trailingInset: 42, height: 13)
                skeletonLine(trailingInset: 150, height: 13)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BookEchoTheme.accent(scheme).opacity(0.06))
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(BookEchoTheme.accent(scheme).opacity(0.5))
                    .frame(width: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 8) {
                skeletonLine(trailingInset: 20, height: 12)
                skeletonLine(trailingInset: 96, height: 12)
            }
            .opacity(0.65)

            HStack(spacing: 6) {
                Image(systemName: "book.pages")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BookEchoTheme.accent(scheme).opacity(0.8))
                Text(caption)
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }
            .padding(.top, 2)
        }
        .padding(compact ? 8 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func skeletonLine(trailingInset: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(barFill)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .padding(.trailing, trailingInset)
            .modifier(BookEchoShimmerModifier())
    }
}

import SwiftUI

extension Theme {
    static var field: Color {
        isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.05)
    }
    static let overlay = Color.black.opacity(0.48)
    static let star = Color(hex: "#e5b95c")
}

// MARK: - Text styles

extension View {
    func primaryText() -> some View { foregroundStyle(Theme.textPrimary) }
    func secondaryText() -> some View { foregroundStyle(Theme.textSecondary) }
    func mutedText() -> some View { foregroundStyle(Theme.textMuted) }
    func tiny() -> some View { font(.system(size: 9.5)) }
    func smallText() -> some View { font(.system(size: 10.5)) }
}

// MARK: - Inputs

struct InputFieldStyle: ViewModifier {
    var focused = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 11.5))
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Theme.field)
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .stroke(focused ? Theme.accentColor : Theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

extension View {
    func inputStyle() -> some View { modifier(InputFieldStyle()) }
}

struct FieldLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(Theme.textMuted)
    }
}

struct FieldHint: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 9.5))
            .foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct FormError: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(Color(hex: "#ff8a8a"))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Chips

struct Chip: View {
    var text: String
    var icon: String?
    var tint: Color = Theme.textMuted
    var background: Color = Color.gray.opacity(0.16)

    var body: some View {
        HStack(spacing: 2) {
            if let icon { Image(systemName: icon).font(.system(size: 8)) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: 9))
        .foregroundStyle(tint)
        .padding(.horizontal, 4)
        .frame(height: 15)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct R18Chip: View {
    var body: some View {
        Text("R18")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .frame(height: 15)
            .background(Theme.accentColor)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct FilterChip: View {
    var text: String
    var active: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 10))
                .padding(.horizontal, 8)
                .frame(height: 18)
                .foregroundStyle(active ? Theme.accentColor : Theme.textMuted)
                .background(active ? Theme.accentColor.opacity(0.14) : .clear)
                .overlay(Capsule().stroke(active ? Theme.accentColor : Theme.border, lineWidth: 1))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Buttons

struct IconButton: View {
    var systemName: String
    var size: CGFloat = 13
    var active = false
    var disabled = false
    var tooltip: String?
    var badge: Int?
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemName)
                    .font(.system(size: size))
                    .frame(minWidth: 22, minHeight: 22)
                    .contentShape(Rectangle())
                if let badge, badge > 0 {
                    Text("\(min(badge, 99))")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Theme.accentColor)
                        .offset(x: 3, y: -3)
                }
            }
            .foregroundStyle(
                disabled ? Theme.textMuted.opacity(0.35)
                    : active ? Theme.accentColor : Theme.textSecondary.opacity(hovering ? 1 : 0.75)
            )
            .background(hovering && !disabled ? Theme.cardHover : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
        .help(tooltip ?? "")
    }
}

// MARK: - State blocks

struct StateBlock: View {
    var icon: String?
    var text: String
    var hint: String?
    var error: Bool = false
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 7) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 26))
                    .foregroundStyle(error ? Color(hex: "#ff8a8a") : Theme.textMuted)
            }
            Text(text)
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(error ? Color(hex: "#ff8a8a") : Theme.textMuted)
            if let hint {
                Text(hint)
                    .font(.system(size: 10))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.textMuted.opacity(0.75))
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.vertical, 34)
    }
}

// MARK: - Progress

struct ProgressBar: View {
    var value: Double
    var height: CGFloat = 4
    var color: Color = .accentColor

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.field)
                Capsule()
                    .fill(color)
                    .frame(width: max(0, min(1, value)) * geometry.size.width)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Stars

struct StarRow: View {
    var rating: Int?
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: (rating ?? 0) >= index ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(rating != nil ? Theme.star : Theme.textMuted)
            }
        }
    }
}

// MARK: - Source ID badge

struct SourceIdBadge: View {
    var id: String

    @State private var copied = false

    var body: some View {
        if !id.isEmpty {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(id, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 8))
                    Text(copied ? "已复制" : id)
                        .lineLimit(1)
                }
                .font(.system(size: 9, design: .monospaced))
                .padding(.horizontal, 4)
                .frame(height: 15)
                .foregroundStyle(copied ? Theme.success : Theme.textMuted)
                .background(Color.gray.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(copied ? Theme.success.opacity(0.5) : Theme.border, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .buttonStyle(.plain)
            .help("复制 \(id)")
        }
    }
}

// MARK: - Modal

struct ModalOverlay<Content: View>: View {
    var wide = false
    var dismissable = true
    var onClose: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.overlay
                    .ignoresSafeArea()
                    .onTapGesture { if dismissable { onClose() } }
                content()
                    .frame(maxWidth: wide ? 400 : 330)
                    .background(Theme.panel)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.45), radius: 30, y: 8)
                    .padding(12)
            }
            .background(
                Button("") { if dismissable { onClose() } }
                    .keyboardShortcut(.escape, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)
            )
        }
    }
}

struct ModalHeader: View {
    var title: String
    var trailing: AnyView?
    var onClose: (() -> Void)?

    init(title: String, onClose: (() -> Void)? = nil, @ViewBuilder trailing: () -> some View = { EmptyView() }) {
        self.title = title
        self.onClose = onClose
        self.trailing = AnyView(trailing())
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            trailing
            if let onClose {
                IconButton(systemName: "xmark", size: 11, action: onClose)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }
}

// MARK: - Misc

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Theme.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LoadingSpinner: View {
    var size: CGFloat = 14

    // Driven by the clock instead of an implicit `repeatForever` animation:
    // such an animation also animates the view's layout position, so the
    // spinner drifts whenever the surrounding layout changes (window resize,
    // text width change) while it is spinning.
    var body: some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 0.9) / 0.9
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: size))
                .rotationEffect(.degrees(phase * 360))
        }
        .frame(width: size + 2, height: size + 2)
    }
}

/// Pulsing dot shown next to the playing work / track.
struct PulseDot: View {
    var color: Color = Theme.accentColor

    // Clock-driven for the same reason as `LoadingSpinner`.
    var body: some View {
        TimelineView(.animation) { context in
            let phase = (cos(
                context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 1.4) / 1.4 * 2 * .pi
            ) + 1) / 2
            Circle()
                .fill(color)
                .opacity(0.4 + 0.6 * phase)
                .scaleEffect(0.75 + 0.25 * phase)
        }
        .frame(width: 7, height: 7)
    }
}

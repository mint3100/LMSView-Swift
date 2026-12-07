import SwiftUI

/// 캡슐형 버튼. filled = 강조(채움), 아니면 옅은 색 배경.
struct PillButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, tint: tint, filled: filled)
    }

    private struct PillBody: View {
        let configuration: Configuration
        let tint: Color
        let filled: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .labelStyle(PillLabelStyle())
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(filled ? Color.white : tint)
                .background {
                    Capsule().fill(filled
                                   ? tint.opacity(pressed ? 0.7 : hovering ? 0.88 : 1)
                                   : tint.opacity(pressed ? 0.26 : hovering ? 0.19 : 0.12))
                }
                .overlay {
                    Capsule().strokeBorder(tint.opacity(filled ? 0 : 0.22), lineWidth: 0.5)
                }
                .shadow(color: filled ? tint.opacity(0.35) : .clear, radius: hovering ? 4 : 2, y: 1)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Capsule())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.08), value: pressed)
        }
    }
}

struct PillLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static func pill(_ tint: Color = .accentColor, filled: Bool = false) -> PillButtonStyle {
        PillButtonStyle(tint: tint, filled: filled)
    }
}

/// 버튼은 아니지만 같은 모양의 캡슐 (진행 상태 표시용)
struct PillContainer<Content: View>: View {
    var tint: Color = .secondary
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 5) { content }
            .font(.system(size: 11.5, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(tint)
            .background(Capsule().fill(tint.opacity(0.12)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.5))
    }
}

/// 작은 원형 진행률
struct RingProgress: View {
    let value: Double   // 0...1
    var tint: Color = .accentColor
    var size: CGFloat = 12
    var lineWidth: CGFloat = 2.2

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(value, 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.25), value: value)
    }
}

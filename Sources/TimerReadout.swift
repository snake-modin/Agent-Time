import SwiftUI

struct TimerReadout: View {
    let duration: String
    let theme: TimerTheme
    let size: CGSize
    let fontSize: CGFloat

    var body: some View {
        let style = theme.readoutStyle
        let shape = ReadoutShape(corner: style.corner)
        return Group {
            if let seconds = style.seconds {
                HStack(spacing: 0) {
                    Text(duration.dropLast(2)).foregroundStyle(style.text)
                    Text(duration.suffix(2)).foregroundStyle(seconds)
                }
            } else {
                Text(duration).foregroundStyle(style.text)
            }
        }
        .font(.system(size: fontSize, weight: .semibold, design: style.fontDesign))
        .monospacedDigit()
        .tracking(-0.7)
        .shadow(color: style.text.opacity(style.glowOpacity), radius: fontSize * 0.22)
        .padding(.bottom, 1)
        .frame(width: size.width, height: size.height)
        .background {
            shape.fill(LinearGradient(colors: style.background, startPoint: .leading, endPoint: .trailing))
        }
        .overlay {
            shape
                .stroke(LinearGradient(colors: style.outline, startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                .padding(0.5)
                .allowsHitTesting(false)
        }
    }
}

private struct ReadoutShape: Shape {
    let corner: TimerReadoutStyle.Corner

    func path(in rect: CGRect) -> Path {
        switch corner {
        case .rounded(let radius):
            return RoundedRectangle(cornerRadius: radius).path(in: rect)
        case .cut:
            let bevel = min(7, rect.height * 0.2)
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + bevel, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bevel))
            path.addLine(to: CGPoint(x: rect.maxX - bevel, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + bevel))
            path.closeSubpath()
            return path
        }
    }
}

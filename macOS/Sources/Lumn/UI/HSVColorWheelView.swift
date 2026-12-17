import SwiftUI

/// Interactive circular HSV color wheel with brightness slider matching Lumn's "Pick the colors" panel.
struct HSVColorWheelView: View {
    let title: String
    let weightLabel: String
    @Binding var color: HSVColor
    var isDisabled: Bool = false

    private let wheelSize: CGFloat = 112

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(isDisabled ? 0.45 : 0.92))
                Text(weightLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.45))
            }

            GeometryReader { geo in
                let radius = min(geo.size.width, geo.size.height) / 2.0
                let center = CGPoint(x: geo.size.width / 2.0, y: geo.size.height / 2.0)

                ZStack {
                    // Hue angular spectrum
                    Circle()
                        .fill(
                            AngularGradient(
                                gradient: Gradient(colors: [
                                    Color(hue: 0.0, saturation: 1, brightness: color.brightness),
                                    Color(hue: 0.166, saturation: 1, brightness: color.brightness),
                                    Color(hue: 0.333, saturation: 1, brightness: color.brightness),
                                    Color(hue: 0.5, saturation: 1, brightness: color.brightness),
                                    Color(hue: 0.666, saturation: 1, brightness: color.brightness),
                                    Color(hue: 0.833, saturation: 1, brightness: color.brightness),
                                    Color(hue: 1.0, saturation: 1, brightness: color.brightness)
                                ]),
                                center: .center
                            )
                        )

                    // White radial saturation fade in center
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(white: color.brightness, opacity: 1.0),
                                    Color(white: color.brightness, opacity: 0.0)
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: radius
                            )
                        )

                    // Subtle border ring
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)

                    // Selection knob
                    let angle = color.hue * 2.0 * .pi
                    let dist = color.saturation * Double(radius - 7)
                    let knobX = center.x + CGFloat(cos(angle) * dist)
                    let knobY = center.y + CGFloat(sin(angle) * dist)

                    Circle()
                        .fill(color.swiftUIColor)
                        .frame(width: 16, height: 16)
                        .overlay(
                            Circle()
                                .stroke(Color.white, lineWidth: 2.2)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                        .position(x: knobX, y: knobY)
                }
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !isDisabled else { return }
                            let dx = Double(value.location.x - center.x)
                            let dy = Double(value.location.y - center.y)
                            let r = min(Double(radius), sqrt(dx * dx + dy * dy))
                            var angle = atan2(dy, dx) / (2.0 * .pi)
                            if angle < 0 { angle += 1.0 }
                            color.hue = angle
                            color.saturation = max(0.0, min(1.0, r / Double(radius)))
                        }
                )
            }
            .frame(width: wheelSize, height: wheelSize)
            .opacity(isDisabled ? 0.55 : 1.0)

            // Brightness slider with sun icons
            HStack(spacing: 5) {
                Image(systemName: "sun.min")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.45))
                Slider(value: $color.brightness, in: 0.15...1.0)
                    .controlSize(.mini)
                    .disabled(isDisabled)
                Image(systemName: "sun.max")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.65))
            }
            .frame(width: wheelSize + 10)
        }
    }
}

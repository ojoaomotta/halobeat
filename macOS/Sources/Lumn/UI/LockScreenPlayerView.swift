import SwiftUI
import AppKit

/// Authentic Apple Liquid Glass Lock Screen typography:
/// Translucent clear-glass interior + crisp bright specular glass rim + soft ambient depth halo.
struct LiquidGlassClockText: View {
    let text: String
    let fontSize: CGFloat
    let weight: Font.Weight
    let tracking: CGFloat

    private var clockFont: Font {
        .system(size: fontSize, weight: weight, design: .rounded)
    }

    var body: some View {
        ZStack {
            // 1. Soft dark ambient separation halo so glass stays legible on bright covers
            Text(text)
                .font(clockFont)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundColor(.black.opacity(0.26))
                .blur(radius: fontSize * 0.09)
                .offset(y: fontSize * 0.03)

            // 2. Crisp top-left bright glass specular rim (simulates light refracting off glass bevel)
            Text(text)
                .font(clockFont)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundColor(.white.opacity(0.72))
                .offset(x: -0.6, y: -0.9)
                .blur(radius: 0.4)

            // 3. Subtle bottom-right refractive counter-rim
            Text(text)
                .font(clockFont)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundColor(.white.opacity(0.32))
                .offset(x: 0.6, y: 0.9)
                .blur(radius: 0.5)

            // 4. Translucent Liquid Glass core (clear, airy, lets artwork tint shine through)
            Text(text)
                .font(clockFont)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.64),
                            Color.white.opacity(0.38),
                            Color.white.opacity(0.54)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // 5. Luminous specular top sheen
            Text(text)
                .font(clockFont)
                .monospacedDigit()
                .tracking(tracking)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.55),
                            Color.white.opacity(0.10),
                            Color.clear,
                            Color.white.opacity(0.24)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .blendMode(.plusLighter)
        }
    }
}

/// Liquid Glass Lock Screen / Ambient Full-Screen Player matching Lumn's Mac lock screen showcase.
struct LockScreenPlayerView: View {
    @ObservedObject var media = MediaMonitor.shared
    @ObservedObject var settings = LumnSettings.shared
    let onDismiss: () -> Void

    @State private var now = Date()
    @State private var drift = false

    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var dateString: String {
        let f = DateFormatter()
        f.locale = Locale.current
        f.setLocalizedDateFormatFromTemplate("EEE MMM d")
        return f.string(from: now)
    }

    private var timeString: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: now)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Full-bleed motion artwork strictly bounded to screen dimensions
                Group {
                    if let art = media.artwork {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .scaleEffect(drift ? 1.10 : 1.04)
                            .offset(x: drift ? 8 : -8, y: drift ? -5 : 5)
                            .clipped()
                    } else {
                        LinearGradient(
                            colors: [
                                settings.effectivePrimary.swiftUIColor.opacity(0.65),
                                settings.effectiveSecondary.swiftUIColor.opacity(0.55),
                                .black
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: geo.size.width, height: geo.size.height)
                    }
                }

                // Soft vignette for crisp clock & dock contrast
                LinearGradient(
                    colors: [.black.opacity(0.22), .clear, .black.opacity(0.45)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: geo.size.width, height: geo.size.height)

                // Top-center macOS Liquid Glass Lock Screen date & clock
                VStack(spacing: -8) {
                    LiquidGlassClockText(
                        text: dateString,
                        fontSize: 22,
                        weight: .semibold,
                        tracking: -0.2
                    )
                    LiquidGlassClockText(
                        text: timeString,
                        fontSize: 108,
                        weight: .bold,
                        tracking: -2.5
                    )
                    Spacer()
                }
                .padding(.top, 50)
                .frame(width: geo.size.width, height: geo.size.height)

                // Left-side compact Liquid Glass vertical control dock
                HStack {
                    HStack(alignment: .center, spacing: 9) {
                        // Column 1: -15s, Previous, Play/Pause, Next, +15s
                        VStack(spacing: 9) {
                            LockGlassButton(systemName: "gobackward.15", size: 30, iconSize: 11.5, helpText: "Back 15s") {
                                media.seek(by: -15)
                            }
                            LockGlassButton(systemName: "backward.fill", size: 30, iconSize: 11, helpText: "Previous") {
                                media.previousTrack()
                            }
                            LockGlassButton(
                                systemName: media.track.isPlaying ? "pause.fill" : "play.fill",
                                size: 34,
                                iconSize: 13.5,
                                isHighlighted: true,
                                helpText: media.track.isPlaying ? "Pause" : "Play"
                            ) {
                                media.togglePlayPause()
                            }
                            LockGlassButton(systemName: "forward.fill", size: 30, iconSize: 11, helpText: "Next") {
                                media.nextTrack()
                            }
                            LockGlassButton(systemName: "goforward.15", size: 30, iconSize: 11.5, helpText: "Forward 15s") {
                                media.seek(by: 15)
                            }
                        }

                        // Column 2: Compact vertical Volume Slider pill, Keep Awake, Minimize/Exit
                        VStack(spacing: 9) {
                            VerticalGlassVolumeSlider(volume: Binding(
                                get: { media.systemVolume },
                                set: { media.setSystemVolume($0) }
                            ))

                            LockGlassButton(
                                systemName: "cup.and.saucer.fill",
                                size: 30,
                                iconSize: 11,
                                isHighlighted: settings.keepScreenAwake,
                                helpText: "Keep Screen Awake"
                            ) {
                                settings.keepScreenAwake.toggle()
                            }

                            LockGlassButton(
                                systemName: "arrow.down.right.and.arrow.up.left",
                                size: 30,
                                iconSize: 11,
                                helpText: "Exit Ambient Lock Player (Esc)"
                            ) {
                                onDismiss()
                            }
                        }
                    }
                    .padding(.leading, 28)
                    Spacer()
                }
                .frame(width: geo.size.width, height: geo.size.height)

                // Bottom track metadata + dismiss hint
                VStack {
                    Spacer()
                    VStack(spacing: 3) {
                        if !media.track.title.isEmpty {
                            Text(media.track.title)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.92))
                            Text(media.track.artist)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.68))
                        }
                        Text("Press Esc or click Minimize to return")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.42))
                            .padding(.top, 3)
                    }
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                    .padding(.bottom, 28)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .onReceive(clockTimer) { now = $0 }
        .onAppear {
            media.refreshSystemVolume()
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }
}

/// Clear, refractive Apple Liquid Glass circular button (translucent glass lens + bright specular rim).
struct LockGlassButton: View {
    let systemName: String
    var size: CGFloat = 30
    var iconSize: CGFloat = 11.5
    var isHighlighted: Bool = false
    var helpText: String = ""
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                // Translucent clear glass lens
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHighlighted ? 0.34 : (isHovered ? 0.28 : 0.18)),
                                Color.white.opacity(isHighlighted ? 0.16 : 0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .background(
                        Circle()
                            .fill(.ultraThinMaterial)
                            .opacity(0.45)
                    )
                    .clipShape(Circle())

                // Inner specular highlight at top-left
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.75),
                                Color.white.opacity(0.18),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0.38)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )

                SymbolIcon(
                    name: systemName,
                    size: iconSize,
                    weight: .semibold,
                    color: .white.opacity(isHighlighted || isHovered ? 1.0 : 0.90)
                )
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
            .scaleEffect(isHovered ? 1.08 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

/// Clear, refractive Apple Liquid Glass vertical volume slider pill.
struct VerticalGlassVolumeSlider: View {
    @Binding var volume: Double
    private let width: CGFloat = 32
    private let height: CGFloat = 112

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.20), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .background(Capsule().fill(.ultraThinMaterial).opacity(0.45))

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.95), Color.white.opacity(0.82)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: max(width, geo.size.height * CGFloat(volume)))

                SymbolIcon(
                    name: volume < 0.02 ? "speaker.slash.fill" : "airpodspro",
                    size: 11.5,
                    weight: .semibold,
                    color: .black.opacity(0.84)
                )
                .padding(.bottom, 9)
            }
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.72),
                                Color.white.opacity(0.16),
                                Color.white.opacity(0.36)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            )
            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = 1.0 - Double(value.location.y / geo.size.height)
                        volume = max(0.0, min(1.0, ratio))
                    }
            )
        }
        .frame(width: width, height: height)
        .help("Drag to adjust system volume")
    }
}

@MainActor
final class LockScreenPlayerController {
    static let shared = LockScreenPlayerController()
    private var window: NSWindow?
    private var escMonitor: Any?

    private init() {}

    func toggle() {
        if window != nil {
            dismiss()
        } else {
            present()
        }
    }

    func present() {
        guard window == nil else { return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let view = LockScreenPlayerView { [weak self] in
            self?.dismiss()
        }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
        hosting.autoresizingMask = [.width, .height]

        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.backgroundColor = .black
        win.contentView = hosting
        win.setFrame(screen.frame, display: true)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = win

        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.dismiss()
                return nil
            }
            return event
        }
    }

    func dismiss() {
        if let monitor = escMonitor {
            NSEvent.removeMonitor(monitor)
            escMonitor = nil
        }
        window?.orderOut(nil)
        window?.close()
        window = nil
    }
}

import SwiftUI
import AppKit

/// Reusable Liquid Glass circular button matching Lumn's macOS UI.
struct GlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 34
    var iconSize: CGFloat = 13
    var isActive: Bool = false
    var helpText: String = ""
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            SymbolIcon(
                name: systemName,
                size: iconSize,
                weight: .semibold,
                color: isActive ? .white : .white.opacity(isHovered ? 0.96 : 0.80)
            )
            .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(isActive ? Color.white.opacity(0.24) : Color.white.opacity(isHovered ? 0.16 : 0.10))
                )
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(isActive ? 0.35 : 0.16), lineWidth: 0.8)
                )
                .scaleEffect(isHovered ? 1.06 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

/// Synced Lyrics view powered by LRCLIB with smooth auto-scrolling to the active line.
struct SyncedLyricsPane: View {
    @ObservedObject var media: MediaMonitor
    @ObservedObject var settings: LumnSettings

    private var activeIndex: Int? {
        guard case .synced(let lines) = media.lyricsState else { return nil }
        let adjustedPos = media.track.position + Double(settings.lyricsOffsetMs) / 1000.0
        var idx: Int?
        for (i, line) in lines.enumerated() {
            if line.time <= adjustedPos {
                idx = i
            } else {
                break
            }
        }
        return idx
    }

    var body: some View {
        Group {
            switch media.lyricsState {
            case .idle:
                Text("Play a song on Apple Music or Spotify to see synced lyrics.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.45))
                    .multilineTextAlignment(.center)
                    .padding()
            case .loading:
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
            case .notFound:
                Text("No lyrics found for this track")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.5))
            case .plain(let lines):
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.white.opacity(0.82))
                        }
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 12)
                }
            case .synced(let lines):
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                                let isCurrent = idx == activeIndex
                                let isPast = (activeIndex ?? -1) > idx
                                Text(line.text)
                                    .font(.system(size: isCurrent ? 18 : 15, weight: isCurrent ? .bold : .medium))
                                    .foregroundColor(
                                        isCurrent
                                            ? .white
                                            : .white.opacity(isPast ? 0.30 : 0.50)
                                    )
                                    .scaleEffect(isCurrent ? 1.02 : 1.0, anchor: .leading)
                                    .animation(.easeOut(duration: 0.22), value: activeIndex)
                                    .id(line.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 44)
                        .padding(.horizontal, 14)
                    }
                    .onChange(of: activeIndex) { _, newIdx in
                        if let i = newIdx, i < lines.count {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                                proxy.scrollTo(lines[i].id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Main Lumn Player Window supporting Card Mode, Full-Bleed Motion Artwork Mode, and Synced Lyrics.
struct PlayerWindowView: View {
    @ObservedObject var media = MediaMonitor.shared
    @ObservedObject var settings = LumnSettings.shared
    let onOpenSettings: () -> Void
    let onOpenLockScreen: () -> Void

    @State private var motionPhase: Bool = false
    @State private var showTimingPopover: Bool = false

    private var primaryColor: Color { settings.effectivePrimary.swiftUIColor }
    private var secondaryColor: Color { settings.effectiveSecondary.swiftUIColor }

    var body: some View {
        ZStack {
            // Background layer
            if settings.fullBleedArtwork, let art = media.artwork {
                fullBleedMotionBackground(artwork: art)
            } else {
                cardModeBackground
            }

            // Main content
            VStack(spacing: 0) {
                Spacer(minLength: 26)

                if !settings.fullBleedArtwork {
                    if settings.showLyrics {
                        HStack(alignment: .center, spacing: 24) {
                            VStack(spacing: 14) {
                                artworkCard(size: 196)
                                trackMetadata
                            }
                            .frame(width: 220)

                            SyncedLyricsPane(media: media, settings: settings)
                                .frame(maxWidth: .infinity, maxHeight: 290)
                                .background(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(Color.white.opacity(0.05))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                                        )
                                )
                        }
                        .padding(.horizontal, 28)
                    } else {
                        artworkCard(size: 235)
                            .padding(.bottom, 18)
                        trackMetadata
                    }
                } else {
                    if settings.showLyrics {
                        SyncedLyricsPane(media: media, settings: settings)
                            .frame(maxWidth: 460, maxHeight: 270)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(.ultraThinMaterial.opacity(0.65))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
                                    )
                            )
                            .padding(.bottom, 14)
                    }
                    Spacer()
                    trackMetadata
                        .shadow(color: .black.opacity(0.65), radius: 8, y: 2)
                }

                // Transport controls row
                HStack(spacing: 12) {
                    GlassCircleButton(
                        systemName: "shuffle",
                        size: 32,
                        iconSize: 12,
                        isActive: media.track.shuffle,
                        helpText: "Shuffle"
                    ) {
                        media.toggleShuffle()
                    }
                    GlassCircleButton(
                        systemName: "backward.fill",
                        size: 34,
                        iconSize: 13,
                        helpText: "Previous Track"
                    ) {
                        media.previousTrack()
                    }
                    GlassCircleButton(
                        systemName: media.track.isPlaying ? "pause.fill" : "play.fill",
                        size: 42,
                        iconSize: 16,
                        isActive: true,
                        helpText: media.track.isPlaying ? "Pause" : "Play"
                    ) {
                        media.togglePlayPause()
                    }
                    GlassCircleButton(
                        systemName: "forward.fill",
                        size: 34,
                        iconSize: 13,
                        helpText: "Next Track"
                    ) {
                        media.nextTrack()
                    }
                    GlassCircleButton(
                        systemName: "repeat",
                        size: 32,
                        iconSize: 12,
                        isActive: media.track.repeatEnabled,
                        helpText: "Repeat"
                    ) {
                        media.toggleRepeat()
                    }
                }
                .padding(.top, 14)

                // Lyrics pill button (matching Lumn hero window)
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        settings.showLyrics.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        SymbolIcon(
                            name: "quote.bubble.fill",
                            size: 10,
                            weight: .semibold,
                            color: settings.showLyrics ? .black : .white.opacity(0.88)
                        )
                        Text("Lyrics")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(settings.showLyrics ? .black : .white.opacity(0.88))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(settings.showLyrics ? Color.white : Color.white.opacity(0.12))
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .padding(.top, 10)

                Spacer(minLength: 14)

                // Bottom 7-item floating utility bar (matching Lumn's macOS player screenshot)
                HStack(spacing: 8) {
                    GlassCircleButton(
                        systemName: settings.isGlowEnabled ? "sparkles" : "sparkles.slash",
                        size: 30,
                        iconSize: 12,
                        isActive: settings.isGlowEnabled,
                        helpText: "Toggle Ambient Edge Glow"
                    ) {
                        settings.isGlowEnabled.toggle()
                    }

                    GlassCircleButton(
                        systemName: settings.fullBleedArtwork ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        size: 30,
                        iconSize: 11,
                        isActive: settings.fullBleedArtwork,
                        helpText: "Motion Artwork Full-Bleed Mode"
                    ) {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            settings.fullBleedArtwork.toggle()
                        }
                    }

                    GlassCircleButton(
                        systemName: "cup.and.saucer.fill",
                        size: 30,
                        iconSize: 11,
                        isActive: settings.keepScreenAwake,
                        helpText: "Keep Screen Awake"
                    ) {
                        settings.keepScreenAwake.toggle()
                    }

                    // Lyrics timing offset pill (e.g. "0 ms" / "500 ms")
                    Button {
                        showTimingPopover.toggle()
                    } label: {
                        Text("\(settings.lyricsOffsetMs) ms")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.white.opacity(0.9))
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showTimingPopover, arrowEdge: .top) {
                        VStack(spacing: 10) {
                            Text("Lyrics Sync Offset")
                                .font(.system(size: 12, weight: .semibold))
                            HStack(spacing: 10) {
                                Button("-100 ms") { settings.lyricsOffsetMs -= 100 }
                                Text("\(settings.lyricsOffsetMs) ms")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .frame(width: 66)
                                Button("+100 ms") { settings.lyricsOffsetMs += 100 }
                            }
                            Button("Reset") { settings.lyricsOffsetMs = 0 }
                                .font(.system(size: 11))
                        }
                        .padding(12)
                    }
                    .help("Adjust Synced Lyrics Timing Offset")

                    GlassCircleButton(
                        systemName: "lock.fill",
                        size: 30,
                        iconSize: 11,
                        helpText: "Launch Lock Screen Ambient Player"
                    ) {
                        onOpenLockScreen()
                    }

                    GlassCircleButton(
                        systemName: "slider.horizontal.3",
                        size: 30,
                        iconSize: 12,
                        helpText: "Open Lumn Settings"
                    ) {
                        onOpenSettings()
                    }

                    // Active source indicator pill
                    Text(media.track.source == .none ? "Idle" : media.track.source.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
                }
                .padding(.bottom, 18)
            }
        }
        .frame(minWidth: 560, minHeight: 480)
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.easeInOut(duration: 9.0).repeatForever(autoreverses: true)) {
                motionPhase = true
            }
        }
    }

    private var cardModeBackground: some View {
        ZStack {
            Color(red: 0.035, green: 0.035, blue: 0.045)
            RadialGradient(
                colors: [primaryColor.opacity(0.28), secondaryColor.opacity(0.12), .clear],
                center: .center,
                startRadius: 20,
                endRadius: 340
            )
            .scaleEffect(motionPhase ? 1.12 : 0.96)
            .blur(radius: 36)
        }
        .ignoresSafeArea()
    }

    private func fullBleedMotionBackground(artwork: NSImage) -> some View {
        ZStack {
            // Mirrored soft blurred backdrop for widescreen fill
            Image(nsImage: artwork)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .scaleEffect(motionPhase ? 1.24 : 1.14)
                .blur(radius: 28)
                .opacity(0.75)

            // Crisp floating motion artwork center
            Image(nsImage: artwork)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .scaleEffect(motionPhase ? 1.07 : 1.01)
                .offset(x: motionPhase ? 6 : -6, y: motionPhase ? -4 : 4)
                .mask(
                    LinearGradient(
                        colors: [.black, .black, .black.opacity(0.65)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // Bottom legibility gradient
            LinearGradient(
                colors: [.clear, .clear, .black.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    private func artworkCard(size: CGFloat) -> some View {
        ZStack {
            if let art = media.artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .scaleEffect(media.track.isPlaying ? (motionPhase ? 1.025 : 0.995) : 0.97)
                    .shadow(color: primaryColor.opacity(0.45), radius: 28, y: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
            } else {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [primaryColor.opacity(0.45), secondaryColor.opacity(0.45)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)
                    .overlay(
                        VStack(spacing: 10) {
                            SymbolIcon(name: "music.note", size: 40, weight: .light, color: .white.opacity(0.88))
                            Text("Play Music")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white.opacity(0.7))
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
            }
        }
    }

    private var trackMetadata: some View {
        VStack(spacing: 3) {
            Text(media.track.title.isEmpty ? "Nothing Playing" : media.track.title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
            Text(media.track.artist.isEmpty ? "Open Apple Music or Spotify" : media.track.artist)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.65))
                .lineLimit(1)
        }
        .padding(.horizontal, 24)
    }
}

@MainActor
final class PlayerWindowController {
    static let shared = PlayerWindowController()
    private var window: NSWindow?

    private init() {}

    func show(onOpenSettings: @escaping () -> Void, onOpenLockScreen: @escaping () -> Void) {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = PlayerWindowView(
            onOpenSettings: onOpenSettings,
            onOpenLockScreen: onOpenLockScreen
        )
        let hosting = NSHostingView(rootView: contentView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = NSColor(red: 0.035, green: 0.035, blue: 0.045, alpha: 1.0)
        win.contentView = hosting
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = win
    }
}

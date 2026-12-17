import SwiftUI
import AppKit

/// Lumn's signature 7-hexagon pink cluster logo.
struct LumnLogoView: View {
    var size: CGFloat = 20

    var body: some View {
        let dot = size * 0.27
        let r = size * 0.34
        ZStack {
            Circle().fill(Color(red: 0.98, green: 0.43, blue: 0.56)).frame(width: dot, height: dot)
            ForEach(0..<6, id: \.self) { i in
                let a = Double(i) * (.pi / 3.0) - .pi / 6.0
                Circle()
                    .fill(i % 2 == 0 ? Color(red: 0.99, green: 0.35, blue: 0.52) : Color(red: 0.85, green: 0.22, blue: 0.44))
                    .frame(width: dot, height: dot)
                    .offset(x: CGFloat(cos(a)) * r, y: CGFloat(sin(a)) * r)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Complete Lumn Menu Bar Popover faithfully implementing all 3 settings panels from trylumn.xyz.
struct SettingsPopoverView: View {
    @ObservedObject var settings = LumnSettings.shared
    @ObservedObject var media = MediaMonitor.shared
    @ObservedObject var audio = SystemAudioTapEngine.shared

    let onOpenPlayer: () -> Void
    let onOpenLockScreen: () -> Void
    let onQuit: () -> Void

    @State private var screens: [NSScreen] = NSScreen.screens

    var body: some View {
        VStack(spacing: 0) {
            // Top bar with Lumn branding + master toggle + quick player actions
            HStack(spacing: 10) {
                LumnLogoView(size: 20)
                Text("lumn")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Spacer()

                Button(action: onOpenPlayer) {
                    SymbolIcon(name: "music.note.tv", size: 12, weight: .semibold, color: .white.opacity(0.88))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Open Lumn Player Window")

                Button(action: onOpenLockScreen) {
                    SymbolIcon(name: "lock.fill", size: 11, weight: .semibold, color: .white.opacity(0.88))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Launch Ambient Lock Player")

                Toggle("", isOn: $settings.isGlowEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.04))

            Divider().overlay(Color.white.opacity(0.08))

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Live Now Playing Mini Strip
                    nowPlayingStrip

                    // System Audio Tap status banner if permission needed
                    if case .permissionRequired = audio.status {
                        audioPermissionBanner
                    }

                    // Automation permission banner if macOS blocked Apple Music / Spotify AppleEvents
                    if media.automationPermissionNeeded {
                        automationPermissionBanner
                    }

                    // SECTION 1: Shape the light
                    sectionCard {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                Text("Gradient")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Picker("", selection: $settings.gradientStyle) {
                                    ForEach(GradientStyle.allCases) { style in
                                        Text(style.rawValue).tag(style)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 126)
                            }

                            HStack {
                                Text("Animation")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Picker("", selection: $settings.animationStyle) {
                                    ForEach(AnimationStyle.allCases) { mode in
                                        Text(mode.rawValue).tag(mode)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 126)
                            }

                            HStack {
                                Text("Notch compatibility")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Toggle("", isOn: $settings.notchCompatibility)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .labelsHidden()
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Thickness")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.85))
                                Slider(value: $settings.thickness, in: 0.05...1.0)
                                    .controlSize(.small)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Glow")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.85))
                                Slider(value: $settings.glowIntensity, in: 0.1...1.0)
                                    .controlSize(.small)
                            }
                        }
                    }

                    // SECTION 2: Pick the colors
                    sectionCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Override album color")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Toggle("", isOn: $settings.overrideAlbumColor)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .labelsHidden()
                            }

                            HStack(spacing: 14) {
                                HSVColorWheelView(
                                    title: "Primary",
                                    weightLabel: "60%",
                                    color: settings.overrideAlbumColor ? $settings.customPrimary : $settings.albumPrimary,
                                    isDisabled: !settings.overrideAlbumColor
                                )
                                HSVColorWheelView(
                                    title: "Secondary",
                                    weightLabel: "40%",
                                    color: settings.overrideAlbumColor ? $settings.customSecondary : $settings.albumSecondary,
                                    isDisabled: !settings.overrideAlbumColor
                                )
                            }
                            .frame(maxWidth: .infinity)

                            // Display selector
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Display")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.82))

                                displayOptionRow(title: "All Displays", displayID: 0)
                                ForEach(screens, id: \.displayID) { scr in
                                    displayOptionRow(
                                        title: scr.localizedName.isEmpty ? "Display \(scr.displayID)" : scr.localizedName,
                                        displayID: scr.displayID
                                    )
                                }
                            }
                        }
                    }

                    // SECTION 3: Set it and forget it
                    sectionCard {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                Text("Lock screen player")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Toggle("", isOn: $settings.lockScreenPlayerEnabled)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .labelsHidden()
                            }

                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Keep screen awake")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.white.opacity(0.92))
                                    Text("While music is playing")
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.45))
                                }
                                Spacer()
                                Toggle("", isOn: $settings.keepScreenAwake)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .labelsHidden()
                            }

                            HStack {
                                Text("Show in Dock")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.white.opacity(0.92))
                                Spacer()
                                Toggle("", isOn: $settings.showInDock)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .labelsHidden()
                            }

                            Divider().overlay(Color.white.opacity(0.08))

                            HStack {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(audio.status == .running ? Color.green : Color.orange)
                                        .frame(width: 7, height: 7)
                                    Text("Version 1.2 (Personal)")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(.white.opacity(0.5))
                                }
                                Spacer()
                                Button("Quit Lumn", action: onQuit)
                                    .font(.system(size: 12, weight: .medium))
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 318, height: 590)
        .background(Color(red: 0.08, green: 0.08, blue: 0.10))
        .preferredColorScheme(.dark)
        .onAppear {
            screens = NSScreen.screens
        }
    }

    private var nowPlayingStrip: some View {
        HStack(spacing: 10) {
            if let art = media.artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                settings.effectivePrimary.swiftUIColor.opacity(0.6),
                                settings.effectiveSecondary.swiftUIColor.opacity(0.6)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 40, height: 40)
                    .overlay(Image(systemName: "music.note").foregroundColor(.white.opacity(0.85)))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(media.track.title.isEmpty ? "Nothing Playing" : media.track.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(media.track.artist.isEmpty ? "Apple Music & Spotify ready" : "\(media.track.artist) · \(media.track.source.rawValue)")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 6) {
                Button { media.togglePlayPause() } label: {
                    SymbolIcon(name: media.track.isPlaying ? "pause.fill" : "play.fill", size: 12, weight: .semibold, color: .white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)

                Button { media.nextTrack() } label: {
                    SymbolIcon(name: "forward.fill", size: 11, weight: .semibold, color: .white.opacity(0.85))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 0.8)
                )
        )
        .onTapGesture(perform: onOpenPlayer)
    }

    private var audioPermissionBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Enable System Audio for Beat Sync")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.orange)
            Text("Grant \"System Audio Recording Only\" in Privacy & Security so edge lights pulse to the beat.")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.7))
            HStack(spacing: 8) {
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.mini)
                Button("Retry") {
                    audio.restart()
                }
                .controlSize(.mini)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.orange.opacity(0.35), lineWidth: 0.8))
        )
    }

    private var automationPermissionBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Enable Automation for Music / Spotify")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.yellow)
            Text("Allow Lumn in Privacy & Security → Automation so it can read the current track immediately and control playback.")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.72))
            HStack(spacing: 8) {
                Button("Open Automation") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.mini)
                Button("Refresh") {
                    media.pollNow()
                }
                .controlSize(.mini)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.yellow.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.yellow.opacity(0.35), lineWidth: 0.8))
        )
    }

    private func displayOptionRow(title: String, displayID: UInt32) -> some View {
        let selected = settings.selectedDisplayID == displayID
        return Button {
            settings.selectedDisplayID = displayID
        } label: {
            HStack(spacing: 8) {
                SymbolIcon(
                    name: displayID == 0 ? "display.2" : "display",
                    size: 12,
                    weight: .medium,
                    color: selected ? Color.accentColor : .white.opacity(0.65)
                )
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                Spacer()
                if selected {
                    SymbolIcon(name: "checkmark", size: 11, weight: .bold, color: Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(selected ? Color.accentColor : Color.white.opacity(0.08), lineWidth: selected ? 1.2 : 0.8)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                    )
            )
    }
}

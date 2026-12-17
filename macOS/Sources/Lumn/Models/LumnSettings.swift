import SwiftUI
import AppKit

enum GradientStyle: String, CaseIterable, Identifiable, Codable {
    case twoColors = "2 Colors"
    case oneColor = "1 Color"
    var id: String { rawValue }
}

enum AnimationStyle: String, CaseIterable, Identifiable, Codable {
    case musicSync = "Music Sync"
    case breathing = "Breathing"
    case still = "Still"
    var id: String { rawValue }
}

enum DisplaySelection: Equatable, Hashable {
    case all
    case specific(CGDirectDisplayID)
}

struct HSVColor: Codable, Equatable {
    var hue: Double        // 0...1
    var saturation: Double // 0...1
    var brightness: Double // 0...1

    var nsColor: NSColor {
        NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1.0)
            .usingColorSpace(.sRGB) ?? .systemPink
    }

    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }

    var simdRGB: SIMD3<Float> {
        let c = nsColor
        return SIMD3<Float>(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent))
    }

    static func from(nsColor: NSColor) -> HSVColor {
        let c = nsColor.usingColorSpace(.sRGB) ?? .systemPink
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return HSVColor(hue: Double(h), saturation: Double(s), brightness: Double(b))
    }
}

@MainActor
final class LumnSettings: ObservableObject {
    static let shared = LumnSettings()

    private let defaults = UserDefaults.standard

    // Master toggle
    @Published var isGlowEnabled: Bool {
        didSet { defaults.set(isGlowEnabled, forKey: "isGlowEnabled") }
    }

    // Shape the light
    @Published var gradientStyle: GradientStyle {
        didSet { defaults.set(gradientStyle.rawValue, forKey: "gradientStyle") }
    }
    @Published var animationStyle: AnimationStyle {
        didSet { defaults.set(animationStyle.rawValue, forKey: "animationStyle") }
    }
    @Published var notchCompatibility: Bool {
        didSet { defaults.set(notchCompatibility, forKey: "notchCompatibility") }
    }
    @Published var thickness: Double {
        didSet { defaults.set(thickness, forKey: "thickness") }
    }
    @Published var glowIntensity: Double {
        didSet { defaults.set(glowIntensity, forKey: "glowIntensity") }
    }

    // Pick the colors
    @Published var overrideAlbumColor: Bool {
        didSet { defaults.set(overrideAlbumColor, forKey: "overrideAlbumColor") }
    }
    @Published var customPrimary: HSVColor {
        didSet { saveHSV(customPrimary, forKey: "customPrimary") }
    }
    @Published var customSecondary: HSVColor {
        didSet { saveHSV(customSecondary, forKey: "customSecondary") }
    }
    @Published var selectedDisplayID: UInt32 { // 0 = All Displays
        didSet { defaults.set(Int(selectedDisplayID), forKey: "selectedDisplayID") }
    }

    // Album extracted colors (live)
    @Published var albumPrimary: HSVColor = HSVColor(hue: 0.78, saturation: 0.85, brightness: 0.95)
    @Published var albumSecondary: HSVColor = HSVColor(hue: 0.58, saturation: 0.88, brightness: 0.95)

    // Set it and forget it
    @Published var lockScreenPlayerEnabled: Bool {
        didSet { defaults.set(lockScreenPlayerEnabled, forKey: "lockScreenPlayerEnabled") }
    }
    @Published var keepScreenAwake: Bool {
        didSet { defaults.set(keepScreenAwake, forKey: "keepScreenAwake") }
    }
    @Published var showInDock: Bool {
        didSet {
            defaults.set(showInDock, forKey: "showInDock")
            applyDockPolicy()
        }
    }

    // Player UI preferences
    @Published var fullBleedArtwork: Bool {
        didSet { defaults.set(fullBleedArtwork, forKey: "fullBleedArtwork") }
    }
    @Published var showLyrics: Bool {
        didSet { defaults.set(showLyrics, forKey: "showLyrics") }
    }
    @Published var lyricsOffsetMs: Int {
        didSet { defaults.set(lyricsOffsetMs, forKey: "lyricsOffsetMs") }
    }

    var effectivePrimary: HSVColor {
        overrideAlbumColor ? customPrimary : albumPrimary
    }

    var effectiveSecondary: HSVColor {
        overrideAlbumColor ? customSecondary : albumSecondary
    }

    private init() {
        self.isGlowEnabled = defaults.object(forKey: "isGlowEnabled") as? Bool ?? true
        self.gradientStyle = GradientStyle(rawValue: defaults.string(forKey: "gradientStyle") ?? "") ?? .twoColors
        self.animationStyle = AnimationStyle(rawValue: defaults.string(forKey: "animationStyle") ?? "") ?? .musicSync
        self.notchCompatibility = defaults.object(forKey: "notchCompatibility") as? Bool ?? false
        self.thickness = defaults.object(forKey: "thickness") as? Double ?? 0.52
        self.glowIntensity = defaults.object(forKey: "glowIntensity") as? Double ?? 0.88
        self.overrideAlbumColor = defaults.object(forKey: "overrideAlbumColor") as? Bool ?? false
        self.customPrimary = Self.loadHSV(from: defaults, key: "customPrimary") ?? HSVColor(hue: 0.94, saturation: 0.82, brightness: 0.98)
        self.customSecondary = Self.loadHSV(from: defaults, key: "customSecondary") ?? HSVColor(hue: 0.54, saturation: 0.85, brightness: 0.96)
        self.selectedDisplayID = UInt32(defaults.integer(forKey: "selectedDisplayID"))
        self.lockScreenPlayerEnabled = defaults.object(forKey: "lockScreenPlayerEnabled") as? Bool ?? true
        self.keepScreenAwake = defaults.object(forKey: "keepScreenAwake") as? Bool ?? false
        self.showInDock = defaults.object(forKey: "showInDock") as? Bool ?? false
        self.fullBleedArtwork = defaults.object(forKey: "fullBleedArtwork") as? Bool ?? false
        self.showLyrics = defaults.object(forKey: "showLyrics") as? Bool ?? false
        self.lyricsOffsetMs = defaults.object(forKey: "lyricsOffsetMs") as? Int ?? 0
    }

    func applyDockPolicy() {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    private func saveHSV(_ value: HSVColor, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadHSV(from defaults: UserDefaults, key: String) -> HSVColor? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HSVColor.self, from: data)
    }
}

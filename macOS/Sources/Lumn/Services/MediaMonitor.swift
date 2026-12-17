import AppKit
import Combine
import CoreAudio

enum MusicSource: String {
    case appleMusic = "Apple Music"
    case spotify = "Spotify"
    case none = "None"
}

struct TrackInfo: Equatable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var duration: TimeInterval = 0
    var position: TimeInterval = 0
    var isPlaying: Bool = false
    var shuffle: Bool = false
    var repeatEnabled: Bool = false
    var artworkURL: String = ""
    var source: MusicSource = .none

    var trackKey: String {
        "\(source.rawValue)|\(artist)|\(title)|\(album)"
    }
}

/// Monitors Apple Music and Spotify in real time using:
/// 1) Distributed Notifications (zero-permission instant track info from userInfo!)
/// 2) Resilient /usr/bin/osascript queries with per-property try/catch & timeout
/// Extracts album artwork & dominant colors, fetches synced lyrics, and provides playback & volume controls.
@MainActor
final class MediaMonitor: ObservableObject {
    static let shared = MediaMonitor()

    @Published private(set) var track = TrackInfo()
    @Published private(set) var artwork: NSImage?
    @Published private(set) var lyricsState: LyricsState = .idle
    @Published private(set) var automationPermissionNeeded: Bool = false
    @Published var systemVolume: Double = 0.5 // 0...1

    private var lastTrackKey: String = ""
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private let scriptQueue = DispatchQueue(label: "xyz.lumn.applescript", qos: .utility)
    private var isPolling = false
    private var lyricsTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?

    private init() {
        setupDistributedNotifications()
        refreshSystemVolume()
    }

    func start() {
        pollNow()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollNow()
            }
        }

        // Smooth 0.2s playback clock interpolation for ultra-smooth synced lyrics
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.track.isPlaying else { return }
                let nextPos = self.track.position + 0.2
                if self.track.duration > 0 {
                    self.track.position = min(self.track.duration, nextPos)
                } else {
                    self.track.position = nextPos
                }
            }
        }
    }

    func stop() {
        pollTimer?.invalidate()
        tickTimer?.invalidate()
    }

    private func setupDistributedNotifications() {
        let dnc = DistributedNotificationCenter.default()

        dnc.addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            Task { @MainActor in
                self?.handleAppleMusicNotification(info)
                self?.pollNow()
            }
        }

        dnc.addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            Task { @MainActor in
                self?.handleSpotifyNotification(info)
                self?.pollNow()
            }
        }
    }

    private func handleAppleMusicNotification(_ userInfo: [AnyHashable: Any]?) {
        guard let info = userInfo else { return }
        let stateStr = (info["Player State"] as? String ?? "").lowercased()
        let name = info["Name"] as? String ?? ""
        let artist = info["Artist"] as? String ?? ""
        let album = info["Album"] as? String ?? ""
        let totalTimeMs = (info["Total Time"] as? NSNumber)?.doubleValue ?? 0

        guard !name.isEmpty else { return }

        var updated = track
        let isNewTrack = (name != track.title || artist != track.artist || track.source != .appleMusic)
        updated.title = name
        updated.artist = artist
        updated.album = album
        updated.duration = totalTimeMs > 0 ? totalTimeMs / 1000.0 : updated.duration
        if isNewTrack {
            updated.position = 0
        }
        updated.isPlaying = (stateStr == "playing")
        updated.source = .appleMusic

        applyFetchedTrack(updated)
    }

    private func handleSpotifyNotification(_ userInfo: [AnyHashable: Any]?) {
        guard let info = userInfo else { return }
        let stateStr = (info["Player State"] as? String ?? "").lowercased()
        let name = info["Name"] as? String ?? ""
        let artist = info["Artist"] as? String ?? ""
        let album = info["Album"] as? String ?? ""
        let durationVal = (info["Duration"] as? NSNumber)?.doubleValue ?? 0
        let posVal = (info["Playback Position"] as? NSNumber)?.doubleValue

        guard !name.isEmpty else { return }

        var updated = track
        updated.title = name
        updated.artist = artist
        updated.album = album
        updated.duration = durationVal > 1000 ? durationVal / 1000.0 : durationVal
        if let p = posVal {
            updated.position = p
        }
        updated.isPlaying = (stateStr == "playing")
        updated.source = .spotify

        applyFetchedTrack(updated)
    }

    func pollNow() {
        guard !isPolling else { return }
        isPolling = true

        scriptQueue.async { [weak self] in
            let (fetched, denied) = Self.queryActivePlayer()
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.isPolling = false
                if denied {
                    self.automationPermissionNeeded = true
                } else if fetched != nil {
                    self.automationPermissionNeeded = false
                }
                if let valid = fetched {
                    self.applyFetchedTrack(valid)
                }
            }
        }
    }

    private func applyFetchedTrack(_ fetched: TrackInfo) {
        self.track = fetched
        EdgeGlowWindowController.shared.setIsPlaying(fetched.isPlaying)

        let keepAwake = LumnSettings.shared.keepScreenAwake && fetched.isPlaying
        SleepAssertionManager.shared.update(shouldKeepAwake: keepAwake)

        if fetched.source == .none || fetched.title.isEmpty {
            return
        }

        if fetched.trackKey != lastTrackKey {
            lastTrackKey = fetched.trackKey
            fetchArtwork(for: fetched)
            fetchLyrics(for: fetched)
        }
    }

    // MARK: - Resilient AppleScript Queries (Apple Music & Spotify)

    nonisolated private static func isAppRunning(bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    nonisolated private static func queryActivePlayer() -> (TrackInfo?, Bool) {
        let musicRunning = isAppRunning(bundleID: "com.apple.Music")
        let spotifyRunning = isAppRunning(bundleID: "com.spotify.client")

        var musicInfo: TrackInfo?
        var spotifyInfo: TrackInfo?
        var anyDenied = false

        if spotifyRunning {
            let res = querySpotify()
            spotifyInfo = res.0
            anyDenied = anyDenied || res.1
        }
        if musicRunning {
            let res = queryAppleMusic()
            musicInfo = res.0
            anyDenied = anyDenied || res.1
        }

        if let s = spotifyInfo, s.isPlaying { return (s, false) }
        if let m = musicInfo, m.isPlaying { return (m, false) }
        if let m = musicInfo, !m.title.isEmpty { return (m, false) }
        if let s = spotifyInfo, !s.title.isEmpty { return (s, false) }

        return (nil, anyDenied)
    }

    nonisolated private static func querySpotify() -> (TrackInfo?, Bool) {
        let script = """
        tell application "Spotify"
            set st to (player state as string)
            if st is "stopped" then return ""
            set tName to ""
            set tArtist to ""
            set tAlbum to ""
            set tDur to 0
            set tPos to 0
            set tArt to ""
            set tShuf to false
            set tRep to false
            try
                set tName to name of current track
            end try
            try
                set tArtist to artist of current track
            end try
            try
                set tAlbum to album of current track
            end try
            try
                set tDur to (duration of current track) / 1000.0
            end try
            try
                set tPos to player position
            end try
            try
                set tArt to artwork url of current track
            end try
            try
                set tShuf to shuffling
            end try
            try
                set tRep to repeating
            end try
            return st & "|||" & tName & "|||" & tArtist & "|||" & tAlbum & "|||" & tDur & "|||" & tPos & "|||" & tArt & "|||" & tShuf & "|||" & tRep
        end tell
        """
        let (output, denied) = runOSAScript(script)
        guard let output, !output.isEmpty else { return (nil, denied) }
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 9, !parts[1].isEmpty else { return (nil, denied) }

        let info = TrackInfo(
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            duration: Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0,
            position: Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0,
            isPlaying: parts[0].lowercased() == "playing",
            shuffle: parts[7].lowercased() == "true",
            repeatEnabled: parts[8].lowercased() == "true",
            artworkURL: parts[6],
            source: .spotify
        )
        return (info, false)
    }

    nonisolated private static func queryAppleMusic() -> (TrackInfo?, Bool) {
        let script = """
        tell application "Music"
            set st to (player state as string)
            if st is "stopped" then return ""
            set tName to ""
            set tArtist to ""
            set tAlbum to ""
            set tDur to 0
            set tPos to 0
            set tShuf to false
            set tRep to "off"
            try
                set tName to name of current track
            end try
            try
                set tArtist to artist of current track
            end try
            try
                set tAlbum to album of current track
            end try
            try
                set tDur to duration of current track
            end try
            try
                set tPos to player position
            end try
            try
                set tShuf to shuffle enabled
            end try
            try
                set tRep to (song repeat as string)
            end try
            return st & "|||" & tName & "|||" & tArtist & "|||" & tAlbum & "|||" & tDur & "|||" & tPos & "|||" & tShuf & "|||" & tRep
        end tell
        """
        let (output, denied) = runOSAScript(script)
        guard let output, !output.isEmpty else { return (nil, denied) }
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 8, !parts[1].isEmpty else { return (nil, denied) }

        let info = TrackInfo(
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            duration: Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0,
            position: Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0,
            isPlaying: parts[0].lowercased() == "playing",
            shuffle: parts[6].lowercased() == "true",
            repeatEnabled: parts[7].lowercased() != "off",
            artworkURL: "",
            source: .appleMusic
        )
        return (info, false)
    }

    /// Runs AppleScript via `/usr/bin/osascript` (thread-safe, with timeout, detects TCC -1743).
    nonisolated private static func runOSAScript(_ source: String, timeout: TimeInterval = 2.5) -> (String?, Bool) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (nil, false)
        }

        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }

        if sem.wait(timeout: .now() + timeout) == .timedOut {
            proc.terminate()
            return (nil, false)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        let errStr = String(data: errData, encoding: .utf8) ?? ""
        let denied = errStr.contains("-1743") || errStr.localizedCaseInsensitiveContains("not authorized")

        guard proc.terminationStatus == 0 else {
            return (nil, denied)
        }
        let outStr = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (outStr, false)
    }

    // MARK: - Artwork & Color Extraction

    private func fetchArtwork(for info: TrackInfo) {
        artworkTask?.cancel()
        artworkTask = Task {
            var loadedImage: NSImage?

            // 1. Spotify direct artwork URL
            if info.source == .spotify, let url = URL(string: info.artworkURL), !info.artworkURL.isEmpty {
                if let (data, _) = try? await URLSession.shared.data(from: url) {
                    loadedImage = NSImage(data: data)
                }
            }

            // 2. High-resolution iTunes Search API (fast, crisp 1000x1000, zero Automation needed!)
            if loadedImage == nil {
                loadedImage = await fetchITunesArtwork(title: info.title, artist: info.artist, album: info.album)
            }

            // 3. Fallback: Apple Music embedded artwork via NSAppleScript on main actor
            if loadedImage == nil, info.source == .appleMusic {
                loadedImage = fetchAppleMusicEmbeddedArtwork()
            }

            guard !Task.isCancelled else { return }

            if let img = loadedImage {
                self.artwork = img
                let colors = ArtworkColorExtractor.extractColors(from: img)
                LumnSettings.shared.albumPrimary = colors.primary
                LumnSettings.shared.albumSecondary = colors.secondary
            }
        }
    }

    private func fetchAppleMusicEmbeddedArtwork() -> NSImage? {
        let script = """
        tell application "Music"
            if (count of artworks of current track) > 0 then
                return raw data of artwork 1 of current track
            end if
        end tell
        """
        var error: NSDictionary?
        if let appleScript = NSAppleScript(source: script) {
            let desc = appleScript.executeAndReturnError(&error)
            if error == nil, desc.data.count > 100, let img = NSImage(data: desc.data) {
                return img
            }
        }
        return nil
    }

    private func fetchITunesArtwork(title: String, artist: String, album: String) async -> NSImage? {
        struct ITunesResponse: Decodable {
            struct Item: Decodable { let artworkUrl100: String? }
            let results: [Item]
        }

        let term = "\(artist) \(title)"
        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "3")
        ]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(ITunesResponse.self, from: data),
              let rawURL = decoded.results.first?.artworkUrl100 else {
            return nil
        }

        let highRes = rawURL.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
        guard let imgURL = URL(string: highRes),
              let (imgData, _) = try? await URLSession.shared.data(from: imgURL) else {
            return nil
        }
        return NSImage(data: imgData)
    }

    // MARK: - Synced Lyrics

    private func fetchLyrics(for info: TrackInfo) {
        lyricsTask?.cancel()
        lyricsState = .loading
        lyricsTask = Task {
            let result = await LyricsService.shared.fetchLyrics(
                title: info.title,
                artist: info.artist,
                album: info.album,
                duration: info.duration
            )
            guard !Task.isCancelled else { return }
            self.lyricsState = result
        }
    }

    // MARK: - Playback Controls (Apple Music & Spotify)

    private var activeAppName: String? {
        switch track.source {
        case .appleMusic: return "Music"
        case .spotify: return "Spotify"
        case .none:
            if Self.isAppRunning(bundleID: "com.apple.Music") { return "Music" }
            if Self.isAppRunning(bundleID: "com.spotify.client") { return "Spotify" }
            return nil
        }
    }

    private func runControl(_ script: String) {
        scriptQueue.async { [weak self] in
            _ = Self.runOSAScript(script)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self?.pollNow()
            }
        }
    }

    func togglePlayPause() {
        guard let app = activeAppName else { return }
        runControl("tell application \"\(app)\" to playpause")
    }

    func nextTrack() {
        guard let app = activeAppName else { return }
        runControl("tell application \"\(app)\" to next track")
    }

    func previousTrack() {
        guard let app = activeAppName else { return }
        runControl("tell application \"\(app)\" to previous track")
    }

    func seek(by delta: TimeInterval) {
        guard let app = activeAppName else { return }
        let target = max(0, min(track.duration > 0 ? track.duration : 9999, track.position + delta))
        track.position = target
        runControl("tell application \"\(app)\" to set player position to \(target)")
    }

    func toggleShuffle() {
        guard let app = activeAppName else { return }
        if app == "Music" {
            runControl("tell application \"Music\" to set shuffle enabled to (not shuffle enabled)")
        } else {
            runControl("tell application \"Spotify\" to set shuffling to (not shuffling)")
        }
    }

    func toggleRepeat() {
        guard let app = activeAppName else { return }
        if app == "Music" {
            runControl("""
            tell application "Music"
                if song repeat is off then
                    set song repeat to all
                else
                    set song repeat to off
                end if
            end tell
            """)
        } else {
            runControl("tell application \"Spotify\" to set repeating to (not repeating)")
        }
    }

    // MARK: - System Volume

    func refreshSystemVolume() {
        scriptQueue.async { [weak self] in
            let (out, _) = Self.runOSAScript("output volume of (get volume settings)")
            if let out, let val = Double(out) {
                DispatchQueue.main.async {
                    self?.systemVolume = max(0, min(1, val / 100.0))
                }
            }
        }
    }

    func setSystemVolume(_ value: Double) {
        let clamped = max(0, min(1, value))
        systemVolume = clamped
        let pct = Int((clamped * 100).rounded())
        scriptQueue.async {
            _ = Self.runOSAScript("set volume output volume \(pct)")
        }
    }
}

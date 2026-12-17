import AppKit
import MetalKit
import Combine

/// Renders the GPU-accelerated ambient edge light inside a single borderless overlay window.
final class EdgeGlowRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private weak var screen: NSScreen?

    private var lastFrameTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var targetOrbitAngle: Float = 0.0
    private var currentOrbitAngle: Float = 0.0
    private var orbitVelocity: Float = 0.0
    private var prevBeatPulse: Float = 0.0
    private var renderBass: Float = 0.0
    private var renderMid: Float = 0.0
    private var renderBeat: Float = 0.0
    private var currentPrimary = SIMD3<Float>(0.98, 0.25, 0.55)
    private var currentSecondary = SIMD3<Float>(0.25, 0.45, 0.98)
    private var currentOpacity: Float = 0.0

    // Cached state updated from main actor
    var isPlaying: Bool = false

    init?(mtkView: MTKView, screen: NSScreen) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }
        self.device = device
        self.commandQueue = queue
        self.screen = screen

        do {
            let library = try device.makeLibrary(source: EdgeGlowShaderSource.msl, options: nil)
            guard let vertexFn = library.makeFunction(name: "lumn_vertex"),
                  let fragmentFn = library.makeFunction(name: "lumn_fragment") else {
                return nil
            }

            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFn
            desc.fragmentFunction = fragmentFn
            desc.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = false

            self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            NSLog("Lumn Metal shader compile error: \(error)")
            return nil
        }

        super.init()

        mtkView.device = device
        mtkView.delegate = self
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mtkView.framebufferOnly = true
        mtkView.preferredFramesPerSecond = 60
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        mtkView.layer?.isOpaque = false
        mtkView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmdBuffer = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuffer.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }

        let settings = MainActor.assumeIsolated { LumnSettings.shared }
        let isEnabled = MainActor.assumeIsolated { settings.isGlowEnabled }
        let targetPrimary = MainActor.assumeIsolated { settings.effectivePrimary.simdRGB }
        let targetSecondary = MainActor.assumeIsolated { settings.effectiveSecondary.simdRGB }
        let thickness = MainActor.assumeIsolated { Float(settings.thickness) }
        let glow = MainActor.assumeIsolated { Float(settings.glowIntensity) }
        let twoColors: Float = MainActor.assumeIsolated { settings.gradientStyle == .twoColors ? 1.0 : 0.0 }
        let animMode: Float = MainActor.assumeIsolated {
            switch settings.animationStyle {
            case .musicSync: return 0.0
            case .breathing: return 1.0
            case .still: return 2.0
            }
        }
        let notchEnabled: Float = MainActor.assumeIsolated { settings.notchCompatibility ? 1.0 : 0.0 }

        // Smooth color crossfade
        let colorLerp: Float = 0.06
        currentPrimary += (targetPrimary - currentPrimary) * colorLerp
        currentSecondary += (targetSecondary - currentSecondary) * colorLerp

        // Audio metrics
        let audio = SystemAudioTapEngine.shared.currentMetrics

        // Determine target opacity (rest softly if disabled)
        let targetOpacity: Float
        if !isEnabled {
            targetOpacity = 0.0
        } else if animMode < 0.5 {
            // In Music Sync mode, gently dim to a subtle ambient halo when silent/paused, full power when audio is active or playing
            targetOpacity = (audio.isAudioActive || isPlaying) ? 1.0 : 0.55
        } else {
            targetOpacity = 1.0
        }
        currentOpacity += (targetOpacity - currentOpacity) * 0.08

        // Notch geometry if screen has top safe area
        var notchW: Float = 0.14
        var notchH: Float = 0.032
        if let scr = screen {
            let topInset = scr.safeAreaInsets.top
            if topInset > 0, scr.frame.height > 0 {
                notchH = Float(topInset / scr.frame.height)
            }
            if let leftRect = scr.auxiliaryTopLeftArea,
               let rightRect = scr.auxiliaryTopRightArea,
               scr.frame.width > 0 {
                let gap = max(0, rightRect.minX - leftRect.maxX)
                notchW = Float(gap / scr.frame.width)
            }
        }

        let now = CFAbsoluteTimeGetCurrent()
        let dt = Float(min(0.05, max(0.001, now - lastFrameTime)))
        lastFrameTime = now

        // Smooth 60fps audio interpolation for silky liquid motion
        renderBass += (audio.bass - renderBass) * min(1.0, dt * 10.0)
        renderMid += (audio.mid - renderMid) * min(1.0, dt * 8.0)
        renderBeat += (audio.beatPulse - renderBeat) * min(1.0, dt * 12.0)

        // Beat-driven ease-in-out orbiting rotation:
        // Every musical beat smoothly whips the glowing arc forward around the next corner
        // with a critically-damped spring (silk ease-in-out), plus gentle drift between beats.
        if animMode < 0.5 {
            // Detect rising edge of a beat onset
            let beatRise = audio.beatPulse - prevBeatPulse
            prevBeatPulse = audio.beatPulse
            if beatRise > 0.12 && audio.beatPulse > 0.35 {
                // Advance target by ~105 degrees per beat so the light dances corner-to-corner on the BPM!
                targetOrbitAngle += 1.65 + audio.beatPulse * 0.55
            }
            // Gentle continuous drift while audio is playing (even on mellow/ambient passages)
            let driftRate: Float = audio.isAudioActive ? (0.35 + renderBass * 0.85) : 0.28
            targetOrbitAngle += dt * driftRate

            // Smooth spring-damper chasing targetOrbitAngle -> genuine ease-in-out momentum!
            let stiffness: Float = 14.0
            let damping: Float = 6.2
            let force = (targetOrbitAngle - currentOrbitAngle) * stiffness - orbitVelocity * damping
            orbitVelocity += force * dt
            currentOrbitAngle += orbitVelocity * dt
        } else if animMode < 1.5 {
            // Breathing: calm continuous ease-in-out orbit
            targetOrbitAngle += dt * 1.1
            currentOrbitAngle = targetOrbitAngle + 0.35 * sinf(targetOrbitAngle * 2.0)
        } else {
            // Still
            currentOrbitAngle = 0.55
        }

        let easedOrbitPhase = currentOrbitAngle.truncatingRemainder(dividingBy: Float.pi * 2.0)

        var uniforms = GlowUniforms(
            resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            primaryColor: currentPrimary,
            secondaryColor: currentSecondary,
            phase: easedOrbitPhase,
            thickness: thickness,
            glowIntensity: glow,
            audioBass: renderBass,
            audioMid: renderMid,
            beatPulse: renderBeat,
            twoColors: twoColors,
            animationMode: animMode,
            notchEnabled: notchEnabled,
            notchWidthNorm: notchW,
            notchHeightNorm: notchH,
            masterOpacity: currentOpacity
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<GlowUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        cmdBuffer.present(drawable)
        cmdBuffer.commit()
    }
}

/// Manages transparent, click-through overlay windows across one or all connected displays.
@MainActor
final class EdgeGlowWindowController {
    static let shared = EdgeGlowWindowController()

    private struct OverlayEntry {
        let window: NSWindow
        let mtkView: MTKView
        let renderer: EdgeGlowRenderer
    }

    private var entries: [CGDirectDisplayID: OverlayEntry] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var isPlaying = false

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildOverlays()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.setPaused(true)
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.setPaused(false)
            }
        }

        LumnSettings.shared.$selectedDisplayID
            .sink { [weak self] _ in
                self?.rebuildOverlays()
            }
            .store(in: &cancellables)

        LumnSettings.shared.$isGlowEnabled
            .sink { [weak self] enabled in
                self?.updateVisibility(enabled: enabled)
            }
            .store(in: &cancellables)
    }

    func start() {
        rebuildOverlays()
    }

    func setIsPlaying(_ playing: Bool) {
        self.isPlaying = playing
        for entry in entries.values {
            entry.renderer.isPlaying = playing
        }
    }

    func setPaused(_ paused: Bool) {
        for entry in entries.values {
            entry.mtkView.isPaused = paused
        }
    }

    private func updateVisibility(enabled: Bool) {
        for entry in entries.values {
            if enabled {
                entry.window.orderFrontRegardless()
                entry.mtkView.isPaused = false
            } else {
                entry.mtkView.isPaused = true
                entry.window.orderOut(nil)
            }
        }
    }

    func rebuildOverlays() {
        // Close existing
        for entry in entries.values {
            entry.mtkView.isPaused = true
            entry.window.orderOut(nil)
            entry.window.close()
        }
        entries.removeAll()

        let selectedID = LumnSettings.shared.selectedDisplayID
        let screens = NSScreen.screens

        let targetScreens: [NSScreen]
        if selectedID == 0 {
            targetScreens = screens
        } else if let match = screens.first(where: { $0.displayID == selectedID }) {
            targetScreens = [match]
        } else if let main = NSScreen.main ?? screens.first {
            targetScreens = [main]
        } else {
            targetScreens = []
        }

        for screen in targetScreens {
            createOverlay(for: screen)
        }
        updateVisibility(enabled: LumnSettings.shared.isGlowEnabled)
    }

    private func createOverlay(for screen: NSScreen) {
        let frame = screen.frame
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        window.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        window.isReleasedWhenClosed = false

        let mtkView = MTKView(frame: NSRect(origin: .zero, size: frame.size))
        mtkView.autoresizingMask = [.width, .height]

        guard let renderer = EdgeGlowRenderer(mtkView: mtkView, screen: screen) else { return }
        renderer.isPlaying = self.isPlaying

        window.contentView = mtkView
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()

        entries[screen.displayID] = OverlayEntry(window: window, mtkView: mtkView, renderer: renderer)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

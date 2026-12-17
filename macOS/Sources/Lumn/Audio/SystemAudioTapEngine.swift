import Foundation
import CoreAudio
import AudioToolbox
import Accelerate
import os

struct AudioMetrics: Sendable {
    var bass: Float = 0       // 0...1
    var mid: Float = 0        // 0...1
    var treble: Float = 0     // 0...1
    var level: Float = 0      // 0...1
    var beatPulse: Float = 0  // 0...1 smooth BPM-paced kick/beat pulse
    var isAudioActive: Bool = false
}

enum AudioTapStatus: Equatable {
    case inactive
    case running
    case permissionRequired
    case error(String)

    var label: String {
        switch self {
        case .inactive: return "Idle"
        case .running: return "Listening to System Audio"
        case .permissionRequired: return "System Audio Permission Needed"
        case .error(let msg): return "Audio Error: \(msg)"
        }
    }
}

/// Captures system audio output locally on-device using macOS 14.2+ CoreAudio Process Tap
/// and runs a vDSP FFT with musical BPM-paced onset detection (refractory cooldown + silky envelope).
final class SystemAudioTapEngine: ObservableObject, @unchecked Sendable {
    static let shared = SystemAudioTapEngine()

    @Published private(set) var status: AudioTapStatus = .inactive

    private var lock = os_unfair_lock_s()
    private var _metrics = AudioMetrics()

    var currentMetrics: AudioMetrics {
        os_unfair_lock_lock(&lock)
        let copy = _metrics
        os_unfair_lock_unlock(&lock)
        return copy
    }

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var isStarted = false

    // FFT buffers (1024-sample Hann window for cleaner low-end bass resolution)
    private let fftSize = 1024
    private let log2n: vDSP_Length = 10
    private var fftSetup: FFTSetup?
    private var window: [Float]
    private var ringBuffer: [Float]
    private var ringWriteIndex = 0
    private var sampleRate: Double = 48000.0

    // Musical beat / envelope state
    private var smoothBass: Float = 0
    private var smoothMid: Float = 0
    private var smoothTreble: Float = 0
    private var smoothLevel: Float = 0
    private var bassHistory: [Float] = Array(repeating: 0, count: 48)
    private var bassHistoryIdx = 0
    private var beatTarget: Float = 0
    private var beatPulse: Float = 0
    private var lastBeatTime: CFAbsoluteTime = 0
    private var lastAnalyzeTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var silenceFrames = 0

    private let queue = DispatchQueue(label: "xyz.lumn.audiotap", qos: .userInteractive)

    private init() {
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&self.window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        self.ringBuffer = [Float](repeating: 0, count: fftSize)
    }

    deinit {
        stop()
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    func start() {
        queue.async { [weak self] in
            self?.startInternal()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopInternal()
        }
    }

    func restart() {
        queue.async { [weak self] in
            self?.stopInternal()
            self?.startInternal()
        }
    }

    private func setStatus(_ newStatus: AudioTapStatus) {
        DispatchQueue.main.async { [weak self] in
            self?.status = newStatus
        }
    }

    private func startInternal() {
        guard !isStarted else { return }

        let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tapDesc.name = "Lumn Ambient Audio Tap"
        tapDesc.isPrivate = true
        tapDesc.muteBehavior = .unmuted

        var newTapID: AudioObjectID = kAudioObjectUnknown
        let tapErr = AudioHardwareCreateProcessTap(tapDesc, &newTapID)
        guard tapErr == noErr, newTapID != kAudioObjectUnknown else {
            setStatus(.permissionRequired)
            return
        }
        self.tapID = newTapID

        var tapUID: Unmanaged<CFString>?
        var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var uidAddress = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let uidErr = AudioObjectGetPropertyData(newTapID, &uidAddress, 0, nil, &uidSize, &tapUID)
        guard uidErr == noErr, let uidCF = tapUID?.takeRetainedValue() else {
            cleanupTap()
            setStatus(.error("Could not read tap UID"))
            return
        }
        let tapUIDString = uidCF as String

        let aggUID = "xyz.lumn.aggregate.\(UUID().uuidString)"
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "Lumn Tap Device",
            kAudioAggregateDeviceUIDKey as String: aggUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapUIDKey as String: tapUIDString,
                    kAudioSubTapDriftCompensationKey as String: true
                ]
            ]
        ]

        var newAggID: AudioObjectID = kAudioObjectUnknown
        let aggErr = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID)
        guard aggErr == noErr, newAggID != kAudioObjectUnknown else {
            cleanupTap()
            setStatus(.error("Aggregate device failed (\(aggErr))"))
            return
        }
        self.aggregateDeviceID = newAggID

        var sr: Float64 = 48000.0
        var srSize = UInt32(MemoryLayout<Float64>.size)
        var srAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(newAggID, &srAddress, 0, nil, &srSize, &sr) == noErr, sr > 8000 {
            self.sampleRate = sr
        }

        var newIOProcID: AudioDeviceIOProcID?
        let ioErr = AudioDeviceCreateIOProcIDWithBlock(&newIOProcID, newAggID, nil) { [weak self] _, inInputData, _, _, _ in
            self?.processAudioBufferList(inInputData)
        }
        guard ioErr == noErr, let procID = newIOProcID else {
            cleanupTap()
            setStatus(.error("IOProc failed (\(ioErr))"))
            return
        }
        self.ioProcID = procID

        let startErr = AudioDeviceStart(newAggID, procID)
        guard startErr == noErr else {
            cleanupTap()
            setStatus(.permissionRequired)
            return
        }

        isStarted = true
        setStatus(.running)
    }

    private func stopInternal() {
        isStarted = false
        cleanupTap()
        os_unfair_lock_lock(&lock)
        _metrics = AudioMetrics()
        os_unfair_lock_unlock(&lock)
        setStatus(.inactive)
    }

    private func cleanupTap() {
        if let proc = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateDeviceID, proc)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, proc)
            ioProcID = nil
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }

    private func processAudioBufferList(_ inputData: UnsafePointer<AudioBufferList>) {
        let bufferList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard let firstBuffer = bufferList.first, let mData = firstBuffer.mData else { return }

        let channels = max(1, Int(firstBuffer.mNumberChannels))
        let totalFloats = Int(firstBuffer.mDataByteSize) / MemoryLayout<Float>.size
        let frameCount = totalFloats / channels
        guard frameCount > 0 else { return }

        let samples = mData.assumingMemoryBound(to: Float.self)

        var sumSq: Float = 0
        for i in 0..<frameCount {
            let mono: Float = channels >= 2
                ? 0.5 * (samples[i * channels] + samples[i * channels + 1])
                : samples[i]
            sumSq += mono * mono
            ringBuffer[ringWriteIndex] = mono
            ringWriteIndex = (ringWriteIndex + 1) % fftSize
        }

        let rms = sqrtf(sumSq / Float(frameCount))
        if rms > 0.0008 {
            silenceFrames = 0
        } else {
            silenceFrames += 1
        }

        analyzeFFT(rms: rms, isActive: silenceFrames < 35)
    }

    private func analyzeFFT(rms: Float, isActive: Bool) {
        guard let fftSetup = fftSetup else { return }

        let now = CFAbsoluteTimeGetCurrent()
        let dt = Float(min(0.1, max(0.002, now - lastAnalyzeTime)))
        lastAnalyzeTime = now

        var windowed = [Float](repeating: 0, count: fftSize)
        for i in 0..<fftSize {
            let idx = (ringWriteIndex + i) % fftSize
            windowed[i] = ringBuffer[idx] * window[i]
        }

        let halfN = fftSize / 2
        var real = [Float](repeating: 0, count: halfN)
        var imag = [Float](repeating: 0, count: halfN)

        real.withUnsafeMutableBufferPointer { realPtr in
            imag.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                windowed.withUnsafeBufferPointer { winPtr in
                    winPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(halfN))
                    }
                }
                vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))

                var magnitudes = [Float](repeating: 0, count: halfN)
                vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(halfN))

                let binHz = Float(sampleRate) / Float(fftSize)
                let bassStart = max(1, Int(30.0 / binHz))
                let bassEnd = min(halfN - 1, Int(140.0 / binHz))   // focused kick/sub-bass band
                let midEnd = min(halfN - 1, Int(1600.0 / binHz))
                let trebleEnd = min(halfN - 1, Int(7000.0 / binHz))

                func bandEnergy(_ start: Int, _ end: Int, gain: Float) -> Float {
                    guard end > start else { return 0 }
                    var sum: Float = 0
                    for b in start..<end {
                        sum += sqrtf(magnitudes[b])
                    }
                    let avg = sum / Float(end - start)
                    return min(1.0, max(0.0, log1pf(avg * gain) / 3.0))
                }

                let rawBass = isActive ? bandEnergy(bassStart, bassEnd, gain: 0.35) : 0
                let rawMid = isActive ? bandEnergy(bassEnd, midEnd, gain: 0.55) : 0
                let rawTreble = isActive ? bandEnergy(midEnd, trebleEnd, gain: 0.85) : 0
                let rawLevel = isActive ? min(1.0, log1pf(rms * 12.0) / 2.0) : 0

                // Time-constant based smoothing (independent of IOProc buffer size!)
                // Smooth, musical envelopes — never jittery
                let bassAlpha = rawBass > smoothBass ? (1.0 - expf(-dt / 0.055)) : (1.0 - expf(-dt / 0.24))
                let midAlpha  = rawMid  > smoothMid  ? (1.0 - expf(-dt / 0.085)) : (1.0 - expf(-dt / 0.28))
                let trebAlpha = rawTreble > smoothTreble ? (1.0 - expf(-dt / 0.085)) : (1.0 - expf(-dt / 0.28))
                let lvlAlpha  = rawLevel > smoothLevel ? (1.0 - expf(-dt / 0.08)) : (1.0 - expf(-dt / 0.30))

                smoothBass += (rawBass - smoothBass) * bassAlpha
                smoothMid += (rawMid - smoothMid) * midAlpha
                smoothTreble += (rawTreble - smoothTreble) * trebAlpha
                smoothLevel += (rawLevel - smoothLevel) * lvlAlpha

                // Adaptive BPM-paced beat onset detection with 260ms refractory cooldown (~max 230 BPM)
                let avgBass = bassHistory.reduce(0, +) / Float(bassHistory.count)
                bassHistory[bassHistoryIdx] = rawBass
                bassHistoryIdx = (bassHistoryIdx + 1) % bassHistory.count

                let timeSinceBeat = now - lastBeatTime
                let flux = rawBass - avgBass * 1.24
                if isActive && timeSinceBeat > 0.26 && flux > 0.055 && rawBass > 0.22 {
                    beatTarget = min(1.0, 0.45 + flux * 2.6 + rawBass * 0.35)
                    lastBeatTime = now
                } else {
                    // Exponential decay of beat target (~280ms half-life)
                    beatTarget *= expf(-dt / 0.26)
                }

                // Smooth beatPulse toward beatTarget (soft 45ms attack, silky 240ms release)
                let pulseAlpha = beatTarget > beatPulse ? (1.0 - expf(-dt / 0.045)) : (1.0 - expf(-dt / 0.22))
                beatPulse += (beatTarget - beatPulse) * pulseAlpha

                let metrics = AudioMetrics(
                    bass: smoothBass,
                    mid: smoothMid,
                    treble: smoothTreble,
                    level: smoothLevel,
                    beatPulse: beatPulse,
                    isAudioActive: isActive
                )

                os_unfair_lock_lock(&lock)
                _metrics = metrics
                os_unfair_lock_unlock(&lock)
            }
        }
    }
}

using System.Diagnostics;
using NAudio.Dsp;
using NAudio.Wave;

namespace Lumn.Audio;

public struct AudioMetrics
{
    public float Bass;
    public float Mid;
    public float Treble;
    public float Level;
    public float BeatPulse;
    public bool IsAudioActive;
}

/// <summary>
/// Captures Windows system audio output locally via WASAPI Loopback (zero permissions required)
/// and runs a 1024-sample Hann-windowed FFT with musical BPM-paced beat onset detection.
/// </summary>
public sealed class WasapiBeatEngine : IDisposable
{
    public static WasapiBeatEngine Shared { get; } = new();

    private const int FftSize = 1024;
    private const int FftM = 10; // log2(1024)

    private readonly object _lock = new();
    private AudioMetrics _metrics;
    private WasapiLoopbackCapture? _capture;
    private readonly float[] _ringBuffer = new float[FftSize];
    private readonly float[] _window = new float[FftSize];
    private readonly float[] _bassHistory = new float[48];
    private int _ringIdx;
    private int _histIdx;
    private int _sampleRate = 48000;
    private int _silenceFrames;

    private float _smoothBass;
    private float _smoothMid;
    private float _smoothTreble;
    private float _smoothLevel;
    private float _beatTarget;
    private float _beatPulse;
    private readonly Stopwatch _clock = Stopwatch.StartNew();
    private double _lastBeatSec;
    private double _lastAnalyzeSec;

    public AudioMetrics CurrentMetrics
    {
        get { lock (_lock) { return _metrics; } }
    }

    private WasapiBeatEngine()
    {
        for (int i = 0; i < FftSize; i++)
        {
            _window[i] = (float)(0.5 * (1.0 - Math.Cos(2.0 * Math.PI * i / (FftSize - 1))));
        }
    }

    public void Start()
    {
        if (_capture != null) return;
        try
        {
            var cap = new WasapiLoopbackCapture();
            _sampleRate = cap.WaveFormat.SampleRate;
            cap.DataAvailable += OnDataAvailable;
            cap.RecordingStopped += (_, _) => { };
            cap.StartRecording();
            _capture = cap;
        }
        catch
        {
            // Fallback silently if no audio endpoint is active
        }
    }

    public void Stop()
    {
        if (_capture == null) return;
        try
        {
            _capture.StopRecording();
            _capture.Dispose();
        }
        catch { }
        _capture = null;
        lock (_lock) { _metrics = default; }
    }

    public void Dispose() => Stop();

    private void OnDataAvailable(object? sender, WaveInEventArgs e)
    {
        if (_capture == null || e.BytesRecorded <= 0) return;

        int channels = Math.Max(1, _capture.WaveFormat.Channels);
        int bytesPerSample = _capture.WaveFormat.BitsPerSample / 8;
        if (bytesPerSample != 4) return; // WASAPI loopback is IEEE 32-bit float

        int totalFloats = e.BytesRecorded / 4;
        int frames = totalFloats / channels;
        if (frames <= 0) return;

        double sumSq = 0;
        for (int i = 0; i < frames; i++)
        {
            float mono = 0;
            for (int ch = 0; ch < channels; ch++)
            {
                mono += BitConverter.ToSingle(e.Buffer, (i * channels + ch) * 4);
            }
            mono /= channels;
            sumSq += mono * mono;
            _ringBuffer[_ringIdx] = mono;
            _ringIdx = (_ringIdx + 1) % FftSize;
        }

        float rms = (float)Math.Sqrt(sumSq / frames);
        if (rms > 0.0008f) _silenceFrames = 0;
        else _silenceFrames++;

        AnalyzeFft(rms, _silenceFrames < 35);
    }

    private void AnalyzeFft(float rms, bool isActive)
    {
        double now = _clock.Elapsed.TotalSeconds;
        float dt = (float)Math.Clamp(now - _lastAnalyzeSec, 0.002, 0.1);
        _lastAnalyzeSec = now;

        var fft = new Complex[FftSize];
        for (int i = 0; i < FftSize; i++)
        {
            int idx = (_ringIdx + i) % FftSize;
            fft[i].X = _ringBuffer[idx] * _window[i];
            fft[i].Y = 0;
        }

        FastFourierTransform.FFT(true, FftM, fft);

        int halfN = FftSize / 2;
        float binHz = (float)_sampleRate / FftSize;
        int bassStart = Math.Max(1, (int)(30f / binHz));
        int bassEnd = Math.Min(halfN - 1, (int)(140f / binHz));
        int midEnd = Math.Min(halfN - 1, (int)(1600f / binHz));
        int trebEnd = Math.Min(halfN - 1, (int)(7000f / binHz));

        float BandEnergy(int start, int end, float gain)
        {
            if (end <= start) return 0f;
            float sum = 0f;
            for (int b = start; b < end; b++)
            {
                float mag = MathF.Sqrt(fft[b].X * fft[b].X + fft[b].Y * fft[b].Y);
                sum += mag;
            }
            float avg = sum / (end - start);
            return Math.Clamp(MathF.Log(1f + avg * gain * 60f) / 3.0f, 0f, 1f);
        }

        float rawBass = isActive ? BandEnergy(bassStart, bassEnd, 0.40f) : 0f;
        float rawMid = isActive ? BandEnergy(bassEnd, midEnd, 0.60f) : 0f;
        float rawTreble = isActive ? BandEnergy(midEnd, trebEnd, 0.90f) : 0f;
        float rawLevel = isActive ? Math.Clamp(MathF.Log(1f + rms * 12f) / 2.0f, 0f, 1f) : 0f;

        float bassA = rawBass > _smoothBass ? (1f - MathF.Exp(-dt / 0.055f)) : (1f - MathF.Exp(-dt / 0.24f));
        float midA = rawMid > _smoothMid ? (1f - MathF.Exp(-dt / 0.085f)) : (1f - MathF.Exp(-dt / 0.28f));
        float trebA = rawTreble > _smoothTreble ? (1f - MathF.Exp(-dt / 0.085f)) : (1f - MathF.Exp(-dt / 0.28f));
        float lvlA = rawLevel > _smoothLevel ? (1f - MathF.Exp(-dt / 0.08f)) : (1f - MathF.Exp(-dt / 0.30f));

        _smoothBass += (rawBass - _smoothBass) * bassA;
        _smoothMid += (rawMid - _smoothMid) * midA;
        _smoothTreble += (rawTreble - _smoothTreble) * trebA;
        _smoothLevel += (rawLevel - _smoothLevel) * lvlA;

        float avgBass = 0f;
        for (int i = 0; i < _bassHistory.Length; i++) avgBass += _bassHistory[i];
        avgBass /= _bassHistory.Length;
        _bassHistory[_histIdx] = rawBass;
        _histIdx = (_histIdx + 1) % _bassHistory.Length;

        float flux = rawBass - avgBass * 1.24f;
        if (isActive && (now - _lastBeatSec) > 0.26 && flux > 0.055f && rawBass > 0.20f)
        {
            _beatTarget = Math.Min(1f, 0.45f + flux * 2.6f + rawBass * 0.35f);
            _lastBeatSec = now;
        }
        else
        {
            _beatTarget *= MathF.Exp(-dt / 0.26f);
        }

        float pulseA = _beatTarget > _beatPulse ? (1f - MathF.Exp(-dt / 0.045f)) : (1f - MathF.Exp(-dt / 0.22f));
        _beatPulse += (_beatTarget - _beatPulse) * pulseA;

        lock (_lock)
        {
            _metrics = new AudioMetrics
            {
                Bass = _smoothBass,
                Mid = _smoothMid,
                Treble = _smoothTreble,
                Level = _smoothLevel,
                BeatPulse = _beatPulse,
                IsAudioActive = isActive
            };
        }
    }
}

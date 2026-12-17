using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Forms;
using System.Windows.Interop;
using System.Windows.Media;
using Lumn.Audio;
using Lumn.Models;
using Lumn.Services;
using SkiaSharp;
using SkiaSharp.Views.Desktop;
using SkiaSharp.Views.WPF;

namespace Lumn.Overlay;

/// <summary>
/// Borderless, click-through, topmost overlay window drawing the beat-driven ease-in-out
/// orbiting ambient edge glow using SkiaSharp sweep gradients + blur bloom.
/// </summary>
public sealed class EdgeGlowOverlayWindow : Window
{
    private const int GWL_EXSTYLE = -20;
    private const int WS_EX_TRANSPARENT = 0x00000020;
    private const int WS_EX_TOOLWINDOW = 0x00000080;
    private const int WS_EX_NOACTIVATE = 0x08000000;

    [DllImport("user32.dll")]
    private static extern int GetWindowLong(IntPtr hwnd, int index);

    [DllImport("user32.dll")]
    private static extern int SetWindowLong(IntPtr hwnd, int index, int newStyle);

    private readonly SKElement _canvas;
    private readonly Stopwatch _clock = Stopwatch.StartNew();
    private double _lastSec;

    private float _targetOrbitDeg;
    private float _currentOrbitDeg;
    private float _orbitVelocity;
    private float _prevBeatPulse;
    private float _renderBass;
    private float _renderBeat;
    private float _opacity;

    private SKColor _curPrimary = new(251, 110, 144);
    private SKColor _curSecondary = new(56, 128, 255);

    public EdgeGlowOverlayWindow(Screen screen)
    {
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = false;
        ShowActivated = false;
        Focusable = false;
        IsHitTestVisible = false;
        ResizeMode = ResizeMode.NoResize;

        // Position in DIPs matching the target monitor
        var bounds = screen.Bounds;
        Left = bounds.Left;
        Top = bounds.Top;
        Width = bounds.Width;
        Height = bounds.Height;

        _canvas = new SKElement { IsHitTestVisible = false };
        _canvas.PaintSurface += OnPaintSurface;
        Content = _canvas;

        SourceInitialized += (_, _) =>
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            int exStyle = GetWindowLong(hwnd, GWL_EXSTYLE);
            SetWindowLong(hwnd, GWL_EXSTYLE, exStyle | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE);

            // Re-apply exact monitor bounds accounting for per-monitor DPI
            var source = PresentationSource.FromVisual(this);
            if (source?.CompositionTarget != null)
            {
                double dpiX = source.CompositionTarget.TransformFromDevice.M11;
                double dpiY = source.CompositionTarget.TransformFromDevice.M22;
                Left = bounds.Left * dpiX;
                Top = bounds.Top * dpiY;
                Width = bounds.Width * dpiX;
                Height = bounds.Height * dpiY;
            }
        };

        CompositionTarget.Rendering += OnFrameTick;
        Closed += (_, _) => CompositionTarget.Rendering -= OnFrameTick;
    }

    private void OnFrameTick(object? sender, EventArgs e)
    {
        if (!IsVisible) return;
        _canvas.InvalidateVisual();
    }

    private void OnPaintSurface(object? sender, SKPaintSurfaceEventArgs e)
    {
        var canvas = e.Surface.Canvas;
        canvas.Clear(SKColors.Transparent);

        var s = LumnSettings.Shared;
        double now = _clock.Elapsed.TotalSeconds;
        float dt = (float)Math.Clamp(now - _lastSec, 0.001, 0.05);
        _lastSec = now;

        var audio = WasapiBeatEngine.Shared.CurrentMetrics;
        _renderBass += (audio.Bass - _renderBass) * MathF.Min(1f, dt * 10f);
        _renderBeat += (audio.BeatPulse - _renderBeat) * MathF.Min(1f, dt * 12f);

        float targetOpacity = !s.IsGlowEnabled
            ? 0f
            : (s.AnimationStyle == AnimationStyle.MusicSync
                ? (audio.IsAudioActive || WindowsMediaMonitor.Shared.IsPlaying ? 1f : 0.50f)
                : 1f);
        _opacity += (targetOpacity - _opacity) * 0.08f;
        if (_opacity <= 0.005f) return;

        // Smooth color crossfade
        var targetP = s.EffectivePrimary.ToSkColor();
        var targetS = s.EffectiveSecondary.ToSkColor();
        _curPrimary = LerpColor(_curPrimary, targetP, 0.06f);
        _curSecondary = LerpColor(_curSecondary, targetS, 0.06f);

        // Beat-driven ease-in-out orbiting rotation (matching macOS Metal engine!)
        if (s.AnimationStyle == AnimationStyle.MusicSync)
        {
            float beatRise = audio.BeatPulse - _prevBeatPulse;
            _prevBeatPulse = audio.BeatPulse;
            if (beatRise > 0.12f && audio.BeatPulse > 0.35f)
            {
                _targetOrbitDeg += 95f + audio.BeatPulse * 35f;
            }
            float driftDeg = audio.IsAudioActive ? (22f + _renderBass * 50f) : 16f;
            _targetOrbitDeg += dt * driftDeg;

            float force = (_targetOrbitDeg - _currentOrbitDeg) * 14.0f - _orbitVelocity * 6.2f;
            _orbitVelocity += force * dt;
            _currentOrbitDeg += _orbitVelocity * dt;
        }
        else if (s.AnimationStyle == AnimationStyle.Breathing)
        {
            _targetOrbitDeg += dt * 62f;
            _currentOrbitDeg = _targetOrbitDeg + 20f * MathF.Sin(_targetOrbitDeg * MathF.PI / 90f);
        }
        else
        {
            _currentOrbitDeg = 35f;
        }

        float w = e.Info.Width;
        float h = e.Info.Height;
        float cx = w * 0.5f;
        float cy = h * 0.5f;

        float boost = s.AnimationStyle == AnimationStyle.MusicSync
            ? (_renderBass * 0.45f + _renderBeat * 0.65f)
            : (s.AnimationStyle == AnimationStyle.Breathing ? (0.5f + 0.5f * MathF.Sin((float)now * 1.4f)) * 0.35f : 0.12f);

        float strokeW = (10f + (float)s.Thickness * 44f) * (1f + boost * 0.52f);
        float blurSigma = (14f + (float)s.GlowIntensity * 58f) * (1f + boost * 0.45f);
        byte alphaCore = (byte)Math.Clamp((120 + s.GlowIntensity * 135) * _opacity, 0, 255);
        byte alphaBloom = (byte)Math.Clamp((95 + s.GlowIntensity * 140) * _opacity, 0, 255);

        SKColor pCol = _curPrimary.WithAlpha(alphaCore);
        SKColor sCol = (s.GradientStyle == GradientStyle.TwoColors ? _curSecondary : _curPrimary).WithAlpha(alphaCore);
        SKColor darkCol = _curPrimary.WithAlpha(0);

        // Orbiting loading-arc sweep gradient (~45% lit, opposite side stays cleanly dark!)
        SKColor[] sweepColors = s.AnimationStyle == AnimationStyle.Still
            ? new[] { pCol, sCol, pCol }
            : new[] { darkCol, pCol, pCol, sCol, darkCol, darkCol };
        float[] sweepPos = s.AnimationStyle == AnimationStyle.Still
            ? new[] { 0f, 0.5f, 1f }
            : new[] { 0.0f, 0.14f, 0.32f, 0.50f, 0.64f, 1.0f };

        var rotMatrix = SKMatrix.CreateRotationDegrees(_currentOrbitDeg % 360f, cx, cy);
        using var shader = SKShader.CreateSweepGradient(
            new SKPoint(cx, cy),
            sweepColors,
            sweepPos,
            SKShaderTileMode.Clamp,
            0, 360,
            rotMatrix
        );

        var borderRect = new SKRect(strokeW * 0.35f, strokeW * 0.35f, w - strokeW * 0.35f, h - strokeW * 0.35f);
        float radius = 16f;

        // Layer 1: Wide silky atmospheric bloom
        using (var bloomPaint = new SKPaint
        {
            Style = SKPaintStyle.Stroke,
            StrokeWidth = strokeW * 1.65f,
            IsAntialias = true,
            Shader = shader,
            Color = SKColors.White.WithAlpha(alphaBloom),
            MaskFilter = SKMaskFilter.CreateBlur(SKBlurStyle.Normal, blurSigma)
        })
        {
            canvas.DrawRoundRect(borderRect, radius, radius, bloomPaint);
        }

        // Layer 2: Crisp luminous inner bezel rim
        using (var corePaint = new SKPaint
        {
            Style = SKPaintStyle.Stroke,
            StrokeWidth = MathF.Max(4f, strokeW * 0.45f),
            IsAntialias = true,
            Shader = shader,
            MaskFilter = SKMaskFilter.CreateBlur(SKBlurStyle.Normal, MathF.Max(3f, blurSigma * 0.22f))
        })
        {
            canvas.DrawRoundRect(borderRect, radius, radius, corePaint);
        }
    }

    private static SKColor LerpColor(SKColor a, SKColor b, float t)
    {
        return new SKColor(
            (byte)(a.Red + (b.Red - a.Red) * t),
            (byte)(a.Green + (b.Green - a.Green) * t),
            (byte)(a.Blue + (b.Blue - a.Blue) * t),
            255
        );
    }
}

public sealed class EdgeGlowOverlayManager
{
    public static EdgeGlowOverlayManager Shared { get; } = new();
    private readonly List<EdgeGlowOverlayWindow> _windows = new();

    private EdgeGlowOverlayManager()
    {
        LumnSettings.Shared.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(LumnSettings.SelectedDisplayDevice))
                Rebuild();
            else if (e.PropertyName == nameof(LumnSettings.IsGlowEnabled))
                UpdateVisibility();
        };
    }

    public void Start() => Rebuild();

    public void Rebuild()
    {
        foreach (var w in _windows) w.Close();
        _windows.Clear();

        var selected = LumnSettings.Shared.SelectedDisplayDevice;
        var screens = Screen.AllScreens;
        IEnumerable<Screen> targets = selected == "ALL"
            ? screens
            : screens.Where(s => s.DeviceName == selected).DefaultIfEmpty(Screen.PrimaryScreen!);

        foreach (var scr in targets)
        {
            if (scr == null) continue;
            var win = new EdgeGlowOverlayWindow(scr);
            if (LumnSettings.Shared.IsGlowEnabled) win.Show();
            _windows.Add(win);
        }
    }

    private void UpdateVisibility()
    {
        foreach (var w in _windows)
        {
            if (LumnSettings.Shared.IsGlowEnabled) w.Show();
            else w.Hide();
        }
    }
}

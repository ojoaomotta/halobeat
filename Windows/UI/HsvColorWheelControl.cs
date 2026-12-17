using System.Windows;
using System.Windows.Input;
using Lumn.Models;
using SkiaSharp;
using SkiaSharp.Views.Desktop;
using SkiaSharp.Views.WPF;

namespace Lumn.UI;

/// <summary>
/// Interactive circular HSV Color Wheel matching Lumn's "Pick the colors" panel.
/// </summary>
public sealed class HsvColorWheelControl : SKElement
{
    public HsvColor ColorValue { get; set; } = new(0.94, 0.82, 0.98);
    public bool IsInteractive { get; set; } = true;
    public event Action<HsvColor>? ColorChanged;

    private bool _dragging;

    public HsvColorWheelControl()
    {
        Width = 112;
        Height = 112;
        Cursor = Cursors.Hand;
        PaintSurface += OnPaint;
        MouseLeftButtonDown += OnDown;
        MouseMove += OnMove;
        MouseLeftButtonUp += OnUp;
    }

    private void OnDown(object sender, MouseButtonEventArgs e)
    {
        if (!IsInteractive) return;
        _dragging = true;
        CaptureMouse();
        PickAt(e.GetPosition(this));
    }

    private void OnMove(object sender, MouseEventArgs e)
    {
        if (_dragging && IsInteractive) PickAt(e.GetPosition(this));
    }

    private void OnUp(object sender, MouseButtonEventArgs e)
    {
        _dragging = false;
        ReleaseMouseCapture();
    }

    private void PickAt(Point pt)
    {
        double cx = ActualWidth / 2.0;
        double cy = ActualHeight / 2.0;
        double radius = Math.Min(cx, cy) - 2.0;
        if (radius <= 1) return;

        double dx = pt.X - cx;
        double dy = pt.Y - cy;
        double dist = Math.Min(radius, Math.Sqrt(dx * dx + dy * dy));
        double angle = Math.Atan2(dy, dx) / (2.0 * Math.PI);
        if (angle < 0) angle += 1.0;

        ColorValue.Hue = angle;
        ColorValue.Saturation = Math.Clamp(dist / radius, 0, 1);
        InvalidateVisual();
        ColorChanged?.Invoke(ColorValue);
    }

    private void OnPaint(object? sender, SKPaintSurfaceEventArgs e)
    {
        var canvas = e.Surface.Canvas;
        canvas.Clear(SKColors.Transparent);

        float cx = e.Info.Width / 2f;
        float cy = e.Info.Height / 2f;
        float r = Math.Min(cx, cy) - 4f;
        if (r <= 2) return;

        byte bri = (byte)Math.Clamp(ColorValue.Brightness * 255.0, 35, 255);
        SKColor[] hues =
        {
            new HsvColor(0.000, 1, ColorValue.Brightness).ToSkColor(),
            new HsvColor(0.166, 1, ColorValue.Brightness).ToSkColor(),
            new HsvColor(0.333, 1, ColorValue.Brightness).ToSkColor(),
            new HsvColor(0.500, 1, ColorValue.Brightness).ToSkColor(),
            new HsvColor(0.666, 1, ColorValue.Brightness).ToSkColor(),
            new HsvColor(0.833, 1, ColorValue.Brightness).ToSkColor(),
            new HsvColor(1.000, 1, ColorValue.Brightness).ToSkColor()
        };

        using var sweep = SKShader.CreateSweepGradient(new SKPoint(cx, cy), hues);
        using var paint = new SKPaint { IsAntialias = true, Shader = sweep };
        canvas.DrawCircle(cx, cy, r, paint);

        using var radial = SKShader.CreateRadialGradient(
            new SKPoint(cx, cy), r,
            new[] { new SKColor(bri, bri, bri, 255), new SKColor(bri, bri, bri, 0) },
            SKShaderTileMode.Clamp);
        using var satPaint = new SKPaint { IsAntialias = true, Shader = radial };
        canvas.DrawCircle(cx, cy, r, satPaint);

        // Selection knob
        double a = ColorValue.Hue * 2.0 * Math.PI;
        float dist = (float)(ColorValue.Saturation * (r - 6f));
        float kx = cx + (float)(Math.Cos(a) * dist);
        float ky = cy + (float)(Math.Sin(a) * dist);

        using var knobFill = new SKPaint { IsAntialias = true, Color = ColorValue.ToSkColor() };
        using var knobRing = new SKPaint { IsAntialias = true, Style = SKPaintStyle.Stroke, StrokeWidth = 2.4f, Color = SKColors.White };
        canvas.DrawCircle(kx, ky, 8f, knobFill);
        canvas.DrawCircle(kx, ky, 8f, knobRing);
    }
}

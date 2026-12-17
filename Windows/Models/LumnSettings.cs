using System.ComponentModel;
using System.IO;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Windows.Media;
using SkiaSharp;

namespace Lumn.Models;

public enum GradientStyle
{
    TwoColors,
    OneColor
}

public enum AnimationStyle
{
    MusicSync,
    Breathing,
    Still
}

public sealed class HsvColor
{
    public double Hue { get; set; }        // 0..1
    public double Saturation { get; set; } // 0..1
    public double Brightness { get; set; } // 0..1

    public HsvColor() { }
    public HsvColor(double h, double s, double v)
    {
        Hue = Math.Clamp(h, 0, 1);
        Saturation = Math.Clamp(s, 0, 1);
        Brightness = Math.Clamp(v, 0, 1);
    }

    public (byte R, byte G, byte B) ToRgb()
    {
        double h = (Hue % 1.0 + 1.0) % 1.0 * 6.0;
        double c = Brightness * Saturation;
        double x = c * (1.0 - Math.Abs(h % 2.0 - 1.0));
        double m = Brightness - c;

        double r1 = 0, g1 = 0, b1 = 0;
        if (h < 1) { r1 = c; g1 = x; }
        else if (h < 2) { r1 = x; g1 = c; }
        else if (h < 3) { g1 = c; b1 = x; }
        else if (h < 4) { g1 = x; b1 = c; }
        else if (h < 5) { r1 = x; b1 = c; }
        else { r1 = c; b1 = x; }

        return (
            (byte)Math.Clamp((r1 + m) * 255.0, 0, 255),
            (byte)Math.Clamp((g1 + m) * 255.0, 0, 255),
            (byte)Math.Clamp((b1 + m) * 255.0, 0, 255)
        );
    }

    public SKColor ToSkColor(byte alpha = 255)
    {
        var (r, g, b) = ToRgb();
        return new SKColor(r, g, b, alpha);
    }

    public Color ToWpfColor(byte alpha = 255)
    {
        var (r, g, b) = ToRgb();
        return Color.FromArgb(alpha, r, g, b);
    }

    public static HsvColor FromRgb(byte rByte, byte gByte, byte bByte)
    {
        double r = rByte / 255.0, g = gByte / 255.0, b = bByte / 255.0;
        double max = Math.Max(r, Math.Max(g, b));
        double min = Math.Min(r, Math.Min(g, b));
        double d = max - min;

        double h = 0;
        if (d > 0.0001)
        {
            if (max == r) h = ((g - b) / d) % 6.0;
            else if (max == g) h = ((b - r) / d) + 2.0;
            else h = ((r - g) / d) + 4.0;
            h /= 6.0;
            if (h < 0) h += 1.0;
        }
        double s = max > 0.0001 ? d / max : 0;
        return new HsvColor(h, s, max);
    }
}

public sealed class LumnSettings : INotifyPropertyChanged
{
    private static readonly string SettingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "LumnPersonal",
        "settings.json"
    );

    public static LumnSettings Shared { get; } = Load();

    public event PropertyChangedEventHandler? PropertyChanged;

    private bool _isGlowEnabled = true;
    private GradientStyle _gradientStyle = GradientStyle.TwoColors;
    private AnimationStyle _animationStyle = AnimationStyle.MusicSync;
    private double _thickness = 0.52;
    private double _glowIntensity = 0.88;
    private bool _overrideAlbumColor = false;
    private HsvColor _customPrimary = new(0.94, 0.82, 0.98);
    private HsvColor _customSecondary = new(0.54, 0.85, 0.96);
    private HsvColor _albumPrimary = new(0.78, 0.85, 0.95);
    private HsvColor _albumSecondary = new(0.58, 0.88, 0.95);
    private string _selectedDisplayDevice = "ALL";
    private bool _keepScreenAwake = false;
    private bool _launchAtStartup = false;
    private bool _fullBleedArtwork = false;
    private bool _showLyrics = false;
    private int _lyricsOffsetMs = 0;

    public bool IsGlowEnabled { get => _isGlowEnabled; set => SetField(ref _isGlowEnabled, value); }
    public GradientStyle GradientStyle { get => _gradientStyle; set => SetField(ref _gradientStyle, value); }
    public AnimationStyle AnimationStyle { get => _animationStyle; set => SetField(ref _animationStyle, value); }
    public double Thickness { get => _thickness; set => SetField(ref _thickness, value); }
    public double GlowIntensity { get => _glowIntensity; set => SetField(ref _glowIntensity, value); }
    public bool OverrideAlbumColor { get => _overrideAlbumColor; set => SetField(ref _overrideAlbumColor, value); }
    public HsvColor CustomPrimary { get => _customPrimary; set => SetField(ref _customPrimary, value); }
    public HsvColor CustomSecondary { get => _customSecondary; set => SetField(ref _customSecondary, value); }
    public string SelectedDisplayDevice { get => _selectedDisplayDevice; set => SetField(ref _selectedDisplayDevice, value); }
    public bool KeepScreenAwake { get => _keepScreenAwake; set => SetField(ref _keepScreenAwake, value); }
    public bool LaunchAtStartup { get => _launchAtStartup; set => SetField(ref _launchAtStartup, value); }
    public bool FullBleedArtwork { get => _fullBleedArtwork; set => SetField(ref _fullBleedArtwork, value); }
    public bool ShowLyrics { get => _showLyrics; set => SetField(ref _showLyrics, value); }
    public int LyricsOffsetMs { get => _lyricsOffsetMs; set => SetField(ref _lyricsOffsetMs, value); }

    [System.Text.Json.Serialization.JsonIgnore]
    public HsvColor AlbumPrimary { get => _albumPrimary; set { _albumPrimary = value; OnPropertyChanged(); OnPropertyChanged(nameof(EffectivePrimary)); } }

    [System.Text.Json.Serialization.JsonIgnore]
    public HsvColor AlbumSecondary { get => _albumSecondary; set { _albumSecondary = value; OnPropertyChanged(); OnPropertyChanged(nameof(EffectiveSecondary)); } }

    [System.Text.Json.Serialization.JsonIgnore]
    public HsvColor EffectivePrimary => OverrideAlbumColor ? CustomPrimary : AlbumPrimary;

    [System.Text.Json.Serialization.JsonIgnore]
    public HsvColor EffectiveSecondary => OverrideAlbumColor ? CustomSecondary : AlbumSecondary;

    public void NotifyColorChanged()
    {
        OnPropertyChanged(nameof(CustomPrimary));
        OnPropertyChanged(nameof(CustomSecondary));
        OnPropertyChanged(nameof(EffectivePrimary));
        OnPropertyChanged(nameof(EffectiveSecondary));
        Save();
    }

    private void SetField<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        OnPropertyChanged(name);
        if (name is nameof(OverrideAlbumColor) or nameof(CustomPrimary) or nameof(CustomSecondary))
        {
            OnPropertyChanged(nameof(EffectivePrimary));
            OnPropertyChanged(nameof(EffectiveSecondary));
        }
        Save();
    }

    private void OnPropertyChanged([CallerMemberName] string? name = null)
        => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
            var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(SettingsPath, json);
        }
        catch { }
    }

    private static LumnSettings Load()
    {
        try
        {
            if (File.Exists(SettingsPath))
            {
                var json = File.ReadAllText(SettingsPath);
                var loaded = JsonSerializer.Deserialize<LumnSettings>(json);
                if (loaded != null) return loaded;
            }
        }
        catch { }
        return new LumnSettings();
    }
}

using System.ComponentModel;
using System.IO;
using System.Net.Http;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Lumn.Models;
using Windows.Media.Control;
using Windows.Storage.Streams;

namespace Lumn.Services;

/// <summary>
/// Integrates with Windows Global System Media Transport Controls (SMTC), automatically detecting
/// Spotify, Apple Music, Media Player, YouTube Music, browsers, and any media app on Windows 10/11.
/// </summary>
public sealed class WindowsMediaMonitor : INotifyPropertyChanged
{
    public static WindowsMediaMonitor Shared { get; } = new();

    public event PropertyChangedEventHandler? PropertyChanged;

    private GlobalSystemMediaTransportControlsSessionManager? _manager;
    private GlobalSystemMediaTransportControlsSession? _session;
    private readonly DispatcherTimer _tickTimer = new() { Interval = TimeSpan.FromMilliseconds(200) };
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(8) };

    private string _title = "";
    private string _artist = "";
    private string _album = "";
    private string _sourceApp = "";
    private bool _isPlaying;
    private double _positionSec;
    private double _durationSec;
    private BitmapImage? _artwork;
    private LyricsResult? _lyrics;
    private string _lastTrackKey = "";

    public string Title { get => _title; private set => SetField(ref _title, value); }
    public string Artist { get => _artist; private set => SetField(ref _artist, value); }
    public string Album { get => _album; private set => SetField(ref _album, value); }
    public string SourceApp { get => _sourceApp; private set => SetField(ref _sourceApp, value); }
    public bool IsPlaying { get => _isPlaying; private set => SetField(ref _isPlaying, value); }
    public double PositionSec { get => _positionSec; private set => SetField(ref _positionSec, value); }
    public double DurationSec { get => _durationSec; private set => SetField(ref _durationSec, value); }
    public BitmapImage? Artwork { get => _artwork; private set => SetField(ref _artwork, value); }
    public LyricsResult? Lyrics { get => _lyrics; private set => SetField(ref _lyrics, value); }

    private WindowsMediaMonitor()
    {
        _tickTimer.Tick += (_, _) =>
        {
            if (IsPlaying)
            {
                double next = PositionSec + 0.2;
                PositionSec = DurationSec > 0 ? Math.Min(DurationSec, next) : next;
            }
        };
    }

    public async Task StartAsync()
    {
        _tickTimer.Start();
        try
        {
            _manager = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            _manager.CurrentSessionChanged += (_, _) => _ = RefreshSessionAsync();
            await RefreshSessionAsync();
        }
        catch { }
    }

    public async Task RefreshSessionAsync()
    {
        if (_manager == null) return;
        try
        {
            var current = _manager.GetCurrentSession();
            if (_session != current)
            {
                if (_session != null)
                {
                    _session.MediaPropertiesChanged -= OnMediaChanged;
                    _session.PlaybackInfoChanged -= OnPlaybackChanged;
                    _session.TimelinePropertiesChanged -= OnTimelineChanged;
                }
                _session = current;
                if (_session != null)
                {
                    _session.MediaPropertiesChanged += OnMediaChanged;
                    _session.PlaybackInfoChanged += OnPlaybackChanged;
                    _session.TimelinePropertiesChanged += OnTimelineChanged;
                }
            }
            await UpdateFromSessionAsync();
        }
        catch { }
    }

    private void OnMediaChanged(GlobalSystemMediaTransportControlsSession sender, MediaPropertiesChangedEventArgs args)
        => _ = UpdateFromSessionAsync();

    private void OnPlaybackChanged(GlobalSystemMediaTransportControlsSession sender, PlaybackInfoChangedEventArgs args)
        => _ = UpdateFromSessionAsync();

    private void OnTimelineChanged(GlobalSystemMediaTransportControlsSession sender, TimelinePropertiesChangedEventArgs args)
        => _ = UpdateFromSessionAsync();

    private async Task UpdateFromSessionAsync()
    {
        if (_session == null)
        {
            System.Windows.Application.Current.Dispatcher.Invoke(() =>
            {
                Title = "";
                Artist = "";
                Album = "";
                SourceApp = "";
                IsPlaying = false;
                UpdateKeepAwake(false);
            });
            return;
        }

        try
        {
            var props = await _session.TryGetMediaPropertiesAsync();
            var playback = _session.GetPlaybackInfo();
            var timeline = _session.GetTimelineProperties();

            bool playing = playback.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            string title = props.Title ?? "";
            string artist = props.Artist ?? "";
            string album = props.AlbumTitle ?? "";
            string appId = FormatSourceApp(_session.SourceAppUserModelId);
            double dur = timeline.EndTime.TotalSeconds;
            double pos = timeline.Position.TotalSeconds;

            string trackKey = $"{artist}|{title}|{album}";
            bool isNewTrack = trackKey != _lastTrackKey && !string.IsNullOrWhiteSpace(title);
            if (isNewTrack) _lastTrackKey = trackKey;

            byte[]? thumbBytes = null;
            if (isNewTrack && props.Thumbnail != null)
            {
                thumbBytes = await ReadThumbnailBytesAsync(props.Thumbnail);
            }

            System.Windows.Application.Current.Dispatcher.Invoke(() =>
            {
                Title = title;
                Artist = artist;
                Album = album;
                SourceApp = appId;
                IsPlaying = playing;
                DurationSec = dur;
                PositionSec = pos;
                UpdateKeepAwake(playing && LumnSettings.Shared.KeepScreenAwake);
            });

            if (isNewTrack)
            {
                _ = LoadArtworkAndColorsAsync(title, artist, thumbBytes);
                _ = LoadLyricsAsync(title, artist, album, dur);
            }
        }
        catch { }
    }

    private async Task LoadArtworkAndColorsAsync(string title, string artist, byte[]? embeddedBytes)
    {
        byte[]? imgBytes = embeddedBytes;
        if (imgBytes == null || imgBytes.Length < 100)
        {
            imgBytes = await FetchITunesArtworkAsync(title, artist);
        }
        if (imgBytes == null || imgBytes.Length < 100) return;

        var (primary, secondary) = ArtworkColorExtractor.Extract(imgBytes);
        System.Windows.Application.Current.Dispatcher.Invoke(() =>
        {
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.StreamSource = new MemoryStream(imgBytes);
            bmp.EndInit();
            bmp.Freeze();

            Artwork = bmp;
            LumnSettings.Shared.AlbumPrimary = primary;
            LumnSettings.Shared.AlbumSecondary = secondary;
        });
    }

    private async Task LoadLyricsAsync(string title, string artist, string album, double durationSec)
    {
        var result = await LyricsService.Shared.FetchAsync(title, artist, album, durationSec);
        System.Windows.Application.Current.Dispatcher.Invoke(() => Lyrics = result);
    }

    private static async Task<byte[]?> ReadThumbnailBytesAsync(IRandomAccessStreamReference thumbRef)
    {
        try
        {
            using var stream = await thumbRef.OpenReadAsync();
            using var reader = new DataReader(stream);
            uint len = (uint)stream.Size;
            await reader.LoadAsync(len);
            var bytes = new byte[len];
            reader.ReadBytes(bytes);
            return bytes;
        }
        catch { return null; }
    }

    private async Task<byte[]?> FetchITunesArtworkAsync(string title, string artist)
    {
        try
        {
            var url = $"https://itunes.apple.com/search?term={Uri.EscapeDataString($"{artist} {title}")}&entity=song&limit=1";
            var json = await _http.GetStringAsync(url);
            using var doc = JsonDocument.Parse(json);
            var results = doc.RootElement.GetProperty("results");
            if (results.GetArrayLength() == 0) return null;
            var artUrl = results[0].GetProperty("artworkUrl100").GetString()?.Replace("100x100bb", "1000x1000bb");
            if (string.IsNullOrEmpty(artUrl)) return null;
            return await _http.GetByteArrayAsync(artUrl);
        }
        catch { return null; }
    }

    private static string FormatSourceApp(string raw)
    {
        if (raw.Contains("Spotify", StringComparison.OrdinalIgnoreCase)) return "Spotify";
        if (raw.Contains("AppleMusic", StringComparison.OrdinalIgnoreCase)) return "Apple Music";
        if (raw.Contains("ZuneMusic", StringComparison.OrdinalIgnoreCase)) return "Media Player";
        if (raw.Contains("Chrome", StringComparison.OrdinalIgnoreCase)) return "Chrome";
        if (raw.Contains("Edge", StringComparison.OrdinalIgnoreCase)) return "Edge";
        return string.IsNullOrWhiteSpace(raw) ? "Media" : raw.Split('!')[0].Split('.').Last();
    }

    // Playback Controls
    public Task TogglePlayPauseAsync() => _session?.TryTogglePlayPauseAsync().AsTask() ?? Task.CompletedTask;
    public Task NextTrackAsync() => _session?.TrySkipNextAsync().AsTask() ?? Task.CompletedTask;
    public Task PreviousTrackAsync() => _session?.TrySkipPreviousAsync().AsTask() ?? Task.CompletedTask;

    public Task SeekByAsync(double deltaSec)
    {
        if (_session == null) return Task.CompletedTask;
        double target = Math.Clamp(PositionSec + deltaSec, 0, DurationSec > 0 ? DurationSec : 99999);
        PositionSec = target;
        return _session.TryChangePlaybackPositionAsync(TimeSpan.FromSeconds(target).Ticks).AsTask();
    }

    // Keep Screen Awake via Win32 SetThreadExecutionState
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint SetThreadExecutionState(uint esFlags);
    private const uint ES_CONTINUOUS = 0x80000000;
    private const uint ES_DISPLAY_REQUIRED = 0x00000002;

    public static void UpdateKeepAwake(bool keepAwake)
    {
        SetThreadExecutionState(keepAwake ? (ES_CONTINUOUS | ES_DISPLAY_REQUIRED) : ES_CONTINUOUS);
    }

    private void SetField<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
    }
}

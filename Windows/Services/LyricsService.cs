using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Lumn.Services;

public sealed record LyricLine(double TimeSeconds, string Text);

public sealed record LyricsResult(bool IsSynced, List<LyricLine> SyncedLines, List<string> PlainLines);

public sealed class LyricsService
{
    public static LyricsService Shared { get; } = new();

    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(8) };
    private readonly Dictionary<string, LyricsResult?> _cache = new();
    private static readonly Regex LrcRegex = new(@"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)", RegexOptions.Compiled);

    private LyricsService()
    {
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("Lumn-Personal-Windows/1.2");
    }

    private sealed class LrcRecord
    {
        public string? syncedLyrics { get; set; }
        public string? plainLyrics { get; set; }
    }

    public async Task<LyricsResult?> FetchAsync(string title, string artist, string album, double durationSec)
    {
        string key = $"{artist.ToLowerInvariant()}|{title.ToLowerInvariant()}";
        if (_cache.TryGetValue(key, out var cached)) return cached;

        try
        {
            var url = $"https://lrclib.net/api/get?track_name={Uri.EscapeDataString(title)}&artist_name={Uri.EscapeDataString(artist)}";
            if (!string.IsNullOrWhiteSpace(album)) url += $"&album_name={Uri.EscapeDataString(album)}";
            if (durationSec > 1) url += $"&duration={(int)Math.Round(durationSec)}";

            var resp = await _http.GetAsync(url);
            if (resp.IsSuccessStatusCode)
            {
                var json = await resp.Content.ReadAsStringAsync();
                var rec = JsonSerializer.Deserialize<LrcRecord>(json);
                var parsed = ParseRecord(rec);
                if (parsed != null)
                {
                    _cache[key] = parsed;
                    return parsed;
                }
            }

            var searchUrl = $"https://lrclib.net/api/search?track_name={Uri.EscapeDataString(title)}&artist_name={Uri.EscapeDataString(artist)}";
            var searchResp = await _http.GetAsync(searchUrl);
            if (searchResp.IsSuccessStatusCode)
            {
                var json = await searchResp.Content.ReadAsStringAsync();
                var records = JsonSerializer.Deserialize<List<LrcRecord>>(json);
                var best = records?.FirstOrDefault(r => !string.IsNullOrWhiteSpace(r.syncedLyrics))
                           ?? records?.FirstOrDefault(r => !string.IsNullOrWhiteSpace(r.plainLyrics));
                var parsed = ParseRecord(best);
                _cache[key] = parsed;
                return parsed;
            }
        }
        catch { }

        _cache[key] = null;
        return null;
    }

    private static LyricsResult? ParseRecord(LrcRecord? rec)
    {
        if (rec == null) return null;

        if (!string.IsNullOrWhiteSpace(rec.syncedLyrics))
        {
            var lines = new List<LyricLine>();
            foreach (var raw in rec.syncedLyrics.Split('\n'))
            {
                var m = LrcRegex.Match(raw);
                if (!m.Success) continue;
                double mins = double.Parse(m.Groups[1].Value);
                double secs = double.Parse(m.Groups[2].Value);
                double frac = 0;
                if (m.Groups[3].Success && m.Groups[3].Value.Length > 0)
                {
                    frac = double.Parse(m.Groups[3].Value) / Math.Pow(10, m.Groups[3].Value.Length);
                }
                string text = m.Groups[4].Value.Trim();
                lines.Add(new LyricLine(mins * 60.0 + secs + frac, string.IsNullOrEmpty(text) ? "•••" : text));
            }
            if (lines.Count > 0)
            {
                lines.Sort((a, b) => a.TimeSeconds.CompareTo(b.TimeSeconds));
                return new LyricsResult(true, lines, new());
            }
        }

        if (!string.IsNullOrWhiteSpace(rec.plainLyrics))
        {
            var plain = rec.plainLyrics.Split('\n')
                .Select(l => l.Trim())
                .Where(l => !string.IsNullOrEmpty(l))
                .ToList();
            if (plain.Count > 0)
                return new LyricsResult(false, new(), plain);
        }

        return null;
    }
}

using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Lumn.Models;
using Lumn.Services;

namespace Lumn.UI;

public partial class PlayerWindow : Window
{
    private readonly Action _openSettings;
    private int _activeLyricIdx = -1;

    public PlayerWindow(Action openSettings)
    {
        InitializeComponent();
        _openSettings = openSettings;

        Closing += (_, e) =>
        {
            e.Cancel = true;
            Hide();
        };

        WindowsMediaMonitor.Shared.PropertyChanged += (_, e) =>
        {
            Dispatcher.Invoke(() =>
            {
                if (e.PropertyName is nameof(WindowsMediaMonitor.Title) or nameof(WindowsMediaMonitor.Artist)
                    or nameof(WindowsMediaMonitor.IsPlaying) or nameof(WindowsMediaMonitor.SourceApp))
                {
                    RefreshTrackUI();
                }
                else if (e.PropertyName == nameof(WindowsMediaMonitor.Artwork))
                {
                    RefreshArtworkUI();
                }
                else if (e.PropertyName == nameof(WindowsMediaMonitor.Lyrics))
                {
                    RebuildLyricsUI();
                }
                else if (e.PropertyName == nameof(WindowsMediaMonitor.PositionSec))
                {
                    UpdateActiveLyricHighlight();
                }
            });
        };

        LumnSettings.Shared.PropertyChanged += (_, _) => Dispatcher.Invoke(RefreshVisualStyle);

        RefreshTrackUI();
        RefreshArtworkUI();
        RefreshVisualStyle();
    }

    private void RefreshTrackUI()
    {
        var m = WindowsMediaMonitor.Shared;
        TitleText.Text = string.IsNullOrWhiteSpace(m.Title) ? "Nothing Playing" : m.Title;
        ArtistText.Text = string.IsNullOrWhiteSpace(m.Artist) ? "Open Spotify, Apple Music, or any media player" : m.Artist;
        PlayPauseBtn.Content = m.IsPlaying ? "⏸" : "▶";
        SourceBadge.Text = string.IsNullOrWhiteSpace(m.SourceApp) ? "Idle" : m.SourceApp;
    }

    private void RefreshArtworkUI()
    {
        var art = WindowsMediaMonitor.Shared.Artwork;
        ArtworkImage.Source = art;
        FullBleedImage.Source = art;
        ArtworkPlaceholder.Visibility = art == null ? Visibility.Visible : Visibility.Collapsed;
    }

    private void RefreshVisualStyle()
    {
        var s = LumnSettings.Shared;
        AuraPrimaryStop.Color = s.EffectivePrimary.ToWpfColor(88);
        AuraSecondaryStop.Color = s.EffectiveSecondary.ToWpfColor(38);

        FullBleedImage.Opacity = s.FullBleedArtwork && WindowsMediaMonitor.Shared.Artwork != null ? 0.65 : 0.0;
        ArtworkCard.Visibility = s.FullBleedArtwork ? Visibility.Collapsed : Visibility.Visible;

        LyricsColumn.Width = s.ShowLyrics ? new GridLength(1.2, GridUnitType.Star) : new GridLength(0);
        LyricsContainer.Visibility = s.ShowLyrics ? Visibility.Visible : Visibility.Collapsed;
    }

    private void RebuildLyricsUI()
    {
        LyricsStack.Children.Clear();
        _activeLyricIdx = -1;

        var lyr = WindowsMediaMonitor.Shared.Lyrics;
        if (lyr == null)
        {
            LyricsStack.Children.Add(new TextBlock
            {
                Text = "No lyrics found for this track",
                Foreground = new SolidColorBrush(Color.FromArgb(140, 255, 255, 255)),
                FontSize = 13
            });
            return;
        }

        if (lyr.IsSynced)
        {
            foreach (var line in lyr.SyncedLines)
            {
                LyricsStack.Children.Add(new TextBlock
                {
                    Text = line.Text,
                    TextWrapping = TextWrapping.Wrap,
                    FontSize = 15,
                    Margin = new Thickness(0, 6, 0, 6),
                    Foreground = new SolidColorBrush(Color.FromArgb(120, 255, 255, 255))
                });
            }
        }
        else
        {
            foreach (var line in lyr.PlainLines)
            {
                LyricsStack.Children.Add(new TextBlock
                {
                    Text = line,
                    TextWrapping = TextWrapping.Wrap,
                    FontSize = 14,
                    Margin = new Thickness(0, 4, 0, 4),
                    Foreground = new SolidColorBrush(Color.FromArgb(200, 255, 255, 255))
                });
            }
        }
    }

    private void UpdateActiveLyricHighlight()
    {
        var lyr = WindowsMediaMonitor.Shared.Lyrics;
        if (lyr == null || !lyr.IsSynced || LyricsStack.Children.Count != lyr.SyncedLines.Count) return;

        double pos = WindowsMediaMonitor.Shared.PositionSec + LumnSettings.Shared.LyricsOffsetMs / 1000.0;
        int idx = -1;
        for (int i = 0; i < lyr.SyncedLines.Count; i++)
        {
            if (lyr.SyncedLines[i].TimeSeconds <= pos) idx = i;
            else break;
        }
        if (idx == _activeLyricIdx) return;
        _activeLyricIdx = idx;

        for (int i = 0; i < LyricsStack.Children.Count; i++)
        {
            if (LyricsStack.Children[i] is TextBlock tb)
            {
                bool active = i == idx;
                tb.FontWeight = active ? FontWeights.Bold : FontWeights.Normal;
                tb.FontSize = active ? 18 : 15;
                tb.Foreground = new SolidColorBrush(active
                    ? Colors.White
                    : Color.FromArgb(i < idx ? (byte)85 : (byte)130, 255, 255, 255));
                if (active) tb.BringIntoView();
            }
        }
    }

    private void PlayPause_Click(object sender, RoutedEventArgs e) => _ = WindowsMediaMonitor.Shared.TogglePlayPauseAsync();
    private void Next_Click(object sender, RoutedEventArgs e) => _ = WindowsMediaMonitor.Shared.NextTrackAsync();
    private void Prev_Click(object sender, RoutedEventArgs e) => _ = WindowsMediaMonitor.Shared.PreviousTrackAsync();
    private void ToggleGlow_Click(object sender, RoutedEventArgs e) => LumnSettings.Shared.IsGlowEnabled = !LumnSettings.Shared.IsGlowEnabled;
    private void ToggleFullBleed_Click(object sender, RoutedEventArgs e) => LumnSettings.Shared.FullBleedArtwork = !LumnSettings.Shared.FullBleedArtwork;
    private void ToggleLyrics_Click(object sender, RoutedEventArgs e) => LumnSettings.Shared.ShowLyrics = !LumnSettings.Shared.ShowLyrics;
    private void OpenSettings_Click(object sender, RoutedEventArgs e) => _openSettings();
}

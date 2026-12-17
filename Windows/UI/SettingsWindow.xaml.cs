using System.Windows;
using System.Windows.Controls;
using System.Windows.Forms;
using Lumn.Models;
using Microsoft.Win32;

namespace Lumn.UI;

public partial class SettingsWindow : Window
{
    private readonly Action _openPlayer;
    private readonly Action _quitApp;
    private bool _initializing = true;

    public SettingsWindow(Action openPlayer, Action quitApp)
    {
        InitializeComponent();
        _openPlayer = openPlayer;
        _quitApp = quitApp;

        Closing += (_, e) =>
        {
            e.Cancel = true;
            Hide();
        };

        LoadState();
        PrimaryWheel.ColorChanged += _ => LumnSettings.Shared.NotifyColorChanged();
        SecondaryWheel.ColorChanged += _ => LumnSettings.Shared.NotifyColorChanged();
        _initializing = false;
    }

    private void LoadState()
    {
        var s = LumnSettings.Shared;
        MasterGlowCheck.IsChecked = s.IsGlowEnabled;
        GradientCombo.SelectedIndex = s.GradientStyle == GradientStyle.TwoColors ? 0 : 1;
        AnimationCombo.SelectedIndex = s.AnimationStyle switch
        {
            AnimationStyle.MusicSync => 0,
            AnimationStyle.Breathing => 1,
            _ => 2
        };
        ThicknessSlider.Value = s.Thickness;
        GlowSlider.Value = s.GlowIntensity;
        OverrideColorCheck.IsChecked = s.OverrideAlbumColor;
        KeepAwakeCheck.IsChecked = s.KeepScreenAwake;
        StartupCheck.IsChecked = s.LaunchAtStartup;

        SyncWheels();

        DisplayCombo.Items.Clear();
        DisplayCombo.Items.Add(new ComboBoxItem { Content = "All Displays", Tag = "ALL" });
        int idx = 1, selIdx = 0;
        foreach (var scr in Screen.AllScreens)
        {
            string label = scr.Primary ? $"Primary Display ({scr.Bounds.Width}x{scr.Bounds.Height})" : $"{scr.DeviceName} ({scr.Bounds.Width}x{scr.Bounds.Height})";
            DisplayCombo.Items.Add(new ComboBoxItem { Content = label, Tag = scr.DeviceName });
            if (s.SelectedDisplayDevice == scr.DeviceName) selIdx = idx;
            idx++;
        }
        DisplayCombo.SelectedIndex = selIdx;
    }

    private void SyncWheels()
    {
        var s = LumnSettings.Shared;
        PrimaryWheel.ColorValue = s.EffectivePrimary;
        SecondaryWheel.ColorValue = s.EffectiveSecondary;
        PrimaryWheel.IsInteractive = s.OverrideAlbumColor;
        SecondaryWheel.IsInteractive = s.OverrideAlbumColor;
        PrimaryBriSlider.Value = s.EffectivePrimary.Brightness;
        SecondaryBriSlider.Value = s.EffectiveSecondary.Brightness;
        PrimaryBriSlider.IsEnabled = s.OverrideAlbumColor;
        SecondaryBriSlider.IsEnabled = s.OverrideAlbumColor;
        PrimaryWheel.InvalidateVisual();
        SecondaryWheel.InvalidateVisual();
    }

    private void MasterGlow_Changed(object sender, RoutedEventArgs e) { if (!_initializing) LumnSettings.Shared.IsGlowEnabled = MasterGlowCheck.IsChecked == true; }
    private void GradientCombo_Changed(object sender, SelectionChangedEventArgs e) { if (!_initializing) LumnSettings.Shared.GradientStyle = GradientCombo.SelectedIndex == 0 ? GradientStyle.TwoColors : GradientStyle.OneColor; }
    private void AnimationCombo_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (_initializing) return;
        LumnSettings.Shared.AnimationStyle = AnimationCombo.SelectedIndex switch
        {
            0 => AnimationStyle.MusicSync,
            1 => AnimationStyle.Breathing,
            _ => AnimationStyle.Still
        };
    }
    private void ThicknessSlider_Changed(object sender, RoutedPropertyChangedEventArgs<double> e) { if (!_initializing) LumnSettings.Shared.Thickness = e.NewValue; }
    private void GlowSlider_Changed(object sender, RoutedPropertyChangedEventArgs<double> e) { if (!_initializing) LumnSettings.Shared.GlowIntensity = e.NewValue; }
    private void OverrideColor_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        LumnSettings.Shared.OverrideAlbumColor = OverrideColorCheck.IsChecked == true;
        SyncWheels();
    }
    private void PrimaryBri_Changed(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_initializing || !LumnSettings.Shared.OverrideAlbumColor) return;
        LumnSettings.Shared.CustomPrimary.Brightness = e.NewValue;
        PrimaryWheel.InvalidateVisual();
        LumnSettings.Shared.NotifyColorChanged();
    }
    private void SecondaryBri_Changed(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_initializing || !LumnSettings.Shared.OverrideAlbumColor) return;
        LumnSettings.Shared.CustomSecondary.Brightness = e.NewValue;
        SecondaryWheel.InvalidateVisual();
        LumnSettings.Shared.NotifyColorChanged();
    }
    private void DisplayCombo_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (_initializing) return;
        if (DisplayCombo.SelectedItem is ComboBoxItem item && item.Tag is string tag)
            LumnSettings.Shared.SelectedDisplayDevice = tag;
    }
    private void KeepAwake_Changed(object sender, RoutedEventArgs e) { if (!_initializing) LumnSettings.Shared.KeepScreenAwake = KeepAwakeCheck.IsChecked == true; }
    private void Startup_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        bool enable = StartupCheck.IsChecked == true;
        LumnSettings.Shared.LaunchAtStartup = enable;
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true);
            if (key != null)
            {
                if (enable) key.SetValue("LumnPersonal", $"\"{Environment.ProcessPath}\"");
                else key.DeleteValue("LumnPersonal", false);
            }
        }
        catch { }
    }

    private void OpenPlayer_Click(object sender, RoutedEventArgs e) => _openPlayer();
    private void Quit_Click(object sender, RoutedEventArgs e) => _quitApp();
}

using System.Drawing;
using System.Windows;
using System.Windows.Forms;
using Lumn.Audio;
using Lumn.Models;
using Lumn.Overlay;
using Lumn.Services;
using Lumn.UI;

namespace Lumn;

public partial class App : System.Windows.Application
{
    private NotifyIcon? _trayIcon;
    private PlayerWindow? _playerWindow;
    private SettingsWindow? _settingsWindow;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _playerWindow = new PlayerWindow(OpenSettings);
        _settingsWindow = new SettingsWindow(OpenPlayer, QuitApp);

        SetupSystemTray();
        EdgeGlowOverlayManager.Shared.Start();
        WasapiBeatEngine.Shared.Start();
        _ = WindowsMediaMonitor.Shared.StartAsync();

        OpenPlayer();
    }

    private void SetupSystemTray()
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("Open Lumn Player", null, (_, _) => OpenPlayer());
        menu.Items.Add("Settings", null, (_, _) => OpenSettings());
        menu.Items.Add("Toggle Edge Glow", null, (_, _) => LumnSettings.Shared.IsGlowEnabled = !LumnSettings.Shared.IsGlowEnabled);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit Lumn", null, (_, _) => QuitApp());

        _trayIcon = new NotifyIcon
        {
            Text = "Lumn — Ambient Music Lighting",
            Icon = CreateLumnTrayIcon(),
            ContextMenuStrip = menu,
            Visible = true
        };
        _trayIcon.Click += (_, ev) =>
        {
            if (ev is MouseEventArgs m && m.Button == MouseButtons.Left)
                OpenSettings();
        };
    }

    private static Icon CreateLumnTrayIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);

            float cx = 16f, cy = 16f, dotR = 3.6f, ringR = 9.2f;
            using var centerBrush = new SolidBrush(Color.FromArgb(255, 251, 110, 144));
            using var outerA = new SolidBrush(Color.FromArgb(255, 252, 85, 134));
            using var outerB = new SolidBrush(Color.FromArgb(255, 214, 52, 112));

            g.FillEllipse(centerBrush, cx - dotR, cy - dotR, dotR * 2, dotR * 2);
            for (int i = 0; i < 6; i++)
            {
                double a = i * (Math.PI / 3.0) - Math.PI / 6.0;
                float x = cx + (float)(Math.Cos(a) * ringR);
                float y = cy + (float)(Math.Sin(a) * ringR);
                g.FillEllipse(i % 2 == 0 ? outerA : outerB, x - dotR, y - dotR, dotR * 2, dotR * 2);
            }
        }
        return Icon.FromHandle(bmp.GetHicon());
    }

    private void OpenPlayer()
    {
        if (_playerWindow == null) return;
        _playerWindow.Show();
        _playerWindow.WindowState = WindowState.Normal;
        _playerWindow.Activate();
    }

    private void OpenSettings()
    {
        if (_settingsWindow == null) return;
        _settingsWindow.Show();
        _settingsWindow.WindowState = WindowState.Normal;
        _settingsWindow.Activate();
    }

    private void QuitApp()
    {
        WasapiBeatEngine.Shared.Stop();
        WindowsMediaMonitor.UpdateKeepAwake(false);
        if (_trayIcon != null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
        }
        Shutdown();
    }
}

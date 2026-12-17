using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Win32;
using MouseCursor = System.Windows.Forms.Cursor;
using Screen = System.Windows.Forms.Screen;

namespace SendSnow.Desktop;

// Keep the mail, throw and weather in separate surfaces. Receiving a note must
// work with the weather switched off, including while the main window is hidden.
internal sealed class SnowOverlay : IDisposable
{
    readonly Dispatcher ui = Dispatcher.CurrentDispatcher;
    readonly Dictionary<string, Glass> skies = new();
    readonly DispatcherTimer previewTimer = new() { Interval = TimeSpan.FromSeconds(7) };
    Glass? incoming, outgoing;
    DesktopFocus? desktopFocus;
    Screen[]? screens;
    string? previewScreen;
    int intensity;
    bool snowfall, overApps, lowPower;
    bool disposed, locked;

    public string WeatherStatus { get; private set; } = "Snowfall paused.";
    public event Action? WeatherChanged;

    public SnowOverlay()
    {
        SystemEvents.DisplaySettingsChanged += ScreensChanged;
        SystemEvents.SessionSwitch += SessionChanged;
        SystemParameters.StaticPropertyChanged += PreferenceChanged;
        previewTimer.Tick += (_, _) => { EndPreview(); UpdateSkies(); };
    }

    public void Configure(bool snowfall, bool overApps, int intensity, bool lowPower)
    {
        if (disposed) return;
        if (this.snowfall != snowfall || this.overApps != overApps) EndPreview();
        this.snowfall = snowfall;
        this.overApps = overApps;
        this.intensity = intensity;
        this.lowPower = lowPower;
        UpdateSkies();
    }

    public void PreviewSnowfall()
    {
        if (disposed || locked || !SystemParameters.ClientAreaAnimation) return;
        previewScreen = Screen.FromPoint(MouseCursor.Position).DeviceName;
        previewTimer.Stop();
        previewTimer.Start();
        UpdateSkies();
    }

    private void EndPreview()
    {
        previewTimer.Stop();
        previewScreen = null;
    }

    public void Receive(string sender, string note, bool maple)
    {
        if (disposed || locked) return;
        incoming?.Dismiss();
        var layer = new Glass();
        layer.Closed += (_, _) => { if (incoming == layer) incoming = null; };
        incoming = layer;
        layer.Present((area, _) => SnowMail.Arrival(area, sender, note, maple));
    }

    public void Throw()
    {
        if (disposed || locked || !SystemParameters.ClientAreaAnimation) return;
        outgoing?.Dismiss();
        var layer = new Glass();
        layer.Closed += (_, _) => { if (outgoing == layer) outgoing = null; };
        outgoing = layer;
        layer.Present(SnowMail.Departure);
    }

    public void DismissArrival() => incoming?.Dismiss();

    void UpdateSkies()
    {
        if (disposed) return;
        bool allowed = !locked && SystemParameters.ClientAreaAnimation;
        bool hasAmbient = allowed && snowfall && intensity > 0;
        if (hasAmbient && !overApps)
            desktopFocus ??= new DesktopFocus(UpdateSkies);
        else
        {
            desktopFocus?.Dispose();
            desktopFocus = null;
        }

        bool ambientVisible = hasAmbient && (overApps || desktopFocus?.HasFocus == true);
        string? preview = allowed ? previewScreen : null;
        if (!ambientVisible && preview == null) ClearSkies();
        else UpdateVisibleSkies(ambientVisible, preview);

        string status = (locked, SystemParameters.ClientAreaAnimation, preview, snowfall, intensity) switch
        {
            (true, _, _, _, _) => "Snowfall stops while Windows is locked.",
            (_, false, _, _, _) => "Snowfall is hidden because Windows animations are off.",
            (_, _, not null, _, _) when skies.ContainsKey(preview) => "Previewing snowfall for a few seconds.",
            (_, _, not null, _, _) => "Snowfall preview is unavailable on this display.",
            (_, _, _, false, _) => "Snowfall paused.",
            (_, _, _, _, 0) => "Intensity is 0%. Raise it to see snow.",
            _ when !overApps && desktopFocus?.IsAvailable != true => "The Windows desktop is unavailable.",
            _ when !ambientVisible => "Snowfall will appear when the Windows desktop has focus.",
            _ when skies.Count == 0 => "Snowfall is unavailable on this display.",
            _ => overApps ? "Snow is falling over apps." : "Snow is falling on the desktop."
        };
        if (WeatherStatus == status) return;
        WeatherStatus = status;
        WeatherChanged?.Invoke();
    }

    void UpdateVisibleSkies(bool ambientVisible, string? preview)
    {
        screens ??= Screen.AllScreens;
        // Shared budget keeps multiple 4K monitors from multiplying the WPF
        // animation clocks without a limit. The preview shares that budget.
        bool software = (RenderCapability.Tier >> 16) == 0;
        int budget = (software || lowPower ? 48 : 112) / Math.Max(1, ambientVisible ? screens.Length : 1);
        foreach (var screen in screens)
        {
            string key = screen.DeviceName;
            bool isPreview = key == preview;
            if (!ambientVisible && !isPreview)
            {
                if (skies.Remove(key, out var hidden)) hidden.Dismiss();
                continue;
            }
            if (!skies.TryGetValue(key, out var layer))
            {
                layer = new Glass();
                if (!layer.Open(screen)) continue;
                skies.Add(key, layer);
            }
            if (layer.Content is Snowfall field)
                field.Configure(isPreview ? Math.Max(35, ambientVisible ? intensity : 0) : intensity,
                    Math.Max(1, budget), lowPower);
        }
    }

    void ClearSkies()
    {
        foreach (var sky in skies.Values) sky.Dismiss();
        skies.Clear();
    }

    void ScreensChanged(object? sender, EventArgs e) => ui.InvokeAsync(Reset);

    void PreferenceChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(SystemParameters.ClientAreaAnimation) or nameof(SystemParameters.WorkArea))
            ui.InvokeAsync(Reset);
    }

    void SessionChanged(object sender, SessionSwitchEventArgs e)
    {
        if (e.Reason is SessionSwitchReason.SessionLock or SessionSwitchReason.SessionUnlock)
            ui.InvokeAsync(() => { locked = e.Reason == SessionSwitchReason.SessionLock; Reset(); });
    }

    void Reset()
    {
        EndPreview();
        DismissArrival();
        outgoing?.Dismiss();
        ClearSkies();
        screens = null;
        UpdateSkies();
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        SystemEvents.DisplaySettingsChanged -= ScreensChanged;
        SystemEvents.SessionSwitch -= SessionChanged;
        SystemParameters.StaticPropertyChanged -= PreferenceChanged;
        desktopFocus?.Dispose();
        desktopFocus = null;
        Reset();
    }

    // WPF hit testing alone doesn't let another application's windows receive
    // input. Keep WS_EX_LAYERED from AllowsTransparency and pass clicks through
    // the entire surface, even the nontransparent pixels of the note.
    sealed class Glass : Window
    {
        const int ExtendedStyle = -20;
        const int ClickThrough = 0x20, ToolWindow = 0x80, NoActivate = 0x08000000;
        const uint NoZOrderOrActivation = 0x0004 | 0x0010;

        [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
        static extern int GetWindowLong(nint handle, int index);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongW")]
        static extern int SetWindowLong(nint handle, int index, int value);
        [DllImport("user32.dll")]
        static extern bool SetWindowPos(nint handle, nint after, int x, int y, int w, int h, uint flags);
        [DllImport("user32.dll")]
        static extern uint GetDpiForWindow(nint handle);

        readonly DispatcherTimer expiry = new();
        nint handle;
        bool closed;

        public Glass()
        {
            Width = Height = 8;
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            HorizontalContentAlignment = HorizontalAlignment.Stretch;
            VerticalContentAlignment = VerticalAlignment.Stretch;
            ShowActivated = ShowInTaskbar = Focusable = IsHitTestVisible = false;
            Topmost = true;
            expiry.Tick += (_, _) => Dismiss();
            Closed += (_, _) =>
            {
                closed = true;
                expiry.Stop();
                if (Content is Snowfall field) field.Configure(0, 0, false);
            };
        }

        public void Dismiss()
        {
            if (!closed) Close();
        }

        bool Place(int left, int top, int width, int height)
        {
            if (SetWindowPos(handle, 0, left, top, width, height, NoZOrderOrActivation)) return true;
            Close();
            return false;
        }

        bool Start(System.Drawing.Rectangle area)
        {
            if (area.Width <= 0 || area.Height <= 0) { Close(); return false; }
            handle = new WindowInteropHelper(this).EnsureHandle();
            const int flags = ClickThrough | ToolWindow | NoActivate;
            SetWindowLong(handle, ExtendedStyle, GetWindowLong(handle, ExtendedStyle) | flags);
            if ((GetWindowLong(handle, ExtendedStyle) & flags) != flags)
            {
                Close();
                return false;
            }
            Show();
            // The empty HWND must pick up the destination DPI before sizing,
            // even if the monitor starts at a negative physical coordinate.
            return Place(area.Left, area.Top, 8, 8);
        }

        public bool Open(Screen screen)
        {
            var rect = screen.WorkingArea;
            if (!Start(rect) || !Place(rect.Left, rect.Top, rect.Width, rect.Height)) return false;
            Content = new Snowfall();
            return true;
        }

        public void Present(Func<Size, Point, SnowMail> make)
        {
            var mouse = MouseCursor.Position;
            var area = Screen.FromPoint(mouse).WorkingArea;
            if (!Start(area)) return;
            var scale = Math.Max(1, GetDpiForWindow(handle) / 96d);
            var size = new Size(area.Width / scale, area.Height / scale);
            var point = new Point(Math.Clamp((mouse.X - area.Left) / scale, 0, size.Width),
                                  Math.Clamp((mouse.Y - area.Top) / scale, 0, size.Height));
            var mail = make(size, point);
            var bounds = mail.Bounds;
            int width = Math.Min(area.Width, (int)Math.Ceiling(bounds.Width * scale));
            int height = Math.Min(area.Height, (int)Math.Ceiling(bounds.Height * scale));
            int x = Math.Clamp((int)Math.Round(bounds.X * scale), 0, area.Width - width);
            int y = Math.Clamp((int)Math.Round(bounds.Y * scale), 0, area.Height - height);
            if (!Place(area.Left + x, area.Top + y, width, height)) return;
            Content = mail;
            expiry.Interval = TimeSpan.FromSeconds(mail.Lifetime);
            expiry.Start();
        }
    }
}

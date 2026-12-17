using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using Forms = System.Windows.Forms;
using PixelPoint = System.Drawing.Point;
using PixelRect = System.Drawing.Rectangle;

namespace SendSnow.Desktop;

public partial class QuickMenu : Window
{
    private readonly DesktopModel model;
    private readonly Action openMain, openSettings, openInbox;
    private bool closing;
    internal bool DismissedByDeactivation { get; private set; }
    internal bool DismissedByEscape { get; private set; }

    internal QuickMenu(DesktopModel model, Action openMain, Action openSettings, Action openInbox)
    {
        this.model = model;
        this.openMain = openMain;
        this.openSettings = openSettings;
        this.openInbox = openInbox;
        InitializeComponent();
        DataContext = model;
        UpdateInbox();
        model.PropertyChanged += ModelChanged;
        Closed += (_, _) => model.PropertyChanged -= ModelChanged;
        Closing += (_, _) => closing = true;
        Deactivated += (_, _) =>
        {
            if (closing) return;
            DismissedByDeactivation = true;
            Close();
        };
    }

    private void ModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(DesktopModel.Unread)) UpdateInbox();
    }

    private void UpdateInbox()
    {
        InboxButton.Content = model.Unread == 0 ? "Inbox" : $"Inbox ({model.Unread})";
    }

    private void OpenMain(object sender, RoutedEventArgs e) { Close(); openMain(); }
    private void OpenSettings(object sender, RoutedEventArgs e) { Close(); openSettings(); }
    private void OpenInbox(object sender, RoutedEventArgs e) { Close(); openInbox(); }
    private void ToggleWeather(object sender, RoutedEventArgs e) => model.ToggleSnowfall();
    private void ToggleConnection(object sender, RoutedEventArgs e) => model.ToggleConnection();

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        if (e.Key == Key.Escape)
        {
            DismissedByEscape = true;
            e.Handled = true;
            Close();
            return;
        }
        base.OnPreviewKeyDown(e);
    }

    internal void Present(PixelRect anchor)
    {
        var anchorCenter = new PixelPoint(anchor.Left + anchor.Width / 2, anchor.Top + anchor.Height / 2);
        var work = Forms.Screen.FromPoint(anchorCenter).WorkingArea;
        var hwnd = new WindowInteropHelper(this).EnsureHandle();

        // Move the hidden HWND onto the target monitor first so WPF lays out at that monitor's DPI.
        Move(hwnd, work.Left + work.Width / 2, work.Top + work.Height / 2);
        double scale = GetDpiForWindow(hwnd) / 96d;
        if (scale <= 0) scale = 1;
        int inset = (int)Math.Ceiling(8 * scale);
        var fit = PixelRect.Inflate(work, -inset, -inset);
        MaxHeight = Math.Max(1, fit.Height / scale);
        Width = Math.Min(Width, Math.Max(1, fit.Width / scale));
        ApplyTemplate();
        var content = (UIElement)Content;
        content.Measure(new Size(Width, MaxHeight));
        int width = Math.Min(fit.Width, (int)Math.Ceiling(Width * scale));
        int height = Math.Min(fit.Height, (int)Math.Ceiling(content.DesiredSize.Height * scale));
        var origin = Position(anchor, fit, width, height, inset);
        Move(hwnd, origin.X, origin.Y);
        Show();

        // WPF can adjust the client size during its first arrange; clamp the actual rectangle.
        if (GetWindowRect(hwnd, out var rect))
        {
            origin = Position(anchor, fit, rect.Right - rect.Left, rect.Bottom - rect.Top, inset);
            Move(hwnd, origin.X, origin.Y);
        }
        Activate();
        WeatherButton.Focus();
    }

    private static PixelPoint Position(PixelRect anchor, PixelRect work, int width, int height, int gap)
    {
        int x = anchor.Left + (anchor.Width - width) / 2;
        int below = anchor.Bottom + gap;
        int above = anchor.Top - gap - height;
        int y = below;

        // A taskbar on either vertical edge leaves room inward. A horizontal taskbar
        // and a flyout inside the work area use the larger free vertical span.
        if (anchor.Right <= work.Left)
        {
            x = Math.Max(work.Left, anchor.Right + gap);
            y = anchor.Top + (anchor.Height - height) / 2;
        }
        else if (anchor.Left >= work.Right)
        {
            x = Math.Min(work.Right, anchor.Left - gap) - width;
            y = anchor.Top + (anchor.Height - height) / 2;
        }
        else if (below + height > work.Bottom && (above >= work.Top || anchor.Top - work.Top > work.Bottom - anchor.Bottom))
        {
            y = above;
        }

        return new PixelPoint(
            Math.Clamp(x, work.Left, Math.Max(work.Left, work.Right - width)),
            Math.Clamp(y, work.Top, Math.Max(work.Top, work.Bottom - height)));
    }

    private static void Move(IntPtr hwnd, int x, int y)
    {
        SetWindowPos(hwnd, IntPtr.Zero, x, y, 0, 0, 0x0015); // SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOSIZE
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect { internal int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hwnd, out NativeRect bounds);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int width, int height, uint flags);
}

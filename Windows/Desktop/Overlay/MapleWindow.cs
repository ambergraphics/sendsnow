using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using PixelPoint = System.Drawing.Point;
using PixelRect = System.Drawing.Rectangle;
using CursorPosition = System.Windows.Forms.Cursor;
using Screen = System.Windows.Forms.Screen;
using SystemInformation = System.Windows.Forms.SystemInformation;

namespace SendSnow.Desktop;

// Zero-alpha pixels of this layered HWND are left to Windows hit-testing.
internal sealed class MapleWindow : Window
{
    private readonly DesktopModel model;
    private readonly Image sprite = new() { MaxHeight = 91, VerticalAlignment = VerticalAlignment.Bottom };
    private readonly Image accessory = new()
    {
        Width = 25, Height = 23, IsHitTestVisible = false,
        HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom
    };
    private readonly ScaleTransform facing = new(1, 1);
    private readonly ContextMenu careMenu = new() { Placement = PlacementMode.MousePoint };
    private readonly Dictionary<string, BitmapImage> art = new();
    private readonly DispatcherTimer idle = new(DispatcherPriority.Background);
    private readonly DispatcherTimer travel = new(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(42) };
    private readonly DispatcherTimer hold = new(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(24) };
    private readonly Stopwatch travelClock = new();
    private PixelRect work;
    private PixelPoint location, pointerDown, grabbedAt;
    private int widthPx, heightPx, travelStart, travelEnd;
    private bool dragging, reacting, suspending, closed;
    private int primaryButton;
    private double scale = 1;

    internal bool IsMenuOpen => careMenu.IsOpen;

    internal MapleWindow(DesktopModel model, Action visibilityChanged)
    {
        this.model = model;
        Width = 112;
        Height = 110;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ShowActivated = false;
        ShowInTaskbar = false;
        Topmost = true;
        Focusable = false;
        Title = "Maple";
        sprite.Cursor = Cursors.Hand;
        sprite.LayoutTransform = facing;
        AutomationProperties.SetName(sprite, "Maple");
        accessory.Margin = new Thickness(0, 0, 0, 5);
        var stage = new Grid();
        stage.Children.Add(sprite);
        stage.Children.Add(accessory);
        Content = stage;
        careMenu.PlacementTarget = sprite;
        foreach (var (label, action) in new[] { ("Feed", MapleCare.Feed), ("Pet", MapleCare.Pet), ("Play", MapleCare.Play) })
        {
            var item = new MenuItem { Header = label };
            item.Click += (_, _) => model.CareForMaple(action);
            careMenu.Items.Add(item);
        }

        careMenu.Closed += (_, _) => Dispatcher.InvokeAsync(visibilityChanged, DispatcherPriority.Background);
        careMenu.Closed += (_, _) => ScheduleIdle();
        sprite.MouseLeftButtonDown += StartDrag;
        sprite.MouseMove += Drag;
        sprite.MouseLeftButtonUp += (_, e) =>
        {
            if (!hold.IsEnabled) return;
            e.Handled = true;
            FinishDrag();
        };
        sprite.MouseRightButtonUp += (_, e) => { e.Handled = true; OpenCare(); };
        idle.Tick += (_, _) => IdlePose();
        travel.Tick += (_, _) => Walk();
        hold.Tick += (_, _) =>
        {
            if (GetAsyncKeyState(primaryButton) < 0) UpdateDrag();
            else FinishDrag();
        };
        Closed += (_, _) =>
        {
            closed = suspending = true;
            Stop();
        };
        Pose("Maple");
    }

    internal void Present()
    {
        if (Screen.PrimaryScreen is not { } screen) return;
        work = screen.WorkingArea;
        var hwnd = new WindowInteropHelper(this).EnsureHandle();
        const int ExtendedStyle = -20, ToolWindow = 0x80, NoActivate = 0x08000000;
        const int NoMove = 1, NoZOrder = 4, NoActivation = 16, FrameChanged = 32;
        SetWindowLong(hwnd, ExtendedStyle, GetWindowLong(hwnd, ExtendedStyle) | ToolWindow | NoActivate);
        SetWindowPos(hwnd, 0, work.Left + work.Width / 2, work.Top + work.Height / 2, 0, 0, 0x0015);
        uint dpi = GetDpiForWindow(hwnd);
        scale = dpi == 0 ? 1 : dpi / 96d;
        widthPx = (int)Math.Ceiling(Width * scale);
        heightPx = (int)Math.Ceiling(Height * scale);
        SetWindowPos(hwnd, 0, 0, 0, widthPx, heightPx, NoMove | NoZOrder | NoActivation | FrameChanged);
        Move(work.Left + (int)(HorizontalRange * model.MapleX), work.Top + (int)(VerticalRange * model.MapleY));
        if (!IsVisible) Show();
        // WPF can arrange the first frame after Show; pin the final rectangle again.
        Move(location.X, location.Y);
        ScheduleIdle();
    }

    private int HorizontalRange => Math.Max(0, work.Width - widthPx);
    private int VerticalRange => Math.Max(0, work.Height - heightPx);

    private void Move(int left, int top)
    {
        var next = new PixelPoint(Math.Clamp(left, work.Left, work.Left + HorizontalRange),
                                  Math.Clamp(top, work.Top, work.Top + VerticalRange));
        var hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd != 0 && SetWindowPos(hwnd, 0, next.X, next.Y, 0, 0, 0x0015)) location = next;
    }

    private void StartDrag(object sender, MouseButtonEventArgs e)
    {
        e.Handled = true;
        if (careMenu.IsOpen) return;
        StopMotion();
        Pose("Maple");
        pointerDown = CursorPosition.Position;
        grabbedAt = location;
        dragging = false;
        primaryButton = SystemInformation.MouseButtonsSwapped ? 2 : 1;
        // A no-activate window cannot rely on Win32 capture outside its hit region.
        hold.Start();
    }

    private void Drag(object sender, MouseEventArgs e)
    {
        if (hold.IsEnabled && e.LeftButton == MouseButtonState.Pressed) UpdateDrag();
    }

    private void UpdateDrag()
    {
        var point = CursorPosition.Position;
        int dx = point.X - pointerDown.X, dy = point.Y - pointerDown.Y;
        if (!dragging && Math.Max(Math.Abs(dx), Math.Abs(dy)) < 5 * scale) return;
        dragging = true;
        Move(grabbedAt.X + dx, grabbedAt.Y + dy);
    }

    private void FinishDrag()
    {
        UpdateDrag();
        hold.Stop();
        if (!dragging) OpenCare();
        else CommitDrag();
    }

    private void CommitDrag()
    {
        if (!dragging) return;
        dragging = false;
        model.MoveMaple(HorizontalRange == 0 ? 0 : (double)(location.X - work.Left) / HorizontalRange,
                        VerticalRange == 0 ? 1 : (double)(location.Y - work.Top) / VerticalRange);
        if (!suspending) ScheduleIdle();
    }

    private void OpenCare()
    {
        StopMotion();
        Pose("Maple");
        careMenu.IsOpen = true;
    }

    internal void React(MapleCare care)
    {
        if (!IsVisible) return;
        StopMotion();
        reacting = true;
        var (pose, extra) = care switch
        {
            MapleCare.Feed => ("MapleCrouch", "MapleBowl"),
            MapleCare.Pet => ("Maple", "MapleHeart"),
            _ => ("MapleLeap", "MapleYarn")
        };
        Pose(SystemParameters.ClientAreaAnimation ? pose : "Maple", extra);
        idle.Interval = TimeSpan.FromSeconds(2);
        idle.Start();
    }

    private void Pose(string name, string? extra = null)
    {
        sprite.Source = ImageFor(name);
        accessory.Source = extra is null ? null : ImageFor(extra);
    }

    private BitmapImage ImageFor(string name)
    {
        if (art.TryGetValue(name, out var image)) return image;
        image = new BitmapImage(new Uri($"pack://application:,,,/Assets/Pets/{name}.png"));
        image.Freeze();
        art.Add(name, image);
        return image;
    }

    private void ScheduleIdle()
    {
        if (!IsVisible || careMenu.IsOpen || hold.IsEnabled || suspending || reacting ||
            !SystemParameters.ClientAreaAnimation) return;
        idle.Stop();
        idle.Interval = TimeSpan.FromSeconds(Random.Shared.Next(35, 57));
        idle.Start();
    }

    private void IdlePose()
    {
        idle.Stop();
        if (reacting)
        {
            reacting = false;
            Pose("Maple");
            ScheduleIdle();
            return;
        }
        if (!IsVisible || !SystemParameters.ClientAreaAnimation) return;
        if (Random.Shared.Next(3) == 0 && sprite.Source != ImageFor("MapleSleep"))
        {
            Pose("MapleSleep");
            idle.Interval = TimeSpan.FromSeconds(7);
            idle.Start();
            return;
        }

        travelStart = location.X;
        int drift = (int)(115 * scale);
        int home = work.Left + (int)(HorizontalRange * model.MapleX);
        int left = Math.Clamp(home - drift, work.Left, work.Left + HorizontalRange);
        int right = Math.Clamp(home + drift, work.Left, work.Left + HorizontalRange);
        travelEnd = travelStart > (left + right) / 2 ? left : right;
        if (travelEnd == travelStart)
        {
            Pose("Maple");
            ScheduleIdle();
            return;
        }
        facing.ScaleX = travelEnd > travelStart ? 1 : -1;
        Pose("MapleLeap");
        travelClock.Restart();
        travel.Start();
    }

    private void Walk()
    {
        var t = Math.Clamp(travelClock.Elapsed.TotalSeconds / 2.2, 0, 1);
        var easing = t * t * (3 - 2 * t);
        Move((int)Math.Round(travelStart + (travelEnd - travelStart) * easing), location.Y);
        if (t < 1) return;
        travel.Stop();
        Pose("Maple");
        ScheduleIdle();
    }

    internal void ResetMotion()
    {
        StopMotion();
        Pose("Maple");
        ScheduleIdle();
    }

    internal void Suspend()
    {
        suspending = true;
        Stop();
        Hide();
        suspending = false;
    }

    internal void Dismiss()
    {
        if (!closed) Close();
    }

    private void StopMotion()
    {
        travel.Stop();
        idle.Stop();
        reacting = false;
    }

    private void Stop()
    {
        StopMotion();
        careMenu.IsOpen = false;
        hold.Stop();
        CommitDrag();
        Pose("Maple");
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetWindowLong(nint hwnd, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] private static extern int SetWindowLong(nint hwnd, int index, int style);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(nint hwnd);
    [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint hwnd, nint after, int x, int y, int w, int h, uint flags);
}

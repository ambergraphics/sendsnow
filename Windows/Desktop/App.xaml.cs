using System;
using System.ComponentModel;
using System.Drawing;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading;
using System.Windows;
using Forms = System.Windows.Forms;
using PixelPoint = System.Drawing.Point;
using PixelRect = System.Drawing.Rectangle;

namespace SendSnow.Desktop;

public partial class App : Application
{
    private EventWaitHandle? wake;
    private RegisteredWaitHandle? listener;
    private TrayIcon? tray;
    private QuickMenu? quickMenu;
    private long trayClickDismissedAt;
    private Icon? icon;
    private SnowOverlay? overlay;
    private DesktopMaple? maple;
    private DesktopModel? model;
    private MainWindow? window;
    private bool exiting;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // A second launch should reopen the tray window, never create a second
        // live subscription (or display a second copy of the desktop overlay).
        wake = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\SendSnow.Desktop.v1", out bool first);
        if (!first)
        {
            wake.Set();
            Shutdown();
            return;
        }
        try
        {
            var settings = Settings.Load();
            overlay = new SnowOverlay();
            model = new DesktopModel(settings, overlay);
        }
        catch (Exception error) when (error is JsonException or InvalidDataException or CryptographicException or UnauthorizedAccessException or IOException)
        {
            MessageBox.Show("SendSnow couldn’t open its saved profile. Check that you’re using the original Windows account and can write to your local app data folder.",
                "SendSnow", MessageBoxButton.OK, MessageBoxImage.Warning);
            Shutdown(1);
            return;
        }

        window = new MainWindow(model);
        MainWindow = window;
        window.Closing += HideToTray;
        window.QuickMenuRequested += OpenQuickMenuFromMain;
        SetupTray();
        listener = ThreadPool.RegisterWaitForSingleObject(wake, (_, _) =>
            Dispatcher.InvokeAsync(() => Open()), null, Timeout.Infinite, false);
        window.Show();
        model.Start();
        maple = new DesktopMaple(model);
    }

    private void SetupTray()
    {
        if (window == null || model == null) return;
        using var source = GetResourceStream(new Uri("pack://application:,,,/Assets/SendSnow.ico")).Stream;
        using var original = new Icon(source, 32, 32);
        icon = (Icon)original.Clone();
        tray = new TrayIcon(icon);
        tray.OpenRequested += anchor =>
        {
            // Explorer may deactivate the flyout on button-down before delivering activation.
            if (trayClickDismissedAt != 0 && Environment.TickCount64 - trayClickDismissedAt < Forms.SystemInformation.DoubleClickTime)
            {
                trayClickDismissedAt = 0;
                return;
            }
            ShowQuickMenu(anchor);
        };
        tray.ContextRequested += ShowTrayContext;
        tray.InvitationOpened += () => Open(window.ShowFriends);
        model.Invitation += () =>
        {
            if (!window.IsActive) tray.ShowInvitation();
        };
        model.Changed += UpdateTray;
        UpdateTray();
    }

    private void ShowTrayContext(PixelPoint anchor)
    {
        if (window == null || model == null || tray == null) return;
        quickMenu?.Close();
        string inboxLabel = model.Unread == 0 ? "Inbox" : $"Inbox ({model.Unread})";
        tray.ShowContext(anchor, new (string, Action?)[]
        {
            ("Open SendSnow", () => Open()),
            ("Send a snowball", () => Open(window.ShowComposer)),
            (inboxLabel, () => Open(window.ShowInbox)),
            ("Friends", () => Open(window.ShowFriends)),
            ("Settings", () => Open(window.ShowSettings)),
            (model.ConnectionAction, model.ToggleConnection),
            ("", null),
            (model.SnowfallAction, model.ToggleSnowfall),
            ("Quit SendSnow", () => { exiting = true; Shutdown(); })
        });
    }

    private void OpenQuickMenuFromMain(FrameworkElement trigger)
    {
        var topLeft = trigger.PointToScreen(new System.Windows.Point());
        var bottomRight = trigger.PointToScreen(new System.Windows.Point(trigger.ActualWidth, trigger.ActualHeight));
        var bounds = PixelRect.FromLTRB((int)topLeft.X, (int)topLeft.Y, (int)bottomRight.X, (int)bottomRight.Y);
        ShowQuickMenu(bounds, trigger);
    }

    private void ShowQuickMenu(PixelRect anchor, FrameworkElement? trigger = null)
    {
        if (exiting || window == null || model == null) return;
        if (quickMenu != null)
        {
            quickMenu.Close();
            return;
        }

        var menu = new QuickMenu(model, () => Open(), () => Open(window.ShowSettings), () => Open(window.ShowInbox));
        quickMenu = menu;
        menu.Closed += (_, _) =>
        {
            quickMenu = null;
            if (trigger == null && menu.DismissedByDeactivation && anchor.Contains(Forms.Cursor.Position))
                trayClickDismissedAt = Environment.TickCount64;
            if (!menu.DismissedByEscape || exiting) return;
            if (trigger != null && window.IsVisible)
            {
                window.Activate();
                trigger.Focus();
            }
            else tray?.RestoreFocus();
        };
        menu.Present(anchor);
    }

    private void UpdateTray()
    {
        if (model == null || tray == null) return;
        string badge = model.Unread == 0 ? "" : $" ({model.Unread})";
        tray.UpdateTooltip("SendSnow · " + model.ConnectionLabel + badge);
    }

    private void HideToTray(object? sender, CancelEventArgs args)
    {
        if (exiting || window == null) return;
        args.Cancel = true;
        window.Hide();
    }

    private void Open(Action? navigate = null)
    {
        if (exiting || window == null) return;
        if (!window.IsVisible) window.Show();
        if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
        window.Activate();
        navigate?.Invoke();
    }

    protected override void OnSessionEnding(SessionEndingCancelEventArgs e)
    {
        exiting = true;
        base.OnSessionEnding(e);
    }

    protected override void OnExit(ExitEventArgs e)
    {
        exiting = true;
        listener?.Unregister(null);
        wake?.Dispose();
        tray?.Dispose();
        icon?.Dispose();
        maple?.Dispose();
        model?.Dispose();
        overlay?.Dispose();
        base.OnExit(e);
    }
}

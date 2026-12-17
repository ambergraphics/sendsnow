using System;
using System.ComponentModel;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;

namespace SendSnow.Desktop;

// Keep the desktop companion independent of incoming snow mail and ambient snow.
internal sealed class DesktopMaple : IDisposable
{
    private readonly DesktopModel model;
    private readonly Dispatcher ui = Dispatcher.CurrentDispatcher;
    private DesktopFocus? desktop;
    private MapleWindow? cat;
    private bool locked, disposed;

    internal DesktopMaple(DesktopModel model)
    {
        this.model = model;
        model.PropertyChanged += ModelChanged;
        model.MapleCaredFor += Care;
        SystemEvents.DisplaySettingsChanged += ScreensChanged;
        SystemEvents.SessionSwitch += SessionChanged;
        SystemParameters.StaticPropertyChanged += PreferenceChanged;
        SyncPreference();
    }

    private void ModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(DesktopModel.MapleVisible)) SyncPreference();
    }

    private void SyncPreference()
    {
        if (model.MapleVisible)
        {
            desktop ??= new DesktopFocus(UpdateVisibility);
            UpdateVisibility();
        }
        else Clear();
    }

    private void UpdateVisibility()
    {
        if (disposed || !model.MapleVisible || locked)
        {
            Hide();
            return;
        }
        if (desktop?.HasFocus != true)
        {
            if (cat?.IsMenuOpen != true) Hide();
            return;
        }

        cat ??= new MapleWindow(model, UpdateVisibility);
        if (!cat.IsVisible) cat.Present();
    }

    private void Care(MapleCare action) => cat?.React(action);

    private void ScreensChanged(object? sender, EventArgs e) => ui.InvokeAsync(() =>
    {
        cat?.Dismiss();
        cat = null;
        UpdateVisibility();
    });

    private void SessionChanged(object sender, SessionSwitchEventArgs e)
    {
        if (e.Reason is not (SessionSwitchReason.SessionLock or SessionSwitchReason.SessionUnlock)) return;
        ui.InvokeAsync(() =>
        {
            locked = e.Reason == SessionSwitchReason.SessionLock;
            UpdateVisibility();
        });
    }

    private void PreferenceChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(SystemParameters.ClientAreaAnimation))
            ui.InvokeAsync(() => cat?.ResetMotion());
        if (e.PropertyName == nameof(SystemParameters.WorkArea))
            ScreensChanged(sender, EventArgs.Empty);
    }

    private void Hide()
    {
        if (cat?.IsVisible == true) cat.Suspend();
    }

    private void Clear()
    {
        desktop?.Dispose();
        desktop = null;
        cat?.Dismiss();
        cat = null;
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        model.PropertyChanged -= ModelChanged;
        model.MapleCaredFor -= Care;
        SystemEvents.DisplaySettingsChanged -= ScreensChanged;
        SystemEvents.SessionSwitch -= SessionChanged;
        SystemParameters.StaticPropertyChanged -= PreferenceChanged;
        Clear();
    }
}

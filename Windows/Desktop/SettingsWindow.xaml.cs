using System;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Input;

namespace SendSnow.Desktop;

public partial class SettingsWindow : Window
{
    internal SettingsWindow(DesktopModel model)
    {
        InitializeComponent();
        DataContext = model;

        var assembly = typeof(SettingsWindow).Assembly;
        VersionValue.Text = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?
            .InformationalVersion.Split('+')[0] ?? "Unavailable";
        BuildValue.Text = assembly.GetCustomAttribute<AssemblyFileVersionAttribute>()?.Version ?? "Unavailable";
        ArchitectureValue.Text = RuntimeInformation.ProcessArchitecture.ToString().ToUpperInvariant();

        Loaded += (_, _) => DesktopTab.Focus();
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        if (Owner == null) return;

        var screen = System.Windows.Forms.Screen.FromHandle(new System.Windows.Interop.WindowInteropHelper(Owner).Handle);
        var scale = System.Windows.Media.VisualTreeHelper.GetDpi(Owner);
        Width = Math.Min(Width, screen.WorkingArea.Width / scale.DpiScaleX);
        Height = Math.Min(Height, screen.WorkingArea.Height / scale.DpiScaleY);
    }

    private void OnShortcut(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Escape) return;
        e.Handled = true;
        Close();
    }
}

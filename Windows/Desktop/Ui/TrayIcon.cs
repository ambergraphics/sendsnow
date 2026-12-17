using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Interop;

namespace SendSnow.Desktop;

internal sealed class TrayIcon : IDisposable
{
    private const int Callback = 0x8001;
    private const int ContextMenu = 0x007B;
    private const int Select = 0x0400;
    private const int KeySelect = 0x0401;
    private const int BalloonClick = 0x0405;
    private const uint Add = 0, Modify = 1, Delete = 2, SetFocus = 3, SetVersion = 4;
    private const uint MessageFlag = 1, IconFlag = 2, TipFlag = 4, InfoFlag = 16, ShowTipFlag = 128;
    private readonly HwndSource host;
    private readonly Icon icon;
    private readonly int taskbarCreated = RegisterWindowMessage("TaskbarCreated");
    private string tooltip = "SendSnow";
    private bool version4;

    internal event Action<Rectangle>? OpenRequested;
    internal event Action<Point>? ContextRequested;
    internal event Action? InvitationOpened;

    internal TrayIcon(Icon icon)
    {
        this.icon = icon;
        // A hidden top-level HWND receives Explorer's TaskbarCreated broadcast.
        host = new HwndSource(new HwndSourceParameters("SendSnow notification area")
        {
            WindowStyle = unchecked((int)0x80000000), // WS_POPUP, initially hidden
            Width = 1,
            Height = 1
        });
        host.AddHook(Receive);
        Register();
    }

    private NotifyData Data(uint flags = 0) => new()
    {
        Size = (uint)Marshal.SizeOf<NotifyData>(),
        Window = host.Handle,
        Id = 1,
        Flags = flags,
        Callback = Callback,
        Icon = icon.Handle,
        Tip = tooltip,
        Info = "",
        Title = ""
    };

    private void Register()
    {
        var data = Data(MessageFlag | IconFlag | TipFlag | ShowTipFlag);
        if (!Shell_NotifyIcon(Add, ref data)) return;
        data.VersionOrTimeout = 4;
        version4 = Shell_NotifyIcon(SetVersion, ref data);
    }

    internal void UpdateTooltip(string text)
    {
        if (tooltip == text) return;
        tooltip = text;
        var data = Data(TipFlag | ShowTipFlag);
        Shell_NotifyIcon(Modify, ref data);
    }

    internal void ShowInvitation()
    {
        var data = Data(InfoFlag);
        data.Title = "SendSnow";
        data.Info = "A new invitation is waiting in Friends.";
        data.InfoFlags = 0x81; // NIIF_INFO | NIIF_RESPECT_QUIET_TIME
        data.VersionOrTimeout = 4500;
        Shell_NotifyIcon(Modify, ref data);
    }

    internal void RestoreFocus()
    {
        var data = Data();
        Shell_NotifyIcon(SetFocus, ref data);
    }

    internal void ShowContext(Point anchor, IReadOnlyList<(string Text, Action? Action)> entries)
    {
        var menu = CreatePopupMenu();
        if (menu == IntPtr.Zero) return;

        int command;
        try
        {
            for (int i = 0; i < entries.Count; i++)
            {
                var (text, action) = entries[i];
                AppendMenu(menu, action is null ? 0x800u : 0u, (UIntPtr)(i + 1), text);
            }
            SetForegroundWindow(host.Handle);
            uint alignment = GetSystemMetrics(40) != 0 ? 8u : 0u; // SM_MENUDROPALIGNMENT
            command = TrackPopupMenu(menu, 0x0102 | alignment, anchor.X, anchor.Y, 0, host.Handle, IntPtr.Zero);
            PostMessage(host.Handle, 0, IntPtr.Zero, IntPtr.Zero);
        }
        finally
        {
            DestroyMenu(menu);
        }

        if (command > 0 && command <= entries.Count) entries[command - 1].Action?.Invoke();
        else RestoreFocus();
    }

    private IntPtr Receive(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (message == taskbarCreated)
        {
            Register();
            return IntPtr.Zero;
        }
        if (message != Callback) return IntPtr.Zero;

        int notification = (int)(lParam.ToInt64() & 0xFFFF);
        if (notification is BalloonClick)
        {
            InvitationOpened?.Invoke();
            handled = true;
        }
        else if (notification is Select or KeySelect || (!version4 && notification == 0x0202))
        {
            var point = version4 ? Unpack(wParam) : Cursor();
            OpenRequested?.Invoke(IconBounds(point));
            handled = true;
        }
        else if (notification is ContextMenu || (!version4 && notification == 0x0205))
        {
            var cursor = Cursor();
            var bounds = IconBounds(cursor);
            // The context callback does not define packed coordinates. Keyboard context may
            // arrive with the mouse on a different monitor, so prefer the icon rectangle.
            var point = bounds.Contains(cursor) ? cursor : new Point(bounds.Left + bounds.Width / 2, bounds.Top + bounds.Height / 2);
            ContextRequested?.Invoke(point);
            handled = true;
        }
        return IntPtr.Zero;
    }

    private Rectangle IconBounds(Point fallback)
    {
        var identifier = new NotifyIdentifier { Size = (uint)Marshal.SizeOf<NotifyIdentifier>(), Window = host.Handle, Id = 1 };
        if (Shell_NotifyIconGetRect(ref identifier, out var rect) == 0 && rect.Right > rect.Left && rect.Bottom > rect.Top)
            return Rectangle.FromLTRB(rect.Left, rect.Top, rect.Right, rect.Bottom);

        return new Rectangle(fallback.X, fallback.Y, 1, 1);
    }

    private static Point Unpack(IntPtr value)
    {
        long packed = value.ToInt64();
        return new Point(unchecked((short)packed), unchecked((short)(packed >> 16)));
    }

    private static Point Cursor()
    {
        GetCursorPos(out var point);
        return new Point(point.X, point.Y);
    }

    public void Dispose()
    {
        var data = Data();
        Shell_NotifyIcon(Delete, ref data);
        host.Dispose();
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct NotifyData
    {
        internal uint Size;
        internal IntPtr Window;
        internal uint Id, Flags, Callback;
        internal IntPtr Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] internal string Tip;
        internal uint State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] internal string Info;
        internal uint VersionOrTimeout;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] internal string Title;
        internal uint InfoFlags;
        internal Guid Guid;
        internal IntPtr BalloonIcon;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NotifyIdentifier
    {
        internal uint Size;
        internal IntPtr Window;
        internal uint Id;
        internal Guid Guid;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect { internal int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)]
    private struct NativePoint { internal int X, Y; }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] private static extern bool Shell_NotifyIcon(uint operation, ref NotifyData data);
    [DllImport("shell32.dll")] private static extern int Shell_NotifyIconGetRect(ref NotifyIdentifier identifier, out NativeRect bounds);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int RegisterWindowMessage(string name);
    [DllImport("user32.dll")] private static extern bool GetCursorPos(out NativePoint point);
    [DllImport("user32.dll")] private static extern IntPtr CreatePopupMenu();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern bool AppendMenu(IntPtr menu, uint flags, UIntPtr id, string text);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] private static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll")] private static extern int TrackPopupMenu(IntPtr menu, uint flags, int x, int y, int reserved, IntPtr window, IntPtr rect);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool DestroyMenu(IntPtr menu);
}

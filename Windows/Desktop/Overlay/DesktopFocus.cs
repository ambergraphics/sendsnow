using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Threading;

namespace SendSnow.Desktop;

// Observes Explorer's desktop focus (including Show Desktop / Win+D).
// It never changes Explorer window parenting or the Z order of other apps.
internal sealed class DesktopFocus : IDisposable
{
    private const uint ForegroundChanged = 0x0003;
    private readonly Dispatcher dispatcher = Dispatcher.CurrentDispatcher;
    private readonly WinEvent callback;
    private nint hook;
    private bool pending;

    public DesktopFocus(Action changed)
    {
        callback = (_, _, _, _, _, _, _) =>
        {
            if (pending || hook == 0) return;
            pending = true;
            dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() =>
            {
                pending = false;
                if (hook != 0) changed();
            }));
        };
        // WINEVENT_OUTOFCONTEXT delivers callbacks on the registering UI thread.
        hook = SetWinEventHook(ForegroundChanged, ForegroundChanged, 0, callback, 0, 0, 0);
    }

    public bool IsAvailable => hook != 0 && GetShellWindow() != 0;

    public bool HasFocus
    {
        get
        {
            var shell = GetShellWindow();
            var foreground = GetForegroundWindow();
            if (hook == 0 || shell == 0 || foreground == 0) return false;
            if (foreground == shell) return true;
            GetWindowThreadProcessId(shell, out uint explorer);
            GetWindowThreadProcessId(foreground, out uint active);
            if (explorer == 0 || active != explorer) return false;
            var name = new StringBuilder(32);
            return GetClassName(foreground, name, name.Capacity) != 0 &&
                name.ToString() is "WorkerW" or "Progman" &&
                FindWindowEx(foreground, 0, "SHELLDLL_DefView", null) != 0;
        }
    }

    public void Dispose()
    {
        if (hook == 0) return;
        UnhookWinEvent(hook);
        hook = 0;
    }

    private delegate void WinEvent(nint hook, uint type, nint window, int objectId, int childId, uint thread, uint time);

    [DllImport("user32.dll")]
    private static extern nint SetWinEventHook(uint eventMin, uint eventMax, nint module, WinEvent callback,
        uint process, uint thread, uint flags);

    [DllImport("user32.dll")]
    private static extern bool UnhookWinEvent(nint hook);

    [DllImport("user32.dll")]
    private static extern nint GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern nint GetShellWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(nint window, out uint process);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(nint window, StringBuilder className, int capacity);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern nint FindWindowEx(nint parent, nint after, string className, string? windowName);
}

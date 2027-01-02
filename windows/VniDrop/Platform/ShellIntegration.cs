using System.Runtime.InteropServices;
using VniDrop.Core;

namespace VniDrop.Platform;

/// <summary>
/// VniDrop's icon in the notification area and the progress on its taskbar button. Both belong to the main
/// window: the shell reports through its messages, including when Explorer restarts and forgets them.
/// </summary>
public sealed class ShellIntegration : IDisposable
{
    private const uint IconId = 1;
    private const uint CallbackMessage = 0x8000 + 1; // WM_APP + 1
    private const nuint SubclassId = 1;

    private readonly nint window;
    private readonly Action open;
    private readonly Action quit;
    private readonly Func<(string? Activity, string? Attention)> status;
    private readonly SubclassProcedure procedure; // The shell keeps only a pointer to it.
    private readonly uint taskbarCreated = RegisterWindowMessageW("TaskbarCreated");
    private readonly uint taskbarButtonCreated = RegisterWindowMessageW("TaskbarButtonCreated");
    private readonly nint icon;
    private readonly ITaskbarList3? taskbar;
    private string tooltip = "VniDrop";
    private TaskbarProgress progress = TaskbarProgress.None;
    private bool menuOpen;
    private bool disposed;

    /// <summary>The icon is there, so a hidden window can be opened again.</summary>
    public bool IconVisible { get; private set; }

    public ShellIntegration(nint window, string iconPath, Action open, Action quit, Func<(string? Activity, string? Attention)> status)
    {
        this.window = window;
        this.open = open;
        this.quit = quit;
        this.status = status;
        procedure = Receive;
        var dpi = GetDpiForWindow(window);
        icon = LoadImageW(0, iconPath, 1, GetSystemMetricsForDpi(49, dpi), GetSystemMetricsForDpi(50, dpi), 0x10);
        try
        {
            taskbar = (ITaskbarList3)new TaskbarList();
            taskbar.HrInit();
        }
        catch (COMException) { taskbar = null; }
        SetWindowSubclass(window, procedure, SubclassId, 0);
        AddIcon();
    }

    public void SetStatus(string? activity)
    {
        var text = activity is null ? "VniDrop" : "VniDrop\n" + activity;
        if (text == tooltip) return;
        tooltip = text;
        if (!IconVisible) return;
        var data = IconData();
        Shell_NotifyIconW(1, ref data);
    }

    public void SetProgress(TaskbarProgress value)
    {
        if (progress == value) return;
        progress = value;
        ApplyProgress();
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        if (IconVisible)
        {
            var data = IconData();
            Shell_NotifyIconW(2, ref data);
            IconVisible = false;
        }
        RemoveWindowSubclass(window, procedure, SubclassId);
        if (icon != 0) DestroyIcon(icon);
    }

    private void AddIcon()
    {
        var data = IconData();
        IconVisible = icon != 0 && Shell_NotifyIconW(0, ref data);
        if (!IconVisible) return;
        data.VersionOrTimeout = 4;
        Shell_NotifyIconW(4, ref data);
    }

    private NotifyIconData IconData() => new()
    {
        Size = (uint)Marshal.SizeOf<NotifyIconData>(),
        Window = window,
        Id = IconId,
        Flags = 0x1 | 0x2 | 0x4 | 0x80, // message, icon, tip, and show the standard tip
        CallbackMessage = CallbackMessage,
        Icon = icon,
        Tip = tooltip.Length > 127 ? tooltip[..127] : tooltip,
        Info = "",
        InfoTitle = "",
    };

    private void ApplyProgress()
    {
        try
        {
            if (!progress.Visible) taskbar?.SetProgressState(window, 0);
            else if (progress.Fraction is { } fraction)
            {
                taskbar?.SetProgressState(window, 2);
                taskbar?.SetProgressValue(window, (ulong)(fraction * 1000), 1000);
            }
            else taskbar?.SetProgressState(window, 1);
        }
        // Explorer can be restarting; TaskbarButtonCreated applies it again.
        catch (COMException) { }
    }

    private nint Receive(nint target, uint message, nint wParam, nint lParam, nuint id, nuint data)
    {
        if (message == taskbarCreated) AddIcon();
        else if (message == taskbarButtonCreated) ApplyProgress();
        else if (message == CallbackMessage)
        {
            switch ((uint)(lParam & 0xFFFF))
            {
                case 0x400: // NIN_SELECT
                case 0x401: // NIN_KEYSELECT
                    open();
                    break;
                case 0x7B: // WM_CONTEXTMENU, with the position in wParam
                    ShowMenu((short)(wParam & 0xFFFF), (short)((wParam >> 16) & 0xFFFF));
                    break;
            }
            return 0;
        }
        return DefSubclassProc(target, message, wParam, lParam);
    }

    private void ShowMenu(int x, int y)
    {
        if (menuOpen) return;
        menuOpen = true;
        var menu = CreatePopupMenu();
        try
        {
            var (activity, attention) = status();
            if (activity is not null)
            {
                AppendMenuW(menu, 0x1 | 0x2, 0, activity);
                AppendMenuW(menu, 0x800, 0, null);
            }
            AppendMenuW(menu, 0, 1, Strings.Get("button_open_app"));
            if (attention is not null) AppendMenuW(menu, 0, 1, attention);
            AppendMenuW(menu, 0x800, 0, null);
            AppendMenuW(menu, 0, 2, Strings.Get("tray_quit"));
            SetMenuDefaultItem(menu, 1, 0);
            // Without the foreground, the menu would stay open after a click elsewhere.
            SetForegroundWindow(window);
            var chosen = TrackPopupMenuEx(menu, 0x100 | 0x80 | 0x2, x, y, window, 0);
            PostMessageW(window, 0, 0, 0);
            if (chosen == 1) open();
            else if (chosen == 2) quit();
        }
        finally
        {
            DestroyMenu(menu);
            menuOpen = false;
        }
    }

    public static void BringToForeground(nint window) => SetForegroundWindow(window);

    private delegate nint SubclassProcedure(nint window, uint message, nint wParam, nint lParam, nuint id, nuint data);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct NotifyIconData
    {
        public uint Size;
        public nint Window;
        public uint Id;
        public uint Flags;
        public uint CallbackMessage;
        public nint Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
        public uint State;
        public uint StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
        public uint VersionOrTimeout;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
        public uint InfoFlags;
        public Guid Item;
        public nint BalloonIcon;
    }

    [ComImport, Guid("56FDF344-FD6D-11D0-958A-006097C9A090")]
    private class TaskbarList;

    // The order is the COM vtable order; the methods VniDrop does not call hold their places.
    [ComImport, Guid("EA1AFB91-9E28-4B86-90E9-9E9F8A5EEFAF"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ITaskbarList3
    {
        void HrInit();
        void AddTab(nint window);
        void DeleteTab(nint window);
        void ActivateTab(nint window);
        void SetActiveAlt(nint window);
        void MarkFullscreenWindow(nint window, [MarshalAs(UnmanagedType.Bool)] bool fullscreen);
        void SetProgressValue(nint window, ulong completed, ulong total);
        void SetProgressState(nint window, int state);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool Shell_NotifyIconW(uint message, ref NotifyIconData data);
    [DllImport("comctl32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWindowSubclass(nint window, SubclassProcedure procedure, nuint id, nuint data);
    [DllImport("comctl32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RemoveWindowSubclass(nint window, SubclassProcedure procedure, nuint id);
    [DllImport("comctl32.dll")]
    private static extern nint DefSubclassProc(nint window, uint message, nint wParam, nint lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern uint RegisterWindowMessageW(string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern nint LoadImageW(nint instance, string name, uint type, int width, int height, uint flags);
    [DllImport("user32.dll")]
    private static extern int GetSystemMetricsForDpi(int index, uint dpi);
    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint window);
    [DllImport("user32.dll")]
    private static extern nint CreatePopupMenu();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool AppendMenuW(nint menu, uint flags, nuint id, string? text);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetMenuDefaultItem(nint menu, uint item, uint byPosition);
    [DllImport("user32.dll")]
    private static extern int TrackPopupMenuEx(nint menu, uint flags, int x, int y, nint window, nint parameters);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DestroyMenu(nint menu);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DestroyIcon(nint icon);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool PostMessageW(nint window, uint message, nint wParam, nint lParam);
}

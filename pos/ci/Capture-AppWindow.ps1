# Capture the cashier's own windows, not the whole desktop.
#
# The tour used to grab SystemInformation::VirtualScreen. On the CI runner that
# desktop holds the GitHub Actions host console, a wallpaper and a taskbar, so
# every screenshot showed a development machine instead of a shop till: the
# owner read a black terminal with runner JSON in it as our app leaking a
# console (it was `C:\ProgramData\GitHub\Host`, the runner logging itself).
#
# This takes the union of the visible top-level windows that belong to the app's
# process and nothing else. Dialogs are separate windows owned by the same
# process, so a dialog step captures the dialog together with the window behind
# it and never anything from another process.
function Save-AppWindow {
    param(
        [Parameter(Mandatory = $true)][int]$ProcessId,
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not ("TourCapture" -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class TourCapture
{
    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    // "left,top,right,bottom" of every visible top-level window this process
    // owns, or the empty string when it owns none. Windows smaller than 40x40
    // are skipped: a WPF app parks invisible helper windows at the origin and
    // one of those would otherwise pin the capture to 0,0.
    public static string Union(int targetProcessId)
    {
        int left = int.MaxValue, top = int.MaxValue, right = int.MinValue, bottom = int.MinValue;
        bool any = false;

        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
        {
            uint processId;
            GetWindowThreadProcessId(hWnd, out processId);
            if (processId != (uint)targetProcessId || !IsWindowVisible(hWnd)) return true;

            RECT rect;
            if (!GetWindowRect(hWnd, out rect)) return true;
            if (rect.Right - rect.Left < 40 || rect.Bottom - rect.Top < 40) return true;

            any = true;
            if (rect.Left < left) left = rect.Left;
            if (rect.Top < top) top = rect.Top;
            if (rect.Right > right) right = rect.Right;
            if (rect.Bottom > bottom) bottom = rect.Bottom;
            return true;
        }, IntPtr.Zero);

        return any ? left + "," + top + "," + right + "," + bottom : "";
    }
}
"@
    }

    $rect = [TourCapture]::Union($ProcessId)
    if ([string]::IsNullOrEmpty($rect)) {
        throw "capture: process $ProcessId has no visible window to capture"
    }

    $parts = $rect.Split(',')
    $left = [int]$parts[0]; $top = [int]$parts[1]
    $width = [int]$parts[2] - $left
    $height = [int]$parts[3] - $top
    if ($width -lt 100 -or $height -lt 100) {
        throw "capture: window rect is ${width}x${height} for process $ProcessId, too small to be the app"
    }

    Add-Type -AssemblyName System.Drawing
    $bitmap = New-Object System.Drawing.Bitmap $width, $height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen($left, $top, 0, 0, $bitmap.Size)
        $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    }
    finally {
        $graphics.Dispose()
        $bitmap.Dispose()
    }

    "captured $Path (${width}x${height} at $left,$top)"
}

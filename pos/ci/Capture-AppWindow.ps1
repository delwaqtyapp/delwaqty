# Capture the cashier's own windows, not the whole desktop.
#
# The tour used to grab SystemInformation::VirtualScreen. On the CI runner that
# desktop holds the GitHub Actions host console, a wallpaper and a taskbar, so
# every screenshot showed a development machine instead of a shop till: the
# owner read a black terminal with runner JSON in it as our app leaking a
# console (it was `C:\ProgramData\GitHub\Host`, the runner logging itself).
#
# Two modes, because one rect does not fit both kinds of step:
#   -Main    the largest visible top-level window the app owns: the till.
#   -Dialog  the app's foreground window, which is the dialog or screen that
#            step just opened, falling back to the till if the foreground
#            window belongs to another process. Capturing the union instead
#            would shrink a 560pt dialog into a corner of a 1920pt window and
#            make the words unreadable, which is the same as no capture.
function Save-AppWindow {
    param(
        [Parameter(Mandatory = $true)][int]$ProcessId,
        [Parameter(Mandatory = $true)][string]$Path,
        [switch]$Dialog,
        [string]$Label = ""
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

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    private static string AsRect(RECT rect)
    {
        return rect.Left + "," + rect.Top + "," + rect.Right + "," + rect.Bottom;
    }

    private static bool Usable(RECT rect)
    {
        // A WPF app parks invisible helper windows at the origin; one of those
        // would otherwise pin the capture to 0,0 or to a 1x1 rect.
        return rect.Right - rect.Left >= 100 && rect.Bottom - rect.Top >= 100;
    }

    // The window this process has in front right now - the dialog the step
    // just opened - or the empty string when another process owns the
    // foreground (a tooltip, a shell window, the runner's own console).
    public static string Foreground(int targetProcessId)
    {
        IntPtr handle = GetForegroundWindow();
        uint processId;
        GetWindowThreadProcessId(handle, out processId);
        if (processId != (uint)targetProcessId || !IsWindowVisible(handle)) return "";
        RECT rect;
        if (!GetWindowRect(handle, out rect) || !Usable(rect)) return "";
        return AsRect(rect);
    }

    // The largest visible top-level window this process owns: the till itself.
    public static string Largest(int targetProcessId)
    {
        long bestArea = 0;
        string best = "";

        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
        {
            uint processId;
            GetWindowThreadProcessId(hWnd, out processId);
            if (processId != (uint)targetProcessId || !IsWindowVisible(hWnd)) return true;

            RECT rect;
            if (!GetWindowRect(hWnd, out rect) || !Usable(rect)) return true;

            long area = (long)(rect.Right - rect.Left) * (rect.Bottom - rect.Top);
            if (area > bestArea) { bestArea = area; best = AsRect(rect); }
            return true;
        }, IntPtr.Zero);

        return best;
    }
}
"@
    }

    $rect = if ($Dialog) { [TourCapture]::Foreground($ProcessId) } else { "" }
    if ([string]::IsNullOrEmpty($rect) -and $Dialog) {
        # Loud on purpose: this picture is the till, not the dialog the step
        # opened, and a quiet fallback would let a reviewer believe they are
        # looking at a dialog capture when they are not.
        $step = if ([string]::IsNullOrEmpty($Label)) { "unknown step" } else { $Label }
        Write-Host "::warning::dialog capture fell back to the main window on step $step - the foreground window belonged to another process"
        if ($env:GITHUB_STEP_SUMMARY) {
            "- dialog capture fell back to the main window on step ``$step`` (foreground window belonged to another process)" |
                Out-File -FilePath $env:GITHUB_STEP_SUMMARY -Append -Encoding utf8
        }
        $rect = [TourCapture]::Largest($ProcessId)
    }
    if ([string]::IsNullOrEmpty($rect)) { $rect = [TourCapture]::Largest($ProcessId) }
    if ([string]::IsNullOrEmpty($rect)) {
        throw "capture: process $ProcessId has no visible window to capture"
    }

    $parts = $rect.Split(',')
    $left = [int]$parts[0]; $top = [int]$parts[1]
    $width = [int]$parts[2] - $left
    $height = [int]$parts[3] - $top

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

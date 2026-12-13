# Screenshots of the build machine are not screenshots of the product.
#
# The capture steps used to save the whole virtual screen, so every PNG carried
# the runner's desktop: a terminal full of CI logs behind the app, and in the
# corner the "Test Mode - Windows Server 2025 Datacenter" watermark. The login
# shot was handed to a merchant as "your cashier" with all of that in it.
#
# Save-WindowShot returns $true only when it cropped to the window, and it is
# the only thing it writes to the pipeline: the log lines go through Write-Host,
# because a function that returns a message and a boolean gives the caller a
# two-element array, and `if (-not (Save-WindowShot ...))` is then never true.
#
# So every capture goes through Save-WindowShot, which saves the app window's
# rectangle and nothing else. It fails OPEN on purpose: if the rectangle cannot
# be read or comes back degenerate, the full frame is saved and the function
# returns $false so the caller can say so in the log. A bad crop must never cost
# a run its screenshots; a silent one must never look like a good one.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not ("Win32WindowRect" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public struct Win32Rect { public int Left; public int Top; public int Right; public int Bottom; }
public static class Win32WindowRect {
    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out Win32Rect rect);
}
"@
}

function Save-WindowShot {
    param(
        [Parameter(Mandatory = $true)] $Process,
        [Parameter(Mandatory = $true)] [string] $Path
    )

    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $full = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $g = [System.Drawing.Graphics]::FromImage($full)
    $g.CopyFromScreen($bounds.Left, $bounds.Top, 0, 0, $full.Size)
    $g.Dispose()

    $rect = New-Object Win32Rect
    $haveRect = $false
    try {
        $Process.Refresh()
        if ($Process.MainWindowHandle -ne 0) {
            $haveRect = [Win32WindowRect]::GetWindowRect($Process.MainWindowHandle, [ref] $rect)
        }
    } catch { $haveRect = $false }

    # A maximised window's rect is the whole screen, taskbar included, so the
    # frame would still carry the clock and the runner's pinned icons. Clamp to
    # the screen's working area, which is the part Windows leaves to windows.
    $left = $rect.Left; $top = $rect.Top; $right = $rect.Right; $bottom = $rect.Bottom
    if ($haveRect) {
        try {
            $wa = [System.Windows.Forms.Screen]::FromHandle($Process.MainWindowHandle).WorkingArea
            $left = [Math]::Max($left, $wa.Left); $top = [Math]::Max($top, $wa.Top)
            $right = [Math]::Min($right, $wa.Right); $bottom = [Math]::Min($bottom, $wa.Bottom)
        } catch { "working area unavailable: $($_.Exception.Message)" }
    }

    $w = 0; $h = 0
    if ($haveRect) { $w = $right - $left; $h = $bottom - $top }

    if (-not $haveRect -or $w -lt 100 -or $h -lt 100) {
        $full.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
        $full.Dispose()
        Write-Host "window rect unavailable (w=$w h=$h): saved the FULL SCREEN to $Path"
        return $false
    }

    # Clamp to the captured frame, so a window hanging off the virtual screen
    # still crops inside the bitmap instead of throwing.
    $srcX = [Math]::Max(0, $left - $bounds.Left)
    $srcY = [Math]::Max(0, $top - $bounds.Top)
    $w = [Math]::Min($w, $full.Width - $srcX)
    $h = [Math]::Min($h, $full.Height - $srcY)
    if ($w -lt 100 -or $h -lt 100) {
        $full.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
        $full.Dispose()
        Write-Host "window rect outside the frame (w=$w h=$h): saved the FULL SCREEN to $Path"
        return $false
    }

    $crop = New-Object System.Drawing.Bitmap $w, $h
    $g2 = [System.Drawing.Graphics]::FromImage($crop)
    $g2.DrawImage(
        $full,
        (New-Object System.Drawing.Rectangle 0, 0, $w, $h),
        (New-Object System.Drawing.Rectangle $srcX, $srcY, $w, $h),
        [System.Drawing.GraphicsUnit]::Pixel)
    $g2.Dispose()
    $crop.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $crop.Dispose()
    $full.Dispose()
    Write-Host "saved the app window only ($w x $h, no desktop, no taskbar) to $Path"
    return $true
}

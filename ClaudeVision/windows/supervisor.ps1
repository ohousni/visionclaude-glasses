# Runs Claude Code in this console and keeps the PC awake meanwhile. Started by start.ps1.
# In background mode it does what always-on/run.sh does with tmux and systemd.
. "$PSScriptRoot\common.ps1"

function Write-VcLog($m) {
    [IO.File]::AppendAllText($VcLog, "$(Get-Date -Format s) $m`r`n")
}
# Quote one argument the way Windows programs parse their command line.
function ConvertTo-VcArg([string]$a) {
    if ($a -and $a -notmatch '[\s"]') { return $a }
    '"' + ($a -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class VcConsole {
    [StructLayout(LayoutKind.Sequential)] struct Coord { public short X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct Rect { public short Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct BufferInfo { public Coord Size, Cursor; public ushort Attributes; public Rect Window; public Coord MaxSize; }
    [StructLayout(LayoutKind.Explicit, CharSet = CharSet.Unicode)] struct KeyRecord {
        [FieldOffset(0)] public ushort EventType;
        [FieldOffset(4)] public int KeyDown;
        [FieldOffset(8)] public ushort Repeat;
        [FieldOffset(10)] public ushort VirtualKey;
        [FieldOffset(12)] public ushort ScanCode;
        [FieldOffset(14)] public char Char;
        [FieldOffset(16)] public uint Control;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr sec, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern bool GetConsoleScreenBufferInfo(IntPtr h, out BufferInfo info);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern bool ReadConsoleOutputCharacterW(IntPtr h, StringBuilder text, uint length, Coord at, out uint read);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern bool WriteConsoleInputW(IntPtr h, KeyRecord[] records, uint length, out uint written);
    [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);

    static IntPtr Open(string name) { return CreateFileW(name, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero); }

    // The text visible in this console, with runs of whitespace collapsed.
    public static string Screen() {
        IntPtr h = Open("CONOUT$");
        if (h == new IntPtr(-1)) return "";
        try {
            BufferInfo info;
            if (!GetConsoleScreenBufferInfo(h, out info)) return "";
            StringBuilder all = new StringBuilder();
            for (short y = info.Window.Top; y <= info.Window.Bottom; y++) {
                StringBuilder line = new StringBuilder(info.Size.X + 1);
                uint read; Coord at; at.X = 0; at.Y = y;
                if (ReadConsoleOutputCharacterW(h, line, (uint)info.Size.X, at, out read)) all.Append(line.ToString(0, Math.Min((int)read, line.Length))).Append(' ');
            }
            return System.Text.RegularExpressions.Regex.Replace(all.ToString(), @"\s+", " ");
        } finally { CloseHandle(h); }
    }

    public static bool PressEnter() {
        IntPtr h = Open("CONIN$");
        if (h == new IntPtr(-1)) return false;
        try {
            KeyRecord down = new KeyRecord();
            down.EventType = 1; down.KeyDown = 1; down.Repeat = 1; down.VirtualKey = 13; down.ScanCode = 28; down.Char = '\r';
            KeyRecord up = down; up.KeyDown = 0;
            uint written;
            return WriteConsoleInputW(h, new KeyRecord[] { down, up }, 2, out written);
        } finally { CloseHandle(h); }
    }
}
'@

$launch = Read-VcJson $VcLaunch
$argLine = (@($launch.args) | ForEach-Object { ConvertTo-VcArg $_ }) -join ' '
$self = Get-Process -Id $PID
Write-VcFile $VcRunFile (ConvertTo-Json @{ pid = $PID; started = $self.StartTime.ToUniversalTime().Ticks.ToString(); background = $launch.background })
[void][VcConsole]::SetThreadExecutionState([uint32]2147483649)   # continuous + system required: no idle sleep
Set-Location $VcSession

$code = 0; $quickExits = 0
try {
    while ($true) {
        Write-VcLog "starting Claude Code (background: $($launch.background))"
        $began = Get-Date
        $claude = Start-Process $launch.claude -ArgumentList $argLine -NoNewWindow -PassThru
        [void]$claude.Handle   # keeps ExitCode readable
        if ($launch.background) {
            # Claude Code asks to confirm development channels on every launch; answer only that.
            $until = (Get-Date).AddSeconds(60)
            while (-not $claude.HasExited -and (Get-Date) -lt $until) {
                if ([VcConsole]::Screen() -like '*I am using this for local development*') {
                    Start-Sleep -Milliseconds 300
                    $sent = [VcConsole]::PressEnter()
                    Write-VcLog "development-channel prompt confirmed: $sent"
                    break
                }
                Start-Sleep -Milliseconds 500
            }
        }
        $claude.WaitForExit()
        $code = $claude.ExitCode
        Write-VcLog "Claude Code exited with code $code"
        if (-not $launch.background) { break }
        if (((Get-Date) - $began).TotalSeconds -lt 60) { $quickExits++ } else { $quickExits = 0 }
        if ($quickExits -ge 5) { Write-VcLog 'gave up: Claude Code stopped 5 times within a minute of starting'; $code = 1; break }
        Start-Sleep -Seconds 15
    }
} finally {
    Remove-Item $VcRunFile -ErrorAction SilentlyContinue
    [void][VcConsole]::SetThreadExecutionState([uint32]2147483648)
}
exit $code

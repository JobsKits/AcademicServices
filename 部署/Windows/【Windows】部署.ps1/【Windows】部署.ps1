# 脚本自述：在当前后端配置、准备本地Go、编译并启动，不修改全局PATH或防火墙。
# 双击同级【Windows】部署.cmd包内的同名启动器进入；首次设置两组不同密码。-Check仅读取，不下载或写入。
param([switch]$Check,[switch]$Plan)
# Jobs enter-choice emphasis is display-only; input and business decisions stay with callers.
# BEGIN JOBS_TERMINAL_STYLE_V1 - session-only colors; no profile or registry changes.
function New-JobsTerminalStyleState {
    if ($PSVersionTable.PSVersion.Major -lt 5) { return @{ JobsTerminalPlainFallback = $true; Before = @{} } }
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or $Host.Name -ne 'ConsoleHost') { return $null }
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or [Console]::IsErrorRedirected) { return $null }
    if ((Test-Path Env:NO_COLOR) -or $env:TERM -ieq 'dumb' -or $env:PLAIN_OUTPUT -eq '1') { return $null }
    foreach ($key in [Environment]::GetEnvironmentVariables().Keys) {
        if ([string]$key -match '^(?i:SOURCE_?TREE)') { return $null }
    }
    if (-not ('Jobs.TerminalStyleV1.Native' -as [type])) {
        try {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
namespace Jobs.TerminalStyleV1 {
    public static class Native {
        [StructLayout(LayoutKind.Explicit, Size=20, CharSet=CharSet.Unicode)]
        public struct InputRecord {
            [FieldOffset(0)] public ushort Kind;
            [FieldOffset(4)] public int Down;
            [FieldOffset(8)] public ushort Repeat;
            [FieldOffset(10)] public ushort Key;
            [FieldOffset(12)] public ushort Scan;
            [FieldOffset(14)] public char Character;
            [FieldOffset(16)] public uint Modifiers;
        }
        [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int n);
        [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
        [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out uint mode);
        [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, uint mode);
        [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint milliseconds);
        [DllImport("kernel32.dll")] static extern bool GetNumberOfConsoleInputEvents(IntPtr h, out uint count);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)] static extern bool ReadConsoleInputW(IntPtr h, [Out] InputRecord[] records, uint count, out uint read);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)] static extern bool WriteConsoleInputW(IntPtr h, InputRecord[] records, uint count, out uint written);
        const string OwnerName = "JOBS_TERMINAL_STYLE_WINDOWS_OWNER";
        static readonly string[] Keys = { "10", "11", "4;0", "4;1", "4;2", "4;3", "4;4", "4;5", "4;6", "4;7", "4;8", "4;9", "4;10", "4;11", "4;12", "4;13", "4;14", "4;15" };
        static readonly string[] Hex = { "000000", "ff5f56", "5fd787", "ffd75f", "5fafff", "d787ff", "5fd7ff", "eeeeee", "9e9e9e", "ff8787", "87ffaf", "ffff87", "87bfff", "ffafff", "afffff", "ffffff" };
        static readonly Regex Reply = new Regex("\\x1b\\](?<key>10|11|4;[0-9]{1,2});(?<rgb>rgb:[0-9a-f]{1,4}/[0-9a-f]{1,4}/[0-9a-f]{1,4})(?:\\x07|\\x1b\\\\)", RegexOptions.IgnoreCase);
        public sealed class State {
            public IntPtr Input, Output;
            public uint OutputMode;
            public ConsoleColor Foreground, Background;
            public Dictionary<string,string> Original, Applied;
            public string Owner, PreviousOwner, Recovery;
            public bool Active, ModeChanged, Fallback;
            public Dictionary<string,string> EnvironmentBefore = new Dictionary<string,string>();
        }
        static string Escape(string key, string value) { return "\x1b]" + key + ";" + value + "\x07"; }
        static string Rgb(string hex) { return "rgb:" + hex.Substring(0,2) + "/" + hex.Substring(2,2) + "/" + hex.Substring(4,2); }
        static string Normal(string rgb) {
            string[] parts = rgb.Substring(4).Split('/');
            for (int n=0; n<3; n++) {
                int maximum = (1 << (4 * parts[n].Length)) - 1;
                int value = Convert.ToInt32(parts[n],16);
                parts[n] = ((value * 65535L + maximum/2) / maximum).ToString("x4");
            }
            return String.Join("/",parts);
        }
        // Preserve unrelated key/window records instead of consuming user input during color queries.
        static Dictionary<string,string> Query(State state) {
            uint pending;
            if (!GetNumberOfConsoleInputEvents(state.Input,out pending) || pending != 0) { return null; }
            StringBuilder commands = new StringBuilder();
            foreach (string key in Keys) { commands.Append(Escape(key,"?")); }
            Console.Write(commands.ToString());
            List<InputRecord> records = new List<InputRecord>();
            List<int> characterIndices = new List<int>();
            StringBuilder text = new StringBuilder();
            Dictionary<string,string> result = new Dictionary<string,string>();
            Stopwatch timer = Stopwatch.StartNew();
            try {
                while (timer.ElapsedMilliseconds < 600) {
                    if (result.Count == Keys.Length && GetNumberOfConsoleInputEvents(state.Input,out pending) && pending == 0) { break; }
                    if (WaitForSingleObject(state.Input,20) != 0) { continue; }
                    InputRecord[] item = new InputRecord[1]; uint read;
                    if (!ReadConsoleInputW(state.Input,item,1,out read) || read != 1) { break; }
                    int index = -1;
                    if (item[0].Kind == 1 && item[0].Character != '\0') {
                        if (item[0].Down != 0) { index = text.Length; text.Append(item[0].Character); }
                        else if (text.Length != 0 && text[text.Length-1] == item[0].Character) { index = text.Length-1; }
                    }
                    records.Add(item[0]); characterIndices.Add(index);
                    foreach (Match match in Reply.Matches(text.ToString())) {
                        string key = match.Groups["key"].Value;
                        if (Array.IndexOf(Keys,key) >= 0) { result[key] = match.Groups["rgb"].Value; }
                    }
                }
            } finally {
                bool[] used = new bool[text.Length];
                foreach (Match match in Reply.Matches(text.ToString())) {
                    for (int n=match.Index; n<match.Index+match.Length; n++) { used[n] = true; }
                }
                List<InputRecord> replay = new List<InputRecord>();
                for (int n=0; n<records.Count; n++) {
                    int index = characterIndices[n];
                    if (index < 0 || !used[index]) { replay.Add(records[n]); }
                }
                if (replay.Count != 0) {
                    uint written;
                    if (!WriteConsoleInputW(state.Input,replay.ToArray(),(uint)replay.Count,out written) || written != replay.Count) {
                        Console.Error.WriteLine("[Jobs] Could not replay terminal input; color protection is unavailable.");
                        result.Clear();
                    }
                }
            }
            return result.Count == Keys.Length ? result : null;
        }
        static void Plain(State state) {
            foreach (string key in new string[] { "NO_COLOR", "PLAIN_OUTPUT", "FORCE_COLOR", "CLICOLOR", "ANSI_COLORS_DISABLED" }) {
                state.EnvironmentBefore[key] = Environment.GetEnvironmentVariable(key);
                Environment.SetEnvironmentVariable(key, key == "FORCE_COLOR" || key == "CLICOLOR" ? "0" : "1");
            }
            state.Fallback = true;
        }
        public static void Enter(State state) {
            try {
                state.Input = GetStdHandle(-10); state.Output = GetStdHandle(-11);
                uint inputMode;
                if (!GetConsoleMode(state.Input,out inputMode) || !GetConsoleMode(state.Output,out state.OutputMode)) { Plain(state); return; }
                IntPtr window = GetConsoleWindow();
                if (window == IntPtr.Zero) { Plain(state); return; }
                string identity = window.ToInt64().ToString("x");
                state.PreviousOwner = Environment.GetEnvironmentVariable(OwnerName);
                if (!String.IsNullOrEmpty(state.PreviousOwner)) {
                    string[] owner = state.PreviousOwner.Split(':');
                    int pid; long started;
                    if (owner.Length == 3 && owner[0] == identity && Int32.TryParse(owner[1],out pid) && Int64.TryParse(owner[2],out started)) {
                        try { if (Process.GetProcessById(pid).StartTime.ToUniversalTime().Ticks == started) { return; } } catch {}
                    }
                }
                state.Foreground = Console.ForegroundColor; state.Background = Console.BackgroundColor;
                if ((state.OutputMode & 4) == 0) {
                    if (!SetConsoleMode(state.Output,state.OutputMode | 4)) { Plain(state); return; }
                    state.ModeChanged = true;
                }
                state.Original = Query(state);
                if (state.Original == null) { Restore(state); Plain(state); return; }
                state.Applied = new Dictionary<string,string>();
                state.Applied["10"] = "rgb:ff/ff/ff"; state.Applied["11"] = "rgb:00/00/00";
                for (int n=0; n<16; n++) { state.Applied["4;"+n] = Rgb(Hex[n]); }
                StringBuilder restore = new StringBuilder();
                foreach (string key in Keys) { restore.Append(Escape(key,state.Original[key])); }
                string encoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(restore.ToString()));
                state.Recovery = Path.Combine(Path.GetTempPath(),"JobsTerminalStyle-"+Process.GetCurrentProcess().Id+"-"+Guid.NewGuid().ToString("N")+".ps1");
                string manual = "# Restore only the session colors saved by this Jobs script.\r\n"+
                    "if ([Console]::IsOutputRedirected) { throw 'Run in the original console.' }\r\n"+
                    "Add-Type -Namespace Jobs -Name RecoveryConsole -MemberDefinition '[System.Runtime.InteropServices.DllImport(\"kernel32.dll\")] public static extern System.IntPtr GetStdHandle(int n); [System.Runtime.InteropServices.DllImport(\"kernel32.dll\")] public static extern bool GetConsoleMode(System.IntPtr h, out uint m); [System.Runtime.InteropServices.DllImport(\"kernel32.dll\")] public static extern bool SetConsoleMode(System.IntPtr h, uint m);'\r\n"+
                    "$h = [Jobs.RecoveryConsole]::GetStdHandle(-11); [uint32]$m = 0\r\n"+
                    "if (-not [Jobs.RecoveryConsole]::GetConsoleMode($h, [ref]$m)) { throw 'Run in the original console.' }\r\n"+
                    "try {\r\nif (-not [Jobs.RecoveryConsole]::SetConsoleMode($h, ($m -bor 4))) { throw 'Cannot enable terminal recovery.' }\r\n"+
                    "[Console]::Write([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('"+encoded+"')))\r\n"+
                    "[Console]::ForegroundColor = [ConsoleColor]"+((int)state.Foreground)+"\r\n"+
                    "[Console]::BackgroundColor = [ConsoleColor]"+((int)state.Background)+"\r\n"+
                    "[Console]::Write([string][char]27 + '[39;49m')\r\n"+
                    "} finally { [void][Jobs.RecoveryConsole]::SetConsoleMode($h, $m) }\r\n";
                File.WriteAllText(state.Recovery,manual,new UTF8Encoding(false));
                state.Owner = identity+":"+Process.GetCurrentProcess().Id+":"+Process.GetCurrentProcess().StartTime.ToUniversalTime().Ticks;
                Environment.SetEnvironmentVariable(OwnerName,state.Owner);
                state.Active = true;
                foreach (string key in Keys) { Console.Write(Escape(key,state.Applied[key])); }
                Console.ForegroundColor = ConsoleColor.White; Console.BackgroundColor = ConsoleColor.Black;
                Dictionary<string,string> check = Query(state);
                foreach (string key in Keys) {
                    if (check == null || Normal(check[key]) != Normal(state.Applied[key])) { Restore(state); Plain(state); return; }
                }
            } catch (Exception error) {
                Restore(state); Plain(state);
                Console.Error.WriteLine("[Jobs] Terminal style unavailable: " + error.Message);
            }
        }
        public static void Restore(State state) {
            if (state == null) { return; }
            try {
                if (state.Active) {
                    Dictionary<string,string> current = Query(state);
                    bool complete = current != null;
                    if (current != null) {
                        bool restoreForeground = Console.ForegroundColor == ConsoleColor.White && Normal(current["10"]) == Normal(state.Applied["10"]) && Normal(current["4;15"]) == Normal(state.Applied["4;15"]);
                        bool restoreBackground = Console.BackgroundColor == ConsoleColor.Black && Normal(current["11"]) == Normal(state.Applied["11"]) && Normal(current["4;0"]) == Normal(state.Applied["4;0"]);
                        foreach (string key in Keys) {
                            if (Normal(current[key]) == Normal(state.Applied[key])) { Console.Write(Escape(key,state.Original[key])); }
                            else if (Normal(current[key]) != Normal(state.Original[key])) {
                                complete = false; Console.Error.WriteLine("[Jobs] Kept a concurrent color change: " + key);
                            }
                        }
                        if (restoreForeground) { Console.ForegroundColor = state.Foreground; Console.Write("\x1b[39m"); }
                        if (restoreBackground) { Console.BackgroundColor = state.Background; Console.Write("\x1b[49m"); }
                    }
                    if (complete) {
                        Dictionary<string,string> check = Query(state);
                        foreach (string key in Keys) { if (check == null || Normal(check[key]) != Normal(state.Original[key])) { complete = false; } }
                    }
                    if (complete) { File.Delete(state.Recovery); }
                    else { Console.Error.WriteLine("[Jobs] Color restore needs review. Manual recovery: powershell -NoProfile -File \""+state.Recovery+"\""); }
                }
            } catch (Exception error) {
                Console.Error.WriteLine("[Jobs] Color restore failed: "+error.Message+"; recovery: "+state.Recovery);
            } finally {
                if (state.Owner != null && Environment.GetEnvironmentVariable(OwnerName) == state.Owner) { Environment.SetEnvironmentVariable(OwnerName,state.PreviousOwner); }
                state.Active = false;
                uint currentMode;
                if (state.ModeChanged && GetConsoleMode(state.Output,out currentMode) && currentMode == (state.OutputMode | 4)) { SetConsoleMode(state.Output,state.OutputMode); }
                state.ModeChanged = false;
                if (state.Fallback) {
                    foreach (KeyValuePair<string,string> pair in state.EnvironmentBefore) {
                        string applied = pair.Key == "FORCE_COLOR" || pair.Key == "CLICOLOR" ? "0" : "1";
                        if (Environment.GetEnvironmentVariable(pair.Key) == applied) { Environment.SetEnvironmentVariable(pair.Key,pair.Value); }
                    }
                    state.Fallback = false;
                }
            }
        }
    }
}
'@
        } catch {
            [Console]::Error.WriteLine('[Jobs] Terminal style setup failed; using plain output: ' + $_.Exception.Message)
            return @{ JobsTerminalPlainFallback = $true; Before = @{} }
        }
    }
    return New-Object Jobs.TerminalStyleV1.Native+State
}
# Guard setup is optional; failure keeps business behavior and the user's original terminal settings.
function Start-JobsTerminalStyle {
    param($State)
    if ($State -is [Collections.IDictionary] -and $State.Contains('JobsTerminalPlainFallback')) {
        foreach ($key in @('NO_COLOR', 'PLAIN_OUTPUT', 'FORCE_COLOR', 'CLICOLOR', 'ANSI_COLORS_DISABLED')) {
            $State.Before[$key] = [Environment]::GetEnvironmentVariable($key)
            [Environment]::SetEnvironmentVariable($key, $(if (@('FORCE_COLOR', 'CLICOLOR') -contains $key) { '0' } else { '1' }))
        }
        return
    }
    if ($null -ne $State) { [Jobs.TerminalStyleV1.Native]::Enter($State) }
}
# A finally block also runs for script exit and Ctrl+C; direct .NET calls avoid stopped pipelines.
function Stop-JobsTerminalStyle {
    param($State)
    if ($State -is [Collections.IDictionary] -and $State.Contains('JobsTerminalPlainFallback')) {
        foreach ($key in $State.Before.Keys) {
            $applied = if (@('FORCE_COLOR', 'CLICOLOR') -contains $key) { '0' } else { '1' }
            if ([Environment]::GetEnvironmentVariable($key) -ceq $applied) { [Environment]::SetEnvironmentVariable($key, $State.Before[$key]) }
        }
        return
    }
    if ($null -ne $State) { [Jobs.TerminalStyleV1.Native]::Restore($State) }
}
# END JOBS_TERMINAL_STYLE_V1

$__jobsTerminalStyleState = $null
try {
    if ($MyInvocation.InvocationName -ne '.') {
        $__jobsTerminalStyleState = New-JobsTerminalStyleState
        Start-JobsTerminalStyle $__jobsTerminalStyleState
    }
# BEGIN JOBS_TERMINAL_STYLE_ORIGINAL_BODY
# Keep control sequences out of redirected output and PowerShell information records.
function Test-JobsEnterChoiceColor {
    if ($null -ne [Environment]::GetEnvironmentVariable('NO_COLOR', 'Process') -or
        $env:TERM -ieq 'dumb' -or
        ($env:OS -ne 'Windows_NT' -and -not $env:TERM) -or
        $env:PLAIN_OUTPUT -eq '1' -or $env:IS_SOURCETREE_RUNTIME -eq '1') { return $false }
    if ($Host.Name -cne 'ConsoleHost' -or [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        return $false
    }
    foreach ($name in [Environment]::GetEnvironmentVariables('Process').Keys) {
        if ($name -match '^(SOURCETREE|SOURCE_TREE)') { return $false }
    }
    return $true
}

function Write-JobsEnterChoiceText {
    param([Parameter(Position=0)][string]$Text, [switch]$NoNewline)
    if (-not (Test-JobsEnterChoiceColor)) {
        if ($Host.Name -ne 'ConsoleHost') {
            Write-Host $Text -NoNewline:$NoNewline
        } elseif ($NoNewline) {
            [Console]::Write($Text)
        } else {
            [Console]::WriteLine($Text)
        }
        return
    }
    $capability = $Host.UI.PSObject.Properties['SupportsVirtualTerminal']
    if ($null -ne $capability -and [bool]$capability.Value) {
        $escape = [string][char]27
        [Console]::Write($escape + '[1;31m' + $Text + $escape + '[0m')
        if (-not $NoNewline) { [Console]::WriteLine() }
    } else {
        Write-Host $Text -ForegroundColor Red -NoNewline:$NoNewline
    }
}

# Read-Host retains its original input mode, cancellation and result type.
function Read-JobsEnterChoiceHost {
    [CmdletBinding()]
    param([Parameter(Position=0)][string]$Prompt, [switch]$AsSecureString, [switch]$MaskInput)
    if ($Host.Name -ne 'ConsoleHost' -or -not $Prompt) {
        return (Read-Host @PSBoundParameters)
    }
    Write-JobsEnterChoiceText ($Prompt + ': ') -NoNewline
    $null = $PSBoundParameters.Remove('Prompt')
    return (Read-Host @PSBoundParameters)
}


$ErrorActionPreference = 'Stop'
$CodeRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../代码'))
$DeployRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$ServerRoot = Join-Path $CodeRoot '后端/后端代码'
$LogFile = Join-Path $ServerRoot ('.runtime/logs/deploy-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
$GoExe = ''
$DeployMode = ''; $CloudflaredExe = ''; $LocalUrl = ''; $LanAddress = ''; $LanPort = 0
$DebugCaDirectory = ''; $DebugTlsStage = ''; $DebugTlsDirectory = ''
$OwnServer = $null; $OwnTunnel = $null
$OriginLock = $null
# 打印自述并等待执行确认。
# BEGIN JOBS DEPLOYMENT LIFECYCLE
# 原点与恢复函数由本脚本内嵌；严格模式仅限定在生命周期函数内。
function Assert-PlainPath([string]$Path) {
    Set-StrictMode -Version 2
    $cursor = [IO.Path]::GetFullPath($Path)
    while ($cursor) {
        $item = Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "拒绝链接路径：$cursor" }
        $parent = [IO.Path]::GetDirectoryName($cursor)
        if ($parent -eq $cursor) { break }
        $cursor = $parent
    }
}

function Protect-Origin([string]$Path) {
    Set-StrictMode -Version 2
    if ($env:OS -ne 'Windows_NT') { return }
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Get-OriginLocation([string]$Root) {
    Set-StrictMode -Version 2
    return Join-Path $Root '.deployment-state/windows'
}

function Enter-OriginLock([string]$Root) {
    Set-StrictMode -Version 2
    $state = Join-Path $Root '.deployment-state'
    Assert-PlainPath $state
    $owner = Join-Path $state 'owner'
    Assert-PlainPath $owner
    if ((Test-Path -LiteralPath $owner) -and (Get-Content -LiteralPath $owner -Raw).Trim() -cne 'windows') { throw '另一个操作系统持有部署原点，必须回到原系统反部署。' }
    if ((Test-Path -LiteralPath $state) -and -not (Test-Path -LiteralPath $owner) -and @(Get-ChildItem -LiteralPath $state -Force).Count) { throw '状态目录已有资料但归属缺失，保留并停止。' }
    $null = New-Item -ItemType Directory -Path $state -Force
    Protect-Origin $state
    $guardPath = Join-Path $state 'windows-operation.guard'
    Assert-PlainPath $guardPath
    $guard = [IO.File]::Open($guardPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
    $path = Join-Path $state 'operation-lock'
    Assert-PlainPath $path
    if (Test-Path -LiteralPath $path) {
        $pidFile = Join-Path $path 'pid'
        Assert-PlainPath $pidFile
        $oldPid = 0
        if (-not (Test-Path -LiteralPath $pidFile) -or -not [int]::TryParse((Get-Content -LiteralPath $pidFile -Raw).Trim(),[ref]$oldPid)) { throw '操作锁身份未知，保留并停止。' }
        if (Get-Process -Id $oldPid -ErrorAction SilentlyContinue) { throw '部署或反部署正在运行，未取得操作锁。' }
        foreach ($item in Get-ChildItem -LiteralPath $path -Force) {
            if ($item.Name -notin @('pid','identity') -or $item.PSIsContainer) { throw '操作锁含未知资料，未回收。' }
            Assert-PlainPath $item.FullName
        }
        Remove-Item -LiteralPath $path -Recurse
    }
    $null = New-Item -ItemType Directory -Path $path -ErrorAction Stop
    [IO.File]::WriteAllText((Join-Path $path 'pid'),$PID.ToString())
    [IO.File]::WriteAllText((Join-Path $path 'identity'),(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString())
    if (-not (Test-Path -LiteralPath $owner)) { [IO.File]::WriteAllText($owner,'windows') }
    if ((Get-Content -LiteralPath $owner -Raw).Trim() -cne 'windows') { throw '原点归属在争锁时发生变化。' }
    return [pscustomobject]@{ path=$path; stream=$guard }
    } catch { $guard.Dispose(); throw }
}

function Exit-OriginLock($Lock) {
    Set-StrictMode -Version 2
    $Path = $Lock.path
    try {
    Assert-PlainPath $Path
    if ((Get-Content -LiteralPath (Join-Path $Path 'pid') -Raw).Trim() -cne $PID.ToString()) { throw '操作锁归属已改变，保留。' }
    Remove-Item -LiteralPath (Join-Path $Path 'pid')
    Remove-Item -LiteralPath (Join-Path $Path 'identity')
    Remove-Item -LiteralPath $Path
    } finally { $Lock.stream.Dispose() }
}

function Get-ArtifactInventory([string]$Root,[string[]]$Parts = @('.runtime','.tools')) {
    Set-StrictMode -Version 2
    $rows = @()
    foreach ($part in $Parts) {
        $path = Join-Path $Root $part
        Assert-PlainPath $path
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $rootItem = Get-Item -LiteralPath $path -Force
        $items = @($rootItem)
        if ($rootItem.PSIsContainer) { $items += @(Get-ChildItem -LiteralPath $path -Recurse -Force) }
        foreach ($item in $items) {
            Assert-PlainPath $item.FullName
            $relative = $item.FullName.Substring($Root.TrimEnd('\','/').Length + 1).Replace('\','/')
            if ($item.PSIsContainer) { $hash = 'directory' } else { $hash = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash }
            $sddl = ''
            if ($env:OS -eq 'Windows_NT') { $sddl = (Get-Acl -LiteralPath $item.FullName).Sddl }
            $rows += [pscustomobject]@{ path=$relative; hash=$hash; acl=$sddl }
        }
    }
    return @($rows | Sort-Object path)
}

function Get-InventoryDigest($Rows,[switch]$IncludeAcl) {
    Set-StrictMode -Version 2
    $text = (@($Rows | Where-Object { $null -ne $_ } | Sort-Object path | ForEach-Object { $_.path + '|' + $_.hash + $(if ($IncludeAcl) { '|' + $_.acl } else { '' }) }) -join "`n")
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Save-Origin([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    $directory = Get-OriginLocation $Root
    Assert-PlainPath $directory
    $path = Join-Path $directory 'receipt.json'
    $temporary = Join-Path $directory ('receipt-' + [guid]::NewGuid().ToString('N') + '.tmp')
    [IO.File]::WriteAllText($temporary,($Receipt | ConvertTo-Json -Depth 20),(New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temporary -Destination $path -Force
}

function Read-Origin([string]$Root) {
    Set-StrictMode -Version 2
    $owner = Join-Path $Root '.deployment-state/owner'
    Assert-PlainPath $owner
    if ((Test-Path -LiteralPath $owner) -and (Get-Content -LiteralPath $owner -Raw).Trim() -cne 'windows') { throw '原点属于另一个操作系统，请使用该系统的反部署入口。' }
    $path = Join-Path (Get-OriginLocation $Root) 'receipt.json'
    Assert-PlainPath $path
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $receipt = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($receipt.schema -ne 1 -or $receipt.root -cne $Root -or $receipt.id -notmatch '^[a-f0-9]{32}$') { throw '部署原点与当前工程不匹配，未修改。' }
    foreach ($row in @(@($receipt.before) + @($receipt.after) | Where-Object { $null -ne $_ })) {
        if ($row.path -notmatch '^(\.runtime|\.tools)(/[^/]+)*$' -or $row.path -match '(^|/)\.\.?(/|$)' -or $row.path.Contains('\') -or $row.path.Contains(':')) { throw '原点含越界路径。' }
        if ($row.hash -notmatch '^(directory|[A-F0-9]{64})$') { throw '原点摘要无效。' }
    }
    return $receipt
}

function Copy-OriginFiles([string]$Root,$Rows,[string]$Destination) {
    Set-StrictMode -Version 2
    foreach ($row in @($Rows | Where-Object { $null -ne $_ } | Sort-Object { $_.path.Length })) {
        $source = Join-Path $Root $row.path
        $target = Join-Path $Destination $row.path
        Assert-PlainPath $source
        Assert-PlainPath $target
        if ($row.hash -eq 'directory') { $null = New-Item -ItemType Directory -Path $target -Force }
        else {
            $null = New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($target)) -Force
            Copy-Item -LiteralPath $source -Destination $target
            if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -cne $row.hash -or (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -cne $row.hash) { throw '原点复制时文件变化，未开始部署。' }
        }
    }
}

function Start-Origin([string]$Root) {
    Set-StrictMode -Version 2
    $receipt = Read-Origin $Root
    if ($receipt -and $receipt.status -ne 'complete') {
        if ($receipt.status -ne 'deployed') { throw '上轮部署或反部署未完成，请先按原点核对恢复；禁止覆盖依据。' }
        $current = Get-ArtifactInventory $Root
        if ((Get-InventoryDigest $current -IncludeAcl) -cne (Get-InventoryDigest $receipt.after -IncludeAcl)) { throw '上轮产物已被后续修改，请先核对反部署原点，不覆盖后续内容。' }
        $receipt.status = 'deploying'
        Save-Origin $Root $receipt
        return
    }
    $directory = Get-OriginLocation $Root
    Assert-PlainPath $directory
    if ($receipt) {
        throw '此原点已完成反部署。重新部署前请把整个 .deployment-state 私密归档到项目外，保留审计；不自动覆盖或复用旧原点。'
    } elseif (Test-Path -LiteralPath $directory) { throw '原点目录无有效收据，保留以供人工核查。' }
    $before = @(Get-ArtifactInventory $Root)
    $null = New-Item -ItemType Directory -Path $directory
    Protect-Origin $directory
    $receipt = [pscustomobject]@{ schema=1; id=[guid]::NewGuid().ToString('N'); root=$Root; status='preparing'; before=$before; after=@(); dataExisted=(Test-Path -LiteralPath (Join-Path $Root 'data')); database='file'; processes=@(); undo=$null }
    Save-Origin $Root $receipt
    Copy-OriginFiles $Root $before (Join-Path $directory 'original')
    $receipt.status = 'deploying'
    Save-Origin $Root $receipt
}

function Complete-Origin([string]$Root,[string]$DatabaseURL) {
    Set-StrictMode -Version 2
    $receipt = Read-Origin $Root
    if (-not $receipt -or $receipt.status -ne 'deploying') { throw '部署原点未开始，禁止伪造完成记录。' }
    $receipt.after = @(Get-ArtifactInventory $Root)
    $receipt.database = $(if ($DatabaseURL) { 'postgresql-external' } else { 'file' })
    $receipt | Add-Member -MemberType NoteProperty -Name stoppedMarker -Value (Get-OwnedStoppedMarker $Root $receipt) -Force
    $receipt.status = 'deployed'
    Save-Origin $Root $receipt
}

# Windows强制结束子进程可能留下O_EXCL标记；仅封存同一收据进程所写且已死亡的标记。
function Get-OwnedStoppedMarker([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    $marker = Join-Path $Root 'data/.server-lock'
    Assert-PlainPath $marker
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { return $null }
    $hash = Get-OriginFileHash $marker
    $text = [IO.File]::ReadAllText($marker)
    $match = [regex]::Match($text,'\Apid=([0-9]+)\r?\nstarted=([^\r\n]+)\r?\n\z')
    if (-not $match.Success) { return $null }
    $markerPid = 0
    if (-not [int]::TryParse($match.Groups[1].Value,[ref]$markerPid) -or $markerPid -lt 1) { return $null }
    $rows = @($Receipt.processes | Where-Object { $_.pid -eq $markerPid -and $_.path -ieq (Join-Path $Root '.runtime/bin/server.exe') })
    if ($rows.Count -ne 1 -or (Get-Process -Id $markerPid -ErrorAction SilentlyContinue)) { return $null }
    $time = [DateTimeOffset]::MinValue
    $stamp = [regex]::Replace($match.Groups[2].Value,'(\.\d{7})\d+','$1')
    if (-not [DateTimeOffset]::TryParse($stamp,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$time)) { return $null }
    $processTicks = 0L
    if (-not [long]::TryParse($rows[0].started,[ref]$processTicks) -or $time.UtcDateTime.Ticks -lt $processTicks -or $time.UtcDateTime -gt [DateTime]::UtcNow.AddSeconds(1)) { return $null }
    if ((Get-OriginFileHash $marker) -cne $hash) { return $null }
    return [pscustomobject]@{ pid=$markerPid; hash=$hash; started=$rows[0].started }
}

function Add-OriginProcess([string]$Root,$Process) {
    Set-StrictMode -Version 2
    $receipt = Read-Origin $Root
    $Process.Refresh()
    if ($Process.HasExited) { return }
    $receipt.processes = @($receipt.processes) + @([pscustomobject]@{ pid=$Process.Id; started=$Process.StartTime.ToUniversalTime().Ticks.ToString(); path=$Process.Path })
    Save-Origin $Root $receipt
}

function Stop-OriginProcesses([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    foreach ($row in @($Receipt.processes)) {
        $process = Get-Process -Id ([int]$row.pid) -ErrorAction SilentlyContinue
        if (-not $process) { continue }
        try {
            if ($process.StartTime.ToUniversalTime().Ticks.ToString() -cne $row.started -or $process.Path -cne $row.path) { throw 'PID已复用或身份无法证明，保留进程并停止反部署。' }
            Stop-Process -InputObject $process -ErrorAction Stop
            if (-not $process.WaitForExit(5000)) { throw '本次进程未在5秒内停止。' }
        } finally { $process.Dispose() }
    }
    # 非本入口启动的实例没有进程收据，保守阻断，不按PID文本或名称强杀。
    $data = Join-Path $Root 'data'
    $marker = Join-Path $data '.server-lock'
    if ((Test-Path -LiteralPath $marker) -and $Receipt.PSObject.Properties.Name -contains 'stoppedMarker' -and $Receipt.stoppedMarker) {
        $proof = $Receipt.stoppedMarker
        if (Get-Process -Id ([int]$proof.pid) -ErrorAction SilentlyContinue) { throw '已记录标记PID重新存活，保留锁并停止。' }
        if ((Get-OriginFileHash $marker) -cne $proof.hash) { throw '服务锁已偏离部署封存证据，保留。' }
        $retired = Join-Path (Get-OriginLocation $Root) ('stopped-server-lock-' + $Receipt.id)
        Assert-PlainPath $retired
        if (Test-Path -LiteralPath $retired) { throw '服务锁审计位置已有内容，保留并停止。' }
        [IO.File]::Move($marker,$retired)
        if ((Get-OriginFileHash $retired) -cne $proof.hash) { throw '隔离服务锁不匹配，保留审计与数据，不清理。' }
    }
    foreach ($name in @('.server-lock','.server-guard')) {
        if (Test-Path -LiteralPath (Join-Path $data $name)) { throw '数据锁仍存在；请先关闭实例并核对锁，未删除数据。' }
    }
}

function Assert-FileDatabase([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    if ($Receipt.database -ne 'file') { throw '该部署使用外部 PostgreSQL；当前入口没有数据库原生备份/清零能力，全部保留。' }
    $config = Join-Path $Root '.runtime/config.env'
    Assert-PlainPath $config
    if (Test-Path -LiteralPath $config) {
        foreach ($line in [IO.File]::ReadAllLines($config)) {
            if ($line -match '^DATABASE_URL=(.+)$') { throw '当前配置使用外部 PostgreSQL，未处理数据或产物。' }
        }
    }
}

function New-UndoBackup([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    $base = Join-Path ([IO.Path]::GetDirectoryName($Root)) 'UndeploymentBackups'
    Assert-PlainPath $base
    $target = Join-Path $base ('Windows-' + $Receipt.id)
    if (Test-Path -LiteralPath $target) { throw '备份位置已存在但未登记，保留且停止，不覆盖。' }
    $null = New-Item -ItemType Directory -Path $target -Force
    Protect-Origin $target
    $rows = @(Get-ArtifactInventory $Root @('data','.runtime/config.env'))
    Copy-OriginFiles $Root $rows $target
    $copy = @(Get-ArtifactInventory $target @('data','.runtime/config.env'))
    if ((Get-InventoryDigest $rows) -cne (Get-InventoryDigest $copy)) { throw '数据备份完整性核验失败，源数据与现有备份保留。' }
    return [pscustomobject]@{ path=$target; rows=$rows; hash=(Get-InventoryDigest $rows) }
}

function Assert-UndoSnapshot([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    if ((Get-InventoryDigest (Get-ArtifactInventory $Root) -IncludeAcl) -cne (Get-InventoryDigest $Receipt.after -IncludeAcl)) { throw '产物清单含后续变化或未知对象，保留全部业务数据与产物。' }
    foreach ($row in @($Receipt.after)) {
        $before = @($Receipt.before | Where-Object { $_.path -ceq $row.path })
        if ($before.Count -eq 1 -and $before[0].hash -ceq $row.hash -and $before[0].acl -ceq $row.acl) { continue }
        $path = Join-Path $Root $row.path
        Assert-PlainPath $path
        if ($env:OS -eq 'Windows_NT' -and (Test-Path -LiteralPath $path) -and (Get-Acl -LiteralPath $path).Sddl -cne $row.acl) { throw ('产物权限发生后续变化，已保留：' + $row.path) }
        if ($row.hash -eq 'directory') { continue }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $row.hash) { throw "产物已改变或缺失，保留并停止：$($row.path)" }
    }
}

function Move-UndoData([string]$Root,$Receipt,[string]$Policy) {
    Set-StrictMode -Version 2
    $data = Join-Path $Root 'data'
    $retired = Join-Path $Root ('.data-retired-' + $Receipt.id)
    Assert-PlainPath $data
    Assert-PlainPath $retired
    if ($Receipt.dataExisted) { return } # 原有业务数据不属于本轮新建资源。
    if ($Receipt.undo.dataDone) {
        if (Test-Path -LiteralPath $data) { throw '反部署后原数据路径被重建，已保留。' }
        return
    }
    if ((Test-Path -LiteralPath $data) -and (Test-Path -LiteralPath $retired)) { throw '源与隔离目录同时存在，保留并停止。' }
    $source = $(if (Test-Path -LiteralPath $retired) { $retired } else { $data })
    $actual = @(Get-ArtifactInventory $Root @([IO.Path]::GetFileName($source)))
    # 统一相对根名后比较，隔离重命名不改变已确认的内容摘要。
    $normalized = @($actual | ForEach-Object { [pscustomobject]@{ path=('data' + $_.path.Substring([IO.Path]::GetFileName($source).Length)); hash=$_.hash; acl=$_.acl } })
    if ((Get-InventoryDigest $normalized) -cne $Receipt.undo.dataHash) { throw '数据已偏离确认快照，保留源与原备份，不重新备份后清零。' }
    if (Test-Path -LiteralPath $data) { [IO.Directory]::Move($data,$retired) }
    if (Test-Path -LiteralPath $retired) {
        # 移至唯一收据归属隔离目录，删除前再校验；发生改变即保留。
        $verify = @(Get-ArtifactInventory $Root @([IO.Path]::GetFileName($retired)) | ForEach-Object { [pscustomobject]@{ path=('data' + $_.path.Substring([IO.Path]::GetFileName($retired).Length)); hash=$_.hash; acl=$_.acl } })
        if ((Get-InventoryDigest $verify) -cne $Receipt.undo.dataHash) { throw '隔离数据发生变化，未删除。' }
        Remove-Item -LiteralPath $retired -Recurse -Force
    }
    $Receipt.undo.dataDone = $true
    Save-Origin $Root $Receipt
}

function Get-OriginFileHash([string]$Path) {
    Set-StrictMode -Version 2
    Assert-PlainPath $Path
    if (-not (Test-Path -LiteralPath $Path)) { return 'absent' }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw '预期文件位置出现了目录，保留。' }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

# 先准备和校验原件，再以同卷重命名替换；每个窗口都有持久化阶段可核对。
function Restore-OriginFile([string]$Root,$Receipt,[string]$Relative,[string]$OldHash,[string]$NewHash) {
    Set-StrictMode -Version 2
    $path = Join-Path $Root $Relative
    $parent = [IO.Path]::GetDirectoryName($path)
    $stage = Join-Path $parent ('.academic-restore-' + $Receipt.id)
    $retired = Join-Path $parent ('.academic-retired-' + $Receipt.id)
    $current = Get-OriginFileHash $path
    $journal = $null
    if ($Receipt.undo.PSObject.Properties.Name -contains 'fileJournal') { $journal = $Receipt.undo.fileJournal }
    if (-not $journal -or $journal.path -cne $Relative) {
        if ($journal -and $journal.phase -ne 'done') { throw '另一个文件恢复尚未结束，保留暂存现场。' }
        if ($current -ceq $OldHash) { return }
        if ($current -cne $NewHash) { throw "恢复前文件变化，已保留：$Relative" }
        if ((Get-OriginFileHash $stage) -cne 'absent' -or (Get-OriginFileHash $retired) -cne 'absent') { throw '恢复暂存名已被占用，保留且停止。' }
        $journal = [pscustomobject]@{ path=$Relative; old=$OldHash; after=$NewHash; phase='preparing' }
        $Receipt.undo | Add-Member -MemberType NoteProperty -Name fileJournal -Value $journal -Force
        Save-Origin $Root $Receipt
    }
    if ($journal.old -cne $OldHash -or $journal.after -cne $NewHash -or $journal.phase -notin @('preparing','prepared','retired','installed','done')) { throw '文件恢复阶段不匹配，保留。' }
    if ($journal.phase -eq 'preparing') {
        if ($current -cne $NewHash -or (Get-OriginFileHash $retired) -cne 'absent') { throw '准备原件前现场发生变化。' }
        if ($OldHash -ne 'absent') {
            $original = Join-Path (Get-OriginLocation $Root) ('original/' + $Relative)
            if ((Get-OriginFileHash $original) -cne $OldHash) { throw '原点副本损坏，禁止覆盖。' }
            $stageHash = Get-OriginFileHash $stage
            if ($stageHash -eq 'absent') {
                $null = New-Item -ItemType Directory -Path $parent -Force
                Copy-Item -LiteralPath $original -Destination $stage
                $stageHash = Get-OriginFileHash $stage
            }
            if ($stageHash -cne $OldHash) { throw '准备副本未通过完整性验证，原产物保留。' }
        }
        $journal.phase = 'prepared'
        Save-Origin $Root $Receipt
    }
    if ($journal.phase -eq 'prepared') {
        if ($OldHash -ne 'absent' -and (Get-OriginFileHash $stage) -cne $OldHash) { throw '退休产物前准备副本缺失或变化，保留原产物。' }
        $current = Get-OriginFileHash $path
        $retiredHash = Get-OriginFileHash $retired
        if ($current -ceq $NewHash -and $retiredHash -eq 'absent' -and $NewHash -ne 'absent') { [IO.File]::Move($path,$retired) }
        elseif ($current -ne 'absent' -or ($NewHash -ne 'absent' -and $retiredHash -cne $NewHash)) { throw '退休产物现场与已记录内容不符。' }
        $journal.phase = 'retired'
        Save-Origin $Root $Receipt
    }
    if ($journal.phase -eq 'retired') {
        $current = Get-OriginFileHash $path
        $stageHash = Get-OriginFileHash $stage
        if ($OldHash -ne 'absent') {
            if ($current -eq 'absent' -and $stageHash -ceq $OldHash) { [IO.File]::Move($stage,$path) }
            elseif ($current -cne $OldHash -or $stageHash -ne 'absent') { throw '安装原件现场不符，未覆盖。' }
        } elseif ($current -ne 'absent') { throw '目标位置被重建，已保留。' }
        $journal.phase = 'installed'
        Save-Origin $Root $Receipt
    }
    if ($journal.phase -eq 'installed') {
        if ((Get-OriginFileHash $path) -cne $OldHash -or (Get-OriginFileHash $stage) -ne 'absent') { throw '原件安装结果不匹配。' }
        $retiredHash = Get-OriginFileHash $retired
        if ($retiredHash -ne 'absent') {
            if ($retiredHash -cne $NewHash) { throw '退休产物被修改，已保留。' }
            Remove-Item -LiteralPath $retired -Force
        }
        $journal.phase = 'done'
        Save-Origin $Root $Receipt
    }
    if ((Get-OriginFileHash $path) -cne $OldHash -or (Get-OriginFileHash $stage) -ne 'absent' -or (Get-OriginFileHash $retired) -ne 'absent') { throw '文件恢复仍有遗留差异。' }
}

function Restore-OriginArtifacts([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    $all = @(@($Receipt.before | ForEach-Object { $_.path }) + @($Receipt.after | ForEach-Object { $_.path }) | Sort-Object -Unique | Sort-Object Length -Descending)
    foreach ($relative in $all) {
        if (@($Receipt.undo.done) -contains $relative) { continue }
        $old = @($Receipt.before | Where-Object { $_.path -ceq $relative })
        $new = @($Receipt.after | Where-Object { $_.path -ceq $relative })
        $path = Join-Path $Root $relative
        Assert-PlainPath $path
        if ($old.Count -and $new.Count -and $old[0].hash -ceq $new[0].hash -and $old[0].acl -ceq $new[0].acl) { continue }
        if (($new.Count -and $new[0].hash -eq 'directory') -or ($old.Count -and $old[0].hash -eq 'directory')) {
            if (-not $old.Count -and (Test-Path -LiteralPath $path)) {
                if (@(Get-ChildItem -LiteralPath $path -Force).Count) { throw "目录含未知或共享资料，已保留：$relative" }
                Remove-Item -LiteralPath $path -Force
            } elseif ($old.Count -and -not (Test-Path -LiteralPath $path)) { $null = New-Item -ItemType Directory -Path $path -Force }
        } else {
            $oldHash = $(if ($old.Count) { $old[0].hash } else { 'absent' })
            $newHash = $(if ($new.Count) { $new[0].hash } else { 'absent' })
            Restore-OriginFile $Root $Receipt $relative $oldHash $newHash
        }
        if ($old.Count -and $old[0].acl -and $env:OS -eq 'Windows_NT') {
            $acl = Get-Acl -LiteralPath $path
            $acl.SetSecurityDescriptorSddlForm($old[0].acl)
            Set-Acl -LiteralPath $path -AclObject $acl
        }
        $Receipt.undo.done = @($Receipt.undo.done) + @($relative)
        Save-Origin $Root $Receipt
    }
}

function Invoke-OriginUndo([string]$Root,[ValidateSet('backup','clear')][string]$Policy) {
    Set-StrictMode -Version 2
    $lock = Enter-OriginLock $Root
    try {
        $receipt = Read-Origin $Root
        if (-not $receipt) { throw '没有部署前原点，未猜测或删除旧部署资源。' }
        if ($receipt.status -eq 'complete') { Write-Host '此原点已完成，无需重复清理。'; return }
        if ($receipt.status -notin @('deployed','undoing')) { throw '部署未封存，保留全部现场，先核对原点。' }
        Assert-FileDatabase $Root $receipt
        Stop-OriginProcesses $Root $receipt
        if (-not $receipt.undo) {
            Assert-UndoSnapshot $Root $receipt
            $receipt.undo = [pscustomobject]@{ policy=$Policy; backup=$null; dataHash=(Get-InventoryDigest (Get-ArtifactInventory $Root @('data'))); dataDone=$false; done=@() }
            $receipt.status = 'undoing'
            Save-Origin $Root $receipt
        } elseif ($receipt.undo.policy -cne $Policy) { throw '重试须沿用已经确认的数据策略。' }
        if ($Policy -eq 'backup') {
            if (-not $receipt.undo.backup) {
                $receipt.undo.backup = New-UndoBackup $Root $receipt
                Save-Origin $Root $receipt
            }
            $backup = $receipt.undo.backup
            if ((Get-InventoryDigest (Get-ArtifactInventory $backup.path @('data','.runtime/config.env'))) -cne $backup.hash) { throw '原备份已改变，保留全部剩余对象。' }
        }
        Move-UndoData $Root $receipt $Policy
        Restore-OriginArtifacts $Root $receipt
        Restore-DependencyCache $Root
        if ($receipt.dataExisted) { throw '本轮产物已逆向处理；部署前已存在的data已保留，属于部分恢复。原点继续保留供核对。' }
        if ((Get-InventoryDigest (Get-ArtifactInventory $Root) -IncludeAcl) -cne (Get-InventoryDigest $receipt.before -IncludeAcl)) { throw '仍有未知或变更产物，部分恢复；原点保留。' }
        $receipt.status = 'complete'
        Save-Origin $Root $receipt
        Write-Host ('反部署完成；原点：' + (Get-OriginLocation $Root))
        if ($receipt.undo.backup) { Write-Host ('数据备份：' + $receipt.undo.backup.path) }
    } finally { Exit-OriginLock $lock }
}
# 外置缓存位置由项目路径标识，保留原有工具与真正共享资源。
function Get-DependencyCacheRoot([string]$Root) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $id = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Root)))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.cache' }
    $cache = [IO.Path]::GetFullPath((Join-Path $base "AcademicServices/deployment/project-$id"))
    Assert-PlainPath $cache
    if ($cache.StartsWith($Root.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw '依赖缓存必须位于项目外。' }
    return $cache
}
# 缓存也有独立before/after和原件，普通共享或后改内容阻断恢复。
function Restore-DependencyCache([string]$Root) {
    $pointer = Join-Path (Get-OriginLocation $Root) 'dependency-cache-root.txt'
    Assert-PlainPath $pointer
    if (-not (Test-Path -LiteralPath $pointer)) { return }
    $cache = Get-DependencyCacheRoot $Root
    if ([IO.File]::ReadAllText($pointer).Trim() -cne $cache) { throw '外置缓存所属项目位置已变化，保留原件。' }
    foreach ($process in @(Get-Process)) {
        try { $path=$process.Path } catch { continue }
        if ($path -and $path.StartsWith($cache.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw '专属依赖缓存仍有进程使用，未清理。' }
    }
    Invoke-OriginUndo $cache 'clear'
}
# END JOBS DEPLOYMENT LIFECYCLE

function Show-Intro {
    Write-Host "知序服务 | Windows 部署" -ForegroundColor Red
    $intro = '1、自述回车后选择本地部署或服务器部署。本地默认仅本机／模拟器，另可选择局域网或临时公网穿透。'
    if (Test-JobsEnterChoiceColor) { Write-Host $intro -ForegroundColor Blue }
    else { Write-Host $intro }
    Write-Host '静态锁仅Bootstrap；选模式后查官方最新稳定Go/fzf，本地另查cloudflared；摘要及健康通过后采用项目外版本缓存。' -ForegroundColor Blue
    Write-Host '默认回环和局域网不启动隧道。临时公网穿透为Demo，服务器部署只运行后端。'
    Write-Host '2、记录部署原点，再写 .runtime、data 和项目外专属缓存；原.tools只读复用，专属新缓存按原点撤回，不改全局PATH、系统服务或防火墙。'
    Write-Host '3、编译成功后在当前窗口运行；Ctrl+C停止，业务数据保留。'
    Write-Host '4、Go模块默认goproxy.cn，失败回退官方；GOPROXY可覆盖，仅当前进程生效。'
    Write-Host "源码：$ServerRoot"
    Write-Host "日志：$LogFile"
    if ($Check -or $Plan) { return }
    if ([Console]::IsInputRedirected) { throw '请在交互终端运行。' }
    if ((Read-JobsEnterChoiceHost '按回车继续；任意字符取消').Length -ne 0) { throw '已取消。' }
}
# 检查源码与Windows平台。
function Test-Source {
    if ($env:OS -ne 'Windows_NT') { throw '请使用当前系统专属入口。' }
    if (-not (Test-Path (Join-Path $ServerRoot 'go.mod')) -or -not (Test-Path (Join-Path $ServerRoot 'cmd/server'))) { throw '请保持根目录部署与代码/后端/后端代码的相对结构。' }
}
# 创建本次日志和工程内运行目录。
function Initialize-Runtime {
    foreach ($part in @('.runtime','.runtime/logs','.runtime/bin','.tools','data')) {
        $existing = Get-Item -Force -LiteralPath (Join-Path $ServerRoot $part) -ErrorAction SilentlyContinue
        if ($existing -and ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '拒绝写入链接运行目录。' }
    }
    foreach ($part in @('.runtime/logs','.tools')) {
        New-Item -ItemType Directory -Force -Path (Join-Path $ServerRoot $part) | Out-Null
    }
    Start-Transcript -Path $LogFile | Out-Null
}
# 验证候选Go版本，已有健康环境直接复用。
function Test-Go([string]$Candidate) {
    return (Test-BootstrapGo $Candidate)
}
# 需要下载时明确显示来源和目标，安装在本地工程。
function Ensure-Go {
    Start-DependencyCache
    $arch = Get-ToolArchitecture
    New-Item -ItemType Directory -Force -Path (Join-Path $DependencyCacheRoot ".tools/go/windows-$arch") | Out-Null
    if (Test-Go $env:GO_BIN) { return }
    $discovered = Get-Command go -ErrorAction SilentlyContinue
    if ($discovered -and (Test-Go $discovered.Source)) { return }
    if ($discovered) { Write-Host "现有Go未通过Bootstrap最低版本与健康检查；保留系统安装，改用项目外引导SDK。" }
    $manifest = Join-Path $DeployRoot 'deploy-tools.lock.tsv'
    if (-not (Test-Path -LiteralPath $manifest -PathType Leaf) -or ((Get-Item -LiteralPath $manifest).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '缺少可信 Go 引导锁清单。' }
    $goRows = @(Import-Csv -LiteralPath $manifest -Delimiter "`t" | Where-Object { $_.tool -ceq 'go' -and $_.os -ceq 'windows' -and $_.arch -ceq $arch })
    if ($goRows.Count -ne 1) { throw 'Go 引导锁缺少当前架构的唯一有效归档。' }
    $record = $goRows[0]
    $version = $record.version
    $archive = $record.filename
    $sha = $record.sha256
    $uri = $record.url
    if ($version -cnotmatch '^[0-9]+[.][0-9]+[.][0-9]+$' -or $record.kind -cne 'zip' -or
        $archive -cne "go$version.windows-$arch.zip" -or $uri -cne "https://go.dev/dl/$archive" -or
        $sha -cnotmatch '^[a-f0-9]{64}$') { throw 'Go 引导锁的版本、文件、SHA256 或官方来源不匹配。' }
    $legacyGo = Join-Path $ServerRoot ".tools/go$version/bin/go.exe"
    if (Test-Go $legacyGo) { return } # 只读复用旧工程SDK，不迁移。
    $localGo = Join-Path $DependencyCacheRoot ".tools/go/windows-$arch/$version/bin/go.exe"
    if (Test-Go $localGo) { return }
    $destination = Join-Path $DependencyCacheRoot ".tools/$archive"
    Write-Host "来源 | Go SDK | $uri -> $destination" -ForegroundColor Cyan
    Write-Host '按已确认模式准备本地Go，不更改系统安装。'
    $previousTls = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Receive-Dependency $uri $destination
    } finally { [Net.ServicePointManager]::SecurityProtocol = $previousTls }
    if ((Get-FileHash $destination -Algorithm SHA256).Hash.ToLowerInvariant() -ne $sha) { throw '下载摘要不匹配，未解压。' }
    $target = Join-Path $DependencyCacheRoot ".tools/go/windows-$arch/$version"
    if (Test-Path $target) { throw 'SDK目录存在但不健康；保留原目录，移走后重试。' }
    $stage = Join-Path $DependencyCacheRoot ('.tools/sdk-stage-' + [guid]::NewGuid().ToString('N'))
    Expand-Archive -LiteralPath $destination -DestinationPath $stage
    Move-Item -LiteralPath (Join-Path $stage 'go') -Destination $target
    Remove-Item -LiteralPath $stage
    if (-not (Test-Go $localGo)) { throw 'Go安装后健康检查失败。' }
}
# 读取隐藏密码，只在进程内短暂转换。
function Read-Password([string]$Prompt) {
    $secure = Read-JobsEnterChoiceHost $Prompt -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    if ($plain.Length -lt 12) { throw '密码至少12个字符。' }
    return $plain
}
# 只选择已有商城构建包；独立后端分发保留随包页面，不覆盖任何静态目录。
function Select-StaticRoots {
    $env:ADMIN_STATIC_DIR = Join-Path $ServerRoot 'admin-web'
    $env:CLIENT_STATIC_DIR = Join-Path $ServerRoot 'client-web'
    $client = Join-Path $CodeRoot '前端/PC端/Web'
    $admin = Join-Path $CodeRoot '前端/后台管理端/Flutter/Dist/ShopAdmin'
    if (Test-Path -LiteralPath (Join-Path $client 'index.html') -PathType Leaf) { $env:CLIENT_STATIC_DIR = $client }
    if (Test-Path -LiteralPath (Join-Path $admin 'index.html') -PathType Leaf) { $env:ADMIN_STATIC_DIR = $admin }
    Write-Host "用户端静态目录 | $env:CLIENT_STATIC_DIR"
    Write-Host "管理端静态目录 | $env:ADMIN_STATIC_DIR"
}
# 初次配置与只读加载，禁止执行配置文本。
function Configure-Server {
    $config = Join-Path $ServerRoot '.runtime/config.env'
    $existingConfig = Get-Item -Force -LiteralPath $config -ErrorAction SilentlyContinue
    if ($existingConfig -and ($existingConfig.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '拒绝读取或写入链接配置。' }
    if (-not (Test-Path $config)) {
        $listen = if ($DeployMode -eq 'lan') { "127.0.0.1:$LanPort" } else { Read-JobsEnterChoiceHost '监听地址 [127.0.0.1:8080]' }
        if (-not $listen) { $listen = '127.0.0.1:8080' }
        $admin = Read-Password '管理员admin密码（至少12字符）'
        $customer = Read-Password '客户customer密码（至少12字符）'
        if ($admin -eq $customer) { throw '两组密码必须不同。' }
        $secureDb = Read-JobsEnterChoiceHost 'PostgreSQL连接串（回车使用单实例本地文件存储）' -AsSecureString
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureDb)
        try { $database = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
        $lines = @('APP_ENV=production',"LISTEN_ADDR=$listen","ADMIN_PASSWORD=$admin","DEMO_CUSTOMER_PASSWORD=$customer","DATABASE_URL=$database",'CORS_ORIGINS=')
        [IO.File]::WriteAllLines($config,$lines,(New-Object Text.UTF8Encoding($false)))
        $acl = New-Object Security.AccessControl.FileSecurity
        $acl.SetAccessRuleProtection($true,$false)
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity,'FullControl','Allow')
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $config -AclObject $acl
        $admin = $null; $customer = $null; $database = $null; $lines = $null
    }
    if ((Get-Item -LiteralPath $config).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw '拒绝符号链接配置。' }
    $allowed = @('APP_ENV','LISTEN_ADDR','ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','CORS_ORIGINS','GOPROXY','PUBLIC_BASE_URL','JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','SHOP_PAYMENT_QR')
    foreach ($line in [IO.File]::ReadAllLines($config)) {
        if (-not $line -or $line.StartsWith('#')) { continue }
        $pair = $line.Split(@('='),2)
        if ($pair.Length -ne 2 -or $allowed -notcontains $pair[0]) { throw '发现未知配置键。' }
        [Environment]::SetEnvironmentVariable($pair[0],$pair[1],'Process')
    }
    $env:DATA_DIR = Join-Path $ServerRoot 'data'
    Select-StaticRoots
    if (-not $env:GOPROXY) { $env:GOPROXY = 'https://goproxy.cn|https://proxy.golang.org|direct' }
    $env:GOTELEMETRY = 'off'
    $env:GOMODCACHE = Join-Path $DependencyCacheRoot '.tools/gomodcache'
    $env:GOCACHE = Join-Path $DependencyCacheRoot '.tools/gobuildcache'
    $env:CGO_ENABLED = '0'; $env:GOTOOLCHAIN = 'local'
}
# 编译到临时程序，成功后替换；业务数据不动。
function Build-Server {
    $source = $env:GOPROXY -replace '(https?://)[^/@]*@','$1***@' -replace '\?[^|, ]*','?...'
    Write-Host "来源 | Go依赖 | $source | go.mod/go.sum固定版本 | 缓存 $env:GOMODCACHE"
    Push-Location $ServerRoot
    try {
        Build-LockedModule $ServerRoot (Join-Path $ServerRoot '.runtime/bin/server.next.exe') './cmd/server' '后端'
        Move-Item -Force -LiteralPath (Join-Path $ServerRoot '.runtime/bin/server.next.exe') -Destination (Join-Path $ServerRoot '.runtime/bin/server.exe')
    } finally { Pop-Location }
}
# 独立编译二维码辅助工具，失败不影响业务服务。
function Build-AccessQr {
    $script:QrReady = $false
    $script:QrBinary = Join-Path $ServerRoot '.runtime/bin/deployqr.exe'
    $script:QrOutput = Join-Path $ServerRoot ('.runtime/access-qr-' + [guid]::NewGuid().ToString('N'))
    Write-Host "来源 | 二维码编码依赖 | github.com/skip2/go-qrcode | 固定da1b6568686e + go.sum | 缓存 $env:GOMODCACHE"
    try {
        Push-Location (Join-Path $DeployRoot '公共组件/地址二维码')
        try {
            Build-LockedModule (Join-Path $DeployRoot '公共组件/地址二维码') "$QrBinary.next.exe" '.' '二维码工具'
        } finally { Pop-Location }
        Move-Item -LiteralPath "$QrBinary.next.exe" -Destination $QrBinary -Force
        New-Item -ItemType Directory -Path $QrOutput | Out-Null
        $script:QrReady = $true
    } catch { Write-Host '警告：二维码辅助工具构建失败；继续部署并保留URL。' -ForegroundColor Yellow }
}
# 将页面标记失效，已另存图片无法撤销。
function Expire-AccessQr {
    if ($script:QrReady) {
        try {
            & $QrBinary --expire --output-dir $QrOutput
            if ($LASTEXITCODE -ne 0) { throw '标记失败。' }
        } catch { Write-Host '警告：请丢弃本轮旧二维码。' -ForegroundColor Yellow }
    }
}
# 仅编码访问URL；纯文本终端使用离线HTML/SVG/PNG兜底。
function Show-AccessQr([string]$BaseUrl,[string]$Title,[string]$UserLabel = '用户端（复制下方整行）') {
    $base = $BaseUrl.TrimEnd('/')
    Write-AccessUrl $UserLabel "$base/client/"
    Write-AccessUrl '管理端（复制下方整行）' "$base/admin/"
    if (-not $script:QrReady -or ([uri]$base).IsLoopback -or ([uri]$base).Host -eq '0.0.0.0') { return }
    try {
        $qrArgs = @('--output-dir',$QrOutput,'--title',$Title,'--entry',"用户端|$base/client/",'--entry',"管理端|$base/admin/",'--terminal-width','0')
        if (Test-Path -LiteralPath (Join-Path $QrOutput 'index.html')) { Expire-AccessQr }
        & $QrBinary @qrArgs
        if ($LASTEXITCODE -ne 0) { throw '二维码参数或写入失败。' }
    } catch { Expire-AccessQr; Write-Host '警告：二维码未生成；原URL仍可复制，服务继续运行。' -ForegroundColor Yellow }
}
function Write-AccessUrl([string]$Label,[string]$Url) {
    Write-Host $Label
    if (-not [Console]::IsOutputRedirected -and $Host.UI.SupportsVirtualTerminal -and -not (Test-Path Env:NO_COLOR) -and $env:TERM -ne 'dumb') {
        [Console]::Write(([char]27).ToString() + '[1;32;4m')
        try { Write-Host $Url } finally { [Console]::Write(([char]27).ToString() + '[0m') }
    } else { Write-Host $Url }
}
# 外部入口需显式配置；回环地址明确标注不能用手机访问。
function Show-ServerAccess {
    if ($env:PUBLIC_BASE_URL -and ($env:PUBLIC_BASE_URL -notmatch '^https?://[^/?#@]+(?:/[^?#@]*)?$')) { Write-Host 'PUBLIC_BASE_URL必须为不含账户、查询参数或片段的HTTP/HTTPS入口；未显示该配置值。'; return }
    if ($env:PUBLIC_BASE_URL) { Show-AccessQr $env:PUBLIC_BASE_URL '知序｜服务器访问（按配置，尚未公网验收）' }
    else {
        $port = ($env:LISTEN_ADDR -split ':')[-1]
        if ($port -match '^\d+$') {
            Write-Host '仅本机：回环地址不能供手机扫码访问；请配置PUBLIC_BASE_URL为实际HTTPS域名后重新部署。'
            Write-AccessUrl '仅本机｜用户端' "http://127.0.0.1:$port/client/"
            Write-AccessUrl '仅本机｜管理端' "http://127.0.0.1:$port/admin/"
        }
    }
}
# 前台启动，错误可见，Ctrl+C停止。
function Start-Server {
    Write-Host "启动 | $env:LISTEN_ADDR | 管理端 /admin/ | Ctrl+C停止"
    $script:OwnServer = Start-Process -FilePath (Join-Path $ServerRoot '.runtime/bin/server.exe') -WorkingDirectory $ServerRoot -NoNewWindow -PassThru
    Add-OriginProcess $ServerRoot $script:OwnServer
    Show-ServerAccess
    while (-not $OwnServer.WaitForExit(1000)) { }
    if ($OwnServer.ExitCode -ne 0) { throw "服务退出码 $($OwnServer.ExitCode)" }
}
# 当前宿主架构只映射真实存在的原生资产。
function Get-ToolArchitecture {
    $architecture = $env:PROCESSOR_ARCHITEW6432
    if (-not $architecture) { $architecture = $env:PROCESSOR_ARCHITECTURE }
    switch ($architecture) {
        'AMD64' { return 'amd64' }
        'ARM64' { return 'arm64' }
        default { throw '仅支持64位x64与ARM64 Windows。' }
    }
}
# 健康工具直接复用；选择器须支持内部ID输出。
function Test-LocalTool([string]$Name,[string]$Candidate) {
    if (-not $Candidate -or -not (Test-Path -LiteralPath $Candidate -PathType Leaf)) { return $false }
    if ((Get-Item -LiteralPath $Candidate).Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
    $probeKeys = @('FZF_DEFAULT_OPTS','FZF_DEFAULT_OPTS_FILE','FZF_DEFAULT_COMMAND')
    $probeEnvironment = @{}
    if ($Name -eq 'fzf') {
        foreach ($key in $probeKeys) { $probeEnvironment[$key] = [Environment]::GetEnvironmentVariable($key,'Process'); [Environment]::SetEnvironmentVariable($key,'','Process') }
    }
    try {
        & $Candidate --version 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { return $false }
        if ($Name -eq 'fzf') { $help = & $Candidate --help 2>$null; $flag = '--accept-nth' }
        else { $help = & $Candidate tunnel --help 2>$null; $flag = '--url' }
        if ($LASTEXITCODE -ne 0 -or -not (($help -join "`n").Contains($flag))) { return $false }
        if ($Name -eq 'cloudflared') {
            $helpText = $help -join "`n"
            foreach ($requiredFlag in @('--config','--no-autoupdate','--origin-ca-pool')) {
                if (-not $helpText.Contains($requiredFlag)) { return $false }
            }
        }
        return $true
    } catch { return $false }
    finally { if ($Name -eq 'fzf') { foreach ($key in $probeKeys) { [Environment]::SetEnvironmentVariable($key,$probeEnvironment[$key],'Process') } } }
}
# 只从锁清单下载匹配架构的官方归档，校验后才执行。
function Ensure-LocalTool([string]$Name) {
    if ($script:DependencyLatestReady) { if ($Name -eq 'fzf') { return $FzfExe } else { return $CloudflaredExe } }
    Start-DependencyCache
    $override = if ($Name -eq 'fzf') { $env:FZF_BIN } else { $env:CLOUDFLARED_BIN }
    if (Test-LocalTool $Name $override) { return $override }
    if ($record.kind -eq 'unsupported') { throw "官方最新 $Name $($record.version)没有windows/$($record.arch)资产；仅可指定已验证原生工具，不使用其它架构。" }
    $found = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found -and (Test-LocalTool $Name $found.Source)) { return $found.Source }
    $arch = Get-ToolArchitecture
    $target = Join-Path $ServerRoot ".tools/deploy-$Name-windows-$arch"
    $local = Join-Path $target "$Name.exe"
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '拒绝链接工具缓存。' }
    if (Test-LocalTool $Name $local) { return $local }
    $lock = Join-Path $DeployRoot 'deploy-tools.lock.tsv'
    if (-not (Test-Path -LiteralPath $lock -PathType Leaf) -or ((Get-Item -LiteralPath $lock).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '缺少可信工具锁清单。' }
    $records = @(Import-Csv -LiteralPath $lock -Delimiter "`t" | Where-Object { $_.tool -eq $Name -and $_.os -eq 'windows' -and $_.arch -eq $arch })
    if ($records.Count -ne 1) { throw "没有锁定的 $Name/windows/$arch 原生资产；未使用其它架构。请指定已验证原生 CLOUDFLARED_BIN/FZF_BIN，或改用平台README的cpolar备选。" }
    $record = $records[0]
    $target = Join-Path $DependencyCacheRoot ('.tools/' + $Name + '/windows-' + $arch + '/' + $record.version)
    $local = Join-Path $target "$Name.exe"
    Assert-PlainPath $target
    if (Test-LocalTool $Name $local) { return $local }
    New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($target)) | Out-Null
    if ($record.url -notmatch '^https://github\.com/(junegunn/fzf|cloudflare/cloudflared)/releases/download/') { throw '工具来源不在官方锁定发布域。' }
    Write-Host "来源 | $Name $($record.version) | $($record.url) -> $target" -ForegroundColor Cyan
    Write-Host '按已确认自述准备项目外缓存中的Bootstrap工具；不修改全局PATH或注册服务。'
    $stage = Join-Path $DependencyCacheRoot ('.tools/tool-stage-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    $archive = Join-Path $stage $record.filename
    $previousTls = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Receive-Dependency $record.url $archive
    } finally { [Net.ServicePointManager]::SecurityProtocol = $previousTls }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $record.sha256) { throw '工具SHA256不匹配；未解压或执行。' }
    if ($record.kind -eq 'zip') { Expand-Archive -LiteralPath $archive -DestinationPath $stage }
    elseif ($record.kind -eq 'binary') { Copy-Item -LiteralPath $archive -Destination (Join-Path $stage "$Name.exe") }
    else { throw 'Windows入口不接受该归档格式。' }
    $candidate = Join-Path $stage "$Name.exe"
    if (-not (Test-LocalTool $Name $candidate)) { throw '工具执行健康检查失败；不回退到其它架构。' }
    if (Test-Path -LiteralPath $target) { throw '工具缓存存在但不健康，已保留；请移走损坏缓存后重试。' }
    New-Item -ItemType Directory -Path $target | Out-Null
    Move-Item -LiteralPath $candidate -Destination $local
    if (-not (Test-LocalTool $Name $local)) { throw '工具发布复检失败。' }
    return $local
}
# fzf接收UTF8显示文本；局部编码和选项随后恢复。
function Select-DeploymentOption([string]$Fzf,[string]$Prompt,[string[]]$Choices) {
    $savedOutput = $OutputEncoding
    $savedConsoleInput = [Console]::InputEncoding
    $savedConsoleOutput = [Console]::OutputEncoding
    $savedOpts = $env:FZF_DEFAULT_OPTS
    $savedOptsFile = $env:FZF_DEFAULT_OPTS_FILE
    $savedCommand = $env:FZF_DEFAULT_COMMAND
    try {
        $utf8 = New-Object Text.UTF8Encoding($false)
        $OutputEncoding = $utf8
        [Console]::InputEncoding = $utf8
        [Console]::OutputEncoding = $utf8
        $env:FZF_DEFAULT_OPTS = ''; $env:FZF_DEFAULT_OPTS_FILE = ''; $env:FZF_DEFAULT_COMMAND = ''
        $selected = $Choices | & $Fzf --height=45% --layout=reverse --border --no-multi "--delimiter=`t" --with-nth=2 --accept-nth=1 "--prompt=$Prompt > " '--header=回车选择；Esc取消，不启动后端'
        $selectorCode = $LASTEXITCODE
    } finally {
        $OutputEncoding = $savedOutput
        [Console]::InputEncoding = $savedConsoleInput
        [Console]::OutputEncoding = $savedConsoleOutput
        $env:FZF_DEFAULT_OPTS = $savedOpts; $env:FZF_DEFAULT_OPTS_FILE = $savedOptsFile; $env:FZF_DEFAULT_COMMAND = $savedCommand
    }
    if ($selectorCode -eq 1 -or $selectorCode -eq 130) { throw [OperationCanceledException]::new('已取消；未准备Go、改配置或启动后端。') }
    if ($selectorCode -ne 0) { throw "fzf失败（$selectorCode），未启动业务。" }
    if (@($selected).Count -ne 1 -or $selected -isnot [string]) { throw '选择结果必须为单一内部ID。' }
    return $selected
}
function Get-PrivateLanAddresses {
    Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction Stop | ForEach-Object {
        if ($_.IPAddress -match '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') { $_.IPAddress }
    } | Sort-Object -Unique
}
function Confirm-LanAccess([string]$Fzf) {
    $addresses = @(Get-PrivateLanAddresses)
    if (-not $addresses.Count) { throw '局域网调试未启动：找不到本机接口已分配的私网 IPv4。' }
    $script:LanAddress = if ($addresses.Count -eq 1) { $addresses[0] } else { Select-DeploymentOption $Fzf '选择和手机同网的 IPv4' @($addresses | ForEach-Object { "$_`t$_" }) }
    if ($addresses -cnotcontains $LanAddress) { throw '所选地址未分配给本机接口。' }
    $config = Join-Path $ServerRoot '.runtime/config.env'
    Assert-PlainPath $config
    $portText = '8080'
    if (Test-Path -LiteralPath $config -PathType Leaf) {
        $listenLine = Get-Content -LiteralPath $config | Where-Object { $_.StartsWith('LISTEN_ADDR=') } | Select-Object -Last 1
        if ($listenLine) { $portText = ($listenLine -split ':')[-1] }
    }
    $port = 0
    if ($portText -notmatch '^\d{1,5}$' -or -not [int]::TryParse($portText,[ref]$port) -or $port -lt 1 -or $port -gt 65535) { throw '局域网调试端口必须为1至65535。' }
    $script:LanPort = $port
    Write-Host "本轮仅在私网地址 ${LanAddress}:$LanPort 提供 HTTPS 调试入口；请使用可信网络和合成资料。"
    Write-TerminalLifetimeNotice
    $answer = Read-JobsEnterChoiceHost '确认本次仅局域网访问，直接回车继续；其它输入取消'
    if ($null -eq $answer -or $answer.Length -ne 0) { throw [OperationCanceledException]::new('已取消局域网部署。') }
}
function Select-DeploymentMode {
    $fzf = Ensure-LocalTool 'fzf'
    $selected = Select-DeploymentOption $fzf '部署方式' @("local`t本地部署", "server`t服务器部署（仅运行后端）")
    switch -CaseSensitive ($selected) {
        'server' { $script:DeployMode = 'server' }
        'local' {
            $scope = Select-DeploymentOption $fzf '本地访问范围' @("private`t仅本机／模拟器（默认）", "lan`t同一 Wi-Fi 真机调试（局域网）", "quick`t临时公网穿透（另行确认公开）")
            switch -CaseSensitive ($scope) {
                'private' { $script:DeployMode = 'private' }
                'lan' { Confirm-LanAccess $fzf; $script:DeployMode = 'lan' }
                'quick' { $script:DeployMode = 'local' }
                default { throw '无法识别本地访问范围，未启动业务。' }
            }
        }
        default { throw '无法识别部署方式，未启动业务。' }
    }
    Write-Host "部署模式 | $DeployMode"
}
# 计划与检查仅读取路径和平台，不创建日志或联网。
function Show-Plan {
    Write-Host '计划：自述回车 -> Bootstrap fzf -> 两模式选择 -> 官方最新稳定工具核验 -> 业务依赖更新报告 -> 密码配置/只读锁构建。'
    Write-Host '本地默认回环仅供本机／模拟器，不生成二维码。局域网须确认本机私网地址，健康后显示手机网页、API及二维码；两者均不使用隧道。临时公网穿透须另选并确认。'
    Write-Host '服务器：DEMO_MODE=0、不公开凭据；保留原配置，仅运行后端；不建立隧道。'
    Write-Host '静态锁部署/deploy-tools.lock.tsv仅作Bootstrap；正常选模式后查官方最新Go/fzf，本地另查cloudflared。已有工具须健康且版本达标，显式旧路径停止；下载验摘要后采用项目外版本缓存。'
    Write-Host '官方最新无对应原生资产时只接受显式指定且已验证的同平台新版本，否则停止，不混用架构。业务依赖只报告当前模块路径更新，独立回归后另行更新；客户端SDK不由后端部署升级。'
    Write-Host 'Quick免费、无SLA、200在途、无SSE、大陆可达性需实测。此计划未联网查询最新、下载、编译、写配置或发布。'
}
# 控制台只写样式，Host输出正文，让Transcript仅记录纯文本。
function Write-TerminalLifetimeNotice {
    $message = '关闭此运行终端，服务将结束'
    $color = -not [Console]::IsOutputRedirected -and $Host.UI.SupportsVirtualTerminal -and -not $env:NO_COLOR -and $env:TERM -ne 'dumb'
    if ($color) { [Console]::Write(([char]27).ToString() + '[1;31m') }
    try { Write-Host $message }
    finally { if ($color) { [Console]::Write(([char]27).ToString() + '[0m') } }
}
# 两模式显式设置Demo开关；本地模拟支付，只覆盖本次进程环境，不覆盖已有文件。
function Prepare-SelectedMode {
    $env:DEMO_MODE = '0'
    Remove-Item Env:LAN_DEBUG_HTTP,Env:LAN_DEBUG_HTTPS,Env:LOCAL_TLS_CERT,Env:LOCAL_TLS_KEY,Env:LOCAL_DEBUG_PASSWORDS -ErrorAction SilentlyContinue
    if ($DeployMode -eq 'lan') {
        if (@(Get-PrivateLanAddresses) -cnotcontains $LanAddress) { throw '所选私网地址在确认后变化，请重新运行。' }
        $env:APP_ENV = 'production'; $env:PAYMENT_MODE = 'mock'; $env:CORS_ORIGINS = ''; $env:LAN_DEBUG_HTTPS = '1'
        $env:LISTEN_ADDR = "${LanAddress}:$LanPort"
        $script:LocalUrl = "https://$env:LISTEN_ADDR"
        return
    }
    if ($DeployMode -notin @('local','private')) { return }
    $env:DEMO_MODE = '1'
    $env:PAYMENT_MODE = 'mock'
    $portText = ($env:LISTEN_ADDR -split ':')[-1]
    $portNumber = 0
    if (-not [int]::TryParse($portText,[ref]$portNumber) -or $portNumber -lt 1 -or $portNumber -gt 65535) { throw '本地监听端口必须为1至65535。' }
    $env:APP_ENV = 'production'; $env:LISTEN_ADDR = "127.0.0.1:$portNumber"; $env:CORS_ORIGINS = ''
    $script:LocalUrl = "https://$env:LISTEN_ADDR"
    if ($DeployMode -eq 'private') { Write-TerminalLifetimeNotice; return }
    $script:CloudflaredExe = Ensure-LocalTool 'cloudflared'
    Write-Host '当前为Demo：登录页公开管理员和客户测试账号密码，可复制；支付为模拟成功。仅使用专用演示账户和合成数据。'
    Write-Host '本次将创建可公网访问的临时HTTPS入口；必须使用非默认账户密码和合成测试数据。' -ForegroundColor Yellow
    Write-Host '不改系统代理、防火墙、电源、自启。Ctrl+C撤回本次入口，保留数据；网址重建会变化。'
    Write-TerminalLifetimeNotice
    if ((Read-JobsEnterChoiceHost '确认发布本次临时入口，直接回车继续；其它输入取消').Length -ne 0) { throw '已取消公网发布。' }
}
# Windows CreateProcess参数引用，兼容中文、空格、反斜杠及双引号。
function ConvertTo-NativeArgument([string]$Value) {
    return '"' + [regex]::Replace([regex]::Replace($Value,'(\\*)"','$1$1\"'),'(\\+)$','$1$1') + '"'
}
# 仅给确认后的本地模式签发会话证书，根目录沿用运行资料的原点清单。
function Initialize-DebugTls {
    if ($DeployMode -notin @('private','lan','local')) { return }
    if (-not (Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue)) { throw '严格核验本地 HTTPS 需要 curl.exe。' }
    $script:DebugCaDirectory = Join-Path $ServerRoot '.runtime/local-https-ca'
    $script:DebugTlsStage = Join-Path $ServerRoot ('.runtime/tls-session-' + [guid]::NewGuid().ToString('N'))
    Assert-PlainPath $DebugCaDirectory
    Assert-PlainPath $DebugTlsStage
    $null = New-Item -ItemType Directory -Path $DebugTlsStage
    Protect-Origin $DebugTlsStage
    $script:DebugTlsDirectory = Join-Path $DebugTlsStage 'session'
    $caSource = $DebugCaDirectory
    if (-not (Test-Path -LiteralPath $caSource)) { $caSource = Join-Path $DebugTlsStage 'root.pending' }
    $arguments = @('-prepare-debug-tls',$DebugTlsDirectory,'-local-ca-dir',$caSource)
    if ($DeployMode -eq 'lan') { $arguments += @('-lan-ip',$LanAddress) }
    & (Join-Path $ServerRoot '.runtime/bin/server.exe') @arguments
    if ($LASTEXITCODE -ne 0) { throw '本地 HTTPS 证书准备失败。' }
    if ($caSource -cne $DebugCaDirectory) {
        Protect-Origin $caSource
        [IO.Directory]::Move($caSource,$DebugCaDirectory)
    }
    $env:LOCAL_TLS_CERT = Join-Path $DebugTlsDirectory 'server.pem'
    $env:LOCAL_TLS_KEY = Join-Path $DebugTlsDirectory 'server.key'
}
function Clear-DebugTls {
    if ($DebugTlsStage -and (Test-Path -LiteralPath $DebugTlsStage)) {
        Assert-PlainPath $DebugTlsStage
        Remove-Item -LiteralPath $DebugTlsStage -Recurse -Force
    }
}
# 捕获本次Process对象和独立日志，不按进程名或端口杀进程。
function Start-OwnedProcess([string]$File,[string[]]$Arguments,[string]$Prefix) {
    $quoted = @($Arguments | ForEach-Object { ConvertTo-NativeArgument $_ })
    $parameters = @{ FilePath=$File; WorkingDirectory=$ServerRoot; NoNewWindow=$true; PassThru=$true; RedirectStandardOutput="$Prefix.stdout.log"; RedirectStandardError="$Prefix.stderr.log" }
    if ($quoted.Count) { $parameters.ArgumentList = $quoted -join ' ' }
    $process = Start-Process @parameters
    Add-OriginProcess $ServerRoot $process
    return $process
}
# 仅回收本次直接创建的两个Process，等待有界。
function Stop-OwnedProcesses {
    foreach ($process in @($script:OwnTunnel,$script:OwnServer)) {
        if ($null -eq $process) { continue }
        try {
            $process.Refresh()
            if (-not $process.HasExited) { Stop-Process -InputObject $process -ErrorAction SilentlyContinue }
            $null = $process.WaitForExit(5000)
        } catch { Write-Host '本次子进程已结束。' }
        finally { $process.Dispose() }
    }
    $script:OwnTunnel = $null; $script:OwnServer = $null
}
# 非HTTP服务占用也拒绝；绝不发布已在运行的服务。
function Test-LocalPort {
    $client = New-Object Net.Sockets.TcpClient
    try {
        $address = [uri]$LocalUrl
        $pending = $client.BeginConnect($address.Host,$address.Port,$null,$null)
        if (-not $pending.AsyncWaitHandle.WaitOne(1000)) { return $false }
        $client.EndConnect($pending)
        return $true
    } catch { return $false }
    finally { $client.Close() }
}
function Test-LocalHttps([string]$Path,[int]$TimeoutMs) {
    try {
        $curl = (Get-Command curl.exe -CommandType Application -ErrorAction Stop).Source
        $ca = Join-Path $DebugCaDirectory 'root-ca.pem'
        $seconds = [string][Math]::Ceiling($TimeoutMs / 1000)
        $code = & $curl --disable --noproxy '*' --fail --silent --connect-timeout 1 --max-time $seconds --cacert $ca --output NUL --write-out '%{http_code}' "$LocalUrl$Path" 2>$null
        return $LASTEXITCODE -eq 0 -and $code -eq '200'
    } catch { return $false }
}
# 验证本轮后端及监听，才显示访问地址或启动可选穿透。
function Start-HealthyLocalServer {
    if (Test-LocalPort) { throw '本地端口已被占用；未复用、停止或公开该服务。' }
    $serverPrefix = "$LogFile.server"
    $script:OwnServer = Start-OwnedProcess (Join-Path $ServerRoot '.runtime/bin/server.exe') @() $serverPrefix
    $healthy = $false
    for ($attempt=0; $attempt -lt 30; $attempt++) {
        $OwnServer.Refresh()
        if ($OwnServer.HasExited) { throw "本次后端已退出；见 $serverPrefix.stderr.log" }
        $healthy = Test-LocalHttps '/healthz' 1000
        if ($healthy) {
            $OwnServer.Refresh()
            if ($OwnServer.HasExited) { throw '健康响应时本次后端已退出。' }
            break
        }
        Start-Sleep -Seconds 1
    }
    if (-not $healthy) { throw "后端健康检查超时；见 $serverPrefix.stderr.log" }
    Remove-Item -LiteralPath $env:LOCAL_TLS_KEY -Force
    Write-Host "后端健康 | $LocalUrl | 本次PID $($OwnServer.Id)"
    $publicCa = Join-Path $DebugTlsDirectory 'root-ca.cer'
    Write-Host ('首次在浏览器或手机使用前请信任本部署专用根证书｜' + $publicCa)
    Write-Host ('根证书 SHA-256｜' + (Get-FileHash -LiteralPath $publicCa -Algorithm SHA256).Hash)
}
function Start-LocalDebug {
    Start-HealthyLocalServer
    if ($DeployMode -eq 'lan') {
        if (-not (Test-LocalHttps '/client/' 4000)) { throw '用户端页面无法访问，未公布手机调试地址。' }
        Write-Host '同一 Wi-Fi 真机调试｜手机和部署主机连接同一网络，使用本轮实际地址。'
        Show-AccessQr $LocalUrl '知序｜同一 Wi-Fi 真机调试' '手机浏览器｜用户端（复制下方整行）'
        Write-AccessUrl 'Flutter 真机｜API_BASE_URL（复制下方整行）' "$LocalUrl/api/v1"
    } else {
        Write-AccessUrl '仅本机／模拟器｜用户端（复制下方整行）' "$LocalUrl/client/"
        Write-AccessUrl '仅本机／模拟器｜API_BASE_URL（复制下方整行）' "$LocalUrl/api/v1"
    }
    Write-TerminalLifetimeNotice
    while (-not $OwnServer.WaitForExit(1000)) { }
    if ($OwnServer.ExitCode -ne 0) { throw "服务退出码 $($OwnServer.ExitCode)" }
}
# 经显式确认且后端验证通过后，始终只为本轮进程建立隧道。
function Start-LocalTunnel {
    Start-HealthyLocalServer
    $tunnelPrefix = "$LogFile.tunnel"
    $quickConfig = Join-Path $ServerRoot ('.runtime/logs/quick-config-' + [guid]::NewGuid().ToString('N') + '.yml')
    $quickStream = [IO.File]::Open($quickConfig,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $emptyMap = [Text.Encoding]::UTF8.GetBytes("{}`n"); $quickStream.Write($emptyMap,0,$emptyMap.Length) } finally { $quickStream.Dispose() }
    $tunnelEnvironment = @{}
    foreach ($item in Get-ChildItem Env:TUNNEL_*) { $tunnelEnvironment[$item.Name] = $item.Value }
    try {
        foreach ($key in $tunnelEnvironment.Keys) { Remove-Item -LiteralPath "Env:$key" -ErrorAction Stop }
        $script:OwnTunnel = Start-OwnedProcess $CloudflaredExe @('tunnel','--config',$quickConfig,'--no-autoupdate','--url',$LocalUrl,'--origin-ca-pool',(Join-Path $DebugCaDirectory 'root-ca.pem')) $tunnelPrefix
    } finally { foreach ($key in $tunnelEnvironment.Keys) { [Environment]::SetEnvironmentVariable($key,$tunnelEnvironment[$key],'Process') } }
    $deadline = 45
    if ($env:TUNNEL_START_TIMEOUT) {
        if (-not [int]::TryParse($env:TUNNEL_START_TIMEOUT,[ref]$deadline) -or $deadline -lt 1 -or $deadline -gt 300) { throw 'TUNNEL_START_TIMEOUT须为1至300秒。' }
    }
    Write-Host "等待临时HTTPS；隧道日志 $tunnelPrefix.stderr.log；Ctrl+C停止。"
    $url = ''; $elapsed = 0
    while ($true) {
        $OwnServer.Refresh(); $OwnTunnel.Refresh()
        if ($OwnServer.HasExited -or $OwnTunnel.HasExited) { throw '本次后端或隧道已退出，回收另一子进程；请检查各自日志。' }
        $logs = (Get-Content -LiteralPath "$tunnelPrefix.stdout.log","$tunnelPrefix.stderr.log" -Raw -ErrorAction SilentlyContinue) -join "`n"
        $matches = [regex]::Matches($logs,'https://[a-zA-Z0-9-]+\.trycloudflare\.com')
        $latest = if ($matches.Count -gt 0) { $matches[$matches.Count - 1].Value } else { '' }
        if ($latest -and $latest -ne $url) {
            $url = $latest
            Show-AccessQr $url '知序｜公网临时访问入口'
            Write-TerminalLifetimeNotice
            Write-Host '请以手机移动网络验真实登录、写入刷新重读和私有文件权限，页面演示数据不算验收。'
        } elseif (-not $url -and $elapsed -ge $deadline) { throw "隧道地址超时；检查网络或按README改用cpolar；见 $tunnelPrefix.stderr.log" }
        Start-Sleep -Seconds 1; $elapsed++
    }
}

# 编排自述、模式选择和工程内运行；取消时不触发业务配置。
$script:DependencyCacheStarted = $false
$script:DependencyLatestReady = $false
$script:DependencyCacheRoot = ''
$script:FzfExe = ''
# 外置但项目专属的版本缓存沿用同一原点收据，反部署精确撤回新增资源。
# 第一次写入前保存缓存原点；重复进入同一会话不重封原点。
function Start-DependencyCache {
    if ($script:DependencyCacheStarted) { return }
    $script:DependencyCacheRoot = Get-DependencyCacheRoot $ServerRoot
    $pointer = Join-Path (Get-OriginLocation $ServerRoot) 'dependency-cache-root.txt'
    Assert-PlainPath $pointer
    if ((Test-Path -LiteralPath $pointer) -and [IO.File]::ReadAllText($pointer).Trim() -cne $DependencyCacheRoot) { throw '依赖缓存所属项目路径改变，保留原件。' }
    $prior = Read-Origin $DependencyCacheRoot
    if ($prior -and $prior.status -eq 'complete') {
        $archive = Join-Path $DependencyCacheRoot ('.audit/cache-origin-' + $prior.id)
        Assert-PlainPath $archive
        if (Test-Path -LiteralPath $archive) { throw '旧缓存审计归档已存在，保留现场。' }
        New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($archive)) | Out-Null
        Move-Item -LiteralPath (Join-Path $DependencyCacheRoot '.deployment-state') -Destination $archive
    }
    $cacheLock = Enter-OriginLock $DependencyCacheRoot
    try { Start-Origin $DependencyCacheRoot }
    finally { Exit-OriginLock $cacheLock }
    [IO.File]::WriteAllText($pointer,$DependencyCacheRoot,(New-Object Text.UTF8Encoding($false)))
    $script:DependencyCacheStarted = $true
}
# 原生SDK只用于引导元数据查询，最终版本仍必须检查官方latest。
function Test-BootstrapGo([string]$Candidate) {
    if (-not $Candidate -or -not (Test-Path -LiteralPath $Candidate -PathType Leaf)) { return $false }
    try { $value = & $Candidate version 2>$null; if ($LASTEXITCODE -ne 0 -or $value -notmatch '^go version go(\d+\.\d+\.\d+) ') { return $false }; if ([version]$Matches[1] -lt [version]'1.24.0') { return $false }; $script:GoExe=$Candidate; return $true }
    catch { return $false }
}
# 单次请求有界，临时网络失败持续退避，不把404/校验错误视为网络重试。
function Receive-Dependency([string]$Uri,[string]$Destination) {
    $delay = 1
    while ($true) {
        try { Invoke-WebRequest -Uri $Uri -OutFile $Destination -UseBasicParsing -TimeoutSec 1200; return }
        catch {
            if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { throw }
            $status = 0
            if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
            if ($status -ne 0 -and $status -ne 429 -and $status -lt 500) { throw }
            Write-Host "依赖下载暂未完成（HTTP $status），$delay 秒后重试；Ctrl+C取消。"
            Start-Sleep -Seconds $delay
            $delay = [Math]::Min(20,$delay+1)
        }
    }
}
# 只构建标准库查询器，模块锁复制到本轮目录，check/plan不调用。
function Prepare-DependencyResolver {
    Start-DependencyCache
    $script:DependencyRunDir = Join-Path $DependencyCacheRoot ('.runtime/dependency-check-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $DependencyRunDir | Out-Null
    $source = Join-Path $DeployRoot '公共组件/依赖版本'
    $script:DependencyResolver = Join-Path $DependencyRunDir 'resolver.exe'
    $mod = Join-Path $DependencyRunDir 'resolver.mod'
    Copy-Item -LiteralPath (Join-Path $source 'go.mod') -Destination $mod
    $oldWork = $env:GOWORK; $oldChain = $env:GOTOOLCHAIN
    try { $env:GOWORK='off'; $env:GOTOOLCHAIN='local'
        Invoke-TimedGoBuild '版本解析器' $source @('-mod=readonly',"-modfile=$mod",'-trimpath','-o',$DependencyResolver,'.')
    } finally { $env:GOWORK=$oldWork; $env:GOTOOLCHAIN=$oldChain }
}
# 查询失败只有75属于可重试网络；其它错误必须停止，不静默回退旧锁。
function Resolve-LatestDependency([string]$Name) {
    $minimum = ((Get-Content -LiteralPath (Join-Path $ServerRoot 'go.mod') | Where-Object { $_ -match '^go ' }) -replace '^go\s+','').Trim()
    $arch = Get-ToolArchitecture; $delay=1
    while ($true) {
        $arguments = @('--tool',$Name,'--os','windows','--arch',$arch,'--locked-manifest',(Join-Path $DeployRoot 'deploy-tools.lock.tsv'))
        if ($Name -eq 'go') { $arguments += @('--minimum-go',$minimum) }
        $row = & $DependencyResolver @arguments
        $code = $LASTEXITCODE
        if ($code -eq 0) { break }
        if ($code -ne 75) { throw "官方 $Name 元数据或校验信息无效；未采用旧锁冒充最新。" }
        Write-Host "官方 $Name 元数据暂不可达，$delay 秒后重试；Ctrl+C取消。"
        Start-Sleep -Seconds $delay; $delay=[Math]::Min(20,$delay+1)
    }
    if (@($row).Count -ne 1) { throw '版本查询结果不是单条记录。' }
    $fields = ([string]$row).Split("`t")
    if ($fields.Count -ne 8 -or $fields[0] -cne $Name -or $fields[1] -cne 'windows' -or $fields[2] -cne $arch) { throw '版本查询结果与目标不匹配。' }
    return [pscustomobject]@{tool=$fields[0];os=$fields[1];arch=$fields[2];version=$fields[3];filename=$fields[4];sha256=$fields[5];url=$fields[6];kind=$fields[7]}
}
# 显式路径不覆盖；所有候选都要功能健康且版本达到官方目标。
function Test-LatestDependency([string]$Name,[string]$Candidate,[string]$Latest) {
    if (-not $Candidate) { return $false }
    if ($Name -eq 'go') {
        if (-not (Test-BootstrapGo $Candidate)) { return $false }
        $version = ((& $Candidate version) -split ' ')[2]
    } else {
        if (-not (Test-LocalTool $Name $Candidate)) { return $false }
        $probeKeys=@('FZF_DEFAULT_OPTS','FZF_DEFAULT_OPTS_FILE','FZF_DEFAULT_COMMAND');$probe=@{}
        foreach($key in $probeKeys){$probe[$key]=[Environment]::GetEnvironmentVariable($key,'Process');[Environment]::SetEnvironmentVariable($key,$null,'Process')}
        try { $version = [regex]::Match(((& $Candidate --version) -join ' '),'(?<!\d)v?\d+\.\d+(?:\.\d+)?(?!\d)').Value }
        finally { foreach($key in $probeKeys){[Environment]::SetEnvironmentVariable($key,$probe[$key],'Process')} }
    }
    Write-Host "依赖检查 | $Name | 当前 $version | 官方目标 $Latest | $Candidate"
    $comparison = & $DependencyResolver --compare $version --at-least $Latest
    if ($LASTEXITCODE -ne 0 -or $comparison -cne '1') { return $false }
    Write-Host "采用版本 | $Name $version（满足官方最新稳定基线 $Latest）"
    return $true
}
# 新版本在暂存目录校验通过后发布，不覆盖旧版本或显式工具。
function Ensure-LatestDependency([string]$Name) {
    $record = Resolve-LatestDependency $Name
    $override = switch ($Name) { 'go' { $env:GO_BIN } 'fzf' { $env:FZF_BIN } 'cloudflared' { $env:CLOUDFLARED_BIN } }
    if ($override) { if (-not (Test-LatestDependency $Name $override $record.version)) { throw "显式 $Name 路径不健康或过旧；请更新显式配置或取消该配置后重试，原文件保留。" }; return $override }
    $found = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found -and (Test-LatestDependency $Name $found.Source $record.version)) { return $found.Source }
    $target = Join-Path $DependencyCacheRoot ('.tools/' + $Name + '/windows-' + $record.arch + '/' + $record.version)
    Assert-PlainPath $target
    $relative = if ($Name -eq 'go') { 'bin/go.exe' } else { "$Name.exe" }
    $candidate = Join-Path $target $relative
    if (Test-LatestDependency $Name $candidate $record.version) { return $candidate }
    if (Test-Path -LiteralPath $target) { throw '版本缓存不健康，已保留原件，未覆盖。' }
    if ($record.filename -match '[/\\]' -or $record.filename.Contains('..') -or $record.url -notmatch '^https://(go\.dev/dl/|github\.com/(junegunn/fzf|cloudflare/cloudflared)/releases/download/)') { throw '依赖资产路径或来源无效。' }
    $stage = Join-Path $DependencyCacheRoot ('.tools/stage-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    $archive = Join-Path $stage $record.filename
    Write-Host "来源 | $Name $($record.version) | $($record.url) -> $target | 校验后切换"
    Receive-Dependency $record.url $archive
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -cne $record.sha256) { throw '依赖摘要不匹配，原件保留且不执行。' }
    if ($record.kind -eq 'zip') { Expand-Archive -LiteralPath $archive -DestinationPath $stage }
    elseif ($record.kind -eq 'binary') { Copy-Item -LiteralPath $archive -Destination (Join-Path $stage "$Name.exe") }
    else { throw 'Windows不支持此资产格式。' }
    $candidate = if ($Name -eq 'go') { Join-Path $stage 'go/bin/go.exe' } else { Join-Path $stage "$Name.exe" }
    if (-not (Test-LatestDependency $Name $candidate $record.version)) { throw '新依赖版本或健康检查失败，未切换。' }
    New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($target)) | Out-Null
    if ($Name -eq 'go') { Move-Item -LiteralPath (Join-Path $stage 'go') -Destination $target }
    else { New-Item -ItemType Directory -Path $target | Out-Null; Move-Item -LiteralPath $candidate -Destination (Join-Path $target "$Name.exe") }
    $candidate = Join-Path $target $relative
    if (-not (Test-LatestDependency $Name $candidate $record.version)) { throw '依赖发布后复检失败。' }
    return $candidate
}
# 本地模式才查询隧道版本；最终选定工具均已检查官方最新稳定。
function Prepare-LatestDependencies {
    Prepare-DependencyResolver
    $script:GoExe = Ensure-LatestDependency 'go'
    $script:FzfExe = Ensure-LatestDependency 'fzf'
    if ($DeployMode -eq 'local') { $script:CloudflaredExe = Ensure-LatestDependency 'cloudflared' }
    $script:DependencyLatestReady = $true
}
# 通过已拥有的进程对象等待 Go，按实际运行时间显示阶段。
function Invoke-TimedGoBuild([string]$Stage,[string]$Source,[string[]]$BuildArguments) {
    $logs = "$LogFile.build-" + [guid]::NewGuid().ToString('N')
    $arguments = @('build','-buildvcs=false') + $BuildArguments
    $quoted = ($arguments | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' '
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = $null
    try {
        Write-Host "编译阶段｜$Stage｜开始"
        $process = Start-Process -FilePath $GoExe -ArgumentList $quoted -WorkingDirectory $Source -NoNewWindow -PassThru -RedirectStandardOutput "$logs.stdout.log" -RedirectStandardError "$logs.stderr.log"
        $next = 5
        while (-not $process.WaitForExit(250)) {
            $elapsed = [math]::Floor($clock.Elapsed.TotalSeconds)
            if (-not [Console]::IsOutputRedirected -and $elapsed -ge $next) {
                Write-Host "编译阶段｜$Stage｜进行中，已用 ${elapsed}s"
                $next = $elapsed + 5
            }
        }
        $elapsed = [math]::Floor($clock.Elapsed.TotalSeconds)
        $code = $process.ExitCode
        if ($code -ne 0) {
            $failure = [InvalidOperationException]::new("编译阶段｜$Stage｜失败（退出码 $code），用时 ${elapsed}s；见 $logs.stderr.log")
            $failure.Data['NativeBuildExitCode'] = $code
            throw $failure
        }
        Write-Host "编译阶段｜$Stage｜完成，用时 ${elapsed}s"
    } finally {
        if ($null -ne $process) {
            if (-not $process.HasExited) {
                $stop = [Diagnostics.ProcessStartInfo]::new()
                $stop.FileName = Join-Path $env:SystemRoot 'System32/taskkill.exe'
                $stop.Arguments = "/PID $($process.Id) /T /F"
                $stop.UseShellExecute = $false
                $stop.CreateNoWindow = $true
                $stop.RedirectStandardOutput = $true
                $stop.RedirectStandardError = $true
                try {
                    $killer = [Diagnostics.Process]::Start($stop)
                    try { $null = $killer.WaitForExit(5000) } finally { $killer.Dispose() }
                } catch { if (-not $process.HasExited) { $process.Kill() } }
                $null = $process.WaitForExit(5000)
                $elapsed = [math]::Floor($clock.Elapsed.TotalSeconds)
                Write-Host "编译阶段｜$Stage｜已取消，用时 ${elapsed}s"
            }
            $process.Dispose()
        }
    }
}
# 构建使用临时锁副本，结束核对源锁字节；不执行go get/tidy。
function Build-LockedModule([string]$Source,[string]$Output,[string]$Package,[string]$Stage) {
    $mod = Join-Path $DependencyRunDir ('build-' + [guid]::NewGuid().ToString('N') + '.mod')
    $sum = [IO.Path]::ChangeExtension($mod,'.sum')
    $originalMod = [IO.File]::ReadAllBytes((Join-Path $Source 'go.mod'))
    [IO.File]::WriteAllBytes($mod,$originalMod)
    $sourceSum = Join-Path $Source 'go.sum'; $originalSum=$null
    if (Test-Path -LiteralPath $sourceSum) { $originalSum=[IO.File]::ReadAllBytes($sourceSum); [IO.File]::WriteAllBytes($sum,$originalSum) }
    $oldWork=$env:GOWORK; $oldChain=$env:GOTOOLCHAIN
    try { $env:GOWORK='off'; $env:GOTOOLCHAIN='local'
        Invoke-TimedGoBuild $Stage $Source @('-mod=readonly',"-modfile=$mod",'-trimpath','-o',$Output,$Package)
    } finally {
        $env:GOWORK=$oldWork; $env:GOTOOLCHAIN=$oldChain
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $Source 'go.mod'))) -cne [Convert]::ToBase64String($originalMod)) { throw '源go.mod发生漂移，未采用构建结果。' }
        if ($null -ne $originalSum -and [Convert]::ToBase64String([IO.File]::ReadAllBytes($sourceSum)) -cne [Convert]::ToBase64String($originalSum)) { throw '源go.sum发生漂移，未采用构建结果。' }
    }
}
# 同模块路径的更新仅报告；检查超时/失败可继续按已回归锁构建。
function Show-BusinessDependencyUpdates {
    foreach ($source in @($ServerRoot,(Join-Path $DeployRoot '公共组件/地址二维码'))) {
        if (-not (Test-Path -LiteralPath (Join-Path $source 'go.mod'))) { continue }
        $mod=Join-Path $DependencyRunDir ('report-' + [guid]::NewGuid().ToString('N') + '.mod')
        Copy-Item -LiteralPath (Join-Path $source 'go.mod') -Destination $mod
        $sum=Join-Path $source 'go.sum'
        if (Test-Path -LiteralPath $sum) { Copy-Item -LiteralPath $sum -Destination ([IO.Path]::ChangeExtension($mod,'.sum')) }
        Write-Host "业务库检查 | $source | 仅报告同模块路径更新，独立回归后更新；不执行go get/tidy。"
        & $DependencyResolver --module-report --go-bin $GoExe --module-dir $source --modfile $mod --timeout-seconds 30
        $reportCode = $LASTEXITCODE
        if ($reportCode -ge 128 -or $reportCode -lt 0) { throw (New-Object OperationCanceledException('业务更新检查已取消。')) }
        if ($reportCode -eq 3) { Write-Host '业务更新检查未完成；继续按已回归锁构建，不声称业务库已最新。' }
        elseif ($reportCode -ne 0) { throw '业务更新检查的路径/源码验证失败，停止构建。' }
    }
}
function Main {
    Show-Intro # 先说明影响并等待确认。
    Test-Source # 检查平台和完整源码。
    if ($Check -and $Plan) { throw 'Check和Plan不能同时使用。' }
    if ($Check) { Write-Host '检查通过；未编译、安装或启动。'; return }
    if ($Plan) { Show-Plan; return }
    $environmentKeys = @('APP_ENV','LISTEN_ADDR','ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','CORS_ORIGINS','GOPROXY','DATA_DIR','ADMIN_STATIC_DIR','CLIENT_STATIC_DIR','GOTELEMETRY','GOMODCACHE','GOCACHE','CGO_ENABLED','GOTOOLCHAIN','PUBLIC_BASE_URL','DEMO_MODE','PAYMENT_MODE','LAN_DEBUG_HTTP','LAN_DEBUG_HTTPS','LOCAL_TLS_CERT','LOCAL_TLS_KEY','LOCAL_DEBUG_PASSWORDS','JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','SHOP_PAYMENT_QR')
    $savedEnvironment = @{}
    foreach ($key in $environmentKeys) { $savedEnvironment[$key] = [Environment]::GetEnvironmentVariable($key,'Process') }
    $script:OriginLock = Enter-OriginLock $ServerRoot
    $originStarted = $false
    try {
        Start-Origin $ServerRoot # 在任何部署写入前保存原状态与归属。
        $originStarted = $true
        Initialize-Runtime # 确认后建立工具目录和日志。
        Select-DeploymentMode # fzf确认，取消不准备Go或业务配置。
        foreach ($part in @('.runtime/bin','data')) { New-Item -ItemType Directory -Force -Path (Join-Path $ServerRoot $part) | Out-Null }
        Ensure-Go # Bootstrap：只准备标准库查询器所需Go。
        Prepare-LatestDependencies # 官方最新稳定、摘要与健康校验后切换版本化缓存。
        Configure-Server # 初次密码配置，其后只读复用。
        Prepare-SelectedMode # 本地模式工具与公网发布确认。
        Show-BusinessDependencyUpdates # 只报告现有模块路径更新，独立回归后更新。
        Build-Server # 临时modfile、readonly构建，源锁不变。
        Initialize-DebugTls
        if ($DeployMode -in @('local','lan') -or ($DeployMode -eq 'server' -and $env:PUBLIC_BASE_URL)) { Build-AccessQr }
        switch ($DeployMode) {
            'local' { Start-LocalTunnel }
            'private' { Start-LocalDebug }
            'lan' { Start-LocalDebug }
            'server' { Start-Server }
        }
    } finally {
        Stop-OwnedProcesses
        try { Clear-DebugTls } catch { Write-Warning '本轮证书临时目录未能清理。' }
        Expire-AccessQr
        try { Stop-Transcript | Out-Null } catch { Write-Host '日志记录尚未启动或已结束。' }
        try { if ($script:DependencyCacheStarted) { Complete-Origin $DependencyCacheRoot '' }; if ($originStarted) { Complete-Origin $ServerRoot $env:DATABASE_URL } }
        finally {
            foreach ($key in $environmentKeys) {
                if ($null -eq $savedEnvironment[$key]) { Remove-Item -LiteralPath "Env:$key" -ErrorAction SilentlyContinue }
                else { [Environment]::SetEnvironmentVariable($key,$savedEnvironment[$key],'Process') }
            }
            Exit-OriginLock $script:OriginLock
        }
    }
}
try { Main } catch [OperationCanceledException] { Write-Host $_.Exception.Message; exit 130 } catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    if ($_.Exception.Data.Contains('NativeBuildExitCode')) { exit [int]$_.Exception.Data['NativeBuildExitCode'] }
    exit 1
}

# END JOBS_TERMINAL_STYLE_ORIGINAL_BODY
} finally {
    Stop-JobsTerminalStyle $__jobsTerminalStyleState
}

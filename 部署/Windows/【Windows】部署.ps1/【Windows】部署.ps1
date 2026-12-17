# 脚本自述：在当前后端配置、准备本地Go、编译并启动，不修改全局PATH或防火墙。
# 双击同级【Windows】部署.cmd包内的同名启动器进入；首次设置两组不同密码。-Check仅读取，不下载或写入。
# 可选 SMTP 从私有 .runtime/config.env 或启动环境读取。
param([switch]$Check,[switch]$Plan,[switch]$Standalone,[switch]$DatabaseReset)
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
function Write-JobsEnterChoiceText {
    param([Parameter(Position=0)][string]$Text, [switch]$NoNewline)
    if (-not (Test-JobsDisplayColor)) {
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
$CodeRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../代码/项目代码'))
$DeployRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$ServerRoot = Join-Path $CodeRoot '后端/后端代码'
$LogFile = Join-Path $ServerRoot ('.runtime/logs/deploy-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
$GoExe = ''
$DeployMode = ''; $CloudflaredExe = ''; $LocalUrl = ''; $LanAddress = ''; $LanPort = 0
$DebugCaDirectory = ''; $DebugTlsStage = ''; $DebugTlsDirectory = ''
$OwnServer = $null; $OwnTunnel = $null; $OwnJobsIM = $null
$JointJobsIMKits = $null; $JointOnlineConnection = $null; $JointDebugReady = ''
$JointJobsIMLauncher = ''; $JointJobsIMEngine = ''; $JointJobsIMState = ''
$JointDebugPort = 0
$SessionRecordPath = ''; $SessionStopPath = ''
$OriginLock = $null
# 打印自述并等待执行确认。
# BEGIN JOBS DEPLOYMENT LIFECYCLE
# 交互提示和完成提示共用控制台配色判断。
function Test-JobsDisplayColor {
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

# 只为当前控制台的成功提示着色，记录仍使用原始文字。
function Write-DeploymentSuccess([string]$Text) {
    Write-DeploymentUrls $Text -Style 32
}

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

# 仅信任当前用户及系统管理账户可访问的普通文件。
function Assert-PrivateOriginFile([string]$Path,[string]$Label) {
    Assert-PlainPath $Path
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label 未找到普通文件。" }
    if ($env:OS -ne 'Windows_NT') { return }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $trusted = @($user,'S-1-5-18','S-1-5-32-544')
    $acl = Get-Acl -LiteralPath $Path
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) { throw "$Label 的所有者无效。" }
    foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and $rule.IdentityReference.Value -notin $trusted) {
            throw "$Label 可被其他账户访问，已保留并停止。"
        }
    }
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

# 新会话只与同项目、同原点的旧运行会话协作交接，准备或反部署中的锁交由原入口处理。
function Request-AcademicSessionHandoff([string]$Root = $ServerRoot) {
    $directory = Get-OriginLocation $Root
    $sessionFile = Join-Path $directory 'running-session.json'
    Assert-PlainPath $sessionFile
    if (-not (Test-Path -LiteralPath $sessionFile -PathType Leaf)) { return }
    try { $record = [IO.File]::ReadAllText($sessionFile) | ConvertFrom-Json -ErrorAction Stop }
    catch {
        if (-not (Test-Path -LiteralPath $sessionFile -PathType Leaf)) { return }
        throw '已有会话记录无法核验，保留其进程。'
    }
    $origin = Read-Origin $Root
    $id = 0
    if (-not $origin -or $record.root -cne $Root -or $record.originId -cne $origin.id -or
        $record.ticket -cnotmatch '^[a-f0-9]{32}$' -or -not [int]::TryParse([string]$record.pid,[ref]$id) -or $id -lt 2) {
        throw '已有会话不属于当前工程原点，未接管。'
    }
    $old = Get-Process -Id $id -ErrorAction SilentlyContinue
    if (-not $old) { return }
    try {
        $pidFile = Join-Path $Root '.deployment-state/operation-lock/pid'
        $identityFile = Join-Path $Root '.deployment-state/operation-lock/identity'
        Assert-PlainPath $pidFile
        Assert-PlainPath $identityFile
        if ($old.StartTime.ToUniversalTime().Ticks.ToString() -cne [string]$record.started -or
            -not (Test-Path -LiteralPath $pidFile -PathType Leaf) -or [IO.File]::ReadAllText($pidFile).Trim() -cne [string]$record.pid -or
            -not (Test-Path -LiteralPath $identityFile -PathType Leaf) -or [IO.File]::ReadAllText($identityFile).Trim() -cne [string]$record.started) {
            throw '旧会话进程与操作锁身份不一致，未接管。'
        }
        $request = Join-Path $directory ('stop-' + $record.ticket)
        Assert-PlainPath $request
        if (-not (Test-Path -LiteralPath $request -PathType Leaf)) {
            try {
                $stream = [IO.File]::Open($request,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
                $stream.Dispose()
            } catch [IO.IOException] {
                if (-not (Test-Path -LiteralPath $request -PathType Leaf)) { throw }
            }
        }
        Write-Host '等待同项目旧会话确认退出并封存本轮状态。'
        $line = New-DeploymentStatusLine '等待旧会话退出' ([Diagnostics.Stopwatch]::StartNew())
        try { if (-not $old.WaitForExit(120000)) { throw '旧会话未按请求退出，保留旧实例和原点。' } }
        finally { if ($line) { $line.Dispose() } }
        Write-Host '本项目原运行会话已退出。'
    } finally { $old.Dispose() }
}

# 旧单项目入口没有交接票据。仅核验并停止原点登记的本项目后端。
function Stop-LegacyAcademicBackend([string]$Root) {
    Set-StrictMode -Version 2
    $owner = Join-Path $Root '.deployment-state/owner'
    Assert-PlainPath $owner
    if (-not (Test-Path -LiteralPath $owner -PathType Leaf) -or [IO.File]::ReadAllText($owner).Trim() -cne 'windows') { return }
    $originDirectory = Get-OriginLocation $Root
    $receiptPath = Join-Path $originDirectory 'receipt.json'
    $sessionPath = Join-Path $originDirectory 'running-session.json'
    Assert-PlainPath $receiptPath
    Assert-PlainPath $sessionPath
    if (-not (Test-Path -LiteralPath $receiptPath -PathType Leaf) -or (Test-Path -LiteralPath $sessionPath)) { return }
    Assert-PrivateOriginFile $receiptPath '部署原点收据'
    $receipt = Read-Origin $Root
    if (-not $receipt) { return }
    $binary = Join-Path $Root '.runtime/bin/server.exe'
    Assert-PlainPath $binary
    $rows = @($receipt.processes | Where-Object { $_.path -ieq $binary } | Group-Object pid)
    $wrapper = $null
    try {
        foreach ($group in $rows) {
            $process = Get-Process -Id ([int]$group.Name) -ErrorAction SilentlyContinue
            if (-not $process) { continue }
            try {
                $started = $process.StartTime.ToUniversalTime().Ticks.ToString()
                if (-not @($group.Group | Where-Object { [string]$_.started -ceq $started }).Count) { continue }
                if ($process.Path -ine $binary -or $process.Id -eq $PID) { throw '本项目后端进程身份无法核验，未发送停止信号。' }
                if (-not $wrapper) {
                    $lockDir = Join-Path $Root '.deployment-state/operation-lock'
                    Assert-PlainPath $lockDir
                    if (Test-Path -LiteralPath $lockDir) {
                        $pidFile = Join-Path $lockDir 'pid'
                        $identityFile = Join-Path $lockDir 'identity'
                        Assert-PrivateOriginFile $pidFile '旧会话锁'
                        Assert-PrivateOriginFile $identityFile '旧会话锁身份'
                        $wrapperId = 0
                        $identity = [IO.File]::ReadAllText($identityFile).Trim()
                        if (-not [int]::TryParse([IO.File]::ReadAllText($pidFile).Trim(),[ref]$wrapperId) -or $wrapperId -lt 2 -or
                            $wrapperId -eq $PID -or $wrapperId -eq $process.Id -or $identity -cnotmatch '^[0-9]+$') {
                            throw '旧会话操作锁身份无法核验，未发送停止信号。'
                        }
                        $wrapper = Get-Process -Id $wrapperId -ErrorAction SilentlyContinue
                        if ($wrapper -and $wrapper.StartTime.ToUniversalTime().Ticks.ToString() -cne $identity) {
                            throw '旧会话操作锁与运行进程不符，未发送停止信号。'
                        }
                    }
                }
                if (Test-Path -LiteralPath $sessionPath) { throw '检测到新部署会话，未停止后端。请重试。' }
                $null = $process.Handle
                if ($process.HasExited) { continue }
                Write-Host '正在停止部署原点已核验的学术服务后端。'
                Stop-Process -InputObject $process -ErrorAction Stop
                if (-not $process.WaitForExit(5000)) { throw '学术服务后端未在 5 秒内停止，未进入归零。' }
                Write-Host '部署原点登记的学术服务后端已停止。'
            } finally { $process.Dispose() }
        }
        if ($wrapper) {
            Write-Host '正在等待旧部署封存状态并释放操作锁。'
            $line = New-DeploymentStatusLine '等待旧部署封存' ([Diagnostics.Stopwatch]::StartNew())
            try { if (-not $wrapper.WaitForExit(120000)) { throw '旧部署尚未退出，未进入归零。' } }
            finally { if ($line) { $line.Dispose() } }
        }
    } finally {
        if ($wrapper) { $wrapper.Dispose() }
    }
}

# 状态行只写交互控制台。耗时操作阻塞时仍刷新，日志只收录独立的阶段消息。
function New-DeploymentStatusLine([string]$Title,[Diagnostics.Stopwatch]$Clock,[int]$Countdown = 0) {
    if (-not (Test-JobsDisplayColor) -or [Console]::IsErrorRedirected) { return }
    try {
        if ([Console]::WindowWidth -lt 4) { return }
        if (-not ('Jobs.AcademicStatusLine' -as [type])) {
            Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Threading;
namespace Jobs {
    public sealed class AcademicStatusLine : IDisposable {
        readonly object gate = new object();
        readonly string title;
        readonly Stopwatch clock;
        readonly int countdown;
        readonly Timer timer;
        bool closed;
        int frame, previous;
        public volatile string Detail = "";
        public AcademicStatusLine(string title, Stopwatch clock, int countdown) {
            this.title = title;
            this.clock = clock;
            this.countdown = countdown;
            timer = new Timer(Draw, null, 150, 200);
        }
        // 标题均为中英文固定文本，按双宽保守估计汉字，预留最后一列防止折行。
        static int Cells(string text) {
            int width = 0;
            foreach (char c in text) width += c < 128 ? 1 : 2;
            return width;
        }
        void Draw(object unused) {
            lock (gate) {
                if (closed) return;
                try {
                    int width = Math.Max(0, Console.WindowWidth - 1);
                    if (width < 3) return;
                    long seconds = clock.ElapsedMilliseconds / 1000;
                    string time = countdown > 0 ? "剩余 " + Math.Max(0L, countdown - seconds) + " 秒" : "已用 " + seconds + "s";
                    string status = time + Detail;
                    string text = title + (countdown > 0 ? "｜" : "｜进行中，") + status;
                    if (Cells(text) + 2 > width) text = status;
                    if (Cells(text) + 2 > width) text = time;
                    if (Cells(text) + 2 > width) text = "";
                    string line = text + " " + "|/-\\"[frame++ % 4];
                    int cells = Cells(line);
                    int padding = Math.Max(0, Math.Min(previous, width) - cells);
                    Console.Write("\r" + line + new string(' ', padding));
                    previous = cells;
                } catch (Exception) { /* 终端可能已关闭。 */ }
            }
        }
        public void Dispose() {
            lock (gate) {
                if (closed) return;
                closed = true;
                timer.Dispose();
                if (previous == 0) return;
                try {
                    int width = Math.Max(0, Console.WindowWidth - 1);
                    Console.Write("\r" + new string(' ', Math.Min(previous, width)) + "\r");
                } catch (Exception) { /* 终端可能已关闭。 */ }
            }
        }
    }
}
'@
        }
        return [Jobs.AcademicStatusLine]::new($Title,$Clock,$Countdown)
    } catch [System.Management.Automation.PipelineStoppedException] { throw }
    catch { return }
}

# 完成、异常或中断都先停止绘制，再由调用方报告结果或发起交互。
function Invoke-OriginProgress([string]$Title,[scriptblock]$Action) {
    Write-Host "$Title｜开始"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $line = New-DeploymentStatusLine $Title $clock
    try { & $Action $line }
    finally { if ($line) { $line.Dispose() } }
    Write-DeploymentSuccess ('{0}｜完成，用时 {1}s' -f $Title,[Math]::Floor($clock.Elapsed.TotalSeconds))
}

function Get-ArtifactInventory([string]$Root,[string[]]$Parts = @('.runtime','.tools'),$Progress) {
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
            if ($Progress) { $Progress.Detail = "（已核对 $($rows.Count) 项）" }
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
    if ($receipt.PSObject.Properties['operatorConfig'] -and
        ($receipt.operatorConfig.archive -cnotmatch '^operator-config-[a-f0-9]{32}$' -or $receipt.operatorConfig.hash -cnotmatch '^[A-F0-9]{64}$')) {
        throw '人工部署配置的归属记录无效，已保留原件。'
    }
    return $receipt
}

function Copy-OriginFiles([string]$Root,$Rows,[string]$Destination,$Progress) {
    Set-StrictMode -Version 2
    $copied = 0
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
        $copied++
        if ($Progress) { $Progress.Detail = "（已备份 $copied 项）" }
    }
}

# 配置只按数据读取，自动接纳与正常部署使用相同的键和格式。
function Read-DeploymentConfigEntries([string]$Path) {
    Assert-PlainPath $Path
    $allowed = @('APP_ENV','LISTEN_ADDR','ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','CORS_ORIGINS','GOPROXY','PUBLIC_BASE_URL',
        'JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','SHOP_PAYMENT_QR','SMTP_HOST','SMTP_PORT','SMTP_USERNAME','SMTP_PASSWORD','SMTP_FROM','SMTP_TLS_MODE')
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if (-not $line -or $line.StartsWith('#')) { continue }
        $pair = $line.Split(@('='),2)
        if ($pair.Length -ne 2 -or $allowed -notcontains $pair[0]) { throw '发现未知配置键。' }
        [pscustomobject]@{ name=$pair[0]; value=$pair[1] }
    }
}

# 仅接纳已有普通私有配置的内容变化，并保存目前的原件。
function Save-OperatorDeploymentConfig([string]$Root,$Current,$Previous) {
    Set-StrictMode -Version 2
    $relative = '.runtime/config.env'
    $before = @($Previous | Where-Object path -CEQ $relative)
    $after = @($Current | Where-Object path -CEQ $relative)
    if ($before.Count -ne 1 -or $after.Count -ne 1 -or $before[0].hash -ceq 'directory' -or $after[0].hash -ceq 'directory' -or
        $before[0].acl -cne $after[0].acl -or
        (Get-InventoryDigest @($Current | Where-Object path -CNE $relative) -IncludeAcl) -cne
        (Get-InventoryDigest @($Previous | Where-Object path -CNE $relative) -IncludeAcl)) {
        throw '上轮产物已被后续修改，请先核对反部署原点，不覆盖后续内容。'
    }
    $source = Join-Path $Root $relative
    Assert-PrivateOriginFile $source '人工部署配置'
    $null = Read-DeploymentConfigEntries $source
    $name = 'operator-config-' + [guid]::NewGuid().ToString('N')
    $directory = Join-Path (Get-OriginLocation $Root) $name
    Assert-PlainPath $directory
    $null = New-Item -ItemType Directory -Path $directory
    Protect-Origin $directory
    Copy-OriginFiles $Root $after $directory
    $snapshot = Join-Path $directory $relative
    Assert-PrivateOriginFile $snapshot '人工部署配置备份'
    $null = Read-DeploymentConfigEntries $snapshot
    if ((Get-OriginFileHash $snapshot) -cne $after[0].hash) { throw '人工部署配置备份未通过复核。' }
    return [pscustomobject]@{ archive=$name; hash=$after[0].hash; acl=$after[0].acl }
}

function Start-Origin([string]$Root, [scriptblock]$BeforeChanges, [switch]$AllowOperatorConfig) {
    Set-StrictMode -Version 2
    $receipt = Read-Origin $Root
    if ($receipt -and $receipt.status -ne 'complete') {
        if ($receipt.status -ne 'deployed') { throw '上轮部署或反部署未完成，请先按原点核对恢复；禁止覆盖依据。' }
        $operatorConfig = Invoke-OriginProgress '部署预检｜核对上次部署资源' {
            param($progress)
            $current = Get-ArtifactInventory $Root -Progress $progress
            if ((Get-InventoryDigest $current -IncludeAcl) -cne (Get-InventoryDigest $receipt.after -IncludeAcl)) {
                if (-not $AllowOperatorConfig) { throw '上轮产物已被后续修改，请先核对反部署原点，不覆盖后续内容。' }
                Save-OperatorDeploymentConfig $Root $current $receipt.after
            }
        }
        if ($BeforeChanges) { & $BeforeChanges }
        if ($operatorConfig) {
            $verified = @(Get-ArtifactInventory $Root @('.runtime/config.env'))
            if ($verified.Count -ne 1 -or $verified[0].hash -cne $operatorConfig.hash -or $verified[0].acl -cne $operatorConfig.acl) {
                throw '部署确认期间配置发生变化，原件和备份保留。'
            }
            $receipt | Add-Member -NotePropertyName operatorConfig -NotePropertyValue $operatorConfig -Force
            Write-DeploymentSuccess '已校验并私密备份人工配置，本轮部署使用当前配置。'
        }
        $receipt.status = 'deploying'
        Save-Origin $Root $receipt
        return
    }
    $directory = Get-OriginLocation $Root
    Assert-PlainPath $directory
    if ($receipt) {
        throw '此原点已完成反部署。重新部署前请把整个 .deployment-state 私密归档到项目外，保留审计；不自动覆盖或复用旧原点。'
    } elseif (Test-Path -LiteralPath $directory) { throw '原点目录无有效收据，保留以供人工核查。' }
    if ($BeforeChanges) { & $BeforeChanges }
    $before = @(Invoke-OriginProgress '部署预检｜扫描首次部署原点' {
        param($progress)
        Get-ArtifactInventory $Root -Progress $progress
    })
    $null = New-Item -ItemType Directory -Path $directory
    Protect-Origin $directory
    $receipt = [pscustomobject]@{ schema=1; id=[guid]::NewGuid().ToString('N'); root=$Root; status='preparing'; before=$before; after=@(); dataExisted=(Test-Path -LiteralPath (Join-Path $Root 'data')); database='file'; processes=@(); undo=$null }
    Save-Origin $Root $receipt
    Invoke-OriginProgress '部署预检｜备份首次部署原点' {
        param($progress)
        Copy-OriginFiles $Root $before (Join-Path $directory 'original') -Progress $progress
    }
    $receipt.status = 'deploying'
    Save-Origin $Root $receipt
}

function Complete-Origin([string]$Root,[string]$DatabaseURL,[string]$ProgressTitle = '部署收尾｜封存部署产物') {
    Set-StrictMode -Version 2
    $receipt = Read-Origin $Root
    if (-not $receipt -or $receipt.status -ne 'deploying') { throw '部署原点未开始，禁止伪造完成记录。' }
    Invoke-OriginProgress $ProgressTitle {
        param($progress)
        $receipt.after = @(Get-ArtifactInventory $Root -Progress $progress)
        $receipt.database = $(if ($DatabaseURL) { 'postgresql-external' } else { 'file' })
        $receipt | Add-Member -MemberType NoteProperty -Name stoppedMarker -Value (Get-OwnedStoppedMarker $Root $receipt) -Force
        $receipt.status = 'deployed'
        Save-Origin $Root $receipt
    }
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

function Add-OriginProcess([string]$Root,$Process,[string]$Role = 'service') {
    Set-StrictMode -Version 2
    $receipt = Read-Origin $Root
    $Process.Refresh()
    if ($Process.HasExited) { return }
    $receipt.processes = @($receipt.processes) + @([pscustomobject]@{ pid=$Process.Id; started=$Process.StartTime.ToUniversalTime().Ticks.ToString(); path=$Process.Path; role=$Role })
    Save-Origin $Root $receipt
}

function Stop-OriginProcesses([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    # 学术后端先停，受管 JobsIM 由本轮 Job 确保其全部子进程一起回收。
    $ordered = @($Receipt.processes | Sort-Object { [int]($_.PSObject.Properties['role'] -and $_.role -ceq 'jobsim') })
    foreach ($row in $ordered) {
        $process = Get-Process -Id ([int]$row.pid) -ErrorAction SilentlyContinue
        if (-not $process) { continue }
        try {
            if ($process.StartTime.ToUniversalTime().Ticks.ToString() -cne $row.started -or $process.Path -cne $row.path) { throw 'PID已复用或身份无法证明，保留进程并停止反部署。' }
            Stop-Process -InputObject $process -ErrorAction Stop
            if (-not $process.WaitForExit(5000)) { throw '本次进程未在5秒内停止。' }
        } finally { $process.Dispose() }
    }
    Assert-OriginDataStopped $Root $Receipt
}

function Assert-OriginDataStopped([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    # 非本入口启动的实例没有进程收据，保守阻断，不按PID文本或名称强杀。
    $data = Join-Path $Root 'data'
    $marker = Join-Path $data '.server-lock'
    if ((Test-Path -LiteralPath $marker) -and $Receipt -and $Receipt.PSObject.Properties.Name -contains 'stoppedMarker' -and $Receipt.stoppedMarker) {
        $proof = $Receipt.stoppedMarker
        if (Get-Process -Id ([int]$proof.pid) -ErrorAction SilentlyContinue) { throw '已记录标记PID重新存活，保留锁并停止。' }
        if ((Get-OriginFileHash $marker) -cne $proof.hash) { throw '服务锁已偏离部署封存证据，保留。' }
        $retired = Join-Path (Get-OriginLocation $Root) ('stopped-server-lock-' + $Receipt.id)
        Assert-PlainPath $retired
        if (Test-Path -LiteralPath $retired) {
            $retired += '-' + [guid]::NewGuid().ToString('N')
            Assert-PlainPath $retired
        }
        [IO.File]::Move($marker,$retired)
        if ((Get-OriginFileHash $retired) -cne $proof.hash) { throw '隔离服务锁不匹配，保留审计与数据，不清理。' }
    }
    foreach ($name in @('.server-lock','.server-guard')) {
        if (Test-Path -LiteralPath (Join-Path $data $name)) { throw '检测到无法核验的数据锁。已保留锁和数据，未继续操作。' }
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
    Invoke-OriginProgress '反部署预检｜核对上次部署资源' {
        param($progress)
        if ((Get-InventoryDigest (Get-ArtifactInventory $Root -Progress $progress) -IncludeAcl) -cne (Get-InventoryDigest $Receipt.after -IncludeAcl)) { throw '产物清单含后续变化或未知对象，保留全部业务数据与产物。' }
    }
    Invoke-OriginProgress '反部署预检｜复核将恢复的资源' {
        param($progress)
        $checked = 0
        foreach ($row in @($Receipt.after)) {
            if ($progress) { $progress.Detail = "（已核对 $checked 项）" }
            $checked++
            $before = @($Receipt.before | Where-Object { $_.path -ceq $row.path })
            if ($before.Count -eq 1 -and $before[0].hash -ceq $row.hash -and $before[0].acl -ceq $row.acl) { continue }
            $path = Join-Path $Root $row.path
            Assert-PlainPath $path
            if ($env:OS -eq 'Windows_NT' -and (Test-Path -LiteralPath $path) -and (Get-Acl -LiteralPath $path).Sddl -cne $row.acl) { throw ('产物权限发生后续变化，已保留：' + $row.path) }
            if ($row.hash -eq 'directory') { continue }
            if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $row.hash) { throw "产物已改变或缺失，保留并停止：$($row.path)" }
        }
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
    if ($Receipt.PSObject.Properties['operatorConfig']) {
        Write-Host '人工编辑的 .runtime/config.env 及其目录保留。'
    }
    Invoke-OriginProgress '反部署｜恢复原点资源' {
        param($progress)
        Restore-OriginEntries $Root $Receipt $progress
    }
}

function Restore-OriginEntries([string]$Root,$Receipt,$Progress) {
    $all = @(@($Receipt.before | ForEach-Object { $_.path }) + @($Receipt.after | ForEach-Object { $_.path }) | Sort-Object -Unique | Sort-Object Length -Descending)
    $checked = 0
    foreach ($relative in $all) {
        if ($Progress) { $Progress.Detail = "（已处理 $checked/$($all.Count) 项）" }
        $checked++
        if ($Receipt.PSObject.Properties['operatorConfig'] -and $relative -cin @('.runtime/config.env','.runtime')) { continue }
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

# 保留人工配置时应明确报告恢复范围。
function Assert-OriginRestored([string]$Root,$Receipt) {
    Set-StrictMode -Version 2
    Invoke-OriginProgress '反部署｜核对恢复结果' {
        param($progress)
        $actual = Get-InventoryDigest (Get-ArtifactInventory $Root -Progress $progress) -IncludeAcl
        if ($actual -ceq (Get-InventoryDigest $Receipt.before -IncludeAcl)) { return }
        if ($Receipt.PSObject.Properties['operatorConfig']) { throw '部分恢复：已保留人工部署配置及目录，首次部署原点与备份继续保留。' }
        throw '仍有未知或变更产物，部分恢复；原点保留。'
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
        Assert-OriginRestored $Root $receipt
        $receipt.status = 'complete'
        Save-Origin $Root $receipt
        Write-DeploymentSuccess ('反部署完成；原点：' + (Get-OriginLocation $Root))
        if ($receipt.undo.backup) { Write-Host ('数据备份：' + $receipt.undo.backup.path) }
    } finally { Exit-OriginLock $lock }
}
# 外置缓存位置由项目路径标识，保留原有工具与真正共享资源。
function Get-DependencyCacheRoot([string]$Root) {
    # 保留迁移前项目外专属依赖缓存的归属。
    $cacheKey = $Root -creplace '([\\/])项目代码(?=[\\/]后端[\\/]后端代码$)', ''
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $id = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($cacheKey)))).Replace('-','').ToLowerInvariant() }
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
    $intro = if ($Standalone) { '自述回车后选择单项目本地部署或服务器部署。' } else {
        '自述回车后输入或拖入 JobsIMKits 文件夹或其快捷方式，再选调试或线上接入独立 JobsIM。'
    }
    if (Test-JobsDisplayColor) { Write-Host $intro -ForegroundColor Blue }
    else { Write-Host $intro }
    if ($Standalone) {
        Write-Host '本地默认回环 HTTPS，另可选同 Wi-Fi 或需单独确认的临时公网穿透。'
        Write-Host '服务器模式复用生产配置，只运行后端。'
    } else {
        Write-Host '联合调试默认使用局域网 IP，可另加临时 HTTPS 域名。部署自动启动本轮私有 JobsIM 并核验就绪。'
        Write-Host '线上先核验既有 JobsIM HTTPS 和接入令牌。原单项目模式通过 -Standalone 进入。'
    }
    Write-Host '穿透成功只显示已核验的公网入口。失败后须明确选择退回，取消则停止本轮服务。'
    Write-Host '记录部署原点和专属缓存归属后编译。进度在支持的终端单行刷新，Ctrl+C 停止，业务数据保留。'
    Write-Host '模式确认后核验官方稳定 Go／fzf；Go 模块可由 GOPROXY 覆盖，仅作用于本次进程。'
    Write-Host '注册须验证并绑定邮箱，找回密码使用已绑定邮箱。请在后端 .runtime/config.env 或启动环境配置 SMTP 发码。联合调试发信需另行启用独立 SMTP。'
    Write-Host '部署结果按用户端、管理端分组。可用 fzf 打开页面，默认不打开。调试时本机用户端预填付款人，管理端预填协调人员，仍需点击登录。'
    Write-Host "源码：$ServerRoot"
    Write-Host "日志：$LogFile"
    if ($Check -or $Plan) { return }
    if ([Console]::IsInputRedirected) { throw '请在交互终端运行。' }
    if ((Read-JobsEnterChoiceHost '按回车继续；任意字符取消').Length -ne 0) { throw '已取消。' }
}
# 检查源码与Windows平台。
function Test-Source {
    if ($env:OS -ne 'Windows_NT') { throw '请使用当前系统专属入口。' }
    if (-not (Test-Path (Join-Path $ServerRoot 'go.mod')) -or -not (Test-Path (Join-Path $ServerRoot 'cmd/server'))) { throw '请保持根目录部署与代码/项目代码/后端/后端代码的相对结构。' }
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
    Write-DeploymentUrls "来源 | Go SDK | $uri -> $destination" -Style 36
    Write-Host '按已确认模式准备本地Go，不更改系统安装。'
    $previousTls = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Receive-Dependency $uri $destination -Sha256 $sha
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
function Read-AcademicPostgresUrl([string]$Prompt) {
    $secureDb = Read-JobsEnterChoiceHost $Prompt -AsSecureString
    if ($null -eq $secureDb) { throw '已取消 PostgreSQL 19.x 配置。' }
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureDb)
    try { $database = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    if ([string]::IsNullOrWhiteSpace($database)) { throw 'PostgreSQL 19.x 连接串不能为空。' }
    return $database
}
# 每个调试或公网演示会话使用独立 PostgreSQL 模式。
function Set-IsolatedAcademicPostgres {
    $database = $env:ACADEMIC_DEBUG_DATABASE_URL
    if ([string]::IsNullOrWhiteSpace($database)) {
        Remove-Item Env:DATABASE_URL -ErrorAction SilentlyContinue
        $env:ACADEMIC_DEPLOYMENT_STORAGE = 'registered-isolated'
        $env:ACADEMIC_DEBUG_POSTGRES_ROOT = $ServerRoot
    } else {
        $env:DATABASE_URL = $database
        $env:ACADEMIC_DEPLOYMENT_STORAGE = 'isolated'
        Remove-Item Env:ACADEMIC_DEBUG_POSTGRES_ROOT -ErrorAction SilentlyContinue
    }
}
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
        $database = if ($DeployMode -eq 'local') { '' } else { Read-AcademicPostgresUrl '业务 PostgreSQL 19.x 连接串（输入隐藏）' }
        $lines = @('APP_ENV=production',"LISTEN_ADDR=$listen","ADMIN_PASSWORD=$admin","DEMO_CUSTOMER_PASSWORD=$customer","DATABASE_URL=$database",'CORS_ORIGINS=')
        $lines += @('# Optional email verification','#SMTP_HOST=','#SMTP_PORT=','#SMTP_USERNAME=','#SMTP_PASSWORD=','#SMTP_FROM=','#SMTP_TLS_MODE=starttls')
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
    Remove-Item Env:DATABASE_URL,Env:ACADEMIC_DEPLOYMENT_STORAGE -ErrorAction SilentlyContinue
    foreach ($entry in (Read-DeploymentConfigEntries $config)) {
        [Environment]::SetEnvironmentVariable($entry.name,$entry.value,'Process')
    }
    $env:DATA_DIR = Join-Path $ServerRoot 'data'
    if ($DeployMode -ne 'local') {
        if ([string]::IsNullOrWhiteSpace($env:DATABASE_URL)) {
            throw "请在 $config 中设置业务 PostgreSQL 19.x 的 DATABASE_URL，旧数据保持原样。"
        }
        $env:ACADEMIC_DEPLOYMENT_STORAGE = 'persistent'
    }
    Select-StaticRoots
    Initialize-ServerBuildEnvironment
}
function Initialize-ServerBuildEnvironment {
    if (!(Test-Path Env:GOPROXY) -and $GoExe -and !$Check -and !$Plan) {
        $values = @(& $GoExe env GOPROXY GOENV 2>$null)
        if ($LASTEXITCODE -eq 0 -and $values.Count -eq 2 -and $values[0] -ceq 'https://proxy.golang.org,direct') {
            $custom = $values[1] -ne 'off' -and (Test-Path -LiteralPath $values[1] -PathType Leaf) -and (Select-String -LiteralPath $values[1] -Pattern '^GOPROXY=' -Quiet)
            if (!$custom) { $env:GOPROXY = Get-JobsDefaultGoProxy }
        }
    }
    $env:GOTELEMETRY = 'off'
    $env:GOMODCACHE = Join-Path $DependencyCacheRoot '.tools/gomodcache'
    $env:GOCACHE = Join-Path $DependencyCacheRoot '.tools/gobuildcache'
    $env:CGO_ENABLED = '0'; $env:GOTOOLCHAIN = 'local'
}
# 编译到临时程序，成功后替换；业务数据不动。
function Build-Server {
    $source = $env:GOPROXY -replace '(https?://)[^/@]*@','$1***@' -replace '\?[^|, ]*','?...'
    Write-DeploymentUrls "来源 | Go依赖 | $source | go.mod/go.sum固定版本 | 缓存 $env:GOMODCACHE"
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
# 二维码工具只接收公开地址。读取 Go 的 UTF-8 输出后恢复当前控制台编码。
function Invoke-AccessQrTool([string[]]$Arguments) {
    $saved = @{}
    $savedOutput = [Console]::OutputEncoding
    try {
        foreach ($key in @('ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','ACADEMIC_DEBUG_DATABASE_URL',
            'JOBS_IM_HOST_CHAT_TOKEN','JOBS_IM_HOST_CHAT_CONFIG','SHOP_PAYMENT_QR','SMTP_USERNAME','SMTP_PASSWORD','GOPROXY')) {
            $saved[$key] = [Environment]::GetEnvironmentVariable($key,'Process')
            [Environment]::SetEnvironmentVariable($key,$null,'Process')
        }
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        & $QrBinary @Arguments
        if ($LASTEXITCODE -ne 0) { throw '二维码工具执行失败。' }
    } finally {
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key,$saved[$key],'Process') }
        [Console]::OutputEncoding = $savedOutput
    }
}
# 将页面标记失效，已另存图片无法撤销。
function Expire-AccessQr {
    if ($script:QrReady) {
        try {
            $null = Invoke-AccessQrTool @('--expire','--output-dir',$QrOutput)
        } catch { Write-Host '警告：请丢弃本轮旧二维码。' -ForegroundColor Yellow }
    }
}
# 只生成一次本地页面。PowerShell 5.1 读取 Go 输出时也要保留中文路径。
function New-AccessQrPage([string]$BaseUrl,[string]$Title,[bool]$AdminReady,[switch]$LanBrowser) {
    if (-not $script:QrReady) { return }
    try {
        $qrArgs = @('--output-dir',$QrOutput,'--title',$Title,'--terminal-width','0','--terminal-parts',
                    '--entry',"用户端|$BaseUrl/client/")
        if ($LanBrowser) { $qrArgs += '--lan-browser' }
        if ($AdminReady) { $qrArgs += @('--entry',"管理端|$BaseUrl/admin/") }
        $page = Join-Path $QrOutput 'index.html'
        if (Test-Path -LiteralPath $page) { Expire-AccessQr }
        $result = @(Invoke-AccessQrTool $qrArgs)
        if ($result.Count -ne 1 -or $result[0] -cnotmatch '^file://[^\s#?]+/index\.html$' -or
            -not (Test-Path -LiteralPath $page -PathType Leaf)) { throw '二维码页面未生成。' }
        return $result[0]
    } catch {
        Expire-AccessQr
        Write-Host '警告：二维码未生成，服务继续运行。' -ForegroundColor Yellow
    }
}
# 调试凭据仅写交互控制台，避开 Transcript、重定向与二维码参数。
function Write-DebugAccount([string]$Route) {
    if ([Console]::IsOutputRedirected) { return }
    if ($DeployMode -eq 'lan') {
        $customer = $script:LanCustomerPassword
        $admin = $script:LanAdminPassword
    } elseif (Test-JointDebugMode) {
        $customer = $env:DEMO_CUSTOMER_PASSWORD
        $admin = $env:ADMIN_PASSWORD
    } else { return }
    if ($Route -eq 'client' -and $customer) {
        [Console]::WriteLine('【付款人】')
        [Console]::WriteLine('账户：customer')
        [Console]::WriteLine("密码：$customer")
    } elseif ($Route -eq 'admin' -and $admin) {
        [Console]::WriteLine('【协调人员】')
        [Console]::WriteLine('账户：admin')
        [Console]::WriteLine("密码：$admin")
    }
}
# 电脑链接、手机扫码和联合调试信息按端展示。局域网原点只用于手机和 Flutter。
function Show-DeploymentAccess([string]$BaseUrl,[string]$Title = '',[switch]$LanBrowser,[string]$LoopbackUrl = '') {
    $origin = $null
    if (-not [uri]::TryCreate($BaseUrl,[UriKind]::Absolute,[ref]$origin) -or $origin.Scheme -cne 'https' -or -not $origin.Host) { return }
    $base = $BaseUrl.TrimEnd('/')
    $browser = if ($LanBrowser) { $LoopbackUrl } else { $base }
    $adminReady = (Get-TunnelBrowserRoutes) -contains '/admin/'
    $qrPage = if ($Title -and $browser -and -not $origin.IsLoopback -and $origin.Host -ne '0.0.0.0') {
        New-AccessQrPage $base $Title $adminReady -LanBrowser:$LanBrowser
    }
    $joint = Test-JointDebugMode
    if ($joint) {
        $flutter = Join-Path $CodeRoot '前端/移动端/Flutter'
        Write-Host "Flutter 工程｜$flutter"
    }
    $entries = @(
        @{ Label='用户端'; Route='client'; Anchor='entry-1'; Target='lib/main.dart' }
        @{ Label='管理端'; Route='admin'; Anchor='entry-2'; Target='lib/main_coordinator.dart' }
    )
    foreach ($entry in $entries) {
        Write-Host ''
        Write-DeploymentUrls $entry.Label -Style '1;33'
        $route = $entry.Route
        if ($route -eq 'admin' -and -not $adminReady) {
            Write-Host '管理端页面尚未构建，请按部署说明提供 Flutter Web 成品。'
        } else {
            if ($browser) { Write-AccessUrl '电脑浏览器' "$browser/$route/" }
            if ($qrPage) { Write-AccessUrl '手机扫码｜打开本地二维码页面' "$qrPage#$($entry.Anchor)" }
            elseif ($LanBrowser) { Write-Host "手机专用（HTTPS）｜$($origin.Authority)/$route/" }
        }
        Write-DebugAccount $route
        if ($joint -and (Test-Path -LiteralPath (Join-Path $flutter $entry.Target) -PathType Leaf)) {
            Write-DeploymentUrls "flutter run -d DEVICE_ID -t $($entry.Target) --dart-define=API_BASE_URL=$base/api/v1"
        }
    }
}
# 只为交互终端着色，PowerShell Transcript 保留纯文本。
function Write-DeploymentUrls([string]$Text,[string]$Style = '') {
    if (-not (Test-JobsDisplayColor)) {
        Write-Host $Text
        return
    }
    $hostStyle = @{}
    switch ($Style) {
        '32' { $hostStyle.ForegroundColor = 'DarkGreen' }
        '36' { $hostStyle.ForegroundColor = 'DarkCyan' }
        '1;33' { $hostStyle.ForegroundColor = 'Yellow' }
        '1;31' { $hostStyle.ForegroundColor = 'Red' }
    }
    $capability = $Host.UI.PSObject.Properties['SupportsVirtualTerminal']
    if ($null -eq $capability -or -not [bool]$capability.Value) {
        Write-Host $Text @hostStyle
        return
    }
    $escape = [string][char]27
    $reset = $escape + '[0m'
    $baseStyle = if ($Style) { $escape + '[' + $Style + 'm' } else { '' }
    $offset = 0
    $hasUrls = $false
    $styled = [Text.StringBuilder]::new($baseStyle)
    foreach ($match in [regex]::Matches($Text, '[A-Za-z][A-Za-z0-9+.-]*://[^\s<>"''，。；：！？、（）【】《》「」『』“”‘’]+')) {
        $url = $match.Value
        while ($url.Length) {
            $last = $url[$url.Length-1]
            $open = switch ($last) { ')' { '(' } ']' { '[' } '}' { '{' } default { $null } }
            if ('.,;:!?'.Contains([string]$last) -or
                ($open -and [regex]::Matches($url,[regex]::Escape([string]$last)).Count -gt [regex]::Matches($url,[regex]::Escape($open)).Count)) {
                $url = $url.Substring(0,$url.Length-1)
            } else { break }
        }
        $hasUrls = $true
        $prefix = $Text.Substring($offset,$match.Index-$offset)
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $null = $styled.Append($prefix).Append($escape + '[32;4m').Append($url).Append($reset).Append($baseStyle)
        } elseif ($match.Index -eq 0 -and $url.Length -eq $Text.Length) {
            # 5.1 的 Host 会重设颜色，用原生命令写纯文本并保留地址下划线。
            [Console]::Write($escape + '[32;4m')
            try { Write-Host $url -ForegroundColor DarkGreen }
            finally { [Console]::Write($reset) }
            return
        } else {
            # 混合行按原文一次写入，便于逐行核对 Transcript。
            Write-Host $Text
            return
        }
        $offset = $match.Index + $url.Length
    }
    if ((-not $hasUrls -and -not $Style) -or $PSVersionTable.PSVersion.Major -lt 7) {
        Write-Host $Text.Substring($offset) @hostStyle
        return
    }
    $null = $styled.Append($Text.Substring($offset)).Append($reset)
    $rendering = $PSStyle.OutputRendering
    try {
        $PSStyle.OutputRendering = 'Ansi'
        Write-Host $styled.ToString()
    } finally {
        $PSStyle.OutputRendering = $rendering
    }
}
function Write-AccessUrl([string]$Label,[string]$Url) {
    Write-Host $Label
    Write-DeploymentUrls $Url
}

# 只等待本轮 fzf，并保持已有服务退出和会话交接的监测。
function Read-DeploymentBrowserChoice([string[]]$Choices,[string]$TunnelFallback = '') {
    $selector = $null; $items = $null; $result = $null
    $options = @{}
    $consoleModes = @{}
    try {
        if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
            if (-not ('Jobs.DeploymentBrowserConsole' -as [type])) {
                Add-Type -Namespace Jobs -Name DeploymentBrowserConsole -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int n);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out uint mode);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, uint mode);
'@
            }
            foreach ($number in @(-10,-11)) {
                $handle = [Jobs.DeploymentBrowserConsole]::GetStdHandle($number)
                $mode = [uint32]0
                if (-not [Jobs.DeploymentBrowserConsole]::GetConsoleMode($handle,[ref]$mode)) { return 'skip' }
                $consoleModes[$handle] = $mode
            }
            $cursorVisible = [Console]::CursorVisible
        }
        $keys = @('FZF_DEFAULT_COMMAND','FZF_DEFAULT_OPTS','FZF_DEFAULT_OPTS_FILE')
        if ($TunnelFallback) {
            $keys += @('ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','JOBS_IM_HOST_CHAT_TOKEN','SHOP_PAYMENT_QR',
                'SMTP_USERNAME','SMTP_PASSWORD','GOPROXY','JOBS_IM_HOST_CHAT_CONFIG','LOCAL_DEBUG_PASSWORDS')
        }
        foreach ($key in $keys) {
            $options[$key] = [Environment]::GetEnvironmentVariable($key,'Process')
            [Environment]::SetEnvironmentVariable($key,$null,'Process')
        }
        $items = [IO.Path]::GetTempFileName()
        $result = [IO.Path]::GetTempFileName()
        [IO.File]::WriteAllLines($items,$Choices,(New-Object Text.UTF8Encoding($false)))
        if ($TunnelFallback) {
            $parameters = Get-DeploymentSelectorArguments '临时公网 HTTPS 未就绪' "↑/↓ 选择、回车确认，Esc／←／Ctrl+C 停止本轮服务"
            $parameters += '--bind=up:up,down:down,esc:abort,left:abort,ctrl-c:print(__academic_interrupt)+accept'
        } else {
            $parameters = Get-DeploymentSelectorArguments '浏览器访问' '↑/↓ 选择、回车确认；Esc 跳过，服务继续运行'
        }
        $arguments = ($parameters | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' '
        $selector = Start-Process -FilePath $FzfExe -ArgumentList $arguments -NoNewWindow -PassThru -RedirectStandardInput $items -RedirectStandardOutput $result
        while (-not $selector.WaitForExit(250)) {
            if ((Test-AcademicSessionStop) -or $OwnServer.HasExited -or ($OwnJobsIM -and $OwnJobsIM.HasExited)) { return 'skip' }
            if ($OwnTunnel -and $OwnTunnel.HasExited) {
                if (-not $TunnelFallback) { return 'skip' }
                if ($Choices -match '^wait\t') { return 'exited' }
            }
        }
        $selection = [IO.File]::ReadAllLines($result,[Text.Encoding]::UTF8)
        if ($TunnelFallback -and $selection.Length -and $selection[0] -ceq '__academic_interrupt') {
            throw [OperationCanceledException]::new('已停止本轮部署。')
        }
        if ($selector.ExitCode -in @(1,130)) { return 'skip' }
        if ($selector.ExitCode -ne 0) { throw "fzf 退出码 $($selector.ExitCode)" }
        if ($selection.Length -ne 1) { return 'skip' }
        return $selection[0]
    } finally {
        if ($selector) {
            if (-not $selector.HasExited) {
                Stop-Process -InputObject $selector -ErrorAction SilentlyContinue
                $null = $selector.WaitForExit(1000)
                foreach ($handle in $consoleModes.Keys) {
                    $null = [Jobs.DeploymentBrowserConsole]::SetConsoleMode($handle,$consoleModes[$handle])
                }
                if ($consoleModes.Count) { [Console]::CursorVisible = $cursorVisible }
            }
            $selector.Dispose()
        }
        foreach ($temporary in @($items,$result)) {
            if ($temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue }
        }
        foreach ($key in $options.Keys) { [Environment]::SetEnvironmentVariable($key,$options[$key],'Process') }
    }
}

# 联合调试只在明确选择本机预填时打开回环地址，不切换已发布的域名。
function Open-DeploymentPages([string]$BaseUrl,[ValidateSet('client','admin','both')][string]$Route,[switch]$LocalPrefill) {
    if ($LocalPrefill -and $DeployMode -eq 'integration-tunnel') {
        $BaseUrl = Get-VerifiedLoopbackUrl
        if (-not $BaseUrl) { return }
    }
    if ($Route -in @('client','both')) { Start-Process -FilePath "$BaseUrl/client/" }
    if ($Route -in @('admin','both')) { Start-Process -FilePath "$BaseUrl/admin/" }
}
# 只在可交互的桌面打开已发布的网页。证书只交给系统证书界面。
function Show-DeploymentBrowserChoice([string]$BaseUrl,[string]$PublicCertificate = '') {
    if (-not [Environment]::UserInteractive -or $Host.Name -cne 'ConsoleHost' -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or
        $env:TERM -ieq 'dumb' -or $env:SSH_CONNECTION -or $env:SSH_TTY -or
        $env:IS_SOURCETREE_RUNTIME -eq '1' -or -not $FzfExe -or -not $OwnServer) { return }
    $origin = $null
    if ($BaseUrl -match '[\s\p{Cc}?#@\\]' -or -not [uri]::TryCreate($BaseUrl,[UriKind]::Absolute,[ref]$origin) -or
        $origin.Scheme -cne 'https' -or -not $origin.Host) { return }
    $base = $origin.AbsoluteUri.TrimEnd('/')
    if (-not $PublicCertificate) {
        # 服务器和公网隧道地址必须使用系统信任并通过健康检查。
        $healthy = $false
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                $response = Invoke-WebRequest -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 2 -Uri "$base/healthz"
                $healthy = ($response.StatusCode -eq 200)
            } catch {}
            if ($healthy -or $OwnServer.HasExited -or (Test-AcademicSessionStop)) { break }
            if ($attempt -lt 2) { Start-Sleep -Seconds 1 }
        }
        if (-not $healthy) { Write-Host '浏览器菜单已跳过：本轮访问地址尚未通过健康检查。'; return }
    } else {
        # 部署专用 CA 的校验成功不能代替系统或独立浏览器的证书信任。
        $healthy = $false
        try {
            $response = Invoke-WebRequest -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 2 -Uri "$base/healthz"
            $healthy = ($response.StatusCode -eq 200)
        } catch {}
        if (-not $healthy) {
            Write-Host '系统尚未验证本地 HTTPS 证书。首次访问可先打开公开 CA 并核对指纹；已在浏览器单独设置信任时，可直接选择页面。'
        }
    }
    $localPrefill = -not $PublicCertificate -and $DeployMode -eq 'integration-tunnel'
    $note = if ($localPrefill) { '（本机 HTTPS 预填，隧道保持运行）' } else { '' }
    $choices = @("skip`t不打开浏览器（默认）")
    $hasClient = $env:CLIENT_STATIC_DIR -and (Test-Path -LiteralPath (Join-Path $env:CLIENT_STATIC_DIR 'index.html') -PathType Leaf)
    $hasAdmin = $env:ADMIN_STATIC_DIR -and (Test-Path -LiteralPath (Join-Path $env:ADMIN_STATIC_DIR 'index.html') -PathType Leaf)
    if ($hasClient) { $choices += "client`t打开前端用户页$note" }
    if ($hasAdmin) { $choices += "admin`t打开后端管理页$note" }
    if ($hasClient -and $hasAdmin) { $choices += "both`t打开前端用户页和后端管理页$note" }
    if ($localPrefill) {
        if ($hasClient) { $choices += "public-client`t打开公网用户页（手动登录）" }
        if ($hasAdmin) { $choices += "public-admin`t打开公网管理页（手动登录）" }
        $PublicCertificate = Join-Path $DebugTlsDirectory 'root-ca.cer'
    }
    if ($PublicCertificate -and (Test-Path -LiteralPath $PublicCertificate -PathType Leaf)) {
        try {
            Assert-PlainPath $PublicCertificate
            $choices += "certificate`t打开公开调试 CA，手动设置信任"
        } catch { Write-Warning '公开调试 CA 路径无法核验，证书选项不可用。' }
    }
    if ($choices.Count -eq 1) { return }
    Write-DeploymentSuccess '部署成功｜可选择打开前端用户页或后端管理页。'
    $privateKeys = @('ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','JOBS_IM_HOST_CHAT_TOKEN','SHOP_PAYMENT_QR',
        'SMTP_USERNAME','SMTP_PASSWORD','GOPROXY','JOBS_IM_HOST_CHAT_CONFIG','LOCAL_DEBUG_PASSWORDS')
    $saved = @{}
    try {
        foreach ($key in $privateKeys) {
            $saved[$key] = [Environment]::GetEnvironmentVariable($key,'Process')
            [Environment]::SetEnvironmentVariable($key,$null,'Process')
        }
        while ($true) {
            $selected = Read-DeploymentBrowserChoice $choices
            if ($selected -ceq 'skip' -or $OwnServer.HasExited -or (Test-AcademicSessionStop) -or
                ($OwnTunnel -and $OwnTunnel.HasExited) -or
                -not ($choices | Where-Object { $_.StartsWith("$selected`t",[StringComparison]::Ordinal) })) { return }
            try {
                if ($selected -ceq 'certificate') {
                    Assert-PlainPath $PublicCertificate
                    if ($localPrefill) { Show-LocalDebugTrust }
                    Write-Host '请核对 SHA-256 指纹，在证书界面确认信任后回到本菜单。'
                    Start-Process -FilePath $PublicCertificate
                    continue
                }
                $route = $selected -creplace '^public-', ''
                Open-DeploymentPages $base $route -LocalPrefill:($localPrefill -and $selected -ceq $route)
            } catch { Write-Warning '未能打开所选内容，请复制已显示的访问地址或证书路径。' }
            return
        }
    } catch { Write-Warning '浏览器菜单暂不可用，请复制已显示的访问地址。' }
    finally {
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key,$saved[$key],'Process') }
    }
}

# 公网健康先按系统信任验证 HTTPS 和实际 HTTP 状态。
function Test-PublicServerHttps {
    $base = $env:PUBLIC_BASE_URL.TrimEnd('/')
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        try {
            $response = Invoke-WebRequest -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 2 -Uri "$base/healthz"
            if ($response.StatusCode -eq 200) { return $true }
        } catch {}
        if ($OwnServer.HasExited -or (Test-AcademicSessionStop)) { break }
        if ($attempt -lt 2) { Start-Sleep -Seconds 1 }
    }
    return $false
}
# 前台启动，错误可见，Ctrl+C停止。
function Start-Server {
    Write-Host "启动 | $env:LISTEN_ADDR | 管理端 /admin/ | Ctrl+C停止"
    if (-not $env:PUBLIC_BASE_URL) {
        Start-LocalDebug
        return
    }
    Start-HealthyLocalServer
    Write-Host "反向代理 HTTPS 回源｜$LocalUrl"
    Write-Host ('反向代理信任的公开 CA｜' + (Join-Path $DebugCaDirectory 'root-ca.pem'))
    if (Test-PublicServerHttps) {
        Show-DeploymentAccess $env:PUBLIC_BASE_URL '知序｜服务器 HTTPS 访问'
        Show-DeploymentBrowserChoice $env:PUBLIC_BASE_URL
    } else { Write-Host '公网 HTTPS 尚未通过证书与健康检查；本机 HTTPS 源站已就绪，请核对反向代理的地址与 CA。' }
    while (-not $OwnServer.WaitForExit(1000)) { if (Test-AcademicSessionStop) { return } }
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
        else { $help = & $Candidate tunnel --protocol http2 --help 2>$null; $flag = '--url' }
        if ($LASTEXITCODE -ne 0 -or -not (($help -join "`n").Contains($flag))) { return $false }
        if ($Name -eq 'cloudflared') {
            $helpText = $help -join "`n"
            foreach ($requiredFlag in @('--config','--no-autoupdate','--origin-ca-pool','--origin-server-name')) {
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
    Write-DeploymentUrls "来源 | $Name $($record.version) | $($record.url) -> $target" -Style 36
    Write-Host '按已确认自述准备项目外缓存中的Bootstrap工具；不修改全局PATH或注册服务。'
    $stage = Join-Path $DependencyCacheRoot ('.tools/tool-stage-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    $archive = Join-Path $stage $record.filename
    $previousTls = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Receive-Dependency $record.url $archive -Sha256 $record.sha256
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
# 开始菜单和就绪后菜单共用 fzf 的显示与返回协议。
function Get-DeploymentSelectorArguments([string]$Prompt,[string]$Header) {
    return @('--height=45%','--layout=reverse','--border','--no-multi',"--delimiter=`t",
        '--with-nth=2','--accept-nth=1',"--prompt=$Prompt > ","--header=$Header")
}
# fzf接收UTF8显示文本；局部编码和选项随后恢复。
function Select-DeploymentOption([string]$Fzf,[string]$Prompt,[string[]]$Choices,[switch]$AllowBack) {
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
        $header = '↑/↓ 选择，回车确认；Esc取消，不启动后端'
        if ($AllowBack) { $header += '；← 回到上一页配置' }
        $parameters = (Get-DeploymentSelectorArguments $Prompt $header) + @('--bind=up:up,down:down,esc:abort,ctrl-c:abort')
        if ($AllowBack) { $parameters += '--expect=left,shift-left,alt-left,ctrl-left,ctrl-shift-left,alt-shift-left,ctrl-alt-left,ctrl-alt-shift-left' }
        $selected = @($Choices | & $Fzf @parameters)
        $selectorCode = $LASTEXITCODE
    } finally {
        $OutputEncoding = $savedOutput
        [Console]::InputEncoding = $savedConsoleInput
        [Console]::OutputEncoding = $savedConsoleOutput
        $env:FZF_DEFAULT_OPTS = $savedOpts; $env:FZF_DEFAULT_OPTS_FILE = $savedOptsFile; $env:FZF_DEFAULT_COMMAND = $savedCommand
    }
    $selected = @($selected | Where-Object { $_ -ne '' })
    if ($AllowBack -and $selectorCode -in @(0,1) -and $selected.Count -gt 0 -and $selected[0] -cmatch '^(?:(?:ctrl|alt|shift)-)*left$') {
        Clear-JobsConfigPendingInput
        return 'back'
    }
    if ($selectorCode -eq 1 -or $selectorCode -eq 130) { throw [OperationCanceledException]::new('已取消；未准备Go、改配置或启动后端。') }
    if ($selectorCode -ne 0) { throw "fzf失败（$selectorCode），未启动业务。" }
    if ($selected.Count -ne 1 -or $selected[0] -isnot [string]) { throw '选择结果必须为单一内部ID。' }
    return $selected[0]
}
function Get-PrivateLanAddresses {
    Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction Stop | ForEach-Object {
        if ($_.IPAddress -match '^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)') { $_.IPAddress }
    } | Sort-Object -Unique
}
function Confirm-LanAccess([string]$Fzf) {
    $addresses = @(Get-PrivateLanAddresses)
    if (-not $addresses.Count) { throw '局域网调试未启动：找不到本机接口已分配的私网 IPv4。' }
    $candidates = @($addresses | ForEach-Object { "$_`t$_" })
    while ($true) {
        $script:LanAddress = if ($addresses.Count -eq 1) { $addresses[0] } elseif (Test-JointDebugMode) {
            Select-JointOption '选择和手机同网的 IPv4' $candidates -AllowBack
        } else { Select-DeploymentOption $Fzf '选择和手机同网的 IPv4' $candidates -AllowBack }
        if ($LanAddress -eq 'back') { return 'back' }
        if ($addresses -cnotcontains $LanAddress) { throw '所选地址未分配给本机接口。' }
        $portText = [string]$JointDebugPort
        if (-not (Test-JointDebugMode)) {
            $config = Join-Path $ServerRoot '.runtime/config.env'
            Assert-PlainPath $config
            $portText = '8080'
            if (Test-Path -LiteralPath $config -PathType Leaf) {
                $listenLine = Get-Content -LiteralPath $config | Where-Object { $_.StartsWith('LISTEN_ADDR=') } | Select-Object -Last 1
                if ($listenLine) { $portText = ($listenLine -split ':')[-1] }
            }
        }
        $port = 0
        if ($portText -notmatch '^\d{1,5}$' -or -not [int]::TryParse($portText,[ref]$port) -or $port -lt 1 -or $port -gt 65535) { throw '局域网调试端口必须为1至65535。' }
        $script:LanPort = $port
        if ($DeployMode -ceq 'integration-tunnel') {
            Write-Host "本轮使用私网地址 ${LanAddress}:$LanPort 作为 HTTPS 源站。公网访问需在下一页确认。"
            $prompt = '确认本次局域网地址，直接回车继续；其它输入取消'
        } else {
            Write-Host "本轮在私网地址 ${LanAddress}:$LanPort 和同端口的 127.0.0.1 提供 HTTPS 调试入口；请使用可信网络和合成资料。"
            $prompt = '确认本次仅局域网访问，直接回车继续；其它输入取消'
        }
        $reply = Read-AcademicConfigChoice $prompt
        if ($reply.Back) {
            if ($addresses.Count -gt 1) { continue }
            return 'back'
        }
        if ($null -eq $reply.Answer -or $reply.Answer.Length -ne 0) { throw [OperationCanceledException]::new('已取消局域网部署。') }
        return 'accepted'
    }
}

# 只读取快捷方式记录的目标路径，不打开快捷方式或采用其启动参数。
function Read-JointJobsIMShortcutTarget([string]$Path) {
    $shell = $null
    $shortcut = $null
    try {
        $shell = New-Object -ComObject WScript.Shell -ErrorAction Stop
        $shortcut = $shell.CreateShortcut($Path)
        return [string]$shortcut.TargetPath
    } catch {
        throw '无法读取 JobsIMKits 的 Windows 快捷方式。'
    } finally {
        if ($null -ne $shortcut) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut) }
        if ($null -ne $shell) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) }
    }
}

# 只接受直接选中的目录快捷方式，实路径及其父目录仍需通过原有检查。
function Resolve-JointJobsIMKitsDirectory([string]$Path) {
    $visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $parent = ''
    while ($true) {
        if ([string]::IsNullOrWhiteSpace($Path) -or $Path -match '[\p{Cc}]|^(?:[A-Za-z][A-Za-z0-9+.-]+:|[A-Za-z]:($|[^\\/])|[\\/]{2}[?.][\\/])') {
            throw 'JobsIMKits 路径或快捷方式目标无效。'
        }
        if (-not [IO.Path]::IsPathRooted($Path)) {
            if (-not $parent) { throw '请输入完整的 JobsIMKits 路径。' }
            $Path = [IO.Path]::Combine($parent,$Path)
        }
        if ([IO.Path]::DirectorySeparatorChar -eq '\' -and $Path -match '^[\\/](?![\\/])') {
            throw 'JobsIMKits 路径及快捷方式目标必须明确指定盘符或共享根目录。'
        }
        $candidate = [IO.Path]::GetFullPath($Path)
        if ($candidate.Length -gt [IO.Path]::GetPathRoot($candidate).Length) { $candidate = $candidate.TrimEnd('\','/') }
        if ($visited.Count -ge 32 -or -not $visited.Add($candidate)) { throw 'JobsIMKits 快捷方式形成循环或层级过深。' }
        $parent = [IO.Path]::GetDirectoryName($candidate)
        if ($parent) { Assert-PlainPath $parent }
        try { $item = Get-Item -LiteralPath $candidate -Force -ErrorAction Stop }
        catch { throw '找不到 JobsIMKits 目录或快捷方式的目标。' }
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            if (-not $item.PSIsContainer -or $item.LinkType -notin @('SymbolicLink','Junction')) {
                throw '请选择可用的 JobsIMKits 文件夹快捷方式。'
            }
            $targets = @($item.Target)
            if ($targets.Count -ne 1) { throw '无法识别 JobsIMKits 文件夹链接的目标。' }
            $Path = [string]$targets[0]
            continue
        }
        if ($item.PSIsContainer) { return $item.FullName }
        if ($item.Extension -ine '.lnk') { throw '请选择 JobsIMKits 文件夹或指向它的 Windows 快捷方式。' }
        $Path = Read-JointJobsIMShortcutTarget $item.FullName
    }
}

# 组件目录独立于学术工程，选择路径只按文件系统数据解析。
function Resolve-JointJobsIMKits([string]$InputPath) {
    $candidate = $InputPath.Trim()
    if ($candidate.StartsWith('& ')) { $candidate = $candidate.Substring(2).TrimStart() }
    if ($candidate.Length -ge 2 -and (
        ($candidate[0] -eq '"' -and $candidate[-1] -eq '"') -or
        ($candidate[0] -eq "'" -and $candidate[-1] -eq "'"))) {
        $quotedWithSingle = $candidate[0] -eq "'"
        $candidate = $candidate.Substring(1,$candidate.Length-2)
        if ($quotedWithSingle) { $candidate = $candidate.Replace("''","'") }
    }
    $root = Resolve-JointJobsIMKitsDirectory $candidate
    $academic = (Split-Path -Parent (Split-Path -Parent $CodeRoot)).TrimEnd('\','/')
    $boundary = [IO.Path]::DirectorySeparatorChar
    $chosen = $root.TrimEnd('\','/')
    if (($chosen + $boundary).StartsWith($academic + $boundary,[StringComparison]::OrdinalIgnoreCase) -or
        ($academic + $boundary).StartsWith($chosen + $boundary,[StringComparison]::OrdinalIgnoreCase)) {
        throw '请选择学术服务项目之外的 JobsIMKits 组件目录。'
    }
    $manifest = Join-Path $root 'jobsim-kits.json'
    $widget = Join-Path $root 'Web/JobsIMHostChat.js'
    foreach ($path in @($manifest,$widget,(Join-Path $root 'Web/DirectChat.js'),(Join-Path $root 'Web/ChatRoom.js'),
        (Join-Path $root 'Flutter/JobsIMHostChat/pubspec.yaml'),(Join-Path $root 'Flutter/JobsIMHostChat/lib/jobsim_direct_chat.dart'),
        (Join-Path $root 'Flutter/JobsIMHostChat/lib/jobsim_chat_room.dart'))) {
        Assert-PlainPath $path
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -eq 0) {
            throw "JobsIMKits 组件缺失：$path"
        }
    }
    $content = [IO.File]::ReadAllText($manifest) | ConvertFrom-Json -ErrorAction Stop
    $hash = (Get-FileHash -LiteralPath $widget -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($content.schema -cne 'jobsim-kits-v1' -or $content.webSHA256 -cne $hash) {
        throw 'JobsIMKits 组件版本或 Web 校验值不匹配。'
    }
    return [pscustomobject]@{ path=$root; widget=$widget; hash=$hash }
}

function Select-JointJobsIMKits {
    while ($true) {
        $reply = Read-AcademicConfigChoice '请输入或拖入 JobsIMKits 文件夹或其快捷方式（Ctrl+C 取消）'
        if ($reply.Back) { Show-Intro; continue }
        $answer = $reply.Answer
        if ($null -eq $answer) { throw [OperationCanceledException]::new('已取消选择 JobsIMKits。') }
        if ([string]::IsNullOrWhiteSpace($answer)) {
            Write-Warning '请输入或拖入 JobsIMKits 文件夹或其快捷方式。'
            continue
        }
        try { $script:JointJobsIMKits = Resolve-JointJobsIMKits $answer }
        catch { Write-Warning ('目录未通过组件检查：' + $_.Exception.Message); continue }
        Write-Host ('已识别 JobsIMKits：' + $JointJobsIMKits.path)
        return
    }
}

function Resolve-JointJobsIMOrigin([string]$Text) {
    $value = $Text.Trim()
    $uri = $null
    if ($value -notmatch '^https://(?:[A-Za-z0-9][A-Za-z0-9.-]*|\[[0-9A-Fa-f:]+\])(?::[0-9]{1,5})?/?$' -or
        -not [Uri]::TryCreate($value,[UriKind]::Absolute,[ref]$uri) -or $uri.Port -lt 1 -or $uri.Port -gt 65535) {
        throw '请输入有效的 JobsIM HTTPS 根地址。'
    }
    return $value.TrimEnd('/')
}

# 令牌从标准输入送给 curl，仅返回状态码与内容类型，进程参数与日志均无令牌。
function Invoke-JointJobsIMProbe([string[]]$Arguments,[string]$Headers = '') {
    $curl = (Get-Command curl.exe -CommandType Application -ErrorAction Stop).Source
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $curl
    $start.Arguments = (@($Arguments | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' ')
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if ($Headers) { $process.StandardInput.Write($Headers) }
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(12000)) { $process.Kill(); throw 'JobsIM HTTPS 预检超时。' }
        if ($process.ExitCode -ne 0) { throw 'JobsIM HTTPS 预检请求失败。' }
        return $output.GetAwaiter().GetResult()
    } finally {
        if (-not $process.HasExited) { $process.Kill() }
        $process.Dispose()
    }
}

function Assert-JointJobsIMHost([string]$Origin,[string]$Bearer,[string]$CaFile = '') {
    if (-not $Bearer -or $Bearer.Length -lt 32 -or $Bearer.Length -gt 4096 -or $Bearer -match '[\s\p{C}]') { throw 'JobsIM 接入令牌格式无效。' }
    $arguments = @('--disable','--proto','=https','--silent','--fail','--max-time','8','--output','NUL')
    if ($CaFile) { $arguments += @('--noproxy','*','--cacert',$CaFile) }
    $status = Invoke-JointJobsIMProbe ($arguments + @('--header','@-','--data-binary','{"action":"health"}','--write-out','%{http_code}',"$Origin/api/host-chat")) ("Authorization: Bearer $Bearer`nContent-Type: application/json`n")
    if ($status -cne '204') { throw 'JobsIM 的宿主健康接口未返回预期状态。' }
}

function Confirm-OnlineJobsIM {
    $config = Join-Path $ServerRoot '.runtime/config.env'
    Assert-PlainPath $config
    $configured = @{}
    if (Test-Path -LiteralPath $config -PathType Leaf) {
        foreach ($line in [IO.File]::ReadAllLines($config)) {
            if ($line -cmatch '^(JOBS_IM_BASE_URL|JOBS_IM_HOST_CHAT_TOKEN)=(.*)$') { $configured[$Matches[1]] = $Matches[2] }
        }
    }
    $configuredUrl = if ($env:JOBS_IM_BASE_URL) { $env:JOBS_IM_BASE_URL } else { $configured['JOBS_IM_BASE_URL'] }
    $configuredToken = if ($env:JOBS_IM_HOST_CHAT_TOKEN) { $env:JOBS_IM_HOST_CHAT_TOKEN } else { $configured['JOBS_IM_HOST_CHAT_TOKEN'] }
    while ($true) {
        $url = $configuredUrl
        if (-not $url) {
            $reply = Read-AcademicConfigChoice '请输入线上 JobsIM HTTPS 根地址（空回车取消）'
            if ($reply.Back) { return 'back' }
            $url = $reply.Answer
        }
        if ([string]::IsNullOrWhiteSpace($url)) { throw [OperationCanceledException]::new('已取消线上接入。') }
        $origin = Resolve-JointJobsIMOrigin $url
        $token = $configuredToken
        if (-not $token) {
            $reply = Read-AcademicConfigChoice '请输入 JobsIM 接入令牌（隐藏输入，空回车取消）' -Secret
            if ($reply.Back) {
                if (-not $configuredUrl) { continue }
                return 'back'
            }
            $secret = $reply.Answer
            if (-not $secret -or -not $secret.Length) {
                if ($secret) { $secret.Dispose() }
                throw [OperationCanceledException]::new('已取消线上接入。')
            }
            $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
            try { $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) }
            finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer); $secret.Dispose() }
        }
        Assert-JointJobsIMHost $origin $token
        $script:JointOnlineConnection = [pscustomobject]@{ origin=$origin; token=$token }
        Write-DeploymentSuccess "独立 JobsIM 线上接入预检通过：$origin"
        return 'accepted'
    }
}

# 首次启动可在无 fzf 时直接编号选择，取消发生在获取工具和占用原点之前。
function Select-JointOption([string]$Title,[string[]]$Choices,[switch]$AllowBack) {
    $fzf = if ($env:FZF_BIN) { $env:FZF_BIN } else { (Get-Command fzf.exe -CommandType Application -ErrorAction SilentlyContinue).Source }
    if ($fzf -and (Test-LocalTool 'fzf' $fzf)) { return (Select-DeploymentOption $fzf $Title $Choices -AllowBack:$AllowBack) }
    Write-Host $Title
    for ($i=0; $i -lt $Choices.Count; $i++) { Write-Host ('{0}. {1}' -f ($i+1),($Choices[$i] -split "`t",2)[1]) }
    $prompt = '回车选择第一项；输入编号选择；输入 q 取消'
    if ($AllowBack) {
        $reply = Read-AcademicConfigChoice $prompt
        if ($reply.Back) { return 'back' }
        $answer = $reply.Answer
    } else { $answer = Read-JobsEnterChoiceHost $prompt }
    if ($null -eq $answer -or $answer -eq 'q') { throw [OperationCanceledException]::new('已取消选择；未改写配置或启动后端。') }
    if ($answer -eq '') { return ($Choices[0] -split "`t",2)[0] }
    $index = 0
    if (-not [int]::TryParse($answer,[ref]$index) -or $index -lt 1 -or $index -gt $Choices.Count) { throw '选择无效，未启动业务。' }
    return ($Choices[$index-1] -split "`t",2)[0]
}

function Test-JointDebugMode { return ($DeployMode -in @('integration-lan','integration-tunnel')) }

# 从所选组件的父目录或学术项目旁定位同版 JobsIM 源码。
function Resolve-JointJobsIMLauncher($Kits) {
    $academicRoot = Split-Path -Parent (Split-Path -Parent $CodeRoot)
    $roots = @((Split-Path -Parent $Kits.path), (Join-Path (Split-Path -Parent $academicRoot) 'JobsIM'))
    foreach ($root in $roots | Select-Object -Unique) {
        $launcher = Join-Path $root '部署/Windows/【Windows】部署.ps1/【Windows】部署.ps1'
        $module = Join-Path $root '代码/项目代码/后端/Go/go.mod'
        $widget = Join-Path $root 'JobsIMKits/Web/JobsIMHostChat.js'
        try {
            foreach ($file in @($launcher,$module,$widget)) {
                Assert-PlainPath $file
                if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw 'JobsIM 源码文件缺失。' }
            }
            if ((Get-FileHash -LiteralPath $widget -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $Kits.hash) { return $launcher }
        } catch { continue }
    }
    throw '找不到与所选 JobsIMKits 同版的 JobsIM 源码。请选择 JobsIM 工程内的组件包，或将同版 JobsIM 工程放在学术服务平台旁。'
}

# 以有界子进程确认 PowerShell 能运行且支持 JobsIM 部署入口。
function Test-JointJobsIMEngine([string]$Candidate) {
    $process = $null
    try {
        Assert-PlainPath $Candidate
        if (-not (Test-Path -LiteralPath $Candidate -PathType Leaf)) { return $false }
        $start = New-Object Diagnostics.ProcessStartInfo
        $start.FileName = $Candidate
        $start.Arguments = '--version'
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($start)
        $versionText = $process.StandardOutput.ReadToEndAsync()
        $null = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(5000) -or $process.ExitCode -ne 0 -or -not $versionText.Wait(1000)) { return $false }
        $version = [regex]::Match($versionText.Result.Trim(),'\APowerShell (\d+\.\d+\.\d+(?:\.\d+)?)\z')
        return ($version.Success -and [version]$version.Groups[1].Value -ge [version]'7.4.0')
    } catch { return $false }
    finally {
        if ($process) {
            if (-not $process.HasExited) { $process.Kill() }
            $process.Dispose()
        }
    }
}

# 沿用 JobsIM 原生快捷入口的 PowerShell 查找顺序，跳过失效或旧版候选。
function Resolve-JointJobsIMEngine {
    $candidates = @()
    foreach ($directory in @($env:ProgramW6432,$env:ProgramFiles)) {
        if ($directory) { $candidates += Join-Path $directory 'PowerShell/7/pwsh.exe' }
    }
    $candidates += @(Get-Command pwsh.exe -All -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object Source)
    foreach ($candidate in $candidates | Select-Object -Unique) {
        if (Test-JointJobsIMEngine $candidate) { return $candidate }
    }
    throw '自动启动 JobsIM 需要 PowerShell 7.4 或以上版本。'
}

function Select-JointDeploymentMode([string]$Page = 'mode') {
    while ($true) {
        switch ($Page) {
            mode {
                $script:JointOnlineConnection = $null
                $script:JointDebugReady = $null
                $script:JointJobsIMLauncher = ''
                $choice = Select-JointOption '部署方式' @("debug`t调试模式","online`t线上模式") -AllowBack
                if ($choice -eq 'back') { return 'back' }
                if ($choice -eq 'online') { $Page = 'online'; continue }
                if ($choice -ne 'debug') { throw '无法识别部署模式。' }
                $Page = 'scope'
            }
            online {
                if ((Confirm-OnlineJobsIM) -eq 'back') { $Page = 'mode'; continue }
                $script:DeployMode = 'online'
                return 'online'
            }
            scope {
                $port = 8180
                if ($env:ACADEMIC_DEBUG_PORT -and ($env:ACADEMIC_DEBUG_PORT -notmatch '^\d{1,5}$' -or -not [int]::TryParse($env:ACADEMIC_DEBUG_PORT,[ref]$port) -or $port -lt 1 -or $port -gt 65535)) {
                    throw 'ACADEMIC_DEBUG_PORT 须为 1 至 65535。'
                }
                $script:JointDebugPort = $port
                $choice = Select-JointOption '本地调试访问方式' @("integration-lan`t局域网 IP（同网真机，默认）","integration-tunnel`t局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）") -AllowBack
                if ($choice -eq 'back') { $Page = 'mode'; continue }
                $script:DeployMode = $choice
                if (-not (Test-JointDebugMode)) { throw '无法识别本地调试访问方式。' }
                $Page = 'lan'
            }
            lan {
                if ((Confirm-LanAccess '') -eq 'back') { $Page = 'scope'; continue }
                $Page = if ($DeployMode -ceq 'integration-tunnel') { 'tunnel' } else { 'ready' }
            }
            tunnel {
                $reply = Read-AcademicConfigChoice '临时链接可从公网访问，仅使用本轮隔离数据。回车确认公开，其它输入取消'
                if ($reply.Back) { $Page = 'lan'; continue }
                if ($null -eq $reply.Answer -or $reply.Answer -ne '') { throw [OperationCanceledException]::new('已取消临时公网发布。') }
                $Page = 'ready'
            }
            ready {
                if ($env:ACADEMIC_JOBSIM_READY_FILE) {
                    $readyPath = $env:ACADEMIC_JOBSIM_READY_FILE.Trim().Trim('"',"'")
                    $null = Read-JointJobsIMReady $readyPath
                    $script:JointDebugReady = $readyPath
                } else {
                    $script:JointJobsIMLauncher = Resolve-JointJobsIMLauncher $JointJobsIMKits
                    $script:JointJobsIMEngine = Resolve-JointJobsIMEngine
                }
                return 'ready'
            }
        }
    }
}

function New-JointDebugPassword([int]$ByteCount = 12) {
    $bytes = New-Object byte[] $ByteCount
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes); return [BitConverter]::ToString($bytes).Replace('-','').ToLowerInvariant() }
    finally { $rng.Dispose() }
}

function Initialize-JointDebugRuntime {
    $root = Join-Path ([IO.Path]::GetTempPath()) ('academic-jobsim-' + [guid]::NewGuid().ToString('N'))
    Assert-PlainPath $root
    $null = New-Item -ItemType Directory -Path $root
    Protect-Origin $root
    $env:DATA_DIR = Join-Path $root 'academic'
    $null = New-Item -ItemType Directory -Path $env:DATA_DIR
    $env:ADMIN_PASSWORD = New-JointDebugPassword
    $env:DEMO_CUSTOMER_PASSWORD = New-JointDebugPassword
    Select-StaticRoots
    Initialize-ServerBuildEnvironment
    Write-Host "调试数据｜Academic $env:DATA_DIR"
}

# 会话 Job 在启动子进程之前生效。宿主异常离开时由 Windows 回收已登记子树。
function Initialize-JointProcessJob {
    if ('AcademicDeploymentJob' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
public static class AcademicDeploymentJob {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct StartupInfo {
        public int cb; public string reserved,desktop,title; public int x,y,xSize,ySize,xChars,yChars,fill,flags;
        public short show,reservedSize; public IntPtr reservedPointer,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct ProcessInfo { public IntPtr process,thread; public uint pid,tid; }
    [StructLayout(LayoutKind.Sequential)]
    struct SecurityAttributes { public int length; public IntPtr descriptor; public int inherit; }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern IntPtr CreateFileW(string path,uint access,uint share,ref SecurityAttributes security,uint mode,uint attributes,IntPtr template);
    [StructLayout(LayoutKind.Sequential)]
    struct BasicLimit {
        public long processTime,jobTime; public uint flags; public UIntPtr minWorking,maxWorking;
        public uint activeProcessLimit; public UIntPtr affinity; public uint priority,scheduling;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct IoCounters { public ulong readOps,writeOps,otherOps,readBytes,writeBytes,otherBytes; }
    [StructLayout(LayoutKind.Sequential)]
    struct ExtendedLimit { public BasicLimit basic; public IoCounters io; public UIntPtr processMemory,jobMemory,peakProcess,peakJob; }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern IntPtr CreateJobObjectW(IntPtr security,string name);
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool SetInformationJobObject(IntPtr job,int kind,ref ExtendedLimit limits,uint length);
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool CreateProcessW(string image,StringBuilder command,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr environment,string directory,ref StartupInfo startup,out ProcessInfo process);
    [DllImport("kernel32.dll",SetLastError=true)] static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process,uint code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    static IntPtr handle;
    static void Open() {
        if(handle!=IntPtr.Zero) return;
        IntPtr job=CreateJobObjectW(IntPtr.Zero,null);
        if(job==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
        var limits=new ExtendedLimit(); limits.basic.flags=0x2000;
        if(!SetInformationJobObject(job,9,ref limits,(uint)Marshal.SizeOf(limits))) {
            int error=Marshal.GetLastWin32Error(); CloseHandle(job); throw new Win32Exception(error);
        }
        handle=job;
    }
    static IntPtr OpenStandardHandle(string path,uint access,uint mode) {
        var security=new SecurityAttributes(); security.length=Marshal.SizeOf(security); security.inherit=1;
        IntPtr file=CreateFileW(path,access,3,ref security,mode,128,IntPtr.Zero);
        if(file==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
        return file;
    }
    public static Process Start(string image,string command,string directory,string logPrefix=null) {
        Open();
        var startup=new StartupInfo(); startup.cb=Marshal.SizeOf(startup);
        const uint CreateSuspended=4, NewProcessGroup=512, UseStdHandles=256;
        bool redirect=!String.IsNullOrEmpty(logPrefix);
        try {
            if(redirect) {
                startup.input=OpenStandardHandle("NUL",0x80000000,3);
                startup.output=OpenStandardHandle(logPrefix+".stdout.log",0x40000000,2);
                startup.error=OpenStandardHandle(logPrefix+".stderr.log",0x40000000,2);
                startup.flags=(int)UseStdHandles;
            }
            ProcessInfo created;
            if(!CreateProcessW(image,new StringBuilder(command),IntPtr.Zero,IntPtr.Zero,redirect,
                CreateSuspended|NewProcessGroup,IntPtr.Zero,directory,ref startup,out created))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                if(!AssignProcessToJobObject(handle,created.process) || ResumeThread(created.thread)==UInt32.MaxValue) {
                    int error=Marshal.GetLastWin32Error(); TerminateProcess(created.process,2); throw new Win32Exception(error);
                }
                return Process.GetProcessById((int)created.pid);
            } finally { CloseHandle(created.thread); CloseHandle(created.process); }
        } finally {
            if(startup.input!=IntPtr.Zero) CloseHandle(startup.input);
            if(startup.output!=IntPtr.Zero) CloseHandle(startup.output);
            if(startup.error!=IntPtr.Zero) CloseHandle(startup.error);
        }
    }
    public static void Close() {
        if(handle==IntPtr.Zero) return;
        var job=handle; handle=IntPtr.Zero; CloseHandle(job);
    }
}
'@
}

function Assert-JointJobsIMPrivateFile([string]$Path) {
    Assert-PrivateOriginFile $Path 'JobsIM 私有回执'
}

function Read-JointJobsIMReady([string]$Ready) {
    if (-not [IO.Path]::IsPathRooted($Ready) -or (Split-Path -Leaf $Ready) -cne 'host-chat-ready.json') {
        throw '请指定独立 JobsIM 的 host-chat-ready.json 完整路径。'
    }
    $state = Split-Path -Parent $Ready
    Assert-JointJobsIMPrivateFile $ready
    if ((Get-Item -LiteralPath $ready).Length -gt 16384) { throw 'JobsIM 回执大小异常。' }
    try { $receipt = [IO.File]::ReadAllText($ready) | ConvertFrom-Json -ErrorAction Stop }
    catch { throw 'JobsIM 回执不是有效 JSON。' }
    $origin = Resolve-JointJobsIMOrigin ([string]$receipt.url)
    $ca = Join-Path $State 'TLS/ca.crt'
    $deploymentId = [guid]::Empty
    if ($origin -cnotmatch '^https://127\.0\.0\.1:[1-9][0-9]{0,4}$' -or [string]$receipt.caFile -ine $ca -or
        -not [guid]::TryParseExact([string]$receipt.deploymentId,'D',[ref]$deploymentId) -or $deploymentId -eq [guid]::Empty) {
        throw 'JobsIM 回执的回环地址、证书归属或部署身份无效。'
    }
    Assert-PlainPath $ca
    if (-not (Test-Path -LiteralPath $ca -PathType Leaf)) { throw '未找到本轮 JobsIM 证书。' }
    Assert-JointJobsIMHost $origin ([string]$receipt.bearer) $ca
    try {
        $live = Invoke-JointJobsIMProbe @('--disable','--proto','=https','--noproxy','*','--cacert',$ca,'--silent','--fail','--max-time','8','--max-filesize','16384',"$origin/api/bootstrap") | ConvertFrom-Json -ErrorAction Stop
    } catch { throw '无法通过本轮 JobsIM CA 核验实时部署身份。' }
    if ([string]$live.deploymentId -cne [string]$receipt.deploymentId) { throw 'JobsIM 就绪回执与实时部署身份不一致。' }
    return [pscustomobject]@{ origin=$origin; ca=$ca; token=[string]$receipt.bearer }
}

# JobsIM uses its own tool configuration and generated credentials.
function Start-JointJobsIMProcess([string]$Action,[string]$LogPrefix) {
    $arguments = @('-NoLogo','-NoProfile','-NonInteractive','-File',$JointJobsIMLauncher,$Action,'-State',$JointJobsIMState,'-Yes')
    if ($Action -eq 'stop') { $arguments += '-NoBackup' }
    $toolOverrides = @('JOBS_IM_GO','JOBS_IM_NODE','JOBS_IM_NATS_BIN','JOBS_IM_OPENSSL','JOBS_IM_PG_BIN')
    $academicVariables = @('APP_ENV','LISTEN_ADDR','DATA_DIR','DATABASE_URL','ACADEMIC_DEPLOYMENT_STORAGE','ACADEMIC_DEBUG_DATABASE_URL','ACADEMIC_DEBUG_POSTGRES_ROOT',
        'ACADEMIC_JOBSIM_READY_FILE','ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','ADMIN_STATIC_DIR','CLIENT_STATIC_DIR',
        'PAYMENT_MODE','SHOP_PAYMENT_QR','PUBLIC_BASE_URL','CORS_ORIGINS','DEMO_MODE','LOCAL_DEBUG_PASSWORDS',
        'LAN_DEBUG_HTTPS','LOCAL_TLS_CERT','LOCAL_TLS_KEY','GOMODCACHE','GOCACHE','GOPROXY','GOTOOLCHAIN','CGO_ENABLED','GOWORK',
        'PGPASSWORD','PGPASSFILE','PGHOST','PGPORT','PGUSER','PGDATABASE','PGSERVICE','PGSERVICEFILE','NGROK_AUTHTOKEN')
    $saved = @{}
    try {
        foreach ($key in [Environment]::GetEnvironmentVariables('Process').Keys) {
            if (($key -like 'JOBS_IM_*' -and $key -notin $toolOverrides) -or $key -in $academicVariables -or $key -like 'SMTP_*' -or $key -like 'TUNNEL_*') {
                $saved[$key] = [Environment]::GetEnvironmentVariable($key,'Process')
                [Environment]::SetEnvironmentVariable($key,$null,'Process')
            }
        }
        return (Start-OwnedProcess $JointJobsIMEngine $arguments $LogPrefix -Role 'jobsim')
    } finally {
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key,$saved[$key],'Process') }
    }
}

# 只接受当前启动的 JobsIM 控制进程发布的归属回执。
function Assert-JointJobsIMChildIdentity {
    $file = Join-Path $JointJobsIMState 'host-process.json'
    Assert-JointJobsIMPrivateFile $file
    if ((Get-Item -LiteralPath $file).Length -gt 4096) { throw 'JobsIM 调试进程回执大小异常。' }
    $record = [IO.File]::ReadAllText($file) | ConvertFrom-Json -ErrorAction Stop
    $OwnJobsIM.Refresh()
    if ($OwnJobsIM.HasExited -or $record.active -ne $true -or [string]$record.pid -cne [string]$OwnJobsIM.Id -or
        [string]$record.started -cne $OwnJobsIM.StartTime.ToUniversalTime().Ticks.ToString()) {
        throw 'JobsIM 调试进程与本轮启动身份不一致。'
    }
}

# 由本轮部署建立私有实例，等 JobsIM 发布回执后再接入。
function Start-JointJobsIMDebug {
    if ((Resolve-JointJobsIMLauncher $JointJobsIMKits) -ine $JointJobsIMLauncher) { throw 'JobsIM 源码入口在确认后变化，请重新运行部署。' }
    $root = Split-Path -Parent $env:DATA_DIR
    $script:JointJobsIMState = Join-Path $root 'jobsim'
    Assert-PlainPath $JointJobsIMState
    if (Test-Path -LiteralPath $JointJobsIMState) { throw 'JobsIM 调试目录已存在，保留原目录。' }
    $prefix = Join-Path $root 'jobsim-host'
    Write-Host "正在启动本轮私有 JobsIM，完成后自动接入。日志 $prefix.stderr.log"
    $script:OwnJobsIM = Start-JointJobsIMProcess 'host-run' $prefix
    $ready = Join-Path $JointJobsIMState 'host-chat-ready.json'
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $line = New-DeploymentStatusLine '正在等待 JobsIM 就绪' $timer
    try {
        while ($timer.Elapsed.TotalSeconds -lt 900) {
            if (Test-AcademicSessionStop) { throw [OperationCanceledException]::new('已取消等待 JobsIM 调试服务。') }
            $OwnJobsIM.Refresh()
            if ($OwnJobsIM.HasExited) { throw "JobsIM 调试进程退出（退出码 $($OwnJobsIM.ExitCode)），请查看 $prefix.stderr.log" }
            if (Test-Path -LiteralPath $ready -PathType Leaf) {
                Assert-JointJobsIMChildIdentity
                $script:JointDebugReady = $ready
                return
            }
            Start-Sleep -Milliseconds 500
        }
        throw "等待 JobsIM 调试服务就绪超时，请查看 $prefix.stderr.log"
    } finally { if ($line) { $line.Dispose() } }
}

function Connect-JointJobsIM {
    if (-not $JointDebugReady) { Start-JointJobsIMDebug }
    $connection = Read-JointJobsIMReady $JointDebugReady
    $env:JOBS_IM_BASE_URL = $connection.origin
    $env:JOBS_IM_HOST_CHAT_TOKEN = $connection.token
    $env:JOBS_IM_CA_FILE = $connection.ca
    if ($DeployMode -ceq 'integration-tunnel') { Write-DeploymentSuccess '已连接独立 JobsIM 调试实例。' }
    else { Write-DeploymentSuccess ('连接独立 JobsIM 调试实例｜' + $connection.origin) }
}

function Register-AcademicSession {
    $directory = Get-OriginLocation $ServerRoot
    $path = Join-Path $directory 'running-session.json'
    Assert-PlainPath $path
    if (Test-Path -LiteralPath $path) { throw '有未封存的运行会话记录，保留现场。' }
    $origin = Read-Origin $ServerRoot
    $ticket = [guid]::NewGuid().ToString('N')
    $record = [pscustomobject]@{
        root=$ServerRoot; originId=$origin.id; ticket=$ticket; pid=$PID
        started=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
    }
    $temporary = Join-Path $directory ('session-' + $ticket + '.tmp')
    [IO.File]::WriteAllText($temporary,($record | ConvertTo-Json -Compress),(New-Object Text.UTF8Encoding($false)))
    [IO.File]::Move($temporary,$path)
    $script:SessionRecordPath = $path
    $script:SessionStopPath = Join-Path $directory ('stop-' + $ticket)
}

function Test-AcademicSessionStop {
    if (-not $SessionStopPath) { return $false }
    Assert-PlainPath $SessionStopPath
    return (Test-Path -LiteralPath $SessionStopPath -PathType Leaf)
}

function Clear-AcademicSession {
    if (-not $SessionRecordPath) { return }
    Assert-PlainPath $SessionRecordPath
    $record = [IO.File]::ReadAllText($SessionRecordPath) | ConvertFrom-Json -ErrorAction Stop
    if ($record.root -cne $ServerRoot -or $record.pid -ne $PID -or (Split-Path -Leaf $SessionStopPath) -cne ('stop-' + $record.ticket)) {
        throw '运行会话记录变化，保留以供核查。'
    }
    if (Test-AcademicSessionStop) { [IO.File]::Delete($SessionStopPath) }
    [IO.File]::Delete($SessionRecordPath)
}

# 已部署的项目只复用现有选择器，确认新模式前保留正在运行的会话。
function Find-ExistingDeploymentFzf {
    $architecture = Get-ToolArchitecture
    $installed = Get-Command fzf -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $candidates = @($env:FZF_BIN)
    if ($installed) { $candidates += $installed.Source }
    $candidates += Join-Path $ServerRoot ".tools/deploy-fzf-windows-$architecture/fzf.exe"
    foreach ($candidate in $candidates) {
        if (-not $candidate) { continue }
        Assert-PlainPath $candidate
        if (Test-LocalTool 'fzf' $candidate) { return $candidate }
    }
    $pointer = Join-Path (Get-OriginLocation $ServerRoot) 'dependency-cache-root.txt'
    Assert-PlainPath $pointer
    if (Test-Path -LiteralPath $pointer -PathType Leaf) {
        $cache = Get-DependencyCacheRoot $ServerRoot
        if ([IO.File]::ReadAllText($pointer).Trim() -cne $cache) { throw '依赖缓存所属项目路径改变，旧会话保留。' }
        $cacheOrigin = Read-Origin $cache
        if ($cacheOrigin -and $cacheOrigin.status -in @('deployed','deploying')) {
            $knownHashes = @{}
            foreach ($row in @($cacheOrigin.after)) { $knownHashes[$row.path] = $row.hash }
            $cacheTools = Join-Path $cache ".tools/fzf/windows-$architecture"
            Assert-PlainPath $cacheTools
            $versions = Get-ChildItem -LiteralPath $cacheTools -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                Sort-Object { [version]$_.Name } -Descending
            foreach ($version in $versions) {
                $candidate = Join-Path $version.FullName 'fzf.exe'
                Assert-PlainPath $candidate
                if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
                $relative = ".tools/fzf/windows-$architecture/$($version.Name)/fzf.exe"
                if ($knownHashes.ContainsKey($relative)) {
                    if ((Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -cne $knownHashes[$relative]) { continue }
                } elseif ($cacheOrigin.status -cne 'deploying') { continue }
                if (Test-LocalTool 'fzf' $candidate) { return $candidate }
            }
        }
    }
    throw '已有部署但未找到可用 fzf。请恢复原工具或通过 FZF_BIN 指定，旧会话保留。'
}

function Select-DeploymentMode([string]$Fzf) {
    if (-not $Fzf) { $Fzf = Ensure-LocalTool 'fzf' }
    $page = 'mode'
    while ($true) {
        switch ($page) {
            mode {
                $selected = Select-DeploymentOption $fzf '部署方式' @("local`t本地部署", "server`t服务器部署（仅运行后端）")
                switch -CaseSensitive ($selected) {
                    'server' { $script:DeployMode = 'server'; $page = 'done' }
                    'local' { $page = 'scope' }
                    default { throw '无法识别部署方式，未启动业务。' }
                }
            }
            scope {
                $scope = Select-DeploymentOption $fzf '本地访问范围' @("quick`tCloudflare Tunnel（临时公网）","private`t仅本机／模拟器","lan`t同一 Wi-Fi 真机调试（局域网）") -AllowBack
                switch -CaseSensitive ($scope) {
                    'back' { $page = 'mode' }
                    'private' { $script:DeployMode = 'private'; $page = 'done' }
                    'lan' { $page = 'lan' }
                    'quick' {
                        Write-Host '本轮公网 Demo 使用独立合成数据，登录页可复制演示账号，支付为模拟成功。'
                        Write-Host '本次将创建可公网访问的临时 HTTPS 入口。浏览器可直接访问，Demo 只使用本轮临时账号与合成数据。' -ForegroundColor Yellow
                        Write-Host '不改系统代理、防火墙、电源、自启。Ctrl+C撤回本次入口，保留数据；网址重建会变化。'
                        $answer = Read-JobsEnterChoiceHost '确认发布本次临时入口，直接回车继续；其它输入取消'
                        if ($null -eq $answer -or $answer.Length -ne 0) { throw [OperationCanceledException]::new('已取消公网发布。') }
                        $script:DeployMode = 'local'
                        $page = 'done'
                    }
                    default { throw '无法识别本地访问范围，未启动业务。' }
                }
            }
            lan {
                if ((Confirm-LanAccess $fzf) -eq 'back') { $page = 'scope'; continue }
                $script:DeployMode = 'lan'
                $page = 'done'
            }
            done { Write-Host "部署模式 | $DeployMode"; return }
        }
    }
}

# 计划与检查仅读取路径和平台，不创建日志或联网。
function Show-Plan {
    if ($Standalone) {
        Write-Host '单项目：选择本地或服务器部署，再确认本机、局域网或临时公网穿透；本机默认回环 HTTPS。'
        Write-Host '服务器默认回环 HTTPS，正式公网使用 HTTPS 反向代理。临时公网穿透须另行确认并验证源站。'
    } else {
        Write-Host '联合部署：选择 JobsIMKits 组件和模式。调试默认使用局域网 IP，可在确认后另加临时 HTTPS 域名。线上先核验独立 JobsIM 服务。'
        Write-Host '选择完成前不接管旧会话、不取得原点，也不执行数据库归零。原单项目模式通过 -Standalone 进入。'
    }
    Write-Host '静态锁仅用于 Bootstrap。所需 Go／fzf 以及确需穿透时的 cloudflared 使用官方稳定版本和项目外专属缓存。'
    Write-Host '业务依赖只报告可用更新，继续按工程原锁构建。此计划未联网、下载、编译、写配置或发布。'
}
# 控制台只写样式，Host输出正文，让Transcript仅记录纯文本。
function Write-TerminalLifetimeNotice {
    Write-DeploymentUrls '关闭此运行终端，服务将结束' -Style '1;31'
}
# 服务器公开入口使用 HTTPS，源站限定为同机回环。
function Prepare-ServerAccess {
    $port = 0
    if ($env:LISTEN_ADDR -cnotmatch '^(127\.0\.0\.1|localhost|\[::1\]):([0-9]{1,5})$' -or
        -not [int]::TryParse($Matches[2],[ref]$port) -or $port -lt 1 -or $port -gt 65535) {
        throw '服务器监听须为有效的回环地址（127.0.0.1、localhost 或 [::1]）；公网访问请配置 HTTPS 反向代理。'
    }
    $script:LocalUrl = "https://$env:LISTEN_ADDR"
    if (-not $env:PUBLIC_BASE_URL) { return }
    $origin = $null
    if ($env:PUBLIC_BASE_URL -cnotmatch '^https://' -or $env:PUBLIC_BASE_URL -match '[\s\p{Cc}?#@\\]' -or
        -not [uri]::TryCreate($env:PUBLIC_BASE_URL,[UriKind]::Absolute,[ref]$origin) -or -not $origin.Host -or $origin.Port -lt 1) {
        throw 'PUBLIC_BASE_URL 须为无账户、查询参数或片段的 HTTPS 地址。'
    }
}
# 两模式显式设置Demo开关；本地模拟支付，只覆盖本次进程环境，不覆盖已有文件。
function Prepare-SelectedMode {
    $env:DEMO_MODE = '0'
    Remove-Item Env:LAN_DEBUG_HTTP,Env:LAN_DEBUG_HTTPS,Env:LOCAL_TLS_CERT,Env:LOCAL_TLS_KEY,Env:LOCAL_DEBUG_PASSWORDS -ErrorAction SilentlyContinue
    if (Test-JointDebugMode) {
        foreach ($name in @('JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','JOBS_IM_CA_FILE','SHOP_PAYMENT_QR','DATABASE_URL','PUBLIC_BASE_URL')) {
            [Environment]::SetEnvironmentVariable($name,$null,'Process')
        }
        if ($env:ACADEMIC_DEBUG_SMTP -ne '1') {
            foreach ($name in @('SMTP_HOST','SMTP_PORT','SMTP_USERNAME','SMTP_PASSWORD','SMTP_FROM','SMTP_TLS_MODE')) {
                [Environment]::SetEnvironmentVariable($name,$null,'Process')
            }
        }
        Set-IsolatedAcademicPostgres
        $env:APP_ENV = 'debug'; $env:PAYMENT_MODE = 'manual'; $env:CORS_ORIGINS = ''
        if (@(Get-PrivateLanAddresses) -cnotcontains $LanAddress) { throw '所选私网地址在确认后变化，请重新运行。' }
        $env:LISTEN_ADDR = "${LanAddress}:$LanPort"; $env:LAN_DEBUG_HTTPS = '1'
        $script:LocalUrl = "https://$env:LISTEN_ADDR"
        if ($DeployMode -ceq 'integration-tunnel') { Prepare-TunnelDependency }
        return
    }
    if ($DeployMode -ceq 'online') {
        Remove-Item Env:JOBS_IM_CA_FILE -ErrorAction SilentlyContinue
        $env:APP_ENV = 'production'; $env:PAYMENT_MODE = 'manual'
        $env:JOBS_IM_BASE_URL = $JointOnlineConnection.origin
        $env:JOBS_IM_HOST_CHAT_TOKEN = $JointOnlineConnection.token
        $script:JointOnlineConnection = $null
        Prepare-ServerAccess
        return
    }
    if ($DeployMode -ceq 'server') {
        Prepare-ServerAccess
        return
    }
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
    if ($DeployMode -eq 'private') { return }
    foreach ($name in @('DATABASE_URL','SHOP_PAYMENT_QR','SMTP_HOST','SMTP_PORT','SMTP_USERNAME','SMTP_PASSWORD','SMTP_FROM','SMTP_TLS_MODE','JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','JOBS_IM_CA_FILE')) {
        [Environment]::SetEnvironmentVariable($name,$null,'Process')
    }
    Set-IsolatedAcademicPostgres
    $env:DATA_DIR = Join-Path $ServerRoot ('.runtime/tunnel-demo-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $env:DATA_DIR | Out-Null
    $env:DEMO_CUSTOMER_PASSWORD = New-JointDebugPassword 18
    Prepare-TunnelDependency
}
# Windows CreateProcess参数引用，兼容中文、空格、反斜杠及双引号。
function ConvertTo-NativeArgument([string]$Value) {
    return '"' + [regex]::Replace([regex]::Replace($Value,'(\\*)"','$1$1\"'),'(\\+)$','$1$1') + '"'
}
# 为各模式签发 HTTPS 源站证书，公开根证书保留在原点清单管理的运行目录。
function Initialize-DebugTls {
    if ($DeployMode -notin @('private','lan','local','integration-lan','integration-tunnel','server','online')) { return }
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
    if ($DeployMode -eq 'lan' -or (Test-JointDebugMode)) { $arguments += @('-lan-ip',$LanAddress) }
    if ($DeployMode -in @('server','online')) { $arguments += '-deployment-origin-tls' }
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
function Start-OwnedProcess([string]$File,[string[]]$Arguments,[string]$Prefix,[string]$Role = 'service') {
    $quoted = @($Arguments | ForEach-Object { ConvertTo-NativeArgument $_ })
    $parameters = @{ FilePath=$File; WorkingDirectory=$ServerRoot; NoNewWindow=$true; PassThru=$true; RedirectStandardOutput="$Prefix.stdout.log"; RedirectStandardError="$Prefix.stderr.log" }
    if ($quoted.Count) { $parameters.ArgumentList = $quoted -join ' ' }
    if ($DeployMode -in @('private','local','lan','integration-lan','integration-tunnel','online')) {
        Initialize-JointProcessJob
        $command = (ConvertTo-NativeArgument $File)
        if ($quoted.Count) { $command += ' ' + ($quoted -join ' ') }
        $process = [AcademicDeploymentJob]::Start($File,$command,$ServerRoot,$Prefix)
    } else { $process = Start-Process @parameters }
    try {
        Add-OriginProcess $ServerRoot $process $Role
    } catch {
        if (-not $process.HasExited) { Stop-Process -InputObject $process -ErrorAction SilentlyContinue }
        $process.Dispose()
        throw
    }
    return $process
}
# 先停止本轮学术服务，再按 JobsIM 配对入口请求停止，Job 负责异常退出收尾。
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
    $stopper = $null
    try {
        if ($OwnJobsIM -and -not $OwnJobsIM.HasExited -and (Test-Path -LiteralPath (Join-Path $JointJobsIMState 'host-process.json') -PathType Leaf)) {
            Assert-JointJobsIMChildIdentity
            $root = Split-Path -Parent $JointJobsIMState
            $stopper = Start-JointJobsIMProcess 'stop' (Join-Path $root 'jobsim-stop')
            if (-not $stopper.WaitForExit(20000) -or $stopper.ExitCode -ne 0) {
                Write-Warning "JobsIM 配对停止未确认，回收本轮进程。日志 $(Join-Path $root 'jobsim-stop.stderr.log')"
            }
        }
    } catch { Write-Warning 'JobsIM 配对停止无法确认，回收本轮进程。' }
    finally {
        if ('AcademicDeploymentJob' -as [type]) { [AcademicDeploymentJob]::Close() }
        if ($stopper) { $stopper.Dispose() }
        if ($OwnJobsIM) { $OwnJobsIM.Dispose() }
        $script:OwnJobsIM = $null
    }
}
# 非HTTP服务占用也拒绝；绝不发布已在运行的服务。
function Test-LocalPort {
    $client = New-Object Net.Sockets.TcpClient
    try {
        $address = [uri]$LocalUrl
        $pending = $client.BeginConnect($address.DnsSafeHost,$address.Port,$null,$null)
        if (-not $pending.AsyncWaitHandle.WaitOne(1000)) { return $false }
        $client.EndConnect($pending)
        return $true
    } catch { return $false }
    finally { $client.Close() }
}
function Test-LocalHttps([string]$Path,[int]$TimeoutMs,[string]$BaseUrl = $LocalUrl) {
    try {
        $curl = (Get-Command curl.exe -CommandType Application -ErrorAction Stop).Source
        $ca = Join-Path $DebugCaDirectory 'root-ca.pem'
        $seconds = [string][Math]::Ceiling($TimeoutMs / 1000)
        $code = & $curl --disable --noproxy '*' --fail --silent --connect-timeout 1 --max-time $seconds --cacert $ca --output NUL --write-out '%{http_code}' "$BaseUrl$Path" 2>$null
        return $LASTEXITCODE -eq 0 -and $code -eq '200'
    } catch { return $false }
}
# 预填只交给本次调试后端。单项目同网调试不把持久密码带入任一登录表单。
function Start-AcademicBackend([string]$Prefix) {
    $original = $env:ADMIN_PASSWORD
    $originalCustomer = $env:DEMO_CUSTOMER_PASSWORD
    try {
        if ($DeployMode -eq 'lan') {
            do { $script:LanAdminPassword = New-JointDebugPassword 16 }
            while ($script:LanAdminPassword -in @($original,$originalCustomer))
            do { $script:LanCustomerPassword = New-JointDebugPassword 16 }
            while ($script:LanCustomerPassword -in @($original,$originalCustomer,$script:LanAdminPassword))
            $env:ADMIN_PASSWORD = $script:LanAdminPassword
            $env:DEMO_CUSTOMER_PASSWORD = $script:LanCustomerPassword
        }
        if ($DeployMode -in @('integration-lan','integration-tunnel','private','local','lan')) {
            $env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL = '1'
        }
        return Start-OwnedProcess (Join-Path $ServerRoot '.runtime/bin/server.exe') @() $Prefix
    } finally {
        [Environment]::SetEnvironmentVariable('ADMIN_PASSWORD',$original,'Process')
        [Environment]::SetEnvironmentVariable('DEMO_CUSTOMER_PASSWORD',$originalCustomer,'Process')
        [Environment]::SetEnvironmentVariable('ACADEMIC_DEPLOYMENT_ADMIN_PREFILL',$null,'Process')
    }
}
# 验证本轮后端及监听，才显示访问地址或启动可选穿透。
function Start-HealthyLocalServer([switch]$Tunnel) {
    if (Test-LocalPort) { throw '本地端口已被占用；未复用、停止或公开该服务。' }
    $serverPrefix = "$LogFile.server"
    $script:OwnServer = Start-AcademicBackend $serverPrefix
    $healthy = $false
    $line = New-DeploymentStatusLine '等待后端 HTTPS 就绪' ([Diagnostics.Stopwatch]::StartNew())
    try {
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
    } finally { if ($line) { $line.Dispose() } }
    if (-not $healthy) { throw "后端健康检查超时；见 $serverPrefix.stderr.log" }
    Remove-Item -LiteralPath $env:LOCAL_TLS_KEY -Force
    Write-DeploymentSuccess "后端健康 | 本次 PID $($OwnServer.Id)"
    if (-not $Tunnel) { Show-LocalDebugTrust }
}
function Show-LocalDebugTrust {
    $publicCa = Join-Path $DebugTlsDirectory 'root-ca.cer'
    Write-Host ('直接访问本地 HTTPS 时，请信任本部署专用根证书｜' + $publicCa)
    Write-Host ('根证书 SHA-256｜' + (Get-FileHash -LiteralPath $publicCa -Algorithm SHA256).Hash)
}
# 浏览器优先使用回环证书。手机扫码和 Flutter 真机仍使用同网 IP。
function Get-VerifiedLoopbackUrl {
    $certificate = Join-Path $DebugTlsDirectory 'loopback.pem'
    Assert-PlainPath $certificate
    if (-not (Test-Path -LiteralPath $certificate -PathType Leaf)) {
        Write-Warning '本机回环证书不可用，已跳过电脑浏览器菜单。'
        return
    }
    $loopback = 'https://127.0.0.1:' + ([uri]$LocalUrl).Port
    foreach ($route in Get-TunnelBrowserRoutes) {
        if (-not (Test-LocalHttps $route 4000 $loopback)) {
            Write-Warning "本机 HTTPS $route 未通过本轮 CA 校验，已跳过电脑浏览器菜单。"
            return
        }
    }
    if ($OwnServer.HasExited) { throw '本轮后端已停止，未公布浏览器入口。' }
    return $loopback
}
function Start-LocalDebug([switch]$ExistingServer) {
    if (-not $ExistingServer) { Start-HealthyLocalServer }
    if (Test-AcademicSessionStop) { return }
    $browserUrl = $LocalUrl
    if ($DeployMode -eq 'lan' -or (Test-JointDebugMode)) {
        if (-not (Test-LocalHttps '/client/' 4000)) { throw '用户端页面无法访问，未公布手机调试地址。' }
        $browserUrl = Get-VerifiedLoopbackUrl
        Write-Host '同一 Wi-Fi 真机调试｜手机扫码前，请在同网手机上核对并信任本轮调试 CA。'
        Show-DeploymentAccess $LocalUrl '知序｜同一 Wi-Fi 真机调试' -LanBrowser -LoopbackUrl $browserUrl
        Write-AccessUrl 'Flutter 真机｜API_BASE_URL（复制下方整行）' "$LocalUrl/api/v1"
    } else {
        Show-DeploymentAccess $LocalUrl
        Write-AccessUrl '仅本机／模拟器｜API_BASE_URL（复制下方整行）' "$LocalUrl/api/v1"
    }
    if ($browserUrl) { Show-DeploymentBrowserChoice $browserUrl (Join-Path $DebugTlsDirectory 'root-ca.cer') }
    while (-not $OwnServer.WaitForExit(1000)) {
        if (Test-AcademicSessionStop) { return }
        if ($OwnJobsIM -and $OwnJobsIM.HasExited) { throw '本轮 JobsIM 调试进程提前退出。' }
    }
    if ($OwnServer.ExitCode -ne 0) { throw "服务退出码 $($OwnServer.ExitCode)" }
}
function Get-TunnelBrowserRoutes {
    $paths = @('/healthz','/client/')
    if ($env:ADMIN_STATIC_DIR -and (Test-Path -LiteralPath (Join-Path $env:ADMIN_STATIC_DIR 'index.html') -PathType Leaf)) { $paths += '/admin/' }
    return $paths
}
# 控制台逐秒刷新，Transcript 只记录每轮起止和最后的探测结果。
function Update-TunnelCountdown([hashtable]$Round) {
    if (-not $Round -or $Round.Final) { return }
    $remaining = [Math]::Max(0, $Round.Limit - [int][Math]::Floor($Round.Clock.Elapsed.TotalSeconds))
    if ($remaining -eq $Round.Remaining) { return }
    $Round.Remaining = $remaining
}
# 等待 curl 时仍然刷新倒计时。只清除探测子进程的 CA 覆盖，不改变父进程信任配置。
function Test-TunnelBrowserRoutes([string]$BaseUrl,[hashtable]$Round) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = (Get-Command curl.exe -CommandType Application -ErrorAction Stop).Source
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    foreach ($key in @('CURL_CA_BUNDLE','SSL_CERT_FILE','SSL_CERT_DIR')) { $start.EnvironmentVariables.Remove($key) }
    foreach ($path in Get-TunnelBrowserRoutes) {
        $url = ConvertTo-NativeArgument "$BaseUrl$path"
        $start.Arguments = "--disable --proto =https --fail --silent --connect-timeout 2 --max-time 3 --output NUL --write-out %{http_code} $url"
        $request = $null
        try {
            $request = [Diagnostics.Process]::Start($start)
            while (-not $request.WaitForExit(200)) {
                Update-TunnelCountdown $Round
                if (($Round -and -not $Round.Final -and $Round.Remaining -le 0) -or
                    $OwnTunnel.HasExited -or $OwnServer.HasExited -or ($OwnJobsIM -and $OwnJobsIM.HasExited) -or
                    (Test-AcademicSessionStop)) { return $false }
            }
            if ($Round -and -not $Round.Final -and $Round.Clock.Elapsed.TotalSeconds -ge $Round.Limit) { return $false }
            $code = $request.StandardOutput.ReadToEnd().Trim()
            if ($request.ExitCode -ne 0 -or $code -cne '200') {
                if ($Round) { $Round.Failure = "$path 返回 HTTP $code（curl $($request.ExitCode)）" }
                return $false
            }
        } catch [System.Management.Automation.PipelineStoppedException] { throw }
        catch {
            if ($Round) { $Round.Failure = "$path 无法完成 HTTPS 校验" }
            return $false
        } finally {
            if ($request) {
                if (-not $request.HasExited) { $request.Kill(); $null = $request.WaitForExit(1000) }
                $request.Dispose()
            }
        }
    }
    return $true
}
function Get-TunnelCandidate([string]$Prefix) {
    $logs = (Get-Content -LiteralPath "$Prefix.stdout.log","$Prefix.stderr.log" -Raw -ErrorAction SilentlyContinue) -join "`n"
    $addresses = [regex]::Matches($logs,'https://[a-zA-Z0-9-]+\.trycloudflare\.com(?=[/\s]|$)')
    if ($addresses.Count) { return $addresses[$addresses.Count - 1].Value }
}
function Test-TunnelHostRunning {
    if (Test-AcademicSessionStop) { return $false }
    if ($OwnJobsIM -and $OwnJobsIM.HasExited) { throw '本轮 JobsIM 调试进程提前退出。' }
    if (-not $OwnServer.HasExited) { return $true }
    if ($OwnServer.ExitCode -ne 0) { throw "服务退出码 $($OwnServer.ExitCode)" }
    return $false
}
# 每轮结束后重新读取本进程日志，给刚分配的域名一次完整复检机会。
function Wait-TunnelReady([string]$Prefix,[int]$Limit) {
    Write-Host "Cloudflare Tunnel｜等待临时域名和公网 HTTPS，倒计时 $Limit 秒。"
    $round = @{ Clock=[Diagnostics.Stopwatch]::StartNew(); Limit=$Limit; Remaining=-1; Final=$false
        Failure='尚未收到临时域名' }
    $line = New-DeploymentStatusLine 'Cloudflare Tunnel' $round.Clock $Limit
    try {
        while ((Test-TunnelHostRunning) -and -not $OwnTunnel.HasExited) {
            Update-TunnelCountdown $round
            if ($round.Remaining -eq 0) {
                $round.Final = $true
                if ($line) { $line.Dispose(); $line = $null }
                Write-Host '倒计时结束，重试当前 Tunnel 的域名与 HTTPS 校验。'
            }
            $latest = Get-TunnelCandidate $Prefix
            if ($latest -and (Test-TunnelBrowserRoutes $latest $round)) {
                if ($round.Final -or $round.Clock.Elapsed.TotalSeconds -lt $Limit) { return $latest }
            }
            if ($round.Final) {
                Write-Warning "Tunnel 公网 HTTPS 健康检查超时。最后一次检查显示 $($round.Failure)。"
                return
            }
            Update-TunnelCountdown $round
            if ($round.Remaining -gt 0) {
                $next = 1000 - $round.Clock.Elapsed.Milliseconds
                $null = $OwnTunnel.WaitForExit($next)
            }
        }
    } finally {
        if ($line) { $line.Dispose() }
    }
}
function Test-TunnelRecoveryConsole {
    return [Environment]::UserInteractive -and $Host.Name -ceq 'ConsoleHost' -and $FzfExe -and
        -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and -not [Console]::IsErrorRedirected -and
        $env:TERM -ine 'dumb' -and $env:IS_SOURCETREE_RUNTIME -ne '1'
}
# 回退必须由用户在本轮菜单明确选择。退出、异常和无交互统一取消本轮。
function Select-TunnelRecovery {
    if (-not (Test-TunnelRecoveryConsole)) { throw [OperationCanceledException]::new('无法交互确认穿透处理方式，已取消本轮部署。') }
    $fallback = if (Test-JointDebugMode) { '退回局域网部署' } else { '退回本机部署' }
    $retry = "retry`t重新 Tunnel 穿透（申请新域名）"
    do {
        $live = $OwnTunnel -and -not $OwnTunnel.HasExited
        if ($live) { Write-Host '当前隧道仍在运行，外部可能已可访问。重建或回退会停止当前隧道。' }
        $options = if ($live) { @("wait`t继续等待当前 Tunnel",$retry,"fallback`t$fallback") }
                   else { @($retry,"fallback`t$fallback") }
        try { $action = Read-DeploymentBrowserChoice $options $fallback }
        catch [OperationCanceledException] { throw }
        catch [System.Management.Automation.PipelineStoppedException] { throw }
        catch { throw [OperationCanceledException]::new('穿透菜单不可用，已取消本轮部署。') }
    } while ($live -and $OwnTunnel.HasExited -and $action -in @('exited','wait'))
    if ($action -is [string] -and ($action -cin @('retry','fallback') -or ($live -and $action -ceq 'wait'))) { return $action }
    throw [OperationCanceledException]::new('未选择退回，已取消本轮部署。')
}
function Stop-QuickConnector {
    if (-not $OwnTunnel) { return }
    if (-not $OwnTunnel.HasExited) { Stop-Process -InputObject $OwnTunnel -ErrorAction Stop }
    if (-not $OwnTunnel.WaitForExit(5000)) { throw '无法安全回收本次 Tunnel。' }
    $OwnTunnel.Dispose()
    $script:OwnTunnel = $null
}
function Start-QuickConnector([string]$Config,[string]$Prefix) {
    $tunnelEnvironment = @{}
    foreach ($item in Get-ChildItem Env:TUNNEL_*) { $tunnelEnvironment[$item.Name] = $item.Value }
    try {
        foreach ($key in $tunnelEnvironment.Keys) { Remove-Item -LiteralPath "Env:$key" -ErrorAction Stop }
        $script:OwnTunnel = Start-OwnedProcess $CloudflaredExe @('tunnel','--config',$Config,'--no-autoupdate','--protocol','http2',
            '--url',$LocalUrl,'--origin-ca-pool',(Join-Path $DebugCaDirectory 'root-ca.pem'),'--origin-server-name','localhost') $Prefix
    } catch [System.Management.Automation.PipelineStoppedException] { throw }
    catch [OperationCanceledException] { throw }
    catch { Write-Warning '未能启动或登记本轮 Tunnel。' }
    finally { foreach ($key in $tunnelEnvironment.Keys) { [Environment]::SetEnvironmentVariable($key,$tunnelEnvironment[$key],'Process') } }
}
function Show-TunnelAccess([string]$Url) {
    Write-DeploymentSuccess 'Tunnel 体检通过｜公网地址可直接访问，无需导入本机 CA。'
    Show-DeploymentAccess $url '知序｜公网临时访问入口'
    Show-DeploymentBrowserChoice $url
}
# 经确认与源站 HTTPS 体检通过后，建立本轮 Tunnel。
function Start-LocalTunnel {
    $deadline = 60
    if ($env:TUNNEL_START_TIMEOUT) {
        if (-not [int]::TryParse($env:TUNNEL_START_TIMEOUT,[ref]$deadline) -or $deadline -lt 1 -or $deadline -gt 300) { throw 'TUNNEL_START_TIMEOUT须为1至300秒。' }
    }
    Start-HealthyLocalServer -Tunnel
    if (Test-AcademicSessionStop) { return }
    $quickConfig = Join-Path $ServerRoot ('.runtime/logs/quick-config-' + [guid]::NewGuid().ToString('N') + '.yml')
    $quickStream = [IO.File]::Open($quickConfig,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $emptyMap = [Text.Encoding]::UTF8.GetBytes("{}`n"); $quickStream.Write($emptyMap,0,$emptyMap.Length) } finally { $quickStream.Dispose() }
    $attempt = 0
    while (Test-TunnelHostRunning) {
        if (-not $OwnTunnel -and $CloudflaredExe) {
            $attempt++
            $tunnelPrefix = if ($attempt -eq 1) { "$LogFile.tunnel" } else { "$LogFile.tunnel-$attempt" }
            Write-Host "Tunnel 体检｜HTTPS 源站已健康，正在验证公网证书、健康接口及页面；日志 $tunnelPrefix.stderr.log"
            Start-QuickConnector $quickConfig $tunnelPrefix
        }
        if ($OwnTunnel) {
            $url = Wait-TunnelReady $tunnelPrefix $deadline
            if (-not (Test-TunnelHostRunning)) { return }
            if ($url -and -not $OwnTunnel.HasExited) {
                Show-TunnelAccess $url
                while ((Test-TunnelHostRunning) -and -not $OwnTunnel.WaitForExit(1000)) {
                    $latest = Get-TunnelCandidate $tunnelPrefix
                    if ($latest -and $latest -cne $url -and (Test-TunnelBrowserRoutes $latest) -and
                        (Test-TunnelHostRunning) -and -not $OwnTunnel.HasExited) {
                        $url = $latest
                        Show-TunnelAccess $url
                    }
                }
                Expire-AccessQr
            }
            if ($OwnTunnel.HasExited) { Write-Warning '本轮 Tunnel 进程已退出，原临时入口不可用。' }
        }
        if (-not (Test-TunnelHostRunning)) { return }
        $action = Select-TunnelRecovery
        if (-not (Test-TunnelHostRunning)) { return }
        if ($action -ceq 'wait') { continue }
        Stop-QuickConnector
        if ($action -ceq 'retry') {
            if (-not $CloudflaredExe) { Prepare-TunnelDependency }
            continue
        }
        if ($action -cne 'fallback') { throw [OperationCanceledException]::new('穿透选择无效，已取消本轮部署。') }
        Write-Host '已按选择退出穿透，保留本轮 HTTPS 源站。'
        Show-LocalDebugTrust
        Start-LocalDebug -ExistingServer
        return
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
# 仅保留出口地区，不输出公网 IP。沿用当前进程已有代理。
function Get-JobsPublicRegion([string]$Curl) {
    if ($env:JOBS_DOWNLOAD_REGION) {
        $requested = $env:JOBS_DOWNLOAD_REGION.ToUpperInvariant()
        if ($requested -in @('CN','OVERSEAS')) { return $requested }
        return 'unknown'
    }
    if (!$Curl) { return 'unknown' }
    try {
        $lines = @(& $Curl -q -sf --proto '=https' --connect-timeout 2 --max-time 3 --max-filesize 4096 'https://www.cloudflare.com/cdn-cgi/trace' 2>$null | Where-Object { $_ -clike 'loc=*' })
        if ($LASTEXITCODE -eq 0 -and $lines.Count -eq 1 -and $lines[0] -cmatch '^loc=([A-Z]{2})$' -and $Matches[1] -cne 'XX') { return $Matches[1] }
    } catch [Management.Automation.PipelineStoppedException] { throw }
      catch [OperationCanceledException] { throw }
      catch {}
    return 'unknown'
}

# 仅明确大陆可自动使用大陆镜像。镜像持续低速时按实际传输速率选路。
function Get-JobsPublicOrder([string]$Region, [string]$Official, [string]$Mirror, [long]$DirectRate, [long]$MirrorRate) {
    if ($Region -cne 'CN' -or $MirrorRate -le 0) { return $Official }
    if ($MirrorRate -ge 131072 -or $MirrorRate -gt $DirectRate) { return $Mirror, $Official }
    return $Official, $Mirror
}

# 上轮下载失败后，不能把旧出口选出的大陆地址带到新网络。
function Test-JobsMainlandRetry {
    if (![Environment]::SystemDirectory) { return $false }
    $curl = Join-Path ([Environment]::SystemDirectory) 'curl.exe'
    return [IO.File]::Exists($curl) -and (Get-JobsPublicRegion $curl) -ceq 'CN'
}

# 只认可目标文件开头 64 KiB 的 HTTPS 206 响应。拒绝登录页、HTML 拦截、忽略 Range 的大文件。
function Measure-JobsArchiveRate([string]$Curl, [string]$Url) {
    $file = [IO.Path]::GetTempFileName()
    try {
        $stats = & $Curl -q -sfL --proto '=https' --proto-redir '=https' --connect-timeout 2 --max-time 4 --range 0-65535 --max-filesize 65536 --output $file --write-out '%{http_code} %{speed_download}' $Url 2>$null
        if ($LASTEXITCODE -ne 0 -or $stats -notmatch '^206 ([0-9]+)(?:\.[0-9]+)?$') { return 0 }
        $rate = [long]$Matches[1]
        $body = [IO.File]::ReadAllBytes($file)
        if ($body.Length -ne 65536) { return 0 }
        if ($Url.EndsWith('.exe')) {
            if ($body[0] -ne 77 -or $body[1] -ne 90) { return 0 }
        } elseif ([BitConverter]::ToUInt32($body,0) -ne 0x04034b50) { return 0 }
        return $rate
    } catch [Management.Automation.PipelineStoppedException] { throw }
      catch [OperationCanceledException] { throw }
      catch { return 0 }
    finally { [IO.File]::Delete($file) }
}

# 只重排已锁定版本和摘要的公开归档。私有地址、非标准参数和其他发布站保持原样。
function Get-JobsArchiveRoutes([string]$Url, [string]$Sha256) {
    if ($Sha256 -notmatch '^[A-Fa-f0-9]{64}$') { return $Url }
    if ($Url -cmatch '^https://go\.dev/dl/(go[0-9]+\.[0-9]+\.[0-9]+\.windows-(?:amd64|arm64)\.zip)$') {
        $other = 'https://mirrors.aliyun.com/golang/' + $Matches[1]
    } elseif ($Url -cmatch '^https://nodejs\.org/dist/(v[0-9]+\.[0-9]+\.[0-9]+/(?:win-(?:x64|arm64)/node\.exe|node-v[0-9]+\.[0-9]+\.[0-9]+-win-(?:x64|arm64)\.zip))$') {
        $other = 'https://cdn.npmmirror.com/binaries/node/' + $Matches[1]
    } else { return $Url }
    if (![Environment]::SystemDirectory) { return $Url }
    $curl = Join-Path ([Environment]::SystemDirectory) 'curl.exe'
    if (![IO.File]::Exists($curl)) { return $Url }
    $region = Get-JobsPublicRegion $curl
    $directRate = Measure-JobsArchiveRate $curl $Url
    if ($region -cne 'CN') { return $Url }
    $mirrorRate = Measure-JobsArchiveRate $curl $other
    if (!$mirrorRate) { return $Url }
    return Get-JobsPublicOrder $region $Url $other $directRate $mirrorRate
}

# 只测固定公共模块。Go 自己按竖线顺序回退，继续使用原项目 go.sum 和校验数据库。
function Get-JobsDefaultGoProxy {
    $official = 'https://proxy.golang.org'
    $mirror = 'https://goproxy.cn'
    $fallback = "$official|direct"
    if (![Environment]::SystemDirectory) { return $fallback }
    $curl = Join-Path ([Environment]::SystemDirectory) 'curl.exe'
    if (![IO.File]::Exists($curl)) { return $fallback }
    $region = Get-JobsPublicRegion $curl
    $sample = '/golang.org/x/text/@v/v0.20.0.zip'
    $directRate = Measure-JobsArchiveRate $curl ($official+$sample)
    if ($region -cne 'CN') { return $fallback }
    $mirrorRate = Measure-JobsArchiveRate $curl ($mirror+$sample)
    $order = @(Get-JobsPublicOrder $region $official $mirror $directRate $mirrorRate)
    return ($order -join '|') + '|direct'
}

function Receive-Dependency([string]$Uri,[string]$Destination,[switch]$Tunnel,[string]$Sha256 = '') {
    $original = $Uri
    $routes = @(Get-JobsArchiveRoutes $original $Sha256)
    $attempt = 0
    $timeout = if ($Tunnel) { 45 } else { 1200 }
    $delay = 1
    while ($true) {
        if ($attempt -gt 0 -and $routes.Count -gt 1 -and !(Test-JobsMainlandRetry)) { $routes = @($original) }
        $Uri = $routes[$attempt % $routes.Count]
        $canFallback = $attempt + 1 -lt $routes.Count
        if ($routes.Count -gt 1) { Write-DeploymentUrls ('归档下载｜' + $Uri) }
        $pending = $null
        $download = [PowerShell]::Create()
        try {
            Write-Host '依赖下载｜正在传输，按 Ctrl+C 可取消。'
            $null = $download.AddScript({
                param($DownloadUri,$DownloadDestination,$DownloadTimeout)
                $ProgressPreference = 'SilentlyContinue'
                try {
                    Invoke-WebRequest -Uri $DownloadUri -OutFile $DownloadDestination -UseBasicParsing -TimeoutSec $DownloadTimeout -ErrorAction Stop
                    [pscustomobject]@{ success=$true; status=0; failure='' }
                } catch {
                    if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { throw }
                    $code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
                    [pscustomobject]@{ success=$false; status=$code; failure=$_.Exception.GetType().Name }
                }
            }).AddArgument($Uri).AddArgument($Destination).AddArgument($timeout)
            $started = [Diagnostics.Stopwatch]::StartNew()
            $transferStart = [DateTime]::UtcNow
            $window = [Diagnostics.Stopwatch]::StartNew()
            $previous = 0L
            $pending = $download.BeginInvoke()
            $line = New-DeploymentStatusLine '依赖下载' $started
            try {
                while (-not $pending.IsCompleted) {
                    Start-Sleep -Milliseconds 200
                    if ($canFallback -and $window.Elapsed.TotalSeconds -ge 20) {
                        $file = Get-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
                        if (!$file -or $file.LastWriteTimeUtc -lt $transferStart -or ($file.Length - $previous) / $window.Elapsed.TotalSeconds -lt 131072) {
                            throw [TimeoutException]::new('当前归档线路持续低速，停止后换源。')
                        }
                        $previous = $file.Length
                        $window.Restart()
                    }
                    if ($line) {
                        $file = Get-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
                        if ($file -and $file.LastWriteTimeUtc -ge $transferStart) { $line.Detail = "（已写入 $($file.Length) 字节）" }
                    }
                }
            } finally { if ($line) { $line.Dispose() } }
            $result = $download.EndInvoke($pending)
            if ($result.Count -ne 1 -or $download.HadErrors) { throw '依赖下载执行状态不可核验。' }
            if ($result[0].success) {
                Write-Host ('依赖下载｜传输结束，用时 {0}s，正在核对完整性。' -f [int][Math]::Floor($started.Elapsed.TotalSeconds))
                return
            }
            $status = [int]$result[0].status
            if ($status -ne 0 -and $status -ne 429 -and $status -lt 500 -and !($canFallback -and $status -in @(403,404))) {
                throw "依赖下载失败（HTTP $status）。"
            }
        } catch [TimeoutException] {
            if (!$canFallback) { throw }
            $status = 408
        } finally {
            try { if ($pending -and -not $pending.IsCompleted) { $download.Stop() } }
            finally { $download.Dispose() }
        }
        $attempt++
        if ($Tunnel -and $delay -ge 2) { throw 'Cloudflare 工具下载暂不可用。' }
        Write-Host "依赖下载暂未完成（HTTP $status），$delay 秒后重试；Ctrl+C取消。"
        $line = New-DeploymentStatusLine '重试下载' ([Diagnostics.Stopwatch]::StartNew()) $delay
        try { Start-Sleep -Seconds $delay }
        finally { if ($line) { $line.Dispose() } }
        $delay = [Math]::Min(20,$delay+1)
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
        if ($Name -eq 'cloudflared' -and $delay -ge 2) { throw 'Cloudflare 官方版本查询暂不可达。' }
        Write-Host "官方 $Name 元数据暂不可达，$delay 秒后重试；Ctrl+C取消。"
        $line = New-DeploymentStatusLine "重试查询 $Name 版本" ([Diagnostics.Stopwatch]::StartNew()) $delay
        try { Start-Sleep -Seconds $delay }
        finally { if ($line) { $line.Dispose() } }
        $delay=[Math]::Min(20,$delay+1)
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
    Write-DeploymentSuccess "采用版本 | $Name $version（满足官方最新稳定基线 $Latest）"
    return $true
}
# 新版本在暂存目录校验通过后发布，不覆盖旧版本或显式工具。
function Ensure-LatestDependency([string]$Name) {
    $record = Resolve-LatestDependency $Name
    $override = switch ($Name) { 'go' { $env:GO_BIN } 'fzf' { $env:FZF_BIN } 'cloudflared' { $env:CLOUDFLARED_BIN } }
    if ($override) {
        if (Test-LatestDependency $Name $override $record.version) { return $override }
        if ($Name -ne 'cloudflared') { throw "显式 $Name 路径不健康或过旧；请更新显式配置，原文件保留。" }
    }
    if ($record.kind -eq 'unsupported' -and $Name -ne 'cloudflared') { throw "官方 $Name 没有本机架构资产，可提供明确的已验证原生路径。" }
    $found = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found -and (Test-LatestDependency $Name $found.Source $record.version)) { return $found.Source }
    if ($record.kind -eq 'unsupported') { throw "官方 $Name 没有本机架构资产。" }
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
    Write-DeploymentUrls "来源 | $Name $($record.version) | $($record.url) -> $target | 校验后切换"
    Receive-Dependency $record.url $archive -Tunnel:($Name -eq 'cloudflared') -Sha256 $record.sha256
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
# Tunnel 更新失败时复检原有工具，缺少连接器由恢复菜单决定后续操作。
function Prepare-TunnelDependency {
    try {
        $script:CloudflaredExe = Ensure-LatestDependency 'cloudflared'
        return
    } catch {
        if ($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [OperationCanceledException]) { throw }
        Write-Warning "Tunnel 更新未完成：$($_.Exception.Message)"
    }
    $script:CloudflaredExe = ''
    $installed = Get-Command cloudflared.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $cache = Join-Path $DependencyCacheRoot ('.tools/cloudflared/windows-' + (Get-ToolArchitecture))
    Assert-PlainPath $cache
    $cached = Get-ChildItem -LiteralPath $cache -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
        Sort-Object { [version]$_.Name } -Descending
    $candidates = @($env:CLOUDFLARED_BIN)
    if ($installed) { $candidates += $installed.Source }
    $candidates += @($cached | ForEach-Object { Join-Path $_.FullName 'cloudflared.exe' })
    foreach ($candidate in $candidates) {
        if (Test-LocalTool 'cloudflared' $candidate) {
            $script:CloudflaredExe = $candidate
            Write-Warning "复用已通过能力体检的版本｜$((& $candidate --version) -join ' ')"
            return
        }
    }
    Write-Warning 'Tunnel 工具准备失败。源站就绪后可选择重新穿透或明确退回。'
}
# 先检查通用依赖；Tunnel 工具在确认公网发布后检查。
function Prepare-LatestDependencies {
    Prepare-DependencyResolver
    $script:GoExe = Ensure-LatestDependency 'go'
    $script:FzfExe = Ensure-LatestDependency 'fzf'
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
        $line = New-DeploymentStatusLine "编译阶段｜$Stage" $clock
        try { while (-not $process.WaitForExit(250)) { } }
        finally { if ($line) { $line.Dispose() } }
        $elapsed = [math]::Floor($clock.Elapsed.TotalSeconds)
        $code = $process.ExitCode
        if ($code -ne 0) {
            $failure = [InvalidOperationException]::new("编译阶段｜$Stage｜失败（退出码 $code），用时 ${elapsed}s；见 $logs.stderr.log")
            $failure.Data['NativeBuildExitCode'] = $code
            throw $failure
        }
        Write-DeploymentSuccess "编译阶段｜$Stage｜完成，用时 ${elapsed}s"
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
# 独立入口先取得停止授权，再在持锁期间显示数据确认菜单。
function Invoke-IndependentDatabaseReset {
    if ($Check -or $Plan -or $Standalone) { throw '-DatabaseReset 必须单独使用。' }
    if ($env:OS -ne 'Windows_NT') { throw 'Windows 数据库归零入口仅支持 Windows。' }
    if ([Console]::IsInputRedirected) { throw '请在交互式终端运行数据库数据归零。' }
    Assert-PlainPath $ServerRoot
    . (Join-Path $DeployRoot 'Windows/database-reset.ps1')
    Write-Host '知序服务｜数据库数据归零'
    Write-Host '按回车后检查并停止本项目的后端，再打开数据库归零菜单。'
    Write-Host '数据归零需要在菜单中另行确认。停止后端后，需重新部署才能再次启动。'
    $answer = Read-JobsEnterChoiceHost '按回车继续检查并停止后端，输入任意内容取消'
    if ($null -eq $answer -or $answer.Length -ne 0) { throw [OperationCanceledException]::new('已取消，后端未停止。') }
    return (Invoke-ConfirmedDatabaseReset $ServerRoot)
}

function Invoke-ConfirmedDatabaseReset([string]$Root) {
    Write-Host '正在检查本项目的后端运行状态。'
    Request-AcademicSessionHandoff $Root
    Stop-LegacyAcademicBackend $Root
    $lock = Enter-OriginLock $Root
    try {
        $receipt = Read-Origin $Root
        if ($receipt -and $receipt.status -notin @('deployed','complete')) {
            throw '存在未完成的部署或反部署事务，核对部署原点后再归零。'
        }
        Assert-OriginDataStopped $Root $receipt
        Write-Host '已完成本项目后端检查，正在准备打开数据库归零菜单。'
        return (Invoke-AcademicDatabaseReset)
    } finally { Exit-OriginLock $lock }
}

function Main {
    Show-Intro # 先说明影响并等待确认。
    Test-Source # 检查平台和完整源码。
    if ($Check -and $Plan) { throw 'Check和Plan不能同时使用。' }
    if ($Check) { Write-DeploymentSuccess '检查通过；未编译、安装或启动。'; return }
    if ($Plan) { Show-Plan; return }
    . (Join-Path $DeployRoot 'Windows/database-reset.ps1')
    $resetRequested = $false
    $page = 'mode'
    $existingStandalone = $Standalone -and (Test-Path -LiteralPath (Join-Path $ServerRoot '.deployment-state')) -and [bool](Read-Origin $ServerRoot)
    if (-not $Standalone) { Select-JointJobsIMKits }
    while ($true) {
        if (-not $Standalone) {
            $page = Select-JointDeploymentMode $page
            if ($page -eq 'back') { Select-JointJobsIMKits; $page = 'mode'; continue }
        } elseif ($existingStandalone) {
            Select-DeploymentMode (Find-ExistingDeploymentFzf)
        }
        if (Test-JointDebugMode) { break }
        $reply = Read-AcademicResetPreference -AllowBack
        if ($reply -eq 'back') {
            if ($Standalone) { Show-Intro }
            continue
        }
        $resetRequested = $reply
        if ($resetRequested) { Write-Host '已收到归零选择，正在进行部署预检。稍后打开数据库归零菜单。' }
        else { Write-Host '已跳过数据库归零，正在进行部署预检。' }
        break
    }
    Request-AcademicSessionHandoff $ServerRoot
    if ($resetRequested) { Stop-LegacyAcademicBackend $ServerRoot }
    $environmentKeys = @('APP_ENV','LISTEN_ADDR','ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD','DATABASE_URL','ACADEMIC_DEPLOYMENT_STORAGE','ACADEMIC_DEBUG_POSTGRES_ROOT','CORS_ORIGINS','GOPROXY','DATA_DIR','ADMIN_STATIC_DIR','CLIENT_STATIC_DIR','GOTELEMETRY','GOMODCACHE','GOCACHE','CGO_ENABLED','GOTOOLCHAIN','PUBLIC_BASE_URL','DEMO_MODE','PAYMENT_MODE','LAN_DEBUG_HTTP','LAN_DEBUG_HTTPS','LOCAL_TLS_CERT','LOCAL_TLS_KEY','LOCAL_DEBUG_PASSWORDS','JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','JOBS_IM_CA_FILE','JOBS_IM_WIDGET_FILE','JOBS_IM_WIDGET_SHA256','SHOP_PAYMENT_QR','SMTP_HOST','SMTP_PORT','SMTP_USERNAME','SMTP_PASSWORD','SMTP_FROM','SMTP_TLS_MODE')
    $savedEnvironment = @{}
    foreach ($key in $environmentKeys) { $savedEnvironment[$key] = [Environment]::GetEnvironmentVariable($key,'Process') }
    $script:OriginLock = Enter-OriginLock $ServerRoot
    $originStarted = $false
    try {
        Start-Origin $ServerRoot {
            if ($resetRequested) {
                Write-Host '正在准备打开数据库归零菜单。'
                $resetStatus = Invoke-AcademicDatabaseReset $ServerRoot
                if ($resetStatus -eq 130) { throw [OperationCanceledException]::new('已取消数据库归零，部署未继续。') }
                if ($resetStatus -ne 0) { throw "数据库归零失败（退出码 $resetStatus），部署未继续。" }
            }
        } -AllowOperatorConfig
        $originStarted = $true
        Initialize-Runtime # 确认后建立工具目录和日志。
        if ($Standalone -and -not $existingStandalone) { Select-DeploymentMode }
        Write-TerminalLifetimeNotice
        $parts = @('.runtime/bin')
        if (-not (Test-JointDebugMode)) { $parts += 'data' }
        foreach ($part in $parts) { New-Item -ItemType Directory -Force -Path (Join-Path $ServerRoot $part) | Out-Null }
        Ensure-Go # Bootstrap：只准备标准库查询器所需Go。
        Prepare-LatestDependencies # 官方最新稳定、摘要与健康校验后切换版本化缓存。
        if (Test-JointDebugMode) { Initialize-JointDebugRuntime } else { Configure-Server }
        Prepare-SelectedMode # 本地模式工具与公网发布确认。
        if ($JointJobsIMKits) {
            $currentKits = Resolve-JointJobsIMKits $JointJobsIMKits.path
            if ($currentKits.hash -cne $JointJobsIMKits.hash) { throw 'JobsIMKits 在选择后发生变化，请重新选择。' }
            $env:JOBS_IM_WIDGET_FILE = $currentKits.widget
            $env:JOBS_IM_WIDGET_SHA256 = $currentKits.hash
        }
        Show-BusinessDependencyUpdates # 只报告现有模块路径更新，独立回归后更新。
        Build-Server # 临时modfile、readonly构建，源锁不变。
        Initialize-DebugTls
        if ($DeployMode -in @('local','lan','integration-lan','integration-tunnel') -or ($DeployMode -in @('server','online') -and $env:PUBLIC_BASE_URL)) { Build-AccessQr }
        Register-AcademicSession
        if (Test-JointDebugMode) { Connect-JointJobsIM }
        switch ($DeployMode) {
            'local' { Start-LocalTunnel }
            'private' { Start-LocalDebug }
            'lan' { Start-LocalDebug }
            'server' { Start-Server }
            'online' { Start-Server }
            'integration-tunnel' { Start-LocalTunnel }
            'integration-lan' { Start-LocalDebug }
        }
    } finally {
        Stop-OwnedProcesses
        try { Clear-DebugTls } catch { Write-Warning '本轮证书临时目录未能清理。' }
        Expire-AccessQr
        try { Stop-Transcript | Out-Null } catch { Write-Host '日志记录尚未启动或已结束。' }
        try { if ($script:DependencyCacheStarted) { Complete-Origin $DependencyCacheRoot '' '部署收尾｜封存项目外依赖缓存' }; if ($originStarted) {
                $database = if ($DeployMode -eq 'local' -or (Test-JointDebugMode)) {
                    # 调试和临时演示按正式配置登记反部署的数据目标。
                    $existing = Read-Origin $ServerRoot
                    if ($existing.database -ceq 'postgresql-external') { 'external' }
                    elseif (Test-Path -LiteralPath (Join-Path $ServerRoot '.runtime/config.env') -PathType Leaf) {
                        if (@([IO.File]::ReadAllLines((Join-Path $ServerRoot '.runtime/config.env')) | Where-Object { $_ -cmatch '^DATABASE_URL=.+$' }).Count) { 'external' }
                    }
                } else { $env:DATABASE_URL }
                Complete-Origin $ServerRoot $database
            } }
        finally {
            foreach ($key in $environmentKeys) {
                if ($null -eq $savedEnvironment[$key]) { Remove-Item -LiteralPath "Env:$key" -ErrorAction SilentlyContinue }
                else { [Environment]::SetEnvironmentVariable($key,$savedEnvironment[$key],'Process') }
            }
            try { Clear-AcademicSession } finally { Exit-OriginLock $script:OriginLock }
        }
    }
}
# 在任何菜单或子进程启动前屏蔽继承的预填授权，退出时恢复调用者环境。
function Invoke-DeploymentSession {
    $saved = @{}
    try {
        foreach ($name in @('ACADEMIC_DEPLOYMENT_ADMIN_PREFILL','ACADEMIC_DEBUG_ADMIN_PREFILL_KEY')) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
            [Environment]::SetEnvironmentVariable($name,$null,'Process')
        }
        Main
    } finally {
        $script:LanAdminPassword = $null
        $script:LanCustomerPassword = $null
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name,$saved[$name],'Process') }
    }
}
try {
    if ($DatabaseReset) { exit (Invoke-IndependentDatabaseReset) }
    Invoke-DeploymentSession
} catch [OperationCanceledException] { Write-Host $_.Exception.Message; exit 130 } catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    if ($_.Exception.Data.Contains('NativeBuildExitCode')) { exit [int]$_.Exception.Data['NativeBuildExitCode'] }
    exit 1
}

# END JOBS_TERMINAL_STYLE_ORIGINAL_BODY
} finally {
    Stop-JobsTerminalStyle $__jobsTerminalStyleState
}

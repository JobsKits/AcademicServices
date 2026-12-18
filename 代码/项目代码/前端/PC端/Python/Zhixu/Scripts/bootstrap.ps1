# 知序Windows入口：仅准备项目私有运行环境、运行或本机打包；不改系统PATH。
param([ValidateSet('run','build')][string]$Mode='run')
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


$ErrorActionPreference='Stop'
$Project=Split-Path $PSScriptRoot -Parent
$Delivery=Split-Path $Project -Parent
function Confirm-Enter([string]$Text) {
    if ([Console]::IsInputRedirected) { throw '无交互输入，请双击平台入口。' }
    $Answer=Read-JobsEnterChoiceHost $Text
    if ($Answer -ne '') { throw '已取消当前流程。' }
}
function Show-Intro {
    $introStyle = @{}
    if (-not [Console]::IsOutputRedirected -and -not (Test-Path Env:NO_COLOR) -and $env:TERM -ne 'dumb' -and $env:PLAIN_OUTPUT -ne '1') {
        $introStyle.ForegroundColor = 'Green'
    }
    Write-Host @introStyle '知序桌面端 · Windows'
    Write-Host @introStyle "用途：$Mode；仅写本工程内的运行环境和构建文件，不改系统PATH。"
    if($Mode -eq 'build'){Write-Host @introStyle '生成EXE+ZIP，会清理本应用Dist旧包；成功后打开产物目录并启动本次软件。'}
    Write-Host @introStyle '缺少兼容 Python 时从 Astral 官方稳定发布解析 uv，校验 SHA256 后取得项目范围内的稳定 Python。'
    Write-Host @introStyle '来源：https://github.com/astral-sh/uv/releases/latest；Python依赖来自https://pypi.org/'
    Write-Host @introStyle '仅在中国大陆且取得官方 SHA-256 后尝试山东大学镜像，其他地区只用官方源。'
    Write-Host @introStyle '日志：Zhixu/.build/session.log；Ctrl+C取消。'
    if ([Console]::IsInputRedirected) { throw '请在交互终端运行。' }
    do {
        [Console]::Write('按回车继续，Ctrl+C 取消。')
        $answer = [Console]::ReadLine()
        if ($null -eq $answer) { throw '输入已结束。' }
    } until ($answer.Length -eq 0)
}
function Get-PythonRequirement {
    $manifest = Get-Content -LiteralPath (Join-Path $Project 'pyproject.toml') -Raw
    $constraints = [regex]::Matches($manifest, '(?m)^[ \t]*requires-python[ \t]*=[ \t]*"(>=[0-9]+\.[0-9]+,<[0-9]+\.[0-9]+)"[ \t]*\r?$')
    if ($constraints.Count -ne 1) { throw '无法读取唯一有效的 Python 兼容范围。' }
    return $constraints[0].Groups[1].Value
}
function Test-CompatiblePython([string]$Python,[string]$Requirement) {
    if (-not $Python -or -not (Test-Path -LiteralPath $Python -PathType Leaf)) { return $false }
    $min, $max = $Requirement.Replace('>=','').Replace('<','').Split(',')
    try {
        & $Python -c 'import sys; version = lambda x: tuple(map(int, x.split(''.''))); sys.exit(0 if version(sys.argv[1]) <= sys.version_info[:2] < version(sys.argv[2]) and sys.version_info.releaselevel == ''final'' else 1)' $min $max 2>$null | Out-Null
        return $LASTEXITCODE -eq 0
    } catch {
        return $false
    }
}
function Find-Python([string]$Requirement) {
    $aliasRoot = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Microsoft/WindowsApps' }
    $seen = @{}
    foreach ($candidate in @(Get-Command -Name python.exe, python3.exe -CommandType Application -All -ErrorAction SilentlyContinue)) {
        $pythonPath = $candidate.Source
        if ($seen.ContainsKey($pythonPath)) { continue }
        $seen[$pythonPath] = $true
        # 应用执行别名不代表本机已装 Python，跳过它以免触发商店。
        if ($aliasRoot -and [IO.Path]::GetDirectoryName($pythonPath) -ieq $aliasRoot) { continue }
        if (Test-CompatiblePython $pythonPath $Requirement) { return $pythonPath }
    }
    $managed = Join-Path $Project '.tools/python'
    if (Test-Path -LiteralPath $managed -PathType Container) {
        foreach ($version in Get-ChildItem -LiteralPath $managed -Directory) {
            $candidate = Join-Path $version.FullName 'python.exe'
            if (Test-CompatiblePython $candidate $Requirement) { return $candidate }
        }
    }
    return $null
}
# 仅使用系统 curl.exe，旧系统仍可通过 PowerShell 获取官方文件。
function Get-JobsSystemCurl {
    if (![Environment]::SystemDirectory) { return }
    $tool = Join-Path ([Environment]::SystemDirectory) 'curl.exe'
    if ([IO.File]::Exists($tool)) { return $tool }
}
# 只接受唯一的大陆出口结果，不记录 IP。
function Test-JobsUvMainland([string]$Curl) {
    if ($env:JOBS_DOWNLOAD_REGION) { return $env:JOBS_DOWNLOAD_REGION -ieq 'CN' }
    try {
        $locations = @(& $Curl -q --silent --fail --proto '=https' --connect-timeout 2 --max-time 3 --max-filesize 4096 `
            'https://www.cloudflare.com/cdn-cgi/trace' 2>$null | Where-Object { $_ -clike 'loc=*' })
        return $LASTEXITCODE -eq 0 -and $locations.Count -eq 1 -and $locations[0] -ceq 'loc=CN'
    } catch [Management.Automation.PipelineStoppedException] { throw }
      catch [OperationCanceledException] { throw }
      catch { return $false }
}
function Write-JobsUvMessage([string]$Log, [string]$Message) {
    Write-Host $Message
    if ($Log) { Add-Content -LiteralPath $Log -Value $Message -Encoding UTF8 }
}
# 发布记录和 SHA-256 仅从官方获取。镜像只接受同版本、同架构且可校验的 ZIP。
function Get-JobsAsset {
    param([string]$Url, [string]$Destination, [string]$Log, [string]$ExpectedSha256 = '')
    $curl = Get-JobsSystemCurl
    $sources = @($Url)
    if ($ExpectedSha256 -and $ExpectedSha256 -cnotmatch '^[0-9a-f]{64}$') { throw '官方 SHA-256 格式错误。' }
    if ($curl -and $ExpectedSha256 -and $Url -cmatch '^https://github\.com/astral-sh/uv/releases/download/([0-9]+\.[0-9]+\.[0-9]+/uv-(?:x86_64|aarch64)-pc-windows-msvc\.zip)$') {
        $asset = $Matches[1]
        if (Test-JobsUvMainland $curl) {
            $sources = @("https://mirrors.sdu.edu.cn/github-release/astral-sh_uv/$asset", $Url)
        }
    }
    if ($curl) { $sources += $Url }
    $timeout = if ($ExpectedSha256) { 300 } else { 30 }
    for ($index = 0; $index -lt $sources.Count; $index++) {
        $source = $sources[$index]
        $retry = $curl -and $index -eq ($sources.Count - 1)
        Write-JobsUvMessage $Log "下载：$source → $Destination"
        $part = "$Destination.$([Guid]::NewGuid().ToString('N')).part"
        try {
            if ($curl) {
                $options = @('-q','--silent','--fail','--location','--max-redirs','5','--proto','=https','--proto-redir','=https',
                    '--connect-timeout','8','--max-time',"$timeout",'--speed-time','20','--speed-limit','65536','--retry','0')
                if ($retry) { $options += '--http1.1' }
                $http = & $curl @options --write-out '%{http_code}' --output $part --url $source 2>$null
                $code = $LASTEXITCODE
                if ($code -in @(130,-1073741510)) { throw [OperationCanceledException]::new('下载已取消。') }
                if ($code -ne 0 -or $http -cne '200') {
                    $reason = "curl $code / HTTP $http"
                    $temporary = $code -in @(5,6,7,16,18,28,35,52,55,56,92) -or $http -match '^(408|429|5[0-9]{2})$'
                    if ($code -in @(23,26,27,37) -or $retry -or ($source -ceq $Url -and !$temporary)) {
                        throw "下载失败：$source，$reason。"
                    }
                    $next = if ($source -ceq $Url) { '官方 HTTP/1.1' } else { '官方源' }
                    Write-JobsUvMessage $Log "下载未完成（$reason），改用$next。"
                    continue
                }
            } else {
                $tls = [Net.ServicePointManager]::SecurityProtocol
                try {
                    [Net.ServicePointManager]::SecurityProtocol = $tls -bor [Net.SecurityProtocolType]::Tls12
                    Invoke-WebRequest -UseBasicParsing -Uri $source -OutFile $part -TimeoutSec $timeout -ErrorAction Stop
                } finally { [Net.ServicePointManager]::SecurityProtocol = $tls }
            }
            if ($ExpectedSha256) {
                $actual = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($actual -cne $ExpectedSha256) {
                    if ($source -ceq $Url) { throw '官方 ZIP 的 SHA-256 不匹配，未解压或执行。' }
                    Write-JobsUvMessage $Log '镜像 ZIP 的 SHA-256 不匹配，改用官方源。'
                    continue
                }
            }
            Move-Item -LiteralPath $part -Destination $Destination -Force -ErrorAction Stop
            if ($ExpectedSha256) { return $actual }
            return
        } catch {
            if ($Log) { Add-Content -LiteralPath $Log -Value $_.Exception.Message -Encoding UTF8 }
            throw
        } finally {
            if ([IO.File]::Exists($part)) { [IO.File]::Delete($part) }
        }
    }
}
function Install-Python([string]$Requirement) {
    Confirm-Enter '缺少可用Python。将下载到项目私有.tools，直接回车安装，任意字符取消'
    $nativeArch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $Arch = switch ($nativeArch) { 'ARM64' { 'aarch64' } 'AMD64' { 'x86_64' } default { throw '不支持该CPU架构。' } }
    $metadata = [IO.Path]::GetTempFileName()
    try {
        Get-JobsAsset 'https://api.github.com/repos/astral-sh/uv/releases/latest' $metadata
        if ((Get-Item -LiteralPath $metadata).Length -gt 262144) { throw '官方发布记录超过大小上限。' }
        $Release = Get-Content -LiteralPath $metadata -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
    } finally { [IO.File]::Delete($metadata) }
    $Tag = [string]$Release.tag_name
    if ($Tag -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$' -or $Release.draft -or $Release.prerelease) { throw '无法确认 Astral uv 官方稳定发布。' }
    $Tools = Join-Path $Project '.tools'
    $Cache = Join-Path $Tools "uv/$Tag/$Arch"
    $Asset = "uv-$Arch-pc-windows-msvc.zip"
    $Source = "https://github.com/astral-sh/uv/releases/download/$Tag/$Asset"
    $Unpacked = Join-Path $Cache 'unpacked'
    if (-not (Test-Path -LiteralPath $Unpacked -PathType Container)) {
        New-Item -ItemType Directory -Force $Cache | Out-Null
        Write-Host "来源：$Source → $Cache"
        $Archive=Join-Path $Cache $Asset
        Get-JobsAsset "$Source.sha256" "$Archive.sha256"
        $Expected=((Get-Content -LiteralPath "$Archive.sha256" -Raw).Trim() -split '\s+')[0].ToLowerInvariant()
        if ($Expected -notmatch '^[a-f0-9]{64}$') { throw '官方 SHA-256 文件格式错误。' }
        [void](Get-JobsAsset $Source $Archive -ExpectedSha256 $Expected)
        Expand-Archive -LiteralPath $Archive -DestinationPath $Unpacked -Force
    }
    $candidates = @(Get-ChildItem -LiteralPath $Unpacked -Filter uv.exe -Recurse -File)
    if ($candidates.Count -ne 1) { throw '未得到唯一的 uv.exe。' }
    $Uv = $candidates[0].FullName
    $Version = & $Uv --version
    if ($LASTEXITCODE -ne 0 -or ($Version -ne "uv $Tag" -and $Version -notlike "uv $Tag *")) { throw 'uv 版本复检失败。' }
    $env:UV_PYTHON_INSTALL_DIR=Join-Path $Tools 'python'
    $Request = "cpython$Requirement"
    & $Uv python install $Request | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Python安装失败。' }
    $Found = & $Uv python find --managed-python $Request
    if ($LASTEXITCODE -ne 0 -or -not $Found) { throw 'Python安装后复检失败。' }
    return $Found.Trim()
}
function Run-Application {
    $Requirement = Get-PythonRequirement
    $Python = Find-Python $Requirement
    if (-not $Python) { $Python = Install-Python $Requirement }
    if (-not (Test-CompatiblePython $Python $Requirement)) { throw 'Python健康检查失败。' }
    $env:ZHIXU_ENTRY_LOGGING='1'
    $Work=Join-Path $Project '.build'
    New-Item -ItemType Directory -Force $Work | Out-Null
    $log = Join-Path $Work 'session.log'
    # 原生 stderr 也写入本次日志，以 Python 退出码判定执行结果。
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    & $Python (Join-Path $PSScriptRoot 'manage.py') $Mode --entry-confirmed 2>&1 | Tee-Object -FilePath $log -ErrorAction Stop | Out-Host
    $result = $LASTEXITCODE
    if ($result -ne 0) {
        if ((Test-JobsEnterChoiceColor) -and ![Console]::IsErrorRedirected) {
            [Console]::Error.Write('执行失败，退出码 ')
            $previous = [Console]::ForegroundColor
            try { [Console]::ForegroundColor = [ConsoleColor]::Red; [Console]::Error.Write($result) }
            finally { [Console]::ForegroundColor = $previous }
            [Console]::Error.WriteLine("。日志：$log")
        } else {
            [Console]::Error.WriteLine("执行失败，退出码 $result。日志：$log")
        }
    }
    return $result
}
try {
    Show-Intro
    $result = Run-Application
} catch {
    Write-Host "失败：$($_.Exception.Message)" -ForegroundColor Red
    $result = 1
}
if ($result -ne 0 -and -not [Console]::IsInputRedirected) {
    [void](Read-JobsEnterChoiceHost '请保留错误与日志，回车关闭')
}
exit $result

# END JOBS_TERMINAL_STYLE_ORIGINAL_BODY
} finally {
    Stop-JobsTerminalStyle $__jobsTerminalStyleState
}

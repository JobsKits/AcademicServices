param([switch]$Build)
$ErrorActionPreference = 'Stop'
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

function Show-Intro {
    $introStyle = @{}
    if (-not [Console]::IsOutputRedirected -and -not (Test-Path Env:NO_COLOR) -and $env:TERM -ne 'dumb' -and $env:PLAIN_OUTPUT -ne '1') {
        $introStyle.ForegroundColor = 'Green'
    }
    Write-Host @introStyle '知序 Windows 原生客户端：C# Windows Forms。本机构建 self-contained win-x64 EXE 到本工程 Dist；首次还原从官方 NuGet 获取 Windows SDK引用和运行时，不安装系统级软件。'
    if (-not $Build) {
        if ([Console]::IsInputRedirected) { throw '非交互构建请加 -Build' }
        do {
            [Console]::Write('按回车继续，Ctrl+C 取消。')
            $answer = [Console]::ReadLine()
            if ($null -eq $answer) { throw '输入已结束。' }
        } until ($answer.Length -eq 0)
    }
}
# 检查整个固定输出链，包括产物路径上的目录联接和悬空链接。
function Assert-OutputDirectory([string]$Path) {
    try {
        $attributes = [IO.File]::GetAttributes($Path)
        if (($attributes -band [IO.FileAttributes]::ReparsePoint) -or -not ($attributes -band [IO.FileAttributes]::Directory)) {
            throw ('拒绝链接或非目录输出：' + $Path)
        }
    } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {}
}

function Build-App {
    $dist = Join-Path $PSScriptRoot 'Dist'
    $output = Join-Path $dist 'win-x64'
    Assert-OutputDirectory $dist
    Assert-OutputDirectory $output
    $assetSource = Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/Assets'
    $resources = @(Get-ChildItem -LiteralPath $assetSource -Recurse -File -ErrorAction Stop)
    if ($resources.Count -eq 0) { throw '缺少 Web 共享资源。' }
    & dotnet publish (Join-Path $PSScriptRoot 'Zhixu.Windows.csproj') -c Release -r win-x64 --self-contained true -o $output -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true
    if ($LASTEXITCODE -ne 0) { throw "构建失败：$LASTEXITCODE" }
    Assert-OutputDirectory $dist
    Assert-OutputDirectory $output
    $executable = Get-Item -LiteralPath (Join-Path $output 'Zhixu.exe') -ErrorAction SilentlyContinue
    if ($null -eq $executable -or $executable.PSIsContainer -or $executable.Length -le 0 -or ($executable.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw '未生成有效的 Zhixu.exe。'
    }
    $sourceManifest = foreach ($file in Get-ChildItem -LiteralPath $PSScriptRoot -File | Where-Object { $_.Extension -in @('.cs', '.csproj') }) {
        $digest = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        "$digest  $($file.Name)"
    }
    $assets = Join-Path $output 'Assets'
    Assert-OutputDirectory $assets
    $resourceManifest = foreach ($file in $resources) {
        $relative = $file.FullName.Substring($assetSource.Length).TrimStart([char[]]'\/')
        $packaged = Get-Item -LiteralPath (Join-Path $assets $relative) -ErrorAction Stop
        if ($packaged.PSIsContainer -or ($packaged.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw ('资源产物不是普通文件：' + $relative)
        }
        $digest = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($digest -ne (Get-FileHash -LiteralPath $packaged.FullName -Algorithm SHA256).Hash.ToLowerInvariant()) {
            throw ('资源产物与当前源码不一致：' + $relative)
        }
        "$digest  $relative"
    }
    $sourceManifest | Set-Content -LiteralPath (Join-Path $output 'SourceManifest.sha256') -Encoding utf8
    $resourceManifest | Set-Content -LiteralPath (Join-Path $output 'ResourceManifest.sha256') -Encoding utf8
    Write-Host "构建完成：$output"
}

function Main {
    Show-Intro
    Build-App
}

Main

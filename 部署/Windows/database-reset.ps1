# 脚本自述：复用学术服务后端的数据库归零入口。

# 通过控制台宿主显示颜色，保留终端重定向和记录的原文。
function Test-AcademicResetColor {
    if ($null -ne [Environment]::GetEnvironmentVariable('NO_COLOR', 'Process') -or
        $env:TERM -ieq 'dumb' -or ($env:OS -ne 'Windows_NT' -and -not $env:TERM) -or
        $env:PLAIN_OUTPUT -eq '1' -or $env:IS_SOURCETREE_RUNTIME -eq '1' -or
        $Host.Name -cne 'ConsoleHost' -or [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        return $false
    }
    foreach ($name in [Environment]::GetEnvironmentVariables('Process').Keys) {
        if ($name -match '^(SOURCETREE|SOURCE_TREE)') { return $false }
    }
    return $true
}

function Write-AcademicResetStatus([string]$Text, [ConsoleColor]$Color) {
    if (Test-AcademicResetColor) { Write-Host $Text -ForegroundColor $Color }
    else { Write-Host $Text }
}

# 按部署后端路径派生专属 SDK 缓存，与部署脚本使用同一规则。
function Get-ResetTools([string]$Backend) {
    $base = $env:LOCALAPPDATA
    if (-not $base) {
        $base = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.cache'
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
    $cacheKey = $Backend -creplace '([\\/])项目代码(?=[\\/]后端[\\/]后端代码$)', ''
        $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($cacheKey))
        $id = [BitConverter]::ToString($hash).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
    $cached = Join-Path $base "AcademicServices/deployment/project-$id/.tools"
    if (Test-Path -LiteralPath (Join-Path $cached 'gomodcache') -PathType Container) {
        return $cached
    }
    return (Join-Path $Backend '.tools')
}

# 归零构建使用独立临时目录。清除动态行后再显示编译器输出。
function Invoke-ResetBuild([string]$Go, [string]$Backend, [string]$ModFile, [string]$Binary) {
    Write-Host '正在离线编译归零程序，请稍候。'
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $arguments = @('build', '-buildvcs=false', '-mod=readonly', '-modcacherw', ('"-modfile={0}"' -f $ModFile),
        '-o', ('"{0}"' -f $Binary), './cmd/server')
    $stdout = "$Binary.stdout.log"
    $stderr = "$Binary.stderr.log"
    $compiler = Start-Process -NoNewWindow -PassThru -WorkingDirectory $Backend -FilePath $Go -ArgumentList $arguments `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    try {
        $line = New-DeploymentStatusLine '离线编译归零程序' $clock
        try { while (-not $compiler.WaitForExit(250)) { } }
        finally { if ($line) { $line.Dispose() } }
        $status = $compiler.ExitCode
        foreach ($path in @($stdout,$stderr)) {
            $message = [IO.File]::ReadAllText($path).TrimEnd()
            if ($message) { Write-Host $message }
        }
        $elapsed = [Math]::Floor($clock.Elapsed.TotalSeconds)
        if ($status -ne 0) {
            if (Test-AcademicResetColor) {
                Write-Host ('归零程序编译失败，耗时 {0} 秒（退出码 ' -f $elapsed) -NoNewline
                Write-Host $status -ForegroundColor Red -NoNewline
                Write-Host '）。'
            } else {
                Write-Host ('归零程序编译失败，耗时 {0} 秒（退出码 {1}）。' -f $elapsed, $status)
            }
        } else {
            Write-AcademicResetStatus ('归零程序编译完成，耗时 {0} 秒。' -f $elapsed) Green
        }
        return $status
    } finally {
        if (-not $compiler.HasExited) {
            Stop-Process -InputObject $compiler -ErrorAction SilentlyContinue
            $null = $compiler.WaitForExit(5000)
        }
        $compiler.Dispose()
    }
}

# 静态核对已部署程序包含当前的归零菜单和确认提示。
function Invoke-Reset([string]$Backend) {
    Write-Host '正在检查当前部署的归零入口。'
    $binary = Join-Path $Backend '.runtime/bin/server.exe'
    $deployed = Get-Item -LiteralPath $binary -ErrorAction SilentlyContinue
    if ($deployed -and -not $deployed.PSIsContainer -and -not ($deployed.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $hasResetMenu = $false
        try {
            $content = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($deployed.FullName))
            $hasResetMenu = $content.Contains('交互式归零当前部署的业务数据库 [fzf menu]') -and
                $content.Contains('归零后恢复项目默认数据。在归零菜单用 ↑/↓、回车，按 Esc 或 Ctrl+C 可取消。') -and
                $content.Contains('请输入全大写 YES 确认（区分大小写，Ctrl+C 取消）：')
        } catch [IO.IOException], [UnauthorizedAccessException] {
            # 无法读取现有程序时使用临时构建。
        }
        if ($hasResetMenu) {
            $process = Start-Process -NoNewWindow -Wait -PassThru -WorkingDirectory $Backend -FilePath $binary -ArgumentList '-reset-deployed-database'
            return $process.ExitCode
        }
    }

    $tools = Get-ResetTools $Backend
    $go = $env:GO_BIN
    if (-not $go) {
        $processor = $env:PROCESSOR_ARCHITEW6432
        if (-not $processor) { $processor = $env:PROCESSOR_ARCHITECTURE }
        $arch = $processor.ToLowerInvariant()
        $cached = Join-Path $tools "go/windows-$arch"
        $legacy = Join-Path $Backend '.tools'
        $toolFolders = @(Get-ChildItem -LiteralPath $cached -Directory -ErrorAction SilentlyContinue) +
            @(Get-ChildItem -LiteralPath $legacy -Directory -Filter 'go*' -ErrorAction SilentlyContinue)
        foreach ($folder in $toolFolders) {
            $candidate = Join-Path $folder.FullName 'bin/go.exe'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $go = $candidate
                break
            }
        }
    }
    if (-not $go) {
        $installed = Get-Command go.exe -CommandType Application -ErrorAction SilentlyContinue
        if ($installed) { $go = $installed.Source }
    }
    if (-not $go) {
        throw '未找到此项目部署后的程序或 Go SDK。请先完成本项目部署。'
    }

    $modules = $env:GOMODCACHE
    $env:GOTOOLCHAIN = 'local'
    $env:GOTELEMETRY = 'off'
    if (-not $modules) {
        $cachedModules = Join-Path $tools 'gomodcache'
        if (Test-Path -LiteralPath $cachedModules -PathType Container) {
            $modules = $cachedModules
        } else {
            $modules = & $go env GOMODCACHE
            if ($LASTEXITCODE -ne 0) { return $LASTEXITCODE }
        }
    }

    # 用本地下载缓存播种私有副本，避免编译改写现有部署清单。
    Write-Host '正在准备本地依赖，随后离线编译归零程序。'
    $work = Join-Path ([IO.Path]::GetTempPath()) ('academic-database-reset-' + [guid]::NewGuid().ToString('N'))
    $origin = New-Item -ItemType Directory -Path $work
    $binary = Join-Path $work 'server.exe'
    try {
        $env:GOMODCACHE = Join-Path $work 'modules'
        $env:GOCACHE = Join-Path $work 'build'
        $cache = Join-Path $env:GOMODCACHE 'cache'
        $null = [IO.Directory]::CreateDirectory($cache)
        if ($modules) {
            $download = Join-Path $modules 'cache/download'
            $source = Get-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue
            if ($source -and $source.PSIsContainer) {
                if (($source.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                    (Get-ChildItem -LiteralPath $download -Force -Recurse |
                        Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | Select-Object -First 1)) {
                    throw '归零的本地模块缓存包含链接，未进入归零。'
                }
                Copy-Item -LiteralPath $download -Destination $cache -Recurse -Force
                $seeded = Get-Item -LiteralPath (Join-Path $cache 'download') -Force
                if (-not $seeded.PSIsContainer -or ($seeded.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    throw '归零的模块缓存副本包含链接，未进入归零。'
                }
                Get-ChildItem -LiteralPath $seeded.FullName -Force -Recurse | ForEach-Object {
                    if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                        throw '归零的模块缓存副本包含链接，未进入归零。'
                    }
                    if (-not $_.PSIsContainer -and $_.IsReadOnly) { $_.IsReadOnly = $false }
                }
            }
        }
        $modFile = Join-Path $work 'reset.mod'
        $sumFile = Join-Path $work 'reset.sum'
        Copy-Item -LiteralPath 'go.mod' -Destination $modFile
        if (Test-Path -LiteralPath 'go.sum' -PathType Leaf) {
            Copy-Item -LiteralPath 'go.sum' -Destination $sumFile
        }
        $env:CGO_ENABLED = '0'
        $env:GOENV = 'off'
        $env:GOFLAGS = ''
        $env:GOWORK = 'off'
        $env:GOPROXY = 'off'
        $env:GONOPROXY = 'none'
        $env:GOSUMDB = 'off'
        $env:GOVCS = '*:off'
        $env:GOTMPDIR = $work
        $buildStatus = Invoke-ResetBuild $go $Backend $modFile $binary
        if ($buildStatus -ne 0) { return $buildStatus }
        if ((Get-FileHash -LiteralPath 'go.mod').Hash -cne (Get-FileHash -LiteralPath $modFile).Hash) {
            throw '归零临时编译的模块锁与项目不一致，未进入归零。'
        }
        $sourceSum = Get-Item -LiteralPath 'go.sum' -ErrorAction SilentlyContinue
        $builtSum = Get-Item -LiteralPath $sumFile -ErrorAction SilentlyContinue
        if (($sourceSum -and -not $builtSum) -or ($builtSum -and -not $sourceSum) -or
            ($sourceSum -and (Get-FileHash -LiteralPath 'go.sum').Hash -cne (Get-FileHash -LiteralPath $sumFile).Hash)) {
            throw '归零临时编译的模块摘要与项目不一致，未进入归零。'
        }
        $process = Start-Process -NoNewWindow -Wait -PassThru -WorkingDirectory $Backend -FilePath $binary -ArgumentList '-reset-deployed-database'
        return $process.ExitCode
    } finally {
        $current = Get-Item -LiteralPath $work -Force -ErrorAction SilentlyContinue
        if ($current -and $current.PSIsContainer -and $current.CreationTimeUtc -eq $origin.CreationTimeUtc -and
            -not ($current.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# 保留行输入类型，以独立状态报告相邻配置页。
# 退页前消费当前窗口排队的重复按键和回车。
function Clear-JobsConfigPendingInput {
    if ([Console]::IsInputRedirected) { return }
    $maximum = [System.Diagnostics.Stopwatch]::StartNew()
    $idle = [System.Diagnostics.Stopwatch]::StartNew()
    while ($idle.ElapsedMilliseconds -lt 180 -and $maximum.ElapsedMilliseconds -lt 1500) {
        if ([Console]::KeyAvailable) {
            $null = [Console]::ReadKey($true)
            $idle.Restart()
        } else {
            Start-Sleep -Milliseconds 10
        }
    }
    if ($idle.ElapsedMilliseconds -lt 180) { throw [OperationCanceledException]::new('返回时终端仍持续收到按键，本轮配置已取消。') }
}

function Read-AcademicConfigChoice([string]$Prompt, [switch]$Secret) {
    if ([Console]::IsInputRedirected) { throw '请输入终端交互内容。' }
    Write-AcademicResetStatus "$Prompt（← 回到上一页配置）" Red
    $answer = if ($Secret) { [Security.SecureString]::new() } else { [Text.StringBuilder]::new() }
    while ($true) {
        $key = [Console]::ReadKey($true)
        if ($key.Key -in @('Escape','LeftArrow')) {
            if ($Secret) { $answer.Dispose() }
            if ($key.Key -eq 'LeftArrow') { Clear-JobsConfigPendingInput }
            Write-Host ''
            return @{ Back = $key.Key -eq 'LeftArrow'; Answer = $null }
        }
        switch ($key.Key) {
            Enter {
                Write-Host ''
                if ($Secret) { return @{ Back = $false; Answer = $answer } }
                return @{ Back = $false; Answer = $answer.ToString() }
            }
            Backspace {
                if ($answer.Length -gt 0) {
                    if ($Secret) { $answer.RemoveAt($answer.Length - 1) } else { $answer.Length-- }
                    [Console]::Write("`b `b")
                }
            }
            default {
                if (![char]::IsControl($key.KeyChar)) {
                    if ($Secret) { $answer.AppendChar($key.KeyChar); [Console]::Write('*') }
                    else { [void]$answer.Append($key.KeyChar); [Console]::Write($key.KeyChar) }
                }
            }
        }
    }
}

# 部署和反部署共用此选择，但空行含义相反。
function Read-AcademicResetPreference([switch]$Undeploy, [switch]$AllowBack) {
    if ([Console]::IsInputRedirected) { throw '请在交互式终端运行数据库数据归零。' }
    $prompt = if ($Undeploy) { '反部署数据库归零：回车进入归零；输入任意内容后回车跳过。' }
        else { '部署前数据库归零：回车跳过；输入任意内容后回车进入归零。' }
    $prompt += '进入归零时，会先停止本项目正在运行的后端。'
    if ($AllowBack) {
        $reply = Read-AcademicConfigChoice $prompt
        if ($reply.Back) { return 'back' }
        $answer = $reply.Answer
    } else {
        Write-AcademicResetStatus $prompt Red
        $answer = [Console]::ReadLine()
    }
    if ($null -eq $answer) { throw [OperationCanceledException]::new('已取消。') }
    if ($Undeploy) { return ($answer.Length -eq 0) }
    return ($answer.Length -ne 0)
}

# 使用当前 Windows 用户的实际桌面目录，也支持已重定向的桌面。
function Invoke-AcademicDatabaseReset([string]$ExpectedBackend, [string]$Fzf) {
    $ErrorActionPreference = 'Stop'
    if ([Console]::IsInputRedirected) { throw '请在交互式终端运行数据库数据归零。' }
    $backend = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../代码/项目代码/后端/后端代码'))
    if ($ExpectedBackend) {
        if ($backend -ine [IO.Path]::GetFullPath($ExpectedBackend)) { throw '归零目标与当前部署工程不一致，已停止。' }
        $runtimeConfig = Join-Path $backend '.runtime/config.env'
        $data = Join-Path $backend 'data/state.json'
        if (-not (Get-Item -LiteralPath $runtimeConfig -Force -ErrorAction SilentlyContinue) -and
            -not (Get-Item -LiteralPath $data -Force -ErrorAction SilentlyContinue)) {
            Write-Host '当前工程尚无已配置的业务数据，继续主流程。'
            return 0
        }
    }
    $keys = @('ACADEMIC_RESET_DESKTOP','ACADEMIC_RESET_PATH_BASE','ACADEMIC_RESET_ALLOW_MISSING_DATA','ACADEMIC_RESET_COLOR','FZF_BIN',
        'GOTOOLCHAIN','GOTELEMETRY','CGO_ENABLED','GOENV','GOFLAGS','GOWORK','GOPROXY','GONOPROXY','GOSUMDB','GOVCS',
        'GOTMPDIR','GOMODCACHE','GOCACHE')
    $saved = @{}
    foreach ($key in $keys) { $saved[$key] = [Environment]::GetEnvironmentVariable($key,'Process') }
    try {
        $env:ACADEMIC_RESET_DESKTOP = [Environment]::GetFolderPath('DesktopDirectory')
        $env:ACADEMIC_RESET_PATH_BASE = (Get-Location).ProviderPath
        $env:ACADEMIC_RESET_ALLOW_MISSING_DATA = if ($ExpectedBackend) { '1' } else { '0' }
        $virtualTerminal = $Host.UI.PSObject.Properties['SupportsVirtualTerminal']
        $env:ACADEMIC_RESET_COLOR = if ((Test-AcademicResetColor) -and $null -ne $virtualTerminal -and [bool]$virtualTerminal.Value) {
            '1'
        } else {
            '0'
        }
        if ($Fzf) { $env:FZF_BIN = $Fzf }
        Push-Location -LiteralPath $backend
        try { return (Invoke-Reset $backend) }
        finally { Pop-Location }
    } finally {
        foreach ($key in $keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key], 'Process') }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $entry = Join-Path $PSScriptRoot '【Windows】部署.ps1/【Windows】部署.ps1'
    & $entry -DatabaseReset
    exit $LASTEXITCODE
}

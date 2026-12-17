# 隔离夹具：仅在系统临时目录验证Windows原点、备份与精确恢复，不部署真实服务。
$ErrorActionPreference = 'Stop'
$ProjectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
$Fixture = Join-Path ([IO.Path]::GetTempPath()) ('academic-windows-undo-' + [guid]::NewGuid().ToString('N'))
if ($Fixture.StartsWith('/var/')) { $Fixture = '/private' + $Fixture }
$Count = 0

function Assert-True([bool]$Condition,[string]$Message) {
    if (-not $Condition) { throw $Message }
    $script:Count++
}
function Write-Fixture([string]$Path,[string]$Value) {
    $null = New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($Path)) -Force
    [IO.File]::WriteAllText($Path,$Value,(New-Object Text.UTF8Encoding($false)))
}
function New-Fixture([string]$Name,[bool]$ExistingData = $false) {
    $root = Join-Path $Fixture $Name
    Write-Fixture (Join-Path $root '.tools/shared') 'original-shared-sdk'
    Write-Fixture (Join-Path $root '.runtime/config.env') "DATABASE_URL=`nADMIN_PASSWORD=original-secret"
    if ($ExistingData) { Write-Fixture (Join-Path $root 'data/state.json') 'preexisting-data' }
    $lock = Enter-OriginLock $root
    try {
        Start-Origin $root
        Write-Fixture (Join-Path $root '.tools/only-this-deploy') 'new-sdk'
        Write-Fixture (Join-Path $root '.runtime/config.env') "DATABASE_URL=`nADMIN_PASSWORD=current-secret"
        Write-Fixture (Join-Path $root '.runtime/bin/server.exe') 'fake-server'
        Write-Fixture (Join-Path $root 'data/state.json') 'business-state-with-attachments'
        Complete-Origin $root ''
    } finally { Exit-OriginLock $lock }
    return $root
}
function Expect-Failure([scriptblock]$Action,[string]$Message) {
    $failed = $false
    try { & $Action } catch { $failed = $true }
    Assert-True $failed $Message
}
# 只接受真实入口标记内的函数定义，不执行部署或反部署Main。
function Get-EmbeddedOrigin([string]$Path) {
    $text = [IO.File]::ReadAllText($Path)
    $begin = '# BEGIN JOBS DEPLOYMENT LIFECYCLE'
    $end = '# END JOBS DEPLOYMENT LIFECYCLE'
    if (([regex]::Matches($text, '(?m)^' + [regex]::Escape($begin) + '\r?$')).Count -ne 1 -or
        ([regex]::Matches($text, '(?m)^' + [regex]::Escape($end) + '\r?$')).Count -ne 1) { throw '生命周期内嵌标记缺失或重复。' }
    $match = [regex]::Match($text, '(?ms)^' + [regex]::Escape($begin) + '\r?\n(.*?)^' + [regex]::Escape($end) + '\r?$')
    if (-not $match.Success) { throw '生命周期内嵌标记顺序错误。' }
    $errors = $null; $tokens = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($match.Groups[1].Value, [ref]$tokens, [ref]$errors)
    if ($errors) { throw '生命周期内嵌块无法解析。' }
    foreach ($statement in $ast.EndBlock.Statements) {
        if ($statement -isnot [Management.Automation.Language.FunctionDefinitionAst]) { throw '生命周期内嵌块混入可执行入口。' }
    }
    return $match.Groups[1].Value
}

try {
    $deploymentEntry = Join-Path $ProjectRoot '部署/Windows/【Windows】部署.ps1/【Windows】部署.ps1'
    $undeploymentEntry = Join-Path $ProjectRoot '部署/Windows/【Windows】反部署.ps1/【Windows】反部署.ps1'
    $deploymentBlock = Get-EmbeddedOrigin $deploymentEntry
    $undeploymentBlock = Get-EmbeddedOrigin $undeploymentEntry
    # 两个入口的终端渲染器各自维护，归属与恢复函数必须一致。
    $displayFunction = '(?ms)^function Write-DeploymentSuccess\([^\r\n]*[\r\n]+.*?^}\r?$'
    Assert-True (($deploymentBlock -replace $displayFunction,'') -ceq ($undeploymentBlock -replace $displayFunction,'')) '部署与反部署生命周期实现不一致'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot '部署/Windows/DeploymentState.psm1'))) '交付仍依赖旧生命周期模块'
    . ([scriptblock]::Create($undeploymentBlock))

    # 无色或被重定向的输出不应创建动画。校验数据仍走成功流，进度结束时先清行。
    & {
        $saved = [Environment]::GetEnvironmentVariable('NO_COLOR','Process')
        try {
            $env:NO_COLOR = '1'
            $plain = New-DeploymentStatusLine '静态输出' ([Diagnostics.Stopwatch]::StartNew())
            Assert-True ($null -eq $plain) '禁色模式启动了动画'
            $captured = (Invoke-OriginProgress '进度验证' { 'fixture-data' } 6>&1 | Out-String)
            Assert-True ($captured.Contains('fixture-data') -and $captured.Contains('完成') -and
                $captured -notmatch '进行中|\x1b|\r(?!\n)') '静态输出含光标控制、动画帧或缺少结果'
        } finally { [Environment]::SetEnvironmentVariable('NO_COLOR',$saved,'Process') }
        $state = @{ disposed=0 }
        function New-DeploymentStatusLine {
            $line = [pscustomobject]@{ Detail='' }
            $line | Add-Member ScriptMethod Dispose { $state.disposed++ }
            return $line
        }
        Assert-True ((Invoke-OriginProgress '验证成功' { 'payload' }) -ceq 'payload') '进度污染业务值'
        Expect-Failure { Invoke-OriginProgress '验证失败' { throw 'expected' } } '进度吞掉失败'
        try { Invoke-OriginProgress '验证中断' { throw [OperationCanceledException]::new('expected') } }
        catch [OperationCanceledException] { $script:Count++ }
        Assert-True ($state.disposed -eq 3) '正常、失败或取消未清理动画'
    }

    & {
        # 只运行编译等待逻辑，独立夹具模拟 Go 进程、输出与取消。
        . (Join-Path $ProjectRoot '部署/Windows/database-reset.ps1')
        $state = @{ disposed=0; released=0; status=0 }
        function New-DeploymentStatusLine {
            $line = [pscustomobject]@{}
            $line | Add-Member ScriptMethod Dispose { $state.disposed++ }
            return $line
        }
        function Start-Process([switch]$NoNewWindow,[switch]$PassThru,$WorkingDirectory,$FilePath,$ArgumentList,$RedirectStandardOutput,$RedirectStandardError) {
            Write-Fixture $RedirectStandardOutput '编译器输出'
            Write-Fixture $RedirectStandardError '编译器诊断'
            $process = [pscustomobject]@{ HasExited=$true; ExitCode=$state.status }
            $process | Add-Member ScriptMethod WaitForExit {
                if ($state.status -eq 130) { throw [OperationCanceledException]::new('模拟取消') }
                return $true
            }
            $process | Add-Member ScriptMethod Dispose { $state.released++ }
            return $process
        }
        $binary = Join-Path $Fixture '模拟构建/server.exe'
        foreach ($status in @(0,7)) {
            $state.status = $status
            $result = @(Invoke-ResetBuild 'fixture' $Fixture 'fixture.mod' $binary 6>&1)
            Assert-True ($result[-1] -eq $status -and ($result -join '|').Contains('编译器输出|编译器诊断')) '归零编译输出或退出码丢失'
        }
        $state.status = 130
        Expect-Failure { Invoke-ResetBuild 'fixture' $Fixture 'fixture.mod' $binary } '归零编译中断未传播'
        Assert-True ($state.disposed -eq 3 -and $state.released -eq 3) '归零编译结束时未清理进度或释放进程'
    }

    $root = New-Fixture '备份与恢复 空格'
    Invoke-OriginUndo $root backup
    $receipt = Read-Origin $root
    Assert-True ($receipt.status -eq 'complete') '备份恢复未完成'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'data'))) '新建源数据未清理'
    Assert-True ((Get-Content -LiteralPath (Join-Path $root '.tools/shared') -Raw) -ceq 'original-shared-sdk') '原有SDK被破坏'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root '.tools/only-this-deploy'))) '本次专属SDK未清理'
    Assert-True ((Get-Content -LiteralPath (Join-Path $root '.runtime/config.env') -Raw).Contains('original-secret')) '原配置未恢复'
    Assert-True ((Get-Content -LiteralPath (Join-Path $receipt.undo.backup.path 'data/state.json') -Raw) -ceq 'business-state-with-attachments') '数据备份丢失'
    Assert-True ((Get-Content -LiteralPath (Join-Path $receipt.undo.backup.path '.runtime/config.env') -Raw).Contains('current-secret')) '备份缺少匹配配置'
    Invoke-OriginUndo $root backup
    Assert-True ((Read-Origin $root).status -eq 'complete') '重复反部署不是幂等'
    Expect-Failure { Start-Origin $root } '已完成原点不应自动覆盖或静默复用'

    $root = New-Fixture 'clear'
    Invoke-OriginUndo $root clear
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'data'))) '清零失败'
    Assert-True ($null -eq (Read-Origin $root).undo.backup) '清零意外创建了数据备份'

    $root = Join-Path $Fixture 'fresh-empty'
    $null = New-Item -ItemType Directory -Path $root
    $lock = Enter-OriginLock $root
    try {
        Start-Origin $root
        Write-Fixture (Join-Path $root '.runtime/config.env') 'DATABASE_URL='
        Write-Fixture (Join-Path $root '.runtime/bin/server.exe') 'server'
        Write-Fixture (Join-Path $root '.tools/fzf.exe') 'selector'
        Write-Fixture (Join-Path $root 'data/state.json') 'new-data'
        Complete-Origin $root ''
    } finally { Exit-OriginLock $lock }
    Invoke-OriginUndo $root backup
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root '.runtime'))) '全新运行目录未清理'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root '.tools'))) '全新专属工具目录未清理'

    # 再部署只接纳已有私有配置的合法内容变化，并保留真实的首次原点。
    $root = Join-Path $Fixture '人工部署配置'
    $null = New-Item -ItemType Directory -Path $root
    $config = Join-Path $root '.runtime/config.env'
    $serverFixture = Join-Path $root '.runtime/bin/server.exe'
    $lock = Enter-OriginLock $root
    try {
        Start-Origin $root
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $config)
        Protect-Origin (Split-Path -Parent $config)
        Write-Fixture $config 'DATABASE_URL='
        Write-Fixture $serverFixture 'server'
        Complete-Origin $root ''
        $original = Read-Origin $root
        $originalBefore = Get-InventoryDigest $original.before -IncludeAcl
        $originalAfter = Get-InventoryDigest $original.after -IncludeAcl
        Write-Fixture $config 'external-content'
        Expect-Failure { Start-Origin $root -AllowOperatorConfig } '任意内容被误认成人工配置'
        $edited = @'
# SMTP configuration
DATABASE_URL=
SMTP_HOST=smtp.example.test
SMTP_PASSWORD=fixture=password
'@
        Write-Fixture $config $edited
        Expect-Failure { Start-Origin $root } '通用原点错误接纳未经授权的配置变化'
        Write-Fixture $serverFixture 'changed program'
        Expect-Failure { Start-Origin $root -AllowOperatorConfig } '存在其它差异时接纳了配置变化'
        Write-Fixture $serverFixture 'server'
        if ($env:OS -eq 'Windows_NT') {
            $privateAcl = Get-Acl -LiteralPath $config
            $untrustedAcl = Get-Acl -LiteralPath $config
            $everyone = [Security.Principal.SecurityIdentifier]::new('S-1-1-0')
            $untrustedAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($everyone,'Read','Allow'))
            Set-Acl -LiteralPath $config -AclObject $untrustedAcl
            $publicReceipt = Read-Origin $root
            ($publicReceipt.after | Where-Object path -CEQ '.runtime/config.env').acl = (Get-Acl -LiteralPath $config).Sddl
            Save-Origin $root $publicReceipt
            Expect-Failure { Start-Origin $root -AllowOperatorConfig } '即使与历史 ACL 一致，也不能接纳其他用户可读取的配置'
            Set-Acl -LiteralPath $config -AclObject $privateAcl
            Save-Origin $root $original
        }
        Assert-True (-not @(Get-ChildItem -LiteralPath (Get-OriginLocation $root) -Directory -Filter 'operator-config-*').Count) '拒绝的变化留下了配置副本'

        Start-Origin $root -AllowOperatorConfig
        $adopted = Read-Origin $root
        Assert-True ($adopted.id -ceq $original.id -and $adopted.status -ceq 'deploying' -and
            (Get-InventoryDigest $adopted.before -IncludeAcl) -ceq $originalBefore -and
            (Get-InventoryDigest $adopted.after -IncludeAcl) -ceq $originalAfter) '采纳人工配置时改写了首次原点或旧封存'
        $snapshot = Join-Path (Get-OriginLocation $root) ($adopted.operatorConfig.archive + '/.runtime/config.env')
        Assert-True ([IO.File]::ReadAllText($snapshot) -ceq $edited -and (Get-OriginFileHash $snapshot) -ceq $adopted.operatorConfig.hash) '配置备份与已采纳字节不一致'
        Assert-True (@(Read-DeploymentConfigEntries $snapshot)[-1].value -ceq 'fixture=password') '配置值中等号被误解析'
        Complete-Origin $root ''
    } finally { Exit-OriginLock $lock }
    Write-Fixture $config ($edited + '# external change')
    Expect-Failure { Invoke-OriginUndo $root backup } '反部署未拦截封存后的新配置变化'
    Assert-True (Test-Path -LiteralPath $serverFixture) '反部署前预检拒绝后仍改动部署产物'
    Write-Fixture $config $edited
    $retainedMessage = ''
    try { Invoke-OriginUndo $root backup } catch { $retainedMessage = $_.Exception.Message }
    Assert-True ($retainedMessage -match '部分恢复.*人工部署配置' -and [IO.File]::ReadAllText($config) -ceq $edited) '人工配置被反部署覆盖、删除或未报告保留'
    Assert-True (-not (Test-Path -LiteralPath $serverFixture) -and (Read-Origin $root).status -ceq 'undoing') '受管产物未恢复或收据误报完全恢复'

    $root = New-Fixture 'preexisting' $true
    Expect-Failure { Invoke-OriginUndo $root backup } '原有数据必须报告部分恢复'
    Assert-True ((Get-Content -LiteralPath (Join-Path $root 'data/state.json') -Raw) -ceq 'business-state-with-attachments') '原有data被删'

    $root = New-Fixture 'changed'
    Write-Fixture (Join-Path $root '.runtime/bin/server.exe') 'later-user-change'
    Expect-Failure { Invoke-OriginUndo $root backup } '后续产物变化未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '产物冲突时不应删除数据'

    $root = New-Fixture 'unknown'
    Write-Fixture (Join-Path $root '.tools/other-project') 'shared-unknown'
    Expect-Failure { Invoke-OriginUndo $root clear } '共享未知文件未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root '.tools/other-project')) '未知文件被删'

    $root = New-Fixture 'postgres'
    $receipt = Read-Origin $root
    $receipt.database = 'postgresql-external'
    Save-Origin $root $receipt
    Expect-Failure { Invoke-OriginUndo $root backup } '外部PostgreSQL未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '外部DB阻断仍删了数据'

    $root = New-Fixture 'backup-fails'
    $receipt = Read-Origin $root
    $backup = Join-Path ([IO.Path]::GetDirectoryName($root)) ('UndeploymentBackups/Windows-' + $receipt.id)
    Write-Fixture (Join-Path $backup 'unrelated') 'keep'
    Expect-Failure { Invoke-OriginUndo $root backup } '备份失败未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '备份失败删除了源'
    Assert-True ((Get-Content -LiteralPath (Join-Path $backup 'unrelated') -Raw) -ceq 'keep') '覆盖了原有备份'

    $root = New-Fixture 'changed-after-snapshot'
    $receipt = Read-Origin $root
    $receipt.undo = [pscustomobject]@{ policy='clear'; backup=$null; dataHash=(Get-InventoryDigest (Get-ArtifactInventory $root @('data'))); dataDone=$false; done=@() }
    $receipt.status = 'undoing'
    Save-Origin $root $receipt
    Write-Fixture (Join-Path $root 'data/state.json') 'changed-after-confirmation'
    Expect-Failure { Invoke-OriginUndo $root clear } '数据快照变化未阻断'
    Assert-True ((Get-Content -LiteralPath (Join-Path $root 'data/state.json') -Raw) -ceq 'changed-after-confirmation') '变化数据被删'

    $root = New-Fixture 'live-lock'
    $lock = Enter-OriginLock $root
    try { Expect-Failure { Invoke-OriginUndo $root clear } '活锁未阻断' }
    finally { Exit-OriginLock $lock }

    $root = New-Fixture 'process-identity'
    $receipt = Read-Origin $root
    $receipt.processes = @([pscustomobject]@{ pid=$PID; started='0'; path='never-match' })
    Save-Origin $root $receipt
    Expect-Failure { Invoke-OriginUndo $root clear } 'PID身份不符未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '身份不符仍清了数据'

    $root = New-Fixture 'known-stopped-marker'
    $receipt = Read-Origin $root
    $deadPid = 2147483000
    Assert-True (-not (Get-Process -Id $deadPid -ErrorAction SilentlyContinue)) '夹具PID意外存在'
    $receipt.processes = @([pscustomobject]@{ pid=$deadPid; started=[DateTime]::UtcNow.AddSeconds(-5).Ticks.ToString(); path=(Join-Path $root '.runtime/bin/server.exe') })
    $receipt.status = 'deploying'
    Save-Origin $root $receipt
    Write-Fixture (Join-Path $root 'data/.server-lock') ("pid=$deadPid`nstarted=" + [DateTime]::UtcNow.ToString('o') + "`n")
    Complete-Origin $root ''
    Assert-True ($null -ne (Read-Origin $root).stoppedMarker) '本次死进程锁证据未封存'
    Invoke-OriginUndo $root clear
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'data'))) '已记录死进程锁阻止了正常反部署'

    $root = New-Fixture 'unknown-marker'
    Write-Fixture (Join-Path $root 'data/.server-lock') 'unknown-lock'
    Expect-Failure { Invoke-OriginUndo $root clear } '未知服务锁未阻断'
    Assert-True ((Get-Content -LiteralPath (Join-Path $root 'data/.server-lock') -Raw) -ceq 'unknown-lock') '未知服务锁被删'

    $root = New-Fixture 'corrupted-backup'
    $receipt = Read-Origin $root
    $receipt.undo = [pscustomobject]@{ policy='backup'; backup=(New-UndoBackup $root $receipt); dataHash=(Get-InventoryDigest (Get-ArtifactInventory $root @('data'))); dataDone=$false; done=@() }
    $receipt.status = 'undoing'
    Save-Origin $root $receipt
    Write-Fixture (Join-Path $receipt.undo.backup.path 'data/state.json') 'corrupted'
    Expect-Failure { Invoke-OriginUndo $root backup } '损坏备份未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '损坏备份仍删了源'

    foreach ($phase in @('prepared','retired')) {
        $root = New-Fixture ('artifact-resume-' + $phase)
        $receipt = Read-Origin $root
        $relative = '.runtime/config.env'
        $old = @($receipt.before | Where-Object path -eq $relative)[0]
        $new = @($receipt.after | Where-Object path -eq $relative)[0]
        $path = Join-Path $root $relative
        $stage = Join-Path ([IO.Path]::GetDirectoryName($path)) ('.academic-restore-' + $receipt.id)
        $retired = Join-Path ([IO.Path]::GetDirectoryName($path)) ('.academic-retired-' + $receipt.id)
        Copy-Item -LiteralPath (Join-Path (Get-OriginLocation $root) ('original/' + $relative)) -Destination $stage
        [IO.File]::Move($path,$retired)
        if ($phase -eq 'retired') { [IO.File]::Move($stage,$path) }
        $journal = [pscustomobject]@{ path=$relative; old=$old.hash; after=$new.hash; phase=$phase }
        $receipt.undo = [pscustomobject]@{ policy='clear'; backup=$null; dataHash=''; dataDone=$true; done=@(); fileJournal=$journal }
        $receipt.status = 'undoing'
        Save-Origin $root $receipt
        Restore-OriginFile $root $receipt $relative $old.hash $new.hash
        Assert-True ((Get-OriginFileHash $path) -ceq $old.hash) '原子移动窗口恢复失败'
        Assert-True (-not (Test-Path -LiteralPath $retired)) '恢复后遗留退休产物'
        Assert-True ($receipt.undo.fileJournal.phase -eq 'done') '文件恢复阶段未完成'
    }

    $root = New-Fixture 'cross-platform'
    [IO.File]::WriteAllText((Join-Path $root '.deployment-state/owner'),'posix')
    Expect-Failure { Invoke-OriginUndo $root clear } '跨OS原点未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '跨OS误删数据'

    $root = Join-Path $Fixture 'legacy'
    Write-Fixture (Join-Path $root 'data/state.json') 'legacy'
    Expect-Failure { Invoke-OriginUndo $root backup } '无原点旧部署未阻断'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'data/state.json')) '旧数据被误删'

    # 直接调用实际选择器函数，替身只返回受控结果；不触发控制台危险确认。
    $errors = $null; $tokens = $null
    $entryAst = [Management.Automation.Language.Parser]::ParseFile($undeploymentEntry,[ref]$tokens,[ref]$errors)
    if ($errors) { throw '实际反部署入口无法解析。' }
    $selectorFunctions = @($entryAst.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Select-UndoOption'
    },$true))
    Assert-True ($selectorFunctions.Count -eq 1) '选择器函数不唯一或不可定位'
    . ([scriptblock]::Create($selectorFunctions[0].Extent.Text))
    $selector = Join-Path $Fixture 'selector.ps1'
    foreach ($code in @(1,130)) {
        Write-Fixture $selector ('$input | Out-Null; exit ' + $code)
        Assert-True ((Select-UndoOption $selector @('backup|备份','clear|清零') 'fixture') -ceq 'cancel') '取消码没有转为取消'
    }
    Write-Fixture $selector '$input | Out-Null; exit 0'
    Expect-Failure { Select-UndoOption $selector @('backup|备份','clear|清零') 'fixture' } '选择器空结果没有阻断'
    Write-Fixture $selector '$input | Out-Null; Write-Output "unexpected|illegal"; exit 0'
    Expect-Failure { Select-UndoOption $selector @('backup|备份','clear|清零') 'fixture' } '选择器非法结果没有阻断'
    Write-Fixture $selector '$input | Out-Null; exit 2'
    Expect-Failure { Select-UndoOption $selector @('backup|备份','clear|清零') 'fixture' } '选择器错误没有阻断'

    # 载入 Windows 联合入口的真实读回、校验及 C# 控制桥，不启动新进程或发出网络请求。
    $entryAst = [Management.Automation.Language.Parser]::ParseFile($deploymentEntry,[ref]$tokens,[ref]$errors)
    foreach ($functionName in @('Read-JointJobsIMShortcutTarget','Resolve-JointJobsIMKitsDirectory','Resolve-JointJobsIMKits','Select-JointJobsIMKits',
        'Resolve-JointJobsIMLauncher','Resolve-JointJobsIMOrigin','Assert-JointJobsIMHost',
        'Assert-JointJobsIMPrivateFile','Read-JointJobsIMReady','Test-JointDebugMode','Select-JointDeploymentMode','Start-JointJobsIMProcess',
        'Assert-JointJobsIMChildIdentity','Start-JointJobsIMDebug','Connect-JointJobsIM','Stop-OwnedProcesses','Initialize-JointProcessJob',
        'Request-AcademicSessionHandoff','Register-AcademicSession','Test-AcademicSessionStop','Clear-AcademicSession',
        'Invoke-IndependentDatabaseReset','Invoke-ConfirmedDatabaseReset')) {
        $nodes = @($entryAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName},$true))
        Assert-True ($nodes.Count -eq 1) "联合函数缺失或重复：$functionName"
        . ([scriptblock]::Create($nodes[0].Extent.Text))
    }
    & {
        foreach ($name in @('Set-IsolatedAcademicPostgres','Prepare-SelectedMode')) {
            $definition = $entryAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name },$true)
            if (-not $definition) { throw "找不到调试数据库函数：$name" }
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        function Read-AcademicPostgresUrl { throw '调试部署要求手工输入数据库连接串' }
        function Get-PrivateLanAddresses { '192.168.15.27' }
        function Write-TerminalLifetimeNotice { }
        function Prepare-TunnelDependency { }
        $ServerRoot = Join-Path $Fixture 'Academic DB'
        $LanAddress = '192.168.15.27'; $LanPort = 8180
        $keys = @('ACADEMIC_DEBUG_DATABASE_URL','ACADEMIC_DEBUG_POSTGRES_ROOT','ACADEMIC_DEPLOYMENT_STORAGE','DATABASE_URL',
            'DEMO_MODE','LAN_DEBUG_HTTP','LAN_DEBUG_HTTPS','LOCAL_TLS_CERT','LOCAL_TLS_KEY','LOCAL_DEBUG_PASSWORDS',
            'JOBS_IM_BASE_URL','JOBS_IM_HOST_CHAT_TOKEN','JOBS_IM_CA_FILE','SHOP_PAYMENT_QR','PUBLIC_BASE_URL',
            'SMTP_HOST','SMTP_PORT','SMTP_USERNAME','SMTP_PASSWORD','SMTP_FROM','SMTP_TLS_MODE','APP_ENV','PAYMENT_MODE','CORS_ORIGINS','LISTEN_ADDR')
        $before = @{}
        foreach ($key in $keys) { $before[$key] = [Environment]::GetEnvironmentVariable($key,'Process') }
        try {
            foreach ($DeployMode in @('integration-lan','integration-tunnel')) {
                foreach ($explicit in @($false,$true)) {
                    $env:DATABASE_URL = 'fixture-unrelated-database'
                    $env:ACADEMIC_DEBUG_POSTGRES_ROOT = 'fixture-unrelated-root'
                    $env:ACADEMIC_DEBUG_DATABASE_URL = if ($explicit) { 'fixture-academic-debug-database' } else { '  ' }
                    Prepare-SelectedMode
                    if ($explicit) {
                        Assert-True ($env:DATABASE_URL -ceq 'fixture-academic-debug-database' -and
                            $env:ACADEMIC_DEPLOYMENT_STORAGE -ceq 'isolated' -and -not $env:ACADEMIC_DEBUG_POSTGRES_ROOT) '联合调试未隔离显式调试库配置'
                    } else {
                        Assert-True (-not $env:DATABASE_URL -and $env:ACADEMIC_DEPLOYMENT_STORAGE -ceq 'registered-isolated' -and
                            $env:ACADEMIC_DEBUG_POSTGRES_ROOT -ceq $ServerRoot) '联合调试未把当前学术原点交给后端核验'
                    }
                }
            }
        } finally {
            foreach ($key in $keys) { [Environment]::SetEnvironmentVariable($key,$before[$key],'Process') }
        }
    }
    Initialize-JointProcessJob
    Assert-True ($null -ne ('AcademicDeploymentJob' -as [type])) 'Windows Job 控制桥编译失败'
    $CodeRoot = Join-Path $Fixture 'Academic/代码/项目代码'
    $jobsim = Join-Path $Fixture "改名的组件 ! [%] 具'名"
    $widget = Join-Path $jobsim 'Web/JobsIMHostChat.js'
    foreach ($relative in @('Web/JobsIMHostChat.js','Web/DirectChat.js','Web/ChatRoom.js',
        'Flutter/JobsIMHostChat/pubspec.yaml','Flutter/JobsIMHostChat/lib/jobsim_direct_chat.dart',
        'Flutter/JobsIMHostChat/lib/jobsim_chat_room.dart')) {
        Write-Fixture (Join-Path $jobsim $relative) '// fixture'
    }
    $hash = (Get-FileHash -LiteralPath $widget -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Fixture (Join-Path $jobsim 'jobsim-kits.json') (@{schema='jobsim-kits-v1';webSHA256=$hash} | ConvertTo-Json)
    $resolved = Resolve-JointJobsIMKits ('"' + $jobsim + '"')
    Assert-True ($resolved.path -ceq $jobsim -and $resolved.widget -ceq $widget -and $resolved.hash -ceq $hash) '改名后无法解析独立组件包'
    $linkDirectory = Join-Path $Fixture "桌面 ! [快捷方式] 具'名"
    $validLink = Join-Path $linkDirectory "入口 ! % 具'名.LNK"
    $relativeLink = Join-Path $linkDirectory '相对目标.lnk'
    $chainLink = Join-Path $linkDirectory '快捷方式链接.lnk'
    Write-Fixture $validLink $jobsim
    Write-Fixture $relativeLink ('../' + (Split-Path -Leaf $jobsim))
    Write-Fixture $chainLink (Split-Path -Leaf $relativeLink)
    $quotedLink = "& '" + $validLink.Replace("'","''") + "'"
    $fileLink = Join-Path $linkDirectory '文件目标.lnk'
    $urlLink = Join-Path $linkDirectory '网页目标.lnk'
    $internetShortcut = Join-Path $linkDirectory '网页入口.url'
    $missingLink = Join-Path $linkDirectory '失效目标.lnk'
    $cycleLink = Join-Path $linkDirectory '循环目标.lnk'
    $insideLink = Join-Path $linkDirectory '学术目录.lnk'
    Write-Fixture $fileLink $widget
    Write-Fixture $urlLink 'https://fixture.invalid/'
    Write-Fixture $internetShortcut "[InternetShortcut]`nURL=https://fixture.invalid/"
    Write-Fixture $missingLink '不存在的目标'
    Write-Fixture $cycleLink (Split-Path -Leaf $cycleLink)
    $null = New-Item -ItemType Directory -Path $CodeRoot -Force
    Write-Fixture $insideLink (Split-Path -Parent (Split-Path -Parent $CodeRoot))

    $originalShortcutReader = (Get-Command Read-JointJobsIMShortcutTarget).ScriptBlock
    function Read-JointJobsIMShortcutTarget([string]$Path) { [IO.File]::ReadAllText($Path) }
    try {
        Push-Location -LiteralPath $CodeRoot
        try {
            Assert-True ((Resolve-JointJobsIMKits $quotedLink).path -ceq $jobsim) '带引号和转义的 Windows 快捷方式未解析到原目录'
            Assert-True ((Resolve-JointJobsIMKits $chainLink).path -ceq $jobsim) '相对目标链误用当前工作目录'
            Assert-True ((Get-Location).ProviderPath -ceq $CodeRoot) '解析组件快捷方式改变了当前工作目录'
        } finally { Pop-Location }
        foreach ($invalid in @($fileLink,$urlLink,$internetShortcut,$missingLink,$cycleLink,$insideLink)) {
            Expect-Failure { Resolve-JointJobsIMKits $invalid } "不合格的快捷方式仍通过组件校验：$invalid"
        }
        $script:kitsAnswers = [Collections.Generic.Queue[string]]::new()
        $script:kitsAnswers.Enqueue($fileLink)
        $script:kitsAnswers.Enqueue($quotedLink)
        function Read-AcademicConfigChoice { @{ Back=$false; Answer=$script:kitsAnswers.Dequeue() } }
        Select-JointJobsIMKits 3>$null
        Assert-True ($script:kitsAnswers.Count -eq 0 -and $JointJobsIMKits.path -ceq $jobsim) '无效快捷方式后未留在组件选择页重试'
        Write-Fixture $widget '// changed via shortcut'
        Expect-Failure { Resolve-JointJobsIMKits $quotedLink } '快捷方式绕过了 Web 摘要检查'
        Write-Fixture $widget '// fixture'
    } finally {
        Set-Item Function:Read-JointJobsIMShortcutTarget -Value $originalShortcutReader
        Remove-Item Function:Read-AcademicConfigChoice -ErrorAction SilentlyContinue
    }

    $directoryLink = Join-Path $linkDirectory '原生目录链接'
    if ($env:OS -eq 'Windows_NT') {
        $nativeLink = Join-Path $linkDirectory '系统原生快捷方式.lnk'
        $shortcutShell = New-Object -ComObject WScript.Shell
        $shortcut = $shortcutShell.CreateShortcut($nativeLink)
        try {
            $shortcut.TargetPath = $jobsim
            $shortcut.Arguments = 'ignored-for-directory-validation'
            $shortcut.WorkingDirectory = $CodeRoot
            $shortcut.Save()
            Assert-True ((Resolve-JointJobsIMKits $nativeLink).path -ieq $jobsim) '未能读取原生 Windows 文件夹快捷方式'
        } finally {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut)
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcutShell)
        }
        $null = New-Item -ItemType Junction -Path $directoryLink -Target $jobsim
    } else {
        $null = New-Item -ItemType SymbolicLink -Path $directoryLink -Target $jobsim
    }
    Assert-True ((Resolve-JointJobsIMKits $directoryLink).path -ceq $jobsim) '原生目录链接未解析到实际组件目录'
    Write-Fixture $widget '// changed widget'
    Expect-Failure { Resolve-JointJobsIMKits $jobsim } '变更脚本未按摘要拒绝'
    Expect-Failure { Resolve-JointJobsIMKits (Split-Path -Parent $jobsim) } '整项目目录被误认成组件包'
    Expect-Failure { Resolve-JointJobsIMKits (Split-Path -Parent (Split-Path -Parent $CodeRoot)) } '学术目录被误认成独立组件包'
    foreach ($invalid in @('http://example.test','https://example.test/path','https://a@b.test','https://example.test:0','https://example.test:65536')) {
        Expect-Failure { Resolve-JointJobsIMOrigin $invalid } '危险或无效 HTTPS 源站未拒绝'
    }
    Assert-True ((Resolve-JointJobsIMOrigin 'https://example.test/') -ceq 'https://example.test') 'HTTPS 根路径未规范化'
    $state = Join-Path $Fixture 'ready 状态'
    $null = New-Item -ItemType Directory -Path $state
    Protect-Origin $state
    $ready = @{ url='https://127.0.0.1:18443'; caFile=(Join-Path $state 'TLS/ca.crt'); deploymentId=[guid]::NewGuid().ToString('D'); bearer=('a'*40) }
    $readyFile = Join-Path $state 'host-chat-ready.json'
    Write-Fixture $readyFile ($ready | ConvertTo-Json)
    Write-Fixture $ready.caFile 'synthetic certificate'
    $script:ProbeCalls = 0
    $script:ProbedDeployment = $ready.deploymentId
    function Invoke-JointJobsIMProbe([string[]]$Arguments,[string]$Headers='') {
        $script:ProbeCalls++
        if (($Arguments -join ' ') -match ('a'*40)) { throw '令牌泄漏到 curl 参数。' }
        if ($Arguments -notcontains '--cacert') { throw '回环预检未固定本轮 CA。' }
        if ($Arguments[-1] -like '*/api/host-chat') {
            if ($Headers -notlike 'Authorization: Bearer *') { throw '预检缺少私有授权头。' }
            return '204'
        }
        return (@{deploymentId=$script:ProbedDeployment} | ConvertTo-Json)
    }
    Assert-True ((Read-JointJobsIMReady $readyFile).origin -ceq $ready.url -and $script:ProbeCalls -eq 2) '回执与两项回环预检未共同通过'
    $script:ProbedDeployment = [guid]::NewGuid().ToString('D')
    Expect-Failure { Read-JointJobsIMReady $readyFile } '实时 deploymentId 不匹配时未阻断'
    $script:ProbedDeployment = $ready.deploymentId
    $before = $script:ProbeCalls
    Expect-Failure { Read-JointJobsIMReady $state } '目录未被识别为错误回执'
    Assert-True ($before -eq $script:ProbeCalls) '路径不合法仍执行网络预检'
    $ready.caFile = Join-Path $Fixture 'foreign-ca.crt'
    Write-Fixture $readyFile ($ready | ConvertTo-Json)
    Expect-Failure { Read-JointJobsIMReady $readyFile } '外部 CA 路径未阻断'

    # 自动接入验证使用私有文件夹、JobsIM 进程替身及回环探针替身。
    $sourceLauncher = '部署/Windows/【Windows】部署.ps1/【Windows】部署.ps1'
    $pairedSource = Join-Path $Fixture 'JobsIM'
    $directSource = Join-Path $Fixture '同版源码'
    foreach ($source in @($pairedSource,$directSource)) {
        Write-Fixture (Join-Path $source $sourceLauncher) '// fixture launcher'
        Write-Fixture (Join-Path $source '代码/项目代码/后端/Go/go.mod') 'module fixture'
        Write-Fixture (Join-Path $source 'JobsIMKits/Web/JobsIMHostChat.js') '// fixture'
    }
    $script:JointJobsIMKits = $resolved
    Assert-True ((Resolve-JointJobsIMLauncher $JointJobsIMKits) -ceq (Join-Path $pairedSource $sourceLauncher)) '移动组件时未匹配学术工程旁同版源码'
    $script:JointJobsIMKits = [pscustomobject]@{path=(Join-Path $directSource 'JobsIMKits');hash=$resolved.hash}
    Assert-True ((Resolve-JointJobsIMLauncher $JointJobsIMKits) -ceq (Join-Path $directSource $sourceLauncher)) '未优先选择组件所在的同版源码'
    Write-Fixture (Join-Path $directSource 'JobsIMKits/Web/JobsIMHostChat.js') '// changed direct widget'
    Assert-True ((Resolve-JointJobsIMLauncher $JointJobsIMKits) -ceq (Join-Path $pairedSource $sourceLauncher)) '源码版本不匹配仍直接运行'
    Write-Fixture (Join-Path $pairedSource 'JobsIMKits/Web/JobsIMHostChat.js') '// changed paired widget'
    Expect-Failure { Resolve-JointJobsIMLauncher $JointJobsIMKits } '无同版源码时仍可启动'
    Write-Fixture (Join-Path $pairedSource 'JobsIMKits/Web/JobsIMHostChat.js') '// fixture'
    function Select-JointOption([string]$Title,[string[]]$Choices,[switch]$AllowBack) { return ($Choices[0] -split "`t",2)[0] }
    function Confirm-LanAccess { return 'accepted' }
    function Read-AcademicConfigChoice { throw '默认联合调试仍要求额外手工输入。' }
    function Resolve-JointJobsIMEngine { return 'fixture-pwsh.exe' }
    $originalSuccessDisplay = (Get-Command Write-DeploymentSuccess -CommandType Function).ScriptBlock
    function Write-DeploymentSuccess([string]$Text) { Assert-True ($Text -notmatch ('a' * 40)) '连接状态泄漏访问令牌' }
    $scriptsParent = Join-Path $Fixture '本轮私有状态'
    $null = New-Item -ItemType Directory -Path $scriptsParent
    Protect-Origin $scriptsParent
    $processTime = [DateTime]::UtcNow
    $script:HostFixtureStarted = $processTime.ToUniversalTime().Ticks.ToString()
    $script:HostProcess = [pscustomobject]@{Id=12345;HasExited=$false;StartTime=$processTime;ExitCode=0}
    $script:HostProcess | Add-Member -MemberType ScriptMethod -Name Refresh -Value {}
    $script:HostProcess | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    $script:HostedActions = @()
    function Start-OwnedProcess([string]$File,[string[]]$Arguments,[string]$Prefix,[string]$Role) {
        $action = $Arguments[$Arguments.IndexOf('-State') - 1]
        Assert-True ($Role -ceq 'jobsim' -and $File -ceq 'fixture-pwsh.exe' -and $Arguments -contains '-Yes') 'JobsIM 子进程未登记归属或缺少非交互授权参数'
        Assert-True (-not $env:DATABASE_URL -and -not $env:ACADEMIC_DEBUG_DATABASE_URL -and -not $env:ACADEMIC_DEBUG_POSTGRES_ROOT -and
            -not $env:ACADEMIC_DEPLOYMENT_STORAGE -and -not $env:JOBS_IM_HOST_CHAT_TOKEN -and -not $env:SMTP_PASSWORD -and
            $env:JOBS_IM_GO -ceq 'fixture-go.exe') 'JobsIM 子进程未隔离学术数据库和其他凭据，或丢失明确工具路径'
        $script:HostedActions += $action
        if ($action -ceq 'stop') {
            Assert-True ($Arguments -contains '-NoBackup') '配对清理应请求停止并保留调试数据'
            $HostProcess.HasExited = $true
            $HostProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($timeout); return $timeout -eq 20000 }
            return $HostProcess
        }
        $ca = Join-Path $JointJobsIMState 'TLS/ca.crt'
        Write-Fixture $ca 'synthetic certificate'
        Write-Fixture (Join-Path $JointJobsIMState 'host-process.json') (@{pid=$HostProcess.Id;started=$HostFixtureStarted;active=$true} | ConvertTo-Json)
        Write-Fixture (Join-Path $JointJobsIMState 'host-chat-ready.json') (@{url=$ready.url;caFile=$ca;deploymentId=$ProbedDeployment;bearer=('a'*40)} | ConvertTo-Json)
        return $HostProcess
    }
    $fixtureEnv = @{ACADEMIC_JOBSIM_READY_FILE=$null;DATA_DIR=(Join-Path $scriptsParent 'academic');DATABASE_URL='fixture-academic-database';
        ACADEMIC_DEPLOYMENT_STORAGE='registered-isolated';ACADEMIC_DEBUG_POSTGRES_ROOT='fixture-academic-root';ACADEMIC_DEBUG_DATABASE_URL='fixture-explicit-db';
        JOBS_IM_HOST_CHAT_TOKEN='fixture-old-token';SMTP_PASSWORD='fixture-smtp';JOBS_IM_GO='fixture-go.exe';JOBS_IM_BASE_URL=$null;JOBS_IM_CA_FILE=$null}
    $oldEnv = @{}
    try {
        foreach ($key in $fixtureEnv.Keys) {
            $oldEnv[$key] = [Environment]::GetEnvironmentVariable($key,'Process')
            [Environment]::SetEnvironmentVariable($key,$fixtureEnv[$key],'Process')
        }
        Assert-True ((Select-JointDeploymentMode) -ceq 'ready' -and -not $JointDebugReady -and $HostedActions.Count -eq 0) '选择菜单阶段应只定位源码，无额外手工输入或预先启动'
        Connect-JointJobsIM
        Assert-True ($HostedActions.Count -eq 1 -and $HostedActions[0] -ceq 'host-run' -and $env:JOBS_IM_BASE_URL -ceq $ready.url) '未自动接入本轮 JobsIM'
        Assert-True ($env:DATABASE_URL -ceq 'fixture-academic-database' -and $env:SMTP_PASSWORD -ceq 'fixture-smtp' -and
            $env:ACADEMIC_DEBUG_POSTGRES_ROOT -ceq 'fixture-academic-root' -and $env:ACADEMIC_DEBUG_DATABASE_URL -ceq 'fixture-explicit-db' -and
            $env:ACADEMIC_DEPLOYMENT_STORAGE -ceq 'registered-isolated') '启动后学术部署配置未恢复'
        $HostProcess.StartTime = $processTime.AddSeconds(1)
        Expect-Failure { Assert-JointJobsIMChildIdentity } '本轮控制进程身份变更仍信任原回执'
        $HostProcess.StartTime = $processTime
        Stop-OwnedProcesses
        Assert-True (($HostedActions -join ',') -ceq 'host-run,stop' -and -not $OwnJobsIM) '本轮受管 JobsIM 未成对停止'

        $ready.caFile = Join-Path $state 'TLS/ca.crt'
        Write-Fixture $readyFile ($ready | ConvertTo-Json)
        $env:ACADEMIC_JOBSIM_READY_FILE = $readyFile
        Assert-True ((Select-JointDeploymentMode) -ceq 'ready' -and $JointDebugReady -ceq $readyFile) '显式独立回执入口未保留'
        Connect-JointJobsIM
        Stop-OwnedProcesses
        Assert-True (($HostedActions -join ',') -ceq 'host-run,stop') '显式回执对应的独立 JobsIM 被接管'
    } finally {
        foreach ($key in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($key,$oldEnv[$key],'Process') }
        Remove-Item Function:Start-OwnedProcess,Function:Select-JointOption,Function:Confirm-LanAccess,Function:Read-AcademicConfigChoice,Function:Resolve-JointJobsIMEngine -ErrorAction SilentlyContinue
        Set-Item Function:Write-DeploymentSuccess -Value $originalSuccessDisplay
    }

    # 本地假进程只验证实际会话收执及票据，不能发送信号或启动服务。
    $ServerRoot = Join-Path $Fixture '会话交接'
    $lock = Enter-OriginLock $ServerRoot
    try {
        Start-Origin $ServerRoot
        Assert-True (-not (Test-AcademicSessionStop)) '无已登记会话被认为请求停止'
        Register-AcademicSession
        Assert-True (-not (Test-AcademicSessionStop)) '新会话错误继承旧停止标记'
        $processTime = (Get-Process -Id $PID).StartTime
        $script:HandoffFixtureProcess = [pscustomobject]@{ StartTime=$processTime; Waited=$false }
        $script:HandoffFixtureProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($timeout); $this.Waited = $true; return $timeout -eq 120000 }
        $script:HandoffFixtureProcess | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
        function Get-Process { param([int]$Id,$ErrorAction) if ($Id -eq $PID) { $script:HandoffFixtureProcess } }
        $identityFile = Join-Path $ServerRoot '.deployment-state/operation-lock/identity'
        [IO.File]::WriteAllText($identityFile,'wrong-lock')
        Expect-Failure { Request-AcademicSessionHandoff } '身份不符仍接管已有会话'
        Assert-True (-not (Test-AcademicSessionStop) -and -not $script:HandoffFixtureProcess.Waited) '身份不符仍写停止票据'
        [IO.File]::WriteAllText($identityFile,$processTime.ToUniversalTime().Ticks.ToString())
        Request-AcademicSessionHandoff
        Assert-True ((Test-AcademicSessionStop) -and $script:HandoffFixtureProcess.Waited) '有效身份未建立限时停止请求'
        Clear-AcademicSession
        Assert-True (-not (Test-AcademicSessionStop) -and -not (Test-Path -LiteralPath $SessionRecordPath)) '会话退出后票据或记录未收尾'
    } finally {
        Remove-Item Function:Get-Process -ErrorAction SilentlyContinue
        Exit-OriginLock $lock
    }

    # 独立归零使用真实原点和锁，模拟旧入口进程及数据库菜单。
    $resetRoot = New-Fixture '独立归零'
    $resetReceipt = Read-Origin $resetRoot
    $currentTime = [DateTime]::Now
    $startedTicks = $currentTime.ToUniversalTime().Ticks.ToString()
    $serverBinary = Join-Path $resetRoot '.runtime/bin/server.exe'
    $script:resetFixtureEvents = [Collections.Generic.List[string]]::new()
    $script:resetFixtureBackend = [pscustomobject]@{
        Id=151862; StartTime=$currentTime; Path=$serverBinary; Handle=1; HasExited=$false
    }
    $script:resetFixtureReusedPid = [pscustomobject]@{
        Id=151863; StartTime=$currentTime.AddMinutes(1); Path=$serverBinary; Handle=1; HasExited=$false
    }
    $script:resetFixtureWrapper = [pscustomobject]@{ StartTime=$currentTime.AddMinutes(-1); Root=$resetRoot }
    $script:resetFixtureWrapper | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {
        param($timeout)
        if ($timeout -ne 120000 -or -not $script:resetFixtureBackend.HasExited) { return $false }
        $operationLock = Join-Path $this.Root '.deployment-state/operation-lock'
        Remove-Item -LiteralPath (Join-Path $operationLock 'pid'),(Join-Path $operationLock 'identity')
        Remove-Item -LiteralPath $operationLock
        $script:resetFixtureEvents.Add('wrapper-exit')
        return $true
    }
    $script:resetFixtureWrapper | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    $oldPidFile = Join-Path $resetRoot '.deployment-state/operation-lock/pid'
    $oldIdentityFile = Join-Path $resetRoot '.deployment-state/operation-lock/identity'
    Write-Fixture $oldPidFile '151865'
    Write-Fixture $oldIdentityFile ($script:resetFixtureWrapper.StartTime.ToUniversalTime().Ticks.ToString())
    foreach ($fake in @($script:resetFixtureBackend,$script:resetFixtureReusedPid)) {
        $fake | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($timeout); return $this.HasExited -and $timeout -eq 5000 }
        $fake | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    }
    $resetReceipt.processes = @(
        [pscustomobject]@{ pid=151862; started=$startedTicks; path=$serverBinary; role='service' },
        [pscustomobject]@{ pid=151863; started=$startedTicks; path=$serverBinary; role='service' },
        [pscustomobject]@{ pid=151864; started=$startedTicks; path='unrelated-program.exe'; role='jobsim' }
    )
    Save-Origin $resetRoot $resetReceipt
    $originalGetProcess = Get-Command Get-Process -CommandType Cmdlet
    function Get-Process {
        param([int]$Id,[string]$ErrorAction = 'Continue')
        switch ($Id) {
            151862 { if (-not $script:resetFixtureBackend.HasExited) { $script:resetFixtureBackend }; return }
            151863 { $script:resetFixtureReusedPid; return }
            151864 { throw '归零不应查询其他程序' }
            151865 { $script:resetFixtureWrapper; return }
            default { & $originalGetProcess -Id $Id -ErrorAction $ErrorAction }
        }
    }
    function Stop-Process {
        param($InputObject,[string]$ErrorAction)
        if ($InputObject -ne $script:resetFixtureBackend) { throw '归零停止了未核验进程' }
        $InputObject.HasExited = $true
        $script:resetFixtureEvents.Add('stop')
    }
    function Invoke-AcademicDatabaseReset {
        if ($args.Count -ne 0) { throw '独立归零错误使用内嵌预期后端' }
        $pidFile = Join-Path $resetRoot '.deployment-state/operation-lock/pid'
        if ([IO.File]::ReadAllText($pidFile).Trim() -cne $PID.ToString()) { throw '归零菜单没有持有原点锁' }
        $script:resetFixtureEvents.Add('menu')
        return 130
    }
    try {
        $entryText = (Get-Command Invoke-IndependentDatabaseReset).Definition
        $confirmation = $entryText.IndexOf('Read-JobsEnterChoiceHost')
        Assert-True ($confirmation -ge 0 -and $confirmation -lt $entryText.IndexOf('Invoke-ConfirmedDatabaseReset')) '读取停止确认前进入独立归零'
        Write-Fixture $oldIdentityFile '1'
        Expect-Failure { Invoke-ConfirmedDatabaseReset $resetRoot } '旧部署锁身份不符时仍继续归零'
        Assert-True (-not $script:resetFixtureBackend.HasExited -and $script:resetFixtureEvents.Count -eq 0) '旧部署锁身份不符时仍停止后端'
        Write-Fixture $oldIdentityFile ($script:resetFixtureWrapper.StartTime.ToUniversalTime().Ticks.ToString())
        Assert-True ((Invoke-ConfirmedDatabaseReset $resetRoot) -eq 130) '独立归零未返回菜单取消状态'
        Assert-True (($script:resetFixtureEvents -join ',') -ceq 'stop,wrapper-exit,menu') '独立归零未在菜单前精确停止后端并等待旧部署释放锁'
        Assert-True (-not $script:resetFixtureReusedPid.HasExited) '归零停止了重用 PID 的程序'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $resetRoot '.deployment-state/operation-lock'))) '独立归零取消后未释放操作锁'
        $foreignMarker = Join-Path $resetRoot 'data/.server-lock'
        Write-Fixture $foreignMarker 'unknown-lock'
        Expect-Failure { Invoke-ConfirmedDatabaseReset $resetRoot } '未知数据锁未阻止打开归零菜单'
        Assert-True (([IO.File]::ReadAllText($foreignMarker) -ceq 'unknown-lock') -and
            (($script:resetFixtureEvents -join ',') -ceq 'stop,wrapper-exit,menu')) '未知锁被更改或仍打开了归零菜单'
    } finally {
        Remove-Item Function:Get-Process,Function:Stop-Process,Function:Invoke-AcademicDatabaseReset -ErrorAction SilentlyContinue
    }

    # 用实际部署 Main 和模式选择取消流程，替换取得锁与真实部署等副作用。
    & {
        foreach ($name in @('Main','Find-ExistingDeploymentFzf','Select-DeploymentMode','New-JointDebugPassword')) {
            $definition = $entryAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name },$true)
            if (-not $definition) { throw "找不到部署函数：$name" }
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $Standalone = $true; $Check = $false; $Plan = $false
        $DeployRoot = Join-Path $Fixture 'mode-cancel-deploy'
        $ServerRoot = Join-Path $Fixture 'mode-cancel-existing'
        $cache = Join-Path $Fixture 'mode-cancel-cache'
        $cacheTool = Join-Path $cache '.tools/fzf/windows-amd64/0.75.0/fzf.exe'
        $pointer = Join-Path (Get-OriginLocation $ServerRoot) 'dependency-cache-root.txt'
        Write-Fixture (Join-Path $DeployRoot 'Windows/database-reset.ps1') ''
        Write-Fixture $pointer $cache
        Write-Fixture $cacheTool 'fixture selector'
        $row = [pscustomobject]@{ path='.tools/fzf/windows-amd64/0.75.0/fzf.exe'; hash=(Get-FileHash -LiteralPath $cacheTool).Hash }
        $cacheOrigin = [pscustomobject]@{ status='deployed'; after=@($row) }
        $events = [Collections.Generic.List[string]]::new()
        $selectResult = 'cancel'
        $publishResult = 'cancel'
        function Get-ToolArchitecture { 'amd64' }
        function Get-Command { }
        function Get-DependencyCacheRoot { $cache }
        function Read-Origin([string]$Root) { if ($Root -eq $cache) { $cacheOrigin } else { $true } }
        function Test-LocalTool([string]$Name,[string]$Path) { $Name -eq 'fzf' -and $Path -eq $cacheTool }
        function Show-Intro { }
        function Test-Source { }
        function Read-AcademicResetPreference { $events.Add('preference'); return $false }
        function Ensure-LocalTool { $events.Add('bootstrap'); return $cacheTool }
        function Select-DeploymentOption([string]$Selector,[string]$Prompt) {
            if ($Selector -cne $cacheTool) { throw '部署模式未使用同一个已核验的 fzf' }
            if ($Prompt -eq '本地访问范围') { $events.Add('scope'); return 'quick' }
            $events.Add('mode')
            if ($selectResult -eq 'cancel') { throw [OperationCanceledException]::new('fixture mode cancel') }
            if ($selectResult -eq 'empty') { return $null }
            return 'local'
        }
        function Read-JobsEnterChoiceHost { $events.Add('publish'); return $publishResult }
        function Write-TerminalLifetimeNotice { $events.Add('notice') }
        function Request-AcademicSessionHandoff { $events.Add('handoff') }
        function Enter-OriginLock { $events.Add('lock') }
        function Start-Origin { $events.Add('origin') }
        function Initialize-Runtime { $events.Add('runtime') }
        function Ensure-Go { $events.Add('go'); throw 'fixture follows selected mode' }
        function Stop-OwnedProcesses { }
        function Clear-DebugTls { }
        function Expire-AccessQr { }
        function Stop-Transcript { }
        function Complete-Origin { }
        function Clear-AcademicSession { }
        function Exit-OriginLock { }

        Assert-True ((Find-ExistingDeploymentFzf) -ceq $cacheTool) '已有部署无法鉴别已封存的项目外 fzf'
        $row.hash = '0' * 64
        Expect-Failure { Find-ExistingDeploymentFzf } '项目外 fzf 摘要变化后仍被采用'
        $cacheOrigin.status = 'deploying'; $cacheOrigin.after = @()
        Assert-True ((Find-ExistingDeploymentFzf) -ceq $cacheTool) '首次正在运行的会话无法复用本轮项目外 fzf'
        foreach ($selectResult in @('cancel','empty')) {
            $events.Clear()
            Expect-Failure { Main } '已有部署的选择取消或空结果仍继续'
            Assert-True (($events -join ',') -ceq 'mode') '取消模式后仍接管旧进程、取得操作锁或写入运行目录'
        }
        $selectResult = 'local'; $events.Clear()
        Expect-Failure { Main } '取消公网发布后仍继续部署'
        Assert-True (($events -join ',') -ceq 'mode,scope,publish') '公网确认在交接旧部署之后'
        $publishResult = ''; $events.Clear()
        Expect-Failure { Main } '夹具未到达已确认部署的构建阶段'
        Assert-True (($events -join ',') -ceq 'mode,scope,publish,preference,handoff,lock,origin,runtime,notice,go') '确认后未保持原交接流程或重复询问部署模式'

        $ServerRoot = Join-Path $Fixture 'mode-cancel-first'; $events.Clear()
        Expect-Failure { Main } '夹具未到达首次部署的构建阶段'
        Assert-True (($events -join ',') -ceq 'preference,handoff,lock,origin,runtime,bootstrap,mode,scope,publish,notice,go') '首次部署的 fzf 准备顺序变化'
        Assert-True ((New-JointDebugPassword) -cmatch '^[a-f0-9]{24}$') '联合调试密码长度变化'
        Assert-True ((New-JointDebugPassword 18) -cmatch '^[a-f0-9]{36}$') '临时公网 Demo 密码长度或格式不正确'
    }

    $notices = @($entryAst.FindAll({param($node) $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Write-TerminalLifetimeNotice'},$true))
    Assert-True ($notices.Count -eq 1) '关窗提醒应当只有一处调用'

    # 从入口运行到本机后端创建点，不启动真实服务、不读取部署数据。
    & {
        foreach ($name in @('Invoke-DeploymentSession','Start-AcademicBackend','New-JointDebugPassword','Test-JointDebugMode')) {
            $definition = $entryAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name },$true)
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        # 仅在夹具副本模拟未重定向终端，将展示输出留在进程内存中。
        $display = $entryAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Write-DebugAccount' },$true)
        $fixtureCode = $display.Extent.Text.Replace('[Console]::IsOutputRedirected','$false').Replace('[Console]::WriteLine','$rendered.Add')
        . ([scriptblock]::Create($fixtureCode))
        $rendered = New-Object Collections.Generic.List[string]
        $ServerRoot = Join-Path $Fixture '预填隔离'
        $keys = @('ACADEMIC_DEPLOYMENT_ADMIN_PREFILL','ACADEMIC_DEBUG_ADMIN_PREFILL_KEY','ADMIN_PASSWORD','DEMO_CUSTOMER_PASSWORD')
        $before = @{}
        foreach ($key in $keys) { $before[$key] = [Environment]::GetEnvironmentVariable($key,'Process') }
        $state = @{ Fail=$false; Seen=@() }
        function Main {
            Assert-True (-not $env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL -and -not $env:ACADEMIC_DEBUG_ADMIN_PREFILL_KEY) '预填授权进入选择器或 JobsIM 的启动环境'
            Start-AcademicBackend 'fixture'
            Assert-True (-not $env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL -and $env:ADMIN_PASSWORD -ceq 'fixture-admin' -and
                $env:DEMO_CUSTOMER_PASSWORD -ceq 'fixture-customer') '启动后未收回本轮预填授权或临时密码'
            $rendered.Clear()
            Write-DebugAccount 'client'
            Write-DebugAccount 'admin'
            if ($DeployMode -eq 'lan' -or (Test-JointDebugMode)) {
                $buyer = if ($DeployMode -eq 'lan') { $script:LanCustomerPassword } else { $env:DEMO_CUSTOMER_PASSWORD }
                $admin = if ($DeployMode -eq 'lan') { $script:LanAdminPassword } else { $env:ADMIN_PASSWORD }
                Assert-True (($rendered -join '|') -ceq "【付款人】|账户：customer|密码：$buyer|【协调人员】|账户：admin|密码：$admin") '调试角色、账户和密码未按端分行显示'
            } else { Assert-True ($rendered.Count -eq 0) '非调试模式显示了角色凭据' }
        }
        function Start-OwnedProcess($File,$Arguments,$Prefix) {
            $enabled = $DeployMode -in @('integration-lan','integration-tunnel','lan','local','private')
            Assert-True (($env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL -ceq '1') -eq $enabled -and -not $env:ACADEMIC_DEBUG_ADMIN_PREFILL_KEY) '预填开关越界或沿用外部密钥'
            if ($DeployMode -eq 'lan') {
                Assert-True ($env:ADMIN_PASSWORD -cmatch '^[a-f0-9]{32}$' -and $env:ADMIN_PASSWORD -ceq $script:LanAdminPassword -and
                    $env:ADMIN_PASSWORD -cne $env:DEMO_CUSTOMER_PASSWORD -and $state.Seen -notcontains $env:ADMIN_PASSWORD) '单项目局域网管理员密码未独立随机生成'
                Assert-True ($env:DEMO_CUSTOMER_PASSWORD -cmatch '^[a-f0-9]{32}$' -and $env:DEMO_CUSTOMER_PASSWORD -ceq $script:LanCustomerPassword -and
                    $state.Seen -notcontains $env:DEMO_CUSTOMER_PASSWORD) '单项目局域网付款人密码未独立随机生成'
                $state.Seen += @($env:ADMIN_PASSWORD,$env:DEMO_CUSTOMER_PASSWORD)
            } else { Assert-True ($env:ADMIN_PASSWORD -ceq 'fixture-admin') '非单项目局域网模式更改了管理员密码' }
            if ($state.Fail) { throw 'fixture failure' }
        }
        try {
            $env:ADMIN_PASSWORD = 'fixture-admin'
            $env:DEMO_CUSTOMER_PASSWORD = 'fixture-customer'
            $env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL = '1'
            $env:ACADEMIC_DEBUG_ADMIN_PREFILL_KEY = ('b' * 64)
            foreach ($DeployMode in @('integration-lan','integration-tunnel','private','local','lan','lan','server','online')) {
                Invoke-DeploymentSession
                Assert-True (-not $script:LanAdminPassword -and -not $script:LanCustomerPassword -and $env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL -ceq '1' -and
                    $env:ACADEMIC_DEBUG_ADMIN_PREFILL_KEY -ceq ('b' * 64)) '正常结束未恢复原环境'
            }
            $DeployMode = 'lan'
            $state.Fail = $true
            Expect-Failure { Invoke-DeploymentSession } '夹具应模拟后端启动失败'
            Assert-True (-not $script:LanAdminPassword -and -not $script:LanCustomerPassword -and $env:ADMIN_PASSWORD -ceq 'fixture-admin' -and
                $env:DEMO_CUSTOMER_PASSWORD -ceq 'fixture-customer' -and $env:ACADEMIC_DEBUG_ADMIN_PREFILL_KEY -ceq ('b' * 64) -and $env:ACADEMIC_DEPLOYMENT_ADMIN_PREFILL -ceq '1') '后端启动失败未恢复原环境'
        } finally {
            foreach ($key in $keys) { [Environment]::SetEnvironmentVariable($key,$before[$key],'Process') }
        }
    }

    # 仅替换连接器、外部 HTTPS 和菜单输入，运行真实倒计时、重建与回环选择。
    & {
        foreach ($name in @('Start-LocalTunnel','Start-QuickConnector','Stop-QuickConnector','Select-TunnelRecovery',
            'Wait-TunnelReady','Update-TunnelCountdown','Get-TunnelCandidate','Test-TunnelHostRunning',
            'Get-TunnelBrowserRoutes','Get-VerifiedLoopbackUrl','Show-DeploymentAccess','New-AccessQrPage',
            'Invoke-AccessQrTool','Write-DeploymentUrls','Open-DeploymentPages','Start-LocalDebug')) {
            $definition = $entryAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name },$true)
            if (-not $definition) { throw "找不到部署函数：$name" }
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $ServerRoot = Join-Path $Fixture '穿透 和本机'
        $LogFile = Join-Path $ServerRoot '.runtime/logs/deploy.log'
        $DebugTlsDirectory = Join-Path $ServerRoot 'session'
        $DebugCaDirectory = Join-Path $ServerRoot 'root'
        $CloudflaredExe = 'fixture'
        $LocalUrl = 'https://192.168.77.42:8180'
        $state = @{ Interactive=$true; Action='wait'; Stop=$false; Servers=0; Connectors=0; Finals=0; Probes=0; Menus=0 }
        $DeployMode = 'integration-tunnel'
        $OwnServer = [pscustomobject]@{ HasExited=$false; ExitCode=0 }
        $OwnServer | Add-Member ScriptMethod WaitForExit { return $true }
        $OwnJobsIM = $null
        $script:OwnTunnel = $null
        $events = [Collections.Generic.List[string]]::new()
        function Test-AcademicSessionStop { return $state.Stop }
        function Start-HealthyLocalServer { $state.Servers++ }
        function Start-OwnedProcess([string]$File,[string[]]$Arguments,[string]$Prefix) {
            Assert-True (-not $OwnTunnel -and -not $env:TUNNEL_START_TIMEOUT) '旧隧道未停止或子进程继承了 TUNNEL 配置'
            Assert-True (($Arguments -join ' ') -match '--protocol http2 .*--origin-ca-pool .*--origin-server-name localhost') 'Tunnel 传输协议或证书校验错误'
            $state.Connectors++
            $events.Add("start:$Prefix")
            Write-Fixture "$Prefix.stdout.log" ''
            Write-Fixture "$Prefix.stderr.log" ("https://fixture-" + $state.Connectors + ".trycloudflare.com`n")
            $process = [pscustomobject]@{ HasExited=$false }
            $process | Add-Member ScriptMethod WaitForExit {
                param([int]$Delay)
                if (-not $this.HasExited) { Start-Sleep -Milliseconds $Delay }
                return $this.HasExited
            }
            $process | Add-Member ScriptMethod Dispose { }
            return $process
        }
        function Stop-Process($InputObject) {
            Assert-True ([object]::ReferenceEquals($OwnTunnel,$InputObject)) '试图停止其它进程'
            $events.Add('stop')
            $InputObject.HasExited = $true
        }
        function Test-TunnelBrowserRoutes($Url,$Round) {
            $state.Probes++
            if ($Round.Final) {
                $state.Finals++
                $events.Add("final:$Url")
            }
            return ($state.Connectors -eq 2 -and $Round.Final)
        }
        function Test-TunnelRecoveryConsole { return $state.Interactive }
        function Read-DeploymentBrowserChoice($Choices,$Fallback) {
            $state.Menus++
            $state.Options = $Choices -join '|'
            if ($state.Action -eq 'interrupt') { throw [OperationCanceledException]::new('中断') }
            if ($state.Action -eq 'error') { throw 'fzf 失败' }
            if ($state.Menus -eq 2) { return 'retry' }
            return $state.Action
        }
        function Show-TunnelAccess($Url) { $events.Add("public:$Url"); $state.Stop = $true }
        function Expire-AccessQr { $events.Add('expired') }
        function Test-LocalHttps($Route,$Timeout,$BaseUrl) {
            $events.Add("check:$BaseUrl$Route")
            return ($Route -ne $state.FailRoute)
        }
        function Write-AccessUrl($Label,$Url) { $events.Add("link:$Url"); Write-Host $Label; Write-Host $Url }
        function Write-DebugAccount($Route) { }
        function Show-LocalDebugTrust { $events.Add('ca') }
        function Start-Process($FilePath) { $events.Add("open:$FilePath") }
        function Prepare-TunnelDependency { $events.Add('prepare') }
        function Write-TerminalLifetimeNotice { }
        function Show-DeploymentBrowserChoice($Url) { $events.Add("menu:$Url") }
        $savedTimeout = $env:TUNNEL_START_TIMEOUT
        $savedAdmin = $env:ADMIN_STATIC_DIR
        $savedAdminPassword = $env:ADMIN_PASSWORD
        $savedCustomerPassword = $env:DEMO_CUSTOMER_PASSWORD
        try {
            $env:TUNNEL_START_TIMEOUT = '1'
            Write-Fixture $LogFile ''
            $captured = (Start-LocalTunnel 6>&1 3>&1 | Out-String)
            Assert-True ($state.Servers -eq 1 -and $state.Connectors -eq 2 -and $state.Menus -eq 2) '续等或重建时重复启动后端、丢失菜单或重用了旧隧道'
            Assert-True ($state.Finals -eq 3 -and $state.Probes -ge 6 -and $captured.Contains('倒计时结束')) '倒计时结束没有复检当前域名或复检成功后仍弹出菜单'
            Assert-True (($events -join '|') -match 'final:https://fixture-1\.trycloudflare\.com\|final:https://fixture-1\.trycloudflare\.com\|stop\|start:.*\.tunnel-2\|final:https://fixture-2\.trycloudflare\.com\|public:https://fixture-2\.trycloudflare\.com\|expired$') '续等丢失原域名、重建使用旧日志或二维码未失效'
            Assert-True ($state.Options -match '^wait\t.*\|retry\t.*\|fallback\t退回局域网部署$' -and $env:TUNNEL_START_TIMEOUT -eq '1') '存活进程选择项或环境恢复有误'
            $state.Action = 'interrupt'
            try { Select-TunnelRecovery; throw 'Ctrl+C 没有中断部署' } catch [OperationCanceledException] { $script:Count++ }
            foreach ($action in @('skip','','error','unexpected')) {
                $state.Action = $action
                try { Select-TunnelRecovery; throw '取消、空结果或错误未中止' } catch [OperationCanceledException] { $script:Count++ }
            }
            $OwnTunnel.HasExited = $true
            $state.Action = 'wait'
            $DeployMode = 'local'
            try { Select-TunnelRecovery; throw '已退出进程仍允许续等' } catch [OperationCanceledException] { $script:Count++ }
            $state.Action = 'fallback'
            Assert-True ((Select-TunnelRecovery) -ceq 'fallback' -and $state.Options -match '^retry\t[^|]+\|fallback\t退回本机部署$') '连接器已退出时，默认应重建，退回须明确选择'
            $state.Interactive = $false
            try { Select-TunnelRecovery; throw '无交互默认退回本机' } catch [OperationCanceledException] { $script:Count++ }
            Stop-QuickConnector
            $state.Stop = $false
            $events.Clear()
            $CloudflaredExe = ''
            $base = 'https://127.0.0.1:8180'
            $LocalUrl = $base
            try { Start-LocalTunnel; throw '连接器缺失且无交互时继续了部署' } catch [OperationCanceledException] { $script:Count++ }
            Assert-True ($events.Count -eq 0) '连接器缺失且无交互时发布了本地地址'
            $state.Interactive = $true
            Start-LocalTunnel
            Assert-True ($events.Contains('ca') -and $events.Contains("menu:$LocalUrl")) '未执行明确选择的本机回退'
            $DeployMode = 'lan'
            $LocalUrl = 'https://192.168.77.42:8180'
            $env:ADMIN_STATIC_DIR = Join-Path $ServerRoot 'admin'
            Write-Fixture (Join-Path $env:ADMIN_STATIC_DIR 'index.html') 'admin'
            Write-Fixture (Join-Path $DebugTlsDirectory 'loopback.pem') 'fixture'
            $events.Clear()
            $script:QrReady = $true
            $QrOutput = Join-Path $ServerRoot '扫码 入口'
            $QrBinary = 'Invoke-QrFixture'
            $env:ADMIN_PASSWORD = 'fixture-admin'
            $env:DEMO_CUSTOMER_PASSWORD = 'fixture-customer'
            $fixturePage = 'file:///C:/扫码%20入口/index.html'
            function Invoke-QrFixture {
                Assert-True (-not $env:ADMIN_PASSWORD -and -not $env:DEMO_CUSTOMER_PASSWORD) '二维码工具继承了调试密码'
                $state.QrArgs = $args
                $events.Add('qr')
                $script:LASTEXITCODE = 0
                if ($state.QrFailure) { $script:LASTEXITCODE = 1; return }
                Write-Fixture (Join-Path $QrOutput 'index.html') 'fixture page'
                return $fixturePage
            }
            $savedEncoding = [Console]::OutputEncoding.CodePage
            $lan = (Start-LocalDebug -ExistingServer 6>&1 | Out-String)
            Assert-True (($events -join '|').Contains("check:$base/healthz|check:$base/client/|check:$base/admin/|qr")) '回环入口未先验证健康、用户页及管理页'
            Assert-True (($events -join '|').Contains("link:$base/client/|link:$fixturePage#entry-1|link:$base/admin/|link:$fixturePage#entry-2|link:$LocalUrl/api/v1|menu:$base")) '局域网电脑、手机入口或菜单未按端分组'
            Assert-True ($state.QrArgs -contains '--terminal-parts' -and $state.QrArgs -contains '--lan-browser' -and
                $state.QrArgs -contains "用户端|$LocalUrl/client/" -and $state.QrArgs -contains "管理端|$LocalUrl/admin/") '二维码没有保留两端的手机地址或指定电脑入口'
            Assert-True ([Console]::OutputEncoding.CodePage -eq $savedEncoding -and -not $lan.Contains("$LocalUrl/admin/")) '二维码页改变了控制台编码或重复显示可点击的手机地址'
            Assert-True ($env:ADMIN_PASSWORD -ceq 'fixture-admin' -and $env:DEMO_CUSTOMER_PASSWORD -ceq 'fixture-customer' -and
                $lan -notmatch 'fixture-(admin|customer)') '生成二维码后未恢复凭据或在日志中输出了密码'
            $events.Clear()
            $state.FailRoute = '/admin/'
            $phoneOnly = (Start-LocalDebug -ExistingServer 3>$null 6>&1 | Out-String)
            Assert-True (-not ($events -match '^menu:|^qr|^link:https://127') -and $phoneOnly.Contains('192.168.77.42:8180/client/') -and
                -not $phoneOnly.Contains("$LocalUrl/client/")) '回环校验失败时应保留手机地址，跳过电脑链接和二维码页'
            $state.FailRoute = $null

            & {
                # 保留真实展示流程，只用可辨识的占位行代替控制台专属凭据。
                $definition = $entryAst.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Show-TunnelAccess' },$true)
                . ([scriptblock]::Create($definition.Extent.Text))
                function Write-DebugAccount($Route) { Write-Host "account:$Route" }
                $flutter = Join-Path $CodeRoot '前端/移动端/Flutter/lib'
                Write-Fixture (Join-Path $flutter 'main.dart') ''
                Write-Fixture (Join-Path $flutter 'main_coordinator.dart') ''
                $events.Clear()
                $DeployMode = 'integration-tunnel'
                $state.Action = 'skip'
                try { Start-LocalTunnel; throw '联合调试取消后继续部署' } catch [OperationCanceledException] { $script:Count++ }
                Assert-True ($events.Count -eq 0) '联合调试取消时发布了本地入口'
                $state.Action = 'fallback'
                $joint = (Start-LocalTunnel 6>&1 | Out-String)
                Assert-True ($events.Contains('ca') -and $events.Contains('qr') -and $events.Contains("menu:$base")) '明确回退后手机和电脑入口错误'
                $order = '(?s)用户端.*?/client/.*?#entry-1.*?account:client.*?lib/main\.dart.*?管理端.*?/admin/.*?#entry-2.*?account:admin.*?lib/main_coordinator\.dart'
                Assert-True ($joint -match $order -and ([regex]::Matches($joint,'Flutter 工程')).Count -eq 1) '联合调试回退时两端入口、账号或 Flutter 命令错位'
                $events.Clear()
                $public = 'https://public-fixture.trycloudflare.com'
                $published = (Show-TunnelAccess $public 6>&1 | Out-String)
                Assert-True ($published -match $order -and -not $published.Contains($LocalUrl) -and -not $published.Contains($base) -and
                    ($events -join '|').EndsWith("link:$public/client/|link:$fixturePage#entry-1|link:$public/admin/|link:$fixturePage#entry-2|menu:$public")) '穿透分组错位或仍展示了同网、回环地址'
                Assert-True ($state.QrArgs -notcontains '--lan-browser' -and $state.QrArgs -contains "用户端|$public/client/" -and
                    -not (($state.QrArgs -join ' ') -match 'account:|password|academic-(admin|customer)')) '公网二维码带有账号、票据或指定了电脑入口'
                $events.Clear()
                Open-DeploymentPages $public both -LocalPrefill
                Assert-True (($events -join '|') -ceq "check:$base/healthz|check:$base/client/|check:$base/admin/|open:$base/client/|open:$base/admin/") '两端预填应共用已验证的本机入口'
                $events.Clear()
                Open-DeploymentPages $public client
                Assert-True (($events -join '|') -ceq "open:$public/client/") '手动登录的公网用户页不应替换为回环入口'
                $events.Clear()
                Open-DeploymentPages $public admin -LocalPrefill
                Assert-True (($events -join '|') -ceq "check:$base/healthz|check:$base/client/|check:$base/admin/|open:$base/admin/") '本轮预填未用经过校验的本机管理页'
                $events.Clear()
                Open-DeploymentPages $public admin
                Assert-True (($events -join '|') -ceq "open:$public/admin/") '未选择预填时不应更换公网入口'
                $events.Clear()
                $state.FailRoute = '/admin/'
                Open-DeploymentPages $public admin -LocalPrefill 3>$null
                Assert-True (-not ($events -match '^open:')) '回环核验失败仍打开了管理页'
                $state.FailRoute = $null
                $events.Clear()
                $DeployMode = 'local'
                $LocalUrl = $base
                Open-DeploymentPages $public admin
                Assert-True (($events -join '|') -ceq "open:$public/admin/") '单项目隔离演示应使用已核验的公网管理页'
                $events.Clear()
                $DeployMode = 'online'
                Open-DeploymentPages $public admin
                Assert-True (($events -join '|') -ceq "open:$public/admin/") '线上管理端不应切换至回环'
            }

            $state.QrFailure = $true
            $fallback = (Show-DeploymentAccess $LocalUrl '局域网' -LanBrowser -LoopbackUrl $base 6>&1 | Out-String)
            Assert-True ($fallback.Contains('二维码未生成') -and -not $fallback.Contains('#entry-') -and
                $fallback -match '(?s)用户端.*?127\.0\.0\.1:8180/client/.*?192\.168\.77\.42:8180/client/.*?管理端.*?127\.0\.0\.1:8180/admin/.*?192\.168\.77\.42:8180/admin/' -and
                [Console]::OutputEncoding.CodePage -eq $savedEncoding) '二维码失败未保持两端分组、清理旧链接或恢复编码'
            Assert-True ($env:ADMIN_PASSWORD -ceq 'fixture-admin' -and $env:DEMO_CUSTOMER_PASSWORD -ceq 'fixture-customer') '二维码失败未恢复本轮凭据'
            $state.QrFailure = $false
            $env:ADMIN_STATIC_DIR = ''
            $clientOnly = (Show-DeploymentAccess $LocalUrl '局域网' -LanBrowser -LoopbackUrl $base 6>&1 | Out-String)
            Assert-True ($clientOnly.Contains('#entry-1') -and -not $clientOnly.Contains('#entry-2') -and
                $clientOnly.Contains('管理端页面尚未构建') -and -not ($state.QrArgs -match '/admin/')) '缺少管理端仍显示了管理端二维码'
            $script:QrReady = $false
            $noQr = (Show-DeploymentAccess $LocalUrl '局域网' -LanBrowser -LoopbackUrl $base 6>&1 | Out-String)
            Assert-True ($noQr.Contains('192.168.77.42:8180/client/') -and -not $noQr.Contains($LocalUrl)) '无二维码时未提供手机专用地址'
        } finally {
            $env:TUNNEL_START_TIMEOUT = $savedTimeout
            $env:ADMIN_STATIC_DIR = $savedAdmin
            $env:ADMIN_PASSWORD = $savedAdminPassword
            $env:DEMO_CUSTOMER_PASSWORD = $savedCustomerPassword
            $script:OwnTunnel = $null
        }
    }

    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $ProjectRoot '部署/Windows') -Recurse -File | Where-Object Extension -in @('.ps1','.psm1')) {
        $errors = $null; $tokens = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
        Assert-True (-not $errors) ('语法错误：' + $file.Name)
    }
    Write-Host ("通过：$Count 项Windows隔离断言；未进行Windows原生桌面/ACL/实库部署验收。")
} finally {
    if (Test-Path -LiteralPath $Fixture) { Remove-Item -LiteralPath $Fixture -Recurse -Force }
}

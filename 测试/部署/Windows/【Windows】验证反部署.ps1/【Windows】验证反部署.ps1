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
    Assert-True ($deploymentBlock -ceq $undeploymentBlock) '部署与反部署生命周期实现不一致'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot '部署/Windows/DeploymentState.psm1'))) '交付仍依赖旧生命周期模块'
    . ([scriptblock]::Create($deploymentBlock))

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
    foreach ($functionName in @('Resolve-JointJobsIMProject','Resolve-JointJobsIMOrigin','Assert-JointJobsIMHost','Assert-JointJobsIMPrivateFile','Assert-JointJobsIMProcessReceipt','Read-JointJobsIMReady','Initialize-JointProcessJob','Request-AcademicSessionHandoff','Register-AcademicSession','Test-AcademicSessionStop','Clear-AcademicSession')) {
        $nodes = @($entryAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName},$true))
        Assert-True ($nodes.Count -eq 1) "联合函数缺失或重复：$functionName"
        . ([scriptblock]::Create($nodes[0].Extent.Text))
    }
    Initialize-JointProcessJob
    Assert-True ($null -ne ('AcademicDeploymentJob' -as [type])) 'Windows Job 控制桥编译失败'
    $CodeRoot = Join-Path $Fixture 'Academic/代码/项目代码'
    foreach ($layout in @(
        @{ name='现行'; source='代码/项目代码'; web='项目代码/Web' },
        @{ name='迁移前'; source='代码/项目代码'; web='前端/Web' },
        @{ name='旧源码根'; source='代码'; web='前端/Web' }
    )) {
        $jobsim = Join-Path $Fixture ("别的 独立 JobsIM ! [%] 具'名 " + $layout.name)
        $entry = Join-Path $jobsim '部署/Windows/Deployment/【Windows】部署.ps1/【Windows】部署.ps1'
        $module = Join-Path $jobsim ($layout.source + '/后端/Go/go.mod')
        $widget = Join-Path $jobsim ($layout.source + '/' + $layout.web + '/Public/JobsIMHostChat.js')
        Write-Fixture $entry '# fixture'
        Write-Fixture $module 'module jobsim/backend'
        Write-Fixture $widget '// fixture'
        $resolved = Resolve-JointJobsIMProject ('"' + $jobsim + '"')
        Assert-True ($resolved.path -ceq $jobsim -and $resolved.entry -ceq $entry) ("无法解析 JobsIM 布局：" + $layout.name)
        if ($layout.name -ceq '现行') {
            Remove-Item -LiteralPath $widget
            Write-Fixture (Join-Path $jobsim '代码/项目代码/前端/Web/Public/JobsIMHostChat.js') '// stale fixture'
            Expect-Failure { Resolve-JointJobsIMProject $jobsim } '现行 Web 目录不完整时错误采用了旧组件'
        }
    }
    Expect-Failure { Resolve-JointJobsIMProject (Split-Path -Parent (Split-Path -Parent $CodeRoot)) } '学术目录被错误识别为独立 JobsIM'
    foreach ($invalid in @('http://example.test','https://example.test/path','https://a@b.test','https://example.test:0','https://example.test:65536')) {
        Expect-Failure { Resolve-JointJobsIMOrigin $invalid } '危险或无效 HTTPS 源站未拒绝'
    }
    Assert-True ((Resolve-JointJobsIMOrigin 'https://example.test/') -ceq 'https://example.test') 'HTTPS 根路径未规范化'
    $state = Join-Path $Fixture 'ready 状态'
    $null = New-Item -ItemType Directory -Path $state
    Protect-Origin $state
    $started = [DateTime]::UtcNow
    $child = [pscustomobject]@{ Id=12003; StartTime=$started }
    $session = @{ active=$true; pid=$child.Id; started=$started.Ticks.ToString() }
    $ready = @{ url='https://127.0.0.1:18443'; caFile=(Join-Path $state 'TLS/ca.crt'); deploymentId=[guid]::NewGuid().ToString('D'); bearer=('a'*40) }
    $processFile = Join-Path $state 'host-process.json'
    $readyFile = Join-Path $state 'host-chat-ready.json'
    Write-Fixture $processFile ($session | ConvertTo-Json)
    Write-Fixture $readyFile ($ready | ConvertTo-Json)
    Write-Fixture $ready.caFile 'synthetic certificate'
    $script:ProbeCalls = 0
    $script:AssetContent = '200 application/javascript; charset=utf-8'
    $script:ProbedDeployment = $ready.deploymentId
    function Invoke-JointJobsIMProbe([string[]]$Arguments,[string]$Headers='') {
        $script:ProbeCalls++
        if (($Arguments -join ' ') -match ('a'*40)) { throw '令牌泄漏到 curl 参数。' }
        if ($Arguments -notcontains '--cacert') { throw '回环预检未固定本轮 CA。' }
        if ($Arguments[-1] -like '*/api/host-chat') {
            if ($Headers -notlike 'Authorization: Bearer *') { throw '预检缺少私有授权头。' }
            return '204'
        }
        if ($Arguments[-1] -like '*/JobsIMHostChat.js') { return $script:AssetContent }
        return (@{deploymentId=$script:ProbedDeployment} | ConvertTo-Json)
    }
    Assert-True ((Read-JointJobsIMReady $state $child).origin -ceq $ready.url -and $script:ProbeCalls -eq 3) '回执与三项回环预检未共同通过'
    $script:ProbedDeployment = [guid]::NewGuid().ToString('D')
    Expect-Failure { Read-JointJobsIMReady $state $child } '实时 deploymentId 不匹配时未阻断'
    $script:ProbedDeployment = $ready.deploymentId
    $script:AssetContent = '200 text/html'
    Expect-Failure { Read-JointJobsIMReady $state $child } '组件返回 HTML 时未阻断'
    $script:AssetContent = '200 text/javascript'
    $session.pid = 12004
    Write-Fixture $processFile ($session | ConvertTo-Json)
    $before = $script:ProbeCalls
    Expect-Failure { Read-JointJobsIMReady $state $child } '外部 PID 回执未阻断'
    Assert-True ($before -eq $script:ProbeCalls) '身份不符仍执行网络预检'
    $session.pid = $child.Id
    $session.active = $false
    Write-Fixture $processFile ($session | ConvertTo-Json)
    Expect-Failure { Read-JointJobsIMReady $state $child } '已关闭进程旧回执未阻断'
    $session.active = $true
    Write-Fixture $processFile ($session | ConvertTo-Json)
    $ready.caFile = Join-Path $Fixture 'foreign-ca.crt'
    Write-Fixture $readyFile ($ready | ConvertTo-Json)
    Expect-Failure { Read-JointJobsIMReady $state $child } '外部 CA 路径未阻断'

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

    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $ProjectRoot '部署/Windows') -Recurse -File | Where-Object Extension -in @('.ps1','.psm1')) {
        $errors = $null; $tokens = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
        Assert-True (-not $errors) ('语法错误：' + $file.Name)
    }
    Write-Host ("通过：$Count 项Windows隔离断言；未进行Windows原生桌面/ACL/实库部署验收。")
} finally {
    if (Test-Path -LiteralPath $Fixture) { Remove-Item -LiteralPath $Fixture -Recurse -Force }
}

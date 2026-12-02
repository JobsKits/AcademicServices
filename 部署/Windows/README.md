# Windows｜知序部署入口

![Jobs出品，必属精品](https://picsum.photos/1500/400)

[toc]

---

## 🔥 <span id="前言">前言</span>

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../README.md#lifecycle-protocol)。

本目录为 Windows 独立部署单元。同时复制根目录的 `代码/` 与 `部署/`、保留原相对层级后运行 [【Windows】部署.cmd](./【Windows】部署.cmd/【Windows】部署.cmd)，不要只搬这一个脚本。包内 CMD 是命令行启动器，调用同级 PowerShell 包内的部署实现；请一并保留这两个脚本包。

**双击运行：** 在本系统文件夹中打开 [【Windows】双击部署（快捷入口）.cmd](./【Windows】双击部署（快捷入口）.cmd)。它直接调用同级 PowerShell 包内的唯一部署实现，保留参数和退出码，并复用内层自述与确认。按用途精确定位部署包，缺失时停止；与反部署包分开，不通过通配扫描混选。

## <span id="section-1">一、用途与操作</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

正常入口先展示自述并等待确认，再手输或拖入独立 JobsIM 项目根目录。空回车、仅输入空白或目录校验失败时会重新提示。通过 Windows 部署入口、后端模块和聊天组件校验后，选择调试模式或线上模式。输入结束或 Ctrl+C 可退出目录选择，既有运行会话和部署原点保留。前台运行期间按 Ctrl+C 可停止本轮服务。

聊天组件支持 JobsIM 当前的 `代码/项目代码/项目代码/Web` 和原 `代码/项目代码/前端/Web` 布局。目录校验失败会显示具体缺项或原因。

### 1.1、<span id="jobsim-deployment-modes">联合调试与线上接入</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 模式 | 操作与范围 |
| --- | --- |
| 调试 | 独立 JobsIM 使用 PowerShell 7.4 或更新稳定版启动回环 HTTPS，学术服务用本轮私有 CA、令牌和隔离数据连接。默认本机 `https://127.0.0.1:8180/client/`，也可明确选择同 Wi-Fi 私有 IPv4；本轮端口由 `ACADEMIC_DEBUG_PORT` 覆盖。健康后显示账号和 Flutter 买方／协调员入口。 |
| 线上 | 复用已独立部署的 JobsIM。地址和令牌优先取当前进程，其次取学术 `.runtime/config.env`，缺项时提示输入。公信 HTTPS、带授权的健康接口和 Web 组件先通过，学术平台才按原生产配置和正式收款方式启动。 |
| 单项目 | 给原部署启动器传入 `-Standalone`，进入原本地／服务器模式。本地继续支持回环、同 Wi-Fi 和需再次确认的临时公网穿透。 |

联合调试在两套私有目录中使用独立的本轮数据，正式配置、数据库和收款码不参与。关闭终端或任一服务退出时回收本轮进程；正常收尾调用 JobsIM 的专属停止入口，Windows Job Object 回收本轮两服务子树。再次启动在确认模式后与同一原点登记的旧联合会话协作交接，身份不明或仍在变更资源的操作保持原锁。调试账号仅显示在当前终端，路径和诊断见运行日志。线上 JobsIM 继续独立管理。

浏览器或真机按终端地址和公开证书路径访问。Flutter 使用终端打印的 `lib/main.dart` 与 `lib/main_coordinator.dart` 命令。源码、隔离预检／恢复已核验，Windows 原生控制台、Job Object 回收、真实双服务启动和设备连接待验。[HTTPS 信任步骤](../README.md#debug-https)

完整依赖、平台/架构边界、检查命令、配置、日志、备份和HTTPS说明见[部署总说明](../README.md)。当前系统的真实验证状态也在总说明中，不能将源码存在等同实机部署通过。

## 二、<span id="minimum-machine">最低支持机器配置</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

[**Windows**](https://www.microsoft.com/windows) 10 或更高 / Windows Server 2016 或更高；x64（amd64）或 ARM64，归档与系统架构一致，满足所选系统自身硬件要求。

正常入口在模式确认后检查并采用官方最新稳定Go工具链，再按已确认的业务锁编译后端。以下为少量数据、单实例联调的工程部署预算；未在下限硬件压测，不构成并发或正式运营容量承诺。

| 场景 | CPU | 可用内存 | 空闲 SSD 空间 |
| --- | --- | --- | --- |
| 仅运行预编译二进制 | 2 核 / vCPU，64 位 | 2 GiB | 10 GiB |
| **正常脚本部署最低预算** | **2 核 / vCPU，64 位** | **4 GiB** | **20 GiB** |

图形机器整机至少 8 GiB 内存；扣除系统和其它程序占用后，仍应为脚本部署留出 4 GiB 可用内存。表中空间为安装系统后额外留给本工程的空闲空间。

仅运行二进制预算要求已有匹配系统 / 架构的 Go 程序及 Web 产物，不能用于本目录正常编译入口。与数据库、HTTPS 反代同机时，建议按 4 核 / 8 GiB 可用内存 / 40 GiB 空闲 SSD 起做低负载验证；附件、全量状态临时副本、日志和备份增长另计。当前聚合存储没有生产容量验收。

首次部署需 HTTPS 443 联网下载 Go、模块和缺失系统工具；已启动的本机文件演示可继续离线；再次正常部署仍需联网检查官方最新版本。公网演示按至少 5 Mbps 可用上行作预算，附件流量增加时扩容；正式访问使用 HTTPS 443，应用与数据库端口只在本机或受控内网提供。

系统兼容条件参照 [Go 官方最低要求](https://go.dev/wiki/MinimumRequirements)（2026-11-02 核对）；完整口径、存储扩容边界与各系统实机状态见[最低机器配置与适用范围](../README.md#minimum-machine)。本节只说明后端部署，不包含移动端 / 桌面客户端构建工具链。

## 三、<span id="local-tunnel">本地部署＋内网穿透</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

**关闭此运行终端，服务将结束**。本地临时模式在确认公开前及地址生成后的运行日志中单独显示此提示；支持颜色的终端使用红色加粗，非终端、`TERM=dumb` 或 `NO_COLOR` 时显示纯文本，日志不含颜色控制码。当前窗口管理本次后端与隧道，关闭终端或按 `Ctrl+C` 结束本次临时服务，业务数据与账户配置保留。

复用现有电脑或服务器运行本工程，通过隧道的公网 HTTPS 地址让指定测试者访问。适用于前期少量合成数据联调；服务仍监听 `127.0.0.1:8080`，无需把监听改成 `0.0.0.0`，也无需向路由器开放 8080 或数据库端口。工具与安装包随平台选择，不能把其它系统的二进制直接拿来运行。

### 3.1、<span id="local-tunnel-start">用fzf选择本地或服务器部署</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

先在终端进入本说明所在的 `部署/Windows` 目录，保证复制的是完整 `后端`。以下先只读检查/审阅计划，再正常启动；直接运行同名脚本包内的规范入口；`--check`/`-Check`本身不会安装、编译或运行：

```powershell
powershell.exe -NoProfile -File '.\【Windows】部署.ps1\【Windows】部署.ps1' -Check
powershell.exe -NoProfile -File '.\【Windows】部署.ps1\【Windows】部署.ps1' -Plan
.\【Windows】部署.cmd\【Windows】部署.cmd -Standalone
```

传入 `-Standalone` 后阅读自述并回车，用 fzf 选择「本地部署」或「服务器部署」。本地默认「仅本机／模拟器」，也可另选「同一 Wi-Fi 真机调试（局域网）」或「临时公网穿透」。Esc、空结果和选择异常均停止。初始回车授权必要的引导工具准备；静态锁只用于Bootstrap。模式确认后正常部署每次查询官方最新稳定Go／fzf，临时公网穿透另查cloudflared；达到该版本且健康的工具可复用，否则在项目外版本缓存校验后采用，不覆盖全局安装。


**仅本机／模拟器（默认）**　提供回环 HTTPS。首次打开浏览器前，核对并信任终端显示的公开 CA。回环地址以可复制文字显示。[证书信任步骤](../README.md#debug-https)

**编译用时**　版本解析器、后端与需要时构建的二维码工具分别显示开始、每约 5 秒的已用时间、结束用时及结果。构建失败见本轮日志，按 Ctrl+C 可取消。

<span id="lan-debug"></span>**同一 Wi-Fi 真机调试（局域网）**　确认本机接口已分配、与手机同网的私有 IPv4 地址和端口。MacOS 之外，如有多张网卡，先按 fzf 列表选择与手机同网的地址。健康检查通过后终端给出用户端、API 和二维码。默认端口为 `8080`，例如 Safari 使用 `https://192.168.1.15:8080/client/`，Flutter 调试使用 `--dart-define=API_BASE_URL=https://192.168.1.15:8080/api/v1`；以终端实际输出为准。该模式用于可信内网的合成测试数据。首次访问时先在手机上信任公开 CA。[证书信任步骤](../README.md#debug-https)
“临时公网穿透”：首次设置两组密码，确认本次公网发布后编译；本次进程强制production、回环监听与同源策略，不覆盖已有配置文件。脚本先拒绝已占用端口，再启动本次后端，回环 HTTPS 通过严格验证且该子进程仍存活后才创建 Cloudflare Quick Tunnel，隧道使用公开 CA 验证回环 HTTPS 源站；终端显示实际 `/client/` 与 `/admin/` URL。无需Cloudflare账号、自有域名或先购买套餐。大陆网络可能无法连接，不能承诺一次即通；45秒无随机地址即停止并回收本次进程，查看日志或使用下述cpolar备选。可仅为当前进程设置 `TUNNEL_START_TIMEOUT` 为1至300秒，不代表延长服务商可用性保证。

“服务器部署”：保留原监听/数据库配置，编译并前台运行后端，不启动隧道、不开放防火墙。部署方配置反向代理或固定域名入口时使用该模式，并按实际正式方案配置源站与 TLS。

自动Quick路线会在 `../../代码/项目代码/后端/后端代码/.runtime/logs/` 创建本次会话的 `{}` 空YAML，显式传给 `--config`，不读取或改写个人 `.cloudflared/config.yml`，也不复用已有命名Tunnel配置；实际cloudflared子进程局部移除继承的 `TUNNEL_*` 环境，防止已有名称/域名/Token设置改变本次Quick模式，父环境保留。fzf健康探针与实际菜单都局部清空默认命令/选项，随后恢复宿主环境。

可通过当前进程 `GO_BIN`、`FZF_BIN`、`CLOUDFLARED_BIN` 指向已验证的原生工具；正常部署仍比较本次官方最新稳定版本，显式旧路径不合要求时停止而不擅自覆盖。平台是否有当前正式资产以本次官方元数据为准；缺包返回unsupported，不下载另一架构或拿旧锁冒充最新。仅已安装原生工具达到该正式版本且健康时可继续；否则按平台说明另行准备后重试。Alpine仍检查musl执行兼容，不混装edge或glibc。

首次配置时使用 `127.0.0.1:8080`，数据库连接串留空即为单实例文件模式；管理员与客户各设置不同的非默认密码（MacOS 本地调试至少4字符；服务器及其它平台至少12字符）。再次启动会复用 `../../代码/项目代码/后端/后端代码/.runtime/config.env`，应先确认它的监听、账户与数据目标；不要为了重新输入密码删除现有数据或配置。默认文件模式不需要先安装 PostgreSQL。窗口保持运行，再开一个终端做健康检查。只有选择公网穿透才自动启动 Quick Tunnel。下面手动客户端段落用于替代路线与固定地址。

```powershell
curl.exe --fail --cacert 'C:\本轮公开CA目录\root-ca.pem' 'https://127.0.0.1:8080/healthz'
```

本机 `/healthz` 应返回成功，`/client/` 和 `/admin/` 应加载本次部署的 Web 产物。只复制 Go 源码不会生成 Flutter 网页；若产物缺失，先按客户端说明构建，再将构建产物随 `代码/项目代码/后端/` 和根目录 `部署/` 一起分发，保留原相对层级。不能用前端“本地演示”页面冒充后端运行成功。

### 3.2、<span id="local-tunnel-tools">本平台手动备选工具与费用</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

默认自动路线使用Cloudflare Quick：零账号、零域名、零隧道套餐费用；主机电费/宽带等仍由使用者承担。适合先验通，地址不固定且无SLA。下面cpolar为大陆网络或固定地址的手动备选，需要自己的账号/Token；不由脚本采购或写入凭据。

从[官方客户端下载页](https://www.cpolar.com/download)选择 Windows 64-bit 安装包，核对来源后解压/安装；本节命令按 Windows x64 编写。ARM64 主机须另核厂商当前原生包或系统兼容层，未实机验证，不能把本项目 Go 的 ARM64 构建支持直接当作隧道客户端支持。

安装器可能已经启动 Cpolar Service。使用 GUI 时，从客户端打开本机管理界面，将 `academic` 源站填为 `https://127.0.0.1:8080`，保留公网 Host 并仅启用 HTTPS 公网入口。通过当前客户端验证学术项目的公开 CA 后再启动隧道。另一个项目按其自身部署说明配置。

选择前台 CLI 时先停止重复运行的客户端/本次新装服务，在含有 `cpolar.exe` 的目录打开 PowerShell：

```powershell
$env:PROCESSOR_ARCHITECTURE
$env:PROCESSOR_ARCHITEW6432
.\cpolar.exe version
```

不要同时再开第二个 cpolar 进程；不要为了安装隧道修改全局 PowerShell 执行策略。

[**cpolar**](https://www.cpolar.com/) 在官网2026-11-02展示：免费版1Mbps、随机地址、1个在线进程与4条隧道；基础版99元/年、2Mbps、3个保留子域名与8条隧道；专业版149元/年、3Mbps、可自定义域名与2个在线进程。一台电脑上的两个项目可在一个进程内配置两条隧道，数量上无需分别买两份基础套餐；不把两条隧道的带宽相加，实际额度与价格以[官方套餐页](https://www.cpolar.com/pricing)为准。免费/基础普通 HTTP 隧道也可生成公网 HTTPS 地址，专业版“端到端HTTPS”是另一项能力。

需要下载匹配系统和架构的原生客户端，先运行版本检查再配置；不使用关闭证书校验、来源不明镜像或修改系统全局代理来处理下载失败。首次使用隧道会让选定的本地应用变成公网可达；应先确认服务账户、拟公开的两个端口及测试范围。本说明提供操作步骤，不代表已经安装客户端、购买套餐或建立公网入口。

### 3.3、<span id="local-tunnel-two-projects">同一主机上的两个项目</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 手工 cpolar 隧道 | 服务器模式内部回环源站 | 对外 HTTPS |
| --- | --- | --- |
| `academic` | `https://127.0.0.1:8080` | 在学术服务部署的私有配置中先设置 `PUBLIC_BASE_URL` 为此隧道已分配的 HTTPS 入口。页面、`/api/v1/`、私有文件共用一个 HTTPS 主机名 |
| `repair` | 按李林哲项目自己的部署说明 | 李林哲项目整站使用另一个 HTTPS 主机名；先在其项目中启动对应后端 |

两个项目各自保留原数据目录、配置和账号。不能让文件模式实例共享一个 `state.json`，不能让 Mac 与 Windows 同时写同步盘中的同一份状态。默认Quick路线分别在两个项目选择本地模式，会得到两个不同随机HTTPS地址，各窗口只管理本次后端和隧道。选择 cpolar 手动路线时，先确定已分配的 HTTPS 入口，并写入学术服务的 `PUBLIC_BASE_URL`。启动对应的 cpolar 隧道和两项目的服务器模式，核对各自健康响应。只运行本项目时只启动 `academic`。

在工程目录之外的客户端私有目录新建 `cpolar-private.yml`。下例只有占位文本，必须把 `REPLACE_WITH_PRIVATE_TOKEN` 在本机编辑器中替换为本账户 Token；不要将真实值放入仓库、聊天、截图或命令历史。若用已有 cpolar 服务或 GUI 管理配置，先备份原文件并增量合并，保留其它隧道，不要用这个示例覆盖现有配置。

```yaml
authtoken: REPLACE_WITH_PRIVATE_TOKEN
web_addr: false
log: stdout
log_level: info
tunnels:
  academic:
    proto: http
    addr: https://127.0.0.1:8080
    region: cn
    bind_tls: true
    inspect: false
  repair:
    proto: http
    addr: REPLACE_WITH_REPAIR_ORIGIN
    region: cn
    bind_tls: true
    inspect: false
```

按实际配置替换 `REPLACE_WITH_REPAIR_ORIGIN`，只部署学术服务时可省略 `repair`。在 cpolar 配置中，`proto: http` 选择网页隧道类型，`addr: https://…` 使用 HTTPS 回源，`bind_tls: true` 仅发布 HTTPS。手动 `academic` 隧道应验证本机项目 CA 与源站名称。若当前客户端无法限定并校验此 CA，使用下文支持 `caPool` 的 Cloudflare 隧道。[`cpolar` 的 HTTPS 源站写法](https://svip.cpolar.com/blog/local-https-servers)

保持 `Host` 原值，不增加 `host_header: localhost` 或 `-host-header=rewrite`。本工程会检查浏览器 `Origin` 与请求 `Host` 的对应关系；默认采用同源访问，`CORS_ORIGINS` 可保持空。网页、API和附件不能拆到三个随机域名；来自其它网页的访问只有确需跨域时才逐项列入可信 HTTPS 来源，不使用 `*`。

```powershell
.\cpolar.exe start `
  -config=".\cpolar-private.yml" `
  repair academic
```

上述命令在保存客户端和私有配置的目录中运行。单项目将最后的 `repair academic` 改为 `academic`；双项目使用同一个 cpolar 进程显式启动两个名称。不要用 `start-all` 顺带启动旧配置里的 SSH、远程桌面或管理端口。GUI/后台服务与前台 CLI 二选一，避免基础套餐的1进程额度被第二个客户端占用。前台日志中的两个 HTTPS 地址才是本次实际地址，示例不预先假定域名后缀。

### 3.4、<span id="local-tunnel-fixed">从随机地址改成固定地址</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

1、免费版先验证链路。随机地址会变化，不要把它永久写进已经分发的 App；本次停止后新建的地址也不能当作同一稳定地址。

2、需要固定地址时，在 cpolar 后台按套餐保留两个不同的子域名，记录名称和所属地区。只在各自隧道下增加 `subdomain: 实际保留名称`，并把 `region` 改成后台记录的同一地区；其余端口和同源规则不变。名称冲突、地区不匹配或套餐不支持时先处理后台配置，不反复更改业务数据。

3、选择自有域名需要相应套餐、自己控制的 DNS 和有效 HTTPS 证书/服务配置；按[官方自定义域名说明](https://www.cpolar.com/docs)完成域名与证书核验，不能把基础版的“保留子域名”写成任意自有域名。域名、证书和固定地址资格属于部署方账户资源。

4、浏览器使用 `https://实际学术域名/client/` 或 `/admin/`；桌面客户端设置完整 `https://实际学术域名/api/v1`；移动端按模块说明填写/构建相同 API 地址。手机上的 `127.0.0.1` 是手机本身。微信小程序正式发布还须按平台要求配置自有 AppID、HTTPS 合法域名等，不以临时隧道地址代替发布验收。

### 3.5、<span id="local-tunnel-cloudflare">Cloudflare 手动临时与固定隧道</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

Cloudflare备选从[Cloudflare 官方下载页](https://developers.cloudflare.com/tunnel/downloads/)取Windows x64可执行文件，放在工程外工具目录并命名为 `cloudflared.exe`，先执行 `.\cloudflared.exe --version`。使用Windows原生命令，不运行Darwin/Linux二进制；Windows包不自动更新，后续需自行审阅并更新。ARM64兼容仍须单独核实。

自动穿透由部署入口管理。需要手动调试 Quick Tunnel 时，在单项目入口选择「仅本机／模拟器」，确认回环 HTTPS 健康后，使用终端所示公开 CA 同目录的 `root-ca.pem` 和实际 HTTPS 地址。

```powershell
$quickConfig = Join-Path (Get-Location) ('quick-' + [guid]::NewGuid().ToString('N') + '.yml')
[IO.File]::WriteAllText($quickConfig, "{}`n", (New-Object Text.UTF8Encoding($false)))
.\cloudflared.exe tunnel `
  --config $quickConfig `
  --no-autoupdate `
  --origin-ca-pool 'C:\本轮公开CA目录\root-ca.pem' `
  --url https://127.0.0.1:8080
```

若同时临时测试维修项目，另开终端并使用该项目自己的公开 CA 与回环 HTTPS 地址，默认端口 8098，两个项目保留各自的随机地址。[Quick Tunnel](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)无需账户或自有域名，但随机 URL 每次创建会变化、停止客户端即失效；仅用于测试开发，无可用性保证，最多200个在途请求且不支持 SSE。大陆不同运营商的实际访问需用目标网络测试，不将免费链路写成大陆加速或稳定性承诺。

需要固定域名时，选择[账号中的命名 Tunnel](https://developers.cloudflare.com/tunnel/get-started/)，先准备托管在 Cloudflare 的域名。创建一个 Tunnel 后分别添加学术、维修两个公网主机名，服务地址填写各自实际配置且可验证的回环 HTTPS 源站，路径留空整站转发，不设置 HTTP Host Header 覆写。按控制台当前平台的原生客户端命令在前台连接，Token/凭据保存在工程外的私有配置中。需要自启动时再单独审阅服务安装步骤；不能因控制台给出安装命令就默认修改系统常驻。Tunnel费用、域名续费及内容/流量限制按所选计划复核。

### 3.6、<span id="local-tunnel-acceptance">公网验收、运行与停止</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

1、先用电脑本机访问健康接口，再让手机关闭 Wi-Fi、通过移动网络访问实际 HTTPS 域名的 `/healthz`、`/client/` 和 `/admin/`。证书错误或路由错误停止排查，不关闭证书验证。测试人员不用安装隧道客户端。

2、用客户账户创建一条带可识别标记的合成需求，刷新并从另一客户端重读；再用管理员查看同一编号。应核实成功响应来自后端，而非“本地演示”缓存。前端 API 回退允许页面继续展示，页面能打开或样例能操作并不能证明穿透成功。

3、验证未登录请求私有接口被拒绝、客户不能读取他人私有文件、上传后可按权限重新下载。当前单文件8MB、每单最多50份/合计64MB，上传请求体还有应用限制；隧道“不限流量”不能取消这些限制。超时写入先查询原操作，保留原幂等键，不换新键重复提交。

4、自动本地模式保留一个运行窗口；手动模式保留后端窗口与隧道窗口。自动本地模式的子日志为入口显示日志名追加 `.server.log` / `.tunnel.log`；Windows分别追加 `.server.stdout.log`、`.server.stderr.log`、`.tunnel.stdout.log`、`.tunnel.stderr.log`。可将 cpolar 的 `log` 配置为工程外私有日志文件，但不要启用包含正文/Token的 HTTP 检查或公开本地管理界面；分享日志前脱敏。后端日志位于 `../../代码/项目代码/后端/后端代码/.runtime/logs/`，实际文件名由启动入口显示。

5、睡眠、合盖、关机、宽带断开或系统重启都会影响访问。Windows先检查当前电源计划、笔记本合盖动作及更新重启时间；需要常驻时再由操作者选择服务或任务计划，明确运行账户、工作目录与日志位置。本文不默认修改电源计划、注册后台任务或更改防火墙。 速度取决于主机宽带上行、隧道套餐及真实网络，低访问量也不能保证大附件快速传输。

6、自动本地模式在本项目窗口按 `Ctrl+C`，脚本只回收本次创建的后端与隧道，不按进程名或端口杀其它服务；任一子进程先退出，也会停止另一进程。Shell先TERM宽限最多5秒，再强制结束本次仍存活的子进程；Windows只操作本次Process对象。手动模式停止时先关闭这两个公网隧道：前台进程按 `Ctrl+C`；GUI/服务模式只禁用对应两条隧道，不停止其它项目的共用服务。再从外部网络发一个新的健康请求，确认入口已不能到达本机；缓存页面仍显示不代表隧道仍在线。长期不用时，在提供商后台撤销对应路由/域名绑定；Token疑似泄露时在后台撤销并重新签发，不能只隐藏网址。

7、随后在后端窗口按 `Ctrl+C`，正常退出后备份整个 `../../代码/项目代码/后端/后端代码/data/` 与有效部署配置。公网域名、隧道停用不会自动删除本地数据；卸载客户端也不等于后台路由已经撤销。密钥/Token与业务备份分开保管，恢复前保留当前数据副本，不用重装覆盖原文件。

### 3.7、<span id="local-tunnel-troubleshooting">常见问题与验证范围</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 现象 | 排查顺序 |
| --- | --- |
| fzf取消/空选/报错 | 业务尚未启动；排查终端是否交互、工具版本能力和日志，再重新明确选择，不使用参数绕过菜单 |
| 没有原生工具资产 | 查看平台/架构与受信仓候选，健康原生工具可按当前进程变量指定；不使用其它架构或修改系统源蒙混安装 |
| 隧道地址45秒超时 | 查看cloudflared子日志、网络与官方Quick限制；可按本平台cpolar备选操作；失败已回收本次后端与隧道 |
| 502 / 无法连接本机 | 先看本机 `/healthz`，再核对隧道目标端口与所在主机；不要先开放防火墙或改监听为全网 |
| 首页能开，提交被拒 | 检查公网 `Host` 是否被改成 localhost、浏览器 `Origin` 是否同源、实际 API 是否请求同一 HTTPS 主机 |
| 页面显示演示样例 | 检查健康/API响应、前端实际服务地址和服务端日志；通过真实写入刷新重读判断是否连通 |
| 随机地址失效 | 查看当前客户端日志/后台，免费地址会变化；固定地址须核对保留名称与地区 |
| 两个隧道互相掉线 | 检查是否启动多个客户端进程或GUI服务；在一进程中只启动所需两条隧道 |
| 上传失败或很慢 | 核对应用8MB限制、超时、实际上行、套餐带宽及服务商单请求限制，不把问题直接归为数据库故障 |
| 电脑重启后不可访问 | 应用和隧道都要恢复；先前台验证，再选择本平台服务/任务计划，保持数据目录与私有配置路径一致 |

本节按现有源码、部署入口与官方工具资料编写；不代表已经在本平台安装隧道、开通账号、实测公网读写或完成最低资源/并发验收。原有平台验证状态继续有效，真实资料与正式运营条件仍须按工程范围逐项验收。平台差异与共用说明见[部署总说明的本地穿透章节](../README.md#local-tunnel)。

用户网页默认选择 `代码/项目代码/前端/PC端/Web/` 的标准响应式商城，通过 `/client/` 访问，支持手机竖屏；管理后台继续使用既有 Flutter 成品。只读选择静态目录，不复制或覆盖已有网页。源码已含用户网页，无需为此构建 Flutter；服务/API、数据及账号规则保持各平台说明。

## 一、<span id="code-map">本单元代码地图</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

定位入口见[代码地图目录](代码地图/README.md)，包含本工程的主地图与离线阅读版；共享源只通过原归属引用。



## 四、<span id="undeployment">反部署与数据去向</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

- 双击 [【Windows】双击反部署（快捷入口）.cmd](./【Windows】双击反部署（快捷入口）.cmd)，实际逻辑位于 [【Windows】反部署.ps1](./【Windows】反部署.ps1/【Windows】反部署.ps1)，详细操作见其[就近说明](./【Windows】反部署.ps1/README.md)。先关闭部署运行窗口，再执行反部署；活动/未知锁不强抢。
- 部署写入前记录 `.runtime`、`.tools` 的原文件、摘要与权限，封存实际变化；原点位于后端的 `.deployment-state/windows/`。共用 owner 防止跨系统把同一后端资源误当本系统新建对象。无原点旧部署、后来变化或归属不明对象保留并报错。
- 反部署时回车进入[共用数据库归零](../README.md#database-reset)，任意非空行跳过并保留数据。完成默认取消的危险确认和空格复核后，只停止登记进程并按原点恢复资源。
- 外部 PostgreSQL 的业务记录由共用归零入口按已配置的专用数据库处理；原有 SDK、共享和未知资源按原点核验保留。
- 收据含原配置，备份含匹配账户资料，须私有保管。失败保持相同数据策略重试；备份变化、源快照变化、未知锁和后续文件变化均先保留现场。部署完成记录不自动清除，重复反部署只读确认，无二次清理；再次部署前先将整个 `.deployment-state` 私密归档到项目外，不自动复用旧原点。
- [隔离验证脚本](../../测试/部署/Windows/【Windows】验证反部署.ps1/README.md)验证文件逻辑与 PowerShell 语法；Windows 原生双击、ACL、进程及真实服务/数据库未验收。

## 二、<span id="latest-dependencies">依赖准备与业务版本检查</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

每次正常部署在确认模式后通过[独立Go解析组件](../公共组件/依赖版本/README.md)检查官方最新稳定版：Go使用官方stable元数据，fzf／cloudflared使用各自官方latest release；摘要、文件名、来源与目标架构严格核对。静态锁与旧 `.tools` 仅作Bootstrap或只读候选，不是最终版本上限。`--check`／`--plan` 不联网、不构建解析器、不写缓存，也不接管旧实例。

- 当前平台缓存命名空间为 `%LOCALAPPDATA%\AcademicServices\deployment\project-<规范后端路径SHA>\`，按规范后端路径摘要隔离同名项目；工具放 `.tools/<tool>/<os-arch>/<version>`，解析器及临时模块副本放该命名空间的 `.runtime`。不会把公共SDK新写回业务源码 `.tools`，也不改全局PATH。
- 最新元数据的临时网络／限流／5xx失败按既有等待与取消规则仅重试获取；来源、正式标签、结构、摘要失败停止，不用旧锁伪称最新。平台无资产时不跨架构替代。
- 后端与二维码业务库使用临时mod／sum副本生成只读更新报告，单次30秒；输出仅报告同模块路径的可用版本，不枚举换路径的新主版本。退出3表示检查未完成，可明确说明后继续按原锁构建；退出2的路径／副本／源码变化校验错误停止核对，取消继续传播。
- 业务库先检查、独立回归后才更新源码。构建也使用临时modfile与readonly并核对源mod／sum未变；Flutter、Python、Pods、Gradle及其他客户端SDK不由后端部署安装／升级／构建。
- 外置缓存使用独立before／after、originals及归属子收据；反部署只撤回本项目有依据且未后改的新增或替换内容，原有、后改、仍活用或归属未知的对象保留并报告，不按整个共享缓存目录删除。生命周期核心仍留在本平台部署／反部署原生脚本。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>
**扫码访问：** 地址生成后仍逐行显示完整 URL，并分别生成用户端、管理端的本地二维码。支持颜色且足够宽的终端直接显示黑白码；窄终端、非 TTY、`NO_COLOR` 或 Windows 纯文本环境，打开日志列出的 `.runtime/access-qr.*/index.html`（Windows 为 `access-qr-编号`）扫码，可保存 SVG/PNG。二维码不经过在线服务；隧道地址变化会重新生成，退出时页面标记失效。服务器可通过环境变量或 `.runtime/config.env` 的 `PUBLIC_BASE_URL=https://实际域名` 指定不含账户、查询参数或片段的基地址；脚本验证公网证书及健康响应后才显示网址和二维码。未配置时以项目 CA 在原回环端口提供本机 HTTPS，仅部署主机可访问。二维码辅助失败只告警，原 URL 与健康服务保留，产物仍由反部署清单管理。详见[二维码输出、固定依赖与使用边界](../公共组件/地址二维码/README.md)。


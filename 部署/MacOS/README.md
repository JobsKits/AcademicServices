# MacOS｜知序部署入口

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、用途与操作](#section-1)
  - [1.1、调试模式与线上模式](#jobsim-deployment-modes)
  - [1.2、部署原点与反部署](#undeployment)
  - [1.3、部署流程](#deployment-flow)
- [二、最低支持机器配置](#minimum-machine)
- [三、本地部署＋内网穿透](#local-tunnel)
  - [3.1、用fzf选择本地或服务器部署](#local-tunnel-start)
  - [3.2、本平台手动备选工具与费用](#local-tunnel-tools)
  - [3.3、同一主机上的两个项目](#local-tunnel-two-projects)
  - [3.4、从随机地址改成固定地址](#local-tunnel-fixed)
  - [3.5、Cloudflare 手动临时与固定隧道](#local-tunnel-cloudflare)
  - [3.6、公网验收、运行与停止](#local-tunnel-acceptance)
  - [3.7、常见问题与验证范围](#local-tunnel-troubleshooting)
- [一、本单元代码地图](#code-map)
- [二、依赖准备与业务版本检查](#latest-dependencies)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../README.md#lifecycle-protocol)。

本目录为 MacOS 独立部署单元。同时复制根目录的 `代码/` 与 `部署/`、保留原相对层级后运行 [【MacOS】部署.command](./【MacOS】部署.command/【MacOS】部署.command)，不要只搬这一个脚本。

**双击运行：** 在本系统文件夹中打开 [【MacOS】双击部署（快捷入口）.command](./【MacOS】双击部署（快捷入口）.command)。它按自身位置转交给包内同名 `.command`，保留参数和退出码，并复用内层自述与确认；部署逻辑只维护在脚本包内。

**反部署：** 使用 [【MacOS】双击反部署（快捷入口）.command](./【MacOS】双击反部署（快捷入口）.command)，唯一实现为 [【MacOS】反部署.command](./【MacOS】反部署.command/【MacOS】反部署.command)。先审阅[数据选择、备份位置与恢复边界](./【MacOS】反部署.command/README.md)，不能用手动删除目录代替反部署。

## <span id="section-1">一、用途与操作</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

本地部署及联合调试的后续配置、局域网确认和部署前归零可按提示用 `←` 返回。

入口先展示自述并等待确认，按选定模式准备账户和监听地址，再按已校验的工具链编译并在本轮终端运行。必要的 Go 与 fzf 采用项目外版本缓存。关闭运行终端或按 `Ctrl+C` 停止本轮服务并保留数据。

已有部署时先只读选择模式，确认新一轮后先停止身份可核验的本项目旧后端和隧道，等退出封存、操作锁和端口释放后再部署。旧终端仍打开也会被本项目的新一轮接管。自述或模式选择取消、`--check`、`--plan` 不停止旧实例；未知归属、PID复用或反部署事务保留并报告。已确认重启之后的取消或失败只停止新流程，不承诺自动恢复旧实例，不会按名称或端口清理其它项目。

操作锁使用固定 UTF-8 和 UTC 记录进程启动时间及完整命令行，切换终端语言或时区后仍可接管同一会话。核验旧版相对路径启动的实例时，同时匹配工程工作目录和原会话登记。

完整依赖、平台架构、检查命令、配置、日志与备份见部署总说明。本机 HTTPS 已通过 MacOS 部署快捷入口实测，同网 HTTPS 已在 MacOS 直接启动后端核验，整条同网部署入口由隔离夹具覆盖。浏览器信任、实体手机和真实穿透分别验收。[部署总说明](../README.md) · [资产盘点](../../项目相关报告/桌面与Web资产盘点.md#joint-debug-evidence)

### 1.1、<span id="jobsim-deployment-modes">调试模式与线上模式</span>

运行快捷入口并回车后，手输或从 Finder 拖入 **JobsIMKits 组件目录**、指向该目录的 Finder 替身或目录符号链接。脚本只读取替身或链接指向，按真实目录校验项目归属、组件清单和 Web 脚本摘要，也支持拷贝或改名后的有效目录。空白、失效链接、非目录目标或校验失败会重新询问。按 `Ctrl+C` 或结束输入可以退出。

| 模式 | 运行方式 |
| --- | --- |
| 调试 | 本地调试访问方式默认「局域网 IP（同网真机，默认）」，可选「局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）」。两项均确认局域网地址，第二项还须确认公开。学术部署自动启动本轮 JobsIM 并核验私有就绪回执。 |
| 线上 | 使用已经独立部署的 JobsIM HTTPS 源站。可从当前进程或学术平台的 `.runtime/config.env` 取 `JOBS_IM_BASE_URL` 和 `JOBS_IM_HOST_CHAT_TOKEN`，缺失则提示输入。HTTPS 与带授权的健康接口均通过后，才启动学术平台的正式收款流程 |

联合调试只需选择一次组件目录。学术部署从组件目录的父目录或学术项目旁的 `JobsIM` 目录定位与所选 Web 组件摘要一致的完整工程，使用其 `host-run` 生成本轮私有 `host-chat-ready.json`。已独立启动宿主调试服务时，可用 `ACADEMIC_JOBSIM_READY_FILE` 指定该实例的回执。`ACADEMIC_DEBUG_PORT` 用于覆盖学术调试端口。付款人与协调人员使用独立调试数据和测试收款码。关窗回收本轮自动启动的 JobsIM、学术服务及隧道。显式复用的 JobsIM 实例由原终端管理。

联合调试就绪后，终端先显示用户端，再显示已构建的管理端。付款人 `customer` 与协调人员 `admin` 的登录信息均按角色、账户、密码分三行显示，与对应的链接、二维码和可用的设备启动命令放在一起。当前用户独占的 `0600` 部署日志也记录本轮凭据。局域网密码为随机 12 位十六进制，临时公网为随机 16 位十六进制。

局域网联合调试时，在部署电脑上直接打开用户端或管理端的 `127.0.0.1` 链接、从菜单打开或刷新登录页，均会预填对应角色的本轮账户和密码。联合穿透时，从运行菜单打开用户端、管理端或两端即可预填。脚本为各端单独申请与已验证 HTTPS 来源绑定的一次性票据，有效期 5 分钟。直接访问联合调试的公网网址或手机扫码时，仍需手动填写。点击「登录」后才提交。线上模式关闭预填。 [部署访问入口](../README.md#deployment-browser-access)

联合调试和单项目临时公网默认在已登记的本机学术 PostgreSQL 19 库建立本轮独立模式。若原实例已停止且可核实，部署会自动启动并重新核验。需要指定学术专用调试库时，可提前设置 `ACADEMIC_DEBUG_DATABASE_URL`。两种方式均无需手输调试连接串。JobsIM 使用独立数据库配置。 [调试库设置](../README.md#postgres19-cutover)

学术 Tunnel 只转发学术服务。公网 HTTPS 校验通过后，用户端与管理端各显示一个公网完整 URL 和对应二维码。超时复检失败后可续等、重建或自行确认回退。确认源站地址仅用于启动隧道。Tunnel 网页无需导入项目 CA。直接访问局域网时按终端路径核对公开 CA。MacOS 浏览器可使用登录钥匙串的 SSL 信任，iOS 模拟器可运行 `xcrun simctl keychain booted add-root-cert '/本轮公开CA目录/root-ca.cer'`，再访问终端显示的局域网 HTTPS 地址。从 Flutter 源码目录运行 `flutter devices` 查看设备 ID，按终端地址启动付款人 `lib/main.dart` 或协调人员 `lib/main_coordinator.dart`。线上接入先按服务契约配置两项目的账号和访问。 [HTTPS 信任步骤](../README.md#debug-https) · [JobsIM 宿主服务契约](../../../JobsIM/代码/项目代码/后端/Go/接口契约/README.md#host-chat-implementation) · [部署脚本说明](./【MacOS】部署.command/README.md#jobsim-entry-modes)

运行菜单默认选中「返回部署结果」。按 Esc 或 ← 返回结果并保持服务，回车重开菜单。可单独打开用户端、管理端或两端。局域网模式也可打开公开 CA。首次访问本地 HTTPS 前，请核对并信任本轮公开 CA。若无法签发预填票据，可在相应页面手动登录。按 `Ctrl+C` 或选择「停止本轮服务」结束本轮。

### 1.2、<span id="undeployment">部署原点与反部署</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

部署首次写入前保存 `.runtime/`、`.tools/` 的原件及归属，运行后登记实际资源和进程身份。正常退出与失败均保留恢复依据。各系统共用后端目录和归属锁，跨平台未完成反部署时保留原归属。再次部署会核验并备份已登记的私有 `.runtime/config.env` 内容修改。部署前回车跳过数据库归零，输入任意内容后回车进入归零。反部署的归零询问中回车进入，非空行跳过并保留数据。反部署危险菜单默认取消，明确选择执行后直接回车复核。归零完成或跳过后，只恢复本次且未后改的资源。已归档的手工配置、原有共享环境、未知对象及旧部署无记录的资源按原点边界保留。 [原点与恢复协议](../README.md#lifecycle-protocol) · [数据库归零](../README.md#database-reset) · [反部署脚本说明](./【MacOS】反部署.command/README.md)

从独立脚本、部署或反部署进入归零后，已配置的数字回环连接被拒绝时，脚本核对已提交的切换凭据及当前用户的原 PostgreSQL 19 集群。确认原集群已停止且归属和生效配置匹配后，自动启动、重新连接并核验实际业务库，再进入原菜单。PostgreSQL 此后独立运行。正式部署跳过归零时沿用正常连接检查。 [归零恢复条件](../README.md#database-reset)

### 1.3、<span id="deployment-flow">部署流程</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

已有部署时，入口先只读选择本轮模式。首次部署时，入口先询问是否申请数据库归零，再准备模式选择器。联合调试在访问范围确认后定位 JobsIM 工程或核验显式回执。

[在浏览器中缩放此流程图](../部署流程阅读版.html#MacOS)。

```mermaid
flowchart TD
    begin["双击 MacOS 快捷入口或运行包内脚本"] --> confirm{"阅读自述并确认"}
    confirm -->|取消| stop["结束本次部署"]
    confirm -->|回车| preflight["校验系统与源码"]
    preflight --> launch{"使用哪个部署入口？"}
    launch -->|默认入口| kits["输入或拖入 JobsIMKits 目录或链接<br/>按真实目录校验清单与 Web 摘要"]
    launch -->|--standalone| standalone["选择单项目的本机、同一 Wi-Fi、临时公网或服务器入口"]
    kits --> mode{"选择调试模式或线上模式"}
    mode -->|调试| scope{"本地调试访问方式"}
    scope -->|局域网默认 / 局域网加临时 HTTPS| lan["确认同网 IPv4 地址和端口"]
    lan -->|仅局域网| debug["定位匹配的 JobsIM 工程或核验显式回执"]
    lan -->|加临时 HTTPS| consent["确认公开学术服务"]
    consent --> debug
    scope -->|取消| stop
    debug -->|来源不可用| stop
    lan -->|返回| scope
    consent -->|返回| lan
    mode -->|线上| online["使用已通过 HTTPS 和授权健康检查的 JobsIM"]
    debug --> prepare["完成归零选择，预检并登记资源原点，按选择执行归零"]
    online --> prepare
    standalone --> prepare
    prepare -->|取消或失败| stop
    prepare -->|通过| build["准备工具与账户配置，构建后端并签发 HTTPS 证书"]
    build --> connection{"联合调试？"}
    connection -->|是| jobsim["自动启动独立 JobsIM 或复用指定实例<br/>核验私有回执和回环 HTTPS"]
    jobsim -->|通过| launchServer["启动学术服务并验证 PostgreSQL 19.x 存储目标"]
    jobsim -->|失败| stop
    connection -->|否| launchServer
    launchServer --> healthy{"本轮 HTTPS 源站健康？"}
    healthy -->|否| stop
    healthy -->|是| access{"检查所选 HTTPS 入口"}
    access -->|本机或同一 Wi-Fi| direct["本机浏览器用回环地址，同网手机扫码"]
    access -->|临时公网| tunnel{"60 秒内或到时复检通过？"}
    tunnel -->|是| public["只显示已验证的临时域名和二维码"]
    tunnel -->|否| recovery{"fzf 选择恢复方式"}
    recovery -->|继续等待或重新穿透| tunnel
    recovery -->|确认退回局域网或本机| direct
    recovery -->|取消或无法选择| stop
    access -->|线上或服务器| server["运行 HTTPS 源站，验证已配置的公网反向代理"]
    direct --> run["前台运行，退出时回收本轮学术服务及自动启动的 JobsIM"]
    public --> run
    server --> run
```

## 二、<span id="minimum-machine">最低支持机器配置</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

[**MacOS**](https://www.apple.com/macos/) 13 Ventura 或更高；Intel x86-64（amd64）或 Apple Silicon（arm64），满足系统自身硬件要求。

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

**关闭此运行终端，服务将结束**。前台部署选定模式后、启动前显示此提示，每轮终端与日志各一次。支持颜色的终端使用红色加粗，非终端、`TERM=dumb` 或 `NO_COLOR` 时显示纯文本，日志不含颜色控制码。当前窗口管理本次后端与隧道，关闭终端、正常退出或按 `Ctrl+C` 结束本次临时服务，业务数据与账户配置保留。独立会话守护检测入口或终端父进程异常结束，按登记身份回收本轮进程并使二维码失效；退出封存只更新本轮日志和二维码，不扫描整个SDK缓存。

复用现有电脑或服务器运行本工程，通过隧道的公网 HTTPS 地址让指定测试者访问。适用于前期少量合成数据联调；服务仍监听 `127.0.0.1:8080`，无需把监听改成 `0.0.0.0`，也无需向路由器开放 8080 或数据库端口。工具与安装包随平台选择，不能把其它系统的二进制直接拿来运行。

### 3.1、<span id="local-tunnel-start">用fzf选择本地或服务器部署</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

先在终端进入本说明所在的 `部署/MacOS` 目录，保证复制的是完整 `后端`。以下先只读检查/审阅计划，再正常启动；直接运行同名脚本包内的规范入口；`--check`/`-Check`本身不会安装、编译或运行：

```zsh
zsh './【MacOS】部署.command/【MacOS】部署.command' --check
zsh './【MacOS】部署.command/【MacOS】部署.command' --plan
zsh './【MacOS】部署.command/【MacOS】部署.command' --standalone
```

阅读自述并回车，用 fzf 选择「本地部署」或「服务器部署」。本地访问范围首项为「Cloudflare Tunnel（临时公网）」，也可另选「仅本机／模拟器」或「同一 Wi-Fi 真机调试（局域网）」。Esc、空结果和选择异常均停止。初次无部署时，回车授权Bootstrap所需工具准备，缺少时按 `deploy-tools.lock.tsv` 的固定版本／架构／SHA256引导。已有部署的模式预选只复用健康fzf，避免取得旧锁前写其资源。确认模式后仍核对Go／fzf的官方最新稳定版，确认 Tunnel 后查询 cloudflared 的官方稳定版。缺少时准备，健康旧版可选择升级或保留，已通过检查的目标版直接复用。新工具进入项目外缓存，不覆盖系统安装，不要求预装Homebrew、Node或Python。


**仅本机／模拟器**　提供回环 HTTPS。首次访问前在本机浏览器或模拟器信任公开调试 CA。回环地址以可复制文字显示。用户端与管理端登录页分别预填对应的演示账号和密码，刷新仍可预填，点击「登录」后才提交。[证书信任步骤](../README.md#debug-https)

**阶段进度**　预检、依赖准备、编译和封存分别报告开始与结果。交互终端在同一行更新耗时或倒计时，有计数时同步显示已核对项数，行尾持续旋转。结束时清行并显示结果，纯文本输出和日志不含动画。构建失败见本轮日志，按 Ctrl+C 可取消。
「Cloudflare Tunnel（临时公网）」独立确认后才开启。单项目使用本轮独立合成数据，隔离已有库和 SMTP 配置。脚本严格校验回环 HTTPS，再用浏览器默认信任校验临时网址、健康接口、用户页和已构建的管理页。浏览器用公信 HTTPS 地址，无需导入项目 CA。连接器继续校验源站 CA 和证书主机名。连接器使用 HTTP/2。单项目临时公网演示只预填本轮公开的演示账号和密码。服务器部署关闭预填。

每轮默认倒计时 60 秒。当前进程可用 `TUNNEL_START_TIMEOUT` 将每轮调整为 1 至 300 秒。收到域名后立即验证，提前通过即可使用。倒计时结束时重新读取当前域名并复检一次。若仍未通过，`fzf` 提供以下选择。

- **继续等待** 保留当前连接器，开始下一轮倒计时。
- **重新 Tunnel 穿透** 先回收本轮连接器，再申请新域名。学术后端、调试数据与 JobsIM 保持运行。
- **退回局域网部署** 撤回公网入口，保留同网调试。单项目穿透仅监听回环，菜单对应显示「退回本机部署」。

连接器退出后不能续等。若缺少连接器，可停止或明确选择回退。只有选中回退项并按回车才切换入口。恢复菜单中按 Esc、← 或 Ctrl+C 会停止本轮部署。菜单不可用、选择异常或无法交互时也停止，不发布本地入口。这与网站就绪后的运行菜单不同，运行菜单按 Esc 会保留已启动的服务。

“服务器部署”：保留原监听/数据库配置，编译并前台运行后端，不启动隧道、不开放防火墙。部署方配置反向代理或固定域名入口时使用该模式，并按实际正式方案配置源站与 TLS。

<span id="lan-debug"></span>**同一 Wi-Fi 真机调试（局域网）**

- 从单项目部署的本地菜单选该项，核对 Mac Wi-Fi 私有 IPv4 和实际端口后按回车。脚本绑定该地址提供 HTTPS，使用合成资料、模拟支付和普通认证。配置校验要求账户密码不同且至少 12 个字符，既有短密码可为本轮重新输入。单项目局域网调试为 `customer` 和 `admin` 分别生成不同的临时密码。交互终端在各端分组内将角色、账户、密码分三行显示，临时密码不写入配置或部署日志。
- 电脑浏览器分别使用各组的「本机浏览器」链接。以本轮端口 `8180` 为例，用户端为 `https://127.0.0.1:8180/client/`，管理端为 `https://127.0.0.1:8180/admin/`。两个链接使用独立的回环证书，与局域网共用同一后端。两端登录页分别预填本轮付款人和协调人员的账号密码，点击「登录」后才提交。浏览器若只信任项目 CA 的回环地址，直接打开私网 IP 可能出现 `NET::ERR_CERT_INVALID`。
- 手机连接同一可信 Wi-Fi，核对并信任本轮公开 CA，再打开同网 IP 地址或扫描对应二维码。手机访问任一端时需手动填写账号和密码。例如 Mac 为 `192.168.1.15` 时，在 Safari 打开 `https://192.168.1.15:8080/client/`，也可访问同源 `/healthz` 核对连接。换地址后以终端输出为准。[证书信任步骤](../README.md#debug-https)
- iPhone 调试 Flutter 时使用终端标为“Flutter 真机｜API_BASE_URL”的实际地址，例如 `flutter run -d 'iPhone设备ID' --dart-define=API_BASE_URL=https://192.168.1.15:8080/api/v1`。通过 `flutter devices` 找到设备 ID，系统请求本地网络权限时允许本次调试。关闭运行终端或按 `Ctrl+C` 结束本轮服务。

具体工程相对位置、设备命令与发布边界见[Flutter 用户端](../../代码/项目代码/前端/移动端/Flutter/README.md#start)。

文件模式只允许一个实例使用同一数据目录。后端持有 `../../代码/项目代码/后端/后端代码/data/.server-guard` 的系统文件锁，正常退出后该文件保留；异常退出留下 `.server-lock` 时，只有记录格式有效、系统确认旧 PID 已不存在且文件复核一致，才将旧标记备份为同目录的 `.server-lock.stale-*.bak` 后恢复启动。活进程、不明或损坏锁、符号链接均停止并保留原文件；不要手工删 guard、业务快照或正在使用的锁。恢复仅处理锁标记，账户配置与 `state.json` 保留，详细规则见[后端启动与配置](../../代码/项目代码/后端/后端代码/README.md#run)。

自动Quick路线会在 `../../代码/项目代码/后端/后端代码/.runtime/logs/` 创建本次会话的 `{}` 空YAML，显式传给 `--config`，不读取或改写个人 `.cloudflared/config.yml`，也不复用已有命名Tunnel配置；实际cloudflared子进程局部移除继承的 `TUNNEL_*` 环境，防止已有名称/域名/Token设置改变本次Quick模式，父环境保留。fzf健康探针与实际菜单都局部清空默认命令/选项，随后恢复宿主环境。

可通过当前进程 `GO_BIN`、`FZF_BIN`、`CLOUDFLARED_BIN` 指向已验证的原生工具。显式 Go 或 fzf 路径须达到本轮官方稳定目标，脚本保留其文件。Cloudflare 可由操作者选择保留已通过回源能力检查的旧版。平台是否有当前正式资产以本次官方元数据为准；缺包返回unsupported，不下载另一架构或拿旧锁冒充最新。仅已安装原生工具达到该正式版本且健康时可继续；否则按平台说明另行准备后重试。Alpine仍检查musl执行兼容，不混装edge或glibc。

首次配置时使用 `127.0.0.1:8080`，持久部署需填写独立的 PostgreSQL 19.x 连接串；管理员与客户使用不同的非默认密码，本地调试至少4个字符，服务器部署至少12个字符，校验不通过会持续重问。本地短密码许可仅对本次回环监听的后端进程生效，同源策略与生产账户范围继续保留；临时公网入口只在明确确认后创建，限指定测试者使用。再次启动会复用 `../../代码/项目代码/后端/后端代码/.runtime/config.env`；切换服务器模式会清除调试许可，只重设不合规密码并原子保存，保留其它配置和数据。应先确认监听、账户与数据目标，不要为了重新输入密码删除现有数据或配置。默认文件模式不需要先安装 [**PostgreSQL**](https://www.postgresql.org/)。窗口保持运行，再开一个终端做健康检查。只有选择公网穿透才自动启动 Quick Tunnel。下面手动客户端段落用于替代路线与固定地址。

```shell
curl --fail --cacert '/本轮公开CA目录/root-ca.pem' 'https://127.0.0.1:8080/healthz'
```

服务器模式通过正式反向代理提供 HTTPS 时，内部源站检查使用部署方实际配置的协议。
本机 `/healthz` 应返回成功，`/client/` 和 `/admin/` 应加载本次部署的 Web 产物。只复制 Go 源码不会生成 Flutter 网页；若产物缺失，先按客户端说明构建，再将构建产物随 `代码/项目代码/后端/` 和根目录 `部署/` 一起分发，保留原相对层级。不能用前端“本地演示”页面冒充后端运行成功。

### 3.2、<span id="local-tunnel-tools">本平台手动备选工具与费用</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

默认自动路线使用Cloudflare Quick：零账号、零域名、零隧道套餐费用；主机电费/宽带等仍由使用者承担。适合先验通，地址不固定且无SLA。下面cpolar为大陆网络或固定地址的手动备选，需要自己的账号/Token；不由脚本采购或写入凭据。

从[官方客户端下载页](https://www.cpolar.com/download)选择 Mac 的 M1/Apple Silicon（darwin-arm64）或 Intel 64-bit（darwin-amd64）ZIP，解压到工程外、自己维护的客户端目录。使用终端进入该目录，先检查：

```zsh
uname -m
./cpolar version
```

归档拷贝丢失执行位时，只对核实来源的这个文件执行 `chmod u+x './cpolar'`。手动 ZIP 路线可前台使用，无需先安装系统服务；若已经安装过 GUI/常驻客户端，使用其本地管理页只建本节两条隧道，或先停掉重复客户端再用 CLI。"M1"下载标签对应 arm64 架构，不仅指 M1 芯片。

[**cpolar**](https://www.cpolar.com/) 在官网2026-11-02展示：免费版1Mbps、随机地址、1个在线进程与4条隧道；基础版99元/年、2Mbps、3个保留子域名与8条隧道；专业版149元/年、3Mbps、可自定义域名与2个在线进程。一台电脑上的两个项目可在一个进程内配置两条隧道，数量上无需分别买两份基础套餐；不把两条隧道的带宽相加，实际额度与价格以[官方套餐页](https://www.cpolar.com/pricing)为准。免费/基础普通 HTTP 隧道也可生成公网 HTTPS 地址，专业版“端到端HTTPS”是另一项能力。

需要下载匹配系统和架构的原生客户端，先运行版本检查再配置；不使用关闭证书校验、来源不明镜像或修改系统全局代理来处理下载失败。首次使用隧道会让选定的本地应用变成公网可达；应先确认服务账户、拟公开的两个端口及测试范围。本说明提供操作步骤，不代表已经安装客户端、购买套餐或建立公网入口。

### 3.3、<span id="local-tunnel-two-projects">同一主机上的两个项目</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 手工 cpolar 隧道 | 服务器模式内部回环源站 | 对外 HTTPS |
| --- | --- | --- |
| `academic` | `https://127.0.0.1:8080` | 在学术服务部署的私有配置中先设置 `PUBLIC_BASE_URL` 为此隧道已分配的 HTTPS 入口。页面、`/api/v1/`、私有文件共用一个 HTTPS 主机名 |
| `repair` | 按李林哲项目自己的部署说明 | 李林哲项目整站使用另一个 HTTPS 主机名；先在其项目中启动对应后端 |

两个项目各自保留原数据目录、配置和账号。学术服务的旧 `state.json` 与切换凭据须保留，跨主机切换前先核对独立数据库及角色。默认Quick路线分别在两个项目选择本地模式，会得到两个不同随机HTTPS地址，各窗口只管理本次后端和隧道。选择 cpolar 手动路线时，先确定已分配的 HTTPS 入口，并写入学术服务的 `PUBLIC_BASE_URL`。启动对应的 cpolar 隧道和两项目的服务器模式，核对各自健康响应。只运行本项目时只启动 `academic`。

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

```shell
./cpolar start \
  -config="./cpolar-private.yml" \
  repair academic
```

上述命令在保存客户端和私有配置的目录中运行。单项目将最后的 `repair academic` 改为 `academic`；双项目使用同一个 cpolar 进程显式启动两个名称。不要用 `start-all` 顺带启动旧配置里的 SSH、远程桌面或管理端口。GUI/后台服务与前台 CLI 二选一，避免基础套餐的1进程额度被第二个客户端占用。前台日志中的两个 HTTPS 地址才是本次实际地址，示例不预先假定域名后缀。

### 3.4、<span id="local-tunnel-fixed">从随机地址改成固定地址</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

1、免费版先验证链路。随机地址会变化，不要把它永久写进已经分发的 App；本次停止后新建的地址也不能当作同一稳定地址。

2、需要固定地址时，在 cpolar 后台按套餐保留两个不同的子域名，记录名称和所属地区。只在各自隧道下增加 `subdomain: 实际保留名称`，并把 `region` 改成后台记录的同一地区；其余端口和同源规则不变。名称冲突、地区不匹配或套餐不支持时先处理后台配置，不反复更改业务数据。

3、选择自有域名需要相应套餐、自己控制的 DNS 和有效 HTTPS 证书/服务配置；按[官方自定义域名说明](https://www.cpolar.com/docs)完成域名与证书核验，不能把基础版的“保留子域名”写成任意自有域名。域名、证书和固定地址资格属于部署方账户资源。

4、浏览器使用 `https://实际学术域名/client/` 或 `/admin/`；桌面客户端设置完整 `https://实际学术域名/api/v1`；移动端按模块说明填写/构建相同 API 地址。手机上的 `127.0.0.1` 是手机本身。微信小程序正式发布还须按平台要求配置自有 AppID、HTTPS 合法域名等，不以临时隧道地址代替发布验收。

### 3.5、<span id="local-tunnel-cloudflare">Cloudflare 手动临时与固定隧道</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

备选 [**Cloudflare Tunnel**](https://developers.cloudflare.com/tunnel/) 使用独立的 `cloudflared` 客户端。已有 [**Homebrew**](https://brew.sh/) 时，确认接受新增软件包后可执行 `brew install cloudflared`；或者从[Cloudflare 官方下载页](https://developers.cloudflare.com/tunnel/downloads/)手动下载匹配架构的Darwin包并按该页说明解压。无需为了Tunnel默认安装/升级Homebrew。下例假定 `cloudflared` 已在当前终端可用；若手动解压而未加PATH，用该文件的实际相对路径替换命令名。

自动穿透由部署入口管理。需要手动调试 Quick Tunnel 时，在单项目入口选择「仅本机／模拟器」，确认回环 HTTPS 健康后，使用终端所示公开 CA 同目录的 `root-ca.pem` 和实际 HTTPS 地址。

```shell
quick_config="$(mktemp './cloudflared-quick.XXXXXX')"
printf '{}\n' > "$quick_config"
cloudflared tunnel \
  --config "$quick_config" \
  --no-autoupdate \
  --origin-ca-pool "/本轮公开CA目录/root-ca.pem" \
  --url https://127.0.0.1:8080
```

若同时临时测试维修项目，另开终端并使用该项目自己的公开 CA 与回环 HTTPS 地址，默认端口 8098，两个项目保留各自的随机地址。[Quick Tunnel](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)无需账户或自有域名，但随机 URL 每次创建会变化、停止客户端即失效；仅用于测试开发，无可用性保证，最多200个在途请求且不支持 SSE。大陆不同运营商的实际访问需用目标网络测试，不将免费链路写成大陆加速或稳定性承诺。

需要固定域名时，选择[账号中的命名 Tunnel](https://developers.cloudflare.com/tunnel/get-started/)，先准备托管在 Cloudflare 的域名。创建一个 Tunnel 后分别添加学术、维修两个公网主机名，服务地址填写各自实际配置且可验证的回环 HTTPS 源站，路径留空整站转发，不设置 HTTP Host Header 覆写。按控制台当前平台的原生客户端命令在前台连接，Token/凭据保存在工程外的私有配置中。需要自启动时再单独审阅服务安装步骤；不能因控制台给出安装命令就默认修改系统常驻。Tunnel费用、域名续费及内容/流量限制按所选计划复核。

### 3.6、<span id="local-tunnel-acceptance">公网验收、运行与停止</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

1、先用电脑本机访问健康接口，再让手机关闭 Wi-Fi、通过移动网络访问实际 HTTPS 域名的 `/healthz`、`/client/` 和 `/admin/`。证书错误或路由错误停止排查，不关闭证书验证。测试人员不用安装隧道客户端。

2、用客户账户创建一条带可识别标记的合成需求，刷新并从另一客户端重读；再用管理员查看同一编号。应核实成功响应来自后端，而非“本地演示”缓存。前端 API 回退允许页面继续展示，页面能打开或样例能操作并不能证明穿透成功。

3、验证未登录请求私有接口被拒绝、客户不能读取他人私有文件、上传后可按权限重新下载。当前单文件8MB、每单最多50份/合计64MB，上传请求体还有应用限制；隧道“不限流量”不能取消这些限制。超时写入先查询原操作，保留原幂等键，不换新键重复提交。

4、自动本地模式保留一个运行窗口；手动模式保留后端窗口与隧道窗口。自动本地模式的子日志为入口显示日志名追加 `.server.log` / `.tunnel.log`；Windows分别追加 `.server.stdout.log`、`.server.stderr.log`、`.tunnel.stdout.log`、`.tunnel.stderr.log`。可将 cpolar 的 `log` 配置为工程外私有日志文件，但不要启用包含正文/Token的 HTTP 检查或公开本地管理界面；分享日志前脱敏。后端日志位于 `../../代码/项目代码/后端/后端代码/.runtime/logs/`，实际文件名由启动入口显示。

5、睡眠、合盖、关机、宽带断开或系统重启都会影响访问。MacOS可在需要展示期间使用系统设置中的防睡眠选项，或在单独终端临时执行 `caffeinate -i`，结束按 `Ctrl+C`；它不保证合盖后仍运行。不要默认修改全局 `pmset`，也不要把避免睡眠等同断电保护。 速度取决于主机宽带上行、隧道套餐及真实网络，低访问量也不能保证大附件快速传输。

6、自动本地模式在本项目窗口按 `Ctrl+C`，或入口收到关窗挂断信号 `SIGHUP` 时，脚本只回收本次创建的后端与隧道，不按进程名或端口杀其它服务；后端退出会回收隧道。连接器先退出时保留健康的后端，可重新穿透或回退。Shell先TERM宽限最多5秒，再强制结束本次仍存活的子进程；Windows只操作本次Process对象。手动模式停止时先关闭这两个公网隧道：前台进程按 `Ctrl+C`；GUI/服务模式只禁用对应两条隧道，不停止其它项目的共用服务。再从外部网络发一个新的健康请求，确认入口已不能到达本机；缓存页面仍显示不代表隧道仍在线。长期不用时，在提供商后台撤销对应路由/域名绑定；Token疑似泄露时在后台撤销并重新签发，不能只隐藏网址。

7、随后在后端窗口按 `Ctrl+C`，正常退出后备份整个 `../../代码/项目代码/后端/后端代码/data/` 与有效部署配置。公网域名、隧道停用不会自动删除本地数据；卸载客户端也不等于后台路由已经撤销。密钥/Token与业务备份分开保管，恢复前保留当前数据副本，不用重装覆盖原文件。

### 3.7、<span id="local-tunnel-troubleshooting">常见问题与验证范围</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 现象 | 排查顺序 |
| --- | --- |
| fzf取消/空选/报错 | 业务尚未启动；排查终端是否交互、工具版本能力和日志，再重新明确选择，不使用参数绕过菜单 |
| 没有原生工具资产 | 查看平台/架构与受信仓候选，健康原生工具可按当前进程变量指定；不使用其它架构或修改系统源蒙混安装 |
| 编译通过后后端退出／数据目录被锁定 | 先看终端显示的最近12行脱敏后端诊断，再查本次 `.server.log`；旧进程明确已退出的有效锁由后端备份回收，活进程或不明锁会停止，不能删锁强行共享数据目录 |
| 隧道超时且复检未通过 | 查看 `.tunnel.log`。若已取得域名，按部署日志最后一次校验的路径、curl 退出码和 HTTP 状态排查。重建仅替换连接器。 |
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


## 二、<span id="latest-dependencies">依赖准备与业务版本检查</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

每次正常部署在确认模式后通过[独立Go解析组件](../公共组件/依赖版本/README.md)检查官方最新稳定版：Go使用官方stable元数据，fzf／cloudflared使用各自官方latest release；摘要、文件名、来源与目标架构严格核对。静态锁与旧 `.tools` 仅作Bootstrap或只读候选，不是最终版本上限。`--check`／`--plan` 不联网、不构建解析器、不写缓存，也不接管旧实例。

- 当前平台缓存命名空间为 `~/Library/Caches/AcademicServices/deployment/project-<规范后端路径SHA>/`，按规范后端路径摘要隔离同名项目；工具放 `.tools/<tool>/<os-arch>/<version>`，解析器及临时模块副本放该命名空间的 `.runtime`。不会把公共SDK新写回业务源码 `.tools`，也不改全局PATH。
- 最新元数据的临时网络／限流／5xx失败按既有等待与取消规则仅重试获取；来源、正式标签、结构、摘要失败停止，不用旧锁伪称最新。平台无资产时不跨架构替代。
- 已有工具达到项目要求但低于官方稳定目标时，直接回车确认升级，输入任意内容后回车保留现有工具。Go 须符合后端 `go.mod` 最低版本，fzf 与 cloudflared 须通过实际能力检查。已通过检查的目标版本可直接复用。显式 `GO_BIN`、`FZF_BIN` 继续要求达到官方稳定目标，原路径由操作者维护。cloudflared 升级失败后，仅在原工具复检通过时继续尝试穿透。
- 后端与二维码业务库使用临时 mod／sum 副本限时检查当前模块路径。二维码只报告。发现后端更新时，直接回车应用候选，输入任意内容后回车保留当前锁。候选下载、版本校验及 Go 回归通过后，写入源码 `go.mod` 和 `go.sum`，以后部署沿用。回归失败保留原锁并继续构建，锁文件并发变化或发布异常会停止。构建使用临时 modfile 和 `-mod=readonly`。客户端依赖由对应工程维护。
- 候选回归使用测试自己的配置，隔离本轮部署的监听、证书、数据库和账号。终端显示「后端依赖更新及回归通过，已写入源码 go.mod 与 go.sum」后，锁文件才已更新。若回归失败或发布前关窗，下次检查仍可能报告原有更新。
- 外置缓存使用独立before／after、originals及归属子收据；反部署只撤回本项目有依据且未后改的新增或替换内容，原有、后改、仍活用或归属未知的对象保留并报告，不按整个共享缓存目录删除。生命周期核心仍留在本平台部署／反部署原生脚本。
- 再次部署时，终端分开报告项目外缓存扫描和清单比对。扫描进度同步到部署日志，清单只记录资源。比对失败时按终端路径核对上次封存与本轮清单。[外置缓存协议](../README.md#latest-dependencies)

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>
**扫码访问**　部署结果先列用户端，再列已构建的管理端。每组列出浏览器地址和可用的测试信息。有手机入口时，同组显示二维码和本地页面链接。`#entry-1` 定位用户端，`#entry-2` 定位管理端。二维码只包含访问地址。支持颜色且足够宽的终端直接显示黑白码。本地二维码页显示为保留中文路径的绿色下划线 `file://` 链接，在 Mac 终端按住 `⌘` 双击打开。窄终端、非 TTY 或 `NO_COLOR` 下也可通过输出的页面链接查看二维码和保存图片。二维码在本机生成。隧道地址变化会重新生成，退出时页面标记失效。

服务器可通过环境变量或 `.runtime/config.env` 的 `PUBLIC_BASE_URL=https://实际域名` 指定不含账户、查询参数或片段的基地址；脚本验证公网证书及健康响应后才显示网址和二维码。未配置时以项目 CA 在原回环端口提供本机 HTTPS，仅部署主机可访问。二维码辅助失败只告警，原 URL 与健康服务保留，产物仍由反部署清单管理。详见[二维码输出、固定依赖与使用边界](../公共组件/地址二维码/README.md)。


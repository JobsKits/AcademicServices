# Windows 部署入口

## <span id="deployment-flow">部署流程</span>

[运行脚本](./【Windows】部署.ps1) · [配对反部署流程](../【Windows】反部署.ps1/README.md#undeployment-flow) · [系统部署说明](../README.md#deployment-flow)

```mermaid
flowchart TD
    start["【Windows】部署.ps1"] --> args{"运行方式"}
    args -->|-Check 或 -Plan| preview["只读检查或显示计划后退出"]
    args -->|交互部署| consent{"阅读自述后回车？"}
    consent -->|否| stop["取消或报告失败，结束本轮"]
    consent -->|是| source{"Windows 系统和源码匹配？"}
    source -->|否| stop
    source -->|默认| kit["选择并校验 JobsIMKits 目录"]
    kit --> joint{"选择接入方式"}
    joint -->|取消| stop
    joint -->|联合调试| lan["确认局域网地址，可另行确认公开"]
    lan --> debug["校验 JobsIM 来源，使用隔离数据"]
    debug -->|跳过业务库归零询问| origin
    joint -->|线上| online["核验现有 JobsIM 的 HTTPS 和授权"]
    online --> reset
    source -->|-Standalone| single["已有部署先选本轮模式"]
    single --> reset
    reset{"是否申请数据库归零？"}
    reset -->|直接回车，保留数据| origin
    reset -->|输入内容后回车，申请归零| origin
    origin["核验并交接旧会话，保存部署原点"] --> policy{"已申请归零？"}
    policy -->|是| clear["按共用菜单核对数据、备份和归零操作"]
    clear -->|失败或取消| stop
    clear -->|完成或无可处理数据| config
    policy -->|否| config
    config["首次单项目部署选择模式"] --> setup["检查工具、账户与访问配置"]
    setup -->|失败或取消| stop
    setup -->|通过| build["构建后端并签发 HTTPS 证书"]
    build --> connect{"联合调试？"}
    connect -->|是| jobs["启动或连接独立 JobsIM，核验就绪回执"]
    jobs -->|失败| stop
    jobs -->|通过| launch
    connect -->|否| launch
    launch["启动学术后端，核验 PostgreSQL 19.x 与 HTTPS"] --> healthy{"服务健康？"}
    healthy -->|否| stop
    healthy -->|是| access{"访问方式"}
    access -->|本机、局域网或服务器| ready["显示已验证的访问地址"]
    access -->|临时公网| tunnel{"隧道可用且校验通过？"}
    tunnel -->|是| public["只显示已验证的临时公网入口"]
    tunnel -->|复检失败、连接器缺失或退出| recovery{"选择穿透处理方式"}
    recovery -->|继续等待，限存活进程| tunnel
    recovery -->|重建| retry["回收旧隧道，申请新域名"]
    retry --> tunnel
    recovery -->|明确选择退回| fallback["回收隧道，联合调试回到局域网，单项目回到本机"]
    recovery -->|取消、无法交互或菜单异常| stop
    fallback --> ready
    public --> run
    ready --> run["前台运行，退出时回收本轮进程并保留记录"]
```

## 运行说明

只有实际需要下载且已锁定 SHA-256 的公开归档才会选路。系统 curl 查询 [Cloudflare](https://www.cloudflare.com/cdn-cgi/trace) 出口地区，仅使用地区码。境外、港澳台和地区未知时只测官方源。确认在中国大陆时，才对官方源及 Go 的[阿里云镜像](https://mirrors.aliyun.com/golang/) 读取 64 KiB 样本。大陆优先使用可用镜像。若首选低于 128 KiB/s 且另一条更快，改用快线。有备选时，首次传输持续 20 秒低速或遇到可重试的网络故障会切换线路。重试前重新核对地区，境外和地区未知时不会沿用大陆镜像。完整归档仍按原有摘要核验，校验失败不执行。 默认 Go 模块源按同一规则测试固定公开模块后排序，保留 `direct` 回退和显式 `GOPROXY`、`GOENV` 配置。

正常入口手输或拖入 JobsIMKits 组件目录或指向该目录的 `.lnk` 文件夹快捷方式、目录符号链接、目录联接（Junction）。脚本只读取链接的目标路径，按真实目录校验项目归属、清单和 Web 摘要后选择调试或线上。空回车、失效链接、非目录目标或组件校验失败时继续询问。结束输入或按 `Ctrl+C` 可取消。原本地及服务器菜单通过 `-Standalone` 进入。 [联合部署操作](../README.md#jobsim-deployment-modes)

「本地调试访问方式」默认「局域网 IP（同网真机，默认）」，也可选「局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）」。先确认同网地址。选择临时公网时还须确认公开。部署自动启动本轮 JobsIM 并核验私有回执。穿透成功后只显示已验证的公网入口。局域网调试时，电脑浏览器菜单使用已核验的 `127.0.0.1` 链接，扫码和 Flutter 真机继续使用局域网 IP。部署机和手机分别确认公开 CA 的信任范围。

穿透使用 HTTP/2。默认等待 60 秒，域名和 HTTPS 提前就绪即可访问。到点后自动复检一次，仍失败时用 `fzf` 继续等待、重新 Tunnel 穿透或退回局域网部署。连接器缺失或退出后只可重建或退回。退回须明确选择，单项目退回本机。按 `Esc`、`←` 或 `Ctrl+C`、无法交互或菜单出错时，取消并回收本轮服务。[穿透设置和诊断](../README.md#local-tunnel)

使用 `-Standalone` 再次部署时，先用现有 fzf 完成模式和访问范围选择。选择 Cloudflare Tunnel 时先确认公开，再停止当前工程的旧会话。取消选择或公开时，旧会话继续运行。

联合调试与单项目临时公网自动使用本机已登记的学术 PostgreSQL 19 库建立本轮独立模式。显式设置 `ACADEMIC_DEBUG_DATABASE_URL` 可指定专用调试库。部署中无需手输调试连接串，JobsIM 自行管理数据库。 [学术数据库配置](../../README.md#postgres19-cutover)

新用户注册须用验证码绑定邮箱。正式发信需在后端的私有 `.runtime/config.env` 中配置可用的 SMTP 发件服务，或从启动进程传入。首次创建的配置已列出注释模板。 联合调试默认隔离邮件，需显式传入独立调试 SMTP 并设置 `ACADEMIC_DEBUG_SMTP=1`。 [配置与收件验收](../../README.md#email-verification)

服务器与线上模式在原回环端口提供 HTTPS。公网反向代理使用终端打印的 HTTPS 源站地址和公开 CA，在证书和健康检查通过后提供对外地址。[服务器 HTTPS](../../README.md#server-https)

**当前依赖流程：** 模式确认后每次核查官方最新稳定Go／fzf，本地模式另查cloudflared；缺失时先按旧锁引导，再用标准库解析器取得最新资产并校验。工具采用项目外、按规范后端路径隔离的版本缓存，外置缓存另有原点与恢复收据。后端及二维码业务库仅限时报告更新、独立回归后更新，源锁不变；退出3提示未完成后按锁构建，退出2停止核对，取消传播。`--check`／`--plan` 保持只读；客户端工程不被自动更新。详细版本、缓存与失败边界见[本平台依赖流程](../README.md#latest-dependencies)。

开始部署预检时，终端会显示当前阶段。交互终端在同一行更新耗时或剩余秒数，有实际进度时显示项数或下载量，行尾的 `| / - \` 循环转动。阶段结束或中断时清除动态行。日志和重定向输出只保留静态消息。已有部署在核验通过后提示准备打开所选的归零菜单。旧程序离线编译时继续显示耗时。可着色的控制台用绿色打印通过的阶段，日志保留纯文本。[部署预检与恢复协议](../../README.md#lifecycle-protocol)

部署成功后可在当前终端的 `fzf` 菜单打开前端用户页、后端管理页或两者，也可跳过。测试部署的本机用户页与管理页支持直接打开、刷新和菜单预填，点击登录后才提交。联合穿透可在菜单为两端选择本机预填或公网手动登录，隧道保持运行。单项目局域网为两端分别生成临时密码，隔离公网演示可预填已公开的演示账号。线上和服务器模式不预填。直接访问本机或局域网时可先打开本轮公开 CA 并核对信任。[各模式预填范围](../README.md#admin-prefill) · [打开页面与证书信任](../../README.md#debug-https)

## 当前商城页面与Demo模式

本地部署＋内网穿透固定使用 `DEMO_MODE=1`、`PAYMENT_MODE=mock`。单项目 Tunnel 每次使用独立演示数据和临时客户密码，登录页展示演示账号，支付按模拟成功处理。已有文件库、数据库和邮件配置保留。联合调试沿用隔离数据和独立 JobsIM。服务器部署显式设 `DEMO_MODE=0`，覆盖继承的Demo开关，接口不返回密码；支付沿用显式进程配置，未设置时由后端默认mock。这两个开关不写入 `.runtime/config.env`，终端日志不打印密码；Windows退出时还原调用进程原有环境。

入口按各自 `index.html` 是否存在，分别优先选用 `代码/项目代码/前端/PC端/Web` 与 `代码/项目代码/前端/后台管理端/Flutter/Dist/ShopAdmin`。完整工程请保留用户端静态源码和管理端构建目录；独立后端分发未携带对应构建包时，分别回退到 `代码/项目代码/后端/后端代码/client-web`、`admin-web` 随包页面。启动日志显示最终目录，不自动构建Flutter、不复制或覆盖静态目录及运行数据。路径从脚本自身位置解析，改名、中文空格和工程外启动不影响选择。

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../../README.md#lifecycle-protocol)。

本包承载唯一部署实现；平台目录中的 [【Windows】双击部署（快捷入口）.cmd](../【Windows】双击部署（快捷入口）.cmd) 与同级 [CMD 启动器](../【Windows】部署.cmd/【Windows】部署.cmd) 均使用此处的部署逻辑。

保持根目录的 `代码/` 与 `部署/` 并保留原相对层级 与两个同级脚本包；CMD调用原生Windows PowerShell，未安装Node/Python/Homebrew。联合调试还需 PowerShell 7.4 或更新稳定版。正常单项目部署预算为64位2核、4 GiB可用内存、20 GiB空闲SSD；图形整机至少8 GiB，数据增长另计。

**扫码访问**　终端先列用户端，再列管理端。每组电脑链接下方的本地页面链接直接定位该端的二维码，可扫码或保存 SVG／PNG。局域网模式中，电脑按钮使用已核验的回环链接，二维码和复制框保留手机地址。回环校验失败时跳过电脑菜单和二维码页，仅显示手机专用地址。二维码不经过在线服务；隧道地址变化会重新生成，退出时页面标记失效。服务器可通过环境变量或 `.runtime/config.env` 的 `PUBLIC_BASE_URL=https://实际域名` 指定不含账户、查询参数或片段的基地址；脚本验证公网证书及健康响应后才显示网址和二维码。未配置时以项目 CA 在原回环端口提供本机 HTTPS，仅部署主机可访问。二维码辅助失败时保留已验证的入口和健康服务，产物仍由反部署清单管理。详见[二维码输出、固定依赖与使用边界](../../公共组件/地址二维码/README.md)。

## 本地部署＋内网穿透

**关闭此运行终端，服务将结束**。确认部署模式并开启日志后只提醒一次。支持颜色的终端用红色显示，非交互环境、`TERM=dumb` 或 `NO_COLOR` 使用纯文本。当前窗口管理本次后端与隧道，关闭终端或按 `Ctrl+C` 结束本次临时服务，业务数据与账户配置保留。

从本包目录开始，PowerShell运行：

```powershell
powershell.exe -NoProfile -File '.\【Windows】部署.ps1' -Check
powershell.exe -NoProfile -File '.\【Windows】部署.ps1' -Plan
powershell.exe -NoProfile -File '.\【Windows】部署.ps1'
```

阅读自述回车后，默认选择 JobsIMKits 和接入模式。传入 `-Standalone` 可单独部署本地或服务器环境；取消/空/非法结果不启动业务。静态锁只用于引导；选模式后每次检查Go／fzf及本地模式的cloudflared最新稳定版，达到版本且健康才复用，否则校验后采用项目外缓存；不改全局PATH/执行策略/防火墙/自启。首次两个密码不同且至少12位，持久部署使用[独立业务库](../../README.md#postgres19-cutover)。

本地部署的回环和选定私有 IP 使用 HTTPS，自动公网穿透严格校验 HTTPS 源站。首次打开浏览器前核对并信任终端所示的公开 CA。[证书信任步骤](../../README.md#debug-https)

本地模式确认公网后先检查本次后端健康，再建免费Cloudflare Quick随机HTTPS，无需账号/域名。服务器模式不建隧道。Windows ARM64若本次官方latest无原生资产，不得改下x64包；仅达到最新正式版本且健康的已装原生工具可继续，否则按平台说明另行准备或使用cpolar备选。Ctrl+C只回收本次Process对象，保留数据。

Quick无SLA、地址会变、200在途、无SSE，大陆需实测。端口学术8080、维修8098，每项目独立HTTPS整站同源，保留公网Host。以移动网络验health、真实登录写入重读和私有文件权限；页面演示不算通过。详细cpolar/固定域名、日志和备份见[Windows说明](../README.md#local-tunnel)。


## 部署原点与反部署

部署变更前由本脚本内嵌的原点函数保存原文件、摘要、权限及数据归属；封存实际产物后可由 [反部署快捷入口](../【Windows】双击反部署（快捷入口）.cmd) 进入。先关闭部署运行窗口，可使用[共用数据库归零](../../README.md#database-reset)，跳过则保留数据。后续变更、共享未知对象或缺少原点按协议保留。完整规则见[反部署说明](../【Windows】反部署.ps1/README.md)。跨操作系统的原点不能相互覆盖。 部署前直接回车跳过归零，输入任意内容后回车进入归零。


<!-- JOBS_TERMINAL_STYLE_V1:BEGIN -->

> Windows 终端配色保护：支持完整颜色查询的交互控制台会先保存当前会话默认前景、背景与16色色表，再临时使用黑底白字和统一强调色；正常结束、业务失败及可捕获中断后恢复。用户运行中自行改动的颜色保留并提示，不修改用户主题、共享 Profile、注册表或全局策略。快照不包含进入前任意叠加的临时文字样式。非控制台、重定向、`NO_COLOR`、Sourcetree 及无法可靠保存／恢复颜色的环境保持原状态或降级为纯文本。

> 强制结束进程或终端崩溃无法保证自动恢复。恢复失败时保留并提示本轮 `%TEMP%\JobsTerminalStyle-<PID>-*.ps1` 恢复脚本，需在原控制台核对后运行；不要通过重置用户配置恢复。`-ExecutionPolicy Bypass` 如被入口使用，仅作用于本次子进程，不持久修改策略。

> 验证范围：已完成 PowerShell 语法、参数／退出与隔离生命周期核验；Windows 原生控制台的显示、按键与 `Ctrl+C` 实机验证尚未完成。

<!-- JOBS_TERMINAL_STYLE_V1:END -->

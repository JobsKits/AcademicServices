# 知序 · 原生桌面与 Web 资产盘点

![Jobs出品，必属精品](https://picsum.photos/1500/400)

[toc]

---

## 🔥 <span id="前言">前言</span>

用户确认桌面改为 MacOS／Windows 各自原生实现，并提供适配手机竖屏的 Web。原 Python 实现保留为迁移参考，不再作为默认交付。以下只记录当前基线，构建、运行及业务验收分别登记。

## 一、<span id="assets">入口与行为</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 资产 | 行为及默认值 | 持久化／生命周期 | 代码位置 | 差异与验证 |
| --- | --- | --- | --- | --- |
| 原 Python 买方商城 | 三分类9商品、账户注册找回、订单、模拟支付、交付确认评价、头像 | 原设置与运行数据保留 | `代码/项目代码/前端/PC端/Python/` | 迁移来源，原 Qt 成品不代表新端 |
| MacOS 原生买方客户端 | SwiftUI；商品、详情、购买、订单、账户与设置 | 偏好保存语言／主题／连接；会话及演示订单仅内存 | `代码/项目代码/前端/PC端/MacOS/` | 实现及构建状态在验证节登记 |
| MacOS 认证门与访客导航 | 订单／个人中心访客点击直接开认证并保留目标；三张独立滑动卡片，取消不跳页，登录后消费目标 | 注册／找回的独立草稿只在认证门内存，关闭清除；密码眼睛与键盘可用 | `MacOS/Sources/AuthDoor.swift`、`ZhixuMac.swift` | 无顶排三按钮／保存型认证动作；减少动态效果即时切卡；真实数据空态保留重载，认证空态只引导登录 |
| MacOS 本地演示认证 | 回环／localhost加明确Demo或本地离线门禁；上方买方身份、下方预填凭据，密码默认明文可切密文 | 在线取服务实际买方凭据；离线customer/customer2；注册／找回先API，隔离验证码与盐哈希账号只内存 | `MacOS/Sources/LocalDemoAuth.swift`、`ShopStore.swift` | 远程不预填／不演示登录回退；真实401不回退，不伪造管理员能力 |
| Windows 原生买方客户端 | C# Windows Forms；同一商城接口与买方流程、访客直接认证／返回原目标、三张认证卡／密码眼睛 | 用户专属偏好；会话及演示订单仅内存 | `代码/项目代码/前端/PC端/Windows/` | 原生 EXE 构建与实际 Windows 运行分别验收 |
| Web 买方商城 | 标准 HTML／CSS／JavaScript；宽屏与320px起竖屏 | 本地仅偏好；登录会话与演示订单仅内存 | `代码/项目代码/前端/PC端/Web/` | 服务端 `/client/` 入口；检查实际布局及关键流程 |
| 数据库与版本 | 商城页脚公开链接，独立标签页查看[报告](../代码/项目代码/前端/PC端/Web/databases.html)，无需登录 | 只读语言和主题偏好，不访问业务接口，不保存新数据 | `代码/项目代码/前端/PC端/Web/` 的 `index.html`、`databases.html` 与语言资源 | 沿用商城，无独立官网。[DB-01](../测试/测试与分级验收/测试与分级验收.md#cases) 的静态回归、Go 路由及本地 HTTPS 浏览器验收通过。未部署或真机复测 |
| 分平台脚本包 | 八个系统的双击入口分别转交本平台部署或反部署脚本。脚本与目录同名，五个 Linux 发行版各用其系统名。每包 README 含流程图，Windows 另有 CMD 转发图。 | 双击方式、确认步骤及原有状态目录保留。联合调试按新路径定位匹配的 JobsIM 实现。 | [17 个脚本包和流程图](../部署/README.md#deployment-shortcuts) · [隔离测试](../测试/部署/README.md) | 已验脚本与包同名、索引和图源、桌面快捷转发、联合调试夹具与 PowerShell 解析。部署和恢复仍需对应系统实机验收。 |
| 原生部署业务数据库 | 八系统正常部署核验外部 PostgreSQL 19.x。持久实例旧快照首次事务导入。远程连接按证书和主机名校验。联合调试和公网 Demo 默认核验本机已登记的学术库，在其中创建本轮独立模式。可提前指定学术专用调试库，部署时无需输入调试连接串。JobsIM 使用独立实例 | `academic_runtime_state` 保存资料、附件及业务账。旧 `state.json` 原样保留，`data/.postgres-cutover.json` 及数据库登记保持目标绑定，归零和备份前双重核对 | `internal/platform/deployment_postgres.go`、各平台部署入口 | PostgreSQL 19.0 隔离验收通过。已登记库的调试验证见下表。本机业务快照已实际迁入本机 PostgreSQL 19.0 专库并比对一致，私有配置已切换，应用未启动。 [切换说明](../部署/README.md#postgres19-cutover) |
| 再次部署读取手工配置 | 八个平台在预检中校验本项目已登记的私有 `.runtime/config.env`，接受保持归属和权限的 `DATABASE_URL`、SMTP 等内容修改 | 校验通过的修改存入该平台的私有备份，保留首次部署原点和原件。反部署保留已归档的手工配置，并显示未完全恢复 | `部署/` 内各平台的部署与反部署入口 | 真实故障清单只读复核确认唯一差异为迁移后的数据库配置。六项 POSIX 隔离回归通过，覆盖私有备份、无效配置拦截、反部署保留及 JobsIM 日志封存。Windows 验证脚本在 MacOS PowerShell 上通过 126 项隔离断言。 [配置与恢复协议](../部署/README.md#lifecycle-protocol) |
| 技术文档离线交互图 | [部署流程阅读版](../部署/部署流程阅读版.html)和[工程总览](../代码/工程总览/工程总览阅读版.html#section-4)支持捏合、滚轮、拖动和键盘缩放，初始按图表视窗适配 | 视窗位置和比例只在当前页面内保留，重新打开恢复初始视图 | `需求/阅读资源/` 的离线 Mermaid 和缩放组件 | 部署流程由各平台说明同步，各既有代码地图及需求阅读版复用同一接口。验证见下节。 |
| Web 管理端与部署访问菜单 | `/admin/` 为现有 Flutter 管理后台，`/client/` 为买方端。部署完成显示各端的当前网址；桌面终端用 fzf 按需打开 | 管理端复用既有鉴权，菜单退出不影响后端运行；本项目交付买方和运营入口 | 根 `部署/` 下各系统入口，后端 `代码/项目代码/后端/后端代码/internal/platform/http.go` | MacOS 双模式隔离回归 31 项，Shell 与 PowerShell 解析及路径专项 4 项通过。用迁移后的 Go 源码构建并隔离启动，买方页、管理页及 Flutter 脚本均返回 200，匿名后台 API 返回 401。Go 76 项通过、2 项环境跳过。Windows、Linux、FreeBSD 实机部署待验。 |
| 1.0.0 联系中间人 | Web 和 Flutter 首页提供右下角拖动入口，默认同页小窗，独立页由宿主导航 | 拖动位置在挂载期间有效。退出或切换身份清理聊天展示与上传上下文。独立 JobsIM 持久化会话和图片 | `代码/项目代码/前端/PC端/Web/order-chat.js`、`代码/项目代码/前端/移动端/Flutter/lib/Shop/app.dart` 及随包 JobsIM 组件 | 标准 Web 已连独立 JobsIM 实测同页流程。JobsIM 组件分别通过浏览器拖动和新页回调，Flutter 组件测试通过，真机待验。[接入评审](../需求/项目需求与开发评审/项目需求与开发评审.md#jobsim-business-bridge) |
| 1.0.0 人工收款与订单协作 | 按订单和付款阶段发送截图，付款人申报、协调人员核款。双方备注独立，默认对对方可见。课程同单分别核算试听费与正式课费 | Go 保存业务记录、截图引用、幂等和备注。隐藏备注在读端由后端过滤。JobsIM 保存附件 | `代码/项目代码/后端/后端代码/internal/platform/shop_manual.go`、`shop_course.go`、Web `order-chat.js`、Flutter `manual_order.dart` | 已完成 Go、真实双服务 Web 浏览器和 Flutter 隔离验证。旧模拟支付证据单列，实际资金与移动真机待验。[支付评审](../需求/项目需求与开发评审/项目需求与开发评审.md#manual-payment-v1) |
| 主题与十语言 | 白天／黑夜／系统；简繁藏英日法西德俄韩，默认简中／系统 | 偏好持久化，切换立即生效 | 各端消费 `Web/Assets/shop_strings.json` | 商品内容保留商家原文 |
| API与演示 | 客户端默认 `https://127.0.0.1:8080/api/v1`，标准 Web 优先使用当前 HTTPS 原点。请求超时默认 2500 毫秒，可配置 | 已保存的回环 HTTP 地址迁移到 HTTPS，远程明文地址需重新填写。真数据与演示隔离，未知写入状态保留幂等键 | 各端数据仓库、Flutter `lib/Data/debug_tls_io.dart` | Web、Flutter、小程序、鸿蒙逻辑和 Swift／C# HTTPS 流程已验。Android 模拟器使用 `adb reverse`，公开项目 CA 可随 Android 调试构建显式传入，设备待验 |
| 本地素材 | 复用项目品牌、三张运营图与既有字体 | 成品随包，网络图失败保留本地图 | `Web/Assets/`；各成品资源目录 | 原素材来源与OFL许可随包；未修改字体二进制 |
| 轮播与头像 | 接后台运营图、分页、外链和头像；Mac手势、Windows原生控件 | 原生4.5秒／Web5秒前台轮播；服务端明确空数组隐藏运营位 | 各原生UI与Web `shop.js` | 数据URI／HTTP(S)图及本地兜底，目标系统交互详验另列 |
| 桌面头像与个人心情 | 头像点击打开8款预埋／本地PNG/JPEG/GIF；Mac另支持WebP，最大20MiB，保留GIF原始帧；头像下编辑图标，默认“慢慢来，每一步都算数。” | 在线资料随账户存服务端；Mac离线演示按身份存进程内，切地址清除；Windows离线资料仅本会话，不上传；后台／减少动态效果暂停Mac动图 | Mac `ProfileView.swift`／`NativeForm.swift`、Windows `NativeAvatarDialog.cs`／`Program.cs` | 本地资源与许可见`Web/Assets/Avatars/README.md`；HTTP双帧字节与后端重启已验，GIF实际播放另记 |
| 桌面账户下拉 | 用户名下拉只含切换账号／退出，退出红底白字；个人页移除重复退出 | 切换先撤销当前会话、打开正常认证，保留目标；取消回首页 | Mac `ZhixuMac.swift`、Windows `NativeHeaderControls.cs`／`Program.cs` | 操作与截图实测状态见本轮验收，不把源码等同目标系统实测 |
| 桌面资料与订单入口 | UID取系统账号ID只读；邮箱、手机号不验证且含空白原样保存；个人中心订单入口跳同一顶部订单页；仅Demo显示演示版 | 新增phone/mood；独立保存已验证AuthEmail，联系邮箱编辑不改变登录／找回身份；局部字段可单独更新／清空 | 两端Store、Mac `Models.swift`；Go `auth.go`／`model.go`／`store.go` | 新增真实Store与后端回归已验原样、UID注入、局部更新、重登与文件重启；正式认证流程保留 |
| 桌面首页／设置／订单布局 | 主副标题一空格同排；轮播减半且图片等比；最小960×600；分类按图标／文字／大数字横排联动，整卡详情与左箭头返回；设置左对齐；订单状态卡带实际数量并联动，空态居中筛选栏下数据区 | 保留导航、主题、语言与API优先；设置连接项仅Demo；资料下方重复退出入口移除 | Mac `ZhixuMac.swift`、Windows `Program.cs`／`NativeCategoryPager.cs` | 新版Mac截图及追加窗口／账户菜单要求的实际验收见下表；Windows只有交叉构建，不外推实机 |
| 源码与资源核对 | 两端构建均输出 `SourceManifest.sha256`／`ResourceManifest.sha256` | 使用相对源路径与SHA-256，不固化开发机位置 | MacOS／Windows构建入口与成品 | 产物与当前自维护源、随包资源可逐项核验 |
| 注册与密码找回 | Web、MacOS、Windows、Flutter 和微信小程序的注册入口都将邮箱标为选填。默认填写邮箱时显示并要求验证码，清空邮箱可用用户名和密码注册。管理端「设置 → 注册与邮件」可变更填写邮箱时的验证策略 | 后端持久化用户名、密码哈希及实际提交的邮箱。通过验证的邮箱用于登录及找回，未验证地址只作联系资料。开关持久化，旧数据及客户端配置读取失败默认要求验证已填写的邮箱。注册表单不保存密码或验证码 | Go `auth.go`、Web `shop.js`、MacOS `AuthDoor.swift`、Windows `NativeAuthDialog.cs`、Flutter `Shop/auth.dart`、小程序 `Pages/Login/` | 源码已实现，运行与设备验收见下表。[接口约束](../需求/项目需求与开发评审/项目需求与开发评审.md#data) |
| SMTP 部署与发信 | 八个平台从私有 `.runtime/config.env` 或启动环境加载发件配置。支持 STARTTLS 和隐式 TLS，联合调试默认停用，设置 `ACADEMIC_DEBUG_SMTP=1` 后可接独立测试 SMTP | 配置在后端机器保留，进程启动时读取。验证码保留原用途、有效时长及重发策略。邮箱留空的注册不发邮件 | 根 `部署/` 各平台入口、Go `auth.go`／`http.go`、Flutter `Shop/registration_settings.dart` | 跨平台配置和隔离 SMTP 实测通过。正式发件账号及外部邮箱送达待验。[邮箱验证码部署](../部署/README.md#email-verification) |
| 标准 Web 首页与访客认证 | 移除重复「学术商城」标题，保留首屏主文案和商品。详情入口使用填充圆角按钮。访客点「我的订单」或「我的」立即打开登录弹窗 | 两张及以上轮播图默认每 5 秒切换。暂停条件随本页交互和页面可见状态恢复。认证切换保留目标，取消时不进入私有页 | `代码/项目代码/前端/PC端/Web/shop.js`、`shop.css` | 21 项 Node 夹具通过，Chromium 受控接口实测详见本轮验证 |
| 部署后打开页面及公开调试 CA | MacOS 分开列出电脑浏览器链接和手机二维码，按用户端、管理端分组。本地二维码页用保留中文路径的绿色下划线链接，可在 Apple 终端按住 `⌘` 双击打开。运行菜单可打开一端、两端或公开调试 CA。Esc 或 ← 返回结果，回车重开，Ctrl+C 或菜单停止本轮 | 公网验证通过时优先显示公网地址，联合调试局域网作为备用。回退后，联合调试电脑使用回环地址，手机使用同网地址。单项目穿透回退至本机。仅本机／模拟器展示回环 URL。其他平台继续按需打开网页 | MacOS `show_deployment_access`、`show_loopback_browser_access`、`offer_deployment_browser` 和 `地址二维码/main.go` 的 `localPageLink` | 真实 fzf 与 MacOS 伪终端已核对返回、重开、停止和服务保持。隔离用例覆盖公网与局域网回退、地址替换和二维码故障时保留地址。Chrome 已直接打开日志中含中文、空格及特殊字符的本地文件链接，核对两端地址及结束后的页面失效。Apple 终端手势、手机和真实公网待验。[部署阶段及证书约定](../需求/项目需求与开发评审/项目需求与开发评审.md#macos-lan-debug) |
| MacOS 联合调试凭据与管理端预填 | 调试就绪自动显示 `customer` 与 `admin` 账号密码。支持颜色的终端整行标绿，私有日志保留纯文本。局域网随机 6 位十六进制，临时公网随机 16 位 | 凭据只写当前用户独占的 `0600` 本轮日志。打开管理端时，后台预填票据绑定已验证的 HTTPS 源、5 分钟有效，仅可用一次。登录仍由页面正常提交，正常 URL 和二维码走常规入口 | MacOS `configure_integrated_debug`、`show_debug_deployment_accounts`、`open_academic_admin`，后端 `internal/platform/deployment_admin_prefill.go` | Go 回归通过授权、错源、过期、重放、生产禁用。已构建后台 Web 并核对两份静态目录各 45 个文件。隔离 Chrome 以模拟 HTTPS 接口实际显示已填充的登录框，核对票据已从地址移除、没有自动提交。真实设备和公网部署待验。 [部署访问入口](../部署/README.md#deployment-browser-access) |
| 业务链路 HTTPS | 本机、同网、临时穿透和服务器统一提供 HTTPS。线上反向代理先核验项目 CA，再经 HTTPS 回源。客户端默认 HTTPS，旧的本机 HTTP 设置迁移到 HTTPS，远程明文 API 需重新填写 HTTPS 地址 | 同网调试按连接地址选择本轮私网或回环证书，复用项目 CA 与同一会话密钥。两个监听共用端口和退出流程。服务器源站证书最长 90 天。当前 Chrome 仅为 `localhost`、`127.0.0.1/32`、`::1/128` 保存项目 CA 信任 | 八平台部署入口、Go `cmd/server/debug_tls.go`、`serveLANDebug` 及 `internal/platform/http.go`、客户端 API 地址校验 | MacOS Chrome 在现有回环信任下打开实际用户端和管理端 Web，使用隔离内存数据。Go 双监听已验地址、端口冲突和统一关停。MacOS 本机原会话与隔离生产代理均已验证。独立域名与真机待验。[部署与证书说明](../部署/README.md#server-https) |
| Web 调试 HTTPS Tunnel | MacOS／Windows 联合调试在默认局域网选项之后提供「局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）」。单项目调试保留原 Tunnel 入口。确认公开后体检部署依赖、查询稳定版、安装缺失连接器或尝试升级。公信 HTTPS 探测健康接口、用户页和已构建管理页，通过才发布网址与二维码 | 浏览器无需导入项目 CA，回源校验证书链及主机名。单项目 Demo 使用独立数据、临时账号和模拟支付。联合调试仅穿透学术服务。默认 60 秒倒计时后复检一次，失败可续等、重建或回退。只替换连接器，回退后联合调试保留同网服务，单项目保留本机服务。关窗回收本轮进程 | 八平台部署入口 `wait_for_tunnel_url`／`Wait-TunnelReady`、`choose_tunnel_recovery`／`Select-TunnelRecovery`，FreeBSD 签名软件仓 `ensure_freebsd_tunnel_dependency` | MacOS 真实 fzf、PTY 和模拟公网已验证倒计时、到点复检、续等、重建、回退和退出。Windows 经跨宿主 PowerShell 隔离验证。真实公网、手机和其它系统原生验证待验。 [访问与版本准备](../部署/README.md#debug-https) |
| 数据库数据归零 | 八平台独立入口先展示停机动作，回车后核验并停止当前受管学术会话，在操作锁保护下进入归零菜单。部署前选择归零后确认停机，反部署在既有确认前展示停机动作。fzf 默认备份至系统桌面，支持自定义目录。不备份直接归零须输入原样全大写 `YES`，支持着色的交互终端显示红色加粗提示，纯文本宿主使用原文 | 私有备份含业务快照、摘要与目标。外部 [**PostgreSQL**](https://www.postgresql.org/) 独立运行，归零时须可连接。MacOS 的三种归零路径可在连接拒绝时，按已提交的数字回环目标凭据，启动核验通过的原 PostgreSQL 19 集群。重新连接并核对业务库登记后进入菜单。反部署跳过归零时保留原数据，资源恢复重试沿用数据检查点 | POSIX 各部署脚本的 `academic_reset_run_standalone`、共享 `启动.sh`，Windows 部署脚本的 `-DatabaseReset`、共享 `database-reset.ps1`，以及后端 `deployment_reset*.go`、`deployment_postgres_recovery_darwin.go` | MacOS 已验证确认、取消、停机和菜单锁。独立入口在实际隔离 PostgreSQL 19 上通过恢复、业务库核验及取消，详细结果见下表。Windows PowerShell 隔离回归通过。 [部署入口与恢复说明](../部署/README.md#database-reset) |

## 二、<span id="verification">验证与待核</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 层级 | 实际结果 | 边界 |
| --- | --- | --- |
| 数据库归零 | MacOS ARM64 在中文空格路径的临时工程中验证方向键、默认桌面、拖入路径、返回／取消、严格确认重试、缺少 fzf、旧程序回退。部署验证非空行进入、完成备份归零后继续至回环健康检查；反部署验证空格跳过、回车后备份归零及继续恢复、Esc 停止。七个平台 POSIX 脚本与 Windows PowerShell 语法通过，Windows amd64 后端交叉编译通过。本轮临时 PostgreSQL 19 验证独占、归零、旁表保留和备份恢复 | Windows、Linux 与 FreeBSD 原生入口交互待验 |
| 归零前自动停机 | MacOS 临时工程验证提示出现时旧后端仍运行，输入取消或 EOF 后仍运行。直接按回车后，先退出受管后端，再打开归零菜单，菜单期间持有操作锁。业务数据和已封存清单逐字节一致。MacOS 宿主上的 PowerShell 通过 167 项 Windows 生命周期隔离断言和 11 项 Windows 配置夹具 | Windows 原生运行待验。其它 POSIX 平台通过脚本语法检查。本次停机回归使用隔离会话和数据。 [独立归零流程](../部署/README.md#database-reset) |
| 重部署和反部署确认 | POSIX 各部署脚本的 `preselect_existing_mode` 在旧实例交接前读取已核验的外置 fzf。MacOS 反部署 `lc_undeploy_main` 在危险菜单选择执行后以空回车复核。Windows 已有会话时先选择单项目模式并确认 Quick Tunnel，再走 `Request-AcademicSessionHandoff` | 临时缓存验证取消及摘要不符。MacOS 隔离终端检验空回车、非空和 EOF。Windows 隔离夹具检验模式取消和公网确认取消，原生宿主待验。 [完整回归](./三项目部署与反部署回归.md) |
| MacOS 归零前恢复 PostgreSQL 19 | MacOS 实机在隔离工程部署真实 PostgreSQL 19 后正常停止该集群。运行独立 `.command`，入口自动启动原集群，重新认证并通过业务库登记核验，到达归零菜单。取消后复核数据库快照、切换凭据和操作锁，确认隔离数据库在夹具清理前仍独立运行。部署前归零与独立入口的 PTY 回归通过 | 测试仅使用临时工程和隔离集群。Windows amd64 后端交叉编译通过，自动恢复范围为 MacOS |
| 已登记学术库的调试部署 | 临时 PostgreSQL 19 实测以同一已登记学术库启动两轮，生成不同的 `academic_debug_*` 模式。错误库名、远程备用地址、库内登记不匹配或缺少已提交凭据均在建调试模式前拦截。正式聚合数据、库内登记和旧快照校验一致。MacOS PowerShell 通过 171 项隔离断言和 11 项 Windows 配置用例，覆盖联合调试、单项目临时公网及 JobsIM 子进程数据库环境隔离 | MacOS 调试入口通过 3 个隔离 PTY 用例，覆盖仅选择一次组件、默认库无需输入且清理无关 `DATABASE_URL`、联合穿透保留独立启动的 JobsIM，以及单项目临时公网显式指定调试库。后端 MacOS 原生构建和 Windows 交叉构建通过，Windows 原生部署待验。 [调试库设置](../部署/README.md#postgres19-cutover) |
| 旧部署预检与终端退出 | MacOS 的真实故障清单与快捷入口只读复核通过。七个平台 POSIX 入口采用同一空版本锁校验。31 项部署、39 项生命周期隔离回归及 90 项 MacOS 宿主 PowerShell 断言通过。MacOS 旧程序离线编译使用只读源缓存，取消菜单后校验源缓存、业务数据及临时目录。MacOS 部署／反部署的临时配色退出流程通过伪终端复测 | 当前工作目录的业务部署与归零未执行。Windows 归零回退通过 PowerShell 隔离失败回归，实机待验。配色全集有一项固定延时用例的发包次数断言未通过，颜色与输入模式均已恢复，按查询事件注入迟到应答的复测通过 |
| 部署归零前反馈 | MacOS 伪终端覆盖非空输入、跳过、归零取消和预检拒绝。核对开始、耗时、实际项数、完成或失败与菜单交接。归零入口静态读取程序能力标记，旧版转用显示等待耗时的离线编译。POSIX 与 MacOS 宿主 PowerShell 已验证旧程序未被探测执行和回退状态 | 当前工作目录只读诊断。Windows、Linux 与 FreeBSD 原生终端待验 |
| JobsIM 目录重试与迁移后预检 | MacOS 伪终端及 MacOS 宿主 PowerShell 验证空白、无效路径后继续询问，有效目录才进入下一步，EOF 和 Ctrl+C 可退出。MacOS 真实状态只读复核识别 8 项旧会话产物。隔离验证通过校验备份、限定补记、重复预检和未知变更拦截 | 实际项目清单与数据库未修改，Windows 原生终端待验。[部署协议](../部署/README.md#lifecycle-protocol) |
| MacOS 跨语言接管旧部署 | 固定 UTF-8／UTC 记录完整进程身份。跨终端语言／时区核验新版与旧版记录。接管旧相对路径进程时再比对工程目录与原会话 | PTY 全套 35 项通过，覆盖旧相对路径接管和 PID 不匹配时保留进程。真实快捷入口在中文环境完成接管并跳过数据库归零，`8180` 的受信 HTTPS 用户端、管理端与 JobsIM 组件均返回 200。[部署协议](../部署/README.md#lifecycle-protocol) |
| JobsIM Web 目录兼容 | MacOS 和 Windows 联合部署优先校验 JobsIM 当前 Web 目录，原布局继续兼容。已用实际 JobsIM 工作树只读复验。MacOS 伪终端覆盖新布局下缺少组件、新旧布局和通过回环 HTTPS 的双服务夹具。PowerShell 覆盖新旧布局、缺项和链接拒绝 | 真实工作树验证到选目录，双服务启动使用隔离夹具。Windows 原生终端待验。[目录校验](../部署/MacOS/README.md#jobsim-deployment-modes) |
| 项目外缓存预检 | MacOS 实际失败清单包含 4 行进度和 20,795 条完全一致的资源记录。修复后对同一缓存只读重扫，生成清单与封存清单逐字节一致。隔离测试验证慢速扫描、封存、重新预检与真实改动拦截 | 真实缓存只读验证，其他 POSIX 系统覆盖内嵌实现一致性与语法。[外置缓存协议](../部署/README.md#latest-dependencies) |
| 资源封存提速与绿色完成 | 观察到用户本轮两套服务均已监听。资源清单阶段为主要等待点。512 文件隔离夹具对照旧实现 6.23 秒、分批版本 2.14 秒，清单逐字一致。绿色完成和重定向、日志纯文本在 MacOS 伪终端和 MacOS 宿主 PowerShell 隔离验证通过。工程内及项目外依赖缓存封存可显示进度 | 实际运行中的部署只读查看。新代码的大目录耗时与其他目标系统原生终端待验 |
| 管理端及移动端注册设置 | 80 项 Flutter 测试通过，覆盖空邮箱注册、正式模式关闭验证后保留联系邮箱、SMTP 失败提示、离线账户隔离及后台开关读写。重建本地两套管理端静态包，各 45 项文件摘要一致。隔离 Go 验证两套 `/admin/` 页面及脚本响应 | Widget、隔离 HTTP 和本地产物已验，正式部署与设备运行待验 |
| SMTP 与后台注册策略 | Go 竞态测试、`go vet` 和 25 项真实进程回环 HTTP 回归通过。两种 TLS 均实测请求发信、接收验证码、注册、邮箱登录和验证码重放拒绝。八平台部署配置 52 项通过，MacOS `--check`、`--plan` 和隔离服务器启动通过 | 使用独立测试数据、SMTP 和信任证书。正式 SMTP 凭据与外部邮箱送达待验。[账户测试](../测试/后端/auth_account_test.go) · [SMTP 测试](../测试/后端/auth_smtp_test.go) |
| 标准 Web 本轮验收 | 22 项 Node 夹具通过。Chrome 连接隔离 Go 后端，在无 SMTP 的非 Demo 环境完成空邮箱注册与用户名登录，另在显式 Demo 环境获取验证码、注册与邮箱登录 | 实际回环浏览器与合成账号已验，正式站点及实体移动设备待验 |
| 微信小程序与原生桌面注册 | 小程序逻辑 90 项通过。MacOS SwiftUI 与 Windows WinForms 构建通过，两端连接隔离 Go 实测空邮箱和已验证邮箱的注册与登录，并核对离线 Demo 账户。两端均验证真实 SMTP 错误可见，且发送验证码使用独立超时 | 小程序开发者工具及微信真机、Windows 原生窗口和本轮 MacOS 注册界面点击待验。[原生回归](../测试/前端/PC端/原生/README.md) |
| 调试密码与服务器 HTTPS | Web、Flutter、小程序和桌面统一按服务端 `debug_mode` 使用 4 字符下限，正式及普通 Demo 按 8 字符。Web 注册成功预填用户名。直接访问的服务器入口使用项目 CA 签发的回环 HTTPS | Go 竞态及 vet、Web Node 23 项、Flutter 82 项、小程序 91 项及原生构建／存储回归通过。八平台配置和语法 60 项、MacOS 服务器模式 HTTPS 专项 3 项通过。MacOS 新部署的 `8180` 受信 HTTPS 用户端、管理端及 JobsIM 脚本均返回 200，HTTP 返回 400。目标系统及手机实机另验。[服务器 HTTPS](../部署/README.md#server-https) |
| 全链路 HTTPS 与本机 Chrome | `8180` 的用户页、管理页、API、JobsIM 组件和健康检查均通过项目 CA 校验，明文返回 400。Chrome 实际打开用户页及管理页，站点信息显示「连接是安全的」。管理端两份静态包各 45 个文件、独立部署用户端回退包 49 个文件，均按 SHA-256 验证。八平台配置 60 项、MacOS PTY 35 项、真实 Go HTTPS 接口 26 项、Flutter 101 项、标准 Web 24 项、小程序 92 项及鸿蒙合同 6 项通过。隔离环境用新编译生产后端和 Caddy 实测两段 HTTPS，源站 CA 错误时代理返回 502 | 本机保留原调试会话。正式域名和目标设备待验。历史 Python 客户端 73 项通过，现有 Windows 安装夹具 1 项失败。[服务器 HTTPS](../部署/README.md#server-https) |
| MacOS 原生构建 | ARM64 SwiftUI APP构建成功，无编译警告；临时签名及严格签名校验通过 | 非发布签名／公证；Intel架构另验 |
| MacOS 实际启动 | 访客点击我的订单实际打开预填认证卡，眼睛隐藏密码、登录后回订单已验；页脚无常驻重载／重试。已实际启动原生App，AX实际切换白天／黑夜并验证设置保存与取消，已恢复系统主题；[白天](./Assets/MacOS原生白天.png)／[黑夜](./Assets/MacOS原生黑夜.png)截图可检查；导航／分类／订单筛选持续选中同时改变背景与标题颜色 | 鼠标完整业务、全部语言混排与系统主题连续切换分别验收 |
| Windows 原生成品 | .NET 11 Windows Forms自含win-x64发布成功，零编译警告，产物为PE32+ GUI EXE；整个目录含运行时及素材 | Mac宿主交叉构建；Windows实机、签名与目标系统字体排版未验 |
| 原生真实HTTP | 可重跑的[原生验证入口](../测试/前端/PC端/原生/README.md)编译实际Swift／C#仓库、启动独立临时Go；商品→登录→下单→mock付款→资料PUT、401拒绝与断网隔离订单通过；Swift另通过站方交付→买方确认→评价、真实及本地离线的验证码注册／登录／找回、远程演示拒绝 | 真实回环HTTP、合成账号和临时数据；不是生产或真实扣款 |
| Swift并发专项 | 可重跑11场景通过：逆序刷新、跨写旧列表、重复写门禁、未知写原键重试、退出后迟到写、登录竞态、迟到401与退出隔离；错误订单id／版本未推进／错误owner拒绝后保留原键 | 仓库源码与可控传输桩；不替代真实网络／UI |
| 本轮Mac原生界面 | 已从实际Dist入口重启检查半高轮播、同排主副标题、横排分类大数字、整张商品进详情／左箭头返回、两项账户下拉（红底白字退出）、移除个人页重复退出、8款头像完整显示、左对齐设置；最终订单六状态实际0计数／卡片点击与内容横拖双向联动、数据区空态已验。[首页](./Assets/桌面首页-本轮.png)／[订单](./Assets/桌面订单-本轮.png)／[账户菜单](./Assets/桌面账户菜单-本轮.png)／[头像选择](./Assets/桌面头像选择-本轮.png)／[设置](./Assets/桌面设置-本轮.png) | 原生窗口最小960×600内容约束已编译；边缘拖动工具未能完成最小阈值实际验证；本地GIF持续播放未逐帧取证、全部语言和键盘焦点仍需设备详验 |
| 本轮成品核对 | Mac ARM64实际重建、严格签名通过，SourceManifest8项／ResourceManifest21项；Windows自含win-x64重新发布零警告，SourceManifest11项／ResourceManifest21项均与当前源码／资源逐项SHA256一致 | Windows仅Mac宿主交叉构建，无Windows原生界面实机；本地临时签名不代表公证／发布 |
| 本轮后端资料合同 | 完整Go `-race`回归61项通过，1项PG因未提供专用数据库跳过；`go vet`通过；[日志](./Assets/本轮桌面资料测试.log) | 合成临时数据与回环服务；不是生产数据库验收 |
| 本轮原生资料仓库 | Swift／C#真实Store连接独立Go：邮箱手机心情原文、显式清空、UID保护、局部更新、GIF原字节（Swift）与离线双用户隔离通过；Swift 11并发场景再次通过 | HTTP与可控传输验证；不替代Windows控件／GIF播放实机验收 |
| 技术文档离线交互图 | 禁用网络的 Chrome 从本地文件打开 19 个阅读页，28 张图均渲染成功，桌面无页面横向溢出。390 像素视窗验证双指捏合、滚轮、拖动和键盘重置，受控图表独立缩放。八个平台流程由对应说明校验同步 | 触点由 Chromium 注入，物理触控设备尚未验证。 |
| PostgreSQL 19 原生切换 | 隔离 MacOS PostgreSQL 19.0 集群验证源文件不变、提交中断恢复、重启保留新增数据、错误目标拒绝、调试数据隔离、跨连接并发与备份归零。实际应用二进制接 PostgreSQL 19 的 HTTPS 健康检查通过，拒绝 PostgreSQL 18。隔离归零验证缺失、待提交、目标不匹配和确认后变更的凭据均被拦下，成功路径的备份可恢复。 | 本机已把原业务快照迁入本机学术服务专库，原文件未改，完整快照及切换凭据比对一致。仅更新私有连接配置，应用保持停止。回滚依据在当前用户 `Library/Application Support/JobsSoftwareProjects/PG19/migrations/academic-k2o_b85n`。 |
| Web 浏览器 | Chrome在320／390／430／768／1440宽home／orders／mine／product无整页溢出，零页面异常；离线登录→下单→mock付款及德语黑夜偏好保存通过 | 浏览器竖屏尺寸，未外推所有手机浏览器／真机 |
| Web 真实服务 | 独立Go `/client/`实际返回标准HTML；浏览器真实登录→下单→mock支付通过；接口恢复以服务端数据替换演示 | 本机独立临时端口与合成记录，不修改已有用户服务和数据 |
| 1.0.0 双服务浏览器 | Chrome 390px 买方和 1200px 协调人员分别登录真实临时学术 Go 与独立 JobsIM。验证访客入口登录回聊天、分配老师、两笔截图与核款、排课、备注可见与隐藏、授课交付、回访、登记教师结算及评价 | 隔离本机服务与合成截图，未发生资金交易。生产部署、移动真机和渠道 SDK 独立验收 |
| 1.0.0 Go／Flutter | Go `-race` 通过 67 项，含截图阶段绑定与演示隔离，专用 PostgreSQL 用例 1 项跳过，`go vet` 通过。Flutter 110 项通过，含拖动／导航、图片后手动确认及备注。Flutter Web 发布编译通过 | Flutter 为本机组件验证与 Web 构建。iOS、Android 和鸿蒙设备验收另记 |
| Web 并发专项 | [可重跑测试](../测试/前端/PC端/Web/README.md)14项通过，覆盖身份／环境迟到响应、401坏JSON撤销、冻结写意图、错误对象和旧版本回应、表单切换隔离 | 受控传输测试；不作为生产容量验证 |
| Web 轮播 | 320px浏览器中分页点手切、自动前进、弹窗暂停与减少动态效果暂停实际通过；[手机截图](./Assets/Web手机竖屏.png) | Chromium合成触控环境；真实手机手势与浏览器后台节流另验 |
| 部署接线 | 八平台只读选择新 `PC端/Web`；MacOS／六Unix入口语法、Windows部署与原生构建PowerShell解析通过 | 未执行真实部署／反部署；原管理后台保持原入口 |
| 本地部署与同一 Wi-Fi 真机调试 | [原部署快捷入口](../部署/README.md#deployment-shortcuts)默认本机／模拟器仅监听回环、无扫码页；选同一 Wi-Fi 并确认后只在本轮绑定本机私网 IPv4，沿用端口和普通认证，输出手机用户端、Flutter API 与本轮二维码。两项无隧道，按原会话停机和配对反部署规范处理。编译阶段显示已用时间、结束结果和用时 | MacOS 实际 zsh 隔离部署 28 项通过，覆盖页面、回环无二维码、LAN 无隧道、编译退出码与信号回收。其余六个 POSIX 平台通过脚本语法及 Mac 宿主函数夹具；Windows 通过 PowerShell 解析及 Mac 宿主函数夹具。Go 同源门禁经合成请求验证。物理 iPhone、其它目标系统整体部署尚待实测 |
| Windows 桌面脚本回归 | Python 源码运行及打包入口从实际路径调系统 PowerShell。缺少助手先报错，跳过商店别名并复检后续 Python 候选，透传业务退出码。原生构建拒绝链接输出，验证 EXE 类型与共享资源 SHA-256 后生成清单。 | PowerShell 解析、Batch 字节与相对路径检查、10 项隔离断言通过。源码运行 stderr 与退出码 23 已核，模拟发布覆盖链接、无效 EXE、资源不匹配和成功清单。待 Windows 原生 CMD、PowerShell 5.1、真实构建和桌面运行。 |
| 引导工具来源 | 各部署平台 Go 引导读取现有锁清单的版本、平台归档及 SHA256，Python 桌面迁移参考入口读官方 uv 稳定发布及工程兼容范围和依赖锁 | 已核选版、来源拒绝和脚本语法。未实际下载、安装或重打包 |

原Python源码、设置与成品保留为迁移参考；原生端使用自己的偏好命名空间，未迁移Qt运行态或假定旧安装包等于新源码。原生窗口／网页各自实现布局；没有使用WebView／Electron／Qt兼容层。源码与构建入口、成品路径见[PC端入口](../代码/项目代码/前端/PC端/README.md)。

### 2.1、<span id="jobsim-kits-evidence">JobsIMKits 独立组件接入</span>

| 入口 | 当前行为与生命周期 | 本轮验证 |
| --- | --- | --- |
| MacOS／Windows 正常部署 | 选择一次 JobsIMKits 目录或对应平台的目录链接。MacOS 支持 Finder 替身和目录符号链接，Windows 支持 `.lnk` 文件夹快捷方式、目录符号链接和目录联接（Junction）。部署只读取链接目标，对真实目录校验项目归属、清单及 Web SHA-256。失效链接或非目录目标重新询问。调试默认同网局域网，选择临时 HTTPS 时另行确认公开。部署从匹配的完整 JobsIM 工程启动本轮回环服务，核验私有回执、CA、令牌和部署身份。显式指定 `ACADEMIC_JOBSIM_READY_FILE` 时接入已有调试实例。关闭学术终端时，自动启动的 JobsIM 随本轮回收，显式复用的实例仍由原终端管理。线上使用独立服务的 HTTPS 和令牌。 | 既有 MacOS PTY／隔离回环 HTTPS 覆盖空白或无效目录重输、EOF／Ctrl+C 取消、非 HTTPS 阻断和显式回执接入时的进程隔离。现有 MacOS PowerShell 隔离验证覆盖组件改名、摘要错误、整项目路径拒绝及回执身份不符。本轮 MacOS 通过 3 个实际 PTY 用例，覆盖普通目录及 EOF／Ctrl+C 退出、真实 Finder 替身的直接与嵌套解析、目录符号链接、链接循环、失效或非目录目标及学术项目内目标拒绝。Windows 部署脚本在 MacOS PowerShell 中通过 152 项隔离断言。Windows 原生 `.lnk` 读取及目录联接夹具待在 Windows 执行。 |
| Web 与 Flutter 宿主 | Web 从已选组件包读取脚本，后端再次比对 SHA-256 后将固定字节保存在进程内，从同源接口提供。Flutter 使用项目内同版本单聊副本。订单和付款权限由学术服务控制。 | Chrome 从仓库外改名后的副本打开单聊和群聊，错误会话类型被拒绝，验证群消息使用稳定标识及卸载。Go HTTPS 夹具覆盖脚本摘要校验、移走源文件后脚本仍可服务及上游请求数为零。Flutter 安装可离线完成，分析保留原 `material.dart` 弃用信息。 |

MacOS 的 `select_jobsim_kits` 提示可拖入目录、Finder 替身或目录符号链接，由 `normalize_jobsim_directory` 解析真实目录。Windows 的 `Select-JointJobsIMKits` 提示可拖入目录或快捷方式，由 `Resolve-JointJobsIMKitsDirectory` 解析 `.lnk`、目录符号链接和目录联接。两端的空白或无效输入都会重新询问。`choose_deployment_option` 在模式选择返回空结果、无效选项或失败时显示原因，已有部署在选择阶段退出时仍保留。快捷入口在隔离 PTY 中用实际 JobsIMKits 和 fzf 进入调试访问范围，按 `Esc` 退出，未生成部署日志。夹具验证空结果退出码为 `130`，无效选项退出码为 `1`。Windows 进入菜单及取消已在 MacOS PowerShell 隔离验证，Windows 实机待验。 [MacOS 脚本](../部署/MacOS/【MacOS】部署.command/【MacOS】部署.command) · [Windows 脚本](../部署/Windows/【Windows】部署.ps1/【Windows】部署.ps1)

Windows 全部反部署测试在本轮改动前即因两入口的绿色提示函数不同而无法完成，本轮独立验证不计入该套用例。组件接入测试使用隔离数据和 TLS 夹具。[部署入口](../部署/README.md) · [JobsIMKits](../../JobsIM/JobsIMKits/README.md)

2026-12-11 组件校验回归使用实际 JobsIMKits。MacOS 快捷入口从工程外接收带 Finder 尾随空格的目录输入，旧摘要会被拒绝，修正后能识别组件。Windows 部署的目录校验函数在 MacOS PowerShell 中通过，接受中文空格路径的完整副本，拒绝旧摘要及修改过的 Web 脚本。JobsIM 的部署 `unit` 检查现已直接校验交付清单与 Web 脚本。 [组件接入与验收](../../JobsIM/JobsIMKits/README.md#verification)

菜单对齐前，从隔离副本的 MacOS 快捷入口完成本机联合调试。实际 Go 后端与 PostgreSQL 19.0 在临时目录运行，JobsIM 端使用独立回环 HTTPS 夹具。`/healthz` 与 `/api/v1/jobsim/widget.js` 通过证书校验，返回的脚本与所选组件逐字节相同。本轮仅在随机 `academic_debug_*` 模式中初始化业务表。`Ctrl+C` 停止学术服务，独立 JobsIM 夹具继续运行。Windows 侧在 MacOS PowerShell 中验证当时的三个调试分支传入隔离库配置，Windows 原生运行、本机真实 JobsIM 联调和公网穿透未执行。 [隔离库配置](../代码/项目代码/后端/后端代码/README.md#run)

菜单对齐后，用 MacOS 快捷入口副本、实际 JobsIMKits 和真实 fzf 在 PTY 中核对两项文案和顺序。回车进入默认局域网页，第二项另行确认公网。左键逐页返回，`Esc` 取消时未写入运行配置。MacOS 四项隔离回归覆盖联合局域网、附加 Tunnel、Tunnel 退出后局域网回退和单项目局域网。Windows 选择、回退、证书参数和 Tunnel 分支在 MacOS PowerShell 隔离验证通过。真实 Wi-Fi 真机、公网穿透及 Windows 实机待验。 [双模式回归入口](../测试/部署/【测试】部署双模式.py/README.md)

一次拖入的 MacOS 回归用实际 JobsIMKits 和真实 fzf 验证确认局域网后直接进入下一步。隔离服务测试覆盖改名组件匹配同级工程、启动私有 JobsIM HTTPS 夹具、自动核验回执、异常退出时回收两端子进程，以及显式复用的 JobsIM 服务继续运行。缺少匹配工程时直接显示诊断。 [双模式回归入口](../测试/部署/【测试】部署双模式.py/README.md)

实际 JobsIM 宿主入口在 MacOS 的独立目录使用已安装工具离线启动，回执权限为 `0600`，部署 ID 与回环 HTTPS 返回值一致，网关脚本与组件逐字节相同。本轮回执在停止后撤回，后端、NATS 和 PostgreSQL 子进程已退出。Windows 的同版定位、进程启动参数、回执身份、环境隔离和停止调用在 MacOS PowerShell 夹具中通过，Windows 实机待验。

### 2.2、<span id="joint-debug-evidence">联合调试与 iOS 模拟器验收</span>

| 对象 | 本轮实际结果 |
| --- | --- |
| 新注册账号的 JobsIM 会话 | 实际 JobsIM `host-run` 与学术 Go 通过受信 HTTPS 联调，两个不同用户名均用 4 字符密码、空邮箱注册并登录，分别首次建会话，重开复用，发送和读取通过，越权读另一用户会话返回 404。Chrome 另在 `8180` 的新部署从注册表单完成登录，点击「联系中间人」进入可输入的聊天窗口。JobsIM 首次打开按宿主 ID 绑定独立调试身份及协调员，生命周期随独立调试库。正式身份继续由线上实例配置。 |
| 浏览器买方 | Chrome 从首页联系中间人，以临时买方真实登录、下单，付款面板返回 PNG 测试图。发送合成截图前付款按钮不可用，收到 JobsIM 图片确认后手动提交「已付款」。 |
| iOS 模拟器协调人员 | iPhone 17 Pro／iOS 27.2，从 `lib/main_coordinator.dart` 进入实际 Flutter 工作区。登录后打开该订单的 JobsIM 截图，再点「确认已收款」。本端保存仅自己可见的备注。 [模拟器实屏](./Assets/联合调试-iOS协调人员已收款.png) |
| 买方独立复查 | 浏览器重新登录，同一订单显示「已收款」，买方 API 返回不含协调人员私有备注。[浏览器实屏](./Assets/联合调试-Web买方已收款.png) |
| Windows 联合部署 | 默认选择独立 JobsIM，调试检验本轮进程、CA、令牌、Web 组件和部署 ID，学术后端与 JobsIM 子树通过会话 Job 回收。线上只管理学术服务。90 条 PowerShell 隔离断言通过，含进程回执、不可信 CA 路径、错误部署 ID、非法 HTTPS 与会话交接。原生 Job、实机双服务与设备验收待执行。[Windows 联合部署操作](../部署/Windows/README.md#jobsim-deployment-modes) |
| 部署入口 | MacOS PTY 部署回归通过 31 项，覆盖输入或拖入含空格及中文的目录、调试回执、线上拒绝 HTTP、局域网选择、退出回收和原单项目兼容入口。另从独立学术工程副本走正常终端菜单，手输真实 JobsIM 路径，实际通过 JobsIM 回环 HTTPS 预检、学术后端健康、用户页和 PNG 测试付款图。 |
| 服务与回归 | 两套实际服务使用独立测试数据。学术 Go 严格验证 JobsIM `host-run` 回环 HTTPS，并获取 Web 组件、打开配对会话。Go 竞态、`go vet` 和 Web 付款状态逻辑已通过隔离回归，独立 PostgreSQL 用例按环境跳过。 |
| 本地调试 HTTPS | 单项目本机／同网／穿透与 MacOS 双项目调试采用 HTTPS。部署保存项目 CA，会话显示公开证书、SHA-256 指纹与实际地址。Go 回归和 31 项 MacOS PTY 部署回归通过。MacOS 快捷入口在独立副本实测本机 HTTPS，另用实际 Wi-Fi 私有 IP 直接启动本机后端。回环与 Wi-Fi 的 `/healthz`、`/client/` 和 `/admin/` 均经实际 CA 验证并返回 200。回环明文请求被拒绝，LAN 同源 OPTIONS 返回 204，关闭 LAN 后释放监听，两轮 CA 一致。已在 MacOS Chrome 验证回环用户页信任。实体手机和真实隧道连接待验。[证书信任步骤](../部署/README.md#debug-https) |

两次实际调试退出后均核对学术服务和 JobsIM 端口已关闭。初次冷缓存的工具封存超出测试等待期，确认所属进程退出后清理了独立测试副本遗锁。热缓存复跑正常释放操作锁。MacOS 调试默认回环，可切换可信同 Wi-Fi 真机。真机与正式生产部署仍需单独验收。[MacOS 部署操作](../部署/MacOS/README.md#jobsim-deployment-modes)

待核包括Windows实机、Intel Mac、全部语言与系统主题的设备渲染、邮箱正式发送、外部支付、发布签名／公证、商店与公网跨设备验收。高级轮播手势及导航／滚动／表单上下文与原Python的逐项视觉行为对照仍须目标系统实际验证；已列源码能力不等于每项已由鼠标验收。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

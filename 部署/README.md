# 后端分平台部署

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [1.0.0 人工付款接入](#manual-payment-deployment)
- [一、支持矩阵与入口](#section-1)
  - [1.1、最低支持机器配置](#minimum-machine)
- [当前商城页面与Demo模式](#jobs-toc-heading-5)
- [二、第一次运行与配置](#section-2)
  - [2.1、本地调试 HTTPS 与证书信任](#debug-https)
  - [2.2、服务器与线上模式 HTTPS](#server-https)
  - [2.3、邮箱验证码](#email-verification)
- [三、命令与只读检查](#section-3)
- [四、数据、迁移和常驻](#section-4)
  - [4.1、数据库数据归零](#database-reset)
  - [4.2、成对反部署入口](#undeployment)
  - [4.3、内嵌生命周期与恢复协议](#lifecycle-protocol)
- [五、对外HTTPS](#section-5)
- [六、目录与日志](#section-6)
- [七、本地部署＋内网穿透](#local-tunnel)
  - [7.1、用fzf选择本地或服务器部署](#local-tunnel-start)
  - [7.2、本平台手动备选工具与费用](#local-tunnel-tools)
  - [7.3、同一主机上的两个项目](#local-tunnel-two-projects)
  - [7.4、从随机地址改成固定地址](#local-tunnel-fixed)
  - [7.5、Cloudflare 手动临时与固定隧道](#local-tunnel-cloudflare)
  - [7.6、公网验收、运行与停止](#local-tunnel-acceptance)
  - [7.7、常见问题与验证范围](#local-tunnel-troubleshooting)
- [八、各实施单元代码地图](#unit-code-maps)
- [九、运行态最新SDK／工具与业务锁分层](#latest-dependencies)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

同时复制根目录的 **代码/** 与 **部署/** 到目标机器，保留 `代码/项目代码/后端/后端代码` 与 `部署/` 的相对层级，再运行对应系统入口。该目录包含单份 [**Go**](https://go.dev/) 源码、锁定依赖、独立部署脚本与已构建的Flutter页面。服务器不需要安装Flutter或Node。以下入口按系统分别独立实现，不依赖开发机其它项目。

[地址二维码](./公共组件/地址二维码/README.md)与[官方依赖版本解析／只读模块报告](./公共组件/依赖版本/README.md)集中在[公共组件](./公共组件/README.md)。各操作系统的部署与反部署脚本分别内嵌生命周期核心，原点、互斥、进程身份、备份和恢复均由当前脚本执行，不依赖外部生命周期函数库。平台入口保留在对应系统目录。

## <span id="manual-payment-deployment">1.0.0 人工付款接入</span>

MacOS／Windows 正常入口在确认后手输或拖入一次 **JobsIMKits 组件目录**。MacOS 也可输入指向该目录的 Finder 替身或目录符号链接，Windows 可输入指向该目录的 `.lnk` 文件夹快捷方式、目录符号链接或目录联接（Junction）。部署只读取链接的目标路径，解析到真实组件目录后校验其项目归属、清单和 Web 脚本摘要。失效链接、非目录目标或无效组件会提示重输。校验通过后可选择调试或线上。联合调试自动定位匹配的完整 JobsIM 工程，启动本轮回环 HTTPS 实例并核验私有就绪回执。线上验证独立 JobsIM HTTPS 与接入令牌。其他系统沿用原分平台入口及显式服务配置。 [组件包](../../JobsIM/JobsIMKits/README.md) · [MacOS 操作](./MacOS/README.md#jobsim-deployment-modes) · [Windows 操作](./Windows/README.md#jobsim-deployment-modes)

如使用拷贝的组件目录，请将对应的完整 `JobsIM/` 工程放在学术项目旁，部署会按 Web 脚本 SHA-256 匹配。`host-chat-ready.json` 由 JobsIM 的 `host-run` 写到该实例的私有运行目录。已有独立运行的宿主调试实例时，可在启动学术部署前通过 `ACADEMIC_JOBSIM_READY_FILE` 指向其回执。关窗回收学术服务、隧道及本轮自动启动的 JobsIM。显式复用的实例由原终端管理。

1. 先独立部署 JobsIM 和其 Web 资源。为学术业务配置专用 JobsIM 账号映射及协调账号与付款账号之间的一对一会话权限。学术业务当前默认协调人员为运营管理员 `admin`。私有映射文件由 JobsIM 进程读取，密钥和账号密码保存在服务端。[JobsIM 配置合同](../../JobsIM/代码/项目代码/后端/Go/接口契约/README.md#host-chat-implementation)
2. 在学术服务平台部署配置 `代码/项目代码/后端/后端代码/.runtime/config.env` 设置 `JOBS_IM_BASE_URL` 和与 JobsIM 一致的 `JOBS_IM_HOST_CHAT_TOKEN`。正式连接使用独立 JobsIM 的 HTTPS 地址。首次运行也可以通过启动进程的环境变量传入。各平台沿用其现有配置文件和密码保护。
3. 线上模式默认 `manual`，使用内嵌的指定微信收款码。若经营方更换收款码，可用 `SHOP_PAYMENT_QR` 指定其当前 JPG 文件。MacOS 双项目调试使用 `APP_ENV=debug` 与 `PAYMENT_MODE=manual` 从测试付款页走同一手动确认流程。原本地模拟支付与临时穿透保留在 MacOS 的 `--standalone`，其他系统继续按其现有入口执行。
4. 付款人登录 Web 或 Flutter 后可从首页「联系客服」发起咨询，协调人员在管理端「客户消息」回复。联调时双方各发送一条带文字的图片，核对用户名、客服标注和图文同条显示。独立运行的 JobsIM 也须更新到支持图片附文的版本。付款凭证仍需在对应订单的付款阶段发送并由付款人标记，协调人员在「订单」查看凭证和核款。学术服务保管订单业务记录，JobsIM 保管会话和附件。

## 一、<span id="section-1">支持矩阵与入口</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

本地或服务器部署、可选穿透和部署前归零按当前路线逐页配置。看到 `← 回到上一页配置` 时可立即返回。MacOS 联合调试在切换上游选项后重新核对接入配置。反部署阶段，清理配置、最终确认和可选归零按实际提示用 `←` 返回，重新选择后须再次确认。

| 平台 | 运行环境 | 本轮验证 |
| --- | --- | --- |
| MacOS Intel / Apple Silicon | zsh、系统curl/tar/shasum、本地Go | 本机ARM64迁移目录实际配置/编译/启动/停止；Intel待实机 |
| Windows 10/11 / Server x64、ARM64 | 系统PowerShell、本机已验证或项目外缓存Go | PowerShell语法与路径静态检查；原生运行待验 |
| Ubuntu | bash；缺工具时apt-get | 语法/静态/夹具；目标机部署待验 |
| Debian | bash；缺工具时apt-get | 同上 |
| RockyLinux | bash；缺工具时dnf | 同上 |
| Alibaba Cloud Linux | bash；缺工具时dnf | 同上 |
| Alpine | 系统sh；缺工具时apk | 同上；桌面快捷入口使用 sh，需有图形桌面与终端模拟器 |
| FreeBSD | 系统sh；缺工具时pkg | 语法/静态；目标机待验 |

**<span id="deployment-shortcuts">快捷入口与规范实现</span>**

从对应系统文件夹直接双击标有“快捷入口”的文件。下表路径以各自系统文件夹为基准；快捷入口只调用包内唯一部署实现，复用自述、确认和部署流程，不另存一套逻辑。命令行仍可直接运行规范实现。部署和反部署的脚本名与包名相同，方括号内写所在系统目录的全名。

MacOS／Windows 联合调试的「本地调试访问方式」与 JobsIM 一致，默认「局域网 IP（同网真机，默认）」，也可选「局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）」。两项都确认本机同网私有 IPv4 和端口，电脑浏览器和同网手机各用终端标明的入口。联合调试的私网地址用作 HTTPS 源站。选择穿透时只发布验证通过的公网域名。即使已确认源站，超时复检失败后仍须明确选择回退，才会切到局域网。单项目「本地部署」仍可选仅本机／模拟器的回环 HTTPS。 [MacOS 双项目操作](./MacOS/README.md#jobsim-deployment-modes) · [Windows 双项目操作](./Windows/README.md#jobsim-deployment-modes) · [本地调试证书](#debug-https)

交互终端在同一行更新耗时或倒计时，有计数时同步显示已核对项数，行尾持续旋转。结束时清行并显示结果，纯文本输出和日志不含动画。失败看本轮日志，按 Ctrl+C 停止本轮构建和部署。

| 系统文件夹 | 双击快捷入口 | 唯一部署实现 | 脚本包流程图 |
| --- | --- | --- | --- |
| `MacOS/` | [【MacOS】双击部署（快捷入口）.command](./MacOS/【MacOS】双击部署（快捷入口）.command) | [【MacOS】部署.command/【MacOS】部署.command](./MacOS/【MacOS】部署.command/【MacOS】部署.command) | [部署](./MacOS/【MacOS】部署.command/README.md#deployment-flow) · [反部署](./MacOS/【MacOS】反部署.command/README.md#undeployment-flow) |
| `Windows/` | [【Windows】双击部署（快捷入口）.cmd](./Windows/【Windows】双击部署（快捷入口）.cmd) | [【Windows】部署.ps1/【Windows】部署.ps1](./Windows/【Windows】部署.ps1/【Windows】部署.ps1) | [部署](./Windows/【Windows】部署.ps1/README.md#deployment-flow) · [反部署](./Windows/【Windows】反部署.ps1/README.md#undeployment-flow) · [CMD 转发](./Windows/【Windows】部署.cmd/README.md#deployment-flow) |
| `Ubuntu/` | [双击部署（快捷入口）.desktop](./Ubuntu/双击部署（快捷入口）.desktop) | [【Ubuntu】部署.sh/【Ubuntu】部署.sh](./Ubuntu/【Ubuntu】部署.sh/【Ubuntu】部署.sh) | [部署](./Ubuntu/【Ubuntu】部署.sh/README.md#deployment-flow) · [反部署](./Ubuntu/【Ubuntu】反部署.sh/README.md#undeployment-flow) |
| `Debian/` | [双击部署（快捷入口）.desktop](./Debian/双击部署（快捷入口）.desktop) | [【Debian】部署.sh/【Debian】部署.sh](./Debian/【Debian】部署.sh/【Debian】部署.sh) | [部署](./Debian/【Debian】部署.sh/README.md#deployment-flow) · [反部署](./Debian/【Debian】反部署.sh/README.md#undeployment-flow) |
| `RockyLinux/` | [双击部署（快捷入口）.desktop](./RockyLinux/双击部署（快捷入口）.desktop) | [【RockyLinux】部署.sh/【RockyLinux】部署.sh](./RockyLinux/【RockyLinux】部署.sh/【RockyLinux】部署.sh) | [部署](./RockyLinux/【RockyLinux】部署.sh/README.md#deployment-flow) · [反部署](./RockyLinux/【RockyLinux】反部署.sh/README.md#undeployment-flow) |
| `AlibabaCloudLinux/` | [双击部署（快捷入口）.desktop](./AlibabaCloudLinux/双击部署（快捷入口）.desktop) | [【AlibabaCloudLinux】部署.sh/【AlibabaCloudLinux】部署.sh](./AlibabaCloudLinux/【AlibabaCloudLinux】部署.sh/【AlibabaCloudLinux】部署.sh) | [部署](./AlibabaCloudLinux/【AlibabaCloudLinux】部署.sh/README.md#deployment-flow) · [反部署](./AlibabaCloudLinux/【AlibabaCloudLinux】反部署.sh/README.md#undeployment-flow) |
| `Alpine/` | [双击部署（快捷入口）.desktop](./Alpine/双击部署（快捷入口）.desktop) | [【Alpine】部署.sh/【Alpine】部署.sh](./Alpine/【Alpine】部署.sh/【Alpine】部署.sh) | [部署](./Alpine/【Alpine】部署.sh/README.md#deployment-flow) · [反部署](./Alpine/【Alpine】反部署.sh/README.md#undeployment-flow) |
| `FreeBSD/` | [双击部署（快捷入口）.desktop](./FreeBSD/双击部署（快捷入口）.desktop) | [【FreeBSD】部署.sh/【FreeBSD】部署.sh](./FreeBSD/【FreeBSD】部署.sh/【FreeBSD】部署.sh) | [部署](./FreeBSD/【FreeBSD】部署.sh/README.md#deployment-flow) · [反部署](./FreeBSD/【FreeBSD】反部署.sh/README.md#undeployment-flow) |

MacOS 与 Windows 快捷文件保留参数及退出码。Windows 快捷 CMD 直接调用 PowerShell 实现，包内 CMD 也调用同一实现；请保留现有两个脚本包。Windows 和桌面快捷入口从自身目录定位并校验唯一同名脚本包，缺失或多候选即停止，不复制部署逻辑。Linux／FreeBSD 的 `.desktop` 需要图形桌面、终端模拟器及文件管理器允许启动；Alpine 与 FreeBSD 使用系统 sh，其它 Linux 使用 bash。桌面入口要求文件管理器传入本地绝对路径，收到 `file://` 等 URI 或相对路径时停止；此时从本地文件夹启动或改用终端规范脚本。信任或允许启动由操作者在本机界面确认，脚本不默认修改信任设置或安装图形环境；无桌面服务器仍通过 SSH 运行规范脚本。

上述归档安装器覆盖amd64/arm64。Go服务还可交叉编译到其它Go支持的平台，交叉编译不等于脚本自动部署或对应系统已实机运行。没有桌面环境的服务器不存在双击动作，SSH终端执行对应脚本即可。

### 1.1、<span id="minimum-machine">最低支持机器配置</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

以下是当前单实例、少量数据演示的**工程部署预算**，不是硬件下限实测或并发承诺。各系统入口每次均编译 Go，正常双击或命令行部署按“脚本部署”一行准备，不能套用“仅运行二进制”的较低预算。

| 场景 | CPU | 可用内存 | 空闲 SSD 空间 | 适用范围 |
| --- | --- | --- | --- | --- |
| 仅运行预编译二进制 | 2 核 / vCPU，64 位 | 2 GiB | 10 GiB | 匹配目标系统与架构的 Go 程序＋已构建 Web，单实例文件演示；不在该机编译 |
| **正常脚本部署最低预算** | **2 核 / vCPU，64 位** | **4 GiB** | **20 GiB** | 准备经官方元数据校验的最新稳定Go、下载依赖、源码编译并运行；不包含 Flutter / 移动端 SDK 构建 |
| Go＋数据库＋HTTPS 反代同机的建议预算 | 4 核 / vCPU，64 位 | 8 GiB | 40 GiB | 仅供低负载验证规划；需另备数据库，不是已验收的正式运营配置 |

“可用内存”指扣除操作系统与其它程序后留给本工程的余量；MacOS / Windows 图形机器整机至少 8 GiB 内存，并仍需满足脚本部署的 4 GiB 可用余量。SSD 数值是安装系统后留给工程、SDK、缓存和少量数据的空闲空间，不是整盘容量；业务附件、日志与备份增长需另外扩容。

| 系统 | 系统与处理器条件 |
| --- | --- |
| [**MacOS**](https://www.apple.com/macos/) | 13 Ventura 或更高；Intel x86-64（amd64）或 Apple Silicon（arm64），机器须受该系统支持 |
| [**Windows**](https://www.microsoft.com/windows) | Windows 10 或更高 / Windows Server 2016 或更高；x64（amd64）或 ARM64，使用与系统一致的归档并满足所选系统自身硬件门槛 |
| [**Linux**](https://www.kernel.org/) | 内核 3.2 或更高；amd64 / arm64；选择仍受安全维护且与入口匹配的 Ubuntu、Debian、RockyLinux、Alibaba Cloud Linux 或 Alpine，系统自身要求更高时从其要求 |
| [**FreeBSD**](https://www.freebsd.org/) | amd64 / arm64；选择同时处于系统安全维护期与 Go 官方支持矩阵内的版本，具体版本下限尚未实机确认 |

系统兼容条件依据 [Go 官方最低要求](https://go.dev/wiki/MinimumRequirements)及 [Go on FreeBSD 支持矩阵](https://go.dev/wiki/FreeBSD)（2026-11-02 核对）；项目脚本归档只覆盖 amd64 / arm64，不提供 32 位部署。官方工具链兼容不代表本项目已在所有系统、版本或上述下限硬件通过验收，实机状态仍以本章支持矩阵为准。

网络：首次部署需能通过 HTTPS 443 访问 Go 下载站、模块源及系统软件源；已经启动的本机文件演示可继续离线；再次正常部署仍需联网核对官方最新版本。公网低负载演示可按至少 5 Mbps 可用上行作预算，附件流量增加时另行扩容，该数值不保证响应时延或并发量。对外统一开放反代 HTTPS 443，Go 默认 8080 与数据库端口仅供本机或受控内网，脚本不代开防火墙。

存储边界：文件模式与 [**PostgreSQL**](https://www.postgresql.org/) 模式均把全部业务历史和附件聚合到同一状态，读写时还会复制、序列化整份状态；数据增长会增加内存和磁盘开销。除现有状态外，至少另留一次原子写临时副本与一份备份的空间，并监测剩余内存、磁盘和写入耗时；切换数据库不能消除聚合存储瓶颈。当前尚无下限硬件压测、生产容量或并发验收，正式运营配置须在存储方案完善后按真实数据量与负载验证。

## <span id="jobs-toc-heading-5" data-jobs-toc="v2">当前商城页面与Demo模式</span><!-- jobs-toc:heading-end -->

单项目公网 Tunnel 使用本轮独立演示数据、临时客户账号及模拟支付。仅供合成资料调试。登录页可复制演示账号。联合调试使用本轮隔离学术数据和独立 JobsIM，并延续学术服务的模拟人工核款流程。服务器部署显式设 `DEMO_MODE=0`，覆盖继承的 Demo 开关。支付沿用显式进程配置，未设置时由后端默认 mock。这两个开关不写入 `.runtime/config.env`。Windows 退出时还原调用进程原有环境。

入口按各自 `index.html` 是否存在，分别优先选用 `代码/项目代码/前端/PC端/Web` 的标准响应式买方商城与 `代码/项目代码/前端/后台管理端/Flutter/Dist/ShopAdmin`。买方网页已随源码交付，支持手机竖屏，无需Flutter构建；管理后台仍需保留已构建目录。独立后端分发未携带对应目录时，分别回退到 `代码/项目代码/后端/后端代码/client-web`、`admin-web` 随包页面。启动日志显示最终目录，不自动构建Flutter、不复制或覆盖静态目录及运行数据。路径从脚本自身位置解析，改名、中文空格和工程外启动不影响选择。

## 二、<span id="section-2">第一次运行与配置</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

### 2.1、<span id="debug-https">本地调试 HTTPS 与证书信任</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

调试时选 Cloudflare Tunnel 并确认公开，浏览器可直接使用通过公信链探测的 HTTPS 地址。直接访问本机或局域网时，终端显示实际 HTTPS 地址和公开 `root-ca.cer`。首次使用时核对证书指纹，再按使用者授权导入当前用户或当前浏览器的信任库。MacOS 使用登录钥匙串的 SSL 信任，Windows 使用 `certmgr.msc` 中当前用户的受信任根证书存储，Linux／FreeBSD 在所用浏览器的证书管理器导入。在 iPhone 上安装公开证书后，到「设置 → 通用 → 关于本机 → 证书信任设置」启用信任。证书信任记录由使用者在对应存储按指纹移除。[Apple 钥匙串](https://support.apple.com/guide/keychain-access/change-the-trust-settings-of-a-certificate-kyca11871/mac) · [Windows 证书存储](https://learn.microsoft.com/en-us/windows-server/identity/ad-cs/inspect-certificates-manage-certificate-stores) · [Chromium 证书管理](https://chromium.googlesource.com/chromium/src/+/master/docs/linux/cert_management.md) · [iPhone 根证书信任](https://support.apple.com/en-us/102390)

各平台单项目本地部署与 MacOS 双项目调试均使用学术后端 `.runtime/local-https-ca/` 保存学术部署的 CA，在有效期内复用。每轮签发适用于本次回环或已选私有 IP 的服务证书，命令行健康检查使用打印路径同目录的 `root-ca.pem`。联合调试另由 JobsIM 独立签发证书，供学术后端验证该轮 JobsIM 服务。

<span id="deployment-browser-access">**部署访问入口。**</span>部署健康检查通过后，终端先显示买方 Web `/client/`，再显示已构建的管理后台 `/admin/`。每组集中列出该端网址、可用的调试账号、二维码及适用的启动命令。调试凭据分三行显示，首行为【付款人】或【协调人员】，接着分别显示「账户」和「密码」。窄窗口可以打开本组的本地扫码页链接，直接定位对应二维码。MacOS 的本地二维码页链接直接显示中文路径，空格等特殊字符保留 URL 转义。在 Apple 终端按住 ⌘ 双击打开。有图形桌面的交互终端提供 `fzf` 运行菜单。可打开用户端、管理端或两端，也可选择「返回部署结果」。按 Esc 或 ← 返回结果并让服务继续运行，回车重新打开菜单。按 `Ctrl+C`、选择「停止本轮服务」或关闭运行终端可结束本轮。缺少管理端成品时提示准备成品。无桌面、SSH 或重定向时可复制已显示的地址。其他系统可打开页面或按 Esc 跳过。 [管理后台打包说明](../代码/项目代码/前端/后台管理端/Flutter/README.md)

同网调试时，电脑浏览器选择所需端的「本机浏览器」链接。以本轮端口 `8180` 为例，用户端为 `https://127.0.0.1:8180/client/`，管理端为 `https://127.0.0.1:8180/admin/`。两者使用单独的回环证书，与局域网共用同一后端。浏览器若只信任项目 CA 的回环地址，直接打开私网 IP 可能出现 `NET::ERR_CERT_INVALID`。手机请用同网 IP 和对应二维码，在手机上独立核对并信任公开 CA。

临时公网通过验证后，部署结果和二维码只发布已核验的公网地址。Windows 联合穿透的两端菜单另提供明确标注的本机预填选项，选用它时隧道继续运行。联合调试确认退回局域网后，运行菜单和扫码页的「部署电脑打开」按钮使用已验证的回环地址，二维码和手机复制框使用同网地址。单项目穿透回退后保留本机 HTTPS。

MacOS 联合调试就绪后自动显示本轮付款人 `customer` 和协调人员 `admin` 的账号密码。有当前用户独占的 `0600` 本轮部署日志时，凭据同时记入该日志。局域网模式生成随机 12 位十六进制密码，选择临时公网模式时生成随机 16 位十六进制密码。MacOS 联合穿透时，从部署电脑的运行菜单打开用户端或管理端，各自获得与角色和已验证 HTTPS 源绑定的单次票据，5 分钟后失效。直接访问联合调试公网域名或手机扫码需手动填写。

**测试登录页**　八个平台的测试部署在本机打开或刷新回环地址 `https://127.0.0.1:端口/client/` 和 `https://127.0.0.1:端口/admin/` 时，由后端分别签发有效期 1 分钟的同源单次票据。用户端预填付款人，管理端预填协调人员。密码默认遮盖，允许修改，点击「登录」才提交。单项目同网测试为两端生成不同的临时密码，仅显示在交互终端，不改正式配置。显式公开的隔离演示可在临时域名填入演示凭据。线上及服务器部署不启用预填，二维码不包含凭据或票据。

项目官网按需交付。本项目当前省略官网，因此部署成功后通过菜单按需打开买方 Web 和管理后台。

本机及局域网调试的菜单可打开本轮公开 CA。若 Chrome 将 `https://` 划线并提示连接不私密，先核对终端打印的 SHA-256 指纹，再按授权在所用浏览器或系统的信任界面处理。系统健康检查与 Chrome 独立配置的信任可能不同。浏览器已单独配置信任时，可以直接选择页面。公网入口在打开前按系统信任检查实际地址。[Chrome 受限 CA 信任](https://chromeenterprise.google/intl/zh_cn/policies/ca-certificates-with-constraints/)

在当前 Chrome 配置中限定本项目 CA 的回环信任时，访问 `chrome://certificate-manager/`，在「自定义 → 由您安装」找到已核对指纹的证书，把名称约束设为 `localhost`，IP 范围设为 `127.0.0.1/32` 和 `::1/128`。Chrome 会在选择「可信」时立即应用信任，手动导入前需要确认这一步与随后保存约束的范围。撤销时在同一页面删除项目证书。此设置适用于回环证书，同网设备按照实际私网证书另行处理。[Chrome 证书验证说明](https://chromium.googlesource.com/chromium/src/+/main/net/data/ssl/chrome_root_store/faq.md)

- 首次显示绿色自述，按回车继续，误输入时重新等待。没有可交互输入会停止，不把EOF当确认。

- 先复用健康工具或静态锁完成 Bootstrap，模式确认后查询 Go 和 fzf 的官方稳定版。确认 Tunnel 后核对 cloudflared，缺失则安装，有新版则尝试升级，更新失败时复检已有可用工具。目标原生资产校验后放项目外版本缓存，保留全局安装与显式工具路径的原文件。

- 缺curl/tar/摘要工具时，Linux/FreeBSD使用本机已配置软件源安装必需包，需要管理员权限与交互确认；已有健康工具复用。MacOS缺系统工具时停止并给修复说明，不盲装包管理器。

- 设置监听地址、两组不同的账户密码（MacOS 本地调试至少4字符；服务器及其它平台至少12字符）。持久部署需要独立 PostgreSQL 19.x 数据库连接串。配置写 `../代码/项目代码/后端/后端代码/.runtime/config.env`，POSIX权限0600、Windows限制当前账户读取。日志不输出密码。该文件为数据，不会当脚本执行；未知配置键会拒绝。

- 构建到临时二进制，成功后替换程序。前台启动、显示日志路径，按 `Ctrl+C` 停止。再次运行保留配置与数据，不清理业务目录。

首次下载需HTTPS访问Go官方与模块源。macOS、Linux 和 FreeBSD 在未指定 `GOPROXY` 时按公网出口地区对公共模块源测速。大陆优先使用 [Goproxy.cn](https://goproxy.cn/)，境外和地区未知时只测 [Go 官方模块代理](https://proxy.golang.org/)，失败时可回退 `direct`。下载 Go 归档时，大陆优先使用[阿里云镜像](https://mirrors.aliyun.com/golang/)，境外和地区未知时仅使用官方地址。连续 20 秒低于 32 KiB/s 或网络中断时，切换到地区允许的地址并校验官方 SHA-256。选源只影响脚本当前进程，不修改系统网络代理或全局Go配置。可在启动前提供GOPROXY，或在配置文件中添加同名键。来源在构建前脱敏打印，go.sum固定依赖摘要。[工具链清单](./toolchains.json)保留2026-10-30核对的Bootstrap记录和归档摘要，旧版本不是最终上限；运行态每次采用官方最新稳定SDK／工具，业务库仅报告、独立回归后更新，详见[依赖版本流程](#latest-dependencies)。

### 2.2、<span id="server-https">服务器与线上模式 HTTPS</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

- `LISTEN_ADDR` 默认 `127.0.0.1:8080`。服务器和线上模式使用同机回环地址及原配置端口，支持 `127.0.0.1`、`localhost` 和 `[::1]`。
- 源站始终由项目 CA 签发并使用 HTTPS。服务器／线上源站证书最多有效 90 天，调试会话证书最多 24 小时，均受根证书有效期限制。证书到期前重新启动相应部署入口签发新证书。根证书续期后，代理需更新它所信任的公开 PEM。浏览器按[证书信任](#debug-https)操作，手机同网调试用独立真机模式。
- 公网入口在同机反向代理终止正式 TLS，再使用 HTTPS 连接回环源站。将公网 HTTPS 地址写入私有 `.runtime/config.env` 的 `PUBLIC_BASE_URL`。代理按终端打印的源站地址回源，校验项目公开 `root-ca.pem` 及源站名称，保留公开请求的 `Host`。使用代理可读取的公开 PEM 副本即可，项目 CA 私钥留在受控目录。
- 脚本先用项目 CA 验证回环源站，配置公网地址时再用系统信任验证公开证书及 `/healthz`。两次通过后才显示公网链接及二维码。公网检查失败时保留本机 HTTPS 源站供排查。

同机 [**Caddy**](https://caddyserver.com/) 示例。填写公网证书和私钥路径，按部署终端显示的值设置源站端口和公开 CA 路径。全局选项须与当前 Caddy 配置合并。[Caddy HTTPS 回源配置](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#https)

```caddyfile
{
    auto_https disable_redirects
}

shop.example.com {
    tls /path/to/public-cert.pem /path/to/public-key.pem
    reverse_proxy https://127.0.0.1:8080 {
        header_up Host {hostport}
        transport http {
            tls_trust_pool file /path/to/academic-origin-ca.pem
        }
    }
}
```

### 2.3、<span id="email-verification">邮箱验证码</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

注册须用验证码绑定邮箱。找回密码时，向同一邮箱发送重置验证码。注册和重置验证码不能互用。

1. 准备支持 SMTP 的发件服务，取得服务器主机、授权发件地址和该服务要求的凭据。部署主机需能连接 SMTP 出站端口并信任服务证书。
2. 在后端私有 `../代码/项目代码/后端/后端代码/.runtime/config.env` 填入以下键值，再重新启动对应系统的部署入口。首次部署生成的文件中已有注释模板，已有配置可以直接追加这些键。配置文件每行写 `键=值`，值原样读取，无需加引号。也可从启动进程提供同名环境变量。同名配置文件值优先。请保留文件原有私密权限。再次部署会校验和备份这份已登记的配置，再使用其中的新值。 [配置与恢复协议](#lifecycle-protocol)

   ```dotenv
   SMTP_HOST=smtp.example.com
   SMTP_FROM=mailer@example.com
   SMTP_TLS_MODE=starttls
   SMTP_PORT=
   SMTP_USERNAME=
   SMTP_PASSWORD=
   ```

   `SMTP_HOST` 只写主机名或 IP。端口留空时，`starttls` 使用 587，`implicit` 使用 465。服务要求认证时同时填写用户名和服务商提供的 SMTP 密码或授权码。MacOS／Windows 联合调试使用单独的测试 SMTP，通过启动环境传入上述参数并设置 `ACADEMIC_DEBUG_SMTP=1`。

3. 进入管理端「设置 → 注册与邮件」，查看「注册时必须验证并绑定邮箱」和邮件服务状态。此处只能查看状态。买方注册时先留空或输入无效邮箱，确认输入框右侧的「发送验证码」不可点击。再输入有效的测试邮箱，收到验证码后完成注册，并用绑定邮箱验证找回密码流程。「邮件服务已配置」只说明参数已加载，实际收件需单独验收。[后端邮件配置与接口](<../代码/项目代码/后端/后端代码/README.md#run>)

正式环境请求发信失败时，先核对 SMTP 主机和出站端口，再核对 TLS 模式、发件授权及 SMTP 凭据。显式 Demo 未配置 SMTP 时，使用页面标注的演示验证码完成验证，此时不会发送邮件。

## 三、<span id="section-3">命令与只读检查</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

以下命令从本说明所在的 `部署/` 目录运行。脚本按自身位置定位源码；从其它工作目录启动时，请相应替换脚本路径：

```shell
zsh './MacOS/【MacOS】部署.command/【MacOS】部署.command' --check
bash './Ubuntu/【Ubuntu】部署.sh/【Ubuntu】部署.sh' --check
sh './Alpine/【Alpine】部署.sh/【Alpine】部署.sh' --check
sh './FreeBSD/【FreeBSD】部署.sh/【FreeBSD】部署.sh' --check
```

[**PowerShell**](https://learn.microsoft.com/powershell/)检查与启动：

```powershell
powershell.exe -NoProfile -File .\Windows\【Windows】部署.ps1\【Windows】部署.ps1 -Check
.\Windows\【Windows】部署.cmd\【Windows】部署.cmd
```

`--check`/`-Check` 仅检查平台和源码路径，不下载、不写配置、不编译或启动。正常入口需要交互，自动化CI直接通过环境配置运行已构建Go程序，见[后端说明](../代码/项目代码/后端/后端代码/README.md)。脚本只配置自身运行实例，不注册系统服务或放开防火墙。

## 四、<span id="section-4">数据、迁移和常驻</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

<span id="postgres19-cutover">**PostgreSQL 19 切换说明**</span>

1、准备独立的 [**PostgreSQL**](https://www.postgresql.org/) 19.x 数据库及专用账号。账号要能在本项目模式中建表、读写业务表。数据库的安装、主版本迁移、账号和证书由运维准备。后端每次启动读取实际服务器版本，仅在库连接和 PostgreSQL 19.x 校验通过后继续。域名或非回环 IP 的连接及备用地址均需设 `sslmode=verify-full`，配置受信任的 CA 并使用与证书匹配的主机名。Unix Socket 和回环 IP 可直接连接。

2、从旧文件存储切换前，正常停止使用 `data/state.json` 的后端，私有备份整个 `data/` 和 `.runtime/config.env`。如果旧实例已使用外部 [**PostgreSQL**](https://www.postgresql.org/)，先把包含业务快照的整库迁移并验证至 19.x，再改应用连接串。首次部署按提示隐藏输入连接串。已存在配置时，在该文件的 `DATABASE_URL` 填入目标并保留文件原有私密权限。运行部署时跳过数据库归零，部署校验并备份已登记配置的内容修改。 [配置与恢复协议](#lifecycle-protocol)

3、后端核验连接及旧快照、独占旧数据目录，并在同一数据库事务内写入 `academic_runtime_state` 和切换登记。源 `data/state.json` 保持原样。若数据库已有不同的业务快照，则保留两边并停止。出现中断时保留 `data/.postgres-cutover.json`，使用同一连接重试。后续启动依据该私有凭据核对数据库身份，避免接错空库或重新覆盖线上新数据。切换后应用备份应同时保管数据库、切换凭据和有效配置。切回旧文件会丢失切换之后的业务写入，需要先按数据库备份方案回滚及对账。

持久部署也可使用已构建后端先完成切换，再由正常部署入口启动服务。将 `DATA_DIR` 设为已备份的业务数据绝对目录，在当前进程安全提供 `DATABASE_URL` 后执行 `.runtime/bin/server -migrate-postgres-deployment`。该命令只验证、迁移并登记数据库，不启动 HTTPS 服务。切换后同步核对私有 `.runtime/config.env` 的连接配置。

4、联合调试与公开临时 Demo 默认使用已登记的本机学术 PostgreSQL 19 库，部署时无需输入调试连接串。后端读取学术平台私有配置和已提交切换凭据，核对数字回环地址、端口、库名及库内登记后才创建调试数据。MacOS 遇到连接被拒绝时，可按归属及生效设置核验并启动原有集群，再重新连接。缺少有效登记、本机配置或权限时，部署会显示诊断。需要使用学术专用调试库时，可事先设置 `ACADEMIC_DEBUG_DATABASE_URL`。

无论使用哪个学术库，数据库账号须有 `CREATE` 权限。每轮创建独立的 `academic_debug_*` 数据库模式，只写本轮合成数据。后端日志记录模式名，停止后按日志核对该模式以清理。JobsIM 宿主实例使用自己的数据库和运行目录。

MacOS 隔离 PostgreSQL 19.0 已验证迁移、原文件不变、重启保持新写入、目标数据冲突拒绝、调试模式隔离、业务事务和备份归零。本机实例已把原文件快照完整迁入本机 PostgreSQL 19.0 专库并切换私有配置，应用后端仍保持停止。其它实例按各自数据库和备份执行。当前数据库结构与聚合模型见[数据库设计](../需求/数据库设计/数据库设计.md)。
- 当前入口以前台运行便于新手发现错误，关闭窗口就会停止。需要服务器重启后自动运行时，由运维将 `.runtime/bin/server` 接入 systemd、launchd 或Windows任务计划，使用同一工作目录和环境；未在脚本内静默创建系统常驻项。

### 4.1、<span id="database-reset">数据库数据归零</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

在独立调试部署使用。MacOS 和 Windows 可以双击入口，Linux 与 FreeBSD 在交互终端运行。独立入口先显示将停止当前工程的受管学术会话，直接按回车确认。脚本核对会话归属及进程身份，发现正在运行的受管会话时自动停止并等其退出，然后在操作锁保护下读入 `.runtime/config.env` 并显示实际数据目标。无法核实归属或确认退出时停止流程。停机可能同时结束该会话管理的隧道和伴随服务。外部 [**PostgreSQL**](https://www.postgresql.org/) 独立于学术服务会话，归零期间须可连接。持久型本地与线上部署共用这套配置路径，请在归零菜单中核对目标确实是调试数据。归零成功后可直接重启原部署。

MacOS 在已确认停机并进入归零流程后，如果已配置的 PostgreSQL 连接被拒绝，且已提交的切换凭据与数字回环地址、端口和业务库完全匹配，归零入口可恢复当前用户 `~/Library/Application Support/JobsSoftwareProjects/PG19` 的原集群。先检查集群、PostgreSQL 19 工具的归属及生效配置，确认停止后由 `pg_ctl` 等待启动。重新连接并核验业务库登记后才显示归零菜单。启动的数据库独立运行，退出归零菜单或关闭学术终端后仍可用。远程库、未知实例、处于备库、恢复或备份状态的集群、认证错误和缺少已提交凭据时按诊断处理。独立归零、部署前归零与反部署归零共用该恢复路径，MacOS 使用已登记的学术库启动调试时也按相同规则核验并恢复。本机正式部署沿用正常连接检查。

| 系统 | 归零脚本 |
| --- | --- |
| MacOS | [数据库数据归零.command](./MacOS/数据库数据归零.command) |
| Windows | [数据库数据归零.cmd](./Windows/数据库数据归零.cmd) |
| Ubuntu | [数据库数据归零.sh](./Ubuntu/数据库数据归零.sh) |
| Debian | [数据库数据归零.sh](./Debian/数据库数据归零.sh) |
| RockyLinux | [数据库数据归零.sh](./RockyLinux/数据库数据归零.sh) |
| AlibabaCloudLinux | [数据库数据归零.sh](./AlibabaCloudLinux/数据库数据归零.sh) |
| Alpine | [数据库数据归零.sh](./Alpine/数据库数据归零.sh) |
| FreeBSD | [数据库数据归零.sh](./FreeBSD/数据库数据归零.sh) |

- 交互使用已有 `fzf`，可通过 `FZF_BIN` 指定，支持复用 PATH 或校验通过的本项目部署缓存。使用 ↑／↓ 选择、回车确认、Esc 取消，子菜单按 ← 返回。缺少选择器或版本不兼容时停止。先静态检查部署程序内的归零能力标记，符合时直接复用。旧版使用本地 Go SDK 离线构建，终端显示准备阶段、编译耗时和结果。模块下载缓存副本、编译缓存和锁文件副本均放在本轮临时目录。
- 核对实际目标后，回车选择默认的「备份后归零」，再回车选系统桌面。也可选其他已有目录后手输或拖入。无桌面时只提供其他有效位置的选择。每次备份写到独立的 `AcademicServices-backup-日期-随机后缀`，同步到磁盘并读回比对，校验成功才归零。
- 选「不备份直接归零」后须输入原样大写 `YES`。支持着色的交互终端用红色加粗显示确认提示，`NO_COLOR`、纯文本模式和重定向时显示原文。确认不匹配时通过 fzf 选择重试、返回或取消。归零后恢复默认服务、商品和轮播，保留部署配置及内置管理账号原有凭据。
- 部署和反部署复用同一归零入口。部署前直接回车跳过，输入任意内容后回车选择归零。出现停机提示后，直接按回车确认，由部署流程接管并停止登记的旧会话。没有可用的旧业务数据时继续正常部署。反部署在既有执行确认前显示停机动作，完成授权后停止登记进程，再按选择处理数据和恢复资源。反部署的归零选择直接回车进入，输入任意内容后回车跳过并保留数据。停机确认后，数据备份和归零仍在菜单中单独选择，直接归零须输入 `YES`。归零成功或主动跳过后回到主流程，失败或取消时停止后续操作。非交互检查和计划保持只读。
- 文件模式以部署的 `data/state.json` 为目标，采用原有文件锁及原子替换。PostgreSQL 模式在展示菜单前核对本机已提交的切换凭据与目标库登记，并在持有事务锁时复核后才备份和替换 `academic_runtime_state` 的 `id=1` 业务快照。数据库结构、迁移和其它数据保留。请先断开当前业务库其它客户端。MacOS 联合调试临时实例的数据由各自调试流程管理。
- 恢复前确认备份内 `manifest.txt` 的目标并核对 `SHA256SUMS`。文件模式先停后端、保留现状副本，再用备份 `state.json` 恢复源文件并保持私有权限。PostgreSQL 可在同一专用库用 psql 启动事务，以 `\copy` 将备份 `postgres-state.csv` 读入单列 `payload jsonb` 临时表，确认恰好一行且 JSON 的 `schema` 为 2，再更新清单记录表中 `id=1 AND schema_version=2` 的 `payload`，核对恰好更新一行后提交。两种备份都包含私有业务数据，连接配置继续由原部署保管。

### 4.2、<span id="undeployment">成对反部署入口</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

每个平台分别提供反部署脚本包与标名“反部署（快捷入口）”的启动文件。部署入口负责安装与启动，反部署入口负责核对归属、处理数据和恢复资源；两者分别运行，快捷入口只转交各自唯一实现。

| 平台 | 反部署快捷入口 | 配套说明 |
| --- | --- | --- |
| MacOS | [【MacOS】双击反部署（快捷入口）.command](./MacOS/【MacOS】双击反部署（快捷入口）.command) | [反部署脚本说明](./MacOS/【MacOS】反部署.command/README.md) |
| Windows | [【Windows】双击反部署（快捷入口）.cmd](./Windows/【Windows】双击反部署（快捷入口）.cmd) | [Windows说明](./Windows/README.md#undeployment) |
| Ubuntu | [双击反部署（快捷入口）.desktop](./Ubuntu/双击反部署（快捷入口）.desktop) | [Ubuntu说明](./Ubuntu/README.md#undeployment) |
| Debian | [双击反部署（快捷入口）.desktop](./Debian/双击反部署（快捷入口）.desktop) | [Debian说明](./Debian/README.md#undeployment) |
| RockyLinux | [双击反部署（快捷入口）.desktop](./RockyLinux/双击反部署（快捷入口）.desktop) | [RockyLinux说明](./RockyLinux/README.md#undeployment) |
| AlibabaCloudLinux | [双击反部署（快捷入口）.desktop](./AlibabaCloudLinux/双击反部署（快捷入口）.desktop) | [AlibabaCloudLinux说明](./AlibabaCloudLinux/README.md#undeployment) |
| Alpine | [双击反部署（快捷入口）.desktop](./Alpine/双击反部署（快捷入口）.desktop) | [Alpine说明](./Alpine/README.md#undeployment) |
| FreeBSD | [双击反部署（快捷入口）.desktop](./FreeBSD/双击反部署（快捷入口）.desktop) | [FreeBSD说明](./FreeBSD/README.md#undeployment) |

- 部署在首次写入前记录原点、原件及资源摘要；运行资料共用一个后端目录，因此各平台通过共用归属门禁阻止相互接管。MacOS、Linux、FreeBSD和Windows的部署／反部署脚本各自内嵌本平台生命周期函数，状态协议及原点兼容规则保持一致。随项目复制时必须一并保留整个 `部署/`。
- 阅读自述后按回车，再按[共用归零流程](#database-reset)选择执行或跳过。反部署危险菜单默认取消。选中继续后，MacOS 直接按回车复核授权，其它 POSIX 系统按空格后回车，Windows 按空格。选择器由已有工具提供。
- 只停止记录中身份匹配的本次进程，只恢复本次覆盖且后态仍匹配的资源。已归档的手工配置修改保持在 `.runtime/config.env`。原有、共享、归属不明或后续改动的资源保留并列明未完成项。旧部署没有原点清单时停止。当前数据检查点用于资源恢复重试，避免重复备份或归零。
- 外部 PostgreSQL 依据已配置的专用业务库，由归零流程按单行业务快照进行备份或归零。跳过时保留业务数据。手动注册的常驻服务、独立隧道、反向代理、DNS及证书由各自管理入口撤回，共享系统软件包按原点规则处理。
- `--check`／`--plan`（Windows为 `-Check`／`-Plan`）只读。语法、隔离夹具与目标机器原生双击、真实数据库反部署分别验收；未使用用户真实环境进行删除测试。

### 4.3、<span id="lifecycle-protocol">内嵌生命周期与恢复协议</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

MacOS、Linux 和 FreeBSD 再次部署使用固定格式核验进程启动时间与完整命令行，终端语言、时区和列宽变化仍能识别同一会话。MacOS 旧相对路径启动的实例还须匹配工程目录和原会话登记。PID 复用或归属不明时停止接管。

这些系统在交接旧实例前选择部署模式。系统选择器不可用时，先尝试从已登记的项目外缓存定位 [**fzf**](https://github.com/junegunn/fzf)，校验路径及封存摘要后才使用。缓存无法核验或取消选择时保留旧实例。

部署入口收到归零选择后立即确认，并提示接下来进行部署预检。扫描受管资源、保存原件、校验变更、封存工程内资源和项目外依赖缓存时，终端原行刷新当前阶段、已用时间及已核对项数，行尾旋转。再次部署的预检通过后提示准备打开归零菜单。归零菜单出现后再选择数据处理方式。跳过归零仍会进行资源预检与封存。

支持着色的终端以绿色显示已通过的阶段。等待、取消和失败沿用各自状态提示，重定向和落盘日志保留纯文本。POSIX 资源清单分批读取权限与 SHA-256。进度输出到终端，日志就绪后同步记录。TSV 单独写入资源记录，沿用既有清单格式、归属和备份校验。

再次部署时，已登记且仍为普通文件的 `.runtime/config.env` 可接受 `DATABASE_URL`、SMTP 等手工内容修改。预检核对文件归属、路径和原有私密权限，并将修改后的配置保存到本平台的私有备份、校验后继续部署。最初的原点清单与原件保留作审计。反部署保留手工修改的配置，POSIX 入口会把保留配置列为未完全恢复。数据库归零仍按独立的目标校验和确认流程执行。

MacOS、Linux 与 FreeBSD 入口再次部署时，先比较当前资源与上次封存的 `after.tsv`。普通 `.DS_Store` 文件的新增、修改或缺失可忽略。旧清单已登记的 `.runtime/bin/server`、`.runtime/bin/deployqr` 普通文件，以及 `.tools/gobuildcache` 内符合标准布局的编译缓存变化，先备份校验再继续构建。编译缓存仅接受根目录、两位十六进制子目录、`README`、`trim.txt` 及对应目录内的 64 位十六进制名称加 `-a`／`-d` 文件。旧模块缓存只兼容 `.tools/gomodcache/cache/download/` 下标准模块版本空 `.lock` 文件及其对应父目录的新增或缺失，并纳入同一校验备份。配置文件缺失或权限不符、SDK 或模块内容变化、未知对象、符号链接及缓存目录或模块锁的权限变化都会阻止部署。

接受的现存配置、程序与缓存变化保存到 `../代码/项目代码/后端/后端代码/.deployment-state/posix/redeploy-backups/redeploy.XXXXXX/files/`。每轮使用独立私有目录，同目录保留 `previous-after.tsv`、`current.tsv`、`changes.tsv`、`missing.tsv`，校验摘要、权限及源文件后才写入 `verified`。缺失缓存仅记录旧清单行。最初的 `before.tsv`、`originals/` 和历史备份保持不变。备份失败或源文件在备份时变化即停止，只有带 `verified` 的目录可用作恢复包。

MacOS 后端从 `代码/后端/后端代码` 迁入 `代码/项目代码/后端/后端代码` 后，若旧会话已退出但未完成封存，预检会用进程回执和旧清单核对该会话的日志与固定二维码文件。备份校验通过后把这些文件补记到 `after.tsv`，旧版清单和本次补记项分别保存在同一备份目录的 `previous-after.tsv` 和 `recovered.tsv`。本轮后续取消时，已经校验的补记仍可用于下一次部署。

可以直接重跑原[MacOS 双击部署快捷入口](./MacOS/【MacOS】双击部署（快捷入口）.command)，无需删除状态目录或强制覆盖清单。若仍提示“部署前检查未通过”，按提示核对 `after.tsv` 与 `redeploy-check.tsv`，处理未授权变化或备份失败；清单门禁拒绝时只释放本轮操作锁，不重写 `after.tsv`，不执行反部署或处理业务数据。检查通过后的正常封存和反部署恢复仍按完整清单执行。

生命周期核心直接维护在各平台部署与反部署脚本中，接受两份脚本保留相同函数；没有运行时加载的独立生命周期库，也不通过生成器再输出脚本。脚本从自身位置解析项目及后端目录，保留 `代码/` 与 `部署/` 的相对结构；依赖系统 Shell、文件复制、文件状态及 SHA256 工具，不新增 Python 或 Node 运行依赖。各系统仍通过同一后端 `.deployment-state/owner` 与 `operation-lock` 互斥，不能覆盖另一系统的原点。

MacOS、Linux 与 FreeBSD 的内嵌函数按以下阶段工作：

- `lc_begin` 在用户确认后、首次写运行资源前调用，保存 `.runtime`、`.tools` 各文件的类型、摘要、权限和恢复副本，记录原有 data 及包装进程身份。中文、空格路径可用；换行、制表符、符号链接及特殊文件会阻断操作。
- `lc_checkpoint` 在构建完成、服务启动前复核编译缓存布局，再封存资源后态。`lc_record_process server|tunnel PID` 保存实际 PID、启动时间与命令行；身份不明、PID复用或进程无法退出时停止恢复。
- `lc_finalize` 在退出清理子进程后更新仅本轮日志、Quick配置及明确登记的本轮二维码产物摘要，再释放操作锁；构建前失败也保留现场，不能把无关资源变化静默纳入后态。
- `lc_note_external_resources` 在系统包安装前记录包管理器、请求包及原有安装状态，退出保存实际变化。共享系统包保留并返回“未完全恢复”，不宣称已完全还原环境。
- `lc_undeploy_main` 解析本入口的后端与平台状态，完成归属和反部署授权后，按选择调用共享归零入口，并登记 `data-completed`。后续恢复失败时沿用数据检查点，继续核对程序、配置与工具。

旧数据事务中的 `data-pending` 和 `data-destination` 仍用于查找原快照与旧隔离目录 `check-tree/data/`。旧事务未完成时保留现场，待核对历史收据和备份，避免用新菜单覆盖已确认快照。

危险确认后的纯文本审计位于 `.deployment-state/posix/operations.log`，资源差异见 `current.tsv`／`restored.tsv`，当前归零结果见 `data-completed`，旧事务的恢复包位置见 `data-pending`／`data-destination`。日志不打印账户密码或数据库连接串，状态、原件及备份包含私密配置，不能提交或公开。完成后仍保留原点审计和owner；下一次全新部署前，先将整个 `.deployment-state` 私密归档到项目外，脚本不覆盖旧原点。

Windows的内嵌函数维持同一归属边界，并保留本平台的收据、ACL、独占句柄、备份路径及服务标记核验；详细规则见[Windows反部署说明](./Windows/【Windows】反部署.ps1/README.md)。生命周期函数内部单独启用 `Set-StrictMode -Version 2`，不扩大到原有部署界面的脚本作用域。

语法及临时工程隔离用例不执行真实环境的安装或反部署，不能代替目标系统原生启动、真实数据库恢复及公网业务验收。

## 五、<span id="section-5">对外HTTPS</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

默认loopback只供本机。正式域名应在独立反向代理上配置HTTPS，将 `/api/v1/`、`/admin/`、`/client/` 转发到同一Go服务并保留Host。证书和域名由部署方提供，脚本不购买域名、不请求未知账户权限，不更改系统防火墙。

客户端填写 `https://域名/api/v1`。同源页面无需CORS；其它网页来源仅在 `CORS_ORIGINS` 中逐个填可信HTTPS origin，不能用 `*`。鸿蒙远程Web宿主与后端同源。公开HTTP传输登录密码不可作为正式部署方式。

## 六、<span id="section-6">目录与日志</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

```text
工程根目录/
├── 代码/
│   └── 后端/
│       ├── 接口契约/api.json
│       └── 后端代码/
│           ├── cmd/ / internal/ / Migrations/ / go.mod
│           ├── admin-web/ / client-web/  # 另行构建或随发布包携带
│           └── .runtime/ / .tools/ / data/  # 当前业务配置与数据；旧.tools只读候选，新增SDK转项目外缓存
├── 部署/
│   ├── MacOS/ / Windows/ / Ubuntu/ / Debian/
│   ├── RockyLinux/ / AlibabaCloudLinux/ / Alpine/ / FreeBSD/
│   └── toolchains.json / deploy-tools.lock.tsv
├── 测试/
└── 需求/
```

复制源码给另一台机器时，不带旧机器的 `.runtime/config.env` 或 `data`，首次启动重新配置；迁移现有业务则先正常停机并按备份恢复流程明确携带数据。不要让试用数据混入正式环境。

支持 ANSI 的交互终端把 URL 显示为绿色下划线，地址外恢复原样式。关闭颜色或重定向时保留纯文本，文件日志也保留纯文本。部署工具下载开始时回执，等待期间原行刷新已用时间，传输结束后再验证完整性。

Windows PowerShell 5.1 为保留完整的纯文本记录，对夹有地址的正文使用纯文本，支持虚拟终端的独立地址行可加绿色下划线。PowerShell 7 的 UTF-8 伪终端已隔离验证源码的 URL 样式与纯文本 Transcript。Windows PowerShell 5.1 的控制台绘制待原生验证。

## 七、<span id="local-tunnel">本地部署＋内网穿透</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

<strong style="color:#c62828;">关闭此运行终端，服务将结束</strong>。前台部署选定模式后、启动前显示此提示，每轮终端与日志各一次。支持颜色的终端使用红色加粗，非终端、`TERM=dumb` 或 `NO_COLOR` 时显示纯文本，日志不含颜色控制码。当前窗口管理本次后端与隧道，关闭终端或按 `Ctrl+C` 结束本次临时服务，业务数据与账户配置保留。

Ubuntu、Debian、RockyLinux、AlibabaCloudLinux、Alpine 和 FreeBSD 的再次部署先选择模式，再由接管锁串行验证并结束同项目旧会话。父进程守护仅回收本轮登记的后端和隧道，复核原锁后封存本轮资源。取消选项、旧事务归属不明或接管锁缺少可靠记录时保留现场。Windows 本地与联合调试模式使用系统 Job Object 管理子进程。六系统当前通过脚本语法检查，Bash 与 POSIX sh 的接管、主进程强制退出和解锁通过 MacOS 宿主隔离夹具。42 项反部署隔离用例通过。各 Linux／FreeBSD 桌面真实关窗和 Windows 原生 Job Object 仍待目标机验证。

复用现有电脑或服务器运行本工程，通过隧道的公网 HTTPS 地址让指定测试者访问。适用于前期少量合成数据联调；服务仍监听 `127.0.0.1:8080`，无需把监听改成 `0.0.0.0`，也无需向路由器开放 8080 或数据库端口。工具与安装包随平台选择，不能把其它系统的二进制直接拿来运行。

### 7.1、<span id="local-tunnel-start">用fzf选择本地或服务器部署</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

先选择与宿主系统一致的入口，所有命令以本 `部署` 目录为基准，只运行对应一行；双击入口与命令行入口是同一套部署逻辑。

| 宿主 | 本机启动 | 隧道工具与平台说明 |
| --- | --- | --- |
| MacOS | `zsh './MacOS/【MacOS】部署.command/【MacOS】部署.command'` | [Mac原生cpolar、Darwin cloudflared](./MacOS/README.md#local-tunnel) |
| Windows | `.\Windows\【Windows】部署.cmd\【Windows】部署.cmd` | [Windows安装包、GUI或PowerShell](./Windows/README.md#local-tunnel) |
| Ubuntu | `bash './Ubuntu/【Ubuntu】部署.sh/【Ubuntu】部署.sh'` | [Linux原生包、apt辅助工具](./Ubuntu/README.md#local-tunnel) |
| Debian | `bash './Debian/【Debian】部署.sh/【Debian】部署.sh'` | [Linux原生包、apt辅助工具](./Debian/README.md#local-tunnel) |
| Rocky Linux | `bash './RockyLinux/【RockyLinux】部署.sh/【RockyLinux】部署.sh'` | [Linux原生包、dnf辅助工具](./RockyLinux/README.md#local-tunnel) |
| Alibaba Cloud Linux | `bash './AlibabaCloudLinux/【AlibabaCloudLinux】部署.sh/【AlibabaCloudLinux】部署.sh'` | [Linux原生包、dnf辅助工具](./AlibabaCloudLinux/README.md#local-tunnel) |
| Alpine | `sh './Alpine/【Alpine】部署.sh/【Alpine】部署.sh'` | [musl、仓库候选与独立二进制边界](./Alpine/README.md#local-tunnel) |
| FreeBSD | `sh './FreeBSD/【FreeBSD】部署.sh/【FreeBSD】部署.sh'` | [FreeBSD amd64 cpolar、Ports cloudflared](./FreeBSD/README.md#local-tunnel) |

阅读脚本自述并回车后，MacOS／Windows 联合调试从「调试模式」选择「局域网 IP ＋ 临时 HTTPS 域名（Cloudflare Tunnel）」，先确认局域网地址，再确认公开。各系统单项目从「本地部署」选择「Cloudflare Tunnel（临时公网）」并确认公开。脚本每次核对官方稳定版与所需能力，缺少 cloudflared 时安装，有新版时尝试升级，按系统与架构校验下载后放在项目外受管缓存。FreeBSD 没有上游原生包时使用官方签名软件仓的当前 ABI 包。更新失败时复检原工具。

单项目 Tunnel 的 Demo 每次运行建立独立演示数据，使用临时账号和模拟支付，保留原有文件库、数据库和公共服务配置。MacOS／Windows 联合调试沿用独立 JobsIM 与本轮隔离学术数据，只穿透学术服务。脚本用公开项目 CA 校验 HTTPS 源站，用系统信任探测实际 Tunnel 网址、健康接口、用户页和已有管理页，通过后再发布网址与二维码。浏览器访问 Tunnel 无需导入项目 CA。连接器按 [Cloudflare 运行参数](https://developers.cloudflare.com/tunnel/reference/run-parameters/#protocol) 使用 HTTP/2。

每轮默认倒计时 60 秒。当前进程可用 `TUNNEL_START_TIMEOUT` 将每轮调整为 1 至 300 秒。收到域名后立即验证，提前通过即可使用。倒计时结束时重新读取当前域名并复检一次。若仍未通过，`fzf` 提供以下选择。

- **继续等待** 保留当前连接器，开始下一轮倒计时。
- **重新 Tunnel 穿透** 先回收本轮连接器，再申请新域名。学术后端、调试数据与 JobsIM 保持运行。
- **退回局域网部署** 撤回公网入口，保留同网调试。单项目穿透仅监听回环，菜单对应显示「退回本机部署」。

连接器退出后不能续等。若缺少连接器，可停止或明确选择回退。只有选中回退项并按回车才切换入口。恢复菜单中按 Esc、← 或 Ctrl+C 会停止本轮部署。菜单不可用、选择异常或无法交互时也停止，不发布本地入口。这与网站就绪后的运行菜单不同，运行菜单按 Esc 会保留已启动的服务。

“服务器部署”：保留原监听/数据库配置，编译并前台运行后端，不启动隧道、不开放防火墙。部署方配置反向代理或固定域名入口时使用该模式，并按实际正式方案配置源站与 TLS。

自动Quick路线会在 `../代码/项目代码/后端/后端代码/.runtime/logs/` 创建本次会话的 `{}` 空YAML，显式传给 `--config`，不读取或改写个人 `.cloudflared/config.yml`，也不复用已有命名Tunnel配置；实际cloudflared子进程局部移除继承的 `TUNNEL_*` 环境，防止已有名称/域名/Token设置改变本次Quick模式，父环境保留。fzf健康探针与实际菜单都局部清空默认命令/选项，随后恢复宿主环境。

可通过当前进程 `GO_BIN`、`FZF_BIN`、`CLOUDFLARED_BIN` 指向已验证的原生工具；正常部署仍比较本次官方最新稳定版本，显式旧路径不合要求时停止而不擅自覆盖。平台是否有当前正式资产以本次官方元数据为准；缺包返回unsupported，不下载另一架构或拿旧锁冒充最新。仅已安装原生工具达到该正式版本且健康时可继续；否则按平台说明另行准备后重试。Alpine仍检查musl执行兼容，不混装edge或glibc。

首次配置时使用 `127.0.0.1:8080`，持久部署需要独立 PostgreSQL 19.x 数据库连接串；管理员与客户各设置不同的非默认密码（MacOS 本地调试至少4字符；服务器及其它平台至少12字符）。再次启动会复用 `../代码/项目代码/后端/后端代码/.runtime/config.env`，应先确认它的监听、账户与数据目标；不要为了重新输入密码删除现有数据或配置。外部数据库及旧数据切换见[PostgreSQL 19 切换说明](#postgres19-cutover)。窗口保持运行，再开一个终端做健康检查。只有选择公网穿透才自动启动 Quick Tunnel。下面手动客户端段落用于替代路线与固定地址。

```shell
curl --fail --cacert '/本轮公开CA目录/root-ca.pem' 'https://127.0.0.1:8080/healthz'
```

Windows 使用 PowerShell 中的 `curl.exe`，把 CA 路径换成终端显示的公开证书所在位置。

```powershell
curl.exe --fail --cacert 'C:\本轮公开CA目录\root-ca.pem' 'https://127.0.0.1:8080/healthz'
```

仅在「服务器部署」由代理负责 TLS 且源站采用明文回环的方案中，健康检查使用所配置的 HTTP 端点。局域网模式使用本轮选定的私有 IP。
本机 `/healthz` 应返回成功，`/client/` 和 `/admin/` 应加载本次部署的 Web 产物。只复制 Go 源码不会生成 Flutter 网页；若产物缺失，先按客户端说明构建，再将构建产物随 `代码/项目代码/后端/` 和根目录 `部署/` 一起分发，保留原相对层级。不能用前端“本地演示”页面冒充后端运行成功。

### 7.2、<span id="local-tunnel-tools">本平台手动备选工具与费用</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

默认自动路线使用Cloudflare Quick：零账号、零域名、零隧道套餐费用；主机电费/宽带等仍由使用者承担。适合先验通，地址不固定且无SLA。下面cpolar为大陆网络或固定地址的手动备选，需要自己的账号/Token；不由脚本采购或写入凭据。

优先在已经使用的主机完成本机启动，再选择穿透工具。工具品牌可跨系统使用，实际差异是客户端操作系统/架构、安装格式、命令解释器与常驻方式：

| 平台 | 首选准备方式 | 不能套用的部分 |
| --- | --- | --- |
| MacOS | cpolar的Darwin arm64/amd64 ZIP；cloudflared用Homebrew或Darwin包 | 不运行Windows EXE或Linux ELF |
| Windows | cpolar原生安装器/GUI或PowerShell前台；cloudflared Windows x64 EXE | GUI服务和CLI不能无意启动两份；ARM64隧道工具另验 |
| Ubuntu / Debian | cpolar Linux ZIP；cloudflared Linux二进制或官方DEB | 只在缺解压工具时审阅apt安装，不执行全系统升级 |
| Rocky / Alibaba Cloud Linux | cpolar Linux ZIP；cloudflared Linux二进制或官方RPM | 不复制apt、deb安装和MacOS服务命令 |
| Alpine | cloudflared当前受信仓候选或官方Linux二进制先验启动 | 当前可查包位于edge/testing，稳定源不混装；musl兼容须验 |
| FreeBSD | 官网FreeBSD amd64 cpolar ZIP；或FreeBSD Ports cloudflared | amd64不能冒充arm64支持，Linux包不是FreeBSD包 |

逐平台的下载来源、版本检查和命令在上表链接中展开。通用命令示例假定工具已安装在当前终端PATH，或由操作者替换成当前客户端的实际路径；Windows使用 `.\cpolar.exe`，POSIX手动解压通常使用 `./cpolar`。

[**cpolar**](https://www.cpolar.com/) 在官网2026-11-02展示：免费版1Mbps、随机地址、1个在线进程与4条隧道；基础版99元/年、2Mbps、3个保留子域名与8条隧道；专业版149元/年、3Mbps、可自定义域名与2个在线进程。一台电脑上的两个项目可在一个进程内配置两条隧道，数量上无需分别买两份基础套餐；不把两条隧道的带宽相加，实际额度与价格以[官方套餐页](https://www.cpolar.com/pricing)为准。免费/基础普通 HTTP 隧道也可生成公网 HTTPS 地址，专业版“端到端HTTPS”是另一项能力。

需要下载匹配系统和架构的原生客户端，先运行版本检查再配置；不使用关闭证书校验、来源不明镜像或修改系统全局代理来处理下载失败。首次使用隧道会让选定的本地应用变成公网可达；应先确认服务账户、拟公开的两个端口及测试范围。本说明提供操作步骤，不代表已经安装客户端、购买套餐或建立公网入口。

### 7.3、<span id="local-tunnel-two-projects">同一主机上的两个项目</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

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

POSIX手动客户端：

```shell
./cpolar start \
  -config="./cpolar-private.yml" \
  repair academic
```

Windows客户端目录：

```powershell
.\cpolar.exe start `
  -config=".\cpolar-private.yml" `
  repair academic
```

上述命令在保存客户端和私有配置的目录中运行。单项目将最后的 `repair academic` 改为 `academic`；双项目使用同一个 cpolar 进程显式启动两个名称。不要用 `start-all` 顺带启动旧配置里的 SSH、远程桌面或管理端口。GUI/后台服务与前台 CLI 二选一，避免基础套餐的1进程额度被第二个客户端占用。前台日志中的两个 HTTPS 地址才是本次实际地址，示例不预先假定域名后缀。

### 7.4、<span id="local-tunnel-fixed">从随机地址改成固定地址</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

- 免费版先验证链路。随机地址会变化，不要把它永久写进已经分发的 App；本次停止后新建的地址也不能当作同一稳定地址。

- 需要固定地址时，在 cpolar 后台按套餐保留两个不同的子域名，记录名称和所属地区。只在各自隧道下增加 `subdomain: 实际保留名称`，并把 `region` 改成后台记录的同一地区；其余端口和同源规则不变。名称冲突、地区不匹配或套餐不支持时先处理后台配置，不反复更改业务数据。

- 选择自有域名需要相应套餐、自己控制的 DNS 和有效 HTTPS 证书/服务配置；按[官方自定义域名说明](https://www.cpolar.com/docs)完成域名与证书核验，不能把基础版的“保留子域名”写成任意自有域名。域名、证书和固定地址资格属于部署方账户资源。

- 浏览器使用 `https://实际学术域名/client/` 或 `/admin/`；桌面客户端设置完整 `https://实际学术域名/api/v1`；移动端按模块说明填写/构建相同 API 地址。手机上的 `127.0.0.1` 是手机本身。微信小程序正式发布还须按平台要求配置自有 AppID、HTTPS 合法域名等，不以临时隧道地址代替发布验收。

### 7.5、<span id="local-tunnel-cloudflare">Cloudflare 手动临时与固定隧道</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

从 [Cloudflare 官方下载页](https://developers.cloudflare.com/tunnel/downloads/) 选择本平台与架构；MacOS已有Homebrew可审阅后安装，Linux选择对应独立二进制/DEB/RPM，Windows用原生EXE。Alpine/FreeBSD按各自说明先核软件仓或ABI，不能把Linux安装命令照搬。每种路线先做版本检查，均不默认注册后台服务。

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

Windows客户端目录：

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

### 7.6、<span id="local-tunnel-acceptance">公网验收、运行与停止</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

- 先用电脑本机访问健康接口，再让手机关闭 Wi-Fi、通过移动网络访问实际 HTTPS 域名的 `/healthz`、`/client/` 和 `/admin/`。证书错误或路由错误停止排查，不关闭证书验证。测试人员不用安装隧道客户端。

- 用客户账户创建一条带可识别标记的合成需求，刷新并从另一客户端重读；再用管理员查看同一编号。应核实成功响应来自后端，而非“本地演示”缓存。前端 API 回退允许页面继续展示，页面能打开或样例能操作并不能证明穿透成功。

- 验证未登录请求私有接口被拒绝、客户不能读取他人私有文件、上传后可按权限重新下载。当前单文件8MB、每单最多50份/合计64MB，上传请求体还有应用限制；隧道“不限流量”不能取消这些限制。超时写入先查询原操作，保留原幂等键，不换新键重复提交。

- 自动本地模式保留一个运行窗口；手动模式保留后端窗口与隧道窗口。自动本地模式的子日志为入口显示日志名追加 `.server.log` / `.tunnel.log`；Windows分别追加 `.server.stdout.log`、`.server.stderr.log`、`.tunnel.stdout.log`、`.tunnel.stderr.log`。可将 cpolar 的 `log` 配置为工程外私有日志文件，但不要启用包含正文/Token的 HTTP 检查或公开本地管理界面；分享日志前脱敏。后端日志位于 `../代码/项目代码/后端/后端代码/.runtime/logs/`，实际文件名由启动入口显示。

- 睡眠、合盖、关机、宽带断开或系统重启都会影响访问。MacOS、Windows、Linux与FreeBSD分别按本平台说明保持当前展示会话唤醒；避免默认全局改电源策略。后台常驻只在前台验证成功后另行审阅，应用与隧道分别管理。 速度取决于主机宽带上行、隧道套餐及真实网络，低访问量也不能保证大附件快速传输。

- 自动本地模式在本项目窗口按 `Ctrl+C`，脚本只回收本次创建的后端与隧道，不按进程名或端口杀其它服务；后端退出会回收隧道。连接器先退出时保留健康的后端，可重新穿透或回退。Shell先TERM宽限最多5秒，再强制结束本次仍存活的子进程；Windows只操作本次Process对象。手动模式停止时先关闭这两个公网隧道：前台进程按 `Ctrl+C`；GUI/服务模式只禁用对应两条隧道，不停止其它项目的共用服务。再从外部网络发一个新的健康请求，确认入口已不能到达本机；缓存页面仍显示不代表隧道仍在线。长期不用时，在提供商后台撤销对应路由/域名绑定；Token疑似泄露时在后台撤销并重新签发，不能只隐藏网址。

- 随后在后端窗口按 `Ctrl+C`，正常退出后备份整个 `../代码/项目代码/后端/后端代码/data/` 与有效部署配置。公网域名、隧道停用不会自动删除本地数据；卸载客户端也不等于后台路由已经撤销。密钥/Token与业务备份分开保管，恢复前保留当前数据副本，不用重装覆盖原文件。

### 7.7、<span id="local-tunnel-troubleshooting">常见问题与验证范围</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 现象 | 排查顺序 |
| --- | --- |
| fzf取消/空选/报错 | 业务尚未启动；排查终端是否交互、工具版本能力和日志，再重新明确选择，不使用参数绕过菜单 |
| 没有原生工具资产 | 查看平台/架构与受信仓候选，健康原生工具可按当前进程变量指定；不使用其它架构或修改系统源蒙混安装 |
| 穿透超时且复检未通过 | 区分未收到域名和 HTTPS 校验失败。`curl 6` 表示本机未能解析临时域名，可先选「继续等待」。核对最后一次失败的路径、curl 退出码、HTTP 状态及连接器日志。按菜单继续等待、重新穿透或回退。 |
| 502 / 无法连接本机 | 先看本机 `/healthz`，再核对隧道目标端口与所在主机；不要先开放防火墙或改监听为全网 |
| 首页能开，提交被拒 | 检查公网 `Host` 是否被改成 localhost、浏览器 `Origin` 是否同源、实际 API 是否请求同一 HTTPS 主机 |
| 页面显示演示样例 | 检查健康/API响应、前端实际服务地址和服务端日志；通过真实写入刷新重读判断是否连通 |
| 随机地址失效 | 查看当前客户端日志/后台，免费地址会变化；固定地址须核对保留名称与地区 |
| 两个隧道互相掉线 | 检查是否启动多个客户端进程或GUI服务；在一进程中只启动所需两条隧道 |
| 上传失败或很慢 | 核对应用8MB限制、超时、实际上行、套餐带宽及服务商单请求限制，不把问题直接归为数据库故障 |
| 电脑重启后不可访问 | 应用和隧道都要恢复；先前台验证，再选择本平台服务/任务计划，保持数据目录与私有配置路径一致 |

本节按现有源码、部署入口与官方工具资料编写；不代表已经在本平台安装隧道、开通账号、实测公网读写或完成最低资源/并发验收。原有平台验证状态继续有效，真实资料与正式运营条件仍须按工程范围逐项验收。平台差异与共用说明见[本章平台入口](#local-tunnel-start)。

## 八、<span id="unit-code-maps">各实施单元代码地图</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

[部署流程阅读版](./部署流程阅读版.html)汇总各平台说明的八张流程图，可直接在浏览器打开。支持双指捏合或滚轮缩放、拖动查看和键盘操作。各平台 Markdown 流程图变更后，从项目根目录运行 `node 需求/阅读资源/同步部署流程图.mjs` 同步离线阅读版。

- [MacOS 部署](MacOS/代码地图/README.md)
- [Windows 部署](Windows/代码地图/README.md)
- [Ubuntu 部署](Ubuntu/代码地图/README.md)
- [Debian 部署](Debian/代码地图/README.md)
- [RockyLinux 部署](RockyLinux/代码地图/README.md)
- [AlibabaCloudLinux 部署](AlibabaCloudLinux/代码地图/README.md)
- [Alpine 部署](Alpine/代码地图/README.md)
- [FreeBSD 部署](FreeBSD/代码地图/README.md)


## 九、<span id="latest-dependencies">运行态最新SDK／工具与业务锁分层</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

静态 `deploy-tools.lock.tsv` 和 `toolchains.json` 保留Bootstrap归档基线；正常部署每次由[标准库Go组件](./公共组件/依赖版本/README.md)只读查询Go官方stable、fzf官方latest，本地模式再查cloudflared。下载、SHA256、原生版本与执行健康核验全部通过后才采用对应版本；缺目标资产不跨架构替代。显式指定的旧工具不被静默覆盖，`--check`／`--plan` 不联网、不构建解析器或写缓存。

公共工具与检查副本位于项目外、按规范后端路径SHA隔离的命名空间：MacOS为 `~/Library/Caches/AcademicServices/deployment/project-<SHA>/`，Linux／FreeBSD为 `${XDG_CACHE_HOME:-$HOME/.cache}/AcademicServices/deployment/project-<SHA>/`，Windows为 `%LOCALAPPDATA%\AcademicServices\deployment\project-<SHA>\`；其下 `.tools/<tool>/<os-arch>/<version>` 保存工具，`.runtime` 保存解析器及临时mod／sum。旧源码 `.tools` 仅只读候选；外置缓存采用独立before／after、originals和归属子收据，反部署精确撤回有依据且未后改的本项目变更，原有、后改、活用和归属未知资源保留报告。

POSIX 再次部署时分别报告项目外缓存的扫描和清单比对结果。比对失败时，终端给出 `cache-origin/after.tsv` 与 `cache-origin/current.tsv` 的位置，便于核对差异。

后端和二维码业务模块在当前模块路径范围内限时检查可用更新，使用完整的临时 mod／sum 副本。MacOS 后端可在用户确认后按报告的精确版本试更，回归使用独立 Go 环境，有外置测试时先确认能够发现测试，通过后才写入源码 `go.mod` 与 `go.sum`。成功后再次检查可能出现候选版本新带入的间接依赖。二维码及其他平台的业务依赖保持只读报告。查询或候选失败时按原锁构建，路径、副本或源码不变性异常时停止，取消继续传播。构建同样使用临时 modfile 和 `-mod=readonly`，并核对源码锁。[MacOS 更新流程](./MacOS/README.md#latest-dependencies)

Flutter、Python 桌面、Pods、Gradle、Android、iOS 和鸿蒙 SDK 由对应客户端工程管理。后端部署托管已有静态产物。

官方元数据临时网络、限流和5xx错误按原生入口现有等待／取消机制重试获取；来源、结构、正式标签、摘要异常立即停止，不无限重试校验错误，也不把旧锁伪称最新。组件及SDK子树由本次原生入口监督回收，不重复执行业务部署。新流程的隔离测试与各系统原生部署验收分别记录。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>
**扫码访问：** 地址生成后仍逐行显示完整 URL，并分别生成用户端、管理端的本地二维码。支持颜色且足够宽的终端直接显示黑白码；窄终端、非 TTY、`NO_COLOR` 或 Windows 纯文本环境，打开日志列出的 `.runtime/access-qr.*/index.html`（Windows 为 `access-qr-编号`）扫码，可保存 SVG/PNG。二维码不经过在线服务；隧道地址变化会重新生成，退出时页面标记失效。服务器可通过环境变量或 `.runtime/config.env` 的 `PUBLIC_BASE_URL=https://实际域名` 指定不含账户、查询参数或片段的基地址；脚本验证公网证书及健康响应后才显示网址和二维码。未配置时以项目 CA 在原回环端口提供本机 HTTPS，仅部署主机可访问。二维码辅助失败只告警，原 URL 与健康服务保留，产物仍由反部署清单管理。详见[二维码输出、固定依赖与使用边界](./公共组件/地址二维码/README.md)。


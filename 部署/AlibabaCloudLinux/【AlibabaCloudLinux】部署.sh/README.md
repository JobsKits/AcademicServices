# AlibabaCloudLinux 部署入口

## <span id="deployment-flow">部署流程</span>

[运行脚本](./【AlibabaCloudLinux】部署.sh) · [配对反部署流程](../【AlibabaCloudLinux】反部署.sh/README.md#undeployment-flow) · [系统部署说明](../README.md#deployment-flow)

```mermaid
flowchart TD
    start["【AlibabaCloudLinux】部署.sh"] --> args{"运行方式"}
    args -->|--check 或 --plan| preview["只读检查或显示计划后退出"]
    args -->|交互部署| consent{"阅读自述后回车？"}
    consent -->|否| stop["取消或报告失败，结束本轮"]
    consent -->|是| source{"AlibabaCloudLinux 系统和源码匹配？"}
    source -->|否| stop
    source -->|是| mode{"已有部署记录？"}
    mode -->|是| choose["先选择本地或服务器及访问范围"]
    choose -->|取消| stop
    choose -->|确认| reset
    mode -->|否| reset
    reset{"是否申请数据库归零？"}
    reset -->|直接回车，保留数据| origin
    reset -->|输入内容后回车| shutdown{"确认先停止受管会话？"}
    shutdown -->|取消| stop
    shutdown -->|回车| origin
    origin["核验并交接旧会话，保存部署原点"] --> policy{"已申请归零？"}
    policy -->|是| clear["按共用菜单核对数据、备份和归零操作"]
    clear -->|失败或取消| stop
    clear -->|完成或无可处理数据| config
    policy -->|否| config
    config["首次部署选择本地或服务器"] --> setup["检查工具和账户，临时公网需确认公开"]
    setup -->|失败或取消| stop
    setup -->|通过| build["构建后端并签发 HTTPS 证书"]
    build --> launch
    launch["启动学术后端，核验 PostgreSQL 19.x 与 HTTPS"] --> healthy{"服务健康？"}
    healthy -->|否| stop
    healthy -->|是| access{"访问方式"}
    access -->|本机、局域网或服务器| ready["显示已验证的访问地址"]
    access -->|临时公网| connect["启动 HTTP/2 隧道"]
    connect --> tunnel{"默认倒计时 60 秒，超时复检一次<br/>公网 HTTPS、健康接口及页面通过？"}
    tunnel -->|是| ready
    tunnel -->|复检失败或连接器退出| choice{"fzf 选择下一步"}
    choice -->|继续等待，限原连接器仍在运行| tunnel
    choice -->|重新 Tunnel 穿透| connect
    choice -->|确认退回本机部署| fallback["回收隧道，保留本机 HTTPS"]
    choice -->|取消或无法选择| stop
    fallback --> ready
    ready --> run["前台运行，退出时回收本轮进程并保留记录"]
```

## 运行说明

交互终端在同一行更新耗时或倒计时，有计数时同步显示已核对项数，行尾持续旋转。结束时清行并显示结果，纯文本输出和日志不含动画。

新用户注册须用验证码绑定邮箱。正式发信需在后端的私有 `.runtime/config.env` 中配置可用的 SMTP 发件服务，或从启动进程传入。首次创建的配置已列出注释模板。 [配置与收件验收](../../README.md#email-verification)

服务器与线上模式在原回环端口提供 HTTPS。公网反向代理使用终端打印的 HTTPS 源站地址和公开 CA，在证书和健康检查通过后提供对外地址。[服务器 HTTPS](../../README.md#server-https)

**当前依赖流程：** 模式确认后每次核查官方最新稳定Go／fzf，本地模式另查cloudflared；缺失时先按旧锁引导，再用标准库解析器取得最新资产并校验。工具采用项目外、按规范后端路径隔离的版本缓存，外置缓存另有原点与恢复收据。后端及二维码业务库仅限时报告更新、独立回归后更新，源锁不变；退出3提示未完成后按锁构建，退出2停止核对，取消传播。`--check`／`--plan` 保持只读；客户端工程不被自动更新。详细版本、缓存与失败边界见[本平台依赖流程](../README.md#latest-dependencies)。

## 当前商城页面与Demo模式

本地部署＋内网穿透固定使用 `DEMO_MODE=1`、`PAYMENT_MODE=mock`。登录页展示并允许复制演示管理员和客户的测试账号密码，支付按模拟成功处理。请为此模式使用专用演示账户与合成数据。服务器部署显式设 `DEMO_MODE=0`，覆盖继承的Demo开关，接口不返回密码；支付沿用显式进程配置，未设置时由后端默认mock。这两个开关不写入 `.runtime/config.env`。演示密码不写入部署日志。

入口按各自 `index.html` 是否存在，分别优先选用 `代码/项目代码/前端/PC端/Web` 与 `代码/项目代码/前端/后台管理端/Flutter/Dist/ShopAdmin`。完整工程请保留这些已构建目录；独立后端分发未携带对应构建包时，分别回退到 `代码/项目代码/后端/后端代码/client-web`、`admin-web` 随包页面。启动日志显示最终目录，不自动构建Flutter、不复制或覆盖静态目录及运行数据。路径从脚本自身位置解析，改名、中文空格和工程外启动不影响选择。

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../../README.md#lifecycle-protocol)。

此目录与实际脚本同名；直接运行本目录内的同名脚本。复制根目录的 `代码/` 与 `部署/` 并保留原相对层级，不能单独移动这个脚本包。

在上一层平台目录可直接双击 [双击部署（快捷入口）.desktop](../双击部署（快捷入口）.desktop)；快捷入口调用本包内的部署实现，复用自述与确认。

**扫码访问**　部署结果先列用户端，再列已构建的管理端。每组列出浏览器地址和可用的测试信息。有手机入口时，同组显示二维码和本地页面链接。`#entry-1` 定位用户端，`#entry-2` 定位管理端。二维码只包含访问地址。支持颜色且足够宽的终端直接显示黑白码。窄终端、非 TTY 或 `NO_COLOR` 下可打开本组链接，在 `.runtime/access-qr.*/index.html` 扫码或保存 SVG/PNG。二维码在本机生成。隧道地址变化会重新生成，退出时页面标记失效。

服务器可通过环境变量或 `.runtime/config.env` 的 `PUBLIC_BASE_URL=https://实际域名` 指定不含账户、查询参数或片段的基地址；脚本验证公网证书及健康响应后才显示网址和二维码。未配置时以项目 CA 在原回环端口提供本机 HTTPS，仅部署主机可访问。二维码辅助失败只告警，原 URL 与健康服务保留，产物仍由反部署清单管理。详见[二维码输出、固定依赖与使用边界](../../公共组件/地址二维码/README.md)。

## 最低机器配置

正常脚本编译部署预算：64位2核、4 GiB可用内存、20 GiB空闲SSD；图形主机整机至少8 GiB。数据、附件、日志增长另计，未作容量实测。

## 本地部署＋内网穿透

**关闭此运行终端，服务将结束**。前台部署选定模式后、启动前显示此提示，每轮终端与日志各一次。支持颜色的终端使用红色加粗，非终端、`TERM=dumb` 或 `NO_COLOR` 时显示纯文本，日志不含颜色控制码。当前窗口管理本次后端与隧道，关闭终端或按 `Ctrl+C` 结束本次临时服务，业务数据与账户配置保留。

从本目录开始：

```bash
bash './【AlibabaCloudLinux】部署.sh' --check
bash './【AlibabaCloudLinux】部署.sh' --plan
bash './【AlibabaCloudLinux】部署.sh'
```

按流程确认后，用 fzf 选择本机、局域网、临时公网或服务器部署；取消/空选/错误不启动业务。静态锁仅准备引导工具，模式确认后每次检查官方最新稳定Go／fzf，本地模式另查cloudflared；达到版本且健康才复用，新资产核验SHA256及执行健康后放项目外版本缓存，不覆盖全局环境。持久部署使用[独立业务库](../../README.md#postgres19-cutover)。选择临时公网并确认后，先核验本次后端健康，再建立 Cloudflare Quick 随机 HTTPS 入口；无需账号或域名。服务器模式只运行后端，不建隧道。

**测试登录页**　选择「仅本机／模拟器」或同网调试后，从部署电脑的菜单或 `127.0.0.1` 链接打开登录面板。用户端 `/client/` 预填付款人，管理端 `/admin/` 预填协调人员。刷新可重新预填，点击「登录」后才提交。同网手机扫码后需手动填写。单项目局域网调试为 `customer` 和 `admin` 分别生成不同的临时密码。交互终端在各端分组内将角色、账户、密码分三行显示，临时密码不写入配置或部署日志。单项目临时公网演示只预填本轮公开的演示账号和密码。服务器部署关闭预填。

同网调试时，手机使用同端口的局域网地址或二维码。首次访问本地 HTTPS 前，请在相应设备上核对并信任终端所示的公开 CA。[证书信任步骤](../../README.md#debug-https)

自动穿透使用 `--protocol http2` 并校验 HTTPS 源站。公网校验通过后，浏览器和二维码只使用临时域名。每轮默认倒计时 60 秒，超时后复检原隧道一次。仍未通过时，在 `fzf` 选择「继续等待」「重新 Tunnel 穿透」或「退回本机部署」。连接器已退出时不提供「继续等待」。只有选中回退项并按回车才切换入口。恢复菜单中按 Esc、← 或 Ctrl+C 会停止本轮部署。菜单不可用、选择异常或无法交互时也停止，不发布本地入口。

停止时保留数据，不按进程名或端口停止其它服务。Quick 无 SLA，大陆网络需实测，地址会变，最多支持 200 个在途请求且不支持 SSE。FreeBSD/ARM64和Alpine的原生工具/ABI限制按平台说明核对，不下载错架构。

双项目端口为学术8080、维修8098，各用独立HTTPS整站同源入口；保留公网Host，不重写localhost。必须用手机移动网络验health、真实登录/写入刷新重读/私有文件权限，演示页面不代表服务连通。详细cpolar备选、固定地址、日志、停止与备份见[本平台说明](../README.md#local-tunnel)。

## 反部署与恢复

- [双击反部署（快捷入口）.desktop](../双击反部署（快捷入口）.desktop)调用独立的 [【AlibabaCloudLinux】反部署.sh](../【AlibabaCloudLinux】反部署.sh/【AlibabaCloudLinux】反部署.sh)，不复用部署快捷入口。无图形桌面时使用 `bash '../【AlibabaCloudLinux】反部署.sh/【AlibabaCloudLinux】反部署.sh'`。
- 部署前回车跳过数据库归零，输入任意内容后回车进入[归零流程](../../README.md#database-reset)。反部署时空行进入归零，非空行跳过；完成或跳过后按原点恢复资源。
- 回车后终端会确认归零选择，部署预检和资源封存会显示阶段、已用时间及已核对项数。预检通过后提示准备打开所选的归零菜单。旧程序离线编译期间继续显示耗时。支持着色的终端用绿色打印通过的阶段，日志保留纯文本。[部署预检与恢复协议](../../README.md#lifecycle-protocol)
- 部署成功后，有桌面的交互终端可用 `fzf` 打开前端用户页、后端管理页或两者。局域网调试可先打开本轮公开 CA 并手动信任。[打开页面与证书信任](../../README.md#debug-https)
- 部署前保存 `.runtime` / `.tools` 原点，部署后按文件摘要记录实际变更。反部署仅回收身份匹配的本次进程，并恢复清单内仍未被后续修改的资源。共享、未知、旧部署缺少记录、系统包安装分支及非空数据库连接串都会保留并报告未完成，不能称为已完全恢复。
- [脚本详细说明](../【AlibabaCloudLinux】反部署.sh/README.md)与[原点与恢复协议](../../README.md#lifecycle-protocol)说明操作锁、重试和私密恢复包；反部署完成保留原点审计，下一次全新部署前先私密归档 `.deployment-state`。隔离检查与本系统原生、实库恢复分别验收。

反部署确认后的纯文本审计位于后端 `.deployment-state/posix/operations.log`；资源差异见 `current.tsv` / `restored.tsv`，数据恢复位置见 `data-pending` / `data-destination`。未完成项会返回非零并保留现场。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。


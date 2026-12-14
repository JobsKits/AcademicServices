# Windows 部署入口

## <span id="deployment-flow">部署转发流程</span>

[运行脚本](./【Windows】部署.cmd) · [PowerShell 部署流程](../【Windows】部署.ps1/README.md#deployment-flow)

```mermaid
flowchart TD
    start["【Windows】部署.cmd"] --> find["从 CMD 所在目录定位相邻的【Windows】部署.ps1 包"]
    find --> forward["向包内同名 PowerShell 脚本转发全部参数"]
    forward --> run{"启动与执行的退出码"}
    run -->|非零，包括启动失败| pause["暂停，保留终端信息供核对"]
    pause --> finish["返回原退出码"]
    run -->|零| finish
```

## 运行说明

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../../README.md#lifecycle-protocol)。

本包 CMD 是部署启动器，调用同级 [PowerShell 部署实现](../【Windows】部署.ps1/【Windows】部署.ps1)；完整部署需同时保留这两个脚本包。

保持根目录的 `代码/` 与 `部署/` 并保留原相对层级 与两个同级脚本包；CMD调用原生Windows PowerShell，未安装Node/Python/Homebrew。正常部署预算为64位2核、4 GiB可用内存、20 GiB空闲SSD；图形整机至少8 GiB，数据增长另计。

在上一层平台目录可直接双击 [【Windows】双击部署（快捷入口）.cmd](../【Windows】双击部署（快捷入口）.cmd)；快捷入口与本包 CMD 均调用同级 PowerShell 包内的唯一部署实现，复用自述与确认。

**扫码访问：** 地址生成后仍逐行显示完整 URL，并分别生成用户端、管理端的本地二维码。支持颜色且足够宽的终端直接显示黑白码；窄终端、非 TTY、`NO_COLOR` 或 Windows 纯文本环境，打开日志列出的 `.runtime/access-qr.*/index.html`（Windows 为 `access-qr-编号`）扫码，可保存 SVG/PNG。二维码不经过在线服务；隧道地址变化会重新生成，退出时页面标记失效。服务器可通过环境变量或 `.runtime/config.env` 的 `PUBLIC_BASE_URL=https://实际域名` 指定不含账户、查询参数或片段的基地址；脚本验证公网证书及健康响应后才显示网址和二维码。未配置时以项目 CA 在原回环端口提供本机 HTTPS，仅部署主机可访问。二维码辅助失败只告警，原 URL 与健康服务保留，产物仍由反部署清单管理。详见[二维码输出、固定依赖与使用边界](../../公共组件/地址二维码/README.md)。

## 本地部署＋内网穿透

**关闭此运行终端，服务将结束**。本地临时模式在确认公开前及地址生成后的运行日志中单独显示此提示；支持颜色的终端使用红色加粗，非终端、`TERM=dumb` 或 `NO_COLOR` 时显示纯文本，日志不含颜色控制码。当前窗口管理本次后端与隧道，关闭终端或按 `Ctrl+C` 结束本次临时服务，业务数据与账户配置保留。

从本包目录开始，双击同名CMD，或在PowerShell运行：

```powershell
.\【Windows】部署.cmd
```

阅读自述回车后，默认选择 JobsIMKits 和接入模式。传入 `-Standalone` 可单独部署本地或服务器环境；取消/空/非法结果不启动业务。健康现有工具复用；缺少时按锁清单下载原生资产并校验SHA256，不改全局PATH/执行策略/防火墙/自启。首次两个密码不同且至少12位，持久部署使用[独立业务库](../../README.md#postgres19-cutover)。

本地部署的回环和选定私有 IP 使用 HTTPS，自动公网穿透严格校验 HTTPS 源站。首次打开浏览器前核对并信任终端所示的公开 CA。[证书信任步骤](../../README.md#debug-https)

本地模式确认公网后先检查本次后端健康，再建免费Cloudflare Quick随机HTTPS，无需账号/域名。服务器模式不建隧道。Windows ARM64当前无锁定cloudflared原生成品，不能当x64下载安装；先核健康原生工具或按平台文档使用cpolar备选。Ctrl+C只回收本次Process对象，保留数据。

Quick无SLA、地址会变、200在途、无SSE，大陆需实测。端口学术8080、维修8098，每项目独立HTTPS整站同源，保留公网Host。以移动网络验health、真实登录写入重读和私有文件权限；页面演示不算通过。详细cpolar/固定域名、日志和备份见[Windows说明](../README.md#local-tunnel)。

# 学术服务平台

![Jobs出品，必属精品](https://picsum.photos/1500/400)

[toc]

---

## 🔥 <span id="前言">前言</span>

<span id="entry"></span>

学术服务平台是面向买方、教师协调人员和站方运营的自营虚拟商品商城，提供毕业论文、普刊和编译三类课程与服务。

- 买方可选购课程、预约试听，确认继续学习后付款和排课。协调人员分配老师、核对付款和跟进履约。
- 课程在同一订单内分别核对试听费和正式课费。付款方扫码后通过 JobsIM 提交付款凭证，协调人员核实到账，平台保存业务确认。
- 后台维护商品、价格、图片、库存展示、订单和轮播。买方可查看订单、管理账号和头像，验证过的邮箱可用于登录和找回密码。
- 买方和运营可使用网页及相应原生客户端。调试可使用回环、同一局域网或经过验证的临时 HTTPS 入口。

## 一、<span id="frontend-architecture">前端架构</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

<span id="layout"></span>

```mermaid
flowchart LR
    web["响应式买方 Web /client/"] --> api["同源 HTTPS 业务 API"]
    desktop["MacOS SwiftUI · Windows Forms"] --> api
    flutter["iOS 和 Android Flutter 买方端"] --> api
    harmony["鸿蒙 ArkTS / ArkWeb 宿主"] --> embedded["/client/ 买方界面"]
    embedded --> api
    mini["微信原生小程序"] --> api
    admin["Flutter 管理后台 /admin/"] --> api
    web --> chat["JobsIMKits 订单单聊"]
    flutter --> chat
    chat --> im["独立 JobsIM HTTPS 服务"]
```

[可缩放工程图](./代码/工程总览/工程总览阅读版.html#section-4) · [支付与 JobsIM 协作](./部署/README.md#manual-payment-deployment)

## 二、<span id="backend-architecture">后端架构</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

```mermaid
flowchart LR
    client["买方端与管理员"] --> https["Go HTTPS 路由 · 登录和授权"]
    https --> service["商品、订单、支付、通知及轮播"]
    service --> store["pgx 聚合事务 · JSONB 行锁"]
    store --> pg["外部 PostgreSQL 19.x"]
    legacy["旧 state.json"] -.首次切换核对.-> store
    https --> smtp["SMTP 邮件验证码"]
    https --> bridge["JobsIM 宿主接入"]
    bridge --> im["独立 JobsIM HTTPS"]
```

本项目业务数据库使用独立 [**PostgreSQL**](https://www.postgresql.org/) 19.x。服务读取实际服务器版本，首次切换在同一事务内导入旧文件快照并登记目标。再次部署会校验并备份对已登记的私有运行配置所做的内容修改。联合调试与公网 Demo 自动核验本机已登记的学术库并使用本轮独立模式，也可提前配置学术专用调试库。JobsIM 使用独立实例。 [数据库切换说明](./部署/README.md#postgres19-cutover)

<span id="databases">[数据库与版本](./代码/项目代码/前端/PC端/Web/databases.html)</span> 可从买方商城页脚免登录查看。各端通过接口读写商城数据，本地存储用于偏好或待核对的操作。详见[各端版本依据](./需求/数据库设计/数据库设计.md#client-storage)。

## 三、<span id="deployment-flows">各操作系统部署流程</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

<span id="run"></span>

[可缩放部署流程图](./部署/部署流程阅读版.html) · [八个系统的部署与反部署脚本及流程图](./部署/README.md#deployment-shortcuts) · [数据库切换与恢复](./部署/README.md#postgres19-cutover)

MacOS／Windows 联合调试只需选择一次 JobsIMKits 目录。学术部署从匹配的完整 JobsIM 工程启动本轮回环 HTTPS 服务并核验就绪回执。学术端默认走局域网，也可在确认后加临时公网 HTTPS。电脑浏览器使用单列的回环 HTTPS 链接，手机使用局域网地址与二维码。穿透默认倒计时 60 秒，自动复检后仍未通过，可继续等待、重新穿透或退回本地。 [联合调试与设备访问](./部署/README.md#deployment-shortcuts)

MacOS 分别列出用户端与管理端链接。公网验证通过后使用临时 HTTPS 网址与二维码。终端的本地二维码页链接保留中文目录名。在运行菜单可打开页面，按 Esc 或左键回到结果，再按回车重开菜单。联合调试可从菜单打开预填本轮账号的管理端，操作者仍在页面提交登录。 [部署运行菜单](./部署/README.md#deployment-browser-access)

<details>
<summary>MacOS</summary>

```mermaid
flowchart TD
    entry["双击 .command 或运行包内脚本"] --> confirm{"阅读自述并确认"}
    confirm -->|取消| stop["结束本轮"]
    confirm -->|回车| mode{"选择部署入口"}
    mode -->|默认| joint{"校验 JobsIMKits · 选择联合调试或线上"}
    mode -->|--standalone| solo["选择单项目访问方式和归零意向"]
    joint -->|联合调试| debug["确认局域网或临时公网 · 定位匹配的 JobsIM 工程"]
    debug -->|来源不可用| stop
    joint -->|线上| prepare["预检、登记原点和准备工具"]
    debug --> prepare
    solo --> prepare
    prepare --> build["构建后端"]
    build --> connect{"联合调试自动接入本轮 JobsIM"}
    connect -->|已接入或非联合调试| healthy{"启动学术服务<br/>验证 PostgreSQL 19 存储和 HTTPS"}
    connect -->|失败| stop
    healthy -->|本机、同网或服务器| open["显示通过验证的访问地址"]
    healthy -->|临时公网| check{"60 秒内或到时复检通过？"}
    check -->|是| open
    check -->|否| recovery{"选择恢复方式"}
    recovery -->|续等或重新穿透| check
    recovery -->|退回本地| open
    healthy -->|失败| stop
```

[平台部署说明](./部署/MacOS/README.md#deployment-flow)

</details>

<details>
<summary>Windows</summary>

```mermaid
flowchart TD
    entry["双击快捷入口或运行 PowerShell"] --> confirm{"阅读自述并确认"}
    confirm -->|取消| stop["结束本轮"]
    confirm -->|回车| mode{"选择部署入口"}
    mode -->|默认| joint{"校验 JobsIMKits · 选择调试或线上"}
    mode -->|-Standalone| solo["选择归零意向和单项目访问方式"]
    joint -->|联合调试| debug["确认局域网或临时公网 · 定位匹配的 JobsIM 工程"]
    debug -->|来源不可用| stop
    joint -->|线上| prepare["准备配置、工具和本轮数据范围"]
    debug --> prepare
    solo --> prepare
    prepare --> build["构建后端"]
    build --> connect{"联合调试自动接入本轮 JobsIM"}
    connect -->|已接入或非联合调试| healthy{"启动学术服务<br/>验证 PostgreSQL 19 存储和 HTTPS"}
    connect -->|失败| stop
    healthy -->|本机、同网或服务器| open["显示已验证的入口 · 关窗回收本轮进程"]
    healthy -->|临时公网| check{"60 秒内或到时复检通过？"}
    check -->|是| open
    check -->|否| recovery{"选择恢复方式"}
    recovery -->|续等或重新穿透| check
    recovery -->|退回本地| open
    healthy -->|失败| stop
```

[平台部署说明](./部署/Windows/README.md#deployment-flow)

</details>

<details>
<summary>Ubuntu</summary>

```mermaid
flowchart TD
    entry["启动 Ubuntu 快捷入口或系统 Bash 脚本"] --> accept{"确认并核对系统与源码"}
    accept -->|取消| stop["结束本轮"]
    accept -->|回车| plan["选择归零意向 · 预检并登记原点"]
    plan --> mode["选择本地或服务器模式"]
    mode --> db["准备工具并构建后端 · 核验 PostgreSQL 19"]
    db --> health{"验证本轮 HTTPS 源站"}
    health -->|失败| stop
    health -->|本机或同网| local["显示本机链接，同网另附手机二维码"]
    health -->|临时公网| quick{"60 秒内或到时复检通过？"}
    quick -->|是| public["显示公网入口"]
    quick -->|否| recovery{"选择恢复方式"}
    recovery -->|继续等待或重建| quick
    recovery -->|退回本机| local
    health -->|服务器| server["验证本机源站或公网反向代理"]
```

[平台部署说明](./部署/Ubuntu/README.md#deployment-flow)

</details>

<details>
<summary>Debian</summary>

```mermaid
flowchart TD
    entry["启动 Debian 快捷入口或系统 Bash 脚本"] --> accept{"确认并核对系统与源码"}
    accept -->|取消| stop["结束本轮"]
    accept -->|回车| plan["选择归零意向 · 预检并登记原点"]
    plan --> mode["选择本地或服务器模式"]
    mode --> db["准备工具并构建后端 · 核验 PostgreSQL 19"]
    db --> health{"验证本轮 HTTPS 源站"}
    health -->|失败| stop
    health -->|本机或同网| local["显示本机链接，同网另附手机二维码"]
    health -->|临时公网| quick{"60 秒内或到时复检通过？"}
    quick -->|是| public["显示公网入口"]
    quick -->|否| recovery{"选择恢复方式"}
    recovery -->|继续等待或重建| quick
    recovery -->|退回本机| local
    health -->|服务器| server["验证本机源站或公网反向代理"]
```

[平台部署说明](./部署/Debian/README.md#deployment-flow)

</details>

<details>
<summary>RockyLinux</summary>

```mermaid
flowchart TD
    entry["启动 RockyLinux 快捷入口或系统 Bash 脚本"] --> accept{"确认并核对系统与源码"}
    accept -->|取消| stop["结束本轮"]
    accept -->|回车| plan["选择归零意向 · 预检并登记原点"]
    plan --> mode["选择本地或服务器模式"]
    mode --> db["准备工具并构建后端 · 核验 PostgreSQL 19"]
    db --> health{"验证本轮 HTTPS 源站"}
    health -->|失败| stop
    health -->|本机或同网| local["显示本机链接，同网另附手机二维码"]
    health -->|临时公网| quick{"60 秒内或到时复检通过？"}
    quick -->|是| public["显示公网入口"]
    quick -->|否| recovery{"选择恢复方式"}
    recovery -->|继续等待或重建| quick
    recovery -->|退回本机| local
    health -->|服务器| server["验证本机源站或公网反向代理"]
```

[平台部署说明](./部署/RockyLinux/README.md#deployment-flow)

</details>

<details>
<summary>AlibabaCloudLinux</summary>

```mermaid
flowchart TD
    entry["启动 AlibabaCloudLinux 快捷入口或系统 Bash 脚本"] --> accept{"确认并核对系统与源码"}
    accept -->|取消| stop["结束本轮"]
    accept -->|回车| plan["选择归零意向 · 预检并登记原点"]
    plan --> mode["选择本地或服务器模式"]
    mode --> db["准备工具并构建后端 · 核验 PostgreSQL 19"]
    db --> health{"验证本轮 HTTPS 源站"}
    health -->|失败| stop
    health -->|本机或同网| local["显示本机链接，同网另附手机二维码"]
    health -->|临时公网| quick{"60 秒内或到时复检通过？"}
    quick -->|是| public["显示公网入口"]
    quick -->|否| recovery{"选择恢复方式"}
    recovery -->|继续等待或重建| quick
    recovery -->|退回本机| local
    health -->|服务器| server["验证本机源站或公网反向代理"]
```

[平台部署说明](./部署/AlibabaCloudLinux/README.md#deployment-flow)

</details>

<details>
<summary>Alpine</summary>

```mermaid
flowchart TD
    entry["启动 Alpine 快捷入口或系统 sh 脚本"] --> accept{"确认并核对系统与源码"}
    accept -->|取消| stop["结束本轮"]
    accept -->|回车| plan["选择归零意向 · 预检并登记原点"]
    plan --> mode["选择本地或服务器模式"]
    mode --> db["准备工具并构建后端 · 核验 PostgreSQL 19"]
    db --> health{"验证本轮 HTTPS 源站"}
    health -->|失败| stop
    health -->|本机或同网| local["显示本机链接，同网另附手机二维码"]
    health -->|临时公网| quick{"60 秒内或到时复检通过？"}
    quick -->|是| public["显示公网入口"]
    quick -->|否| recovery{"选择恢复方式"}
    recovery -->|继续等待或重建| quick
    recovery -->|退回本机| local
    health -->|服务器| server["验证本机源站或公网反向代理"]
```

[平台部署说明](./部署/Alpine/README.md#deployment-flow)

</details>

<details>
<summary>FreeBSD</summary>

```mermaid
flowchart TD
    entry["启动 FreeBSD 快捷入口或系统 sh 脚本"] --> accept{"确认并核对系统与源码"}
    accept -->|取消| stop["结束本轮"]
    accept -->|回车| plan["选择归零意向 · 预检并登记原点"]
    plan --> mode["选择本地或服务器模式"]
    mode --> db["准备工具并构建后端 · 核验 PostgreSQL 19"]
    db --> health{"验证本轮 HTTPS 源站"}
    health -->|失败| stop
    health -->|本机或同网| local["显示本机链接，同网另附手机二维码"]
    health -->|临时公网| quick{"60 秒内或到时复检通过？"}
    quick -->|是| public["显示公网入口"]
    quick -->|否| recovery{"选择恢复方式"}
    recovery -->|继续等待或重建| quick
    recovery -->|退回本机| local
    health -->|服务器| server["验证本机源站或公网反向代理"]
```

[平台部署说明](./部署/FreeBSD/README.md#deployment-flow)

</details>

## 四、<span id="versions">工具与依赖版本</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

<span id="baseline"></span>

| 组件 | 版本依据 | 职责 |
| --- | --- | --- |
| [**PostgreSQL**](https://www.postgresql.org/) | 19.x · 隔离验证使用 19.0 | 业务聚合事务和独立调试模式 |
| [**Go**](https://go.dev/) · [**pgx**](https://github.com/jackc/pgx) | `go.mod` 要求 Go 1.27.3 · pgx 5.11.0 | HTTPS API 和 PostgreSQL 驱动 |
| [**Flutter**](https://flutter.dev/) · [**Dart**](https://dart.dev/) | 工程基线 Flutter 3.47.8 · Dart ≥3.13.7 且 <4.0.0 | 移动买方与管理后台 |
| Flutter 直接依赖 | http 1.6.0 · shared_preferences 2.5.6 · file_picker 13.3.0 · url_launcher 6.3.3 | 网络、偏好、文件与外部导航 |
| [**SwiftUI**](https://developer.apple.com/documentation/swiftui) · [**Windows Forms**](https://learn.microsoft.com/dotnet/desktop/winforms/) | MacOS 13+ · `net11.0-windows` | 原生桌面 |
| [**HarmonyOS**](https://developer.huawei.com/consumer/cn/) | 编译 7.0.0（26） · 兼容 6.1.0（23） | ArkTS 与 ArkWeb 宿主 |
| [**fzf**](https://github.com/junegunn/fzf) · [**cloudflared**](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/) | 引导锁为 0.74.5 和 2026.10.7 | 模式选择与临时 HTTPS 隧道 |

部署会核验 Go、fzf 和启用的隧道工具的稳定版本。引导锁用于恢复固定下载资产。 [工具锁清单](./部署/deploy-tools.lock.tsv)

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

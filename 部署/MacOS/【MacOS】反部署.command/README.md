# MacOS 反部署入口

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、运行方式](#usage)
  - [反部署流程](#undeployment-flow)
- [二、数据与环境恢复](#scope)
- [三、验证与排查](#validation)
- [项目外专属依赖缓存](#jobs-toc-heading-6)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../../README.md#lifecycle-protocol)。

本脚本与[部署脚本](../【MacOS】部署.command/README.md)配对。平台目录的[反部署快捷入口](../【MacOS】双击反部署（快捷入口）.command)只调用本脚本；快照、备份和恢复函数均内嵌于本脚本，执行[原点与恢复协议](../../README.md#lifecycle-protocol)。复制时保持根目录 `代码/` 与 `部署/` 的相对层级。

## 一、<span id="usage">运行方式</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

在本说明所在目录运行；也可从任意工作目录通过实际脚本路径调用：

```zsh
zsh './【MacOS】反部署.command' --check
zsh './【MacOS】反部署.command' --plan
zsh './【MacOS】反部署.command'
```

### <span id="undeployment-flow">反部署流程</span>

[运行脚本](./【MacOS】反部署.command) · [配对部署流程](../【MacOS】部署.command/README.md#deployment-flow)

```mermaid
flowchart TD
    start["【MacOS】反部署.command"] --> args{"运行方式"}
    args -->|--check 或 --plan| preview["只读核对部署记录后退出"]
    args -->|交互反部署| intro{"阅读自述后回车？"}
    intro -->|取消| cancel["不停止服务，不执行反部署"]
    intro -->|继续| origin{"核对 MacOS 部署原点与进度"}
    origin -->|无有效原点或旧数据事务未完成| hold["保留现场与恢复记录，核对后重试"]
    origin -->|已经完成| skip["直接结束，不重复回收"]
    origin -->|数据步骤已完成| choice
    origin -->|首次处理| policy{"是否申请归零？"}
    policy -->|回车，申请归零| choice
    policy -->|输入内容后回车，保留数据| choice
    choice{"核对影响范围，确认反部署？"}
    choice -->|默认取消| cancel
    choice -->|确认| verify{"最后复核"}
    verify -->|左键返回| choice
    verify -->|其它输入| cancel
    verify -->|直接回车| lock["核验并停止已登记进程，取得操作锁"]
    lock -->|无法核验或占用| hold
    lock -->|通过| data{"尚需归零？"}
    data -->|是| reset["校验配置，按菜单核对备份与归零"]
    reset -->|取消或失败| hold
    reset -->|成功| restore
    data -->|保留数据或沿用已完成步骤| restore
    restore["按清单恢复程序、配置和专属缓存"] --> check{"复核结果"}
    check -->|冲突或失败| hold
    check -->|通过| done["登记完成，保留原点及审计记录"]
```

- `--check`／`--plan`只读，不停止服务、不下载工具、不写清单。缺少完整原点时返回未完成并保留现场。
- 阅读自述并回车后，直接回车进入[共用数据库归零](../../README.md#database-reset)，输入任意内容后回车跳过并保留数据。反部署危险确认默认取消，选中执行后还须按回车复核。归零完成或跳过后按原点恢复资源。
- 依赖系统 zsh、文件复制与SHA256工具，以及健康的 fzf；优先使用现有 PATH、`FZF_BIN` 或已登记的工程内工具，不自动联网安装。最低系统与机器配置沿用[MacOS部署说明](../README.md#minimum-machine)，备份另需至少一份完整数据、配置及清理暂存的空间。

## 二、<span id="scope">数据与环境恢复</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

部署在写入前将 `.runtime/`、`.tools/` 的原状态、必要原件与后态登记在后端代码目录的 `.deployment-state/`。各平台共用归属门禁。反部署只恢复原件仍可信且目标未后改的资源，已归档的手工配置修改保留在 `.runtime/config.env` 并列为未完全恢复。原有、共享、归属不明和冲突内容保留并报告。旧部署缺少记录时停止。 [配置与恢复协议](../../README.md#lifecycle-protocol)

所选的业务快照、存档与恢复方式见[数据库归零与恢复](../../README.md#database-reset)。归零或跳过结果已登记时，后续重试继续恢复资源。

只停止记录中 PID、启动时间与命令身份均匹配的部署进程；被复用的 PID、未知服务锁和仍活跃的数据锁会阻止清理。手工启动的服务、独立隧道及手工注册的常驻项仍由其管理入口处理。处理失败后保留原点、备份与检查点，按提示核对后重试；若仍有保留项，结果为部分完成。

当前部署连接由独立入口运行的 JobsIM。反部署只处理学术服务登记的资源。对历史会话内归属明确的 JobsIM 进程，仍可按原登记完成回收。

## 三、<span id="validation">验证与排查</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

隔离验证入口见[反部署测试](../../../测试/部署/【测试】反部署.py/README.md)。语法及临时夹具通过不能替代原生双击、真实长期服务、外部数据库和实际业务恢复验收；本任务不对用户真实部署执行反部署测试。异常时保留 `.deployment-state/` 和已显示的恢复包位置，不删除清单、锁或业务快照来绕过保护。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。


## <span id="jobs-toc-heading-6" data-jobs-toc="v2">项目外专属依赖缓存</span><!-- jobs-toc:heading-end -->

新增的 Bootstrap 与最新稳定工具使用机器缓存下按本项目路径区分的版本目录，源工程中原有 `.tools` 只读复用。部署在原点中登记缓存位置、部署前内容与原件，并封存后态；反部署停止本次服务后，复核归属、占用及摘要，再按独立缓存收据恢复原件、撤回本项目新增且未改变的对象。原有、真正共用、后续修改、归属不明或仍被使用的资源保留并报告未完成，不能整片删除机器缓存。 若 PATH 和旧工程缓存没有选择器，入口只读核对独立收据中的已封存摘要后复用外置 fzf，不为反部署联网下载。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

# AlibabaCloudLinux 反部署入口

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../../README.md#lifecycle-protocol)。

直接运行本目录内的 [【AlibabaCloudLinux】反部署.sh](./【AlibabaCloudLinux】反部署.sh)，或在上一层打开 [双击反部署（快捷入口）.desktop](../双击反部署（快捷入口）.desktop)。完整复制根目录的 `代码/`、`部署/`，保持层级；快捷入口只转交本包唯一实现，图形启动依赖本系统桌面与终端。

```shell
bash './【AlibabaCloudLinux】反部署.sh' --check
bash './【AlibabaCloudLinux】反部署.sh' --plan
bash './【AlibabaCloudLinux】反部署.sh'
```

## <span id="undeployment-flow">反部署流程</span>

[运行脚本](./【AlibabaCloudLinux】反部署.sh) · [配对部署流程](../【AlibabaCloudLinux】部署.sh/README.md#deployment-flow)

```mermaid
flowchart TD
    start["【AlibabaCloudLinux】反部署.sh"] --> args{"运行方式"}
    args -->|--check 或 --plan| preview["只读核对部署记录后退出"]
    args -->|交互反部署| intro{"阅读自述后回车？"}
    intro -->|取消| cancel["不停止服务，不执行反部署"]
    intro -->|继续| origin{"核对 AlibabaCloudLinux 部署原点与进度"}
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
    verify -->|空格后回车| lock["核验并停止已登记进程，取得操作锁"]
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

## 恢复与注意事项

- 阅读自述并回车后，直接回车进入[共用数据库归零](../../README.md#database-reset)，输入任意内容后回车跳过并保留数据。反部署危险确认默认取消，选中执行后还须按空格后回车复核。归零完成或跳过后按原点恢复资源。
- 经确认后只停止部署清单记录且身份仍匹配的本次包装、后端和隧道。选择归零时，在共享入口内用 fzf 选择策略和备份位置，无备份须输入原样大写 `YES`。
- 按部署前后清单恢复旧程序/配置、删除仍与清单一致的新工具与缓存。原有、共享、未知、后续修改及无记录旧部署全部保留，存在差异返回失败；系统包安装分支保留并报告未完全恢复，不整片删除环境。
- PostgreSQL 由共享入口按当前配置的专用业务库处理。跳过、取消或校验失败均保留业务数据。
- 原点与操作审计在后端 `.deployment-state/`；中断重试使用既有快照和恢复包，不重新备份变化源再清零。完成后仍保留审计和owner；全新部署前先把该状态目录归档到项目外私密位置。
- `--check` / `--plan` 仅校验入口、系统和完整归属记录，不停止或删除。缺记录失败不表示旧数据被删除。语法/隔离用例与 AlibabaCloudLinux 原生桌面、真实部署和数据库恢复分别验收。

完整原点协议、备份阶段及限制见[原点与恢复协议](../../README.md#lifecycle-protocol)，日志和运行条件见[本系统说明](../README.md)。恢复包及原点含私密配置，勿提交或公开。

反部署确认后的纯文本审计位于后端 `.deployment-state/posix/operations.log`；资源差异见 `current.tsv` / `restored.tsv`，当前数据步骤见 `data-completed`，旧事务的恢复位置见 `data-pending` / `data-destination`。未完成项会返回非零并保留现场。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。

## 项目外专属依赖缓存

新增的 Bootstrap 与最新稳定工具使用机器缓存下按本项目路径区分的版本目录，源工程中原有 `.tools` 只读复用。部署在原点中登记缓存位置、部署前内容与原件，并封存后态；反部署停止本次服务后，复核归属、占用及摘要，再按独立缓存收据恢复原件、撤回本项目新增且未改变的对象。原有、真正共用、后续修改、归属不明或仍被使用的资源保留并报告未完成，不能整片删除机器缓存。 若 PATH 和旧工程缓存没有选择器，入口只读核对独立收据中的已封存摘要后复用外置 fzf，不为反部署联网下载。

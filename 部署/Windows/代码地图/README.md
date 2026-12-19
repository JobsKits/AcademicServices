# Windows 部署代码地图入口

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、阅读入口](#entry)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

定位范围限定在本实施单元，共享包及其它系统仅以相对链接引用。

## 一、<span id="entry">阅读入口</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

- [主地图原稿](代码地图.md)
- [离线阅读版](代码地图阅读版.html)
- [本单元说明](../README.md)
- [各单元地图导航](../../../代码/工程总览/README.md)

部署与反部署的生命周期核心分别内嵌在本平台两份脚本中，覆盖原点、操作锁、进程身份、数据备份和资源恢复；两份脚本可分别执行，无须加载外部生命周期函数库。确认顺序、状态协议、数据策略及恢复边界见[原点与恢复协议](../../README.md#lifecycle-protocol)。

联合调试默认局域网，可另行确认公开临时 HTTPS。`Select-JointDeploymentMode` 依次选择访问方式、确认同网地址、按需确认公开，再调用 `Resolve-JointJobsIMLauncher` 定位匹配的 JobsIM 工程或核验显式回执。`Connect-JointJobsIM` 在启动学术服务前自动接入独立 JobsIM，`Start-JointJobsIMDebug` 负责启动本轮调试实例并等待回执。超时复检仍失败时，按菜单继续等待、重建隧道或退回联合调试的局域网入口。连接器缺失或退出时只可重建或明确退回。取消、无法交互或菜单出错时回收本轮服务。单项目入口仍支持回环 HTTPS，服务器部署使用部署方的正式 TLS 方案。 [调试与线上模式](../README.md#jobsim-deployment-modes) · [访问与证书](../../README.md#debug-https)

独立归零快捷入口经 `database-reset.ps1` 转交部署脚本的 `-DatabaseReset`。`Invoke-IndependentDatabaseReset` 等待回车确认，`Invoke-ConfirmedDatabaseReset` 核对并停止受管会话，持有操作锁调用归零菜单。 [数据库数据归零](../../README.md#database-reset)

同网调试的本机浏览器和手机分别使用同端口的回环地址和局域网地址。穿透成功后只公布已校验的公网地址。按端列出链接、扫码页和适用的调试信息。联合穿透时可在菜单明确选择本机用户页或管理页预填，隧道保持运行。[测试登录页](../README.md#admin-prefill) · [入口与模块职责](./代码地图.md#modules)

部署地址二维码共用[独立二维码工具](../../公共组件/地址二维码/README.md)，各平台只负责调用；源码、锁定依赖和离线输出说明以该单元为唯一归属。

部署还调用[官方依赖版本解析与只读模块报告](../../公共组件/依赖版本/README.md)；平台原生函数负责下载、摘要／版本／健康核验、项目外版本缓存及独立缓存收据，元数据组件不接管生命周期。业务模块先检查、独立回归后更新；流程与失败边界见[本平台说明](../README.md#latest-dependencies)。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

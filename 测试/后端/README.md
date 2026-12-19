# 学术服务平台｜后端测试

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、职责与执行](#entry)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

对应 `代码/项目代码/后端/后端代码/`，覆盖状态机、存储、鉴权、HTTP 网关和真实接口联调。

## 一、<span id="entry">职责与执行</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 位置 | 作用与执行组 |
| --- | --- |
| `deployment_admin_prefill_test.go` | 两端回环 HTTPS 直达、刷新、多标签、角色隔离、来源校验、过期和重放、改名后登录及正式部署隔离，属 go 组 |
| `profile_avatar_test.go` | 本人头像历史、重选、去重、删除与默认图、容量限制、权限及持久化 |
| `shop_debug_assets_test.go` | 调试报告与资源仅调试可读，含别名和转义路径 |
| `banner_actions_test.go` | 轮播排序、版本冲突、权限、持久空列表与重试 |
| `jobsim_monitor_test.go` | 管理员监控专用鉴权、凭据隔离、状态过滤、过期与故障恢复 |
| `jobsim_inbox_test.go` | 客户和老师消息分组、图片、会话授权、回执重放与撤权 |
| `jobsim_teacher_accounts_test.go` | 隔离的 HTTPS 服务核对代注册、初始密码仅返回一次、改密前拒绝、改密后登录、断线重试、重启与密码不落盘 |
| `shop_mentoring_test.go` | 教师资料与越权拒绝、9.90 元试讲与普通收款分离、幂等和并发、跨周末截止、单次换师、独立收款与结算，使用隔离夹具 |
| `mentoring_jobsim_test.go` | 在 go 组显式提供环境变量 `ACADEMIC_JOBSIM_READY_FILE`，指向当前回环联合调试实例的 `host-chat-ready.json`。会创建临时师生账号，实发测试留言与截图，核验号码、双方语音授权、工单回传、消息分组和临时账号改密前拒绝登录。缺少实例自动跳过，凭据不得写入日志 |
| `auth_account_test.go` | 邮箱注册、两种账号登录、资料、头像、验证码用途／过期／错误次数／重放、找回密码撤销会话、SMTP缺失与正式门禁、Demo admin/1234、账户重启持久化；同属go组 |
| `engine_test.go`、`http_test.go` | 状态、资金、幂等、存储与 HTTP 单元／并发测试，`--group go`；临时 overlay 保留同包访问 |
| `shop_test.go` | 商品后台与版本、下架／缺货、商品快照、双渠道mock、买卖双方交付评价、幂等／并发／写失败回滚、文件重启和商城真实回环HTTP；同属go组 |
| `shop_manual_test.go` | 人工付款与核款角色、试听／正式款截图分开、备注可见性、跨订单及阶段拒绝、重启同请求恢复、回环接口与 Demo 隔离；同属 go 组 |
| `banner_order_edit_test.go` | 显式Demo账号配置及正式凭据保护、默认轮播入库可编辑／空库补种与既有配置保留、图片／URL／权限／版本／重启／静态兜底、买方需求编辑与商户接单并发锁定；同属go组 |
| `file_store_lock_darwin_test.go` | MacOS 文件锁：真实子进程互斥、强制退出后遗锁恢复与数据保留、活旧进程及不明锁拒绝、guard文件保留；同属 `--group go`，其它系统不执行 |
| `deployment_reset_test.go` | 数据库归零入口使用选择器夹具和临时文件存储覆盖默认桌面、拖入路径、返回、严格确认及重试、取消、备份失败与文件锁。PostgreSQL 测试覆盖客户端独占、业务表归零、其它表及备份恢复，以 `TEST_DATABASE_RESET_URL` 指向 127.0.0.1 上名为 `academic_reset_fixture` 的独立测试库 |
| `接口/test_http.py` | 启动临时 Go 服务，验证受信回环 HTTPS 业务、明文拒绝及重启读回，`--group http` |
| `证据/` | 历史后端记录及新的后端命令日志 |

从项目根运行：

```shell
python3 './测试/运行测试.py/运行测试.py' \
  --group go \
  --group http
```

需要已有 Go SDK 与模块缓存。PG 用例须显式提供独立空测试库，未提供时记录跳过。HTTPS 场景使用临时数据、动态回环端口与一次性 CA。

执行时显式把 `GOCACHE` 和 `GOMODCACHE` 指向项目外的测试／用户管理缓存，避免写入部署封存的后端 `.tools/` 缓存；只读复用Go可执行文件不表示允许改其受管缓存。主测试入口继承这两个环境变量。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

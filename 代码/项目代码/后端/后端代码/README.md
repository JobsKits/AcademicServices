# 学术服务后端

![Language Go](https://img.shields.io/badge/language-Go-0f766e) ![Type Backend](https://img.shields.io/badge/type-Backend-475569)

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、当前功能](#capability)
- [二、启动与配置](#run)
- [三、接口与动作](#api)
- [四、存储与备份](#storage)
- [五、验证方式](#verification)
- [六、源码与依赖](#architecture)
- [七、本地部署＋内网穿透](#local-tunnel)
- [八、本单元代码地图](#code-map)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

以 [**Go**](https://go.dev/) 实现的自营虚拟商品商城，为毕业论文、普刊、编译的课程／服务提供商品、交易订单、模拟支付、交付与评价 API。维护者 Jobs。当前适用于产品演示与功能联调；细分员工权限和真实支付仍需继续完成。零基础操作者先看上级工程使用说明，再运行同级代码层的 `../../../部署` 内对应系统入口。

## 一、<span id="capability">当前功能</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 模块 | 当前行为 |
| --- | --- |
| 商城商品 | 毕业论文／普刊／编译三分类、九个演示商品；课程／服务、详情分节、人民币价格、图片、上下架与手动缺货；管理员新增编辑 |
| 首页轮播 | 三张随包静态图作为数据库初始轮播，可直接后台编辑；后台维护图片上传／HTTPS URL、点击URL、排序与上下架 |
| 商城订单 | 商品与价格快照下单、待付款／待完成／待评价／已完成、未付款取消；数量固定1，无物流 |
| 买卖双方 | 站方接单／开始服务、提交交付说明；买方接单前可改购买需求，接单后锁定；买方确认完成、评分评价 |
| 支付 | 微信扫码、截图申报、客服核款。直付订单按商品快照收款，一对一分别确认 9.9 元试讲费与正式课报价。显式 Demo 使用模拟收银台 |
| 教师与订单 | 绑定注册账号与 JobsIM 号码、编辑教师资料、核款后发送联系方式。按订单设置试讲语音权限、处理换师、报价、售后回访与结算登记 |
| 一致性 | 商品及订单版本冲突409，业务／支付／评价／审计／幂等收据同一存储事务；提供写结果对账 |
| 安全 | 密码PBKDF2、随机会话、8小时失效、登录每IP每分钟10次、正文限制、明确跨域来源、客户订单隔离 |
| 页面托管 | /client/ 默认托管标准响应式买方Web源码，/admin/ 使用既有Flutter后台产物；显式静态目录优先，默认按可执行文件／源码根解析，保持整体迁移 |

保留 `admin` 与 `customer` 两个种子身份。客户注册必填用户名和两次一致的密码。注册及找回密码按 Unicode 字符计数，联合调试 `APP_ENV=debug` 至少 4 个字符，其余环境至少 8 个字符，上限均为 512 字节。新注册须用注册验证码绑定邮箱。后台「设置 → 注册与邮件」显示验证要求和发信状态。旧账户可继续用用户名登录，历史未验证联系邮箱不能用于找回密码。已验证邮箱可用于登录和找回密码，找回使用单独的验证码，成功后撤销原会话。开发模式额外提供 `customer2` 便于验证账号隔离；真实微信登录、员工细分权限、短信和推送尚未接通。商品及运行演示价格标为 `is_demo=true`，实际经营内容由后台编辑。

测试脚本仅为本轮服务设置 `ACADEMIC_DEPLOYMENT_ADMIN_PREFILL=1`，同时覆盖用户端与管理端。直连回环 HTTPS 时核对监听地址、对端和浏览器来源，刷新会重新签发有效期 1 分钟的同源单次票据。两端分别向 `/api/v1/deployment/customer-prefill` 和 `/api/v1/deployment/admin-prefill` 兑换，不能跨端使用。MacOS 联合穿透菜单签发的票据 5 分钟有效。预填启用时，测试账号改名后仍能使用部署时的保留账户名。登录须手动提交。只有已公开凭据的隔离 Demo 可从公网演示入口直接预填。线上与服务器部署不开启此功能。

本机部署加内网穿透明确为Demo，由部署模式注入 `DEMO_MODE=1`，服务端强制mock。Demo管理员固定为 `admin / 1234`，仅无预填的显式 Demo 沿用自动登录；正式后台必须管理员登录，网络失败不能降级获得正式权限。公开 `/api/v1/shop-config` 仅在此显式模式返回当前实际角色账号与密码，供登录tips和复制；服务器部署注入 `DEMO_MODE=0`，不返回凭据字段。开发／测试环境名本身不开放凭据，配置及健康响应禁止缓存；不把演示凭据写进数据库、文档或日志。

生产默认 `PAYMENT_MODE=manual`。独立 JobsIM 提供截图消息，Go 记录当前订单与付款阶段的申报、协调人员确认和双方备注。试听及正式课费共用课程订单，分别核验。同键原请求重试复用既有结果。显式 Demo 和默认开发配置使用 `mock`，记录带 `MOCK-` 参考号。`real` 预留给 2.0.0，尚未实现的 SDK 驱动返回 503。[独立服务接入](../../../../部署/README.md#manual-payment-deployment)

## 二、<span id="run">启动与配置</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

**后端最低机器配置：** 正常部署脚本包含源码编译，准备 64 位 2 核 / vCPU、4 GiB 可用内存、20 GiB 空闲 SSD；MacOS / Windows 图形机器整机至少 8 GiB 内存并满足可用余量。只运行匹配系统 / 架构的预编译程序、少量数据文件演示，可按 2 核 / 2 GiB 可用内存 / 10 GiB 空闲 SSD 预算；该预算不能用于正常脚本编译。以上为工程估算，未做下限硬件压测或生产容量验收。 系统版本、网络、数据库同机与扩容边界见[部署最低机器配置](../../../../部署/README.md#minimum-machine)。

需要 Go 1.27.3。以下命令从本目录手工启动回环 HTTPS，证书保存在本次临时目录。日常双击部署会准备本地环境并按实例复用调试 CA。

```shell
go mod download
debug_tls="$(mktemp -d)"
go run ./cmd/server -prepare-debug-tls "$debug_tls/certificates"
LOCAL_TLS_CERT="$debug_tls/certificates/server.pem" \
LOCAL_TLS_KEY="$debug_tls/certificates/server.key" \
go run ./cmd/server
```

按公开 `root-ca.cer` 配置浏览器信任后，访问 `https://127.0.0.1:8080`。管理员 `admin / demo-admin-change-me` 和客户 `customer / demo-customer` 是开发账号。查看健康状态访问 `/healthz`。文件及附件在 `DATA_DIR/state.json` 内。[本地证书与信任](../../../../部署/README.md#debug-https)

| 环境变量 | 默认值 | 用途 |
| --- | --- | --- |
| `APP_ENV` | `development` | 接受 `development`、`debug`、`production` 与隔离测试用的 `test` |
| `LISTEN_ADDR` | `127.0.0.1:8080` | API与页面共同监听；外部访问需配置合法地址与HTTPS反向代理 |
| `DATA_DIR` | `./data` | 本地旧快照和私有数据库切换凭据目录；相对启动工作目录 |
| `ADMIN_PASSWORD` | 开发样例值 | 生产必须明确设置，通常至少12字符；本地调试开关生效时至少4字符，均禁止默认值 |
| `DEMO_CUSTOMER_PASSWORD` | 开发样例值 | 固定customer身份密码；长度要求同管理员，禁止默认值且必须与管理员不同 |
| `LOCAL_DEBUG_PASSWORDS` | 未设置 | 精确设为 `1` 且生产监听数字IP回环地址时，密码最小长度为4字符；其它情况生产仍要求12字符 |
| `LOCAL_TLS_CERT`、`LOCAL_TLS_KEY` | 空 | 开发、调试与正式运行同时必填。证书须覆盖实际连接的地址 |
| `LAN_DEBUG_HTTPS` | `0` | 同 Wi-Fi 调试设为 `1`，要求关闭 Demo、监听私有 IPv4 并提供 TLS 证书与密钥。使用本轮专属回环证书时，还会监听同端口的 `127.0.0.1` |
| `DATABASE_URL` | 空 | `persistent` 模式的学术业务库，或 `isolated` 模式显式指定的学术调试库，均要求 PostgreSQL 19.x。纯开发模式可用文件存储 |
| `ACADEMIC_DEPLOYMENT_STORAGE` | 有数据库连接串或生产环境时默认 `persistent` | 联合调试和临时公网部署默认设置 `registered-isolated`，核验学术平台已登记的本机库。提前设置 `ACADEMIC_DEBUG_DATABASE_URL` 时，部署改用 `isolated` 并把指定调试库传入 `DATABASE_URL`。两种调试方式均为本轮建立 `academic_debug_*` 独立模式 |
| `ACADEMIC_DEBUG_POSTGRES_ROOT` | 空 | `registered-isolated` 模式对应的学术后端实际目录，由部署入口设置。后端读取其私有配置和已提交切换凭据，核对本机连接和库内登记 |
| `ADMIN_STATIC_DIR` | `./admin-web` | 管理后台构建产物目录 |
| `CLIENT_STATIC_DIR` | `./client-web` | 用户端Web构建产物目录 |
| `CORS_ORIGINS` | 空 | 空为同源，允许其它来源时填写逗号分隔的明确 HTTPS 源 |
| `PAYMENT_MODE` | 正式 `manual`／开发测试 `mock` | 人工收款、模拟付款或预留的 `real` |
| `JOBS_IM_BASE_URL`、`JOBS_IM_HOST_CHAT_TOKEN` | 空 | JobsIM 独立 HTTPS 地址及双方共用的服务端凭据，用于启用聊天与截图校验 |
| `SHOP_PAYMENT_QR` | 内嵌指定收款码 | 可选 JPG 路径，供更换正式收款码 |
| `JOBS_IM_CA_FILE` | 空 | 联合调试 JobsIM 回环 HTTPS 的当轮 PEM CA，限定为连接该独立调试服务使用 |
| `DEMO_MODE` | `0` | 精确为1启用Demo、admin/1234并强制mock，公开当前角色演示凭据；0为正式模式，不公开任何密码 |
| `SMTP_HOST`／`SMTP_PORT` | 空／STARTTLS 587，隐式 TLS 465 | 邮件服务器及可选端口，供注册和找回密码发送验证码 |
| `SMTP_USERNAME`／`SMTP_PASSWORD` | 空 | 邮件服务商账户及授权凭据，由进程环境提供。常规部署也可从受保护的 `.runtime/config.env` 读取后注入 |
| `SMTP_FROM` | 空 | 邮件发件地址，需由服务商允许发送 |
| `SMTP_TLS_MODE` | `starttls` | `starttls`强制升级TLS；`implicit`用于隐式TLS端口，均校验证书 |
| `ACADEMIC_DEBUG_SMTP` | 空 | MacOS／Windows 联合调试默认隔离邮件，设为 `1` 允许使用本轮启动进程显式提供的独立调试 SMTP |

联合调试由 MacOS 部署入口单独生成运行配置，使用 `APP_ENV=debug`、绝对的本轮数据目录、两个临时账号和回环 JobsIM。该模式沿用手动付款业务状态，付款页展示 PNG 测试图。同 Wi-Fi 真机需显式选择私网地址。[部署操作](../../../../部署/MacOS/README.md#jobsim-deployment-modes)

邮箱验证码6位数字、10分钟失效、最多5次错误、60秒重发间隔，并限制单IP发送频率。正式环境未配置SMTP或发送失败返回503，不显示“已发送”。仅显式Demo且未配置SMTP时返回 `delivery=demo` 与 `demo_code`，页面明确展示为未发送邮件的演示验证码。可用测试替身验证调用合同；真实供应商送达须配置后实测。

常规部署的邮件配置及发信验收步骤见[部署邮箱验证](../../../../部署/README.md#email-verification)。

资料接口支持 PNG、JPEG、GIF 和 WebP，单张解码后上限 20 MiB。管理端选择器接受 2 MiB 以内的 PNG、JPEG 和 WebP。管理员通过 GET /api/v1/auth/profile/avatars 读取本人头像，通过 PUT /api/v1/auth/profile 上传、选用或删除。每人最多保留 20 张上传图片，合计 40 MiB，包含当前头像。默认图不计入历史。旧资料只能迁移仍保留的当前上传图。账户、加盐密码派生值和头像随既有文件／PostgreSQL原子状态持久化；会话仍为内存8小时有效，服务重启需重新登录。

服务直接读取进程环境。部署入口注入其配置。浏览器、API、反向代理回源与 JobsIM 使用 HTTPS。反向代理保留原始 `Host`，并验证源站证书及其名称。正式回环源站使用 `-prepare-debug-tls` 配合 `-local-ca-dir` 与 `-deployment-origin-tls` 签发最长 90 天的叶证书，有效期不超出项目 CA。调试叶证书有效 24 小时。

指定 `-lan-ip` 后，签发工具在同一会话目录生成 `server.pem` 和 `loopback.pem`，共用本轮 `server.key`。后端按连接到达的本地地址选择证书。电脑使用仅含回环地址的证书，手机使用包含本轮私网 IP 的证书。两个入口共用业务数据和退出流程，任一端口冲突都会阻止启动。旧版证书目录未提供 `loopback.pem` 时保留原单监听行为。Android 模拟器需直连 `10.0.2.2` 时，签发调试证书时可显式添加 `-lan-ip 10.0.2.2`。项目 CA 剩余有效期不足一天时，证书工具提示轮换。仅显式 `APP_ENV=test` 的隔离回环夹具可省略 TLS。所有私有接口校验 Bearer 会话。[环境变量示例](.env.example) · [部署 HTTPS](../../../../部署/README.md#server-https)

[**MacOS**](https://www.apple.com/macos/) 部署入口的“本地部署＋内网穿透”仅给当前进程设置 `LOCAL_DEBUG_PASSWORDS=1`，监听 `127.0.0.1` 时允许4字符密码；“服务器部署”清除此开关并要求12字符。后端也支持数字回环地址 `::1`；`localhost` 等主机名及非回环地址不放宽长度。长度按Unicode字符计数；开关不改变 `APP_ENV=production`、生产账号和CORS限制，也不写入部署配置。

退出时按 `Ctrl+C`，服务完成优雅关闭后删除本实例的 `.server-lock`；同一数据目录不能启动多个文件模式实例。MacOS 文件模式还会在整个运行期间持有 `DATA_DIR` 下 `.server-guard` 的系统文件锁；进程退出后系统释放锁，guard 文件保留，不要手工删除它。

MacOS 再次启动遇到 `.server-lock` 时，只有记录的 `pid`、`started` 格式有效、系统确认该 PID 已不存在，且文件身份与内容复核一致，才先保存同目录的 `.server-lock.stale-*.bak`（0600权限），再回收旧标记并启动。活进程、权限不足、损坏记录、符号链接或无法确认的锁会保留并报错；先核对错误与原实例，不要删锁强行启动。其它系统保留原有排他标记方式，意外退出遗锁须先确认旧进程已停止并备份数据目录，再由维护者处理。各系统均不要删除 `state.json` 或让两个实例共用它。

## 三、<span id="api">接口与动作</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

前缀 `/api/v1`。JSON字段以[唯一接口契约](../接口契约/api.json)及本目录 `internal/platform/shop.go`、`model.go` 为准。私有接口使用 `Authorization: Bearer <token>`。创建、编辑、动作、上传必须提供8至120字符的 `Idempotency-Key`；编辑／动作／上传同时携带看到的 `expected_version`。金额为人民币分整数，时间为RFC3339，日期为YYYY-MM-DD。

| 商城方法与路径 | 用途与返回 |
| --- | --- |
| `GET /shop-config` | 运行版本、支付模式、JobsIM 接入状态，以及仅 Demo 返回的 demo_credentials |
| `GET /shop-payment-qr` | 人工付款模式下返回指定微信收款码 |
| `GET /jobsim/widget.js`、`POST /jobsim/chat` | 获取 JobsIM 组件，按账号和订单授权消息、图片和试讲语音。付款凭证限付款人在对应订单与阶段发给客服的截图 |
| `GET /admin/jobsim/monitor` | 仅管理员可读。由学术服务端以宿主凭据查询 JobsIM 的十个服务角色，返回检查时间、状态、耗时及异常环节。未配置返回 unconfigured，超时、过期或异常响应返回 503。 |
| `GET／POST /admin/teachers`、`PUT /admin/teachers/{id}` | 客服按注册用户名或 UID 绑定老师，号码由 JobsIM 查回。支持昵称和 2 MiB 以内的本地头像，修改需带版本 |
| `POST /admin/teachers/register` | 客服提交 `nickname` 代注册临时老师。仅首次成功响应含 `initial_password`，`account` 为 JobsIM 用户名。网络中断时用原键、原昵称重试 |
| `GET /teacher-orders` | 老师用已绑定账号登录，查看获派工单并确认授课时长。付款截图和买方私密联系资料不对老师开放 |
| `GET /banners` | 公开上架轮播；已有配置但全下架时成功返回空数组；仅完全未配置时防御性使用内嵌图 |
| `GET／POST /admin/banners`、`PUT /admin/banners/{id}` | 管理员配置标题、图片、target_url、active、sort_order；更新带expected_version |
| `GET /products`、`GET /products/{id}` | 公开上架商品；列表支持category_id筛选，返回products／product |
| `GET /admin/products`、`POST /admin/products`、`PUT /admin/products/{id}` | 管理员查看全部、新增和完整编辑；更新含expected_version |
| `POST /shop-orders` | 客户提交product_id、product_version，可带requirements／contact／delivery_requirements；服务端锁定价格及商品快照 |
| `GET /shop-orders`、`GET /shop-orders/{id}` | 客户本人／管理员全部，返回orders／order |
| `POST /shop-orders/{id}/actions` | 人工付款 `mark_paid`、`confirm_received`、`save_remark`、课程动作及既有履约接口。Demo `pay` 只用于模拟 |
| `GET /shop-operations/{key}` | 当前身份写结果对账，返回最新商品、订单、轮播或老师。尚未收到 JobsIM 回执时返回 `teacher_delivery_pending`，保留原键重试 |

正式使用前先在独立 JobsIM 服务配置商城账号映射和会话双方好友关系。联合调试可使用 `customer2`、`customer3` 两位示例老师，沿用测试买方密码。显式 Demo 隔离人工收款、工单和 JobsIM。商品的 `mentoring` 决定新单是否走一对一，默认仅两项一对一商品开启，已有课程合同沿用原条款。

客服代注册时请立即向老师安全交付账号和初始密码。老师先在 JobsIM 修改初始密码，再用同一用户名和新密码登录商城。两端锁定用户名，商城按绑定的 JobsIM 用户 ID 在线核验，不存储老师密码。列表、对账和重试均无法再次获取初始密码，丢失后需另行注册。客服消息按 `peer_role` 区分客户与老师，老师显示通讯录昵称。

发送列表按 `owner_id` 合并 `can_send_teacher` 为真的订单。客服选择一笔已核收 9.90 元试讲费的订单发送。普通订单即使已经收款，也不进入此列表。

客服核收试讲费后才能执行 `send_teacher`，可单独关闭语音，时长默认 15 分钟、按整数分钟设至 1440 分钟。服务端每次按当前分配验证双方，重连沿用同次授予的额度。JobsIM 确认发送后开始计算三个工作日，按中国当地时间跳过周末，截止时刻仍接受反馈。首次不满意可换另一位老师，重发后重新计时。第二次不满意或超期无反馈自动结单，保留已收试讲费。服务启动及每 30 秒检查超期工单和待投递通知，订单查询与反馈另核对截止时间。

买方可跳过语音直接申请授课。指定老师提交分钟数后，客服报价、扫码收款并核验新截图。正式课费确认后通知老师，客服开始服务、交付、收集评价。课时交付后按十个工作日计算结算截止时间，客服在实际转账后登记金额和凭证号。系统不自动扣款或转账。

公开缺货商品可浏览，缺货或下架不可下单；同一事务校验商品版本，拒绝客户端报价。已生成待付款订单按快照付款，后续改价和下架不改写历史。所有商城业务变化、收据、支付和审计原子提交；同键同文优先重放收据，同键异文409。存储使用当前schema 2，结构不支持或损坏时拒绝覆盖；开发回归使用干净隔离目录，不自动修改现有运行数据。

| 身份与目录方法 | 用途 |
| --- | --- |
| POST /auth/login | 用户名或绑定邮箱＋password换取会话 |
| POST /auth/email-code | email、purpose=register／reset_password；发送验证码 |
| GET /auth/config | 返回 `registration_email_verification_required` 和 `debug_mode`，两个公开字段也在 `/shop-config` 返回 |
| GET／PUT /admin/auth-settings | 读取注册验证要求与邮件状态。兼容旧客户端写入 true，关闭验证返回 422 |
| POST /auth/register | 必填 username、password、confirm_password、email、code。验证码须与邮箱及注册用途匹配 |
| POST /auth/reset-password | email、code、password、confirm_password；重设密码并撤销旧会话 |
| GET／PUT /auth/profile | 登录后读取／设置username、可选avatar图片data URL；即时生效 |
| POST /auth/logout | 撤销当前会话，可重复调用 |
| GET /services | 公开三项主分类 |

| 商城动作 | 身份及前置 |
| --- | --- |
| pay(channel) | 客户本人、待付款；channel=alipay／wechat |
| cancel | 客户本人、待付款 |
| edit(requirements,contact,delivery_requirements) | 客户本人、待付款或待完成但尚未接单；不改变商品、数量、金额 |
| start | 管理员、待完成且尚未开始；作为接单写accepted_at，锁定客户编辑 |
| deliver(text) | 管理员、待完成且未交付，说明不能为空；快捷交付同时接单锁定 |
| accept | 客户本人、站方已交付，进入待评价 |
| review(rating,text) | 客户本人、待评价，评分1～5且正文非空；完成时间沿用确认时刻 |

响应丢失时保留原key及完整原正文，通过GET /shop-operations/{key}核对；404不证明仍在途的请求已失败。可由用户主动使用原key重试，服务端先查收据再验版本。同key异文409，不能以新key盲目重做购买／付款。

轮播图片可上传为 PNG／JPEG／WebP data URL，解码后最多 2MiB，JSON 总量最多 3MiB，也可配置 HTTPS 图片 URL。点击地址可留空或配置 HTTPS 绝对地址。旧明文点击地址在接口返回时置空，数据库原值保留。初始状态的三条稳定 seed 轮播写入数据库，后台可编辑图片和点击地址。启动时仅为空的轮播字典补齐三条。静态图已内嵌二进制。已有配置全部下架时，公开接口返回空数组，客户端应隐藏运营位。仅完全未配置时返回三张静态图。

401重新登录，403身份无权限，409刷新并核对版本/当前状态，422检查输入。5xx/超时按未知提交处理，不能显示“操作成功”。错误结构为 `{"error":{"code":"...","message":"..."}}`。

## 四、<span id="storage">存储与备份</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

旧文件存储在锁内复制业务状态，成功后把业务、附件字节、幂等摘要、审计和outbox作为同一快照写入临时文件，fsync后原子替换，失败不发布内存状态。备份须先停止服务，再复制整个data目录与有效部署配置；恢复先保留当前数据的副本。目录/文件权限默认0700/0600；文件未加密，正式机器需自行配置磁盘与备份访问权限。

[**PostgreSQL**](https://www.postgresql.org/) 19.x 部署使用[运行存储DDL](./Migrations/001_runtime.sql)的 `academic_runtime_state` 单行JSONB聚合。事务内先 `SELECT ... FOR UPDATE`，重新读状态后原子提交商品、订单、支付、评价、收据和审计；当前schema为2。首次使用空目录或专用空库时初始化三分类与九个演示商品，结构不支持或损坏时拒绝覆盖。

首次切换可从旧 `state.json` 迁移完整业务快照，数据库事务和本地切换凭据共同保护重复启动。切换和验收见[部署说明](../../../../部署/README.md#postgres19-cutover)。完整字段与事务边界见[数据库设计](../../../../需求/数据库设计/数据库设计.md)。

业务聚合保存在一份状态，适合当前演示与联调规模；增长会放大内存、写入和备份成本，未做压力容量验收。商品上下架、缺货和历史快照保护具备公开API及管理界面；真实客户入驻、员工授权、正式支付及生产容量仍需单独验收。

## 五、<span id="verification">验证方式</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

```shell
python3 ../../../测试/运行测试.py/运行测试.py --group go --group http
```

默认测试使用隔离临时目录和内存，不会改部署数据；PostgreSQL集成用例缺少 `TEST_DATABASE_URL` 时明确跳过。真实原生PG验证应先建立**专用空数据库**，再把它的连接串作为 `TEST_DATABASE_URL` 运行测试。该用例会建立运行表并写入测试需求；数据库非空会拒绝，以免混用正式数据。

```shell
TEST_DATABASE_URL='postgres://tester@127.0.0.1:5432/academic_test?sslmode=disable' \
  python3 ../../../测试/运行测试.py/运行测试.py --group go
```

商城测试覆盖商品编辑、版本／价格冲突、上下架／缺货、订单快照、双方权限、双渠道模拟付款、同键与并发、履约评价、写失败回滚和重启持久化。真实服务HTTP测试还使用Python ShopRepository完成客户端到Go的整单闭环。文件锁测试覆盖真实子进程互斥、强制退出后恢复、活进程与不明锁拒绝、guard文件保留；其它已有业务保护也纳入统一回归。具体执行证据与未验收范围见[商城回归](../../../../测试/商城回归/README.md)及[后端测试](../../../../测试/后端/README.md)，跨平台编译不代替目标系统或设备验收。

## 六、<span id="architecture">源码与依赖</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

入口cmd/server/main.go；会话／来源校验／静态页面在internal/platform/http.go，商城资源路由在shop_http.go，商品／订单／付款／交付／评价及事务动作在shop.go，状态与两种存储在model.go及store.go。源码定位见[本单元代码地图](./代码地图/README.md)。

直接运行依赖为[**pgx**](https://github.com/jackc/pgx) v5.13.0（MIT），用于数据库存储。工具链及传递依赖由 `go.mod`、`go.sum` 锁定。工单通知与订单一起持久化，后台任务使用原消息编号重试 JobsIM 投递。

~~~mermaid
flowchart LR
  Main[server/main.go] --> Http[http.go 会话与托管]
  Http --> ShopHttp[shop_http.go 商城API]
  ShopHttp --> Shop[shop.go 原子商城动作]
  Shop --> Store[store.go]
  Store --> File[文件快照]
  Store --> PG[数据库行事务]
~~~

~~~mermaid
flowchart LR
  Catalog[三分类商品与详情] --> Buy[下单并保存快照]
  Buy --> Pay[直付核款或隔离模拟付款]
  Buy --> Trial[一对一试讲费核款]
  Trial --> Contact[发送老师联系方式]
  Contact --> Lesson[申请授课与确认时长]
  Lesson --> Quote[报价并核收正式课费]
  Quote --> Delivery[站方开始与交付]
  Pay --> Delivery
  Delivery --> Follow[课程回访与结算登记]
  Delivery --> Accept[买方确认完成]
  Accept --> Review[买方评价]
  Review --> Complete[已完成]
  Buy --> Cancel[未付款取消]
~~~

## 七、<span id="local-tunnel">本地部署＋内网穿透</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

**关闭此运行终端，服务将结束**。本地临时模式依赖当前运行窗口；确认公开前和地址生成后的日志会单独红色加粗提示，纯文本终端及日志保留原文。关闭终端或按 `Ctrl+C` 结束本次后端与隧道，数据和配置保留。

前期少量联调可复用现有电脑，不必先租云主机。选择一台常开主机，复制根目录的 `代码/` 与 `部署/` 并保留原相对层级；默认监听 `127.0.0.1:8080` 并连接独立 PostgreSQL 19.x 即可运行学术服务，维修项目使用另一个 `127.0.0.1:8098`。隧道由同一主机发起连接，回环监听可以保留。

1、在本说明所在目录按主机类型运行一个入口，阅读确认后通过fzf选“本地部署＋内网穿透”或“服务器部署”；Esc、空选或选择器错误不启动业务。初次设置两组不同的非默认密码，数据库连接串留空：

| 系统 | 本地启动命令 |
| --- | --- |
| MacOS | `zsh '../../../../部署/MacOS/【MacOS】部署.command/【MacOS】部署.command'` |
| Windows PowerShell | `..\..\..\..\部署\Windows\【Windows】部署.cmd\【Windows】部署.cmd` |
| Ubuntu示例 | `bash '../../../../部署/Ubuntu/【Ubuntu】部署.sh/【Ubuntu】部署.sh'` |
| 其它Linux / FreeBSD | 选择部署目录中与本系统同名的入口，不套用其它系统的包管理器 |

2、本地模式按锁清单自动准备缺少的工程内fzf/Go/cloudflared（官方固定资产+SHA256，健康现有工具复用，不改全局PATH）；确认公网后先启动后端，健康成功再生成Cloudflare Quick免费随机HTTPS。无需账号/域名/付费；45秒无地址即回收本次进程并显示排查入口。保持窗口，另开终端按本轮公开 CA 访问 `https://127.0.0.1:8080/healthz`，并确认 `/client/`、`/admin/` 的真实API可用。网页显示本地演示只表示UI可体验，不能证明部署成功。

自动Quick通过本次工程内空YAML显式指定 --config，保留个人cloudflared配置，实际子进程隔离TUNNEL_*且不污染父环境；fzf探针和菜单局部隔离默认选项。

3、若大陆网络不可达或需要固定地址，先Ctrl+C停止自动本地模式，重新选择服务器部署，再按本平台原生包安装 [**cpolar**](https://www.cpolar.com/download)，或使用 [**Cloudflare Tunnel**](https://developers.cloudflare.com/tunnel/downloads/) 备选。Mac/Windows/常规Linux/Alpine/FreeBSD的包、架构、CLI和常驻方式分别见[各平台本地穿透步骤](../../../../部署/README.md#local-tunnel-start)，不要直接复制其它系统的安装命令。

4、同机两个项目在一份私有配置里定义 `academic → 127.0.0.1:8080` 和 `repair → 127.0.0.1:8098`；使用一个cpolar进程显式运行这两个名字，避免基础版进程额度冲突，也不顺带启动SSH样例。Token存工程外，不粘贴到日志/截图/仓库。免费随机地址适合验通；[官方价格](https://www.cpolar.com/pricing)当前基础版99元/年含3个保留子域名、8条隧道，数量上覆盖同机两个项目；专业版149元/年支持自定义域名等，费用和带宽不作永久承诺。

5、每项目一个HTTPS主机名整站转发，保留公网 `Host`；本项目浏览器Origin必须匹配Host或明确允许来源。学术浏览器打开 `https://实际域名/client/`、`/admin/`，桌面/移动客户端使用 `https://实际域名/api/v1`，手机不能填电脑的127.0.0.1。不要把页面、API和附件拆到不同随机域名。

6、让手机关闭Wi-Fi走移动网络，检查公网健康、客户下单后刷新重读、双渠道模拟付款、管理端同编号履约、买方确认评价及未登录私有请求拒绝；低带宽隧道的超时与未知提交对账需要核对。正式小程序的域名/AppID等发布条件另验。

7、电脑睡眠、合盖、断电或宽带中断会影响访问。首次仅前台运行，不默认改变电源策略或注册服务。自动本地模式Ctrl+C同时回收本次后端和隧道；手动模式先停隧道再停后端。用外部新请求确认入口失效，再备份 `data` 和有效配置；缓存演示页面仍显示不能证明隧道在线。固定域名不用时在后台撤销对应路由。

详细私有YAML、平台命令、固定子域名与Cloudflare备选、日志/停止/排查见[各平台本地穿透步骤](../../../../部署/README.md#local-tunnel)。这些是操作说明，当前未安装或建立公网隧道，也未完成双项目同机/公网读写/容量验收。

## 八、<span id="code-map">本单元代码地图</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

定位入口见[代码地图目录](代码地图/README.md)，包含本工程的主地图与离线阅读版；共享源只通过原归属引用。


<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

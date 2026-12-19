# 知序 · Flutter 用户端与共享包

![Framework Flutter](https://img.shields.io/badge/framework-Flutter-6355b9) ![Language Dart](https://img.shields.io/badge/language-Dart-0f766e)

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、快速体验](#start)
- [二、商城功能](#features)
- [三、网络与未知写入](#network)
- [四、构建与设备适配](#build)
- [五、鸿蒙交付方式](#harmony)
- [六、依赖与资源来源](#deps)
- [七、Android 最新工具链](#android-toolchain)
- [八、回归方式](#tests)
- [一、本单元代码地图](#code-map)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

本目录是 [**Flutter**](https://flutter.dev/) 用户端工程及共享 zhixu 包，用户端入口为 `lib/main.dart`；[独立后台工程](../../后台管理端/Flutter/README.md)通过 path 依赖复用本目录的接口、状态、界面和主题。普通操作者先阅读平台根目录的使用说明；本页面向本机运行、构建和验收。

## 一、<span id="start">快速体验</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

先启动 Go 服务。本地单项目部署默认使用 `https://127.0.0.1:8080`，双项目调试与真机使用终端显示的实际 HTTPS 地址。先在浏览器或设备信任本轮公开 CA。后端托管的 `/admin/` 与 `/client/` 使用当前部署的前端资源，源码修改后按构建流程更新产物。[证书信任步骤](../../../../../部署/README.md#debug-https) · [构建与设备适配](#build)

登录先读取服务端 `/shop-config`。仅演示部署同时展示客户与商户两角色实际配置的账户、密码及逐项复制按钮，复制成功保留按钮状态并在登录弹窗上方弹出2秒非阻断tips，失败同时给出可选中文本复制提示；正式部署不返回或展示演示凭据。演示服务连通时顶部明确显示“Demo · 服务端已连接”。不提供自动填入默认密码的演示账户按钮。只有服务端明确声明 Demo 或显式 `--dart-define=DEMO_MODE=true` 的离线预览可使用隔离演示身份；正式／未知环境失联不绕过登录，密码错误保留服务端拒绝。

开发者在本目录运行：

```shell
flutter pub get --enforce-lockfile
flutter run --dart-define=API_BASE_URL=https://你的域名/api/v1
```

管理端请进入[独立后台工程](../../后台管理端/Flutter/README.md)，按其 `lib/main.dart` 入口运行与构建；共享实现仍以本工程为唯一维护源。

协调人员可在本移动工程使用 `lib/main_coordinator.dart` 进入订单工作区。系统仍要求服务器授权的协调人员登录。iOS 模拟器使用当前联调 API 地址，例如：

```shell
flutter run -d '模拟器设备ID' --target lib/main_coordinator.dart --dart-define=API_BASE_URL=https://127.0.0.1:8180/api/v1
```

替换模拟器 ID 及本轮 API 地址。在 iOS 模拟器使用 `xcrun simctl keychain booted add-root-cert '/本轮公开CA目录/root-ca.cer'` 依需导入公开 CA。协调人员和买方入口共用现有 iOS Bundle ID，在同一模拟器分别安装时会替换当前构建。

浏览器默认使用当前 HTTPS 站点的 `/api/v1`。Android 与 iOS 模拟器默认使用 `https://127.0.0.1:8080/api/v1`。Android 模拟器调试使用端口反向转发，并向调试构建传入终端所示的公开 CA。下例端口和证书路径须替换成本轮实际值。

```shell
adb reverse tcp:8180 tcp:8180
flutter run -d 'Android模拟器设备ID' \
  --dart-define=API_BASE_URL=https://127.0.0.1:8180/api/v1 \
  --dart-define=DEBUG_CA_PEM="$(cat '/本轮公开CA目录/root-ca.pem')"
```

`DEBUG_CA_PEM` 仅在 Android 调试构建生效，TLS 继续校验证书链和主机名。iPhone 和 Mac 连在同一可信 Wi-Fi 时，可选 [MacOS 局域网调试](../../../../../部署/MacOS/README.md#lan-debug)，复制终端显示的 API 地址运行调试构建。

```shell
flutter devices
flutter run -d 'iPhone设备ID' --dart-define=API_BASE_URL=https://192.168.1.15:8080/api/v1
```

`192.168.1.15:8080` 为示例，请替换成终端显示的实际 IP 和端口。系统询问本地网络权限时允许本次调试。正式手机连接使用可访问的 HTTPS 域名，通过构建和同源部署配置。只有 Demo 在“设置”提供服务地址与超时选项。切换地址会清除当前会话和私有列表。

## 二、<span id="features">商城功能</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

| 页面 | 功能 |
| --- | --- |
| 首页 | 顶部轮播、毕业论文／普刊／编译 TabBar 与横向 PageView 联动，九个子服务及价格、库存状态。启用 1.0.0 人工付款时提供可拖动的右下角「联系客服」 |
| 商品详情 | 商品图片、简介、详情分节、交付说明、快照下单 |
| 收银台 | 1.0.0 订单展示阶段应付金额及服务下发的微信收款码。用户在订单会话发送截图，另行标记已付款。模拟配置继续显示模拟收银台 |
| 我的订单 | 四交易阶段与取消筛选；人工付款状态、试听及正式课程步骤、订单各方备注及可见性；接单前可修改需求，接单后锁定；确认完成及评价 |
| 我的 | 当前用户名和头像；待付款／待完成／已完成／待评价统计与筛选入口；唯一设置入口、账户切换 |
| 管理端 | 商品编辑、接单并开始服务、提交交付；轮播标题、图片上传／URL、可选外部跳转、显示顺序与上下架 |
| 设置 | 十语言、白天／黑夜／跟随系统；用户名和头像（上传即生效）；仅 Demo 提供服务地址、500—10000毫秒超时 |

首页与商品详情允许游客浏览。游客顶栏显示有背景色的“登录 / 注册”和唯一齿轮设置；登录成功自动刷新数据，头像与用户名替换登录入口，并显示“我的订单”。游客触发购买、订单或“我的”时先进入账户门，登录成功才显示私有页面；取消登录留在首页或原公开页面，成功后继续原任务而不自动提交有副作用操作。已登录设置集中在个人中心，游客设置仅提供语言、主题及Demo连接选项，不重复放登录入口。普通页面不显示常驻“重新加载”按钮，真实空态与请求失败使用“重试”恢复。

账户门同时提供登录、注册、忘记密码。注册需用户名及两次一致的密码。注册和重置密码在调试模式至少四个字符，其他模式至少八个字符。邮箱必填，通过六位验证码绑定。邮箱格式正确时可使用右侧发码按钮，换邮箱时清空旧码。注册成功后使用用户名登录，已验证邮箱也可用于登录及收取密码重置验证码。正式邮件依赖后端 SMTP 配置，未配置或发送失败时显示错误。Demo 未配置 SMTP 时显示“未发送邮件”的演示验证码。系统随机分配默认头像，可在设置上传不超过2MiB的PNG／JPEG／WebP立即替换，无人工审核。

用户Web按公开商城组织：宽度达到1100时使用品牌顶栏、首页／我的订单链接及账户入口，商品详情主图与购买决策区按4:6并排；窄屏继续用户指定的图文三Tab。商户端宽度达到 900 时显示商品、订单、老师通讯录、消息与设置侧栏，窄屏使用底部导航。语言及主题切换位于管理主页右上角，独立设置页保留账号资料与邮件状态，顶栏只隐藏齿轮。点击头像或用户名切换账户和退出登录。注册、设置、商品及轮播编辑等共用响应式分栏。买方 Flutter 首页从蓝底白色耳麦进入 JobsIM，访客先登录。图片和文字一次发送，双方可直接预览。

用户端与管理端共用同一套账户面板布局。宽屏左侧切换登录、注册和忘记密码，右侧显示表单，选中项即标题。窄屏改用顶部选项和单列表单。测试部署下，Flutter Web 买方回退包与管理端分别读取同源的付款人、协调人员预填票据，保留原有业务路由。原生移动端不读取浏览器票据。在「设置 → 账号资料」点击头像，可上传新图、选用历史头像或确认删除。更换立即生效，用户名草稿仍须单独保存。删除当前头像后优先恢复最近使用的一张，历史为空时由服务端分配默认头像。

浏览器使用默认hash路由：`/client/#/category/journal`、`/client/#/products/{id}?category=journal`、`/client/#/orders?status=pending_payment`、`/client/#/orders/{id}`、`/client/#/profile`。后台相应位于`/admin/#/`，轮播为`/admin/#/banners`。分类、对象ID与状态可随URL恢复，需求、联系信息、密码及表单草稿不进入URL；买方商品和订单详情为原生浏览器锚点，Meta／Ctrl／中键与右键可开新标签，普通点击保持当前Flutter工作区与会话；键盘焦点有可见边框，Tab进入屏外链接时滚入视窗，Enter可导航；链接不使用HTML平台视图覆盖Flutter页面。未登录直达私有订单时保留来源，登录回原记录；购买被拦截时登录后回到需求确认，不自动提交订单。深链未找到资源时保留返回列表与重载入口。

后台订单每笔一行，点末列在原页展开操作。消息按客户和老师分组，首页轮播移入设置，原轮播链接继续有效。「服务说明」按商品展示后台下发的分节。人工收款模式下，普通服务按标价直接付款，一对一先支付 9.9 元。客服确认到账并发出联系方式后，在「我的订单」点击老师的 JobsIM 号码留言。点击「浏览器语音试讲」进入同源 `/client/#orders/{订单ID}`，由浏览器独立登录，链接不携带凭据。语音需要部署标准买方网页并授权麦克风。

每次收到老师联系方式后有 3 个工作日反馈，周末顺延。首次不满意可更换一次，再次不满意则结单，9.9 元不退。也可跳过试讲直接发送授课订单。临时老师先在 JobsIM 网页端改掉初始密码，再用新密码登录商城。老师用已绑定账号进入「我的订单 → 我的授课工单」确认授课分钟数，由客服报价并复核正式课费。教师工单与个人购买记录分别加载，退出时清空。

商城为单一自营虚拟商品，无物流。商品详情由后台输入，其正文保持经营方原语言；界面交互支持简体中文、繁体中文、藏文、英文、日文、法文、西班牙文、德文、俄罗斯文、韩文。设置持久化语言与主题；手动主题不受系统外观变化影响。

轮播默认打包三张原创暖色引导图，尚未取得配置或初始接口失败时显示本地引导；服务端已有配置且主动全部停用时隐藏轮播，成功空响应不会被兜底图覆盖。多图默认每5秒连续向前循环（组件 autoPlayInterval 可配置），支持鼠标左右拖动、触屏滑动，使用图内右下角可点击的分页标识（当前实心、其余空心）及键盘左右键；不显示页码与播放控制，单图静态无分页标识。只有处于前台、实际可见时才计时，离屏／切Tab／后台／销毁均停止；悬停与拖动期间暂停，松手或鼠标离开后从完整间隔恢复；键盘焦点进入后保持停止，失焦不自动重启。系统减少动效时仅保留手动切换。图片完整 contain 展示，头像、商品与轮播网络图加载前及失败后均保留品牌图。轮播点击合法 HTTPS 地址通过系统默认浏览器打开，Web 使用新标签；跳转失败给出提示。商户可上传不超过2MiB的 PNG／JPEG／WebP，或填写图片URL。

界面主色为暖棕与米白，黑夜使用暖深背景。商品图支持 HTTPS、打包资源及后台提供的 PNG／JPEG／WebP data URL；本地品牌图先显示，异步加载失败保留。品牌图复用本仓 `icon.png` 并打包在 `Assets/shop-brand.png`，无参考站外链图片依赖。

## 三、<span id="network">网络与未知写入</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

进入与刷新优先请求 API，初始本地目录即时显示。默认超时2.2秒，可在设置调整；首次读取失败保留隔离演示；已有真实内容更新失败时保留原目录和订单，持续显示更新失败与重载入口，真实写入仍按真实结果处理；后续成功响应自动覆盖。真实空列表保留完整空态与重载。演示请求仍尝试 API，演示数据不会在恢复网络后自动重放到服务器。

登录错误、权限拒绝、状态或版本冲突均保留服务端结果，不伪造成功。登录、需求、支付、商品、交付、评价及轮播表单失败原位展示持续错误并保留输入，可修正重试；需求提交到服务端确认前不关闭弹窗。列表和详情以PageStorage保留各自滚动位置。真实写入超时或响应无法解析时保留原键和正文，先查询原操作或用原键重试；结果不明期间阻止新写，仓库并发写保护避免重复下单。未确认操作按账户和服务地址保存在本地，令牌和密码不落盘。离线演示仅为本地会话，订单和模拟支付不会同步为正式业务。

1.0.0 从订单页拉取微信收款码，截图通过学术服务平台验证身份后转交独立 JobsIM。发送或选择截图仅准备凭证，点「标记已付款」才提交订单动作。协调人员查看所关联的截图并核对真实到账后手动确认。备注由服务器按双方权限投影。到账确认和备注写入只发给已登录的真实商城服务。2.0.0 起接入支付宝／微信支付 SDK。

Flutter 通过相对路径依赖 [JobsIM 聊天组件](Packages/JobsIMHostChat/pubspec.yaml)。App 参数 `chatOpeningMode` 默认同页，也支持 `JobsIMOpeningMode.newPage`。宿主可通过 `onChatNavigate` 选择页面推入或模态展示。返回／切换订单或账号会关闭旧的同页窗口，图片链接只用于当前会话。JobsIM 服务、凭据和消息存储继续独立部署。

## 四、<span id="build">构建与设备适配</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

用户端在本目录构建为 `Dist/ShopClient/`；后台在独立 `../../后台管理端/Flutter` 工程构建为 `Dist/ShopAdmin/`，通过本地包依赖共用业务。完整项目部署优先托管 `PC端/Web/` 买方源站与 `Dist/ShopAdmin/` 管理端。缺少对应 `index.html` 时，分别使用后端 `client-web/`、`admin-web/` 随包页面。独立后端分发需把完整对应构建包发布到后端实际使用的静态目录：

```shell
flutter build web \
  --release \
  --no-web-resources-cdn \
  --base-href /client/ \
  --output Dist/ShopClient
```

后台命令见[后台工程说明](../../后台管理端/Flutter/README.md)。

共享源码变更后，两端都需重建并完整发布到正在托管的静态目录。`flutter run`、Widget测试或在其它输出目录构建，不会更新现有 `/client/`、`/admin/` 页面。发布后对照部署日志的实际目录及网址返回的构建资源，再刷新当前页面验收；源码和临时预览正确不能替代运行包验收。

两包均包含本地 CanvasKit 渲染资源，不依赖运行时从公共 CDN 获取渲染器。路径末尾的 `/` 必须保留。APK/AAB 的 release 构建不复用开发签名，发布者须在 Android 工程配置自己的 keystore；iOS 上架须配置自己的签名和团队。

[**iPhone Duo**](https://developer.apple.com/iphone-duo/) 使用可变化的场景窗口尺寸。布局按可用宽度调整导航和列表/详情，使用 `SafeArea`、`DisplayFeatureSubScreen`、可滚动表单和键盘避让；不按机型判断宽度。已编写 320、390、678、934、1440 宽窗口与大字号测试。代表尺寸测试不等于 Duo 真机、铰链、多个独立窗口或所有姿态验收；多窗口独立 Flutter 引擎尚未实现，`UIApplicationSupportsMultipleScenes` 保持关闭。

## 五、<span id="harmony">鸿蒙交付方式</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

本轮鸿蒙使用同一 Flutter Web 用户界面与 [**ArkWeb**](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-component-overview) 原生宿主，源码位于 `../鸿蒙/`。这是需要在线加载页面的混合实现。普通 Flutter stable 不含 OHOS 后端；本工程未交付 CPF 原生 Flutter OH 引擎适配。

开发者先填写正式 API 域名，生成同源页面配置与用户端 Web 包：

```shell
python3 Tool/prepare_harmony.py \
  --api https://你的域名/api/v1
```

脚本只接受 `https://域名/api/v1`，将固定的同源 `https://域名/client/?host=harmony` 写入 `../鸿蒙/entry/src/main/ets/Config/Endpoint.ets`。此鸿蒙准备工具仍输出 `Dist/Client/`，与常规商城的 `Dist/ShopClient/` 分开。生成后必须把完整产物部署到同源 `/client/` 当前实际托管的静态目录；使用优先选取 `Dist/ShopClient/` 的部署入口时，不能只更新后端回退目录 `client-web/`。宿主使用 HTTPS 页面，不使用本地 `file:` 页面；API 与页面同源，无需放开 `Origin: null` 或通配 CORS。用 `--check` 只检查路径和工具，不构建、不写配置。Harmony 构建目标配置 API 26、最低 API 23，hvigor 来自最新 DevEco 工具链，不在本工程锁入旧版 OHOS Flutter 插件。

安装官方最新版 [**DevEco Studio**](https://developer.huawei.com/consumer/cn/deveco-studio/)，打开 `../鸿蒙/`，选择匹配 SDK、配置自己的调试/发布签名后构建 HAP 和 APP。当前电脑没有 DevEco/鸿蒙 SDK，故未实编、未签名、未设备安装，配置值需在目标工具链首次导入时核实。

宿主限制页面导航在配置的 HTTPS 来源，禁用 file access 与混合内容，证书错误沿用系统默认拒绝。首次启动必须能访问页面；连接失败或主页面 HTTP 错误显示本地说明与“重新加载”，尚未实现离线首启。页面成功加载之后，API 失败仍使用 Flutter 现有的隔离演示规则。宿主通过 `onShowFileSelector` 拉起原生文件选择器；原件保存暂不支持，页面通过 `host=harmony` 明确提示使用 iOS/Android/桌面端授权下载。首发前必须在实际 ArkWeb 验证页面渲染、文件选择、证书拒绝、同源请求与加载失败重试；源码合同检查不能代替 HAP 构建与设备验收。

## 六、<span id="deps">依赖与资源来源</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

2026-10-30 核实 Flutter 3.47.8 stable / Dart 3.13.7；直接依赖按 [**pub.dev**](https://pub.dev/) 当时稳定版锁定：`http 1.6.0`、`shared_preferences 2.5.6`、`file_picker 13.3.0`、`url_launcher 6.3.3`、`flutter_lints 6.0.0`。完整解析结果在 `pubspec.lock`。本轮已将兼容可升级的传递依赖全部更新，包括 `shared_preferences_foundation 2.6.1`、`meta 1.19.0`、`vector_math 2.4.4` 等。剩余 `cross_file`、`material_color_utilities`、`test_api` 受上游插件/Flutter SDK 版本约束，没有强制覆盖为不兼容版本；差异记录在 `依赖状态.json`，不能称这三项也是最新上游版本。

业务导航复用Flutter已有Material图标与图文Tab，不使用01／02编号。Flutter 内部控件的 Material 字体来自 Flutter SDK（BSD-3-Clause）；鸿蒙启动图为本工程自制 SVG。生成的平台默认图标仍需在正式品牌确认后替换。字体和前端资源随构建打包，不引用竞争网站素材。中日韩文字使用本地 Noto Sans CJK SC，藏文使用本地 Noto Serif Tibetan 后备字体；十语言交互与商品中文字符均做离线字形覆盖检查，来源、OFL许可证与哈希见[字体资源说明](./Assets/Fonts/README.md)。

系统浏览器插件来源：[url_launcher 6.3.3](https://pub.dev/packages/url_launcher/versions/6.3.3)，使用 externalApplication 直接唤起 HTTPS，不调用依赖额外查询清单的 canLaunch。iOS／Android／鸿蒙目标设备唤起须分别验收。

上游来源：[HTTP](https://pub.dev/packages/http)、[Shared Preferences](https://pub.dev/packages/shared_preferences)、[File Picker](https://pub.dev/packages/file_picker)、[Flutter 发布记录](https://docs.flutter.dev/release/release-notes)、[Apple Duo 适配说明](https://developer.apple.com/videos/play/tech-talks/111461/)。CPF 远端正式 tag 核对为 `3.35.7+ohos-1.0.5`，它与当前 stable/插件版本不同步，故采用上述 ArkWeb 路线。

## 七、<span id="android-toolchain">Android 最新工具链</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

2026-10-30 按官方来源更新项目专属配置，未使用脚手架默认值冒充最新：

| 项目 | 当前配置 | 核对来源 |
| --- | --- | --- |
| AGP | 9.4.0 | [Android 官方发布记录](https://developer.android.com/build/releases/agp-9-4-0-release-notes) |
| Gradle | 9.8.2 binary，固定官方 SHA-256 | [Gradle 发布说明](https://docs.gradle.org/current/release-notes.html) |
| Kotlin KGP运行时 | 2.4.21（AGP内置Kotlin，顶层classpath固定） | [Kotlin 发布记录](https://kotlinlang.org/docs/releases.html) |
| compileSdk / targetSdk | 37 / 37 | [Android 17 SDK 配置](https://developer.android.com/about/versions/17/setup-sdk) |
| Build Tools | 37.0.0 | Android SDK Manager |
| NDK | 30.0.16248370（r30 最新 LTS） | [NDK 下载页](https://developer.android.com/ndk/downloads) |
| 最低系统 API | 24 | 当前文件与设置插件的最低要求 |

当前 Android 插件支持内置 Kotlin，工程启用 `android.builtInKotlin=true`；按照 Flutter 当前兼容方案保留 `android.newDsl=false`。最新 KGP 在 settings 插件解析与顶层 buildscript classpath 同时固定，确保先于 AGP 默认旧 KGP 解析；app 模块不再应用旧 kotlin-android 插件。

本机原有平台 36/36.1、NDK 28，最新组合须下载平台 37 与 NDK 30。首轮 Gradle 压缩包不完整导致解压失败，保留在日志中；已改为官方 binary 包并加入官方 SHA-256 校验后重试。后续使用完整校验过的 Gradle 与私有缓存重试，最后按同一最新组合对齐 KGP classpath，已通过 Flutter 的 Kotlin 最低版本检查并进入 AGP 项目配置；随后官方 NDK 30 下载出现 `Premature EOF`，构建停止，未生成 APK。最后依据为 `../../../../测试/前端/移动端/Flutter/证据/build-android-kgp-aligned.log`。修复网络下载后，在 Android Studio SDK Manager 安装 API 37、Build Tools 37.0.0、NDK 30.0.16248370，再运行 `flutter build apk --release`。本轮源码配置不等于 APK 产物或 Android 设备验收通过。缺少 SDK 或网络失败时停止，不默默降到旧版本。

## 八、<span id="tests">回归方式</span> <a href="#前言">🔼</a> <a href="#🔚">🔽</a>

在仓库根目录运行统一入口，或在本目录分析源码：

```shell
python3 ../../../../测试/运行测试.py/运行测试.py --group flutter
dart analyze --format machine lib/Shop
```

商城测试与范围见[外置测试说明](../../../../../测试/前端/移动端/Flutter/README.md)。当前商城40项仓库／Widget测试通过，Dart商城源码分析无问题；覆盖九个子服务、四种窗口宽度、双渠道弹窗、完整订单动作、后台编辑、免费价格与多行详情保存、个人中心／横滑分类／轮播／动态凭据及需求锁定、十语言、主题恢复、对比及未知写。用户与后台 Web 均可在独立 Dist 输出构建；源码／Widget、Web构建、iOS／Android／鸿蒙设备业务与真实渠道验收分别登记；未执行设备或正式支付不写为完成。

## 一、<span id="code-map">本单元代码地图</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

定位入口见[代码地图目录](代码地图/README.md)，包含本工程的主地图与离线阅读版；共享源只通过原归属引用。


<a id="🔚" href="#前言">我是有底线的➤点我回到首页</a>

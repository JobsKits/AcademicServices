# 学术服务平台｜前端测试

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

对应 `代码/项目代码/前端/`，先按产品端归类，再按实际技术组织。测试方式在所属端内说明。

## 一、<span id="entry">职责与执行</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

| 产品端 | 现有测试与覆盖 |
| --- | --- |
| [PC端／Python](./PC端/Python/README.md) | 桌面数据仓库、离屏 GUI、环境引导、打包保护与成品核验工具 |
| 移动端／Flutter | 仓库、用户 Widget 与 Flutter 内部 iOS 测试 Target 的外置源码 |
| 移动端／鸿蒙 | HTTPS 宿主和配置生成器合同，非 HAP／真机验收 |
| [后台管理端／Flutter](./后台管理端/Flutter/README.md) | 资金动作、分组交付选择、后台宽窄窗口与报价表单 |
| [微信小程序](./微信小程序/README.md) | API、演示隔离、未知写、超时、迟到响应与表单授权保护 |

运行方式见[统一入口](../运行测试.py/README.md)。仓库／Widget 场景不能代替设备、签名安装或正式渠道。Flutter 共享包测试不复制到多个端，后台用例单独保存、共用已有依赖上下文。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

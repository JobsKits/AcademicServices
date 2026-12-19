# 商城真实接口回归

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、执行入口与覆盖](#run)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

`test_http.py` 编译临时 Go 服务并签发一次性证书，在动态回环端口和临时数据目录验证实际 HTTPS。测试仅信任本轮项目 CA，额外核对 Android 模拟器证书地址及明文请求被拒。

## 一、<span id="run">执行入口与覆盖</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

从项目根使用统一入口：

```shell
python3 './测试/运行测试.py/运行测试.py' --group http --go '<已有Go可执行文件>'
```

- 需要已有Go SDK和模块缓存；可显式传入`--go`或设置GO_BIN。源码和所有路径根据脚本位置解析。
- 商城7项测试覆盖三类与详情、后台新增编辑／下架／缺货、价格版本与快照、双方权限、双渠道模拟支付、同键重试和并发、交付确认评价、重启持久化和写结果对账。
- 演示配置、轮播和接单前编辑另有3项真实服务测试：Demo实际账号登录及正式凭据保护、轮播上传／上下架／重启／静态兜底、买方需求编辑与商户接单锁定及重启保全。
- 其中一项直接加载PC端的 `ShopRepository`，连接同一隔离Go服务，完成登录、购买、付款、站方交付、客户确认及评价；需要当前仓库中的Python客户端模块，不需要GUI依赖。
- 完整脚本还覆盖会话、需求／文件、资金及存储保护。日志由统一运行器保存到本职责的证据目录，具体数量和跳过项以执行输出为准。
- 付款固定mock、不实际扣款；临时服务停止和测试目录回收由脚本负责，超时及错误会明确失败。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

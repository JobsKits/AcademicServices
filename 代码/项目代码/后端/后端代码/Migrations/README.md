# 数据存储定义

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、商城运行表](#runtime)
- [二、初始化与验证](#initialization)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

当前商城使用[数据库设计](../../../../../需求/数据库设计/数据库设计.md)描述的商品、交易订单、模拟支付、交付与评价模型。

## 一、<span id="runtime">商城运行表</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

[001_runtime.sql](./001_runtime.sql) 是 [**PostgreSQL**](https://www.postgresql.org/) 19.x 部署实际使用的业务表。Go服务在配置DATABASE_URL时创建并初始化单行聚合，事务内锁行并一起更新商品、订单、支付、评价、幂等收据和审计。旧文件快照可迁移到 PostgreSQL 19.x。运行程序同时管理用于绑定迁移目标的 `academic_storage_origin`。切换步骤见[部署说明](../../../../../部署/README.md#postgres19-cutover)。

轮播配置、买方购买需求与商户接单时刻同样存于聚合payload，不新增关系表或复制演示凭据。Demo开关和实际登录凭据仅从进程配置读取，正式公开配置不返回密码；默认三条轮播以稳定seed ID及version=1写入初始聚合payload，后台可直接编辑；启动时空banners字典补齐并持久化，非空配置（包括全下架）不改写。三张PNG随二进制内嵌，不依赖运行目录。

## 二、<span id="initialization">初始化与验证</span> <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a>

干净目录或专用空库初始化当前schema 2、三分类、九个演示商品和空订单。演示商品及价格必须由后台校对后用于实际经营；mock支付不会产生真实扣款。结构不支持或损坏时拒绝覆盖，不自动清库。回归只用临时目录或显式TEST_DATABASE_URL专用库，不操作正在运行的数据。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

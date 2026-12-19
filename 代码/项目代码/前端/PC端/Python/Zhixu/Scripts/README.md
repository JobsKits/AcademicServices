# 知序桌面端脚本

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、目录与用法](#jobs-toc-heading-2)
  - [manage.py](#jobs-toc-heading-3)
  - [bootstrap.ps1](#jobs-toc-heading-4)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

运行前按 [工程声明](../pyproject.toml) 准备 [**Python**](https://www.python.org/) 3.10 至 3.15。工程虚拟环境位于 `../.build-venv`。依赖已满足时跳过下载。缺少依赖时，在安装提示处直接回车同意，输入任意字符或按 Ctrl+C 取消。

自动选源时只读取公网出口地区码。中国大陆优先尝试清华镜像，速度过低或请求失败后尝试 [**PyPI**](https://pypi.org/)。境外或地区未知时只探测官方源。显式索引、代理和离线配置交由 `pip` 处理。

## <span id="jobs-toc-heading-2" data-jobs-toc="v2">一、目录与用法 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

### <span id="jobs-toc-heading-3" data-jobs-toc="v2">[manage.py](./manage.py)</span><!-- jobs-toc:heading-end -->

> **目的：** 检查、启动或打包桌面端。

- 在本目录运行 `python manage.py check` 只查看环境。
- `python manage.py run` 检查锁定依赖后启动，内层日志位于 `../.build/session.log`。
- `python manage.py build` 会清理本工具旧的 `../../Dist`，将新包放入按时间命名的子目录。

### <span id="jobs-toc-heading-4" data-jobs-toc="v2">[bootstrap.ps1](./bootstrap.ps1)</span><!-- jobs-toc:heading-end -->

> **目的：** 为 Windows 入口准备符合工程要求的 Python。

- 优先检查已安装的解释器，缺失时由平台入口按提示准备工程工具。
- 调用同目录的 `manage.py`，操作记录写入工程 `.build` 目录。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

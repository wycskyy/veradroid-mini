# VeraDroid Mini

[![Sponsor](https://img.shields.io/badge/Sponsor-%E8%B5%9E%E5%8A%A9%E6%94%AF%E6%8C%81-1E3A5F?style=flat-square&logo=stripe&logoColor=white)](https://donate.stripe.com/4gM28t88D9zY4pRgTy3ZK09?prefilled_email=pay%40wenjin.jp)

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

**VeraDroid Mini** 是面向 Kindle（尤其是 **256 MB / 512 MB 老机型**：KPW2 / KPW3 / KV / KPW4 / KT4 / Oasis 1·2·3，同时完整支持 1 GB 机型：PW5 / PW6 / PW7 / KT5 / KT6 / KT7 / Scribe / Colorsoft）的**独立极简单应用 Android 7.1 容器运行环境**。

本项目衍生自 [VeraDroid](https://github.com/xyc0677/veradroid) 主线，作为独立仓库维护。与全功能版 VeraDroid（完整桌面、应用商店、多任务）不同，VeraDroid Mini 专注于一件事：**以最低内存占用和接近原生书架的交互体验，稳定、极速运行单个墨水屏阅读应用**（如官方微信读书墨水屏版或其他任意指定阅读 APK）。

- **官方下载与安装指南**：[https://veradroid.wenjin.jp/mini](https://veradroid.wenjin.jp/mini)
- **详细使用教程**：[`docs/GUIDE.md`](docs/GUIDE.md)
- **架构与设计文档**：[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)

---

## `v0.2.1` — Hyper-Fluidity / Turbo Engine 亮点

- **Turbo Engine 极速引擎**：
  - **eMMC 零阻塞写回**：优化脏页与 SQLite/文件系统回写策略，消除翻页偶发卡顿。
  - **ART JIT + 预编译 `services.odex`**：避免首次启动或翻页期间在慢速 eMMC 上长时间触发 `dex2oat`。
  - **触摸瞬时 CPU 提频（cpufreq boost）**：触摸与翻页瞬间拉升调频，响应更跟手，静置迅速回落省电。
  - **内存分层回收与保活**：`zram0`（高优先级）+ 磁盘 `vdswap.img`（低优先级）兜底；256 MB 机型自动暂停 Kindle 原生 UI 释放 50–80 MB 物理内存，并对目标阅读进程施加 `oom_score_adj` 保活与主动缓存清理。
- **Hyper-Fluidity 墨水屏显示与交互**：
  - 放宽翻页刷新判定、优化局刷与全局清残影策略。
  - 顶部下拉极简控制面板（`MiniPanelActivity`）置顶优化，可在模态弹窗之上稳定呼出。
  - 完整继承 Oasis 实体翻页键（180° 自动对调）、自动重力翻转、蓝牙翻页器及 i.MX / MTK 全系屏幕支持。
- **零常驻桌面（`MiniStub`）**：
  - 体积 `<100 KB` 的无界面 `CATEGORY_HOME` 跳板，启动直达目标阅读应用后桌面常驻内存趋近 0 MB。
- **伪原生嵌套 & 极速热恢复**：
  - Kindle 书架独立入口，退出瞬间冻结回原生书架，再次点击快速回到上次阅读页。

---

## 仓库目录结构

```text
veradroid-mini/
├── android/
│   ├── MiniStub/           # 超轻无界面 CATEGORY_HOME 跳板与顶部控制浮层源码
│   └── patches/            # 面向单应用模式的 SystemServer / AOSP 精简补丁
├── builder/                # Micro-AOSP rootfs 裁剪、预加载类精简与三家族打包脚本
│   ├── mk-mini-rootfs.sh   # 支持 pw6 (binder v8) / k49 (binder v7) / a9 (Cortex-A9 no-idiv)
│   ├── pack-mini.sh        # 生成 legacy / k49 / pw6 发布包及 VeraDroid-Mini.zip
│   ├── mk-mini-ota.sh      # 在线增量更新包构建脚本
│   └── trim-preloaded-classes.py
├── host/
│   ├── boot/               # 宿主容器启动链、内存/功耗/网络/刷新管理与直启脚本
│   ├── entries/            # Kindle 书架启动入口脚本
│   └── models/             # 全系列 Kindle 机型与 256MB/512MB/1GB 内存档位配置
├── installer/              # 书架一键安装/修复/卸载脚本与 KUAL 扩展定义
├── lab/                    # 底层实验区（如 Upstart 直启双系统实验）
└── docs/                   # 架构说明、使用指南与路线图
```

> **说明**：本公开仓库仅包含源码与脚本，不含任何预编译二进制（`host/bin/*`）、APK、内核模块、字体或系统镜像。

---

## 构建说明

完整构建需要上游 [VeraDroid](https://github.com/xyc0677/veradroid) 的 AOSP 7.1.1（`android-7.1.1_r61`）构建产物及宿主交叉编译工具链：

1. **构建 `MiniStub.apk`**：
   ```sh
   AOSP_DIR=/path/to/veradroid-aosp sh android/MiniStub/build.sh
   ```
2. **裁剪 Micro-AOSP Rootfs**（支持 `ARCH_VARIANT=a7|pw6|k49|a9`）：
   ```sh
   ARCH_VARIANT=a7 AOSP_DIR=/path/to/veradroid-aosp OUT_DIR=./out \
     sh builder/mk-mini-rootfs.sh
   ```
3. **打包三家族发布包与安装器**：
   ```sh
   RELEASES_DIR=/path/to/veradroid-releases OUT_DIR=./out \
     sh builder/pack-mini.sh 0.1.0
   ```

如需直接安装使用，请前往官方页面下载已构建好的安装包：[https://veradroid.wenjin.jp/mini](https://veradroid.wenjin.jp/mini)。

---

## 开源许可（License）

本项目自有源码采用 **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)** 开源许可发布，全文见 [`LICENSE`](LICENSE)，版权与免责声明见 [`NOTICE`](NOTICE)。

本项目为独立开源项目，与 Amazon（Kindle）、腾讯（微信读书）及 Véra 越狱项目无任何隶属、背书或赞助关系。本仓库不包含任何 Amazon 固件、闭源驱动或第三方 APK。

## 上游来源与第三方组件（Upstream & Third-Party）

VeraDroid Mini 衍生自 [VeraDroid](https://github.com/xyc0677/veradroid)，并集成或依赖 FBInk、slirp4netns、e2fsprogs、AOSP 7.1.1、Linux binder 驱动、glibc/libgcc、LXGW WenKai、Noto Sans CJK SC / Roboto、Mozilla CA 根证书与 KUAL 等优秀开源项目。完整清单、许可证与源码链接请见 [`THIRD_PARTY.md`](THIRD_PARTY.md)。

## 贡献者与致谢（Contributors）

感谢所有上游开发者、社区测试者、日志贡献者与支持者！特别感谢 [@shisandudetaipingyang](https://github.com/shisandudetaipingyang)（[veradroid-mini-kpw4](https://github.com/shisandudetaipingyang/veradroid-mini-kpw4) 单核低内存专项调优与 `#57` 掌阅墨水屏版研究）与 `@xLI4n`（`#55` 深度休眠续航修复）。完整致谢名单请见 [`CONTRIBUTORS.md`](CONTRIBUTORS.md)。

---

## 赞助支持 / Sponsor

如果这个项目对你有帮助，欢迎请作者喝杯咖啡，支持后续维护与新功能开发：

- **Stripe 全球聚合赞助**（支持微信支付 / 支付宝 / Apple Pay / 信用卡，自定义金额）：[点击赞助](https://donate.stripe.com/4gM28t88D9zY4pRgTy3ZK09?prefilled_email=pay%40wenjin.jp)
- **官网赞助与鸣谢墙**：[veradroid.wenjin.jp/sponsor](https://veradroid.wenjin.jp/sponsor)

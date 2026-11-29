# PRoot 源码获取要约（GPL-2.0 §3 合规）

## 这是什么

本应用（OrionekoX）分发了 PRoot 的预编译二进制：

```
flutter/android/app/src/main/jniLibs/arm64-v8a/libproot.so
flutter/android/app/src/main/jniLibs/arm64-v8a/libproot-loader.so
flutter/android/app/src/main/jniLibs/x86_64/libproot.so
flutter/android/app/src/main/jniLibs/x86_64/libproot-loader.so
```

PRoot 采用 **GNU General Public License v2.0 or later**（GPL-2.0-or-later）授权。
GPL-2.0 §3 规定：分发二进制时，必须满足以下三选一：

1. 附上完整的对应源码；或
2. 附上书面要约，承诺提供源码；或
3. 附上你收到源码时的那个要约（仅适用于非商业分发）

**本文件是第 2 种：书面要约。**

## 要约内容

**要约人**：OrionekoX 项目（GitHub: https://github.com/BlanCatOra/OrionekoX）

**要约标的**：本应用分发的 PRoot 二进制对应的完整源码，包括：

- PRoot 上游源码（对应版本见下）
- 本项目的构建配置（NDK 版本、编译参数、补丁）
- 本项目对 PRoot 做的全部修改（若有）

**获取方式**：在 https://github.com/BlanCatOra/OrionekoX/issues 开一个 issue，
标题写「PRoot source request」，留下联系方式。承诺在 **收到请求后 3 年内**、
**收取不超过实际分发成本的费用**（通常为 0，走 GitHub 传输）提供完整源码。

**有效期**：自本应用最后一次分发该二进制起 **3 年内**有效（GPL-2.0 §3b 要求）。

## 二进制来源

`libproot.so` 的字符串里含 `/data/data/com.termux/files/usr/libexec/proot/loader`，
说明它基于 **Termux 的 proot 移植**（https://github.com/termux/proot）。

上游版本线索（从 `.so` 里 `strings` 读出）：

```
5.1.107.102
PROOT_NO_MOUNTINFO
PROOT_DONT_POLLUTE_ROOTFS
./cli/proot.c:183
proot-shm-helper: listen
```

`5.1.107` 对应 Termux proot 的版本号（Termux 用 `<upstream>.<termux-revision>` 格式）。

**对应源码**：

- 上游：https://github.com/termux/proot
- 分支/标签：`v5.1.107`（若不存在，取最接近的 tag）
- 构建脚本：`tools/normalize-proot-dependencies.py`（本仓库）

## 为什么仓库里没有源码

PRoot 是 C 项目，需要 NDK 交叉编译。把完整源码树（约 3 MB，含 `src/` `cli/` `test/`）
放进 Android 仓库会让 APK 打包和 CI 变慢，而且大部分用户不需要。

GPL-2.0 §3 明确允许「书面要约」代替「附源码」，所以用这个方式。

## 如果你是想改 PRoot 的开发者

直接 clone 上游：

```bash
git clone https://github.com/termux/proot
cd proot
git checkout v5.1.107   # 或最接近的 tag
```

然后按 Termux 的 `README.md` 用 NDK 编译。本项目的 `libproot-loader.so` 是
Termux 的 loader 包装（`loader/loader.c`），编译方式相同。

## 相关文件

| 文件 | 内容 |
|---|---|
| [proot.txt](proot.txt) | GPL-2.0 全文 + PRoot 版权声明（372 行） |
| [GPL-2.0.txt](GPL-2.0.txt) | GPL-2.0 全文 |
| [proot-SOURCE-OFFER.md](proot-SOURCE-OFFER.md) | 本文件（源码要约） |
| [tools/normalize-proot-dependencies.py](../../../../../../../tools/normalize-proot-dependencies.py) | 本项目对 proot 依赖的规范化脚本 |

## 变更记录

- **2026-11-12**：创建本文件。之前只有 `proot.txt`（GPL 全文），没有源码或要约，
  不满足 GPL-2.0 §3。现在补上书面要约。

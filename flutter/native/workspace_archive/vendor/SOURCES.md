# 工作区归档读取库源码

`sources.tar.xz` 包含构建所用的源码、构建配置与上游许可。内容来自下列固定发行包。CMake 校验源码归档的 SHA-256 后在构建目录中解包，通过同一目标构建 Android 和 Linux 的 `liboxworkspacearchive.so`。

| 发行包 | 上游 SHA-256 |
| --- | --- |
| [libarchive-3.8.11.tar.xz](https://libarchive.org/downloads/libarchive-3.8.11.tar.xz) | `a3dc0872b1b39da34dc18ef1b944f0f11ffd37425d70ae04be679279f1cf43d2` |
| [xz-5.8.4.tar.xz](https://github.com/tukaani-project/xz/releases/download/v5.8.4/xz-5.8.4.tar.xz) | `4ce24038fd4221e0d13bc1a2de7a4db56e90b92b3bf75321f6c14be73f65de4b` |
| [bzip2-1.0.8.tar.gz](https://sourceware.org/pub/bzip2/bzip2-1.0.8.tar.gz) | `ab5a03176ee106d3f0fa90e381da478ddae405918153cca248e682cd0c4a2269` |

`libarchive-workspace-limits.patch` 增加解析元数据、字典、分卷及成员流的限制。`libarchive-workspace-integration.patch` 接入同一构建生成的 liblzma 与 bzip2，并保留链接成员的正文长度供调用方提前计入解压额度。Android 和 Linux 的发行包携带上游许可与源文件作者声明。 [授权文本](../attribution/licenses/)

使用 Python 3.12 或以上版本，把三个原始发行包放进同一目录，再从仓库根目录运行以下命令。脚本校验上游摘要，选取库构建所需文件，并将补丁应用于归档内的源码。CMake 使用 `CMakeLists.txt` 里固定的本地归档摘要。

```sh
python3 flutter/native/workspace_archive/vendor/prepare_sources.py \
  /path/to/upstream-releases /path/to/rebuilt-sources.tar.xz
sha256sum flutter/native/workspace_archive/vendor/sources.tar.xz /path/to/rebuilt-sources.tar.xz
```

Linux 可单独编译原生库。完整桌面构建会把同名库放入 bundle 的 `lib/`。

```sh
cmake -S flutter/native/workspace_archive -B /path/to/archive-build
cmake --build /path/to/archive-build --target oxworkspacearchive
```

归档回归中，`symbolic-link.7z` 包含一个名为 `shortcut`、正文为 `target.txt` 的合成链接成员。`compressed.rar` 来自 libarchive 3.8.11 的 `test_read_format_rar5_compressed.rar.uu`。 [上游夹具](https://github.com/libarchive/libarchive/blob/v3.8.11/libarchive/test/test_read_format_rar5_compressed.rar.uu)

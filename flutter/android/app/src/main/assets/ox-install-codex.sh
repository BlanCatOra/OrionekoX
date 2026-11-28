#!/bin/sh
set -eu

fail() {
    printf '安装未完成。%s\n' "$*" >&2
    exit 1
}

version=0.172.0
# https://github.com/openai/codex/releases/tag/rust-v0.172.0
# SHA-256 来自该版本的 codex-package_SHA256SUMS。
architecture=$(dpkg --print-architecture) || fail '无法读取 Ubuntu 架构。'
case "$architecture" in
    arm64)
        target=aarch64-unknown-linux-musl
        digest=faf17b8071927f33346a805dc8cb45de4e08c0d75cf0e5e68cecddca28b8861e
        ;;
    amd64)
        target=x86_64-unknown-linux-musl
        digest=63e3b00065ed7f62166d0522e17f663cb866a31d80d03e63365482ed34a1d991
        ;;
    *) fail "当前 Ubuntu 架构 $architecture 没有对应的 Codex 安装包。" ;;
esac

store="$HOME/.local/share/orionekox/codex"
bin_dir="$HOME/.local/bin"
launcher="$bin_dir/codex"
mkdir -p -- "$store" || fail '无法创建 Codex 安装目录。'
exec 9>>"$store/install.lock"
flock -n -E 75 9 || {
    if [ "$?" -eq 75 ]; then
        fail '另一个 Ubuntu 终端正在安装。请在原标签查看进度。'
    fi
    fail '无法锁定 Codex 安装目录。'
}

python_version() {
    command python3 -I -c 'import asyncio, http.server, ssl, sys; print(sys.version.split()[0])'
}

ready() {
    printf '\nPython %s\n' "$python"
    printf '已就绪。返回「Ubuntu 容器」，点「检测 CLI」后可打开或登录 Codex。\n'
}

use_existing_codex() {
    printf '沿用现有 Codex %s\n' "$1"
    command codex --version || fail '现有 Codex 无法运行。请在 Ubuntu 终端检查该命令。'
    ready
}

existing_codex=$(command -v codex || :)
if [ -z "$existing_codex" ] && { [ -e "$launcher" ] || [ -L "$launcher" ]; }; then
    fail "$launcher 已存在。请在 Ubuntu 终端检查该文件。"
fi

set --
if ! python_version >/dev/null 2>&1; then
    set -- python3
fi
if [ -z "$existing_codex" ] &&
    { ! command -v curl >/dev/null || [ ! -r /etc/ssl/certs/ca-certificates.crt ]; }; then
    set -- "$@" curl ca-certificates
fi
if [ "$#" -gt 0 ]; then
    printf '正在通过 Ubuntu 软件源安装 %s。\n' "$*"
    apt-get -o Acquire::Retries=1 update &&
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
            --no-upgrade --no-remove -o Dpkg::Options::=--force-confold "$@" ||
        fail 'Ubuntu 依赖安装失败。请检查上方的软件源或 dpkg 错误后重试。'
fi
python=$(python_version) || fail 'Python 3 无法运行。请在 Ubuntu 终端检查 python3。'
if [ -n "$existing_codex" ]; then
    use_existing_codex "$existing_codex"
    exit 0
fi

stage=''
cleanup() {
    [ -n "$stage" ] || return 0
    # 发布入口之后，即使安装进程收到信号也保留完整归档内容。
    if [ "$(readlink -- "$launcher" 2>/dev/null || :)" != "$stage/bin/codex" ]; then
        rm -rf -- "$stage"
    fi
}
cancel() {
    printf '\n安装已中断。可从「Ubuntu 容器」重新开始。\n' >&2
    exit "$1"
}
trap cleanup EXIT
trap 'cancel 129' HUP
trap 'cancel 130' INT
trap 'cancel 143' TERM

# 手动结束 PTY 时清理可能来不及执行。持有安装锁后移除留下的暂存目录。
for previous in "$store/$version-$target."??????; do
    if [ ! -L "$previous" ] && [ -f "$previous/.orionekox-installing" ]; then
        rm -rf -- "$previous"
    fi
done
stage=$(mktemp -d -- "$store/$version-$target.XXXXXX") || fail '无法创建安装暂存目录。'
touch -- "$stage/.orionekox-installing"
asset="codex-package-$target.tar.gz"
archive="$stage/$asset"
download() {
    curl --fail --location --show-error --progress-bar \
        --proto '=https' --proto-redir '=https' --connect-timeout 15 --speed-time 30 --speed-limit 1024 \
        --output "$archive" "$1"
}
printf '正在下载 Codex CLI %s（%s）。\n' "$version" "$architecture"
if ! download "https://releases.openai.com/codex/releases/$version/$asset"; then
    printf '\n正在从 GitHub 官方发行页下载。\n'
    download "https://github.com/openai/codex/releases/download/rust-v$version/$asset" ||
        fail '无法下载 Codex。请检查网络后重试。'
fi

printf '\n正在校验 Codex 的 SHA-256。\n'
(
    cd -- "$stage" && printf '%s  %s\n' "$digest" "$asset" | sha256sum --check --status
) || fail 'Codex 归档的 SHA-256 校验失败。请重新下载。'
printf '正在解压已校验的 Codex 归档。\n'
tar -xzf "$archive" -C "$stage" --no-same-owner || fail '无法解压 Codex。请检查磁盘空间后重试。'
rm -- "$archive"
for binary in bin/codex bin/codex-code-mode-host bin/codex-exec-server codex-path/rg codex-resources/bwrap; do
    [ -x "$stage/$binary" ] || fail "Codex 归档缺少可执行文件 $binary。"
done
codex_version=$("$stage/bin/codex" --version) || fail '此容器未能启动 Codex。'
[ "$codex_version" = "codex-cli $version" ] || fail 'Codex 版本与归档不符。'

if existing_codex=$(command -v codex); then
    use_existing_codex "$existing_codex"
    exit 0
fi
mkdir -p -- "$bin_dir" || fail '无法创建 Codex 命令目录。'
ln -sT -- "$stage/bin/codex" "$launcher" || fail "无法创建 $launcher。请在 Ubuntu 终端检查该路径。"
rm -- "$stage/.orionekox-installing"
printf '已安装 %s\n' "$codex_version"
ready

set -eu

fail() {
    printf '安装未完成。%s\n' "$*" >&2
    exit 1
}

architecture=$(dpkg --print-architecture) || fail '无法读取 Ubuntu 架构。'
fallback_url=''
select_package "$architecture" || fail "当前 Ubuntu 架构 $architecture 没有对应的 $cli_name 安装包。"

install_root="$HOME/.local/share/orionekox"
store="$install_root/$cli"
bin_dir="$HOME/.local/bin"
launcher="$bin_dir/$cli"
mkdir -p -- "$store" || fail "无法创建 $cli_name 安装目录。"
exec 9>>"$install_root/install.lock"
flock -n -E 75 9 || {
    if [ "$?" -eq 75 ]; then
        fail '另一个 Ubuntu 终端正在安装。请在原标签查看进度。'
    fi
    fail '无法锁定 CLI 安装目录。'
}

python_version() {
    command python3 -I -c 'import asyncio, http.server, ssl, sys; print(sys.version.split()[0])'
}

ready() {
    if [ "$cli" = claude ]; then
        install_claude_sdk
    fi
    printf '\nPython %s\n' "$python"
    printf '已就绪。返回「Ubuntu 容器」打开 %s。\n' "$cli_name"
}

use_existing_cli() {
    printf '沿用现有 %s %s\n' "$cli_name" "$1"
    command "$cli" --version || fail "现有 $cli_name 无法运行。请在 Ubuntu 终端检查该命令。"
    ready
}

existing_cli=$(command -v "$cli" || :)
if [ -z "$existing_cli" ] && { [ -e "$launcher" ] || [ -L "$launcher" ]; }; then
    fail "$launcher 已存在。请在 Ubuntu 终端检查该文件。"
fi

set --
if ! python_version >/dev/null 2>&1; then
    set -- python3
fi
requires_download=false
if [ -z "$existing_cli" ]; then
    requires_download=true
fi
if [ "$cli" = claude ] && ! claude_sdk_version "$claude_site" >/dev/null 2>&1; then
    requires_download=true
    if ! command python3 -I -m ensurepip --version >/dev/null 2>&1; then
        set -- "$@" python3-venv
    fi
fi
if [ "$requires_download" = true ] &&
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

stage=''
sdk_stage=''
cleanup() {
    if [ -n "$sdk_stage" ]; then
        rm -rf -- "$sdk_stage"
    fi
    [ -n "$stage" ] || return 0
    # 发布入口之后，保留已核验且可运行的制品。
    if [ "$(readlink -- "$launcher" 2>/dev/null || :)" != "$stage/$binary" ]; then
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

fetch_file() {
    curl --fail --location --show-error --progress-bar \
        --proto '=https' --proto-redir '=https' --connect-timeout 15 --speed-time 30 --speed-limit 1024 \
        --output "$2" "$1"
}

download_verified() {
    printf '正在下载 %s。\n' "$1"
    if ! fetch_file "$4" "$2"; then
        [ -n "${5:-}" ] || fail "无法下载 $1。请检查网络后重试。"
        printf '\n正在从备用发行地址下载。\n'
        fetch_file "$5" "$2" || fail "无法下载 $1。请检查网络后重试。"
    fi
    printf '\n正在校验 %s 的 SHA-256。\n' "$1"
    printf '%s  %s\n' "$3" "$2" | sha256sum --check --status ||
        fail "$1 的 SHA-256 校验失败。请重新下载。"
}

if [ -n "$existing_cli" ]; then
    use_existing_cli "$existing_cli"
    exit 0
fi

for previous in "$store/$version-$target."??????; do
    if [ ! -L "$previous" ] && [ -f "$previous/.orionekox-installing" ]; then
        rm -rf -- "$previous"
    fi
done
stage=$(mktemp -d -- "$store/$version-$target.XXXXXX") || fail '无法创建安装暂存目录。'
touch -- "$stage/.orionekox-installing"

archive="$stage/$asset"
download_verified "$cli_name $version（$architecture）" "$archive" "$digest" "$url" "$fallback_url"
printf '正在准备已校验的 %s。\n' "$cli_name"
unpack_package "$archive" "$stage" || fail "无法准备 $cli_name。请检查磁盘空间和上方的错误提示。"
rm -f -- "$archive"
[ -x "$stage/$binary" ] || fail "$cli_name 发行包缺少可执行文件 $binary。"
installed_version=$("$stage/$binary" --version) || fail "此容器未能启动 $cli_name。"
match_version "$installed_version" || fail "$cli_name 版本与发行包不符。"

if existing_cli=$(command -v "$cli"); then
    use_existing_cli "$existing_cli"
    exit 0
fi
mkdir -p -- "$bin_dir" || fail "无法创建 $cli_name 命令目录。"
ln -sT -- "$stage/$binary" "$launcher" || fail "无法创建 $launcher。请在 Ubuntu 终端检查该路径。"
rm -- "$stage/.orionekox-installing"
printf '已安装 %s\n' "$installed_version"
ready

#!/bin/sh

cli=claude
cli_name='Claude Code'
version=2.1.325
sdk_version=0.2.189
claude_site="$HOME/.orionekox-harness/claude-site"

select_package() {
    # SHA-256 来自 Anthropic 签名的 2.1.325 发行清单。
    # https://downloads.claude.ai/claude-code-releases/2.1.325/manifest.json
    case "$1" in
        arm64)
            target=linux-arm64
            digest=7b6e484b1989a5a14a4b354709ccc8672518a3ec5b9ccd7981fc6254327fde67
            ;;
        amd64)
            target=linux-x64
            digest=0dc4f4a9a165fc60746d7ae8489712e5fc352f1e7ad4eb22e7141bd0812eb0cf
            ;;
        *) return 1 ;;
    esac
    url="https://downloads.claude.ai/claude-code-releases/$version/$target/claude"
    fallback_url=''
    asset="claude-$version-$target"
    binary=bin/claude
}

unpack_package() {
    mkdir -p -- "$2/bin" &&
        chmod 0755 -- "$1" &&
        mv -T -- "$1" "$2/$binary"
}

match_version() {
    [ "$1" = "$version ($cli_name)" ]
}

claude_sdk_version() {
    command python3 - "$1" <<'PY'
import sys
from importlib.metadata import version

sys.path.insert(0, sys.argv[1])
from claude_agent_sdk import get_session_messages_from_store, project_key_for_directory

print(version("claude-agent-sdk"))
PY
}

install_claude_sdk() {
    for previous in "$store/sdk-$sdk_version."??????; do
        if [ ! -L "$previous" ] && [ -f "$previous/.orionekox-installing" ]; then
            rm -rf -- "$previous"
        fi
    done
    if installed_sdk=$(claude_sdk_version "$claude_site" 2>/dev/null); then
        printf '已具备 Claude Code 会话组件（SDK %s）。\n' "$installed_sdk"
        return
    fi

    sdk_stage=$(mktemp -d -- "$store/sdk-$sdk_version.XXXXXX") ||
        fail '无法创建 Claude Code 会话组件的暂存目录。'
    touch -- "$sdk_stage/.orionekox-installing"
    sdk_archive="$sdk_stage/claude_agent_sdk-$sdk_version.tar.gz"
    # PyPI 的源码包只包含 SDK。平台 wheel 还包含一份 CLI。
    # https://pypi.org/project/claude-agent-sdk/0.2.189/#files
    download_verified "Claude Agent SDK $sdk_version" "$sdk_archive" \
        1d859a142ee6cd97aef972215ed7ab5c09f623018194a6577c7dafbbfa481216 \
        "https://files.pythonhosted.org/packages/d7/94/5c0006e4bb700b117764581d288e25e5b7beb9937b4d8a730b117251307f/claude_agent_sdk-$sdk_version.tar.gz"

    printf '正在安装 Claude Code 会话组件。\n'
    command python3 -I -m venv "$sdk_stage/venv" &&
        PIP_CONFIG_FILE=/dev/null "$sdk_stage/venv/bin/python3" -I -m pip --isolated install \
            --index-url https://pypi.org/simple --only-binary=:all: \
            --no-input --no-cache-dir --disable-pip-version-check --retries 1 \
            --target "$sdk_stage/site" "$sdk_archive" ||
        fail 'Claude Code 会话组件安装失败。请检查上方错误，再从「Ubuntu 容器」重试。'
    [ "$(claude_sdk_version "$sdk_stage/site")" = "$sdk_version" ] ||
        fail 'Python 无法加载已下载的 Claude Code 会话组件。请检查上方错误后重试。'

    mkdir -p -- "${claude_site%/*}" ||
        fail '无法创建 Harness 运行目录。'
    if [ -e "$claude_site" ] || [ -L "$claude_site" ]; then
        mv -T -- "$claude_site" "$sdk_stage/previous" ||
            fail '无法更新 Claude Code 会话组件目录。'
    fi
    if ! mv -T -- "$sdk_stage/site" "$claude_site"; then
        if [ -e "$sdk_stage/previous" ] || [ -L "$sdk_stage/previous" ]; then
            mv -T -- "$sdk_stage/previous" "$claude_site" || :
        fi
        fail '无法保存 Claude Code 会话组件。请检查磁盘空间后重试。'
    fi
    printf '已安装 Claude Code 会话组件（SDK %s）。\n' "$sdk_version"
}

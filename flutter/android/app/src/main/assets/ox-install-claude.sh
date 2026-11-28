#!/bin/sh

cli=claude
cli_name='Claude Code'
version=2.1.325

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

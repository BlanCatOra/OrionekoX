cli=codex
cli_name=Codex
version=0.172.0

# https://github.com/openai/codex/releases/tag/rust-v0.172.0
# SHA-256 来自该版本的 codex-package_SHA256SUMS。
select_package() {
    case "$1" in
        arm64)
            target=aarch64-unknown-linux-musl
            digest=faf17b8071927f33346a805dc8cb45de4e08c0d75cf0e5e68cecddca28b8861e
            ;;
        amd64)
            target=x86_64-unknown-linux-musl
            digest=63e3b00065ed7f62166d0522e17f663cb866a31d80d03e63365482ed34a1d991
            ;;
        *) return 1 ;;
    esac
    asset="codex-package-$target.tar.gz"
    url="https://releases.openai.com/codex/releases/$version/$asset"
    fallback_url="https://github.com/openai/codex/releases/download/rust-v$version/$asset"
    binary=bin/codex
}

unpack_package() {
    tar -xzf "$1" -C "$2" --no-same-owner || return 1
    for component in bin/codex-code-mode-host bin/codex-exec-server codex-path/rg codex-resources/bwrap; do
        [ -x "$2/$component" ] || fail "Codex 归档缺少可执行文件 $component。"
    done
}

match_version() {
    [ "$1" = "codex-cli $version" ]
}

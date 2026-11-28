cli=agy
cli_name=Antigravity
version=1.5.18

# SHA-256 对应 Antigravity 官方发行附件，Google Storage 归档的摘要相同。
# https://github.com/google-antigravity/antigravity-cli/releases/expanded_assets/1.5.18
select_package() {
    case "$1" in
        arm64)
            target=linux-arm
            asset=cli_linux_arm64.tar.gz
            digest=97799abac91ba0b29b77598b62f903b866461da17680263a182fef2cb796ab0d
            ;;
        amd64)
            target=linux-x64
            asset=cli_linux_x64.tar.gz
            digest=a4960723ed9cf5b5ac72ed541db8df4d62741795261eb93a4681006ccb23d5ad
            ;;
        *) return 1 ;;
    esac
    url="https://storage.googleapis.com/antigravity-public/antigravity-cli/$version-6386224290725888/$target/$asset"
    fallback_url="https://github.com/google-antigravity/antigravity-cli/releases/download/$version/agy_$asset"
    binary=bin/agy
}

unpack_package() {
    mkdir -p -- "$2/bin" &&
        tar -xzf "$1" -C "$2/bin" --no-same-owner -- antigravity &&
        mv -T -- "$2/bin/antigravity" "$2/$binary"
}

match_version() {
    [ "$1" = "$version" ]
}

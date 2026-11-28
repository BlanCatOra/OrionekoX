cli=opencode
cli_name=OpenCode
version=2.4.1

# SHA-256 来自本版本的官方 SHA256SUMS。
# https://github.com/anomalyco/opencode/releases/tag/v2.4.1
select_package() {
    case "$1" in
        arm64)
            target=linux-arm64
            digest=cb28cf94541aeb62a4b2ea5997a99b5dd6bae595a772f36fbe279299f2032a4f
            ;;
        amd64)
            target=linux-x64-baseline
            digest=9ddd18e3faf64eaeccf6a0fcbc96a5c7a14520ae5fd5b61e5be51d894f478b47
            ;;
        *) return 1 ;;
    esac
    asset="opencode-$target.tar.gz"
    url="https://github.com/anomalyco/opencode/releases/download/v$version/$asset"
    fallback_url=''
    binary=opencode
}

unpack_package() {
    tar -xzf "$1" -C "$2" --no-same-owner -- "$binary"
}

match_version() {
    [ "$1" = "opencode v$version" ]
}

#!/bin/sh

cli=grok
cli_name='Grok Build'
version=1.0.89

select_package() {
    # 发布路径见 https://x.ai/cli/install.sh 。
    # SHA-256 按该版本的 x.ai 与官方 GCS 制品核对后固定。
    case "$1" in
        amd64)
            target=linux-x86_64
            digest=404456474906572060fa36745266caf1e967e9084e656da9572b42d35febf342
            ;;
        arm64)
            target=linux-aarch64
            digest=20496afea9dcec8ff1a3e3742a2966980888770d4ee845f80e5f0e5db56acb8b
            ;;
        *) return 1 ;;
    esac
    binary=bin/grok
    asset="grok-$version-$target.gz"
    url="https://x.ai/cli/$asset"
    fallback_url="https://storage.googleapis.com/grok-build-public-artifacts/cli/$asset"
}

unpack_package() {
    mkdir -p -- "$2/bin" &&
        gzip -dc -- "$1" > "$2/$binary" &&
        chmod 0755 -- "$2/$binary"
}

match_version() {
    [ "$1" = "grok $version (28be5bb1bf65)" ]
}

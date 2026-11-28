#!/bin/sh

cli=pi
cli_name=Pi
version=1.6.1
node_version=22.23.5

select_package() {
    # https://nodejs.org/dist/v22.23.5/SHASUMS256.txt
    case "$1" in
        amd64)
            target=linux-x64
            node_digest=c54118104acc524633b5abe106bbf44a53126ec8b4e5fa105cb92b5d7de8a1a1
            ;;
        arm64)
            target=linux-arm64
            node_digest=8bd3dc69eee8f3f226315a80d7d1d4faccf217a4c8fae500168ac2e38f3bdba3
            ;;
        *) return 1 ;;
    esac
    # https://github.com/earendil-works/pi/releases/download/v1.6.1/SHA256SUMS
    pi_release="https://github.com/earendil-works/pi/releases/download/v$version"
    asset=pi-coding-agent-install-package.json
    url="$pi_release/$asset"
    digest=c7edca0f48d8f3eeeee33db442190099122a4c4b28c4e2b29eb96c5fdbedabe5
    fallback_url=''
    binary=bin/pi
}

complete_pi_lock() {
    # 官方锁文件生成时尚未填入 Pi 自身八个包的摘要。此处补入 npm 发行包的 SHA-512。
    python3 -I - "$1" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
lock = json.loads(path.read_text(encoding="utf-8"))
packages = lock["packages"]
pi_integrities = {
    "pi-agent-core": "1pkZKTaO1sSY0xVw/W45ULLQRg0rOOt6oJdeTG06upAeIq1UGHA0o+MR9UN6efPi7yW48uVinlFId7fwQilxvg==",
    "pi-ai": "EyorgVyA2s4MxNl7YOapzOpdxrc8HUgxHEIOo8QRMK35P7PCOsSiWzMLf6ixKl3/obkg7I3wGJWHq+FdbUz43g==",
    "pi-codemode": "xogcFe38Ek/9cabCz6sP52FjUKtuNDwLmqeM1aQiwOF5rg7jZ//FRpnMeYyhvRyod2UYhhf/ojfg6rRdXi0peQ==",
    "pi-coding-agent": "+VSb95N4PB+G7TLceg7wkbJT31BEeIBnUT9500g9a1rOsCx78CUw1YFGtLcRhS6jj8pdfm0fFwrakrMLu6lVAQ==",
    "pi-mcp": "qGdAuqMsXjvOURevlc5alxPO1tRthTumFiSHU+QtNfCQpFIEMaec3RZC3mdjqLxRTKHjPBkJXzYPBGdB8bf1Zg==",
    "pi-schema": "Q/6W4IiDdIQUochCuvXFpglTByNTFTuMYvMqXjcRiOnxOl/3mQYLAZpZTpBSRWiS4WgeV7NyH/8dQp6ipYZeNg==",
    "pi-telemetry": "3gyjVQlVrPwEq7ZCea8++prMwUkuNXM3v/mzTJ9knJAhqrYLxSVAjYzA1iC3KLq8ismmSQIcnFp++qTwQwNToA==",
    "pi-tui": "6WQPbhuoQKCIiu5Jp4S/cFdeqdm4SbAXlgCytsY/4ycR1sqHY4nB8xPTfGUucn61hVnN7hkOzI1CWNmE8UDQ3A==",
}
for name, digest in pi_integrities.items():
    packages[f"node_modules/@earendil-works/{name}"]["integrity"] = f"sha512-{digest}"
for name, package in packages.items():
    if name and (not package.get("resolved", "").startswith("https://registry.npmjs.org/")
                 or not package.get("integrity", "").startswith("sha512-")):
        raise SystemExit(f"Pi 锁文件中的包 {name} 缺少官方发行地址或 SHA-512。")
path.write_text(json.dumps(lock, indent=2) + "\n", encoding="utf-8")
PY
}

unpack_package() {
    node_asset="node-v$node_version-$target.tar.gz"
    mkdir -p -- "$2/app" "$2/bin" "$2/node" || return 1
    cp -- "$1" "$2/app/package.json" || return 1
    download_verified 'Pi 依赖锁文件' "$2/app/package-lock.json" \
        fd07d62d5a6b160757b66b100f61f09f9db39473b5186537851c141b05b34efd \
        "$pi_release/pi-coding-agent-install-package-lock.json" || return 1
    complete_pi_lock "$2/app/package-lock.json" || return 1

    download_verified "Node.js $node_version" "$2/$node_asset" "$node_digest" \
        "https://nodejs.org/dist/v$node_version/$node_asset" || return 1
    tar -xzf "$2/$node_asset" -C "$2/node" --no-same-owner --strip-components=1 || return 1
    rm -- "$2/$node_asset" || return 1

    printf '正在安装 Pi %s 的锁定依赖。\n' "$version"
    env -u NODE_OPTIONS -u NODE_PATH "$2/node/bin/node" \
        "$2/node/lib/node_modules/npm/bin/npm-cli.js" ci --prefix "$2/app" \
        --ignore-scripts --omit=dev --include=optional --no-audit --no-fund \
        --registry=https://registry.npmjs.org --replace-registry-host=never \
        --cache "$2/npm-cache" --no-update-notifier || return 1
    rm -rf -- "$2/npm-cache" || return 1

    cat > "$2/$binary" <<'SH' || return 1
#!/bin/sh
pi_binary=$(readlink -f -- "$0") || exit 1
pi_root=${pi_binary%/bin/pi}
export PATH="$pi_root/node/bin${PATH:+:$PATH}"
exec "$pi_root/node/bin/node" "$pi_root/app/node_modules/@earendil-works/pi-coding-agent/dist/bundle/cli.js" "$@"
SH
    chmod 0755 -- "$2/$binary"
}

match_version() {
    [ "$1" = "$version" ]
}

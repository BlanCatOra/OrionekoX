#!/bin/sh
set -eu

id=io.github.blancatora.orionekox
source_dir=$(CDPATH= cd -P -- "$(dirname -- "$0")" && pwd)
case ${XDG_DATA_HOME:-} in
  /*) data_home=$XDG_DATA_HOME ;;
  *) data_home=$HOME/.local/share ;;
esac
root=$data_home/orionekox-desktop
icons=$data_home/icons/hicolor/scalable/apps
apps=$data_home/applications
command_dir=$HOME/.local/bin
command_link=$command_dir/ox
command_target=$root/bundle/ox

check_bundle() {
  for required in orionekox orionekox-host ox libexec/ox-harness-bridge.py libexec/ox-cli.py \
      libexec/ox_backends.py libexec/ox_backend_install.py libexec/ox_native_profiles.py \
      libexec/ox_model_gateway.py libexec/ox_gateway_credentials.py libexec/ox_gateway_protocol.py \
      libexec/ox_gateway_replay.py libexec/ox_tui.py \
      libexec/vendor/tomli/__init__.py libexec/vendor/tomli/_parser.py libexec/vendor/tomli/_re.py \
      libexec/vendor/tomli/_types.py libexec/vendor/tomli/LICENSE \
      data/icudtl.dat data/flutter_assets/AssetManifest.bin lib/libapp.so lib/libflutter_linux_gtk.so \
      "share/applications/$id.desktop" "share/icons/hicolor/scalable/apps/$id.svg"; do
    if [ ! -f "$1/$required" ] || [ ! -s "$1/$required" ]; then
      printf 'Incomplete OrionekoX package: %s\n' "$required" >&2
      return 2
    fi
  done
  for entry in orionekox orionekox-host ox; do
    if [ ! -x "$1/$entry" ]; then
      printf 'Missing executable permission: %s\n' "$entry" >&2
      return 2
    fi
  done
}

previous=
if [ -L "$root/bundle" ]; then
  previous=$(readlink -- "$root/bundle")
fi
case $previous in
  */*) previous= ;;
  build.????????) ;;
  *) previous= ;;
esac

if [ "${1:-}" = --uninstall ]; then
  if [ -f "$source_dir/libexec/ox-cli.py" ] && command -v python3 >/dev/null 2>&1; then
    python3 -I "$source_dir/libexec/ox-cli.py" --shell-paths remove
  fi
  if [ "$(readlink -- "$command_link" 2>/dev/null || true)" = "$command_target" ]; then
    rm -- "$command_link"
  fi
  if [ -n "$previous" ] && [ -x "$root/$previous/install-desktop.sh" ] && [ -f "$root/$previous/share/applications/$id.desktop" ]; then
    rm -- "$root/bundle"
    rm -rf -- "$root/$previous"
    rm -f -- "$apps/$id.desktop" "$icons/$id.svg"
  fi
  printf '%s\n' 'OrionekoX command and application entry removed.'
  exit 0
fi
if [ "$#" -ne 0 ]; then
  printf '%s\n' 'Usage: ./install-desktop.sh [--uninstall]' >&2
  exit 2
fi
check_bundle "$source_dir"
mkdir -p -- "$root" "$icons" "$apps"

if [ -e "$root/bundle" ] && [ ! -L "$root/bundle" ]; then
  printf 'Installation directory is already in use: %s\n' "$root/bundle" >&2
  exit 1
fi

work=$(mktemp -d -- "$root/.install.XXXXXXXX")
release=build.${work##*.}
staged=
cleanup() {
  rm -rf -- "$work"
  if [ -n "$staged" ] && [ "$(readlink -- "$root/bundle" 2>/dev/null || true)" != "$release" ]; then
    rm -rf -- "$root/$release"
  fi
}
trap cleanup EXIT
mkdir -- "$work/bundle"
for file in orionekox orionekox-host ox data lib libexec share install-desktop.sh; do
  cp -a -- "$source_dir/$file" "$work/bundle/"
done
check_bundle "$work/bundle"

# The Exec argument is quoted first for the launcher and then for the key file.
exec_path=$(printf '%s' "$root/bundle/orionekox" | sed -z 's/[\\"$`]/\\&/g; s/\\/\\\\/g; s/%/%%/g; s/\n/\\n/g; s/\r/\\r/g; s/\t/\\t/g')
while IFS= read -r line; do
  case $line in
    Exec=*) printf 'Exec=/usr/bin/env "%s" %%F\n' "$exec_path" ;;
    *) printf '%s\n' "$line" ;;
  esac
done < "$work/bundle/share/applications/$id.desktop" > "$work/$id.desktop"
cp -- "$work/bundle/share/icons/hicolor/scalable/apps/$id.svg" "$work/$id.svg"

# Publish the complete payload in one rename, including when updating a running launcher.
ln -s -- "$release" "$work/current"
mv -T -- "$work/bundle" "$root/$release"
staged=1
mv -fT -- "$work/$id.svg" "$icons/$id.svg"
mv -fT -- "$work/$id.desktop" "$apps/$id.desktop"
touch -- "$data_home/icons/hicolor"
mv -fT -- "$work/current" "$root/bundle"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$apps" || printf '%s\n' 'Could not refresh the desktop menu cache.' >&2
fi
if [ -n "$previous" ] && [ -x "$root/$previous/install-desktop.sh" ] && [ -f "$root/$previous/share/applications/$id.desktop" ]; then
  rm -rf -- "$root/$previous"
fi
printf 'Installed OrionekoX: %s\n' "$root/bundle"
if [ "$(readlink -- "$command_link" 2>/dev/null || true)" != "$command_target" ]; then
  mkdir -p -- "$command_dir"
  if ! ln -sT -- "$command_target" "$command_link" 2>/dev/null; then
    printf 'Existing command retained. Open Ox at: %s\n' "$command_target" >&2
    exit 0
  fi
fi
case :$PATH: in
  *":$command_dir:"*) printf '%s\n' 'Run ox doctor in a new terminal.' ;;
  *)
    if command -v python3 >/dev/null 2>&1 &&
       python3 -I "$root/bundle/libexec/ox-cli.py" --shell-paths install; then
      printf '%s\n' 'Ox registered. Run ox doctor in a new terminal.'
    else
      printf 'Add %s to PATH, then run ox doctor in a new terminal.\n' "$command_dir"
    fi ;;
esac

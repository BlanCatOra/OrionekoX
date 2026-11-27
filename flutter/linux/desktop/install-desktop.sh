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
mkdir -p -- "$root" "$icons" "$apps"

if [ -e "$root/bundle" ] && [ ! -L "$root/bundle" ]; then
  printf 'Installation directory is already in use: %s\n' "$root/bundle" >&2
  exit 1
fi

work=$(mktemp -d -- "$root/.install.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -- "$work/bundle"
for file in orionekox orionekox-host data lib libexec share install-desktop.sh; do
  cp -a -- "$source_dir/$file" "$work/bundle/"
done

# The Exec argument is quoted first for the launcher and then for the key file.
exec_path=$(printf '%s' "$root/bundle/orionekox" | sed -z 's/[\\"$`]/\\&/g; s/\\/\\\\/g; s/%/%%/g; s/\n/\\n/g; s/\r/\\r/g; s/\t/\\t/g')
while IFS= read -r line; do
  case $line in
    Exec=*) printf 'Exec=/usr/bin/env "%s" %%F\n' "$exec_path" ;;
    *) printf '%s\n' "$line" ;;
  esac
done < "$work/bundle/share/applications/$id.desktop" > "$work/$id.desktop"
cp -- "$work/bundle/share/icons/hicolor/scalable/apps/$id.svg" "$work/$id.svg"

previous=
if [ -L "$root/bundle" ]; then
  previous=$(readlink -- "$root/bundle")
fi
case $previous in
  */*) previous= ;;
  build.????????) ;;
  *) previous= ;;
esac

# Publish the complete payload in one rename, including when updating a running launcher.
release=build.${work##*.}
ln -s -- "$release" "$work/current"
mv -T -- "$work/bundle" "$root/$release"
mv -fT -- "$work/current" "$root/bundle"
mv -fT -- "$work/$id.svg" "$icons/$id.svg"
mv -fT -- "$work/$id.desktop" "$apps/$id.desktop"
touch -- "$data_home/icons/hicolor"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$apps"
fi
if [ -n "$previous" ] && [ -x "$root/$previous/install-desktop.sh" ] && [ -f "$root/$previous/share/applications/$id.desktop" ]; then
  rm -rf -- "$root/$previous"
fi
printf 'Installed OrionekoX: %s\n' "$root/bundle"

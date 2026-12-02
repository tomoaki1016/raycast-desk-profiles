#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "$0")" && pwd)
install_dir=${1:-"$HOME/.config/raycast/window-layout"}

mkdir -p "$install_dir/bin" "$install_dir/commands"
build_dir=$(mktemp -d "$install_dir/.build.XXXXXXXX")
trap 'rm -rf -- "$build_dir"' EXIT

xcrun swiftc -O -module-cache-path "$build_dir/module-cache" \
    "$source_dir/Layout.swift" "$source_dir/main.swift" \
    -o "$build_dir/window-layout"

target="$install_dir/bin/window-layout"
if [[ ! -x "$target" ]] || ! cmp -s "$build_dir/window-layout" "$target"; then
    mv -f -- "$build_dir/window-layout" "$target"
fi
for source in "$source_dir"/commands/*.sh; do
    name=${source##*/}
    target="$install_dir/commands/$name"
    if [[ ! -x "$target" ]] || ! cmp -s "$source" "$target"; then
        install -m 755 "$source" "$build_dir/$name"
        mv -f -- "$build_dir/$name" "$target"
    fi
done

printf 'Raycast の Script Directory: %s\n' "$install_dir/commands"

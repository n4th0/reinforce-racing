#!/bin/sh
printf '\033c\033]0;%s\a' KartMapas
base_path="$(dirname "$(realpath "$0")")"
"$base_path/ice-v2.x86_64" "$@"

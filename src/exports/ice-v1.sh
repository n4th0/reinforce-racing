#!/bin/sh
printf '\033c\033]0;%s\a' KartMapas
base_path="$(dirname "$(realpath "$0")")"
"$base_path/ice-v1.x86_64" "$@"

#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

missing=()
command -v node >/dev/null || missing+=(nodejs)
command -v ffmpeg >/dev/null || missing+=(ffmpeg)
command -v curl >/dev/null || missing+=(curl)
if (( ${#missing[@]} )); then
    pkg install -y "${missing[@]}"
fi

chmod +x ./asr
if (( $# == 0 )); then
    set -- zh en
fi
./asr --download -- "$@"

printf '安装完成。进入 %s 后运行 ./asr --list 或 ./asr --mic\n' "$PWD"

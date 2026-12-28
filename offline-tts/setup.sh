#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

if ! command -v pkg >/dev/null || [[ $(dpkg --print-architecture) != aarch64 ]]; then
    echo '请在 Android 的 64 位 ARM 版 Termux 中运行此脚本。' >&2
    exit 1
fi

missing=()
for dep in python clang ffmpeg curl ca-certificates tar bzip2 coreutils grep util-linux; do
    if [[ $(dpkg-query -W -f='${db:Status-Status}' "$dep" 2>/dev/null) != installed ]]; then
        missing+=("$dep")
    fi
done
if (( ${#missing[@]} )); then
    pkg install -y "${missing[@]}"
fi

umask 077
mkdir -p runtime
exec 9>runtime/setup.lock
flock 9
work=$(mktemp -d runtime/.setup.XXXXXXXX)
trap 'rm -rf -- "$work"; rm -f runtime/synth.new' EXIT

release=https://github.com/k2-fsa/sherpa-onnx/releases/download
package=sherpa-onnx-v2.0.4-android-aarch64-termux-shared
model=kokoro-int8-multi-lang-v1_1

have_files() {
    local file
    for file in "$@"; do
        [[ -s "runtime/$file" ]] || return 1
    done
}

download() {
    local path=$1 digest=$2 archive="$work/package.tar.bz2"
    shift 2
    echo "正在下载 ${path##*/} …"
    curl -fsSL --retry 3 --connect-timeout 20 -o "$archive" "$release/$path.tar.bz2"
    printf '%s  %s\n' "$digest" "$archive" | sha256sum -c -
    tar -xjf "$archive" -C "$work" "$@"
    rm "$archive"
}

headers=include/sherpa-onnx/c-api
if ! have_files "$headers/c-api.h" lib/libsherpa-onnx-c-api.so lib/libonnxruntime.so; then
    download "v2.0.4/$package" 3f4332795bed6fccc0984fc19f715bf6858f0155d285148aa6a3158d6a0a6c31 \
        "$package/$headers/c-api.h" "$package/lib/libsherpa-onnx-c-api.so" "$package/lib/libonnxruntime.so"
    mkdir -p "runtime/$headers" runtime/lib
    mv "$work/$package/$headers/c-api.h" "runtime/$headers/"
    mv "$work/$package/lib/"*.so runtime/lib/
fi

model_files=(
    "$model/"{model.int8.onnx,voices.bin,tokens.txt}
    "$model/"{lexicon-us-en.txt,lexicon-zh.txt}
    "$model/"{date-zh.fst,number-zh.fst,phone-zh.fst}
)
if ! have_files "${model_files[@]}"; then
    download "tts-models/$model" 6ea79a9e7384721688b715d0fd4075a057559ca98e82b17760ead993918c777c \
        "${model_files[@]}" "$model/LICENSE" "$model/README.md"
    mkdir -p "runtime/$model"
    mv "$work/$model/"* "runtime/$model/"
fi

echo '正在编译并检查语音引擎 …'
clang -O2 -Wall -Wextra -Iruntime/include synth.c -Lruntime/lib -lsherpa-onnx-c-api \
    -Wl,-rpath,'$ORIGIN/lib' -lm -o runtime/synth.new
if ! info=$(cd "runtime/$model" && ../synth.new </dev/null) || [[ "$info" != '24000 103' ]]; then
    echo 'Kokoro 模型加载失败，请检查 runtime 下的模型和动态库。' >&2
    exit 1
fi
mv runtime/synth.new runtime/synth
echo '听岚安装完成，运行 ./tts start 启动服务。'

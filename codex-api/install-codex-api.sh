#!/data/data/com.termux/files/usr/bin/bash
# Install codex-api.sh, the public model catalog, and a private profile template.
set -euo pipefail

usage() {
    cat <<'HELP'
用法：bash install-codex-api.sh [--check | --help]

安装 codex-api.sh；安装完成后仍使用命令：codex-api.sh
--check 只检查原生 Termux、依赖和安装文件，不写入任何配置。

安装位置：
  脚本：$PREFIX/bin/codex-api.sh
  模型：$HOME/.codex/models.reasoning-high.json（已有文件保留）
  配置：$HOME/.config/codex-api/profiles.conf（已有文件保留）
HELP
}

mode=install
case "${1:-}" in
    --check) mode=check ;;
    --help|-h) usage; exit 0 ;;
    '') ;;
    *) usage >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { usage >&2; exit 2; }

prefix=${PREFIX:-/data/data/com.termux/files/usr}
[[ $prefix == /data/data/com.termux/files/usr ]] || {
    printf '%s\n' '请在原生 Termux 中运行，不要在 proot 发行版中执行。' >&2
    exit 1
}
command -v pkg >/dev/null 2>&1 || {
    printf '%s\n' '未找到 pkg；请在原生 Termux 中运行。' >&2
    exit 1
}
[[ $(id -u) -ne 0 ]] || {
    printf '%s\n' '请使用普通 Termux 用户，不要使用 root/su。' >&2
    exit 1
}

source_dir=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
for required in codex-api.sh profiles.conf models.reasoning-high.json; do
    [[ -f "$source_dir/$required" ]] || {
        printf '安装目录缺少文件：%s\n' "$source_dir/$required" >&2
        exit 1
    }
done
command -v python3 >/dev/null 2>&1 || {
    if [[ $mode == check ]]; then
        printf '%s\n' '缺少 python3；安装模式会运行 pkg install python。' >&2
        exit 1
    fi
    printf '%s\n' '缺少 python3，安装 Python……'
    pkg install -y python
}
command -v python3 >/dev/null 2>&1 || {
    printf '%s\n' '安装后仍缺少 python3。' >&2
    exit 1
}
python3 -m json.tool "$source_dir/models.reasoning-high.json" >/dev/null || {
    printf '%s\n' '模型目录不是有效 JSON，停止安装。' >&2
    exit 1
}

if [[ $mode == check ]]; then
    bash -n "$source_dir/codex-api.sh"
    printf '%s\n' '检查通过：原生 Termux、依赖、脚本语法和模型目录均正常；未修改配置。'
    exit 0
fi

codex_home=${CODEX_HOME:-$HOME/.codex}
profiles_home=${CODEX_API_PROFILES_HOME:-$HOME/.config/codex-api}
mkdir -p "$prefix/bin" "$codex_home" "$profiles_home"

install -m 755 "$source_dir/codex-api.sh" "$prefix/bin/codex-api.sh"

model_target="$codex_home/models.reasoning-high.json"
if [[ -e $model_target || -L $model_target ]]; then
    [[ -f $model_target ]] || {
        printf '模型目标不是普通文件，停止安装：%s\n' "$model_target" >&2
        exit 1
    }
    printf '保留已有模型目录：%s\n' "$model_target"
else
    install -m 600 "$source_dir/models.reasoning-high.json" "$model_target"
    printf '已安装模型目录：%s\n' "$model_target"
fi

profile_target="$profiles_home/profiles.conf"
if [[ -e $profile_target || -L $profile_target ]]; then
    [[ -f $profile_target ]] || {
        printf '配置目标不是普通文件，停止安装：%s\n' "$profile_target" >&2
        exit 1
    }
    chmod 600 "$profile_target"
    printf '保留已有 API 配置：%s\n' "$profile_target"
else
    install -m 600 "$source_dir/profiles.conf" "$profile_target"
    printf '已安装配置模板：%s\n' "$profile_target"
fi

printf '\n安装完成。\n'
printf '使用命令：codex-api.sh --help\n'
printf '私有配置：%s\n' "$profile_target"
printf '模型目录：%s\n' "$model_target"
printf '%s\n' '请先在私有 profiles.conf 中填写至少一组 url= 和 key=。'

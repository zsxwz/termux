#!/data/data/com.termux/files/usr/bin/bash
# Native Termux: Oh My Zsh + Powerlevel10k + autosuggestions + highlighting.
set -euo pipefail

usage() {
    cat <<'HELP'
用法：bash z.sh [--no-chsh] [--help]
安装 Zsh、Oh My Zsh、Powerlevel10k、自动建议和语法高亮。
备份并替换 ~/.zshrc，默认将登录 Shell 改为 Termux Zsh。
--no-chsh  仅安装配置，不切换登录 Shell。
重复执行会复用已安装组件，不自动更新 Git 仓库。
HELP
}
change_shell=yes
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-chsh) change_shell=no ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done
fail() { printf '错误：%s\n' "$*" >&2; exit 1; }
[[ ${PREFIX:-} == /data/data/com.termux/files/usr ]] && command -v pkg >/dev/null 2>&1 ||
    fail '请在原生 Termux 中运行，不要在 proot 发行版中执行。'
[[ $(id -u) -ne 0 ]] || fail '请使用普通 Termux 用户，不要使用 root/su。'
[[ -z ${ZDOTDIR:-} || $ZDOTDIR == "$HOME" ]] ||
    fail '检测到自定义 ZDOTDIR；本脚本管理 ~/.zshrc，请先取消 ZDOTDIR 后再运行。'
[[ ! -d $HOME/.zshrc ]] || fail '~/.zshrc 是目录，停止安装。'

pkg update -y
pkg install -y zsh git ca-certificates
for tool in zsh git mktemp install chsh; do
    command -v "$tool" >/dev/null 2>&1 || fail "缺少命令：$tool"
done

umask 077
setup_stage=$(mktemp -d "$HOME/.termux-zsh-setup.XXXXXXXX")
setup_rc_tmp=
cleanup() {
    [[ -z $setup_rc_tmp ]] || rm -f -- "$setup_rc_tmp"
    rm -rf -- "$setup_stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Clone into staging first. Never pull/reset an existing user-managed checkout.
ensure_repo() {
    local url=$1 destination=$2 entry=$3
    if [[ -e $destination || -L $destination ]]; then
        [[ -f $destination/$entry ]] || fail "已有目录不完整，请先手动检查：$destination"
        printf '复用：%s\n' "$destination"
        return
    fi
    git clone --depth=1 -- "$url" "$setup_stage/repo"
    [[ -f $setup_stage/repo/$entry ]] || fail "下载的仓库缺少 $entry"
    mkdir -p -- "$(dirname -- "$destination")"
    mv -- "$setup_stage/repo" "$destination"
}
ensure_repo https://github.com/ohmyzsh/ohmyzsh.git \
    "$HOME/.oh-my-zsh" oh-my-zsh.sh
ensure_repo https://github.com/romkatv/powerlevel10k.git \
    "$HOME/.oh-my-zsh/custom/themes/powerlevel10k" powerlevel10k.zsh-theme
ensure_repo https://github.com/zsh-users/zsh-autosuggestions.git \
    "$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions" zsh-autosuggestions.zsh
ensure_repo https://github.com/zsh-users/zsh-syntax-highlighting.git \
    "$HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting" zsh-syntax-highlighting.zsh

cat > "$setup_stage/zshrc" <<'ZSHRC'
# Managed by termux/ohmyzsh/z.sh. Put personal settings in ~/.zshrc.local.
[[ -o interactive ]] || return

# Cached prompt is shown while the rest of the shell starts.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
    source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

export ZSH="$HOME/.oh-my-zsh"
ZSH_CUSTOM="$ZSH/custom"
ZSH_THEME="powerlevel10k/powerlevel10k"
zstyle ':omz:update' mode disabled
DISABLE_AUTO_UPDATE=true
DISABLE_MAGIC_FUNCTIONS=true
DISABLE_UNTRACKED_FILES_DIRTY=true

# Oh My Zsh owns compinit. Keep its permission audit and cache handling enabled.
ZSH_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/oh-my-zsh"
if [[ ! -d $ZSH_CACHE_DIR ]]; then
    (umask 077; command mkdir -p -- "$ZSH_CACHE_DIR")
fi
# Stable per-host/per-version path; no subprocesses to build the cache filename.
ZSH_COMPDUMP="$ZSH_CACHE_DIR/zcompdump-${HOST}-${ZSH_VERSION}"
plugins=(git)

# A small default prompt. ~/.p10k.zsh, if present, overrides these settings.
typeset -g POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true
typeset -g POWERLEVEL9K_MODE=ascii
typeset -ga POWERLEVEL9K_LEFT_PROMPT_ELEMENTS=(dir vcs prompt_char)
typeset -ga POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(status command_execution_time background_jobs)
typeset -ga POWERLEVEL9K_VCS_BACKENDS=(git)
typeset -g POWERLEVEL9K_VCS_MAX_INDEX_SIZE_DIRTY=10000
typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet
source "$ZSH/oh-my-zsh.sh"
[[ ! -f $HOME/.p10k.zsh ]] || source "$HOME/.p10k.zsh"

# Avoid importing shared history on every prompt; append commands as entered.
HISTFILE="$HOME/.zsh_history"
HISTSIZE=20000
SAVEHIST=20000
unsetopt SHARE_HISTORY
setopt INC_APPEND_HISTORY HIST_IGNORE_ALL_DUPS HIST_REDUCE_BLANKS

# Suggestions run asynchronously; syntax highlighting must load last.
ZSH_AUTOSUGGEST_USE_ASYNC=1
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=80
source "$ZSH_CUSTOM/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
[[ ! -f $HOME/.zshrc.local ]] || source "$HOME/.zshrc.local"
source "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
ZSHRC
zsh -f -n "$setup_stage/zshrc"
setup_backup=
if [[ -e $HOME/.zshrc || -L $HOME/.zshrc ]]; then
    # Compare only; do not source or print the previous configuration.
    if ! cmp -s -- "$setup_stage/zshrc" "$HOME/.zshrc"; then
        mkdir -p -- "$HOME/.local/state/termux-zsh/backups"
        setup_backup=$(mktemp -d "$HOME/.local/state/termux-zsh/backups/$(date +%Y%m%d-%H%M%S).XXXXXXXX")
        cp -pP -- "$HOME/.zshrc" "$setup_backup/.zshrc"
    fi
fi
# Rename replaces a symlink itself rather than writing through to its target.
setup_rc_tmp=$(mktemp "$HOME/.zshrc.install.XXXXXXXX")
install -m 600 -- "$setup_stage/zshrc" "$setup_rc_tmp"
mv -f -- "$setup_rc_tmp" "$HOME/.zshrc"
setup_rc_tmp=

if [[ $change_shell == yes ]]; then
    chsh -s "$PREFIX/bin/zsh"
fi
printf '\n安装完成。运行 zsh 试用，或新建 Termux 会话。\n'
[[ -z $setup_backup ]] || printf '旧配置备份：%s/.zshrc\n' "$setup_backup"
printf '%s\n' '主题定制：p10k configure；个人配置：~/.zshrc.local'
printf '%s\n' '重复安装不会更新组件；更新方式和恢复步骤见 ohmyzsh/README.md。'

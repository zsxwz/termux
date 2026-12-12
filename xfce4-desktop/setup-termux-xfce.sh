#!/data/data/com.termux/files/usr/bin/bash
# 原生 Termux：XFCE + TigerVNC + Chromium + Fcitx5 中文拼音。
# 用法：bash setup-termux-xfce.sh          安装并配置，不重启现有桌面
#       bash setup-termux-xfce.sh --check  只检查依赖、脚本和扩展编译
# 本脚本不读取浏览器资料、密钥环或现有 VNC 启动脚本。
set -euo pipefail

usage() {
    cat <<'HELP'
用法：setup-termux-xfce.sh [--check | --help]
默认安装软件并配置；不会自动关闭 Chromium 或重启 VNC。
--check：不安装软件、不改用户配置，只校验脚本并试编译扩展。

完成后：start-termux-desktop       启动 :1，分辨率 1920x1080
        stop-termux-desktop        停止 :1（先保存桌面中的工作）
        start-termux-desktop 2     启动 :2
自定义环境变量：~/.config/termux-xfce/environment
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

if [[ "${PREFIX:-}" != /data/data/com.termux/files/usr ]] ||
   ! command -v pkg >/dev/null 2>&1; then
    printf '%s\n' '请在原生 Termux 中运行；不要在 proot Ubuntu 中执行。' >&2
    exit 1
fi
if [[ $(id -u) -eq 0 ]]; then
    printf '%s\n' '请使用 Termux 普通用户，不要用 root/su 运行。' >&2
    exit 1
fi

if [[ $mode == install ]]; then
    printf '%s\n' '安装 Termux X11 软件源与桌面软件……'
    pkg update -y
    pkg install -y x11-repo
    pkg update -y
    pkg install -y xfce4 xfce4-terminal tigervnc chromium dbus \
        fcitx5 fcitx5-chinese-addons fcitx5-configtool \
        fcitx5-gtk3 fcitx5-gtk4 fcitx5-qt \
        otf-noto-sans-cjk fontconfig-utils adwaita-icon-theme \
        xdotool clang pkg-config
fi

for dependency in clang++ pkg-config fcitx5 fcitx5-remote \
    fcitx5-configtool xfce4-session xfce4-terminal vncserver \
    chromium-browser dbus-run-session xdotool fc-cache; do
    command -v "$dependency" >/dev/null 2>&1 || {
        printf '缺少命令：%s；请先不带 --check 运行安装。\n' "$dependency" >&2
        exit 1
    }
done
pkg-config --exists Fcitx5Core || {
    printf '%s\n' '缺少 Fcitx5Core 开发文件，无法编译桌面模式扩展。' >&2
    exit 1
}

umask 077
task_stage=$(mktemp -d "$PREFIX/tmp/termux-xfce-setup.XXXXXX")
trap 'rm -rf -- "$task_stage"' EXIT
task_home="$task_stage/home"
task_prefix="$task_stage/prefix"
mkdir -p "$task_home"/{.vnc,.config/{autostart,fcitx5/conf,fontconfig/conf.d,termux-xfce},.local/share/{fcitx5/{addon,termux-desktop-mode},applications},Desktop} \
    "$task_prefix"/{bin,etc/chromium,lib/fcitx5}

cat > "$task_home/.local/share/fcitx5/termux-desktop-mode/desktopmode.cpp" <<'CPP'
// Android Fcitx5 under X11: desktop UI and Space-only prediction selection.
// Uses public Fcitx5 APIs; leaves packaged executable files untouched.
#include <fcitx/addonfactory.h>
#include <fcitx/addoninstance.h>
#include <fcitx/addonmanager.h>
#include <fcitx/instance.h>
#include <fcitx/event.h>
#include <fcitx/inputcontext.h>
#include <fcitx/inputmethodentry.h>
#include <fcitx/inputpanel.h>
#include <fcitx/candidatelist.h>
#include <algorithm>
#include <cstdlib>
#include <memory>
class DesktopMode final : public fcitx::AddonInstance {
public:
    explicit DesktopMode(fcitx::AddonManager *manager) {
        const char *display = std::getenv("DISPLAY");
        if (!display || !*display) return;
        auto *instance = manager->instance();
        // Android defaults to OnScreenKeyboard, which suspends classicui.
        instance->setInputMethodMode(fcitx::InputMethodMode::PhysicalKeyboard);
        predictionKeys_ = instance->watchEvent(
            fcitx::EventType::InputContextKeyEvent,
            fcitx::EventWatcherPhase::PreInputMethod,
            [instance](fcitx::Event &event) {
                auto &key = static_cast<fcitx::KeyEvent &>(event);
                if (key.filtered() || key.isRelease()) return;
                // Let Enter clear prediction and reach the application normally.
                if (!key.key().check(FcitxKey_space) &&
                    !key.key().check(FcitxKey_KP_Space)) return;
                auto *ic = key.inputContext();
                auto *entry = instance->inputMethodEntry(ic);
                if (!entry || (entry->uniqueName() != "pinyin" &&
                               entry->uniqueName() != "shuangpin")) return;
                auto &panel = ic->inputPanel();
                auto candidates = panel.candidateList();
                // Predictions have candidates without composing text or prompts.
                if (!candidates || candidates->empty() ||
                    !panel.preedit().empty() || !panel.clientPreedit().empty() ||
                    !panel.auxUp().empty() || !panel.auxDown().empty()) return;
                int index = std::max(candidates->cursorIndex(), 0);
                key.filterAndAccept();
                candidates->candidate(index).select(ic);
            });
    }
private:
    std::unique_ptr<fcitx::HandlerTableEntry<fcitx::EventHandler>> predictionKeys_;
};
class DesktopModeFactory final : public fcitx::AddonFactory {
public:
    fcitx::AddonInstance *create(fcitx::AddonManager *manager) override {
        return new DesktopMode(manager);
    }
};
FCITX_ADDON_FACTORY_V2(termuxdesktopmode, DesktopModeFactory)
CPP

task_core_version=$(pkg-config --modversion Fcitx5Core)
cat > "$task_home/.local/share/fcitx5/addon/termuxdesktopmode.conf" <<ADDON
[Addon]
Name=Termux X11 desktop input mode
Type=SharedLibrary
Library=libtermuxdesktopmode
Category=Module
Version=1.1
OnDemand=False
Configurable=False

[Addon/Dependencies]
0=core:$task_core_version
ADDON

# pkg-config emits compiler flags, intentionally expanded as separate arguments.
read -r -a task_core_flags <<< "$(pkg-config --cflags --libs Fcitx5Core)"
printf '%s\n' '编译 Fcitx5 桌面模式与联想词扩展……'
clang++ -std=c++20 -shared -fPIC \
    "$task_home/.local/share/fcitx5/termux-desktop-mode/desktopmode.cpp" \
    -o "$task_prefix/lib/fcitx5/libtermuxdesktopmode.so" "${task_core_flags[@]}"

cat > "$task_home/.config/fcitx5/profile" <<'CONF'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=pinyin

[Groups/0/Items/0]
Name=keyboard-us

[Groups/0/Items/1]
Name=pinyin

[GroupOrder]
0=Default
CONF
cat > "$task_home/.config/fcitx5/config" <<'CONF'
[Hotkey/TriggerKeys]
0=Control+space
1=F8

[Behavior]
ActiveByDefault=False
CONF
cat > "$task_home/.config/fcitx5/conf/pinyin.conf" <<'CONF'
FirstRun=False
Prediction=True
KeepCurrentContext=True
CloudPinyinEnabled=False
CONF
cat > "$task_home/.config/fcitx5/conf/classicui.conf" <<'CONF'
Vertical Candidate List=False
Font=Noto Sans CJK SC 14
MenuFont=Noto Sans CJK SC 12
TrayFont=Noto Sans CJK SC Bold 12
PreferTextIcon=True
Theme=default
UseDarkTheme=False
CONF
cat > "$task_home/.config/autostart/org.fcitx.Fcitx5.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Fcitx 5
Name[zh_CN]=Fcitx 5 输入法
Exec=/data/data/com.termux/files/usr/bin/fcitx5 --ui=classicui --disable=cloudpinyin,kimpanel,notificationitem
Icon=fcitx
Terminal=false
StartupNotify=false
DESKTOP

cat > "$task_home/.config/fontconfig/conf.d/64-termux-zh-cn.conf" <<'XML'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <alias><family>sans-serif</family><prefer><family>Noto Sans CJK SC</family></prefer></alias>
  <alias><family>serif</family><prefer><family>Noto Sans CJK SC</family></prefer></alias>
  <alias><family>monospace</family><prefer><family>DejaVu Sans Mono</family><family>Noto Sans CJK SC</family></prefer></alias>
</fontconfig>
XML
cat > "$task_prefix/etc/chromium/99-termux-chinese.conf" <<'CONF'
# Bionic uses C.UTF-8; Chromium language is selected explicitly.
CHROMIUM_FLAGS="${CHROMIUM_FLAGS:-} --lang=zh-CN --ozone-platform=x11"
CONF
cat > "$task_prefix/etc/chromium/99-termux-no-keyring.conf" <<'CONF'
# Skip GNOME Keyring unlock prompts. Saved passwords lack keyring protection.
CHROMIUM_FLAGS="${CHROMIUM_FLAGS:-} --password-store=basic"
CONF

cat > "$task_home/.vnc/xstartup-termux-xfce" <<'STARTUP'
#!/data/data/com.termux/files/usr/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
# Android/Bionic does not provide a glibc zh_CN.UTF-8 locale.
export LANG=C.UTF-8
export LANGUAGE=zh_CN:zh
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx
export XDG_CURRENT_DESKTOP=XFCE
export XDG_SESSION_DESKTOP=xfce
# Add your own exported variables to this separate file.
if [ -f "$HOME/.config/termux-xfce/environment" ]; then
    . "$HOME/.config/termux-xfce/environment"
fi
exec dbus-run-session -- xfce4-session
STARTUP

cat > "$task_prefix/bin/start-termux-desktop" <<'START'
#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
if [[ $# -gt 1 ]]; then
    printf '%s\n' '用法：start-termux-desktop [显示号，例如 1]' >&2; exit 2
fi
task_display=${1:-${VNC_DISPLAY:-1}}
task_display=${task_display#:}
[[ $task_display =~ ^[0-9]+$ ]] || { printf '%s\n' '显示号必须是数字。' >&2; exit 2; }
if [[ -z ${CHROMIUM_USER_FLAGS:-} ]]; then
    # Chromium's launcher reads the installed language/keyring configuration.
    unset CHROMIUM_USER_FLAGS
fi
exec vncserver ":$task_display" -localhost yes \
    -geometry "${VNC_GEOMETRY:-1920x1080}" -depth 24 \
    -xstartup "$HOME/.vnc/xstartup-termux-xfce"
START
cat > "$task_prefix/bin/stop-termux-desktop" <<'STOP'
#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
if [[ $# -gt 1 ]]; then
    printf '%s\n' '用法：stop-termux-desktop [显示号，例如 1]' >&2; exit 2
fi
task_display=${1:-${VNC_DISPLAY:-1}}
task_display=${task_display#:}
[[ $task_display =~ ^[0-9]+$ ]] || { printf '%s\n' '显示号必须是数字。' >&2; exit 2; }
exec vncserver -kill ":$task_display"
STOP
cat > "$task_prefix/bin/termux-recover-desktop-input" <<'RECOVER'
#!/data/data/com.termux/files/usr/bin/sh
xdotool keyup Control_L Control_R Shift_L Shift_R Alt_L Alt_R Super_L Super_R
fcitx5-remote -c
RECOVER
cat > "$task_home/.local/share/applications/termux-recover-desktop-input.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Recover keyboard input
Name[zh_CN]=恢复键盘输入
Exec=/data/data/com.termux/files/usr/bin/termux-recover-desktop-input
Icon=input-keyboard
Terminal=false
Categories=Utility;
DESKTOP
cat > "$task_home/Desktop/chromium.desktop" <<'DESKTOP'
[Desktop Entry]
Version=1.0
Type=Application
Name=Chromium
Name[zh_CN]=Chromium 浏览器
Comment[zh_CN]=访问互联网
Exec=/data/data/com.termux/files/usr/bin/chromium-browser %U
Icon=chromium
Terminal=false
StartupNotify=true
Categories=Network;WebBrowser;
DESKTOP

cat > "$task_home/.config/termux-xfce/README.txt" <<'README'
原生 Termux 中文桌面

启动：start-termux-desktop
连接：Android VNC 客户端 → 127.0.0.1:5901
停止：stop-termux-desktop（先保存桌面中的工作）
首次启动若要求 VNC 密码，请在 Termux 终端交互设置；不要写进脚本。
第二个显示会话：start-termux-desktop 2，端口 5902。
临时修改分辨率：VNC_GEOMETRY=1600x900 start-termux-desktop

手机 Gboard 保持英文模式。
Ctrl+空格 或 F8：切换中英文。
输入拼音，空格确认；后续联想词也用空格确认，数字键选其他候选。
联想状态下回车交给应用正常处理（文本框换行、终端执行命令等）。
如候选框消失，检查扩展是否加载；Fcitx5 升级后可重跑安装脚本重新编译。
面板若无托盘区域：面板首选项 → 项目 → 添加“状态托盘插件”。
从菜单启动“Fcitx 5 配置”可调整拼音；“恢复键盘输入”可释放修饰键。

自定义 VNC 桌面环境变量：编辑 ~/.config/termux-xfce/environment，写入：
export MY_VAR="your value"
保存后重启整个 VNC 会话，仅断开重连不会生效。
不要在此共享文档中填写或传播密钥。

语言：LANG=C.UTF-8，LANGUAGE=zh_CN:zh；字体使用 Noto Sans CJK SC。
Chromium 明确使用 zh-CN；Termux 版 XFCE 部分组件可能仍显示英文。
Chromium 使用 --password-store=basic 取消密钥环提示；
浏览器保存的密码不再受系统密钥环保护。

本脚本保留已有 ~/.vnc/xstartup，不读取或复制它。
start-termux-desktop 使用 ~/.vnc/xstartup-termux-xfce。
新环境没有 ~/.vnc/xstartup 时，也会安装标准启动入口。
已有启动脚本中的自定义变量如需用于新入口，请自行放到 environment 文件。
脚本只生成配置，不自动重启运行中的 VNC 或 Chromium。
README

chmod 755 "$task_home/.vnc/xstartup-termux-xfce" "$task_home/Desktop/chromium.desktop" \
    "$task_prefix/bin/start-termux-desktop" "$task_prefix/bin/stop-termux-desktop" \
    "$task_prefix/bin/termux-recover-desktop-input"
for task_shell in "$task_home/.vnc/xstartup-termux-xfce" "$task_prefix"/bin/*; do
    bash -n "$task_shell"
done
if [[ $mode == check ]]; then
    printf '检查通过：依赖齐全、启动脚本语法正确、扩展编译成功（Fcitx5 %s）。\n' "$task_core_version"
    exit 0
fi

task_backup="$HOME/.local/state/termux-xfce/backups/$(date +%Y%m%d-%H%M%S)-$$"
install_payload() {
    local source=$1 target=$2 relative=$3 mode=644
    [[ -x $source ]] && mode=755
    mkdir -p -- "$(dirname -- "$target")"
    if [[ -e $target || -L $target ]]; then
        if cmp -s -- "$source" "$target"; then
            chmod "$mode" "$target"
            return
        fi
        mkdir -p -- "$(dirname -- "$task_backup/$relative")"
        cp -Pp -- "$target" "$task_backup/$relative"
    fi
    # Rename atomically: do not truncate an addon library loaded by a live Fcitx5.
    install -m "$mode" -- "$source" "$target.termux-xfce-new-$$"
    mv -f -- "$target.termux-xfce-new-$$" "$target"
}
while IFS= read -r -d '' task_file; do
    task_relative=${task_file#"$task_home/"}
    install_payload "$task_file" "$HOME/$task_relative" "home/$task_relative"
done < <(find "$task_home" -type f -print0)
while IFS= read -r -d '' task_file; do
    task_relative=${task_file#"$task_prefix/"}
    install_payload "$task_file" "$PREFIX/$task_relative" "prefix/$task_relative"
done < <(find "$task_prefix" -type f -print0)

# Existing xstartup may hold private/custom variables: do not read or overwrite it.
if [[ ! -e "$HOME/.vnc/xstartup" && ! -L "$HOME/.vnc/xstartup" ]]; then
    install -m 755 "$task_home/.vnc/xstartup-termux-xfce" "$HOME/.vnc/xstartup"
fi
if [[ ! -e "$HOME/.config/termux-xfce/environment" ]]; then
    (set -o noclobber; printf '# 自定义桌面变量，例如：export MY_VAR="your value"\n' \
        > "$HOME/.config/termux-xfce/environment")
fi
fc-cache -f
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$HOME/.local/share/applications"
fi
printf '\n%s\n' '安装配置完成。启动：start-termux-desktop'
printf '%s\n' 'VNC 客户端连接 127.0.0.1:5901；首次启动按提示设置 VNC 密码。'
printf '%s\n' 'Ctrl+空格/F8 切换中文；空格选择联想词，回车正常换行。'
printf '%s\n' 'Chromium 已取消密钥环提示；保存的密码不再受系统密钥环保护。'
printf '%s\n' '已有会话不会自动重启；完整重启 VNC 后应用全部新配置。'
printf '使用说明：%s\n' "$HOME/.config/termux-xfce/README.txt"
if [[ -d $task_backup ]]; then printf '被修改的配置已备份到：%s\n' "$task_backup"; fi

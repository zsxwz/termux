# Termux XFCE 中文桌面

`setup-termux-xfce.sh` 在 Android 原生 Termux 中安装 XFCE 桌面、TigerVNC、Chromium 和 Fcitx5 中文拼音输入法，通过 Android VNC 客户端使用桌面。

## 环境要求

- 原生 Termux，`$PREFIX` 为 `/data/data/com.termux/files/usr`；不要在 proot Ubuntu 等环境内运行。
- 使用普通 Termux 用户运行，无需 root，脚本会拒绝 root 用户。
- 能访问 Termux 软件源，并留有安装桌面、浏览器和编译扩展所需的存储空间。
- 在 Android 上准备一个 VNC 客户端。

此方案使用 TigerVNC，无需另装 Termux:X11 应用。请将脚本放在 `$HOME` 等 Termux 私有目录中。

## 安装

下载安装脚本：

```sh
pkg update
pkg install curl
cd "$HOME"
curl -fL https://raw.githubusercontent.com/zsxwz/termux/main/xfce4-desktop/setup-termux-xfce.sh -o setup-termux-xfce.sh
bash setup-termux-xfce.sh
```

如果已经克隆本仓库，从仓库根目录执行：

```sh
cd xfce4-desktop
bash setup-termux-xfce.sh
```

脚本会启用 `x11-repo`，安装桌面、浏览器、输入法、中文字体及 Clang 等依赖，并编译 Fcitx5 桌面模式扩展。安装过程需要下载软件，请等待完成。

## 启动与连接

在 Termux 中启动桌面：

```sh
start-termux-desktop
```

首次启动如提示设置 VNC 密码，请在 Termux 终端交互设置，也可以先运行 `vncpasswd`。随后打开 Android VNC 客户端，添加连接：

| 设置 | 值 |
| --- | --- |
| 地址 | `127.0.0.1` |
| 端口 | `5901` |
| 密码 | 刚刚设置的 VNC 密码 |

如果客户端将地址与端口合并填写，使用 `127.0.0.1:5901`。服务仅监听本机，适合在同一台 Android 设备上连接。

默认显示号为 `:1`，分辨率为 `1920x1080`。可以临时调整分辨率或启动另一个显示会话：

```sh
VNC_GEOMETRY=1600x900 start-termux-desktop

# 启动 :2，VNC 客户端连接端口 5902
start-termux-desktop 2
```

VNC 端口为 `5900 + 显示号`。也可以通过 `VNC_DISPLAY` 环境变量指定默认显示号，命令行参数优先。

先保存桌面中的工作，再停止对应会话：

```sh
stop-termux-desktop
stop-termux-desktop 2
```

关闭 VNC 客户端只是断开连接，不会停止桌面。完整重启桌面需要先停止会话，再重新启动。

## 中文输入与浏览器

- 手机 Gboard 等键盘保持英文模式，由桌面中的 Fcitx5 处理拼音输入。
- 使用 `Ctrl+空格` 或 `F8` 切换中英文。
- 输入拼音后按空格确认；后续联想词也用空格确认，数字键选择其他候选。联想状态下的回车仍交给应用处理，例如换行或执行命令。
- 可从应用菜单打开“Fcitx 5 配置”调整输入法。
- 桌面上会创建 Chromium 启动图标；浏览器使用中文界面和 X11 后端。

脚本会为 Chromium 设置 `--password-store=basic`，取消密钥环解锁提示；浏览器保存的密码将不再受系统密钥环保护。此设置在重新启动 Chromium 后生效。

## 配置与备份

脚本会安装或更新以下配置；已有且内容不同的目标文件会先备份：

- Fcitx5 配置、自启动项、扩展源码及扩展库。
- 中文字体配置、Chromium 语言与密码存储配置。
- 桌面快捷方式和 `start-termux-desktop`、`stop-termux-desktop`、`termux-recover-desktop-input` 命令。
- 专用 VNC 启动脚本 `~/.vnc/xstartup-termux-xfce`。

备份位于 `~/.local/state/termux-xfce/backups/<时间戳>-<进程号>/`，其中 `home/` 对应 `$HOME`，`prefix/` 对应 `$PREFIX`。仅在发生配置替换时产生备份；备份不包含软件包回滚功能。

已有的 `~/.vnc/xstartup` 会保留；不存在时才创建标准入口。`start-termux-desktop` 始终使用专用启动脚本。

如需添加桌面环境变量，请编辑 `~/.config/termux-xfce/environment`，例如：

```sh
export MY_VAR="your value"
```

保存后完整重启 VNC 会话即可生效。启动分辨率需在运行启动命令时设置 `VNC_GEOMETRY`。额外的本地使用说明位于 `~/.config/termux-xfce/README.txt`。

脚本不会自动关闭 Chromium 或重启已有 VNC 会话。安装完成后，如需应用全部新配置，请保存工作并完整重启桌面。

## 检查与维护

在安装过依赖的环境中，可以只检查依赖、生成的启动脚本语法及扩展编译：

```sh
bash setup-termux-xfce.sh --check
```

此模式使用临时目录，不安装软件、不写入用户配置；依赖不足时会提示缺少的命令。查看帮助：

```sh
bash setup-termux-xfce.sh --help
```

Fcitx5 升级后，如果候选框异常或扩展不再加载，可以重新运行安装脚本以重新编译扩展，再完整重启桌面。重新运行也会重新应用脚本预设的配置，并备份被替换的文件。

## 常见问题

- **VNC 无法连接**：确认已执行 `start-termux-desktop`，并使用与显示号对应的端口。查看 Termux 启动输出排查错误。
- **修饰键卡住或输入异常**：在桌面应用菜单运行“恢复键盘输入”，或在该桌面的终端执行 `termux-recover-desktop-input`。此操作会释放修饰键并切回非中文输入状态。
- **面板没有输入法托盘**：打开“面板首选项 → 项目”，添加“状态托盘插件”。
- **部分界面仍为英文**：脚本使用 Android/Bionic 支持的 `C.UTF-8`，通过 `LANGUAGE=zh_CN:zh` 选择中文；部分 Termux XFCE 组件可能仍显示英文。
- **桌面在后台停止**：检查 Android 对 Termux 的后台运行和电池限制。

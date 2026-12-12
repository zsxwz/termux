# Termux Zsh 美化与启动优化

`z.sh` 为原生 Android Termux 安装 Zsh、Oh My Zsh、Powerlevel10k 主题、自动建议和命令语法高亮，并生成精简的启动配置。

## 环境与安装

使用普通 Termux 用户运行，无需 root，不支持在 proot 发行版中执行。脚本需要访问 Termux 软件源及 GitHub，并使用 Termux 路径 `$PREFIX/bin/zsh`，不会使用 Android 的 `/bin`。

```sh
pkg update
pkg install curl
cd "$HOME"
curl -fL https://raw.githubusercontent.com/zsxwz/termux/main/ohmyzsh/z.sh -o z.sh
bash z.sh
```

已克隆仓库时，从仓库根目录执行：

```sh
cd ohmyzsh
bash z.sh
```

默认会切换后续会话的登录 Shell；安装结束后运行 `zsh` 试用，或新建 Termux 会话。脚本不会替换当前正在运行的 Shell。

只想安装和配置，暂时保留原登录 Shell：

```sh
bash z.sh --no-chsh
zsh
```

查看参数：`bash z.sh --help`。

## 安装内容与备份

- 安装 Termux 软件包 `zsh`、`git`、`ca-certificates`。
- 从各项目的 GitHub 仓库浅克隆 Oh My Zsh、Powerlevel10k、zsh-autosuggestions 和 zsh-syntax-highlighting。
- 组件放在 `~/.oh-my-zsh` 下，已有完整组件直接复用，不会自动拉取更新或重置本地修改。
- 生成并替换 `~/.zshrc`。如旧配置内容不同，会备份到 `~/.local/state/termux-zsh/backups/<时间戳>.<随机字符>/.zshrc`，安装结束显示具体路径。

原配置中的别名、环境变量及自定义插件不会自动迁移。请将需要保留的设置手动整理到 `~/.zshrc.local`，避免在其中重复加载 Oh My Zsh、主题、补全系统或语法高亮。已有 `~/.p10k.zsh` 会继续使用，历史记录文件不会被清空。

如果使用自定义 `ZDOTDIR`，脚本会拒绝安装；请先确认自己的配置布局，再决定是否取消该变量，改用脚本管理的 `~/.zshrc`。

## 启动优化

- Oh My Zsh 只加载一次，仅启用内置 `git` 插件；去掉原脚本的 `extract`、`command-not-found` 和复杂粘贴钩子。
- 关闭 Oh My Zsh 自动更新检查，启动时不主动拉取更新。
- 补全缓存使用稳定路径，保留 Oh My Zsh 自带的缓存管理与目录权限检查，不再额外调用 `compinit`。
- 支持 Powerlevel10k instant prompt；相关缓存生成后，后续启动可更快显示提示符。默认提示简洁，并使用 ASCII 符号，无需额外字体。
- Powerlevel10k 使用 Git 状态后台处理；对大型仓库限制脏状态扫描，并关闭 Oh My Zsh Git 提示中未跟踪文件的检查。
- 自动建议异步运行，长输入不再触发建议；语法高亮放在最后加载。
- 历史记录逐条追加，关闭跨会话即时导入，避免每次显示提示符时同步共享历史。

浅克隆减少安装下载量；实际启动速度取决于设备、仓库大小及个人配置。第一次启动需要建立缓存，主题或插件升级后也可能需要重建。

可在 Zsh 中测量后续交互式启动时间（会运行你的启动配置）：

```zsh
time zsh -i -c exit
```

## 主题定制与更新

调整主题：

```zsh
p10k configure
```

向导生成的 `~/.p10k.zsh` 会在后续启动时自动加载。如果选择带特殊图标的样式，需要在 Termux 中另行配置兼容的 Nerd Font。

组件不在 Shell 启动时自动更新。需要更新时手动执行：

```sh
git -C "$HOME/.oh-my-zsh" pull --ff-only
git -C "$HOME/.oh-my-zsh/custom/themes/powerlevel10k" pull --ff-only
git -C "$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions" pull --ff-only
git -C "$HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting" pull --ff-only
```

如果存在本地修改或分支分歧，请自行处理，不要直接强制重置。更新后新建会话即可。再次运行 `z.sh` 会重新应用脚本预设的 `.zshrc`，但不会更新上述仓库。

## 恢复与排查

临时进入不加载个人启动配置的 Zsh：

```sh
zsh -f
```

切回 Termux Bash（影响之后的新会话）：

```sh
chsh -s "$PREFIX/bin/bash"
```

恢复旧 `.zshrc` 时，使用安装输出的实际备份目录替换下方占位路径；如果安装前没有 `.zshrc`，则不会产生旧配置备份。

```sh
cp -p "$HOME/.local/state/termux-zsh/backups/<实际备份目录>/.zshrc" "$HOME/.zshrc"
```

- **GitHub 下载失败**：检查网络后重新运行，已安装的完整组件会复用。
- **提示已有目录不完整**：手动检查提示的目录，备份或移走不完整目录后重试；脚本不会自动删除已有目录。
- **补全提示权限不安全**：按提示检查对应目录的所有者和写入权限，不要通过关闭补全安全检查解决。
- **启动仍然缓慢**：先检查自行添加的 `~/.zshrc.local` 和 `~/.p10k.zsh`，避免在启动过程中执行网络请求、软件更新或重复加载插件。

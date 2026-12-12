# 在 Termux 中安装 Codex

`install-codex.sh` 用于在原生 Android Termux 中安装或更新 OpenAI Codex CLI。默认下载 OpenAI GitHub Releases 的最新稳定版，也可以指定版本。

## 环境要求

- 原生 Termux，安装前缀为 `/data/data/com.termux/files/usr`。
- ARM64（`aarch64`）或 x86_64 架构；脚本会先检查下载的程序能否运行。
- 能访问 GitHub API、GitHub Releases 和 Codex 服务的网络。

使用普通 Termux 权限运行，无需 root。脚本和程序请放在 Termux 私有目录中，例如 `$HOME`。

## 安装

先安装依赖：

```sh
pkg update
pkg install curl python tar coreutils ca-certificates
```

下载安装脚本，然后执行：

```sh
cd "$HOME"
curl -fL https://raw.githubusercontent.com/zsxwz/termux/main/codex/install-codex.sh -o install-codex.sh
sh install-codex.sh
```

如果已经克隆此仓库，先在仓库根目录执行 `cd codex`，再运行 `sh install-codex.sh`。下方的版本管理命令也在脚本所在目录执行。

安装完成后检查版本并启动：

```sh
codex --version
codex
```

首次启动时按提示登录。

## 指定版本与更新

```sh
# 安装或更新到最新稳定版
sh install-codex.sh latest

# 安装指定版本（示例）
sh install-codex.sh 0.177.1

# 查看帮助
sh install-codex.sh --help
```

指定的版本必须提供当前架构的完整发布包及 GitHub SHA-256 校验值，否则脚本会停止安装。

## 安装行为

- 下载官方完整 musl 发布包，包含 `codex`、`codex-code-mode-host`、`codex-exec-server` 及配套资源，并校验 SHA-256。
- 检查发布包版本、架构和程序能否启动，随后备份已有入口并切换到新版本。
- 主启动脚本位于 `$PREFIX/bin/codex`；完整发布包由 `$PREFIX/libexec/codex-official/current` 指向。
- 原安装入口备份位于 `$PREFIX/libexec/codex-official/backup.*`；具体路径会在安装结束时显示。旧发布包也会保留。
- 为 Codex 设置 Termux CA 证书路径，保留用户显式设置的证书环境变量，不修改已有登录信息、`config.toml` 或 shell 配置。
- 安装后使用临时空白配置检查 HTTPS 和 WebSocket 连通性；网络诊断失败不会撤销已完成的安装。

## 常见问题

- **缺少命令或证书**：重新执行上面的依赖安装命令。
- **下载失败或 GitHub API 限流**：检查网络，稍后重新运行脚本。
- **提示缺少发布包或 SHA-256**：选择提供完整发布包和校验值的版本。
- **下载的程序无法运行**：确认使用原生 Termux 且架构受支持；脚本会在切换现有安装前验证程序启动。
- **安装成功但连接失败**：检查网络和证书，登录后重试；空白配置诊断中的 WebSocket `401` 表示服务可达但尚未认证。

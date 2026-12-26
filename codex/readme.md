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

## 清理旧版本缓存

安装和更新会保留旧发布包。确认当前版本可用后，可在脚本所在目录执行以下命令释放空间。

```sh
sh install-codex.sh --clean
```

清理可离线执行。脚本保留 `$PREFIX/libexec/codex-official/current` 指向的发布包，清理其他版本和同版本的重复副本。无法确认当前发布包时，脚本会停止清理。

脚本只清理目录名与包清单版本匹配的 `package-<版本号>.<随机后缀>` 目录。如果目录中除了 `package/` 还有其他内容，脚本会跳过该目录。

入口备份 `backup.*` 会保留，其中指向已删除发布包的链接会失效。需要恢复旧版本时，按版本号重新安装。

## 安装行为

- 下载官方完整 musl 发布包，包含 `codex`、`codex-code-mode-host`、`codex-exec-server` 及配套资源，并校验 SHA-256。
- 检查发布包版本、架构和程序能否启动，随后备份已有入口并切换到新版本。
- 主启动脚本位于 `$PREFIX/bin/codex`；完整发布包由 `$PREFIX/libexec/codex-official/current` 指向。
- 原安装入口备份位于 `$PREFIX/libexec/codex-official/backup.*`；具体路径会在安装结束时显示。
- 为 Codex 设置 Termux CA 证书路径，保留用户显式设置的证书环境变量，不修改已有登录信息、`config.toml` 或 shell 配置。
- 安装全局 `AGENTS.md`，加入 Termux 环境说明和 root 使用约束；已有自定义内容会保留，修改前备份，重复安装不会重复追加。
- 安装后使用临时空白配置检查 HTTPS 和 WebSocket 连通性；网络诊断失败不会撤销已完成的安装。

## 全局 AGENTS.md

默认写入 `~/.codex/AGENTS.md`；如果运行安装脚本时设置了 `CODEX_HOME`，则写入该目录的 `AGENTS.md`。后续启动 Codex 时应使用相同的配置目录，新会话会读取全局规则。

规则包含原生 Termux 的路径、二进制兼容性、共享存储与 Android 权限限制，并要求在使用 `su` 等提权方式前说明命令、目的和必要性，获得用户明确授权。

脚本内置的设备基线为 OnePlus PLC110、Android 17 / API 37、ARM64、Termux 0.119.0-beta.3（2026-12）。在其他设备上使用时，请按实际环境修改规则中的基线。

规则放在 `<!-- BEGIN termux-codex global preferences -->` 与 `<!-- END termux-codex global preferences -->` 标记之间。再次安装只更新该区块，区块外的个人规则会保留；区块内的手动修改会被脚本内置内容替换。内容未变化时不重复写入或备份。

已有文件发生变化前，会完整备份到同一目录的 `AGENTS.md.backup.*`，实际路径会在安装时显示。若目标是符号链接、非普通文件，或管理标记损坏，则停止写入并提示手动处理；此时 Codex 二进制已安装。

## 常见问题

- **缺少命令或证书**：重新执行上面的依赖安装命令。
- **下载失败或 GitHub API 限流**：检查网络，稍后重新运行脚本。
- **提示缺少发布包或 SHA-256**：选择提供完整发布包和校验值的版本。
- **下载的程序无法运行**：确认使用原生 Termux 且架构受支持；脚本会在切换现有安装前验证程序启动。
- **安装成功但连接失败**：检查网络和证书，登录后重试；空白配置诊断中的 WebSocket `401` 表示服务可达但尚未认证。

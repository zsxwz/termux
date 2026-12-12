# Codex API 配置切换

本目录提供 `codex-api.sh`、`profiles.conf` 模板和脱敏的 `models.reasoning-high.json`，用于在原生 Termux 中切换 Codex CLI 使用的自定义 API。

仓库里的 `profiles.conf` 是脱敏模板，不包含原配置中的 URL、API 密钥或模型目录地址。使用前请在本机复制一份私有配置并填写自己的服务信息，避免把密钥写回 Git 工作区。

## 环境要求

- 原生 Android Termux，已安装 Codex CLI。
- Termux 中有 Python 3.11 或更新版本（提供 `tomllib`），以及可执行的 `codex`。
- 使用普通 Termux 用户运行，不需要 root。

安装 Python（如果尚未安装）：

```sh
pkg install python
```

## 安装文件

从仓库目录执行以下命令，将模型目录放到默认 Codex 配置目录，并创建私有的配置文件：

```sh
cd "$HOME/termux/codex-api"
mkdir -p "$HOME/.codex" "$HOME/.config/codex-api"
cp -p models.reasoning-high.json "$HOME/.codex/models.reasoning-high.json"
cp -p profiles.conf "$HOME/.config/codex-api/profiles.conf"
chmod 600 "$HOME/.config/codex-api/profiles.conf"
```

请确认模型目录已存在：

```sh
test -r "$HOME/.codex/models.reasoning-high.json" || printf '%s\n' '缺少 ~/.codex/models.reasoning-high.json，请保留本机 Codex 的模型目录。'
```

如果仓库路径不同，请把上面命令中的目录替换为实际路径。配置切换脚本可以直接在仓库目录运行：

```sh
export CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf"
bash ./codex-api.sh --help
```

也可以将脚本复制到 `$PREFIX/bin`，但必须保留 `CODEX_API_PROFILES` 指向私有配置：

```sh
install -m 755 codex-api.sh "$PREFIX/bin/codex-api"
CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf" codex-api --help
```

## 添加 API 配置

编辑私有文件：

```sh
nano "$HOME/.config/codex-api/profiles.conf"
```

在一个配置段中填写 URL 和密钥。例如：

```ini
[my-provider]
url = "https://api.example.com/v1"
key = "在本机填写真实密钥"
```

每个启用的配置必须同时包含 `url` 和 `key`。模板中的空段会被脚本忽略；`url` 和 `key` 只用于生成 Codex 的 `base_url` 和 `experimental_bearer_token`。

## 默认 config.toml

第一次运行脚本时，如果 `$CODEX_HOME/config.toml`（默认是 `~/.codex/config.toml`）不存在，会创建以下默认配置：

```toml
model_provider = "custom"
model = "gpt-6.1-sol"
model_reasoning_effort = "high"
model_catalog_json = "/data/data/com.termux/files/home/.codex/models.reasoning-high.json"

[model_providers.custom]
name = "custom"
wire_api = "responses"
requires_openai_auth = false
base_url = ""
experimental_bearer_token = ""
```

脚本只在配置文件不存在时创建默认内容，不会覆盖已有的 `config.toml`。切换 API 时会校验 TOML，并以原子方式更新 `[model_providers.custom]`。

## 命令

以下命令在 `codex-api` 脚本所在目录执行；如果设置了 `CODEX_API_PROFILES`，会使用该路径的私有配置：

```sh
# 交互式选择
CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf" ./codex-api.sh

# 直接切换
CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf" ./codex-api.sh my-provider

# 查看已启用的配置和当前配置
CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf" ./codex-api.sh list
CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf" ./codex-api.sh status

# 按配置文件顺序切换到下一个
CODEX_API_PROFILES="$HOME/.config/codex-api/profiles.conf" ./codex-api.sh toggle
```

切换后重新打开 Codex CLI 生效。运行 `list` 或 `status` 时脚本不会打印完整密钥，只显示脱敏后的信息。

## 模型目录

仓库提供的 `models.reasoning-high.json` 是可公开分发的最小模型目录，当前包含 `gpt-6.1-sol` 及 `high` 推理级别，不含运行时指令、账号信息或 API 密钥。复制到 `$HOME/.codex/models.reasoning-high.json` 后，Codex 的 `/model` 才能识别该模型。

如需增加其他模型，请只添加你确认公开且由 API 服务实际支持的模型元数据；不要从本机私有运行时文件直接复制内容。

## 安全与恢复

- 不要把填写过真实 URL、`key` 或 `experimental_bearer_token` 的 `profiles.conf` 提交到 Git。
- 建议始终使用 `$HOME/.config/codex-api/profiles.conf` 等 Git 工作区外的私有路径。
- `config.toml` 保留原文件权限；更新失败时不会替换原文件。
- 如果误填了密钥，立即删除私有配置中的值并在服务端撤销或轮换该密钥。
- 如需切换回空白自定义配置，编辑 `~/.codex/config.toml`，将 `base_url` 和 `experimental_bearer_token` 清空后重新打开 Codex。

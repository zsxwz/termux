# Nali IP 查询工具

[Nali](https://github.com/zu1k/nali) 是一个在终端中查询 IP 地理位置和 CDN 服务商的命令行工具。它使用本地数据库完成查询，支持 IPv4、IPv6、管道输入、交互式查询和 JSON 输出，适合与 `dig`、`nslookup` 及其他网络诊断命令组合使用。

本目录的 `install-nali.sh` 面向原生 Android Termux，也支持 Linux。脚本会安装 Nali `v0.8.1`，下载并更新查询数据库，然后用实际查询结果验证安装是否可用。

## 功能

- 查询 IPv4 和 IPv6 的地理位置
- 查询域名对应的 CDN 服务商
- 支持 `qqwry`、`zxipv6wry`、`ip2region` 和 CDN 数据库
- 支持命令行参数、标准输入管道和交互式查询
- 支持文本和 JSON 输出
- 查询阶段使用本地数据库，不需要向在线 IP 查询接口发送请求

## 环境要求

- 原生 Termux 或 Linux
- `x86_64` 或 `aarch64` / `arm64` 架构
- Bash、`curl`、`gzip`、`sha256sum`、`sed`、`grep`、`awk`、`flock` 和 `mktemp`
- 能够访问 GitHub Releases 及数据库下载地址的网络

在 Termux 中可以先安装依赖：

```sh
pkg update
pkg install bash curl gzip coreutils grep sed gawk util-linux
```

脚本使用普通用户权限运行，Termux 中不需要 root。请将脚本和仓库放在 `$HOME` 等 Termux 私有目录中，不要直接放在共享存储目录执行。

## 安装

直接下载脚本并运行：

```sh
cd "$HOME"
curl -fL https://raw.githubusercontent.com/zsxwz/termux/main/nali/install-nali.sh \
  -o install-nali.sh
bash install-nali.sh
```

如果已经克隆本仓库：

```sh
cd "$HOME/termux/nali"
bash install-nali.sh
```

安装目录按运行环境自动选择：

- Termux 默认安装到 `$PREFIX/bin/nali`
- Linux root 用户默认安装到 `/usr/local/bin/nali`
- 其他 Linux 用户默认安装到 `$HOME/.local/bin/nali`

也可以用 `NALI_BIN_DIR` 指定安装目录：

```sh
NALI_BIN_DIR="$HOME/.local/bin" bash install-nali.sh
```

如果安装目录不在 `PATH` 中，脚本会在结束时打印需要执行的 `export PATH=...` 命令。

## 安装脚本做什么

脚本会依次完成以下工作：

1. 根据系统架构下载 GitHub Release 中的 Nali 压缩包。
2. 校验固定的 SHA-256 值，解压后检查程序可以启动。
3. 下载纯真 IPv4、`ip2region`、CDN 和 ZX IPv6 数据库。
4. 使用 `8.8.8.8`、`223.5.5.5`、`2400:3200::1` 和 `15cdn.com` 做实际查询验证。
5. 通过临时目录和原子替换更新程序、配置和数据库，避免中途失败留下半套文件。

安装器会在同一数据目录上加锁。重复运行时，如果另一个安装或数据库更新正在进行，当前运行会停止并保留已有安装。

脚本当前固定安装 Nali `v0.8.1`。升级 Nali 时需要同步更新脚本中的版本号、发布文件架构和 SHA-256 值。

## 使用

查询单个 IP：

```sh
nali 8.8.8.8
nali 2400:3200::1
```

一次查询多个地址：

```sh
nali 8.8.8.8 1.1.1.1 2400:3200::1
```

通过管道处理命令输出：

```sh
dig example.com +short | nali
nslookup example.com | nali
```

交互式查询时直接运行 `nali`，输入 IP 或域名后按回车。输入 `exit` 或 `quit` 退出。

输出 JSON：

```sh
nali -j 8.8.8.8
```

查看当前版本、配置和数据库状态：

```sh
nali info
```

## 数据库与配置

脚本安装并更新以下数据库：

| 数据库 | 默认文件 | 用途 |
| --- | --- | --- |
| `qqwry` | `qqwry.dat` | IPv4 地理位置 |
| `ip2region` | `ip2region.xdb` | IPv4 地理位置备用库 |
| `zxipv6wry` | `zxipv6wry.db` | IPv6 地理位置 |
| `cdn` | `cdn.yml` | CDN 服务商 |

默认配置文件是 `${XDG_CONFIG_HOME:-$HOME/.config}/nali/config.yaml`，数据库目录是 `${XDG_DATA_HOME:-$HOME/.local/share}/nali`。可以使用 `nali info` 查看实际路径和已启用的数据库。

再次运行安装脚本可以重新下载 Nali 和上述数据库，并执行同样的完整性与查询验证。Nali 也提供自己的数据库更新命令，例如：

```sh
nali update --db zxipv6wry
```

数据库来源、镜像地址和选用的查询库都可以在 `config.yaml` 中按 Nali 文档调整。修改配置前建议保留一份备份。

## 常见问题

- **提示缺少命令**：按“环境要求”安装对应的 Termux 包后重新运行脚本。
- **提示架构不支持**：当前脚本只提供 `x86_64` 和 `aarch64` 发布包。
- **安装成功但找不到 `nali`**：将脚本输出的安装目录加入 `PATH`，然后重新打开终端或执行对应的 `export` 命令。
- **下载或校验失败**：检查网络后重试。脚本在校验或查询验证失败时不会替换现有的程序、配置和数据库。
- **数据库正在更新**：等待另一个安装进程结束后再运行，避免同时更新同一数据库目录。

项目主页和完整功能说明见 [zu1k/nali](https://github.com/zu1k/nali)。

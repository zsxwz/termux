# Termux 实用脚本与教程

本项目收集并发布适用于 Android 原生 Termux 的实用脚本和使用教程，涵盖工具安装、环境配置与日常使用技巧，帮助你在手机上更方便地使用命令行工具。

内容将持续更新，每个主题放在独立目录中，并提供对应的使用说明。

## 内容目录

| 目录 | 内容 | 使用说明 |
| --- | --- | --- |
| [codex](codex/) | OpenAI Codex CLI 安装与更新脚本 | [安装、更新及常见问题](codex/readme.md) |
| [xfce4-desktop](xfce4-desktop/) | XFCE 桌面、TigerVNC、Chromium 与中文输入法配置脚本 | [安装与桌面使用教程](xfce4-desktop/README.md) |
| [ohmyzsh](ohmyzsh/) | Termux Zsh 美化与启动优化脚本 | [安装、定制与恢复](ohmyzsh/README.md) |
| [codex-api](codex-api/) | Codex API 配置切换脚本与配置模板 | [配置与使用说明](codex-api/README.md) |
| [offline-tts](offline-tts/) | 听岚 · 手机本地中英文语音合成，支持导出 WAV 和 MP3 | [安装模型与运行服务](offline-tts/readme.md) |
| [tinyasr](tinyasr/) | TinyASR 本地语音识别，支持音视频转文字、流式识别与网页听写 | [安装、命令行与网页使用](tinyasr/readme.md) |

## 运行环境

脚本面向 Android 上的原生 Termux；具体支持的架构、版本及权限要求以各自说明为准。建议将仓库和脚本放在 Termux 私有目录（如 `$HOME`），避免共享存储的执行权限限制。

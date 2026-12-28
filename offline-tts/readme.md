# 听岚 · Termux 离线语音合成

听岚在 Android 手机上用 Kokoro 1.1 和 sherpa-onnx 将中英文文本合成为语音。安装后可断网使用，文本和音频都在本机处理。服务只监听 `127.0.0.1`。

网页提供 103 个音色，支持试听、调节语速、导入 TXT、播放和导出 WAV 或 MP3。每次最多输入 20,000 字，长文会自动分段。

## 安装

使用原生 64 位 ARM 版 Termux，运行 `dpkg --print-architecture` 应显示 `aarch64`。请把项目放在 Termux 的 `$HOME` 下，共享存储可能禁止执行程序。首次安装需要联网，建议为模型、引擎和解压临时文件预留 500 MB 空间，软件包依赖另计。

首次获取仓库时运行以下命令。已有仓库可直接进入下一步。

```bash
pkg install -y git
git clone --depth 1 https://github.com/zsxwz/termux.git "$HOME/termux"
```

进入项目并安装。

```bash
cd "$HOME/termux/offline-tts"
bash setup.sh
```

脚本通过 `pkg` 补齐 Python、Clang、FFmpeg 等依赖，从上游下载 sherpa-onnx 2.0.4 和 Kokoro 1.1 多语言 INT8 模型，校验 SHA-256 后编译并试加载语音引擎。安装结果保存在 `runtime/`，约占 200 MB。下载中断或文件缺失时，重新运行 `bash setup.sh` 即可，已安装完整的组件会复用。

上游发布页：[sherpa-onnx 2.0.4](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.4) · [语音模型](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models)

## 启动和使用

```bash
cd "$HOME/termux/offline-tts"
./tts start
```

在同一部手机的浏览器打开 [http://127.0.0.1:8765](http://127.0.0.1:8765)。首次启动时，如果尚未编译引擎，`./tts start` 会自动运行安装脚本。

1. 输入文字，或导入 UTF-8、GB18030 编码的 TXT 文件。
2. 选择中文女声、中文男声或英文音色，调节语速，点「试听」。
3. 点「合成语音」，完成后可播放或点 WAV、MP3 保存文件。

合成期间请保持 Termux 运行。网页只临时保留最近 5 次合成结果，停止服务前请下载需要保留的音频。

```bash
./tts status   # 查看运行状态
./tts stop     # 停止服务
```

若 8765 已被占用，可指定另一个端口。在同一终端中设置一次，启动、查看状态和停止服务都会使用该端口。

```bash
export TTS_PORT=8766
./tts start
```

此时访问 [http://127.0.0.1:8766](http://127.0.0.1:8766)。在新终端管理该服务时，请重新设置相同的 `TTS_PORT`。默认启动日志在 `runtime/server.log`，自定义端口的日志如 `runtime/server-8766.log`。

## 命令行合成

服务运行时，向 `POST /api/tts` 发送 JSON 即可直接保存音频。

```bash
curl --noproxy '*' -fsS "http://127.0.0.1:${TTS_PORT:-8765}/api/tts" \
  -H 'Content-Type: application/json' \
  -d '{"text":"你好，欢迎使用听岚。","sid":3,"speed":1,"format":"wav"}' \
  -o "$HOME/tinglan.wav"
```

| 参数 | 取值 |
| --- | --- |
| `text` | 必填，最多 20,000 字 |
| `sid` | 英文 0–2、中文女声 3–57、中文男声 58–102，默认 3 |
| `speed` | 0.5–2.0，默认 1 |
| `format` | 默认 `wav`（24 kHz 单声道），也可选 `mp3`（128 kbps），保存时相应修改扩展名 |

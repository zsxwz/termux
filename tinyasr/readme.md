# TinyASR 本地语音识别

在 Android 的 Termux 里把音频或视频转成文字，也可以在手机浏览器里听写。命令行和网页共用模型。安装依赖和下载模型需要联网，之后可离线识别，音频只在本机处理。

## 新机安装

在 Termux 私有目录中安装。首次下载仓库时运行以下命令。已有仓库的用户可直接进入 `tinyasr` 目录，从 `bash setup.sh` 开始。

```bash
pkg update
pkg install -y git
git clone --depth 1 https://github.com/zsxwz/termux.git "$HOME/termux"
cd "$HOME/termux/tinyasr"
bash setup.sh
./asr example.wav
```

脚本按需安装 Node.js、FFmpeg 和 curl，然后调用 `./asr --download`。默认下载语音检测、分段模型和中英文语言包，合计约 70 MiB。模型保存在脚本所在目录。最后一行会将随附的中文示例转成一行简体中文。

只需要中文时，可把安装命令换成 `bash setup.sh zh`。也可以一次指定多种语言，例如 `bash setup.sh zh yue ja`。重复运行会跳过已有文件。

## 命令行

以下命令均在 `tinyasr` 目录运行。默认语言是简体中文，简繁中文共用 `zh.tzf`。

```bash
./asr --help
./asr --list                      # 查看语言代码、下载大小和安装状态
./asr --download yue ja           # 加装粤语和日语
./asr example.wav                 # 整段识别
./asr --traditional example.wav   # 繁体中文，等同于 -l zh-Hant
./asr -l en "interview.mp3"       # 换成自己的英文音频
./asr "video.mp4" > result.txt    # 转写视频的第一条音轨
```

用 `--stream` 按原速识别文件。加上 `--json` 后，每行输出一个事件，`partial` 是预览，`commit` 是已确认的文字。标准输入只接受 16 kHz、单声道、32 位小端浮点裸 PCM。

```bash
./asr --stream example.wav
ffmpeg -v error -i example.wav -ac 1 -ar 16000 -f f32le - | ./asr --stream --json -
```

## 手机网页

```bash
./asr --mic
```

保持 Termux 运行，在本机浏览器打开 [http://127.0.0.1:8101/](http://127.0.0.1:8101/)。服务仅监听本机回环地址。可用 `./asr --mic -l en` 将网页初始语言设为英语。

1. 选择识别语言。缺少语言包时，点「下载语言包」，等到「模型已就绪」。
2. 转写文件时，点「文件识别」→「选择文件」→「开始识别」。此模式无需麦克风权限。浏览器无法解码的文件可用命令行识别。
3. 实时听写时，点「开始听写」，按浏览器提示允许麦克风，结束时点「停止听写」。
4. 点「复制文本」保存结果。回到 Termux 按 `Ctrl+C` 关闭服务。

## 模型与排错

仓库保留了 WebAssembly 引擎和公开示例 `example.wav`。安装时从固定版本的上游下载 `silero_vad.onnx`、`tinypar.tpar` 和所选语言的 `*.tzf` 压缩包，按清单核对 SHA-256 后解压。下载中断或校验失败时，检查网络和剩余空间后重跑安装命令。已安装文件损坏时，先移走对应文件，再运行 `./asr --download` 并指定语言代码。

- [模型来源 TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR/tree/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models) · [版本与校验值](models.json)
- [引擎来源 dkaraush/tinyasr](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84) · [Apache 2.0 许可证](LICENSE)

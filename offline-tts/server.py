"""Local offline text-to-speech service for Termux."""
import array
import json
import os
import re
import secrets
import subprocess
import tempfile
import threading
import wave
from collections import OrderedDict
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RUNTIME = ROOT / "runtime"
MODEL = RUNTIME / "kokoro-int8-multi-lang-v1_1"
HOST, PORT = "127.0.0.1", int(os.environ.get("TTS_PORT") or 8765)
RATE = 24000
MAX_CHARS = 20000
STATIC = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/style.css": ("style.css", "text/css"),
    "/app.js": ("app.js", "text/javascript"),
    "/hills.webp": ("hills.webp", "image/webp"),
    "/icon.png": ("icon.png", "image/png"),
}


def paragraphs(text):
    """Leave room for phoneme expansion in Kokoro's 510-token context."""
    for line in text.splitlines():
        line = " ".join(line.split())
        while line:
            # Prefer full sentences, then clause boundaries, then a hard split.
            cut = len(line)
            if cut > 76:
                for marks in ("。！？!?；;.", "，,、：: "):
                    end = max(line.rfind(mark, 0, 76) for mark in marks)
                    if end >= 0:
                        cut = end + 1
                        break
                else:
                    cut = 76
            part, line = line[:cut].strip(), line[cut:].lstrip()
            if re.search(r"[a-zA-Z0-9\u3400-\u9fff]", part):
                yield part


class SynthesisError(Exception):
    pass


class Engine:
    process = None

    def start(self):
        self.process = subprocess.Popen(
            [RUNTIME / "synth"], cwd=MODEL, stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        if self.process.stdout.readline() != b"24000 103\n":
            self.close()
            raise SynthesisError("语音模型载入失败，请检查安装文件。")

    def close(self):
        if self.process is not None:
            self.process.kill()
            self.process.wait()
            self.process.stdin.close()
            self.process.stdout.close()
            self.process = None

    def generate(self, part, sid, speed):
        if self.process is None or self.process.poll() is not None:
            self.close()
            self.start()
        worker = self.process
        worker.stdin.write(f"{sid} {speed} {part}\n".encode())
        worker.stdin.flush()
        size = int(worker.stdout.readline(16))
        if not 0 < size <= RATE * 2 * 120:
            raise SynthesisError("这段文字无法朗读，请检查生僻字或特殊符号。")
        data = worker.stdout.read(size)
        if len(data) != size:
            raise EOFError
        return data


@dataclass
class Job:
    key: str = field(default_factory=lambda: secrets.token_hex(12))
    state: str = "running"
    done: int = 0
    total: int = 0
    error: str = ""
    peaks: list = field(default_factory=list)
    duration: float = 0
    cancelled: threading.Event = field(default_factory=threading.Event)
    encoding: threading.Lock = field(default_factory=threading.Lock)
    wav: object = None
    mp3: object = None

    def status(self):
        return dict(id=self.key, state=self.state, done=self.done, total=self.total,
                    error=self.error, duration=self.duration, peaks=self.peaks)

    def audio(self, fmt):
        if fmt == "wav":
            return self.wav
        with self.encoding:
            if self.mp3 is None:
                # pread() serves concurrent WAV requests without moving this cursor.
                self.wav.seek(0)
                output = tempfile.TemporaryFile()
                subprocess.run(
                    ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", "pipe:0",
                     "-codec:a", "libmp3lame", "-b:a", "128k", "-f", "mp3", "pipe:1"],
                    stdin=self.wav, stdout=output, stderr=subprocess.DEVNULL, check=True,
                )
                self.mp3 = output
        return self.mp3

    def run(self, parts, sid, speed):
        try:
            # Unlinked files disappear when evicted or when Android ends the process.
            self.wav = tempfile.TemporaryFile()
            peaks = []
            with wave.open(self.wav, "wb") as out:
                out.setparams((1, 2, RATE, 0, "NONE", ""))
                for part in parts:
                    if self.cancelled.is_set():
                        break
                    pcm = engine.generate(part, sid, speed)
                    out.writeframesraw(pcm)
                    samples = array.array("h", pcm)
                    for i in range(0, len(samples), 1200):
                        peaks.append(max(map(abs, samples[i:i + 1200:8])))
                    self.done += 1
                    if self.done < self.total:
                        out.writeframesraw(bytes(int(RATE * 0.12) * 2))
                        peaks.extend([0, 0])
                self.duration = out.tell() / RATE
            self.wav.flush()
            stride = max(1, (len(peaks) + 319) // 320)
            self.peaks = [max(peaks[i:i + stride]) for i in range(0, len(peaks), stride)]
        except (OSError, EOFError, SynthesisError, ValueError) as exc:
            engine.close()
            self.error = str(exc) if isinstance(exc, SynthesisError) else "合成失败，请重试或缩短文本。"
        finally:
            with lock:
                if self.cancelled.is_set():
                    self.state = "cancelled"
                elif self.error or self.done != self.total:
                    self.state = "failed"
                else:
                    self.state = "ready"
                if self.state != "ready":
                    self.wav = None


engine = Engine()
jobs = OrderedDict()
lock = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        # No request logs or input text on disk.
        pass

    def begin(self, code, mime, length):
        self.send_response(code)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(length))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; media-src 'self' blob:; frame-ancestors 'none'; base-uri 'none'; object-src 'none'")

    def reply(self, data, code=200, mime="application/json; charset=utf-8"):
        if not isinstance(data, bytes):
            data = json.dumps(data, ensure_ascii=False).encode()
        self.begin(code, mime, len(data))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def fail(self, code, message):
        self.reply({"error": message}, code)

    def send_audio(self, job, fmt):
        if job.state != "ready":
            return self.fail(409, job.error or "音频尚未生成")
        try:
            audio = job.audio(fmt)
        except (OSError, subprocess.CalledProcessError):
            return self.fail(500, "MP3 转换失败，请下载 WAV。")
        size = os.fstat(audio.fileno()).st_size
        start, end = 0, size - 1
        spec = self.headers.get("Range")
        if spec:
            match = re.fullmatch(r"bytes=([0-9]{0,16})-([0-9]{0,16})", spec)
            if not match or not any(match.groups()):
                return self.fail(416, "无效的播放范围")
            left, right = match.groups()
            if not left:
                start = max(0, size - int(right))
            else:
                start = int(left)
                if right:
                    end = min(end, int(right))
            if start > end:
                return self.fail(416, "无效的播放范围")
        self.begin(206 if spec else 200, "audio/wav" if fmt == "wav" else "audio/mpeg", end - start + 1)
        self.send_header("Accept-Ranges", "bytes")
        if spec:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        disposition = "attachment" if self.path.endswith("?download") else "inline"
        self.send_header("Content-Disposition", f'{disposition}; filename="tinglan-{job.key[:6]}.{fmt}"')
        self.end_headers()
        if self.command == "HEAD":
            return
        while start <= end:
            chunk = os.pread(audio.fileno(), min(65536, end - start + 1), start)
            if not chunk:
                break
            self.wfile.write(chunk)
            start += len(chunk)

    def submit(self):
        if self.headers.get_content_type() != "application/json":
            return self.fail(415, "请使用 application/json")
        length = self.headers.get("Content-Length", "")
        if not length.isdecimal() or len(length) > 6 or int(length) > 256000:
            return self.fail(413, "请求过大或缺少长度")
        try:
            data = json.loads(self.rfile.read(int(length)))
        except (ValueError, RecursionError):
            return self.fail(400, "JSON 格式错误")
        if not isinstance(data, dict):
            return self.fail(400, "请求格式错误")
        text = data.get("text")
        sid, speed = data.get("sid", 3), data.get("speed", 1)
        fmt = data.get("format", "wav")
        if not isinstance(text, str) or len(text) > MAX_CHARS or re.search(r"[\0\ud800-\udfff]", text):
            return self.fail(400, "请输入不超过 20,000 字的文本")
        if type(sid) is not int or not 0 <= sid <= 102:
            return self.fail(400, "音色编号应为 0 到 102")
        if type(speed) not in (float, int) or not 0.5 <= speed <= 2:
            return self.fail(400, "语速应为 0.5 到 2.0")
        if fmt not in ("wav", "mp3"):
            return self.fail(400, "格式应为 wav 或 mp3")
        parts = list(paragraphs(text))
        if not parts:
            return self.fail(400, "请输入可朗读的中文、英文或数字")
        with lock:
            busy = any(item.state == "running" for item in jobs.values())
            if not busy:
                job = Job(total=len(parts))
                jobs[job.key] = job
                while self.path == "/api/jobs" and len(jobs) > 5:
                    jobs.popitem(last=False)
        if busy:
            return self.fail(409, "正在合成其他语音，请稍后再试")
        if self.path == "/api/jobs":
            threading.Thread(target=job.run, args=(parts, sid, speed), daemon=True).start()
            return self.reply(job.status(), 202)
        job.run(parts, sid, speed)
        with lock:
            jobs.pop(job.key, None)
        self.send_audio(job, fmt)

    def handle_request(self):
        host = self.headers.get("Host")
        if host not in (f"{HOST}:{PORT}", f"localhost:{PORT}") or self.headers.get("Origin") not in (None, f"http://{host}"):
            return self.fail(403, "仅限本机访问")
        if self.command == "POST" and self.path in ("/api/tts", "/api/jobs"):
            return self.submit()
        read = self.command in ("GET", "HEAD")
        if read and self.path in STATIC:
            filename, mime = STATIC[self.path]
            return self.reply((ROOT / "web" / filename).read_bytes(), mime=mime)
        if read and self.path == "/api/health":
            return self.reply(dict(model="Kokoro 1.1", voices=103, rate=RATE, pid=os.getpid()))
        match = re.fullmatch(r"/api/jobs/([0-9a-f]{24})(?:\.(wav|mp3)(?:\?download)?)?", self.path)
        if match and (read or self.command == "DELETE"):
            key, fmt = match.groups()
            with lock:
                job = jobs.get(key)
                if job and self.command == "DELETE" and job.state == "running":
                    job.cancelled.set()
                    worker = engine.process
                    if worker is not None:
                        worker.kill()
            if not job:
                return self.fail(404, "音频已过期，请重新合成")
            if read and fmt:
                return self.send_audio(job, fmt)
            return self.reply(job.status())
        self.fail(404, "找不到此地址")

    def dispatch(self):
        try:
            self.handle_request()
        except (BrokenPipeError, ConnectionResetError):
            pass

    do_GET = do_HEAD = do_POST = do_DELETE = dispatch


if __name__ == "__main__":
    os.umask(0o077)
    with ThreadingHTTPServer((HOST, PORT), Handler) as server:
        engine.start()
        print(f"听岚已启动  http://{HOST}:{PORT}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            engine.close()

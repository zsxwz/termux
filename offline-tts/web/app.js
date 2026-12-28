"use strict";
const byId = id => document.getElementById(id);
const text = byId("text");
const speaker = byId("speaker");
const speed = byId("speed");
const preview = byId("preview");
const make = byId("make");
const audio = byId("audio");
const audition = byId("audition");
const play = byId("play");
const seek = byId("seek");
const groups = [...byId("groups").children];
const examples = [
  "清晨，山谷里还浮着一层薄雾。风吹过松林，传来细碎的沙沙声。\n\n我推开窗，听见了第一声鸟鸣。",
  "傍晚六点，最后一班渡船靠了岸。沿河的小店陆续亮起灯来，空气里飘着桂花和热茶的香气。",
  "欢迎来到听岚。今天，我们来读一句英文。\n\nEvery long journey begins with a single step. 千里之行，始于足下。"
];
let example = 0;
let backup = "";
let busy = "";
let cancelled = false;
let result = null;
let online = false;
let previewUrl = "";

const icons = {
  help: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M9 9a3 3 0 1 1 4.5 2.6Q12 12.5 12 14M12 17v.1",
  pen: "M13 5H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7M9 15l1-4 8.5-8.5a2.12 2.12 0 0 1 3 3L13 14Z",
  repeat: "M3 11A9 9 0 0 1 19 6l2 3m0-5v5h-5M21 13A9 9 0 0 1 5 18l-2-3m0 5v-5h5",
  trash: "M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7",
  file: "M14 2H5v20h14V7ZM14 2v6h5M12 18v-7m-3 3 3-3 3 3",
  controls: "M3 7h4m5 0h9M3 17h10m5 0h3M7 7a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M13 17a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0",
  reset: "M3 4v6h6M3.6 9A9 9 0 1 1 4 16",
  down: "M5 9l7 7 7-7",
  listen: "M3 15v-3a9 9 0 0 1 18 0v3M3 13h4v8H5a2 2 0 0 1-2-2ZM21 13h-4v8h2a2 2 0 0 0 2-2Z",
  wave: "M2 10v4m4-8v12m4-16v20m4-16v12m4-14v16m4-11v6",
  play: "M7 4.5Q7 3.1 8.3 4L20 11.1Q21.6 12 20 12.9L8.3 20Q7 20.9 7 19.5Z",
  pause: "M6 4h4v16H6ZM14 4h4v16h-4Z",
  stop: "M5 5h14v14H5Z",
  download: "M12 2v13m-5-5 5 5 5-5M3 15v5h18v-5",
  shield: "M12 2l8 3v6q0 7-8 11-8-4-8-11V5ZM8 11l3 3 5-5",
  close: "M5 5l14 14M5 19 19 5"
};
function icon(element, name) {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 72;
  const ctx = canvas.getContext("2d");
  ctx.scale(3, 3);
  ctx.strokeStyle = ctx.fillStyle = getComputedStyle(element).color;
  ctx.lineCap = ctx.lineJoin = "round";
  ctx.lineWidth = 1.8;
  const path = new Path2D(icons[name]);
  if (["play", "pause", "stop"].includes(name)) ctx.fill(path);
  else ctx.stroke(path);
  element.replaceChildren(canvas);
}
document.querySelectorAll("[data-icon]").forEach(el => icon(el, el.dataset.icon));

function notice(message = "") {
  byId("notice").textContent = message;
  byId("notice").hidden = !message;
}

function updateText() {
  const n = Array.from(text.value).length;
  byId("count").firstElementChild.textContent = n.toLocaleString("en-US");
  byId("count").classList.toggle("invalid", n > 20000);
  if (!busy) make.disabled = !online || n > 20000 || !text.value.trim();
  byId("clear").lastElementChild.textContent = backup ? "撤销" : "清空";
  byId("clear").disabled = !backup && !n;
}
function replaceText(value) {
  if (text.value && !examples.includes(text.value)) backup = text.value;
  text.value = value;
  text.scrollTop = 0;
  notice();
  updateText();
}
text.value = examples[0];
text.oninput = () => { backup = ""; notice(); updateText(); };
byId("example").onclick = () => {
  example = (example + 1) % examples.length;
  replaceText(examples[example]);
};
byId("clear").onclick = () => {
  if (backup) {
    text.value = backup;
    text.oninput();
  } else {
    replaceText("");
    text.focus();
  }
};
byId("import").onclick = () => byId("file").click();
byId("file").onchange = async event => {
  const file = event.target.files[0];
  if (!file) return;
  event.target.value = "";
  if (file.size > 100000) return notice("文件过大，请分成每段不超过 20,000 字的文本。");
  try {
    const bytes = await file.arrayBuffer();
    let content;
    try {
      content = new TextDecoder("utf-8", {fatal: true}).decode(bytes);
    } catch {
      content = new TextDecoder("gb18030", {fatal: true}).decode(bytes);
    }
    if (content.includes("\0")) throw new Error();
    replaceText(content);
  } catch {
    notice("无法读取文件，请选择 UTF-8 或 GB18030 编码的 TXT 文件。");
  }
};

function speedDisplay() {
  byId("value").value = Number(speed.value).toFixed(1) + "×";
  speed.style.setProperty("--pct", ((speed.value - 0.5) / 1.5 * 100) + "%");
}
function selectGroup(index) {
  audition.pause();
  groups.forEach((button, i) => button.setAttribute("aria-pressed", i === index));
  const first = [3, 58, 0][index];
  const count = [55, 45, 3][index];
  const english = ["Maple · 美式", "Sol · 美式", "Vale · 英式"];
  speaker.replaceChildren();
  for (let i = 0; i < count; i++) {
    const name = index === 2 ? english[i] : (index ? "男声 " : "女声 ") + String(i + 1).padStart(2, "0");
    speaker.add(new Option(name, first + i));
  }
  byId("portrait").style.backgroundPositionX = ["67%", "91%", "54%"][index];
}
groups.forEach((button, i) => button.onclick = () => selectGroup(i));
speaker.onchange = () => audition.pause();
speed.oninput = () => { audition.pause(); speedDisplay(); };
byId("reset").onclick = () => {
  selectGroup(0);
  speed.value = 1;
  speedDisplay();
};
byId("help").onclick = () => byId("guide").showModal();

function controls(mode) {
  busy = mode;
  for (const el of [speaker, ...groups, speed, byId("reset")]) el.disabled = !!mode;
  make.classList.toggle("busy", mode === "synth");
  make.disabled = mode === "preview";
  make.lastElementChild.textContent = mode === "synth" ? "取消合成" : "合成语音";
  icon(make.firstElementChild, mode === "synth" ? "stop" : "wave");
  preview.disabled = !online || !!mode;
  preview.lastElementChild.textContent = mode === "preview" ? "加载中" : "试听";
  byId("progress").hidden = mode !== "synth";
  updateText();
}

async function health() {
  try {
    const response = await fetch("/api/health", {signal: AbortSignal.timeout(3500)});
    online = response.ok && (await response.json()).voices === 103;
  } catch {
    online = false;
  }
  byId("connection").classList.toggle("online", online);
  byId("connection").textContent = online ? "本机就绪" : "连接中断";
  if (!busy) controls("");
  if (!online) setTimeout(health, 4000);
}
async function request(url, options = {}) {
  let response;
  try {
    response = await fetch(url, options);
  } catch {
    health();
    throw new Error("本机服务连接中断，请检查 Termux。");
  }
  if (!response.ok) throw new Error((await response.json()).error || "请求失败");
  return response;
}
function synthesize(url, input) {
  return request(url, {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify({text: input, sid: Number(speaker.value), speed: Number(speed.value)})
  });
}

preview.onclick = async () => {
  if (!audition.paused) return audition.pause();
  audio.pause();
  notice();
  controls("preview");
  try {
    const phrase = Number(speaker.value) <= 2 ? "A soft wind moves through the trees." : "你好，听听我的声音。";
    const response = await synthesize("/api/tts", phrase);
    if (previewUrl) URL.revokeObjectURL(previewUrl);
    previewUrl = URL.createObjectURL(await response.blob());
    audition.src = previewUrl;
    await audition.play();
  } catch (error) {
    notice(error.name === "NotAllowedError" ? "请允许浏览器在本页播放声音。" : error.message);
  } finally {
    controls("");
    if (!audition.paused) preview.lastElementChild.textContent = "停止";
  }
};
audition.onpause = () => { if (!busy) preview.lastElementChild.textContent = "试听"; };

const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
make.onclick = async () => {
  if (busy === "synth") {
    cancelled = true;
    make.disabled = true;
    make.lastElementChild.textContent = "正在停止";
    return;
  }
  audition.pause();
  audio.pause();
  notice();
  cancelled = false;
  controls("synth");
  const bar = byId("progress").querySelector("progress");
  const info = byId("progress").querySelector("span");
  bar.removeAttribute("value");
  info.textContent = "正在分段…";
  const voice = speaker.selectedOptions[0].text + " · " + byId("value").value;
  try {
    let job = await (await synthesize("/api/jobs", text.value)).json();
    const jobUrl = "/api/jobs/" + job.id;
    let sentCancel = false;
    while (job.state === "running") {
      info.textContent = "合成中 · " + job.done + " / " + job.total + " 段";
      if (job.done) bar.value = job.done / job.total;
      await delay(450);
      const stop = cancelled && !sentCancel;
      if (stop) sentCancel = true;
      job = await (await request(jobUrl, {method: stop ? "DELETE" : "GET"})).json();
    }
    if (cancelled || job.state === "cancelled") return;
    if (job.state !== "ready") throw new Error(job.error);
    result = job;
    audio.src = jobUrl + ".wav";
    byId("title").textContent = voice;
    byId("duration").textContent = clock(job.duration);
    seek.max = job.duration;
    play.disabled = seek.disabled = false;
    for (const format of ["wav", "mp3"]) {
      const link = byId(format);
      link.href = jobUrl + "." + format + "?download";
      link.removeAttribute("aria-disabled");
      icon(link.firstElementChild, "download");
    }
    playback();
    updateTrack();
    if (byId("mp3").getBoundingClientRect().bottom > innerHeight) {
      document.querySelector(".player").scrollIntoView({block: "nearest", behavior: "smooth"});
    }
  } catch (error) {
    notice(error.message);
  } finally {
    controls("");
  }
};

function clock(time) {
  return [Math.floor(time / 60), Math.floor(time % 60)].map(v => String(v).padStart(2, "0")).join(":");
}
function draw() {
  const canvas = byId("peaks");
  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  const scale = devicePixelRatio;
  canvas.width = width * scale;
  canvas.height = height * scale;
  const ctx = canvas.getContext("2d");
  ctx.scale(scale, scale);
  const bars = Math.floor(width / 5);
  const data = result?.peaks || [];
  const peak = Math.max(...data, 1);
  for (let i = 0; i < bars; i++) {
    const start = Math.floor(i * data.length / bars);
    const end = Math.ceil((i + 1) * data.length / bars);
    const value = result ? Math.sqrt(Math.max(...data.slice(start, end), 0) / peak)
      : .16 + .48 * Math.abs(Math.sin(i * .29) * Math.sin(i * 7.11) * Math.cos(i * .09));
    const h = Math.max(3, value * (height - 2));
    ctx.fillStyle = result ? (i < bars * seek.value / seek.max ? "#14604c" : "#99b6a9") : "#d5dfd8";
    ctx.beginPath();
    ctx.roundRect(i * 5, (height - h) / 2, 3, h, 1.5);
    ctx.fill();
  }
}
function updateTrack() {
  seek.value = audio.currentTime;
  byId("position").textContent = clock(audio.currentTime);
  draw();
}
function playback() {
  play.setAttribute("aria-label", audio.paused ? "播放" : "暂停");
  icon(play.firstElementChild, audio.paused ? "play" : "pause");
}
play.onclick = async () => {
  audition.pause();
  if (!audio.paused) return audio.pause();
  try {
    await audio.play();
  } catch {
    notice("播放失败，请重新合成。");
  }
};
audio.onplay = audio.onpause = playback;
audio.ontimeupdate = updateTrack;
audio.onerror = () => notice("音频已过期或无法播放，请重新合成。");
seek.oninput = () => { audio.currentTime = Number(seek.value); updateTrack(); };
new ResizeObserver(draw).observe(byId("peaks"));
selectGroup(0);
speedDisplay();
controls("");
health();

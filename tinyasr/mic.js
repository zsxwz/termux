'use strict';

const get = id => document.getElementById(id);
const language = get('language');
const pack = get('pack');
const download = get('download');
const toggle = get('toggle');
const file = get('file');
const recognize = get('recognize');
const statusLine = get('status');
const text = get('text');
const final = document.createTextNode('');
const partial = document.createElement('span');
partial.id = 'partial';

let languages = new Map();
let catalogRequest = 0;
let live = true;
let phase;
let worker;
let context, stream, capture;
let audio, offset;
let separator = '';

function statusMessage(message, error = false) {
  statusLine.textContent = message;
  statusLine.classList.toggle('error', error);
}

function setPhase(next, message, error = false) {
  phase = next;
  const busy = !['loading', 'missing', 'ready', 'failed'].includes(phase);
  const recording = phase === 'recording';
  const processing = phase === 'decoding' || phase === 'recognizing';
  language.disabled = busy || !languages.size;
  get('fileMode').disabled = get('micMode').disabled = language.disabled;
  download.disabled = file.disabled = busy;
  toggle.disabled = phase !== 'ready' && !recording;
  toggle.textContent = recording ? '停止听写' : '开始听写';
  toggle.setAttribute('aria-pressed', String(recording));
  recognize.disabled = !processing && (phase !== 'ready' || !file.files.length);
  recognize.textContent = processing ? '取消识别' : '开始识别';
  recognize.classList.toggle('cancel', processing);
  get('clear').disabled = get('copy').disabled = busy || !final.length;
  statusMessage(message, error);
}

function size(item) {
  return (item.bytes / 1048576).toFixed(1) + ' MiB';
}

function showLanguages(data) {
  const selected = language.value || data.defaultLanguage;
  languages = new Map(data.languages.map(item => [item.code, item]));
  const installed = document.createElement('optgroup');
  const available = document.createElement('optgroup');
  installed.label = '已安装';
  available.label = '未安装';
  const variants = { 'zh-Hans': '中文（简体）', 'zh-Hant': '中文（繁体）' };
  for (const item of data.languages.sort((a, b) => a.name.localeCompare(b.name, 'zh-CN'))) {
    const label = (variants[item.code] || item.name) + ' · ' + item.code;
    if (item.installed) installed.append(new Option(label, item.code));
    else available.append(new Option(label + ' · ' + size(item), item.code));
  }
  language.replaceChildren(installed, available);
  language.value = selected;
}

async function updateCatalog(action = 'initial') {
  const request = ++catalogRequest;
  const install = action === 'download';
  const background = action === 'refresh';
  const url = install ? '/api/download?lang=' + encodeURIComponent(language.value) : '/api/languages';
  if (install) setPhase('installing', '正在下载并校验语言包…');
  else if (!background) setPhase('catalog', '正在读取语言列表…');
  let message = '下载失败，请检查本地服务后重试。';
  try {
    const response = await fetch(url, { method: install ? 'POST' : 'GET' });
    const data = await response.json();
    if (request !== catalogRequest) return;
    if (!response.ok) {
      if (data.error) message = data.error;
      throw new Error(message);
    }
    if (background && phase !== 'ready' && phase !== 'missing') return;
    const before = languages.get(language.value);
    showLanguages(data);
    if (!background || before.installed !== languages.get(language.value).installed) loadModel();
  } catch {
    if (background) return;
    if (install) setPhase('missing', message, true);
    else setPhase('failed', '无法读取语言列表，请检查本地服务后刷新。', true);
  }
}

function loadModel() {
  worker?.terminate();
  worker = null;
  audio = null;
  const item = languages.get(language.value);
  pack.hidden = false;
  pack.classList.toggle('installed', item.installed);
  pack.textContent = item.installed ? '已安装' : '未安装';
  download.hidden = item.installed;
  if (!item.installed) {
    download.textContent = '下载语言包 · ' + size(item);
    setPhase('missing', '下载并校验后即可使用，网页和命令行共用此语言包。');
    return;
  }

  setPhase('loading', '正在加载本机模型…');
  try {
    const current = new Worker('/mic-worker.js');
    worker = current;
    current.onerror = () => {
      if (worker === current) fail();
    };
    current.onmessage = ({ data }) => {
      if (worker === current) receive(data);
    };
    current.postMessage({ type: 'load', language: item.code, live });
  } catch {
    fail();
  }
}

function setMode(microphone) {
  if (live === microphone) return;
  live = microphone;
  get('micMode').setAttribute('aria-pressed', String(live));
  get('fileMode').setAttribute('aria-pressed', String(!live));
  get('fileControls').hidden = live;
  toggle.hidden = !live;
  text.dataset.hint = live ? '听写中的浅色文字会随识别更新' : '支持浏览器可解码的音频，如 WAV、MP3';
  loadModel();
}

function release() {
  if (capture) {
    capture.port.onmessage = null;
    capture.disconnect();
  }
  stream?.getTracks().forEach(track => track.stop());
  if (context && context.state !== 'closed') context.close();
  stream = context = capture = null;
}

function stop() {
  if (phase === 'opening') {
    release();
    setPhase('ready', '听写已停止');
    return;
  }
  if (phase !== 'recording') return;
  release();
  setPhase('finishing', '正在确认最后一句…');
  worker.postMessage({ type: 'finish' });
}

async function start() {
  setPhase('opening', '正在打开麦克风…');
  let session;
  try {
    session = new AudioContext({ sampleRate: 16000 });
    context = session;
    await session.resume();
    await session.audioWorklet.addModule('/capture.js');
    if (context !== session) return;
    const input = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1 } });
    if (context !== session) {
      input.getTracks().forEach(track => track.stop());
      return;
    }
    stream = input;
    stream.getAudioTracks()[0].onended = stop;
    const source = context.createMediaStreamSource(stream);
    capture = new AudioWorkletNode(context, 'microphone-input', { numberOfOutputs: 0 });
    separator = final.length ? '\n' : '';
    worker.postMessage({ type: 'start' });
    capture.port.onmessage = ({ data }) => worker.postMessage(data.buffer, [data.buffer]);
    source.connect(capture);
    setPhase('recording', '正在听写…');
  } catch (error) {
    if (session && context !== session) return;
    release();
    setPhase('ready', error.name === 'NotAllowedError' ? '请允许浏览器和本站使用麦克风。' :
      '无法打开麦克风，请检查设备和本地服务。', true);
  }
}

function clearText() {
  separator = final.data = partial.textContent = '';
  text.replaceChildren();
}

// The decoder resamples to 16 kHz. Wait for the worker before sending each mono chunk.
function sendChunk() {
  if (offset === audio.length) {
    audio = null;
    statusMessage('正在整理识别结果…');
    worker.postMessage({ type: 'finish' });
    return;
  }
  statusMessage('正在识别文件… ' + Math.floor(offset / audio.length * 100) + '%');
  const length = Math.min(16000 * 5, audio.length - offset);
  const mono = new Float32Array(length);
  for (let channel = 0; channel < audio.numberOfChannels; channel++) {
    const samples = audio.getChannelData(channel);
    for (let i = 0; i < length; i++) mono[i] += samples[offset + i] / audio.numberOfChannels;
  }
  offset += length;
  worker.postMessage(mono.buffer, [mono.buffer]);
}

async function recognizeFile() {
  const current = worker;
  setPhase('decoding', '正在解码本地文件…');
  try {
    const decoder = new OfflineAudioContext(1, 1, 16000);
    const bytes = await file.files[0].arrayBuffer();
    if (current !== worker) return;
    const buffer = await decoder.decodeAudioData(bytes);
    if (current !== worker) return;
    audio = buffer;
    offset = 0;
    clearText();
    setPhase('recognizing', '正在识别文件…');
    worker.postMessage({ type: 'start' });
    sendChunk();
  } catch {
    if (current === worker) setPhase('ready', '文件无法解码，请选择含音轨的文件或转换为 WAV 后重试。', true);
  }
}

function fail() {
  worker?.terminate();
  worker = audio = null;
  release();
  partial.textContent = '';
  setPhase('failed', '模型运行失败，请检查本地服务后刷新页面。', true);
}

function receive(data) {
  if (data.type === 'ready') return setPhase('ready', '模型已就绪');
  if (data.type === 'error') return fail();
  if (data.type === 'next') return sendChunk();
  if (data.type === 'done') {
    partial.textContent = '';
    if (!final.length) text.replaceChildren();
    const message = live ? '听写已停止' : '文件识别完成';
    return setPhase('ready', final.length ? message : '未检测到可识别的语音。');
  }
  if (!text.hasChildNodes()) text.append(final, partial);
  if (data.type === 'commit') {
    final.appendData(separator + data.text);
    separator = partial.textContent = '';
  } else {
    partial.textContent = data.text ? separator + data.text : '';
  }
  text.scrollTop = text.scrollHeight;
}

language.onchange = loadModel;
download.onclick = () => updateCatalog('download');
get('micMode').onclick = () => setMode(true);
get('fileMode').onclick = () => setMode(false);
toggle.onclick = () => phase === 'recording' ? stop() : start();
file.onchange = () => {
  get('filename').textContent = file.files[0]?.name || '未选择文件';
  if (phase === 'ready') {
    const replace = file.files.length && final.length;
    setPhase('ready', replace ? '识别新文件会替换当前结果。' : '模型已就绪');
  }
};
recognize.onclick = () => phase === 'ready' ? recognizeFile() : loadModel();
get('clear').onclick = () => {
  clearText();
  setPhase(phase, phase === 'ready' ? '模型已就绪' : statusLine.textContent);
};
get('copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText(final.data);
    statusMessage('已复制');
  } catch {
    statusMessage('请长按文字复制');
  }
};
addEventListener('pagehide', stop);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && (phase === 'ready' || phase === 'missing')) updateCatalog('refresh');
});
updateCatalog();

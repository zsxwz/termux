importScripts('/engine.js');

let engine;
let language;
let live;
let hasText = false;

async function readAsset(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error('模型文件读取失败。');
  return new Uint8Array(await response.arrayBuffer());
}

function display(events) {
  for (const event of events) {
    if (event.type === 'commit' && event.words.length) {
      postMessage({ type: 'commit', text: wordsText(event.words, hasText) });
      hasText = true;
    } else if (event.type === 'partial') {
      postMessage({ type: 'partial', text: wordsText([...event.open, ...event.tail], hasText) });
    }
  }
}

onmessage = async ({ data }) => {
  try {
    if (data.type === 'load') {
      language = data.language;
      live = data.live !== false;
      const paths = ['/tinyasr.wasm', '/model.tzf?lang=' + encodeURIComponent(language), '/silero_vad.onnx'];
      if (!live) paths.push('/tinypar.tpar');
      const assets = await Promise.all(paths.map(readAsset));
      engine = new TinyASR(...assets);
      postMessage({ type: 'ready' });
    } else if (data.type === 'start') {
      hasText = false;
      engine.start(language, live);
    } else if (data.type === 'finish') {
      display(engine.finish());
      engine.end();
      postMessage({ type: 'done' });
    } else if (data instanceof ArrayBuffer) {
      display(engine.push(new Uint8Array(data)));
      if (!live) postMessage({ type: 'next' });
    }
  } catch {
    postMessage({ type: 'error' });
    self.close();
  }
};

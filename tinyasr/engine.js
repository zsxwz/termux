// Shared by the Termux CLI and the local microphone page's Web Worker.
// dkaraush/tinyasr@c2e03f2, web/tinyasr-relaxed.wasm, C API v10.
function wordsText(words, preceding = false) {
  let text = '';
  for (const word of words) {
    if ((text || preceding) && !word.join) text += ' ';
    text += word.text;
  }
  return text;
}

class TinyASR {
  constructor(wasm, weights, vad, paragraphs) {
    const instance = new WebAssembly.Instance(new WebAssembly.Module(wasm), {
      env: { now: () => performance.now() / 1000 }
    });
    const api = this.api = instance.exports;
    this.model = this.withBytes(weights, (data, len) =>
      this.withBytes(vad, (voice, size) =>
        this.checked((err, n) => api.tinyasr_load(data, len, voice, size, err, n))));
    // Live commits must stay final. Only file mode needs full-text paragraph reformatting.
    if (paragraphs) {
      this.withBytes(paragraphs, (ptr, size) =>
        this.checked((err, n) => api.tinyasr_set_para(this.model, ptr, size, err, n)));
    }
  }

  withBytes(bytes, run) {
    const ptr = this.api.tinyasr_alloc(bytes.length);
    if (!ptr) throw new Error('推理内存不足。');
    try {
      // A WASM allocation can grow memory and invalidate earlier views.
      new Uint8Array(this.api.memory.buffer, ptr, bytes.length).set(bytes);
      return run(ptr, bytes.length);
    } finally {
      this.api.tinyasr_dealloc(ptr, bytes.length);
    }
  }

  string(ptr) {
    if (!ptr) throw new Error('TinyASR 返回空指针。');
    const bytes = new Uint8Array(this.api.memory.buffer, ptr);
    return new TextDecoder().decode(bytes.subarray(0, bytes.indexOf(0)));
  }

  checked(create) {
    return this.withBytes(new Uint8Array(512), (err, size) => {
      const result = create(err, size);
      if (!result) throw new Error(this.string(err) || 'TinyASR 初始化失败。');
      return result;
    });
  }

  start(language, live) {
    const api = this.api;
    const bytes = new TextEncoder().encode(language + '\0');
    this.live = live;
    this.handle = this.withBytes(bytes, code => this.checked((err, n) => {
      if (live) return api.tinyasr_session_new(this.model, code, api.tinyasr_clock(), 4, 0, err, n);
      return api.tinyasr_file_new(this.model, code, 4, err, n);
    }));
  }

  drainFile() {
    const events = [];
    let ptr;
    while ((ptr = this.api.tinyasr_file_next(this.handle))) {
      events.push({ type: 'commit', words: JSON.parse(this.string(ptr)) });
    }
    return events;
  }

  // Input is the byte view of little-endian float32 PCM, 16 kHz, mono.
  push(bytes) {
    return this.withBytes(bytes, (ptr, size) => {
      if (this.live) {
        const result = this.api.tinyasr_session_push(this.handle, ptr, size / 4);
        return JSON.parse(this.string(result));
      }
      this.api.tinyasr_file_push(this.handle, ptr, size / 4);
      return this.drainFile();
    });
  }

  finish() {
    if (this.live) {
      return JSON.parse(this.string(this.api.tinyasr_session_finish(this.handle)));
    }
    this.api.tinyasr_file_finish(this.handle);
    return this.drainFile();
  }

  end() {
    if (this.live) this.api.tinyasr_session_free(this.handle);
    else this.api.tinyasr_file_free(this.handle);
    this.handle = 0;
  }

  close() {
    if (this.handle) this.end();
    this.api.tinyasr_free(this.model);
  }
}

if (typeof module !== 'undefined') module.exports = { TinyASR, wordsText };

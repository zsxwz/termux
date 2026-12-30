const { createServer } = require('node:http');
const { createReadStream } = require('node:fs');
const { extname, join } = require('node:path');
const { catalog, language, download } = require('./packs');

module.exports = function serve(lang) {
  const host = '127.0.0.1';
  const port = 8101;
  const address = host + ':' + port;
  const origin = 'http://' + address;
  const files = new Map([
    ['/', 'mic.html'],
    ['/mic.js', 'mic.js'],
    ['/mic-worker.js', 'mic-worker.js'],
    ['/capture.js', 'capture.js'],
    ['/engine.js', 'engine.js'],
    ['/tinyasr.wasm', 'tinyasr.wasm'],
    ['/tinypar.tpar', 'tinypar.tpar'],
    ['/silero_vad.onnx', 'silero_vad.onnx']
  ]);
  const types = {
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.wasm': 'application/wasm'
  };
  const server = createServer(async (req, res) => {
    const [route, query] = req.url.split('?', 2);
    const installing = req.method === 'POST' && route === '/api/download';
    if (req.headers.host !== address || (req.method !== 'GET' && !installing) ||
        (installing && req.headers.origin !== origin)) {
      res.writeHead(403).end();
      return;
    }
    req.resume();
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    res.setHeader('X-Frame-Options', 'DENY');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    function json(status, data) {
      res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' }).end(JSON.stringify(data));
    }
    let file = files.get(route);
    if (installing || route === '/model.tzf') {
      const code = new URLSearchParams(query).get('lang');
      let selected;
      try {
        selected = language(code ?? (installing ? '' : lang.code));
      } catch {
        return json(400, { error: '请选择支持的语言。' });
      }
      if (installing) {
        try {
          await download([selected.code]);
        } catch (error) {
          const message = error.code ? '安装失败，请检查本机存储空间和权限。' : error.message;
          return json(502, { error: message });
        }
      }
      file = selected.file;
    }
    if (route === '/api/languages' || installing) {
      return json(200, { defaultLanguage: lang.code, languages: catalog() });
    }
    if (!file) {
      res.writeHead(404).end();
      return;
    }
    res.setHeader('Content-Type', types[extname(file)] || 'application/octet-stream');
    const stream = createReadStream(join(__dirname, file));
    stream.on('error', error => {
      if (res.headersSent) res.destroy();
      else res.writeHead(error.code === 'ENOENT' ? 404 : 500).end();
    });
    res.on('close', () => stream.destroy());
    stream.pipe(res);
  });
  server.on('error', error => {
    console.error(error.code === 'EADDRINUSE' ? port + ' 端口被占用，请先关闭已有的听写服务。' : error.code);
    process.exitCode = 1;
  });
  server.listen(port, host, () => {
    console.log('在本机浏览器打开 ' + origin + '/  默认语言 ' + lang.code);
    console.log('可选择语言、开始听写或识别本地文件。按 Ctrl+C 关闭本地网页服务。');
  });
};

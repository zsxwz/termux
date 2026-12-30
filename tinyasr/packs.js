// Match the language choices of dkaraush/tinyasr@c2e03f2's web demo.
// Use the dedicated Bengali pack for bn, and map fa to the current Persian model.
const { existsSync, mkdtempSync, createReadStream, createWriteStream, renameSync, rmSync } = require('node:fs');
const { join } = require('node:path');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { pipeline } = require('node:stream/promises');
const { createHash } = require('node:crypto');
const { createGunzip } = require('node:zlib');
const { revision, shared, packs } = require('./models.json');
const models = { ...shared, ...packs };
const sharedFiles = Object.keys(shared);
const run = promisify(execFile);
const pending = new Map();

const aliases = new Map([
  ['zh', 'zh-Hans'], ['uz', 'uz-Latn'], ['no', 'no-Bokmål'],
  ['nb', 'no-Bokmål'], ['nn', 'no-Nynorsk'], ['sr-latn', 'sr_latn']
]);
const byCode = new Map();
for (const [file, pack] of Object.entries(packs)) {
  for (const code of pack.languages) {
    byCode.set(code.toLowerCase(), { code, file, path: join(__dirname, file) });
  }
}

function language(input) {
  const code = (aliases.get(input.toLowerCase()) || input).toLowerCase();
  if (!byCode.has(code)) throw new Error('未知语言，请用 ./asr --list 查看代码。');
  return byCode.get(code);
}

const names = new Intl.DisplayNames(['zh-CN'], { type: 'language' });

function installed(path, live = false) {
  return existsSync(path) && sharedFiles.every(file =>
    (live && file === 'tinypar.tpar') || existsSync(join(__dirname, file)));
}

function catalog() {
  return Array.from(byCode.values(), ({ code, file, path }) => ({
    code,
    name: names.of(code.split(/[-_]/)[0]),
    installed: installed(path),
    bytes: packs[file].bytes
  }));
}

function list() {
  for (const [file, pack] of Object.entries(packs)) {
    const ready = installed(join(__dirname, file));
    const state = ready ? '已安装' : (pack.bytes / 1048576).toFixed(1) + ' MiB';
    const langs = new Set(pack.languages.map(code => names.of(code.split(/[-_]/)[0])));
    console.log(state, file, [...langs].join('、'), pack.languages.join(' '));
  }
}

async function install(file) {
  const dir = mkdtempSync(join(__dirname, '.download-'));
  try {
    const archive = join(dir, file + '.gz');
    const url = `https://huggingface.co/TelegramMessenger/TinyASR/resolve/${revision}/models/${file}.gz`;
    console.error('正在下载', file);
    try {
      await run('curl', [
        '-q', '-fsSL', '--proto', '=https', '--retry', '2', '--connect-timeout', '15',
        '--max-time', '300', '--output', archive, url
      ]);
    } catch {
      throw new Error(file + ' 下载失败，请检查网络后重试。');
    }
    const hash = createHash('sha256');
    for await (const chunk of createReadStream(archive)) hash.update(chunk);
    if (hash.digest('hex') !== models[file].sha256) {
      throw new Error(file + ' 下载校验失败。');
    }
    const unpacked = join(dir, file);
    await pipeline(createReadStream(archive), createGunzip(), createWriteStream(unpacked, { mode: 0o600 }));
    renameSync(unpacked, join(__dirname, file));
    console.log(file, '安装成功');
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

async function download(codes) {
  if (!codes.length) throw new Error('请指定语言，例如 ./asr --download en yue');
  const files = new Set([...sharedFiles, ...codes.map(code => language(code).file)]);
  for (const file of files) {
    if (existsSync(join(__dirname, file))) {
      console.log(file, '已安装');
      continue;
    }
    // Several language codes and browser tabs can request the same weights.
    if (!pending.has(file)) {
      pending.set(file, install(file).finally(() => pending.delete(file)));
    }
    await pending.get(file);
  }
}

module.exports = { language, installed, list, download, catalog };

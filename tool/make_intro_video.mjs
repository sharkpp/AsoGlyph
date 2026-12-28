// あそんでフォント 紹介動画を、本物のアプリ画面を撮影して生成する。
//
// 仕組み:
//   1. flutter build web --no-web-resources-cdn で手元用のビルドを作る
//      （CanvasKit を CDN から取らないので、ネットが無くても撮影できる）
//   2. ヘッドレス Chrome でアプリを開き、まず「おうちの人へ」の設定で
//      イラストの無い単語帳（すうじのことば・でんしゃのなまえ）を
//      無効にする。撮影はその状態から始める
//   3. 台本どおりに画面を操作しながら CDP screencast で撮影し、
//      ffmpeg で字幕を焼いて mp4 にする
//
// 使い方:
//   node tool/make_intro_video.mjs [出力パス]
//
// 要るもの: flutter / ffmpeg / Chrome / puppeteer-core。
// 場所は環境変数 FLUTTER / CHROME_PATH / PUPPETEER_CORE_PATH で
// 指定できる。日本語フォントが無い環境では、字幕と画面の字のために
// Noto Sans CJK（/usr/share/fonts/opentype/noto/）を配る。
import { execFileSync, spawn } from 'node:child_process';
import {
  existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync,
} from 'node:fs';
import { createServer } from 'node:http';
import { homedir } from 'node:os';
import { dirname, extname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const out = process.argv[2] || join(root, 'media', 'asoglyph-intro.mp4');
const W = 1280, H = 720, FPS = 30;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// イラストの無い単語帳。撮影前に設定で無効にする。
const UNILLUSTRATED = [
  'すうじのことば',
  'でんしゃのなまえ（ひらがな）',
  'でんしゃのなまえ（カタカナ）',
];

async function loadPuppeteer() {
  try {
    return (await import('puppeteer-core')).default;
  } catch {
    const candidates = [
      process.env.PUPPETEER_CORE_PATH,
      join(root, 'node_modules', 'puppeteer-core'),
      join(homedir(), 'workspace', 'shot-tool', 'node_modules', 'puppeteer-core'),
    ].filter(Boolean);
    const require = createRequire(import.meta.url);
    for (const c of candidates) {
      if (existsSync(c)) return require(c);
    }
    throw new Error('puppeteer-core が見つかりません。PUPPETEER_CORE_PATH で指定してください');
  }
}

function findChrome() {
  const candidates = [
    process.env.CHROME_PATH,
    '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable',
    '/usr/bin/chromium', '/usr/bin/chromium-browser',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  ].filter(Boolean);
  for (const c of candidates) if (existsSync(c)) return c;
  const caches = [
    join(homedir(), '.cache', 'puppeteer'),
    join(homedir(), 'workspace', 'shot-tool', 'chrome-headless-shell'),
  ];
  for (const cache of caches) {
    if (!existsSync(cache)) continue;
    const stack = [cache];
    while (stack.length) {
      const dir = stack.pop();
      for (const e of readdirSync(dir, { withFileTypes: true })) {
        const p = join(dir, e.name);
        if (e.isDirectory()) stack.push(p);
        else if (/^(chrome|chrome-headless-shell|Chromium)$/.test(e.name)) return p;
      }
    }
  }
  throw new Error('Chrome が見つかりません。CHROME_PATH で指定してください');
}

function findFlutter() {
  const candidates = [
    process.env.FLUTTER,
    join(homedir(), 'workspace', 'tools', 'flutter', 'bin', 'flutter'),
  ].filter(Boolean);
  for (const c of candidates) if (existsSync(c)) return c;
  return 'flutter';
}

const MIME = {
  '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.css': 'text/css', '.png': 'image/png',
  '.jpg': 'image/jpeg', '.svg': 'image/svg+xml', '.ttf': 'font/ttf',
  '.otf': 'font/otf', '.woff2': 'font/woff2',
};

function serve(dir) {
  const server = createServer((req, res) => {
    const path = join(dir, decodeURIComponent(req.url.split('?')[0]));
    const file = req.url === '/' ? join(dir, 'index.html') : path;
    if (!existsSync(file)) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': MIME[extname(file)] || 'application/octet-stream' });
    res.end(readFileSync(file));
  });
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => resolve({ server, port: server.address().port }));
  });
}

// 字幕。場面の開始時刻（marks）から作る。撮影環境の速さで
// 操作に掛かる時間が変わるので、固定の時刻では字幕がずれる。
const CAPTION_SCENES = [
  ['start', 'scrollBooks', 'あそんでフォント', '書いた字が、そのままフォントになる'],
  ['scrollBooks', 'openAnimals', '絵つきの単語帳がたくさん', 'どうぶつ・たべもの・はたらくくるま・いろとかたち…'],
  ['openAnimals', 'openNeko', 'ことばを選んで', '絵を見ながら、字を書く'],
  ['openNeko', 'doneNe', 'おてほんを見ながら書く', '書き順も出る'],
  ['doneNe', 'doneKo', '1字ずつ書いていく', ''],
  ['doneKo', 'backCollection', 'できたね！', '書けたことばには星が付く'],
  ['backCollection', 'endScroll', '集めた字でフォントを作れる', 'おうちの人は単語帳や文字種も選べる'],
  ['endScroll', 'end', 'あそんでフォント', 'sharkpp.github.io/AsoGlyph'],
];

function assTime(sec) {
  const h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60);
  const s = (sec % 60).toFixed(2).padStart(5, '0');
  return `${h}:${String(m).padStart(2, '0')}:${s}`;
}

function writeAss(path, marks, speed) {
  const lines = [
    '[Script Info]', 'ScriptType: v4.00+', `PlayResX: ${W}`, `PlayResY: ${H}`, '',
    '[V4+ Styles]',
    'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
    'Style: Title,Noto Sans CJK JP,44,&H00FFFFFF,&H00FFFFFF,&H803A2A1A,&H00000000,-1,0,0,0,100,100,0,0,3,2,0,2,40,40,64,1',
    'Style: Sub,Noto Sans CJK JP,28,&H00FFFFFF,&H00FFFFFF,&H803A2A1A,&H00000000,0,0,0,0,100,100,0,0,3,2,0,2,40,40,28,1',
    '', '[Events]',
    'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
  ];
  for (const [from, to, title, sub] of CAPTION_SCENES) {
    const start = marks[from] / speed;
    const end = marks[to] / speed;
    lines.push(`Dialogue: 0,${assTime(start)},${assTime(end)},Title,,0,0,0,,${title}`);
    if (sub) lines.push(`Dialogue: 0,${assTime(start)},${assTime(end)},Sub,,0,0,0,,${sub}`);
  }
  writeFileSync(path, lines.join('\n') + '\n');
}

async function main() {
  const puppeteer = await loadPuppeteer();
  const chrome = findChrome();
  mkdirSync(dirname(out), { recursive: true });
  const tmp = join(root, '.intro-video-tmp');
  rmSync(tmp, { recursive: true, force: true });
  mkdirSync(join(tmp, 'frames'), { recursive: true });

  // 撮影用ビルド。CanvasKit を同梱するので CDN が要らない。
  const defines = execFileSync('sh', ['tool/version_defines.sh'], { cwd: root })
    .toString().trim().split(/\s+/).filter(Boolean);
  if (!process.env.SKIP_BUILD) {
    execFileSync(findFlutter(),
      ['build', 'web', '--release', '--no-web-resources-cdn', '--base-href', '/', ...defines],
      { cwd: root, stdio: 'inherit' });
  }

  const { server, port } = await serve(join(root, 'build', 'web'));
  const browser = await puppeteer.launch({
    executablePath: chrome,
    args: ['--no-sandbox', `--window-size=${W},${H}`],
  });
  try {
    const page = await browser.newPage();
    await page.setViewport({ width: W, height: H, deviceScaleFactor: 1 });

    // 日本語フォントの無い環境では、画面の字が消える。
    // 手元に Noto Sans CJK があれば、Google Fonts の代わりに配る。
    const fontPath = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
    const fontBytes = existsSync(fontPath) ? readFileSync(fontPath) : null;
    await page.setRequestInterception(true);
    page.on('request', (req) => {
      const url = req.url();
      if (url.startsWith(`http://127.0.0.1:${port}`)) req.continue();
      else if (fontBytes && url.includes('fonts.gstatic.com')) {
        req.respond({
          status: 200, contentType: 'font/woff2',
          headers: { 'Access-Control-Allow-Origin': '*' }, body: fontBytes,
        });
      } else req.abort();
    });

    await page.goto(`http://127.0.0.1:${port}/`, { waitUntil: 'load', timeout: 60000 });

    // 語やボタンの場所はセマンティクスから引く。座標の決め打ちをしない。
    const findLabel = (substr) => page.evaluate((s) => {
      let best = null;
      for (const el of document.querySelectorAll('flt-semantics')) {
        const label = el.getAttribute('aria-label') || el.textContent?.trim() || '';
        const r = el.getBoundingClientRect();
        if (!label.includes(s) || r.width === 0) continue;
        const area = r.width * r.height;
        if (!best || area < best.area) {
          best = {
            x: r.x + r.width / 2, y: r.y + r.height / 2,
            left: r.x, top: r.y, width: r.width, height: r.height,
            checked: el.getAttribute('aria-checked'), area,
          };
        }
      }
      return best;
    }, substr);
    const waitLabel = async (substr, timeout = 60000) => {
      const start = Date.now();
      while (Date.now() - start < timeout) {
        const found = await findLabel(substr);
        if (found) return found;
        await sleep(500);
      }
      throw new Error(`見つかりません: ${substr}`);
    };
    let mouse = { x: W / 2, y: H / 2 };
    const moveTo = async (x, y, ms = 600) => {
      const from = { ...mouse };
      const steps = Math.max(2, Math.round(ms / 40));
      for (let i = 1; i <= steps; i++) {
        const t = i / steps;
        const e = t * t * (3 - 2 * t);
        mouse = { x: from.x + (x - from.x) * e, y: from.y + (y - from.y) * e };
        await page.mouse.move(mouse.x, mouse.y);
        await sleep(40);
      }
    };
    const clickLabel = async (substr, ms = 600) => {
      const target = await waitLabel(substr);
      await moveTo(target.x, target.y, ms);
      await page.mouse.down();
      await sleep(90);
      await page.mouse.up();
      return target;
    };
    const scroll = async (dy, ms = 900) => {
      await moveTo(W / 2, H / 2, 300);
      const steps = Math.max(2, Math.round(ms / 220));
      for (let i = 0; i < steps; i++) {
        await page.mouse.wheel({ deltaY: dy / steps });
        await sleep(220);
      }
      await sleep(350);
    };

    // 起動を待って、セマンティクスを有効にする。
    await sleep(3000);
    await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
    await waitLabel('どうぶつ（ひらがな）');

    // --- 撮影前の設定（録画しない） ---
    // イラストの無い単語帳を「おうちの人へ」で無効にする。
    await clickLabel('おうちの人へ');
    await waitLabel('書く人');
    await scroll(-10000, 700);
    for (const name of UNILLUSTRATED) {
      // 行が見えるまで送る。
      let row = null;
      for (let i = 0; i < 20; i++) {
        row = await findLabel(name);
        if (row && row.y > 90 && row.y < H - 60) break;
        // 行き過ぎたら戻る。遅延構築のリストは、遠い行が存在しない。
        await scroll(row && row.y <= 90 ? -360 : 420, 450);
        row = null;
      }
      if (!row) {
        const labels = await page.evaluate(() => [...document.querySelectorAll('flt-semantics')]
          .map((el) => el.getAttribute('aria-label') || el.textContent?.trim())
          .filter((label) => label && label.includes('内蔵')));
        console.error('見えている単語帳:', labels);
        await page.screenshot({ path: join(tmp, 'debug.png') });
        console.error('debug:', join(tmp, 'debug.png'));
        throw new Error(`単語帳の行が見つかりません: ${name}`);
      }
      if (row.checked === 'true') {
        // チェックボックスは行の左端。
        await moveTo(36, row.y - 14, 400);
        await page.mouse.down();
        await sleep(90);
        await page.mouse.up();
        await sleep(700);
        const after = await findLabel(name);
        if (after?.checked !== 'false') {
          throw new Error(`無効にできませんでした: ${name} (checked=${after?.checked})`);
        }
      }
      console.log(`無効にした: ${name}`);
    }
    await clickLabel('戻る');
    await waitLabel('どうぶつ（ひらがな）');
    for (const name of UNILLUSTRATED) {
      if (await findLabel(name)) throw new Error(`まだ出ています: ${name}`);
    }
    await scroll(-3000, 600);
    await sleep(800);

    // カーソルが見えるようにする（screencast にはマウスが写らない）。
    await page.evaluate(() => {
      const cursor = document.createElement('div');
      cursor.id = 'intro-cursor';
      cursor.style.cssText = 'position:fixed;left:0;top:0;width:26px;height:26px;'
        + 'margin:-13px 0 0 -13px;border-radius:50%;pointer-events:none;z-index:9999;'
        + 'background:rgba(230,126,34,.35);border:3px solid rgba(180,90,20,.85);'
        + 'transition:transform .08s;';
      document.body.appendChild(cursor);
      addEventListener('mousemove', (e) => {
        cursor.style.left = `${e.clientX}px`;
        cursor.style.top = `${e.clientY}px`;
      }, true);
      addEventListener('mousedown', () => { cursor.style.transform = 'scale(.65)'; }, true);
      addEventListener('mouseup', () => { cursor.style.transform = 'scale(1)'; }, true);
    });
    await moveTo(W / 2, H / 2, 200);

    // --- 撮影 ---
    const client = await page.createCDPSession();
    const frames = [];
    client.on('Page.screencastFrame', async (frame) => {
      const index = frames.length;
      const path = join(tmp, 'frames', `${String(index).padStart(5, '0')}.jpg`);
      writeFileSync(path, Buffer.from(frame.data, 'base64'));
      frames.push({ path, time: frame.metadata.timestamp });
      await client.send('Page.screencastFrameAck', { sessionId: frame.sessionId });
    });
    await client.send('Page.startScreencast', {
      format: 'jpeg', quality: 75, maxWidth: 960, maxHeight: 540, everyNthFrame: 1,
    });
    const started = Date.now();
    const marks = { start: 0 };
    const mark = (name) => { marks[name] = (Date.now() - started) / 1000; };
    const at = async (sec) => {
      const wait = started + sec * 1000 - Date.now();
      if (wait > 0) await sleep(wait);
    };

    // 台本。字幕の時刻（CAPTIONS）と合わせてある。
    await at(4.4);
    mark('scrollBooks');
    await scroll(560, 1600);
    await at(7.2);
    await scroll(-560, 1200);
    await at(8.8);
    mark('openAnimals');
    await clickLabel('どうぶつ（ひらがな）', 800);
    await at(13.6);
    mark('openNeko');
    await clickLabel('ねこ', 800);
    await sleep(900);

    // 書く画面。キャンバスの位置は「できた！」ボタンから逆算する。
    const done = await waitLabel('できた！');
    const side = H - 108;
    const canvas = { x: done.left - 96 - side, y: 84, side };
    const pt = ([fx, fy]) => [canvas.x + fx * side, canvas.y + fy * side];
    const stroke = async (points, ms) => {
      // Catmull-Rom で滑らかにつなぐ。
      const pts = [points[0], ...points, points[points.length - 1]];
      const curve = [];
      for (let i = 1; i < pts.length - 2; i++) {
        for (let j = 0; j < 8; j++) {
          const t = j / 8, t2 = t * t, t3 = t2 * t;
          curve.push([0, 1].map((axis) => 0.5 * (
            2 * pts[i][axis]
            + (-pts[i - 1][axis] + pts[i + 1][axis]) * t
            + (2 * pts[i - 1][axis] - 5 * pts[i][axis] + 4 * pts[i + 1][axis] - pts[i + 2][axis]) * t2
            + (-pts[i - 1][axis] + 3 * pts[i][axis] - 3 * pts[i + 1][axis] + pts[i + 2][axis]) * t3
          )));
        }
      }
      curve.push(points[points.length - 1]);
      const [sx, sy] = pt(curve[0]);
      await moveTo(sx, sy, 500);
      await page.mouse.down();
      const stepMs = ms / curve.length;
      for (const p of curve.slice(1)) {
        const [x, y] = pt(p);
        mouse = { x, y };
        await page.mouse.move(x, y);
        await sleep(stepMs);
      }
      await page.mouse.up();
      await sleep(450);
    };

    await at(15.2);
    await stroke([[0.36, 0.12], [0.36, 0.82]], 1100); // ね 1画目
    await stroke(
      [[0.16, 0.34], [0.52, 0.30], [0.24, 0.66], [0.62, 0.38],
       [0.74, 0.62], [0.56, 0.78], [0.48, 0.64], [0.72, 0.80]], 2600); // ね 2画目
    await at(20.2);
    mark('doneNe');
    await clickLabel('できた！', 700);
    await sleep(900);
    await at(21.8);
    await stroke([[0.24, 0.30], [0.74, 0.30]], 1000); // こ 1画目
    await stroke([[0.22, 0.68], [0.48, 0.68], [0.78, 0.54]], 1300); // こ 2画目
    await at(25.6);
    mark('doneKo');
    await clickLabel('できた！', 700);
    await at(29.6);
    await clickLabel('おわり', 700);
    await at(31.6);
    mark('backCollection');
    await clickLabel('もどる', 700);
    await sleep(900);
    try {
      await waitLabel('おまかせ', 12000);
    } catch {
      await clickLabel('もどる', 700);
      await waitLabel('おまかせ', 15000);
    }
    await scroll(560, 1300);
    await at(34.6);
    await scroll(-560, 1100);
    await at(36.6);
    mark('endScroll');
    await moveTo(W / 2, H - 120, 800);
    await at(41.2);
    mark('end');

    await client.send('Page.stopScreencast');
    await sleep(300);
    console.log(`撮影したフレーム: ${frames.length}`);
    console.log('marks:', marks);
    if (frames.length < 100) throw new Error('フレームが少なすぎます');

    // フレームの時刻から concat リストを作る。
    const t0 = frames[0].time;
    const list = [];
    for (let i = 0; i < frames.length; i++) {
      const duration = i + 1 < frames.length
        ? Math.max(0.01, frames[i + 1].time - frames[i].time)
        : 1 / FPS;
      list.push(`file '${frames[i].path}'`, `duration ${duration.toFixed(4)}`);
    }
    list.push(`file '${frames[frames.length - 1].path}'`);
    const listPath = join(tmp, 'frames.txt');
    writeFileSync(listPath, list.join('\n') + '\n');
    const assPath = join(tmp, 'captions.ass');
    const duration = frames[frames.length - 1].time - t0 + 1 / FPS;

    // 撮影環境が遅いと操作が台本より長く掛かる。台本の長さに合わせて
    // 早回しし、字幕の時刻と合わせる。
    const speed = Math.max(1, duration / 41.2);
    writeAss(assPath, marks, speed);
    console.log(`撮影 ${duration.toFixed(1)}秒を ${speed.toFixed(2)}倍速で台本に合わせる`);
    execFileSync('ffmpeg', [
      '-y', '-f', 'concat', '-safe', '0', '-i', listPath,
      '-f', 'lavfi', '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000',
      '-vf', `setpts=PTS/${speed.toFixed(4)},fps=${FPS},scale=${W}:${H},subtitles=${assPath}`,
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '19', '-preset', 'medium',
      '-c:a', 'aac', '-b:a', '96k', '-shortest',
      '-movflags', '+faststart', out,
    ], { stdio: 'inherit' });
    console.log(`できた: ${out} (${(duration / speed).toFixed(1)}秒)`);
  } finally {
    await browser.close();
    server.close();
    if (!process.env.KEEP_TMP) rmSync(tmp, { recursive: true, force: true });
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});

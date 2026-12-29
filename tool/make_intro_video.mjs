// あそんでフォント 紹介動画を、本物のアプリ画面を撮影して生成する。
//
// 仕組み:
//   1. flutter build web --no-web-resources-cdn で手元用のビルドを作る
//      （CanvasKit を CDN から取らないので、ネットが無くても撮影できる）
//   2. ヘッドレス Chrome でアプリを開き、まず「おうちの人へ」の設定で
//      イラストの無い単語帳（すうじのことば・でんしゃのなまえ）を
//      無効にする。撮影はその状態から始める
//   3. 台本どおりに画面を操作しながら CDP screencast で撮影し、
//      ffmpeg で字幕とナレーション（tool/intro_narration/）を付けて mp4 にする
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
const SCENES = [
  ['start', '01', 'あそんでフォント', '書いた字が、そのままフォントになる'],
  ['scrollBooks', '02', '絵つきの単語帳がたくさん', 'どうぶつ・たべもの・はたらくくるま・いろとかたち…'],
  ['openAnimals', '03', 'ことばを選んで', '書く文字を忘れても、絵と読み上げで分かる'],
  ['modes', '03b', '書き方は4つ', 'かきじゅん・なぞる・おてほん・じぶんで'],
  ['writeNeko', '04', 'おてほんをなぞって書く', '書き順も出る'],
  ['doneWord', '05', 'できたね！', '星が付いて、次のことばが開く'],
  ['fontVersion', '06', '集めた字でフォントを作れる', '版として残して、書き出せる'],
  ['adminSettings', '07', 'おうちの人向けの設定', '書く人・文字種・単語帳を選べる'],
  ['adminAdjust', '08', '子供に合わせて調整', 'なぞり書きの下敷き・ことばの開き方'],
  ['lock', '09', 'パスコードのロック', '設定画面と、書く人の切り替えに'],
  ['ending', '10', 'あそんでフォント', 'sharkpp.github.io/AsoGlyph'],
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
  for (let i = 0; i < SCENES.length; i++) {
    const [from, , title, sub] = SCENES[i];
    const start = marks[from] / speed;
    const end = (i + 1 < SCENES.length ? marks[SCENES[i + 1][0]] : marks.end) / speed;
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
      const steps = Math.max(2, Math.round(ms / 130));
      for (let i = 1; i <= steps; i++) {
        const t = i / steps;
        const e = t * t * (3 - 2 * t);
        mouse = { x: from.x + (x - from.x) * e, y: from.y + (y - from.y) * e };
        await page.mouse.move(mouse.x, mouse.y);
        await sleep(30);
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

    // 台本。時刻は動画での秒。撮影は RECORD_SCALE 倍の時間を掛け、
    // 最後に早回しして台本の長さに戻す（操作が遅い環境でも
    // ナレーションが場面に収まるように）。
    const RECORD_SCALE = 2.2;
    const atVideo = async (sec) => {
      const wait = started + sec * RECORD_SCALE * 1000 - Date.now();
      if (wait > 0) await sleep(wait);
    };
    const scrollToLabel = async (substr, dy = 900) => {
      for (let i = 0; i < 24; i++) {
        const found = await findLabel(substr);
        if (found && found.y > 90 && found.y < H - 70) return found;
        await scroll(found && found.y <= 90 ? -500 : dy, 420);
      }
      throw new Error(`送っても見つかりません: ${substr}`);
    };

    await atVideo(5);
    mark('scrollBooks');
    await scroll(620, 1800);
    await atVideo(9);
    await scroll(-620, 1400);
    await atVideo(12);
    mark('openAnimals');
    await clickLabel('どうぶつ（ひらがな）', 800);
    await sleep(1200);
    await moveTo(400, 300, 700);
    await atVideo(17);
    await clickLabel('ねこ', 800);
    await sleep(1000);
    // 4つのモードを順に見せる。最後は「なぞる」に戻して書く。
    mark('modes');
    for (const mode of ['かきじゅん', 'なぞる', 'おてほん', 'じぶんで', 'なぞる']) {
      await clickLabel(mode, 600);
      await sleep(1500);
    }
    mark('writeNeko');

    // 字は書き順データ（assets/kanjivg/strokes.json）の線そのものを
    // なぞる。手で決めた点では字の形にならない。
    const strokeData = JSON.parse(
      readFileSync(join(root, 'assets', 'kanjivg', 'strokes.json'), 'utf8'));
    const done = await waitLabel('できた！');
    const side = H - 108;
    const canvas = { x: done.left - 96 - side, y: 84, side };
    const samplePath = (d) => {
      const nums = d.match(/-?\d+\.?\d*/g).map(Number);
      const points = [[nums[0], nums[1]]];
      let [x, y] = points[0];
      for (let i = 2; i + 5 < nums.length + 1 && i + 5 <= nums.length; i += 6) {
        const [x1, y1, x2, y2, x3, y3] = nums.slice(i, i + 6)
          .map((v, j) => v + (j % 2 === 0 ? x : y));
        for (let j = 1; j <= 8; j++) {
          const t = j / 8, u = 1 - t;
          points.push([
            u ** 3 * x + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t ** 3 * x3,
            u ** 3 * y + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t ** 3 * y3,
          ]);
        }
        [x, y] = [x3, y3];
      }
      return points.map(([px, py]) => [
        canvas.x + px / 109 * side, canvas.y + py / 109 * side]);
    };
    const writeChar = async (char, msPerStroke) => {
      for (const d of strokeData[char]) {
        const points = samplePath(d);
        await moveTo(points[0][0], points[0][1], 450);
        await page.mouse.down();
        const stepMs = msPerStroke / points.length;
        for (const [x, y] of points.slice(1)) {
          mouse = { x, y };
          await page.mouse.move(x, y);
          await sleep(stepMs);
        }
        await page.mouse.up();
        await sleep(500);
      }
    };

    await writeChar('ね', 2600);
    await clickLabel('できた！', 700);
    // 2文字目へ切り替わり終わる前に書くと、1画目が描かれない。
    await waitLabel('まえの じ', 20000);
    await sleep(1600);
    await writeChar('こ', 2000);
    mark('doneWord');
    await clickLabel('できた！', 700);
    await sleep(1600);
    await clickLabel('おわり', 700);
    await sleep(1200);
    await clickLabel('もどる', 700);
    try {
      await waitLabel('おまかせ', 12000);
    } catch {
      await clickLabel('もどる', 700);
      await waitLabel('おまかせ', 15000);
    }

    // 設定画面。まずフォントの版を作って見せる。
    await clickLabel('おうちの人へ', 700);
    await waitLabel('書く人');
    await scrollToLabel('フォントの版');
    await clickLabel('作る', 700);
    await sleep(1200);
    await page.keyboard.press('Enter');
    await sleep(1800);
    mark('fontVersion');
    await page.screenshot({ path: join(tmp, 'recipe.png') });
    await sleep(8600);
    await clickLabel('戻る', 700);
    await sleep(1000);

    // 設定の先頭から、書く人・文字種・単語帳を見せる。
    await scroll(-10000, 700);
    await sleep(900);
    mark('adminSettings');
    await scroll(760, 1600);
    await sleep(900);
    await scroll(900, 1600);
    await sleep(9200);

    mark('adminAdjust');
    await scroll(-10000, 700);
    await scrollToLabel('ことばのひらきかた');
    await sleep(4200);
    await scroll(520, 1400);
    await sleep(1600);

    // ロックを掛けて、入り直すところまで見せる。
    await scrollToLabel('この画面のロック');
    mark('lock');
    await clickLabel('この画面のロック', 700);
    await sleep(1200);
    await page.keyboard.type('1234', { delay: 260 });
    await sleep(500);
    await clickLabel('決める', 700);
    await sleep(1000);
    await clickLabel('戻る', 700);
    await sleep(1000);
    await clickLabel('おうちの人へ', 700);
    await sleep(1500);
    await page.screenshot({ path: join(tmp, 'gate.png') });
    await page.keyboard.type('1234', { delay: 260 });
    await sleep(500);
    await clickLabel('あける', 700);
    await sleep(1400);
    await clickLabel('戻る', 700);
    try {
      await waitLabel('おまかせ', 12000);
    } catch {
      await waitLabel('おまかせ', 15000);
    }

    mark('ending');
    await scroll(-10000, 700);
    await moveTo(W / 2, H - 130, 800);
    await atVideo(75);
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
        // 最後の場面は画面が止まるのでフレームが来ない。台本の終わりまで伸ばす。
        : Math.max(1 / FPS, marks.end - (frames[i].time - t0));
      list.push(`file '${frames[i].path}'`, `duration ${duration.toFixed(4)}`);
    }
    list.push(`file '${frames[frames.length - 1].path}'`);
    const listPath = join(tmp, 'frames.txt');
    writeFileSync(listPath, list.join('\n') + '\n');
    const assPath = join(tmp, 'captions.ass');
    const duration = Math.max(frames[frames.length - 1].time - t0, marks.end);

    // 撮影環境が遅いと操作が台本より長く掛かる。台本の長さに合わせて
    // 早回しし、字幕の時刻と合わせる。
    const speed = Math.max(1, duration / 96);
    writeAss(assPath, marks, speed);
    console.log(`撮影 ${duration.toFixed(1)}秒を ${speed.toFixed(2)}倍速で台本に合わせる`);
    // ナレーションは場面の開始に合わせて置く。
    const narration = SCENES.map(([from, file]) => ({
      path: join(root, 'tool', 'intro_narration', `${file}.mp3`),
      at: marks[from] / speed,
    })).filter(({ path }) => existsSync(path));
    const inputs = ['-y', '-f', 'concat', '-safe', '0', '-i', listPath];
    for (const { path } of narration) inputs.push('-i', path);
    const delays = narration.map(({ at }, i) =>
      `[${i + 1}:a]adelay=${Math.round(at * 1000)}:all=1[a${i}]`).join(';');
    const mix = narration.length
      ? `${delays};${narration.map((_, i) => `[a${i}]`).join('')}amix=inputs=${narration.length}:normalize=0[aout]`
      : null;
    execFileSync('ffmpeg', [
      ...inputs,
      ...(mix ? ['-filter_complex', mix, '-map', '0:v', '-map', '[aout]'] : []),
      '-vf', `setpts=PTS/${speed.toFixed(4)},fps=${FPS},scale=${W}:${H},subtitles=${assPath}`,
      '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '19', '-preset', 'medium',
      '-c:a', 'aac', '-b:a', '128k', '-shortest',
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

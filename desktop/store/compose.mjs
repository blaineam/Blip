#!/usr/bin/env node
// The Microsoft Store screenshots: 1920×1080 PNGs composed from the Windows app's own renders
// (the "Store screens" workflow's artifact), with a headline from headlines.json.
//   node desktop/store/compose.mjs <downloaded-artifact-dir> [out-dir]
// Uses the Playwright that Monkr installs (MONKR_DIR).
import { createRequire } from 'node:module';
import { mkdir, readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const [source, out = fileURLToPath(new URL('shots', import.meta.url))] = process.argv.slice(2);
if (!source) throw new Error('use: compose.mjs <store-screens dir> [out-dir]');
const monkr = process.env.MONKR_DIR || join(homedir(), 'Documents/scripts/monkr');
const { chromium } = createRequire(join(monkr, 'package.json'))('playwright');
const headlines = JSON.parse(await readFile(new URL('headlines.json', import.meta.url), 'utf8'));
// Listing language → the app's language code, as the renderer names its folders.
const APP = { 'en-us': 'en', 'de-de': 'de', 'es-es': 'es', 'fr-fr': 'fr', 'it-it': 'it', 'ja-jp': 'ja', 'ko-kr': 'ko', 'pt-br': 'pt-BR', 'zh-hans': 'zh-Hans' };
const SCENES = {
  '01-overview': ['popover-dark', 'panel-cpu-dark'],
  '02-memory-disk': ['panel-memory-dark', 'panel-disk-dark'],
  '03-network': ['panel-network-dark'],
  '04-gpu-battery': ['panel-gpu-dark', 'panel-battery-dark'],
  '05-light': ['popover-light', 'panel-memory-light'],
};
const escape = (s) => s.replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[c]);

const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: 1 });
  for (const [language, scenes] of Object.entries(headlines)) {
    await mkdir(join(out, language), { recursive: true });
    for (const [scene, panels] of Object.entries(SCENES)) {
      const images = [];
      for (const name of panels) images.push((await readFile(join(source, APP[language], `${name}.png`))).toString('base64'));
      await page.setContent(`<!doctype html><html lang="${language}"><meta charset="utf-8"><style>
        body{margin:0;width:1920px;height:1080px;overflow:hidden;color:#fff;display:flex;flex-direction:row;align-items:center;
          background:linear-gradient(135deg,#041326 0%,#06324a 55%,#0a6072 100%);font-family:Inter,-apple-system,"Helvetica Neue",sans-serif}
        h1{font-size:64px;line-height:1.2;margin:0 0 0 110px;width:580px;flex:none;letter-spacing:-.5px;overflow-wrap:anywhere}
        .row{display:flex;gap:56px;align-items:center;justify-content:center;flex:1;height:1000px;padding-right:70px}
        canvas{border-radius:18px;box-shadow:0 30px 70px rgba(0,0,0,.5),0 0 0 1px rgba(255,255,255,.14)}
        canvas[style*=mask]{box-shadow:none}
      </style><h1>${escape(scenes[scene])}</h1><div class="row"></div></html>`);
      // Each render has empty canvas around the window: trim it, then fit the windows in the row.
      await page.evaluate(async (sources) => {
        const trimmed = [];
        for (const data of sources) {
          const image = new Image();
          image.src = `data:image/png;base64,${data}`;
          await image.decode();
          const full = document.createElement('canvas');
          full.width = image.width; full.height = image.height;
          const context = full.getContext('2d');
          context.drawImage(image, 0, 0);
          const { data: pixels } = context.getImageData(0, 0, full.width, full.height);
          let [left, top, right, bottom] = [full.width, full.height, 0, 0];
          for (let y = 0; y < full.height; y++) for (let x = 0; x < full.width; x++) {
            if (pixels[(y * full.width + x) * 4 + 3] > 8) { left = Math.min(left, x); right = Math.max(right, x); top = Math.min(top, y); bottom = Math.max(bottom, y); }
          }
          // A tall window is cut to its upper part (and fades out), so its text stays readable.
          const width = right - left + 1;
          const height = Math.min(bottom - top + 1, Math.round(width * 1.45));
          const cut = document.createElement('canvas');
          cut.width = width; cut.height = height;
          cut.getContext('2d').drawImage(full, left, top, width, height, 0, 0, width, height);
          if (height < bottom - top + 1) cut.style.maskImage = 'linear-gradient(to bottom, #000 88%, transparent)';
          trimmed.push(cut);
        }
        // One scale for the scene, so text is the same size in both windows.
        const tallest = Math.max(...trimmed.map((c) => c.height));
        const widest = trimmed.reduce((sum, c) => sum + c.width, 0);
        const scale = Math.min(960 / tallest, (1100 - 56 * (trimmed.length - 1)) / widest);
        for (const cut of trimmed) {
          cut.style.width = `${cut.width * scale}px`;
          cut.style.height = `${cut.height * scale}px`;
          document.querySelector('.row').append(cut);
        }
      }, images);
      await page.screenshot({ path: join(out, language, `${scene}.png`) });
    }
    console.log('composed', language);
  }
} finally {
  await browser.close();
}

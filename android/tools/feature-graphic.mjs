#!/usr/bin/env node
// Play's 1024×500 feature graphic, rendered with the Playwright that Monkr installs.
//   node tools/feature-graphic.mjs <screenshot.png> <out.png> "Title" "Line under it"
import { createRequire } from 'node:module';
import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';

const [shotPath, out, title, line] = process.argv.slice(2);
const monkr = process.env.MONKR_DIR || join(homedir(), 'Documents/scripts/monkr');
const { chromium } = createRequire(join(monkr, 'package.json'))('playwright');
const data = async (path) => `data:image/png;base64,${(await readFile(path)).toString('base64')}`;
const icon = await data(new URL('../play/graphics/icon-512.png', import.meta.url));
const shot = await data(shotPath);
const escape = (s) => s.replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[c]);

const browser = await chromium.launch();
try {
	const page = await browser.newPage({ viewport: { width: 1024, height: 500 }, deviceScaleFactor: 1 });
	await page.setContent(`<!doctype html><meta charset="utf-8"><style>
		body{margin:0;width:1024px;height:500px;overflow:hidden;position:relative;color:#fff;
			background:linear-gradient(135deg,#041326 0%,#06324a 55%,#0a6072 100%);
			font-family:Inter,-apple-system,"Helvetica Neue",sans-serif}
		.text{position:absolute;left:72px;top:0;height:500px;width:560px;display:flex;flex-direction:column;justify-content:center}
		.icon{width:112px;height:112px;border-radius:26px;box-shadow:0 12px 34px rgba(0,0,0,.45)}
		h1{font-size:50px;line-height:1.1;margin:30px 0 14px;letter-spacing:-1px}
		p{font-size:27px;line-height:1.35;margin:0;color:#bfe9f2}
		.phone{position:absolute;right:78px;top:58px;width:268px;padding:9px;border-radius:40px;background:#0b0c0f;
			box-shadow:0 0 0 2px #5a5e66,0 26px 60px rgba(0,0,0,.55);transform:rotate(5deg)}
		.phone img{display:block;width:100%;border-radius:31px}
	</style><div class="text"><img class="icon" src="${icon}"><h1>${escape(title)}</h1><p>${escape(line).replaceAll('\n', '<br>')}</p></div>
	<div class="phone"><img src="${shot}"></div>`, { waitUntil: 'load' });
	// No alpha channel: Play refuses a transparent feature graphic.
	await page.screenshot({ path: out, omitBackground: false });
} finally {
	await browser.close();
}

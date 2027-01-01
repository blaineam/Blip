// Smoke test for the Windows/Linux release build, run by Soren's `desktop-smoke` suite on every
// platform: the free CLI commands answer, the Blip Pro ones say so and exit 2 without a license,
// and the tray app starts without crashing. `cargo test` runs the live sources (cli.rs,
// live_sources_answer_with_pro).
//   node Scripts/desktop-smoke.mjs        (after `cargo build --release -p blip-desktop`)
// Windows: the app must not panic (a runner without OpenGL 2 may fail to open the window).
// Linux and macOS: the CLI always runs; the app is launched when there is a display (DISPLAY or
// WAYLAND_DISPLAY) and must still be running after 10 s. BLIP_SMOKE_GUI=1 makes a missing
// display a failure, so a CI leg that should have one cannot pass without launching.
import { spawn, spawnSync, execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const win = process.platform === 'win32';
const target = process.env.CARGO_TARGET_DIR || join(fileURLToPath(new URL('..', import.meta.url)), 'desktop', 'target');
const release = join(target, 'release');
const cli = join(release, win ? 'blip-cli.exe' : 'blip-cli');
const app = join(release, win ? 'Blip.exe' : 'Blip');
const work = mkdtempSync(join(tmpdir(), 'blip-smoke-'));

function run(...args) {
  console.log(`$ blip-cli ${args.join(' ')}`);
  const out = execFileSync(cli, args, { cwd: work, encoding: 'utf8', timeout: 180_000 });
  console.log(out.length > 1500 ? `${out.slice(0, 1500)}…` : out);
  return out;
}

/// A command that is part of Blip Pro: this build has no license, so it must refuse, not crash.
function locked(...args) {
  console.log(`$ blip-cli ${args.join(' ')}   (no license)`);
  const r = spawnSync(cli, args, { cwd: work, encoding: 'utf8', timeout: 60_000 });
  if (r.status !== 2 || !r.stderr.includes('Blip Pro')) {
    throw new Error(`blip-cli ${args[0]}: expected the Blip Pro message and exit 2, got ${r.status ?? r.signal}\n${r.stdout}${r.stderr}`);
  }
  console.log('locked, as expected');
}

async function launch() {
  const display = process.env.DISPLAY || process.env.WAYLAND_DISPLAY;
  if (!win && !display) {
    if (process.env.BLIP_SMOKE_GUI === '1') throw new Error('BLIP_SMOKE_GUI=1 but there is no display');
    console.log('no display: the app launch was not tested');
    return;
  }
  const data = join(work, 'data');
  const child = spawn(app, win ? ['--portable', '--show'] : ['--show'], {
    env: { ...process.env, BLIP_DATA_DIR: data, BLIP_NO_DIALOG: '1' },
    stdio: ['ignore', 'inherit', 'inherit'],
  });
  let exit = null;
  const gone = new Promise((res) => {
    child.on('error', (e) => { exit = e.message; res(); });
    child.on('exit', (code, signal) => { exit = signal || code; res(); });
  });
  await Promise.race([gone, new Promise((res) => setTimeout(res, win ? 15_000 : 10_000))]);
  const stillRunning = exit === null;
  if (stillRunning) { child.kill(); await gone; }
  const logFile = join(data, 'blip.log');
  const log = existsSync(logFile) ? readFileSync(logFile, 'utf8') : '';
  console.log(`--- blip.log\n${log}`);
  if (/crash:/.test(log)) throw new Error('Blip panicked at startup');
  if (!stillRunning && !win) throw new Error(`Blip exited during startup (${exit})`);
  console.log(stillRunning ? 'app launch OK: still running' : `app exited (${exit}) without a panic`);
}

try {
  if (!existsSync(cli) || !existsSync(app)) throw new Error(`no release build in ${release}`);
  run('--version');
  run('help');
  run('install-info');
  locked('metric', 'cpu.usage');
  locked('snapshot', '--json');
  locked('ping', '127.0.0.1', '--count', '2');
  locked('bench', '--quick');
  await launch();
} finally {
  try { rmSync(work, { recursive: true, force: true }); } catch { /* Windows can hold a handle briefly */ }
}

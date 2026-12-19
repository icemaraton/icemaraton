// Two-step deploy to Cloudflare, so no visitor gets a page whose scripts answer 404 (owner, 19 Dec 2026).
//
// Why: a deploy takes a few seconds to reach every Cloudflare location («version skew»,
// https://developers.cloudflare.com/workers/versions-and-deployments/version-skew/). With one plain
// `wrangler deploy`, a visitor can get the new HTML from one location and ask another, still on the old
// version, for the new /_astro/ script: 404, and the page sticks on «Se încarcă». Pages opened before a
// deploy can also ask for an old script the new version no longer has.
//
// How: every two versions that follow each other hold the scripts of both.
//   1. the pages that are live now + the new build's /_astro/ files (nothing visible changes); wait until
//      the new files answer, then a margin for the rest of the network;
//   2. the new build + the /_astro/ files of the builds deployed in the last KEEP_DAYS (for open pages).
// State lives in .deploy/ (git-ignored): live/ = the build now on the site, assets/ = recent /_astro/ files.
// The first run (no .deploy/live yet) deploys once and records the state. `npm run deploy` calls this
// after the build; `npm run deploy:quick` is the old single step.

import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, utimesSync } from 'node:fs';
import { join } from 'node:path';

const DIST = 'dist';
const STATE = '.deploy';
const LIVE = join(STATE, 'live');
const KEEP = join(STATE, 'assets');
const NEXT = join(STATE, 'next');
const KEEP_DAYS = 7;
const HOSTS = ['https://icemanlucky.ro', 'https://icemaraton.icemaraton.workers.dev'];
const MARGIN_S = 30;
// DEPLOY_DRY=1: build each step in dist/ and show it, without uploading or waiting (and without recording).
const DRY = process.env.DEPLOY_DRY === '1';

const say = (m) => console.log(`\n▸ ${m}`);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const files = (dir) => (existsSync(dir) ? readdirSync(dir).filter((f) => statSync(join(dir, f)).isFile()) : []);

function wrangler() {
  if (DRY) { console.log(`  [dry run] would deploy dist/: ${files(join(DIST, '_astro')).length} /_astro/ files, index ${existsSync(join(DIST, 'index.html')) ? readFileSync(join(DIST, 'index.html'), 'utf8').match(/_astro\/index\.astro[^"]*/)?.[0] : '-'}`); return; }
  const r = spawnSync(join('node_modules', '.bin', 'wrangler'), ['deploy'], { stdio: 'inherit' });
  if (r.status !== 0) throw new Error('wrangler deploy failed');
}
/** Make dist/ exactly `base`, plus `extra` /_astro/ files from these folders (never overwriting). */
function stage(base, extraDirs) {
  rmSync(DIST, { recursive: true, force: true });
  cpSync(base, DIST, { recursive: true });
  mkdirSync(join(DIST, '_astro'), { recursive: true });
  let added = 0;
  for (const dir of extraDirs) for (const f of files(dir)) {
    const to = join(DIST, '_astro', f);
    if (!existsSync(to)) { cpSync(join(dir, f), to); added++; }
  }
  return added;
}
async function status(url) {
  try { return (await fetch(url, { cache: 'no-store', redirect: 'manual' })).status; } catch { return 0; }
}
/** Wait until every path answers 200 on every host (at most `maxS` seconds). */
async function waitFor(paths, maxS) {
  if (DRY) { console.log(`  [dry run] would wait for ${paths.length} files`); return true; }
  const t0 = Date.now();
  for (;;) {
    const bad = [];
    for (const h of HOSTS) for (const p of paths) if ((await status(h + p)) !== 200) bad.push(h + p);
    if (!bad.length) return true;
    if (Date.now() - t0 > maxS * 1000) { console.warn(`  still missing after ${maxS} s:\n  ${bad.join('\n  ')}`); return false; }
    await sleep(2000);
  }
}
/** The /_astro/ files the main pages of the build in `dir` load. */
function entryAssets(dir) {
  const out = new Set();
  for (const page of ['index.html', 'mod/index.html', 'overlay/index.html']) {
    const p = join(dir, page);
    if (!existsSync(p)) continue;
    for (const m of readFileSync(p, 'utf8').matchAll(/\/_astro\/[^"'\s)]+\.(?:js|css)/g)) out.add(m[0]);
  }
  return [...out];
}
function remember() {
  // The new build is now the live one; its /_astro/ files join the kept ones, old ones expire.
  rmSync(LIVE, { recursive: true, force: true });
  cpSync(NEXT, LIVE, { recursive: true });
  mkdirSync(KEEP, { recursive: true });
  const now = new Date();
  for (const f of files(join(NEXT, '_astro'))) { const to = join(KEEP, f); cpSync(join(NEXT, '_astro', f), to); utimesSync(to, now, now); }
  const cutoff = Date.now() - KEEP_DAYS * 86_400_000;
  for (const f of files(KEEP)) if (statSync(join(KEEP, f)).mtimeMs < cutoff) rmSync(join(KEEP, f));
  // Leave dist/ as the plain build, as after `astro build`.
  rmSync(DIST, { recursive: true, force: true });
  cpSync(NEXT, DIST, { recursive: true });
}

if (!existsSync(join(DIST, 'index.html'))) throw new Error('dist/ is empty: build first (npm run deploy builds)');
rmSync(NEXT, { recursive: true, force: true });
mkdirSync(STATE, { recursive: true });
cpSync(DIST, NEXT, { recursive: true });

if (!existsSync(join(LIVE, 'index.html'))) {
  say('First two-step deploy: no record of the live build yet, deploying once and recording it.');
  wrangler();
  remember();
  process.exit(0);
}

const liveAssets = new Set(files(join(LIVE, '_astro')));
const fresh = files(join(NEXT, '_astro')).filter((f) => !liveAssets.has(f));
if (fresh.length) {
  say(`Step 1 of 2: the new scripts (${fresh.length} files) go live next to the current pages.`);
  stage(LIVE, [join(NEXT, '_astro'), KEEP]);
  wrangler();
  const probe = entryAssets(NEXT).filter((p) => fresh.includes(p.slice('/_astro/'.length)));
  say(`Waiting until the new scripts answer (${probe.length} checked), then ${MARGIN_S} s for the rest of the network.`);
  await waitFor(probe, 120);
  if (!DRY) await sleep(MARGIN_S * 1000);
} else {
  say('No new scripts in this build: one step is enough.');
}

say('Step 2 of 2: the new pages, keeping the recent scripts for pages that are already open.');
const kept = stage(NEXT, [KEEP]);
console.log(`  ${kept} older /_astro/ files kept`);
wrangler();
if (DRY) { rmSync(DIST, { recursive: true, force: true }); cpSync(NEXT, DIST, { recursive: true }); say('Dry run done: nothing uploaded, nothing recorded.'); process.exit(0); }
remember();

say('Checking the live pages load their scripts…');
await sleep(5000);
const ok = await waitFor(entryAssets(NEXT), 60);
say(ok ? 'Done: every page script answers on both addresses.' : 'Deployed, but some scripts did not answer yet (see above).');

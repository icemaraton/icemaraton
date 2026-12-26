// The OBS widgets reload themselves after a deploy (owner, 26 Dec 2026), never mid-draw and never in a loop.
import { test, mock } from 'node:test';
import assert from 'node:assert/strict';
import { carried, selfUpdate, versionIn } from '../src/scripts/self-update';

const page = (v: string) => `<html><head><meta name="overlay-version" content="${v}"></head></html>`;
const OLD = 'aaaaaaaaaaaa', NEW = 'bbbbbbbbbbbb';
function setup(mine = OLD, search = '?scene=control&key=secret') {
  const w = { served: () => page(OLD), reloads: 0, asked: [] as string[], store: new Map<string, string>() };
  const g = globalThis as Record<string, unknown>;
  const def = (k: string, value: unknown) => Object.defineProperty(g, k, { value, configurable: true, writable: true });
  def('window', globalThis);
  def('document', { querySelector: () => ({ content: mine }) });
  def('location', { pathname: '/overlay/', search, reload: () => { w.reloads++; } });
  def('sessionStorage', { getItem: (k: string) => w.store.get(k) ?? null, setItem: (k: string, v: string) => w.store.set(k, v), removeItem: (k: string) => w.store.delete(k) });
  def('fetch', async (u: string) => { w.asked.push(u); return { ok: true, text: async () => w.served() }; });
  mock.timers.reset();
  mock.timers.enable({ apis: ['setTimeout', 'setInterval', 'Date'], now: 1_800_000_000_000 });
  return w;
}
async function pass(seconds: number) {
  for (let i = 0; i < seconds; i++) { mock.timers.tick(1000); for (let k = 0; k < 6; k++) await Promise.resolve(); }
}

test('no deploy: never reloads, and the ?key= is never sent', async () => {
  const w = setup();
  selfUpdate();
  await pass(3600);
  assert.equal(w.reloads, 0);
  assert.ok(w.asked.length > 20);
  assert.ok(w.asked.every((u) => u === '/overlay/'));
});

test('a new version: one reload within about 2.5 minutes, handing over what was shown', async () => {
  const w = setup();
  selfUpdate(() => false, () => ({ lastId: 42, codes: ['ICE|1'] }));
  w.served = () => page(NEW);
  await pass(150);
  assert.equal(w.reloads, 1);
  await pass(1200);
  assert.equal(w.reloads, 1);
});

test('the hand-over is read once, and only right after the reload', async () => {
  const w = setup();
  selfUpdate(() => false, () => ({ lastId: 42 }));
  w.served = () => page(NEW);
  while (!w.reloads) await pass(1);
  assert.equal(carried().lastId, 42);
  assert.equal(carried().lastId, undefined);
  w.store.set('ovCarry', JSON.stringify({ lastId: 7, at: Date.now() - 61_000 }));
  assert.equal(carried().lastId, undefined);
});

test('busy (a draw, an alert): waits, then reloads after 5 quiet seconds', async () => {
  const w = setup();
  let busy = true;
  selfUpdate(() => busy);
  w.served = () => page(NEW);
  await pass(900);
  assert.equal(w.reloads, 0);
  busy = false; await pass(3); busy = true; await pass(60);
  assert.equal(w.reloads, 0);
  busy = false; await pass(8);
  assert.equal(w.reloads, 1);
});

test('one stray answer while a deploy spreads is not enough', async () => {
  const w = setup();
  selfUpdate();
  let n = 0;
  w.served = () => page(n++ % 2 ? OLD : NEW);
  await pass(1800);
  assert.equal(w.reloads, 0);
});

test('still the old page after the reload: no loop, at most one try every 10 minutes', async () => {
  const w = setup();
  w.served = () => page(NEW);
  w.store.set('ovTried', JSON.stringify({ to: NEW, at: Date.now() }));
  selfUpdate();
  await pass(590);
  assert.equal(w.reloads, 0);
  await pass(200);
  assert.equal(w.reloads, 1);
});

test('never in dev, and never in the demo', async () => {
  for (const [mine, search] of [['__OVERLAY_VERSION__', ''], [OLD, '?demo&scene=control']]) {
    const w = setup(mine, search);
    w.served = () => page(NEW);
    selfUpdate();
    await pass(600);
    assert.equal(w.asked.length + w.reloads, 0);
  }
});

test('a page without its version (an error page) is ignored', async () => {
  assert.equal(versionIn('<h1>502</h1>'), '');
  const w = setup();
  w.served = () => '<h1>502</h1>';
  selfUpdate();
  await pass(900);
  assert.equal(w.reloads, 0);
});

// TipeeeStream donations: one odd donation must never keep the others off the clock (29 Dec 2026).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { donorName, processDonations, type Donation, type TipeeeEvent } from '../supabase/functions/_shared/tipeee';

const T = Date.parse('2026-12-29T08:00:00Z');
const ev = (id: number, username: unknown, amount: number | string = 5, min = id, currency: unknown = 'EUR'): TipeeeEvent =>
  ({ id, type: 'donation', created_at: new Date(T + min * 60_000).toISOString().replace(/\.\d{3}Z$/, '+0000'), parameters: { username, amount, currency } });
async function run(events: TipeeeEvent[], opts = {}, fail: number[] = []) {
  const out = { rec: [] as Donation[], skip: [] as Donation[], reh: [] as Donation[] };
  const r = await processDonations(events, { live: true, started: T - 1e9, timerStarted: T - 1e8, since: T, ...opts }, {
    record: async (d) => { if (fail.includes(Number(d.id.slice(7)))) throw new Error('db'); out.rec.push(d); },
    skip: async (d) => { out.skip.push(d); }, rehearse: async (d) => { out.reh.push(d); },
  });
  return { ...r, ...out };
}

test('a donor name made only of digits counts, and so do the donations after it', async () => {
  const r = await run([ev(1, 'Babu'), ev(2, 12345, 10), ev(3, 'Ana', '3.5')]);
  assert.deepEqual(r.rec.map((d) => [d.user, d.amount]), [['Babu', 5], ['12345', 10], ['Ana', 3.5]]);
  assert.equal(r.failed.length, 0);
  assert.equal(r.newest, T + 3 * 60_000);
});
test('names of any type', () => {
  assert.deepEqual([donorName(' x '), donorName(0), donorName(null), donorName(undefined), donorName(''), donorName({}), donorName(true)],
    ['x', '0', 'Anonim', 'Anonim', 'Anonim', 'Anonim', 'Anonim']);
});
test('a failed donation does not stop the next ones and is read again next run', async () => {
  const r = await run([ev(1, 'a'), ev(2, 'b'), ev(3, 'c')], {}, [2]);
  assert.deepEqual(r.rec.map((d) => d.user), ['a', 'c']);
  assert.deepEqual(r.failed.map((f) => f.id), ['tipeee:2']);
  assert.equal(r.newest, T + 60_000);
});
test('broken rows, other currencies, before the start and not live', async () => {
  const r = await run([null as unknown as TipeeeEvent, { id: 9, created_at: 'x' }, { ...ev(4, 'n'), parameters: null }, ev(5, 'usd', 5, 5, 'usd'), ev(6, 'zero', 0), ev(7, 'ok')]);
  assert.deepEqual(r.rec.map((d) => d.user), ['ok']);
  assert.deepEqual(r.skip.map((d) => d.currency), ['USD']);
  assert.equal((await run([ev(1, 'old')], { timerStarted: T + 1e9 })).rec.length, 0);
  assert.equal((await run([ev(1, 77)], { live: false })).reh[0].user, '77');
});

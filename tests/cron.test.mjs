import { afterEach, describe, expect, it, vi } from 'vitest';
import worker, { hasToday } from '../worker/worker.js';

const env = { SPARK_DAEMON_SECRET: 's' };
const call = () => worker.fetch(new Request('https://x/', { headers: { authorization: 'Bearer s' } }), env);
const site = (posts, gen) => vi.stubGlobal('fetch', vi.fn(async u => u.endsWith('/api/posts') ? Response.json(posts) : u.includes('generate') ? gen : Response.json({ ok: true })));

describe('daily idea cron', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('knows whether today has its idea', () => {
    const now = new Date('2026-12-18T12:00:00Z');
    expect(hasToday([{ author: { username: 'gemma' }, createdAt: '2026-12-18T09:01:00Z' }], now)).toBe(true);
    expect(hasToday([{ author: { username: 'gemma' }, createdAt: '2026-12-17T09:01:00Z' }], now)).toBe(false);
    expect(hasToday([{ author: { username: 'josh' }, createdAt: '2026-12-18T09:01:00Z' }], now)).toBe(false);
  });

  it('posts once a day', async () => {
    site([{ author: { username: 'gemma' }, createdAt: new Date().toISOString() }]);
    expect((await call()).status).toBe(200);
    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('says why when nothing was posted', async () => {
    site([], Response.json({ error: 'AI is out' }, { status: 422 }));
    const res = await call();
    expect(res.status).toBe(502);
    expect(await res.text()).toContain('AI is out');
  });

  const tick = async iso => {
    let job;
    await worker.scheduled({ scheduledTime: Date.parse(iso) }, env, { waitUntil: p => { job = p; } });
    return job;
  };
  const calls = () => fetch.mock.calls.filter(([u]) => u.includes('/api/ai')).map(([u, o]) => [u.split('type=')[1], JSON.parse(o.body).id]);

  it('briefs one waiting idea in the hours between, and posts nothing', async () => {
    site([{ id: 'post-1', enriched: true }, { id: 'post-2', enriched: false }, { id: 'seed-1', enriched: false }]);
    await tick('2026-12-18T03:00:00Z');
    expect(calls()).toEqual([['enrich', 'post-2']]);
  });

  it('still writes the daily idea at 09:00', async () => {
    site([{ id: 'post-2', enriched: false }], Response.json({ post: { id: 'post-3' } }, { status: 201 }));
    await tick('2026-12-18T09:00:00Z');
    expect(calls()).toEqual([['generate', undefined], ['enrich', 'post-3']]);
  });

  it('writes another idea later the same day', async () => {
    site([{ id: 'post-3', enriched: true, author: { username: 'gemma' }, createdAt: '2026-12-18T09:01:00Z' }], Response.json({ post: { id: 'post-4' } }, { status: 201 }));
    await tick('2026-12-18T18:00:00Z');
    expect(calls()).toEqual([['generate', undefined], ['enrich', 'post-4']]);
  });
});

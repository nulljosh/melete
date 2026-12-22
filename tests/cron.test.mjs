import { afterEach, describe, expect, it, vi } from 'vitest';
import worker, { hasToday, postedWithin } from '../worker/worker.js';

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

  it('knows whether an idea went up within a gap', () => {
    const now = new Date('2026-12-18T12:00:00Z');
    const posted = [{ author: { username: 'gemma' }, createdAt: '2026-12-18T11:30:00Z' }];
    expect(postedWithin(posted, 60, now)).toBe(true);
    expect(postedWithin(posted, 20, now)).toBe(false);
    expect(postedWithin([{ author: { username: 'josh' }, createdAt: '2026-12-18T11:30:00Z' }], 60, now)).toBe(false);
  });

  it('waits out IDEA_EVERY_MINUTES before the next idea', async () => {
    site([{ author: { username: 'gemma' }, createdAt: new Date(Date.now() - 30 * 60000).toISOString() }]);
    const res = await worker.fetch(new Request('https://x/', { headers: { authorization: 'Bearer s' } }), { ...env, IDEA_EVERY_MINUTES: '60' });
    expect(res.status).toBe(200);
    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('says why when nothing was posted', async () => {
    site([], Response.json({ error: 'AI is out' }, { status: 422 }));
    const res = await call();
    expect(res.status).toBe(502);
    expect(await res.text()).toContain('AI is out');
  });
});

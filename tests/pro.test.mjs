import { describe, it, expect, beforeEach, afterEach } from 'vitest';
import { createRequire } from 'module';

const require = createRequire(import.meta.url);
process.env.SPARK_ALLOW_MEMORY_STORE = '1';
process.env.SPARK_SERVICE_KEY = 'svc';
const stripe = require('../api/stripe.js');
const ai = require('../api/ai.js');
const removeAccount = require('../api/_lib/auth/delete-account.js');
const { issueToken } = require('../api/_lib/store');

const auth = 'Bearer ' + issueToken({ username: 'ana', userId: 'user-ana' });
const run = async (handler, req) => {
  const out = {};
  const res = { status: c => ((out.status = c), res), json: b => ((out.body = b), res), setHeader: () => res };
  await handler({ method: 'GET', query: {}, headers: { authorization: auth, 'x-forwarded-for': String(Math.random()) }, body: {}, ...req }, res);
  return out;
};

// A stand-in for api.jaybulb.com: `plan` is what it says about the account, `made` how many brainstorms it has today
let calls, plan, made, realFetch;
beforeEach(() => {
  calls = []; plan = { pro: false, source: null, trial: true }; made = 0; realFetch = globalThis.fetch;
  globalThis.__env = { AI: { run: async () => ({ response: JSON.stringify({ ideas: [1, 2, 3].map(n => ({ title: 'Idea ' + n, content: 'Words.' })) }) }) } };
  globalThis.fetch = async (url, o = {}) => {
    const path = String(url).replace('https://api.jaybulb.com', ''), method = o.method || 'GET';
    calls.push({ path, method, headers: o.headers, body: o.body && JSON.parse(o.body) });
    if (path === '/pro/melete') return plan ? Response.json(plan) : Response.json({ error: 'down' }, { status: 500 });
    if (path === '/pro/melete/checkout') return plan.pro ? Response.json({ error: 'already Pro' }, { status: 409 }) : Response.json({ url: 'https://checkout.stripe.com/x' });
    if (path === '/pro/melete/apple') return Response.json({ pro: true, source: 'apple', trial: false });
    if (path === '/pro/melete/forget') return plan ? Response.json({ ok: true }) : Response.json({ error: 'down' }, { status: 502 });
    if (path.startsWith('/rest/idea_bases?')) return Response.json(Array.from({ length: Math.min(made, Number(path.match(/limit=(\d+)/)[1])) }, (_, id) => ({ id })));
    return Response.json([{ id: 'row' }]);
  };
});
afterEach(() => { globalThis.fetch = realFetch; delete globalThis.__env; });

describe('buying Pro', () => {
  it('asks for the signed-in person, whoever the body names', async () => {
    const r = await run(stripe, { method: 'POST', query: { action: 'checkout' }, body: { plan: 'yearly', trial: false, user_id: 'someone-else' } });
    expect(r).toEqual({ status: 200, body: { url: 'https://checkout.stripe.com/x' } });
    expect(calls[0].headers['x-user-id']).toBe('user-ana');
    expect(calls[0].body).toEqual({ plan: 'yearly', trial: false });
  });
  it('passes an App Store purchase on, and only a whole one', async () => {
    expect((await run(stripe, { method: 'POST', query: { action: 'apple' }, body: { jws: 'a.b.c' } })).body).toEqual({ isPro: true, source: 'apple', trial: false });
    expect(calls[0]).toMatchObject({ path: '/pro/melete/apple', body: { jws: 'a.b.c' } });
    expect((await run(stripe, { method: 'POST', query: { action: 'apple' }, body: {} })).status).toBe(400);
  });
  it('needs an account', async () => {
    expect((await run(stripe, { query: { action: 'status' }, headers: {} })).status).toBe(401);
    expect(calls).toHaveLength(0);
  });
  it('will not sell it twice, and says when payments are down', async () => {
    plan = { pro: true, source: 'stripe' };
    expect((await run(stripe, { method: 'POST', query: { action: 'checkout' } })).status).toBe(409);
    plan = null;
    expect((await run(stripe, { query: { action: 'status' } })).status).toBe(502);
  });
});

describe('brainstorms a day', () => {
  const brainstorm = () => run(ai, { method: 'POST', query: { type: 'idea-base' }, body: { topic: 'bees' } });
  it('gives everyone one, then stops without naming a price', async () => {
    expect((await brainstorm()).status).toBe(201);
    made = 1;
    const r = await brainstorm();
    expect(r.status).toBe(403);
    expect(r.body.pro).toBe(false);
    expect(r.body.error).not.toMatch(/Pro|\$/);
  });
  it('gives Pro twenty', async () => {
    plan = { pro: true, source: 'stripe' }; made = 19;
    expect((await brainstorm()).status).toBe(201);
    made = 20;
    expect((await brainstorm()).status).toBe(403);
  });
  it('does not turn anyone away when the Pro lookup is down', async () => {
    plan = null; made = 5;
    expect((await brainstorm()).status).toBe(201);
  });
  it('shows the writer the ideas people voted up, and still works when votes cannot be read', async () => {
    const prompts = [], write = globalThis.__env.AI.run, api = globalThis.fetch;
    globalThis.__env.AI.run = async (model, o) => { prompts.push(o.messages[0].content); return write(model, o); };
    let top = () => Response.json([{ title: 'Hive log by voice', content: 'Gloves are sticky.', score: 3 }, { title: 'Nobody liked this one', content: 'Meh.', score: 0 }]);
    globalThis.fetch = async (url, o) => String(url).includes('order=score.desc') ? top() : api(url, o);
    expect((await brainstorm()).status).toBe(201);
    expect(prompts[0]).toContain('- Hive log by voice: Gloves are sticky.');
    expect(prompts[0]).not.toContain('Nobody liked this one');
    top = () => Response.json({ error: 'down' }, { status: 500 });
    expect((await brainstorm()).status).toBe(201);
    expect(prompts[1]).not.toContain('voted these up');
  });
});

describe('deleting an account', () => {
  it('stops the plan first, and keeps the account if it cannot', async () => {
    expect((await run(removeAccount, { method: 'POST' })).status).toBe(200);
    expect(calls.map(c => c.method + ' ' + c.path.split('?')[0])).toEqual(['POST /pro/melete/forget', 'DELETE /rest/users']);
    calls.length = 0; plan = null;
    expect((await run(removeAccount, { method: 'POST' })).status).toBe(500);
    expect(calls.some(c => c.method === 'DELETE')).toBe(false);
  });
});

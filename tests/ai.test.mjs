import { describe, it, expect, beforeEach, afterEach } from 'vitest';
import { createRequire } from 'module';

const require = createRequire(import.meta.url);
const ai = require('../api/ai.js');

// Minimal (req, res) doubles matching the shape functions/_adapter.js builds.
function mkRes() {
  const state = { status: 0, body: null };
  const res = {
    status(code) { state.status = code; return res; },
    json(body) { state.body = body; return res; },
    send(body) { state.body = body; return res; },
    setHeader() { return res; }
  };
  return { res, state };
}

const mkReq = (auth, body) => ({
  method: 'POST',
  headers: auth ? { authorization: auth } : {},
  query: { type: 'enrich' },
  body: body || {}
});

describe('enrich auth: the cron worker gets in, nobody else does', () => {
  beforeEach(() => { process.env.SPARK_DAEMON_SECRET = 'test-secret'; });

  it('rejects an unauthenticated caller', async () => {
    const { res, state } = mkRes();
    await ai(mkReq(null, { id: 'post-1' }), res);
    expect(state.status).toBe(401);
  });

  it('rejects a wrong bearer', async () => {
    const { res, state } = mkRes();
    await ai(mkReq('Bearer wrong', { id: 'post-1' }), res);
    expect(state.status).toBe(401);
  });

  // The daemon bearer must clear the auth gate. It then fails later on the
  // missing id, which is exactly how we know it got past authentication.
  it('accepts the daemon bearer', async () => {
    const { res, state } = mkRes();
    await ai(mkReq('Bearer test-secret', {}), res);
    expect(state.status).toBe(400);
    expect(state.body.error).toMatch(/id required/);
  });

  it('does not accept any bearer when the secret is unset', async () => {
    delete process.env.SPARK_DAEMON_SECRET;
    const { res, state } = mkRes();
    await ai(mkReq('Bearer undefined', { id: 'post-1' }), res);
    expect(state.status).toBe(401);
  });
});

describe('password reset tells the truth when it cannot send', () => {
  process.env.SPARK_ALLOW_MEMORY_STORE = '1';
  const reset = require('../api/_lib/auth/password-reset.js');
  const mail = require('../api/_lib/mail.js');
  const store = require('../api/_lib/store.js');

  // A reset is only attempted for a user that exists and has an email, so the
  // failure paths below are unreachable without one.
  beforeEach(async () => {
    store._resetMemoryStore();
    await store.createUser({ username: 'someone', password: 'pw12345678', email: 'someone@example.com' });
  });

  const mkReq = () => ({
    method: 'POST',
    headers: {},
    query: { action: 'forgot' },
    body: { username: 'someone' }
  });

  it('503s rather than promising a link no transport can deliver', async () => {
    delete process.env.RESEND_API_KEY;
    delete globalThis.__env;
    mail._setClient(null);
    const { res, state } = mkRes();
    await reset(mkReq(), res);
    expect(state.status).toBe(503);
    expect(state.body.error).toMatch(/unavailable/i);
  });

  it('503s when a configured transport is actually broken', async () => {
    mail._setClient({ emails: { send: async () => ({ error: { message: 'invalid api key' } }) } });
    const { res, state } = mkRes();
    await reset(mkReq(), res);
    mail._setClient(null);
    expect(state.status).toBe(503);
  });

  it('keeps the account-existence-hiding generic reply when mail works', async () => {
    mail._setClient({ emails: { send: async () => ({ error: null }) } });
    const { res, state } = mkRes();
    await reset(mkReq(), res);
    mail._setClient(null);
    expect(state.status).toBe(200);
    expect(state.body.message).toMatch(/if an account exists/i);
  });
});

describe('generate repeat guard', () => {
  const recent = [
    'Shared grocery budget tracker for roommates',
    'Shared credit card tracker for roommates',
    'Recycling guide for local bins'
  ];
  it('rejects a title that reuses half the words of a recent one', () => {
    expect(ai.tooSimilar('Shared car maintenance tracker for roommates', recent)).toBe(true);
  });
  it('rejects a third title with the same opening word', () => {
    expect(ai.tooSimilar('Shared recycling bin tracker for apartment complexes', recent)).toBe(true);
  });
  it('lets a new idea through', () => {
    expect(ai.tooSimilar('Voice memos that organize themselves', recent)).toBe(false);
  });
});

describe('generate judge', () => {
  const idea = { title: 'Chore tracker', content: 'Track chores.' };
  it('rejects what the judge calls generic', async () => {
    const v = await ai.judgeIdea(idea, async () => '{"specific": false, "reason": "generic tracker"}');
    expect(v).toEqual({ ok: false, reason: 'generic tracker' });
  });
  it('passes a specific idea', async () => {
    expect((await ai.judgeIdea(idea, async () => '```json\n{"specific": true}\n```')).ok).toBe(true);
  });
  it('lets the draft through when the judge mumbles or fails', async () => {
    expect((await ai.judgeIdea(idea, async () => 'hmm, maybe')).ok).toBe(true);
    expect((await ai.judgeIdea(idea, async () => { throw new Error('AI down'); })).ok).toBe(true);
  });
});

describe('generate learns from votes', () => {
  let prompts, top, draft;
  const realFetch = globalThis.fetch;
  const realKey = process.env.SPARK_SERVICE_KEY;
  beforeEach(() => {
    process.env.SPARK_DAEMON_SECRET = 'test-secret';
    process.env.SPARK_SERVICE_KEY = 'svc';
    prompts = [];
    draft = 'Hive weight log by voice';
    top = () => Response.json([
      { title: 'Swap finder for night nurses', content: 'Swaps happen by text.', score: 4 },
      { title: 'Nobody liked this one', content: 'Meh.', score: 0 }
    ]);
    globalThis.__env = { AI: { run: async (_, { messages }) => {
      prompts.push(messages[0].content);
      return { response: messages[0].content.startsWith('You review') ? '{"specific": true}' : JSON.stringify({ title: draft, content: 'Pain. Fix.' }) };
    } } };
    globalThis.fetch = async (url, o = {}) => {
      if (o.method === 'POST') return Response.json([{ id: 'post-1' }]);
      return String(url).includes('order=score.desc') ? top() : Response.json([{ title: 'Recycling guide for local bins' }]);
    };
  });
  afterEach(() => {
    globalThis.fetch = realFetch;
    delete globalThis.__env;
    if (realKey === undefined) delete process.env.SPARK_SERVICE_KEY; else process.env.SPARK_SERVICE_KEY = realKey;
  });
  const generate = async () => {
    const { res, state } = mkRes();
    await ai({ ...mkReq('Bearer test-secret'), query: { type: 'generate' } }, res);
    return state;
  };

  it('shows the writer the ideas people voted up, and only those', async () => {
    expect((await generate()).status).toBe(201);
    expect(prompts[0]).toContain('- Swap finder for night nurses: Swaps happen by text.');
    expect(prompts[0]).not.toContain('Nobody liked this one');
  });
  it('asks for an idea one person can build in a weekend', async () => {
    await generate();
    expect(prompts[0]).toContain('stupid simple');
  });
  it('will not post a copy of a liked idea', async () => {
    draft = 'Swap finder for night nurses';
    expect((await generate()).status).toBe(422);
  });
  it('still posts when the votes cannot be read', async () => {
    top = () => Response.json({ error: 'down' }, { status: 500 });
    expect((await generate()).status).toBe(201);
    expect(prompts[0]).not.toContain('voted these up');
  });
});

describe('build writes a working page for an idea', () => {
  const { issueToken } = require('../api/_lib/store.js');
  const realFetch = globalThis.fetch;
  const realKey = process.env.SPARK_SERVICE_KEY;
  let reply, rows, prompt, ip = 0;
  beforeEach(() => {
    process.env.SPARK_SERVICE_KEY = 'svc';
    rows = [{ title: 'Hive log', content: 'Pain. Fix.', enrichment_spec: '- One big button' }];
    reply = 'Here you go:\n```html\n<!doctype html><html><body>Hive</body></html>\n```';
    globalThis.__env = { AI: { run: async (_, { messages }) => { prompt = messages[0].content; return { response: reply }; } } };
    globalThis.fetch = async () => Response.json(rows);
  });
  afterEach(() => {
    globalThis.fetch = realFetch;
    delete globalThis.__env;
    if (realKey === undefined) delete process.env.SPARK_SERVICE_KEY; else process.env.SPARK_SERVICE_KEY = realKey;
  });
  const build = async (from = 'ip-' + ip++, signedIn = true) => {
    const { res, state } = mkRes();
    const headers = { 'x-forwarded-for': from };
    if (signedIn) headers.authorization = 'Bearer ' + issueToken({ username: 'ana', userId: 'user-ana' });
    await ai({ method: 'POST', headers, query: { type: 'build' }, body: { id: 'post-1' } }, res);
    return state;
  };

  it('returns only the page, built from the idea and its spec', async () => {
    const state = await build();
    expect(state.status).toBe(200);
    expect(state.body.html).toBe('<!doctype html><html><body>Hive</body></html>');
    expect(prompt).toContain('Hive log');
    expect(prompt).toContain('One big button');
  });
  it('needs a signed-in person', async () => {
    expect((await build(undefined, false)).status).toBe(401);
  });
  it('refuses a page that was cut off', async () => {
    reply = '<!doctype html><html><body><script>let a =';
    expect((await build()).status).toBe(422);
  });
  it('says so when the idea is gone', async () => {
    rows = [];
    expect((await build()).status).toBe(404);
  });
  it('stops at two a minute', async () => {
    await build('busy');
    await build('busy');
    expect((await build('busy')).status).toBe(429);
  });
});

describe('a model of our own', () => {
  const STOCK = '@cf/openai/gpt-oss-120b';
  const OWN = '@cf/example/own-model';
  const realFetch = globalThis.fetch;
  const realKey = process.env.SPARK_SERVICE_KEY;
  const realModel = process.env.SPARK_AI_MODEL;
  let used, own;
  beforeEach(() => {
    process.env.SPARK_DAEMON_SECRET = 'test-secret';
    process.env.SPARK_SERVICE_KEY = 'svc';
    process.env.SPARK_AI_MODEL = OWN;
    used = [];
    const brief = { response: '{"spec": "- One button", "plan": "1. Ship it"}' };
    own = () => brief;
    globalThis.__env = { AI: { run: async model => { used.push(model); return model === OWN ? own() : brief; } } };
    globalThis.fetch = async () => Response.json([{ title: 'Hive log', content: 'Pain. Fix.', category: 'tech' }]);
  });
  afterEach(() => {
    globalThis.fetch = realFetch;
    delete globalThis.__env;
    if (realKey === undefined) delete process.env.SPARK_SERVICE_KEY; else process.env.SPARK_SERVICE_KEY = realKey;
    if (realModel === undefined) delete process.env.SPARK_AI_MODEL; else process.env.SPARK_AI_MODEL = realModel;
  });
  const enrich = async () => {
    const { res, state } = mkRes();
    await ai(mkReq('Bearer test-secret', { id: 'post-1' }), res);
    return state.status;
  };

  it('stays on the stock model when none is set', async () => {
    delete process.env.SPARK_AI_MODEL;
    expect(await enrich()).toBe(200);
    expect(used).toEqual([STOCK]);
  });
  it('uses ours when it is set', async () => {
    expect(await enrich()).toBe(200);
    expect(used).toEqual([OWN]);
  });
  it('falls back to the stock model when ours fails or says nothing', async () => {
    own = () => { throw new Error('no such model'); };
    expect(await enrich()).toBe(200);
    own = () => ({ response: '' });
    expect(await enrich()).toBe(200);
    expect(used).toEqual([OWN, STOCK, OWN, STOCK]);
  });
  it('falls back to the stock model when ours answers with something unusable', async () => {
    own = () => ({ response: 'Sure! Here is a plan.' });
    expect(await enrich()).toBe(200);
    expect(used).toEqual([OWN, STOCK]);
  });
});

describe('daily seeds from the X bookmarks', () => {
  const { SEEDS, seedFor } = require('../api/_lib/seeds.js');
  it('hands out one seed per day in order, then none', () => {
    expect(seedFor(new Date('2026-11-21T09:00:00Z'))).toBe(null);
    expect(seedFor(new Date('2026-11-22T09:00:00Z'))).toBe(SEEDS[0]);
    expect(seedFor(new Date('2026-11-23T09:00:00Z'))).toBe(SEEDS[1]);
    expect(seedFor(new Date(Date.parse('2026-11-22T09:00:00Z') + SEEDS.length * 864e5))).toBe(null);
  });
  it('every seed credits an X post and has no emojis', () => {
    for (const s of SEEDS) {
      expect(s.src).toMatch(/^https:\/\/x\.com\/\w+\/status\/\d+$/);
      expect(s.seed).not.toMatch(/\p{Extended_Pictographic}/u);
    }
  });
});

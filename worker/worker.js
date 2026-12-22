// Daily trigger for the Sparkjar idea feed.
//
// ponytail: no logic lives here. The generator and enricher are already in
// api/ai.js on the Pages project; this Worker exists solely because Cloudflare
// Pages cannot hold a cron trigger. Two authenticated fetches, nothing else.
// heyitsmejosh.com lapsed 2026-10-13; the cron silently posted nothing after that.
const SITE = 'https://melete.jaybulb.com';

async function post(path, secret, body) {
  const res = await fetch(SITE + path, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: 'Bearer ' + secret
    },
    body: JSON.stringify(body || {})
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* non-JSON error page */ }
  return { status: res.status, json, text };
}

// Is today's idea (UTC) already in the feed? The later runs are second chances, not extra ideas.
export function hasToday(posts, now = new Date()) {
  const day = now.toISOString().slice(0, 10);
  return posts.some(p => (p.author?.username || p.author_username) === 'gemma' && String(p.created_at || p.createdAt).startsWith(day));
}

// Has an idea gone up in the last `minutes`? Used when IDEA_EVERY_MINUTES sets a gap other than a day.
export function postedWithin(posts, minutes, now = new Date()) {
  const since = now.getTime() - minutes * 60000;
  return posts.some(p => (p.author?.username || p.author_username) === 'gemma' && Date.parse(p.created_at || p.createdAt) >= since);
}

// How often the feed gets a new idea. The cron sets how often this Worker wakes up;
// IDEA_EVERY_MINUTES sets how long an idea stays the latest one. Unset means one a day.
const DAY_MINUTES = 1440;

// Throws when nothing was posted, so Cloudflare counts the run as failed. It used to log and return,
// and the feed went quiet from 2026-12-02 without anyone noticing.
async function run(env) {
  const secret = env.SPARK_DAEMON_SECRET;
  if (!secret) throw new Error('[cron] SPARK_DAEMON_SECRET not set');

  const feed = await (await fetch(SITE + '/api/posts')).json();
  const posts = Array.isArray(feed) ? feed : feed.posts || [];
  const every = Number(env.IDEA_EVERY_MINUTES) > 0 ? Number(env.IDEA_EVERY_MINUTES) : DAY_MINUTES;
  const due = every === DAY_MINUTES ? !hasToday(posts) : !postedWithin(posts, every);
  if (!due) return console.log(`[cron] an idea went up within the last ${every} minutes`);

  const gen = await post('/api/ai?type=generate', secret);
  console.log(`[cron] generate -> ${gen.status}`);
  const id = gen.json && gen.json.post && gen.json.post.id;
  if (!id) throw new Error(`[cron] generate ${gen.status}, no post: ${gen.text.slice(0, 200)}`);

  const enr = await post('/api/ai?type=enrich', secret, { id });
  console.log(`[cron] enrich ${id} -> ${enr.status}`);
}

export default {
  async scheduled(event, env, ctx) {
    ctx.waitUntil(run(env));
  },
  // Manual trigger for verification; same secret gate as the API itself.
  async fetch(request, env) {
    const auth = request.headers.get('authorization') || '';
    if (!env.SPARK_DAEMON_SECRET || auth !== 'Bearer ' + env.SPARK_DAEMON_SECRET) {
      return new Response('Unauthorized', { status: 401 });
    }
    try { await run(env); } catch (e) { return new Response(e.message + '\n', { status: 502 }); }
    return new Response('ok\n');
  }
};

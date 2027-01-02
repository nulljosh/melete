// Hourly trigger for the Sparkjar idea feed: five new ideas a day, each built into
// a small working app, and a build brief for one older idea in every other hour.
//
// ponytail: no AI logic lives here. The generator and enricher are already in
// api/ai.js on the Pages project; this Worker exists solely because Cloudflare
// Pages cannot hold a cron trigger. It picks the job and makes the calls.
// heyitsmejosh.com lapsed 2026-10-13; the cron silently posted nothing after that.
const SITE = 'https://flint.jaybulb.com';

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

// Does the feed already have an idea from today (UTC)? Keeps a run by hand from adding an extra one.
export function hasToday(posts, now = new Date()) {
  const day = now.toISOString().slice(0, 10);
  return posts.some(p => (p.author?.username || p.author_username) === 'gemma' && String(p.created_at || p.createdAt).startsWith(day));
}

// UTC hours that each write one new idea. Every other hour only works through the backlog.
// Add hours for more ideas; one a minute would bury what people post and use up the AI quota.
const IDEA_HOURS = [9, 12, 15, 18, 21];

// Write the build brief for one older idea that has none. Picked at random, so one post the model
// keeps failing on cannot block the rest. seed-* is the offline fallback list, not real rows.
async function briefOne(posts, secret) {
  const waiting = posts.filter(p => p.id && !p.enriched && !String(p.id).startsWith('seed-'));
  if (!waiting.length) return console.log('[cron] every idea has its brief');
  const { id } = waiting[Math.floor(Math.random() * waiting.length)];
  const enr = await post('/api/ai?type=enrich', secret, { id });
  console.log(`[cron] backlog enrich ${id} -> ${enr.status}, ${waiting.length} were waiting`);
  if (enr.status !== 200) throw new Error(`[cron] enrich ${id} ${enr.status}: ${enr.text.slice(0, 200)}`);
}

// Shorten one older AI idea that runs long. api/ai.js checks it again and keeps the old text.
// Does nothing once none are left.
async function rewriteOne(posts, secret) {
  const wordy = posts.filter(p => p.id && p.author?.username === 'gemma' &&
    String(p.content || '').replace(/\n\nSparked by \S+\s*$/, '').split(/\s+/).filter(Boolean).length > 35);
  if (!wordy.length) return;
  const { id } = wordy[Math.floor(Math.random() * wordy.length)];
  const res = await post('/api/ai?type=rewrite', secret, { id });
  console.log(`[cron] rewrite ${id} -> ${res.status}, ${wordy.length} were wordy`);
  if (res.status !== 200) throw new Error(`[cron] rewrite ${id} ${res.status}: ${res.text.slice(0, 200)}`);
}

// Throws when nothing was posted, so Cloudflare counts the run as failed. It used to log and return,
// and the feed went quiet from 2026-12-02 without anyone noticing.
// `write` is set by the schedule; a run by hand leaves it out and writes only if today has no idea.
async function run(env, write) {
  const secret = env.SPARK_DAEMON_SECRET;
  if (!secret) throw new Error('[cron] SPARK_DAEMON_SECRET not set');

  const feed = await (await fetch(SITE + '/api/posts')).json();
  const posts = Array.isArray(feed) ? feed : feed.posts || [];
  if (!(write ?? !hasToday(posts))) {
    // A failed brief still fails the run, but must not cost a wordy idea its turn.
    try { await briefOne(posts, secret); } finally { await rewriteOne(posts, secret); }
    return;
  }

  const gen = await post('/api/ai?type=generate', secret);
  console.log(`[cron] generate -> ${gen.status}`);
  const id = gen.json && gen.json.post && gen.json.post.id;
  if (!id) throw new Error(`[cron] generate ${gen.status}, no post: ${gen.text.slice(0, 200)}`);

  const enr = await post('/api/ai?type=enrich', secret, { id });
  console.log(`[cron] enrich ${id} -> ${enr.status}`);

  // After the brief, because the builder reads its spec. The idea is already up, so a failed build only logs.
  const built = await post('/api/ai?type=build', secret, { id });
  console.log(`[cron] build ${id} -> ${built.status}${built.status === 200 ? '' : ': ' + built.text.slice(0, 200)}`);
}

export default {
  async scheduled(event, env, ctx) {
    ctx.waitUntil(run(env, IDEA_HOURS.includes(new Date(event.scheduledTime).getUTCHours())));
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

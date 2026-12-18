// Melete Pro. The subscriptions live in the shared API (jaybulb-api src/pro.js), which sells through Stripe;
// Melete has its own accounts, so this server asks on the signed-in person's behalf with the service key.
const { getSparkConfig } = require('./spark');

// Brainstorms in any 24 hours. Everything else about posting, voting and commenting is free.
const BRAINSTORMS = { free: 1, pro: 20 };

async function pro(user, action = '', body) {
  const { url, key } = getSparkConfig();
  if (!key) throw new Error('spark_not_configured');
  const res = await fetch(`${url}/pro/melete${action && '/' + action}`, {
    method: body ? 'POST' : 'GET',
    headers: { 'x-service-key': key, 'x-user-id': user.userId, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined
  });
  const out = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(out.error || `pro_http_${res.status}`), { status: res.status });
  return out;
}

const isPro = async (user) => (await pro(user)).pro === true;

module.exports = { pro, isPro, BRAINSTORMS };

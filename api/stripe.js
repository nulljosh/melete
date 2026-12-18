// Buying and managing Melete Pro on the web. Stripe itself is behind the shared API; see _lib/pro.js.
//   GET  ?action=status                        -> { isPro, source, trial }
//   POST ?action=checkout { plan, trial }      -> { url }   trial: false pays today
//   POST ?action=apple { jws }                 -> as status   StoreKit's signed transaction
//   POST ?action=portal                        -> { url }   change card or cancel
const { pro } = require('./_lib/pro');
const { parseToken } = require('./posts');
const { getIp, checkRateLimit } = require('./_lib/ratelimit');

const show = (s) => ({ isPro: s.pro, source: s.source, trial: s.trial });
const SAY = { 400: 'That is not a Melete purchase', 404: 'No subscription to manage', 409: 'You already have Pro' };

module.exports = async function handler(req, res) {
  if (req.method === 'OPTIONS') return res.status(200).end();
  const { action } = req.query;
  const user = parseToken(req.headers.authorization, req.headers.cookie);
  if (!user) return res.status(401).json({ error: 'Authentication required' });
  try {
    if (req.method === 'GET' && action === 'status') {
      return res.status(200).json(show(await pro(user)));
    }
    if (req.method === 'POST' && action === 'apple') {
      const jws = (req.body || {}).jws;
      if (typeof jws !== 'string') return res.status(400).json({ error: SAY[400] });
      return res.status(200).json(show(await pro(user, 'apple', { jws })));
    }
    if (req.method === 'POST' && (action === 'checkout' || action === 'portal')) {
      if (!checkRateLimit('pay:' + getIp(req), 10, 60_000)) return res.status(429).json({ error: 'Too many requests' });
      const b = req.body || {};
      const { url } = await pro(user, action, { plan: b.plan === 'yearly' ? 'yearly' : 'monthly', trial: b.trial !== false });
      return res.status(200).json({ url });
    }
  } catch (err) {
    console.error(`[PRO/${action}]`, err.message);
    return res.status(SAY[err.status] ? err.status : 502).json({ error: SAY[err.status] || 'Payments are unavailable, try again' });
  }
  return res.status(400).json({ error: 'Unknown action' });
};

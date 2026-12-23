// Sign in with Apple on the web.
//   GET  ?status=1  says whether it is set up, so the page can hide the button
//   GET             redirects to Apple
//   POST            Apple's form_post callback, carrying the identity token
const crypto = require('crypto');
const { parseCookie } = require('../store');
const { APPLE_ISSUER, signInAppleUser, verifyWithApple } = require('./apple');

// Lax would drop the cookie on Apple's cross-site POST, so it has to be None.
const nonceCookie = (value, maxAge) =>
  `apple_nonce=${value}; Path=/api/auth; HttpOnly; Secure; SameSite=None; Max-Age=${maxAge}`;

// Apple sends the name once, on the first authorization, as a JSON string.
function parseName(user) {
  try {
    const { name } = JSON.parse(user);
    return { givenName: name.firstName, familyName: name.lastName };
  } catch {
    return null;
  }
}

module.exports = async function handler(req, res) {
  const servicesId = (process.env.APPLE_SERVICES_ID || '').trim();
  const siteUrl = process.env.SITE_URL || 'https://melete.jaybulb.com';
  const self = `${siteUrl}/api/auth/apple-web`;

  if (req.method === 'GET' && req.query.status) {
    return res.status(200).json({ enabled: !!servicesId });
  }
  if (!servicesId) {
    return res.status(501).json({ error: 'Sign in with Apple is not configured: add APPLE_SERVICES_ID' });
  }

  if (req.method === 'GET') {
    // The old hosts still serve the app. Start on the callback's host, or the nonce cookie is not there on return.
    if (req.headers.host && req.headers.host !== new URL(siteUrl).host) {
      return res.writeHead(302, { Location: self }).end();
    }
    const nonce = crypto.randomBytes(16).toString('hex');
    const params = new URLSearchParams({
      client_id: servicesId,
      redirect_uri: self,
      response_type: 'code id_token',
      response_mode: 'form_post',
      scope: 'name email',
      nonce,
    });
    // Apple's docs ask for %20 between scopes; URLSearchParams writes +.
    const query = params.toString().replace(/\+/g, '%20');
    return res.writeHead(302, {
      'Set-Cookie': nonceCookie(nonce, 600),
      Location: `${APPLE_ISSUER}/auth/authorize?${query}`,
    }).end();
  }
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  // 303 so the browser follows Apple's POST with a GET.
  const fail = reason => res.writeHead(303, { Location: `${siteUrl}/app.html?auth_error=${reason}` }).end();

  const { id_token: identityToken, user } = req.body || {};
  res.setHeader('Set-Cookie', nonceCookie('', 0));
  if (!identityToken) return fail('apple_denied');

  try {
    const payload = await verifyWithApple(identityToken, servicesId);
    // The nonce ties the token to the browser that asked for it.
    const { apple_nonce: nonce } = parseCookie(req.headers.cookie);
    if (!nonce || payload.nonce !== nonce) return fail('apple_expired');

    const account = await signInAppleUser(res, {
      appleId: payload.sub,
      email: payload.email || null,
      fullName: parseName(user),
    });
    if (!account) return fail('apple_create');

    // Store the token the way app.html's login() does. A page, not a redirect, keeps it out of the URL.
    const js = value => JSON.stringify(value).replace(/</g, '\\u003c');
    const { token, username, userId } = account;
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.setHeader('Cache-Control', 'no-store');
    return res.status(200).send(`<!doctype html><title>Melete</title><script>
localStorage.setItem('spark_token', ${js(token)});
localStorage.setItem('spark_user', ${js(JSON.stringify({ username, userId }))});
location.replace('/app.html');
</script>`);
  } catch (err) {
    console.error('[APPLE WEB]', err.message);
    return fail('apple_error');
  }
};

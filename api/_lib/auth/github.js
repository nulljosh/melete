// Redirect to GitHub OAuth authorization
module.exports = function handler(req, res) {
  const clientId = process.env.GITHUB_CLIENT_ID;
  if (!clientId) {
    return res.status(501).json({ error: 'GitHub OAuth not configured — add GITHUB_CLIENT_ID to Pages secrets' });
  }
  const state = require('crypto').randomBytes(16).toString('hex');
  const params = new URLSearchParams({
    state,
    client_id: clientId,
    scope: 'user:email',
    redirect_uri: `${process.env.SITE_URL || 'https://melete.jaybulb.com'}/api/auth/github-callback`,
  });
  res.writeHead(302, {
    Location: `https://github.com/login/oauth/authorize?${params}`,
    'Set-Cookie': `gh_state=${state}; HttpOnly; Secure; SameSite=Lax; Path=/; Max-Age=600`,
  });
  res.end();
};

import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest';
import { createRequire } from 'module';
import { adapt } from '../functions/_adapter.js';
// Still needed further down to scan api/ source files on disk (not for the
// removed /tmp user store).
import fs from 'fs';

const require = createRequire(import.meta.url);

// The /tmp JSON store is gone (no filesystem on Cloudflare Workers). These
// tests run against the opt-in in-memory store instead; production leaves
// SPARK_ALLOW_MEMORY_STORE unset so a missing Supabase config fails loudly.
process.env.SPARK_ALLOW_MEMORY_STORE = '1';

beforeEach(() => {
  require('../api/_lib/store')._resetMemoryStore();
});

const {
  createUser,
  findUserByUsername,
  issueToken,
  verifyToken,
  verifyPassword,
  deriveUser,
  createSession,
  resolveSession,
  parseCookie,
} = require('../api/_lib/store');

describe('Password hashing (bcrypt)', () => {
  it('should verify correct password', async () => {
    const user = await createUser({ username: 'test', email: 'test@test.com', password: 'password123' });
    expect(user).not.toBeNull();
    expect(user.passwordHash).toBeTruthy();
    expect(user.passwordHash.startsWith('$2')).toBe(true); // bcrypt prefix
    expect(verifyPassword('password123', user)).toBe(true);
  });

  it('should reject incorrect password', async () => {
    const user = await createUser({ username: 'test2', password: 'password123' });
    expect(verifyPassword('wrongpassword', user)).toBe(false);
  });
});

describe('JWT tokens', () => {
  it('should issue a valid JWT', () => {
    const user = { username: 'testuser', userId: 'user-123' };
    const token = issueToken(user);
    expect(token).toBeTruthy();
    const parts = token.split('.');
    expect(parts).toHaveLength(3);
  });

  it('should verify a valid JWT', () => {
    const user = { username: 'testuser', userId: 'user-123' };
    const token = issueToken(user);
    const result = verifyToken(token);
    expect(result).not.toBeNull();
    expect(result.username).toBe('testuser');
    expect(result.userId).toBe('user-123');
  });

  it('should reject an invalid JWT', () => {
    const result = verifyToken('invalid.token.here');
    expect(result).toBeNull();
  });

  it('should reject unsigned Base64 tokens (auth bypass closed)', () => {
    const forgedToken = Buffer.from('legacyuser:user-old-123').toString('base64');
    const result = verifyToken(forgedToken);
    expect(result).toBeNull();
  });
});

describe('User CRUD', () => {
  it('should create a user with bcrypt hash', async () => {
    const user = await createUser({ username: 'newuser', email: 'new@test.com', password: 'pass123456' });
    expect(user).not.toBeNull();
    expect(user.username).toBe('newuser');
    expect(user.userId).toMatch(/^user-/);
    expect(user.passwordHash).toBeTruthy();
    expect(user.passwordHash.startsWith('$2')).toBe(true);
  });

  it('should prevent duplicate usernames', async () => {
    await createUser({ username: 'dupe', password: 'pass123456' });
    const second = await createUser({ username: 'dupe', password: 'pass123456' });
    expect(second).toBeNull();
  });

  it('should find user by username', async () => {
    await createUser({ username: 'findme', password: 'pass123456' });
    const found = await findUserByUsername('findme');
    expect(found).not.toBeNull();
    expect(found.username).toBe('findme');
  });

  it('should return null for missing user', async () => {
    const found = await findUserByUsername('nonexistent');
    expect(found).toBeNull();
  });
});

describe('Derived users', () => {
  it('should derive deterministic user from credentials', () => {
    const user1 = deriveUser('test', 'pass');
    const user2 = deriveUser('test', 'pass');
    expect(user1.userId).toBe(user2.userId);
    expect(user1.userId).toMatch(/^derived-/);
  });

  it('should produce different IDs for different inputs', () => {
    const user1 = deriveUser('test', 'pass1');
    const user2 = deriveUser('test', 'pass2');
    expect(user1.userId).not.toBe(user2.userId);
  });
});

describe('Sessions', () => {
  it('should create and resolve a session', () => {
    const user = { username: 'sessuser', userId: 'user-sess-1' };
    // Sessions are stateless: session.id *is* the signed JWT, so resolving one
    // means verifying it. A placeholder string no longer resolves, which is the
    // point — a forged cookie can't mint a session.
    const session = createSession({ user, token: issueToken(user) });
    expect(session.id).toBeTruthy();
    expect(session.username).toBe('sessuser');

    const resolved = resolveSession(session.id);
    expect(resolved).not.toBeNull();
    expect(resolved.username).toBe('sessuser');
    expect(resolved.userId).toBe('user-sess-1');
  });

  it('should not resolve an unsigned session id', () => {
    expect(resolveSession('tok')).toBeNull();
    expect(resolveSession(undefined)).toBeNull();
  });

  it('should return null for invalid session', () => {
    expect(resolveSession('nonexistent')).toBeNull();
    expect(resolveSession(null)).toBeNull();
    expect(resolveSession('')).toBeNull();
  });
});

describe('Cookie parsing', () => {
  it('should parse cookie string', () => {
    const cookies = parseCookie('spark_session=abc123; theme=dark');
    expect(cookies.spark_session).toBe('abc123');
    expect(cookies.theme).toBe('dark');
  });

  it('should handle empty/null input', () => {
    expect(parseCookie(null)).toEqual({});
    expect(parseCookie('')).toEqual({});
  });
});

// The `users` table has TWO id columns: `id` (bigint identity PK) and `user_id`
// (text, the "user-<ts>-<rand>" value carried in the JWT). Filtering the bigint
// column by a text userId makes Postgres error, so the request 500s. That broke
// account deletion (App Store 5.1.1(v)) and avatar upload silently.
describe('users table queries filter by the correct id column', () => {
  const apiFiles = fs
    .readdirSync('api', { recursive: true })
    .filter((f) => f.endsWith('.js'))
    .map((f) => `api/${f}`);

  it('never filters the bigint `id` column by a text userId', () => {
    const offenders = apiFiles.filter((f) =>
      /users\?id=eq\.\$\{[^}]*userId/.test(fs.readFileSync(f, 'utf8'))
    );
    expect(offenders).toEqual([]);
  });
});

describe('Sign in with Apple on the web', () => {
  const crypto = require('crypto');
  const jwt = require('jsonwebtoken');
  const auth = require('../api/auth');
  const URL_ = 'https://melete.jaybulb.com/api/auth/apple-web';
  const SERVICES_ID = 'test.services.id';
  const { publicKey, privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = { ...publicKey.export({ format: 'jwk' }), kid: 'web-test' };
  const idToken = (claims = {}) => jwt.sign(
    { iss: 'https://appleid.apple.com', aud: SERVICES_ID, sub: 'apple-sub-1', nonce: 'n1', ...claims },
    privateKey.export({ type: 'pkcs8', format: 'pem' }),
    { algorithm: 'RS256', keyid: 'web-test', expiresIn: 600 }
  );
  const get = (url = URL_) => adapt(auth, { request: new Request(url), env: {} });
  const callback = (fields, cookie = 'apple_nonce=n1') => adapt(auth, {
    request: new Request(URL_, { method: 'POST', headers: { cookie }, body: new URLSearchParams(fields) }),
    env: {}
  });
  let savedKey;

  beforeEach(() => {
    savedKey = process.env.SPARK_SERVICE_KEY;
    process.env.SPARK_SERVICE_KEY = 'svc';
    process.env.APPLE_SERVICES_ID = SERVICES_ID;
    vi.stubGlobal('fetch', vi.fn(async (url) => Response.json(
      String(url).includes('appleid.apple.com') ? { keys: [jwk] } : [{ id: 1, user_id: 'ap-1', username: 'muse' }]
    )));
  });
  afterEach(() => {
    vi.unstubAllGlobals();
    delete process.env.APPLE_SERVICES_ID;
    if (savedKey === undefined) delete process.env.SPARK_SERVICE_KEY;
    else process.env.SPARK_SERVICE_KEY = savedKey;
  });

  it('is off without a Services ID', async () => {
    delete process.env.APPLE_SERVICES_ID;
    expect(await (await get(`${URL_}?status=1`)).json()).toEqual({ enabled: false });
    expect((await get()).status).toBe(501);
  });

  it('redirects to Apple with the nonce it put in the cookie', async () => {
    const res = await get();
    expect(res.status).toBe(302);
    const to = new URL(res.headers.get('location'));
    expect(to.origin).toBe('https://appleid.apple.com');
    expect(to.searchParams.get('client_id')).toBe(SERVICES_ID);
    expect(to.searchParams.get('redirect_uri')).toBe(URL_);
    expect(res.headers.get('set-cookie')).toContain(`apple_nonce=${to.searchParams.get('nonce')};`);
  });

  it('signs in with a good token', async () => {
    const res = await callback({ id_token: idToken() });
    expect(res.status).toBe(200);
    expect(await res.text()).toContain('muse');
    expect(res.headers.getSetCookie().some((c) => c.startsWith('spark_session='))).toBe(true);
  });

  it('refuses another browser, another app and a cancelled sign-in', async () => {
    const reason = async (res) => new URL(res.headers.get('location')).searchParams.get('auth_error');
    expect(await reason(await callback({ id_token: idToken() }, 'apple_nonce=other'))).toBe('apple_expired');
    expect(await reason(await callback({ id_token: idToken() }, 'x=1'))).toBe('apple_expired');
    expect(await reason(await callback({ id_token: idToken({ aud: 'someone.else' }) }))).toBe('apple_error');
    expect(await reason(await callback({ error: 'user_cancelled_authorize' }))).toBe('apple_denied');
  });
});

// /api/auth/password-reset?action=forgot carries TWO actions: the route
// ("password-reset") and the sub-action password-reset.js reads ("forgot").
// The Pages route used to inject { action: 'password-reset' } into req.query,
// clobbering the caller's ?action= and making password reset a permanent
// "Unknown action" 400 in production.
describe('auth route dispatch does not clobber ?action=', () => {
  it('auth.js reads the route from the URL path, not req.query.action', () => {
    const src = fs.readFileSync('api/auth.js', 'utf8');
    const line = src.split('\n').find((l) => l.includes('const action ='));
    expect(line).toBeTruthy();
    // path regex must come before the req.query fallback
    expect(line.indexOf('req.url')).toBeLessThan(line.indexOf('req.query'));
  });

  it('the Pages auth route injects no query params', () => {
    const src = fs.readFileSync('functions/api/[[route]].js', 'utf8');
    expect(src).not.toMatch(/handlers\.auth,\s*query:\s*\{\s*action:/);
  });
});

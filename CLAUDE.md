# Melete

Web, iOS and macOS share one version (from 3.0 on).

Was Sparkjar, then Hotaru, Hikko and Thinkpond. Melete since 2026-10-19, named for the Muse of thought. Brand and design system: `brand/BRAND.md`. Open work lives in `roadmap.md`.

## What did not get renamed, on purpose
- Cloudflare Pages project is `sparkjar`. Deploy with `npm run deploy`.
- Home is `melete.jaybulb.com` (since 2026-10-19). `thinkpond.jaybulb.com` and `melete.jaybulb.com` still serve: 3.1 builds call thinkpond, older builds call hikko, and the GitHub OAuth callback stays on hikko. Never retire either.
- Bundle ids `com.heyitsmejosh.spark`, Xcode targets `Spark` / `SparkMac`, the `spark_*` localStorage keys, and the Pages project `sparkjar`.

## Money
Free, plus Pro on the web: $1.99 a month or $14.99 a year, 3 days free (2026-12-18, replaced the $1 unlock). Stripe lives behind api.jaybulb.com (`api/_lib/pro.js`). Accounts older than that day have Pro free. Nothing sold in the native apps yet.

## Rules

- No emojis
- No build step -- everything runs from index.html
- Mobile-first layout
- Respect the existing visual language; keep UI minimal and fast to scan
- Seed data fallback when D1 is empty or unreachable

## Run

```bash
npx serve .
npm test
npx wrangler deploy --config worker/wrangler.jsonc   # deploy the cron worker
```

## Layout

Feed uses CSS grid (`repeat(auto-fill, minmax(320px, 1fr))`), 3-line content clamp. No box-shadows anywhere.

## Theme

One preference for the whole site: `spark_theme` in localStorage, `dark` by
default. `theme.js` loads synchronously in every page's `<head>`, stamps
`data-theme` on `<html>` before first paint, wires any `[data-theme-toggle]`
button, and swaps any `[data-shot-dark][data-shot-light]` image. Pages declare
both palettes under `:root[data-theme="dark"]` and `:root[data-theme="light"]`
-- a token defined in only one block silently drops the declaration that uses
it, so keep the two blocks symmetric.

Hero screenshots are captured per theme:

```bash
npm i --no-save playwright && node scripts/screenshots.mjs
```

## Key Files

- index.html (landing page in the Themis style: laurel field, `melete.svg` engraving, footer tiles `mt-*.webp`, engraved wordmark)
- theme.js (shared light/dark control for every page -- see Theme below)
- api/posts.js (GET/POST posts, seed data fallback)
- api/ai.js (?type=generate|enrich|idea-base|notes|rfs -- all the AI paths, server-side)
- api/_lib/spark.js (client for the jaybulb-api Worker, which keeps rows in D1 and files in KV)
- worker/worker.js (cron trigger only -- calls the API above, holds no logic)
- sw.js

No `apple-itunes-app` tag on purpose: Safari's banner prints the App Store name, still Thinkpond. Put it back when the store says Melete.

## Content engine

The feed generates and enriches itself server-side. There is no local daemon and no
API key -- `callGemma` in `api/ai.js` runs Cloudflare Workers AI through the `AI`
binding, the same way nimble does.

- `POST /api/ai?type=generate` writes one idea to D1 (through the jaybulb-api Worker) as author `gemma`.
- `POST /api/ai?type=enrich` with `{id}` fills its spec + build plan.
- Both accept `Authorization: Bearer $SPARK_DAEMON_SECRET`; enrich also accepts a
  signed-in user token.

Cloudflare Pages cannot hold a cron trigger, so the schedule lives in a sidecar Worker (`worker/`) that does nothing but call
those two endpoints. It runs every hour: the daily idea at 09:00 UTC (second chances
at 12:00 and 15:00), and in every other run a brief for one post that has none. Deploy it
with `npx wrangler deploy --config worker/wrangler.jsonc`, and set its secret with
`npx wrangler secret put SPARK_DAEMON_SECRET --config worker/wrangler.jsonc` -- the
value must match the one on the Pages project.

To fire it by hand, POST `/` on the worker with the same bearer.

Backlog: `SPARK_DAEMON_SECRET=... bash scripts/backfill-enrich.sh` enriches every
post that has no spec yet, all at once. The hourly cron does the same one post at a time.

## Native Companions

| Platform | Dir | Bundle ID | Status |
|---|---|---|---|
| iOS | ios/ | com.heyitsmejosh.spark | 3.0 live. 3.1 waiting for review (submitted 2026-10-19, replaced 3.0.1). 3.2 built, not submitted (last recorded 2026-10-19) |
| macOS | macos/ | com.heyitsmejosh.spark | 3.0 live. 3.1 waiting for review (submitted 2026-10-19). 3.2 built, not submitted (last recorded 2026-10-19) |
| watchOS | watchos/ | com.heyitsmejosh.spark.watchos | Bundled with iOS; no login UI (view-only without iOS pre-auth) |

Build with `xcodegen generate` in each platform dir. Screenshots in `screenshots/`.

## Release
`asc workflow run ship-ios VERSION:x.y` and `ship-mac`. Both submit for review. The bump step only
edits the generated `.xcodeproj`, so copy the new version and build number into `project.yml`
afterwards or the next `xcodegen generate` reverts them. iOS screenshots: `cd ios && fastlane snapshot`
(it hangs after writing the files; the PNGs are done when they appear). If snapshot hangs mid-run, `ios/scripts/appstore-shots.sh <udid> <outdir> <Spark.app>` does the same job with simctl and AXe and takes about a minute per device. Use a fresh simulator per size (iPhone 14 Plus gives 1284x2778 for the 6.5-inch set, iPad Pro 12.9-inch 6th gen gives 2048x2732).

## The loop

The roadmap loop picks up from `docs/LOOP-HANDOFF.md`. Read it first: it holds the current state, the next steps in order and the restart prompt.

# Flint

Web, iOS and macOS share one version (from 3.0 on).

Was Sparkjar, then Hotaru, Hikko, Thinkpond and Melete. Flint since 2026-12-28, named for the stone that strikes a spark. Brand and design system: `brand/BRAND.md`. Open work lives in `roadmap.md`.

## What did not get renamed, on purpose
- Cloudflare Pages project is `sparkjar`. Deploy with `npm run deploy`.
- Home is `flint.jaybulb.com` (since 2026-12-28). `melete`, `thinkpond` and `hikko.jaybulb.com` forward their pages to it (`functions/_middleware.js`, 2026-12-28) but keep serving `/api`, which installed apps and the GitHub OAuth callback use. Never remove those domains.
- Bundle ids `com.heyitsmejosh.spark`, Xcode targets `Spark` / `SparkMac`, the `spark_*` localStorage keys, and the Pages project `sparkjar`.

## Money
Free, plus Pro on the web: $1.99 a month or $14.99 a year, 3 days free (2026-12-18, replaced the $1 unlock). Stripe lives behind api.jaybulb.com (`api/_lib/pro.js`). Accounts older than that day have Pro free. Nothing sold in the native apps yet.

## Licence
Apache 2.0 since 2026-12-30, not the MIT the other repos use. Every idea is Apache 2.0 too: `IDEA_LICENSE` in `api/posts.js`, and section 3 of `tos.html`.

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

- index.html (landing page in the Joshua Tree layout, `jf.css` and `jf.js`; the hero is the real app in an iframe, no device frame)
- theme.js (shared light/dark control for every page -- see Theme below)
- api/posts.js (GET/POST posts, seed data fallback)
- api/ai.js (?type=generate|enrich|build|idea-base|notes|rfs -- all the AI paths, server-side)
- api/_lib/spark.js (client for the jaybulb-api Worker, which keeps rows in D1 and files in KV)
- worker/worker.js (cron trigger only -- calls the API above, holds no logic)
- sw.js

The app is Flint; its App Store name will be Flint Ideas, which goes out with the next version. The live listing still says Thinkpond (checked 2026-12-24). No `apple-itunes-app` tag until then: Safari's banner prints the store name.

## Content engine

The feed generates and enriches itself server-side. There is no local daemon and no
API key -- `api/ai.js` runs Cloudflare Workers AI through the `AI`
binding. A swarm of models (`WRITERS`) each pitches an idea, a quick model judges, and `callGemma` (gpt-oss-120b)
is the backup everywhere. DeepSeek builds pages, flux draws pictures. Catalog models get deprecated: check
`npx wrangler ai models` if a writer keeps failing in the logs.

- `POST /api/ai?type=generate` writes one idea to D1 (through the jaybulb-api Worker) as author `gemma`.
- `POST /api/ai?type=enrich` with `{id}` fills its spec + build plan.
- `POST /api/ai?type=build` with `{id}` writes a one-page working app. For the cron it also saves the link on the post.
- The same call with `{id, from, change}` rewrites the app stored under key `from`. The page always comes from our own
  `BUILDS` store, never from the caller. Your own changes keep the first version's key as `root`, so people's data survives them;
  a change to someone else's app gets a new one, so their link never opens your data.
- `api/_lib/kit.js` gives a built page `keep`, `kept` and `savePDF`. The page around it (`built-app.js`, on `/app.html`
  and `/try`) does the storing (IndexedDB, one copy per version plus the latest per `root`, so Undo brings data back;
  after your own change `app.html` copies your data to the new version) and hands out only real PDFs. `PAGE_RULES` in `api/ai.js`
  tells the model about them. The kit is added on the way out, never stored, so older apps get the current one.
  The same place adds a no-network guard (CSP) to every page. Keep it: a built page can hold the person's photos.
- On iPhone and Mac the same three calls are answered by `ios/Views/BuildView.swift` (one file for both apps). Keys come from the server, never from the page. Keep its rules in step with `built-app.js`.
- `shells/` holds the iPhone/Mac and Android projects people download. They run the same page and answer the kit natively.
  `scripts/build-static.sh` bundles them into `dist/shells.json`; `native.js` puts in the page, name, id and icon and zips it
  in the browser. After editing `shells/apple/project.yml` run `xcodegen generate` there and commit the `.xcodeproj`.
  Android is pinned to Gradle 9.5.0: its plugin breaks from 9.6. Restart `wrangler pages dev` after editing `api/`: it kept serving the old code (2026-12-28).
- All three accept `Authorization: Bearer $SPARK_DAEMON_SECRET`; enrich and build also accept a
  signed-in user token.
- `POST /api/ai?type=rewrite` with `{id}` (daemon only) shortens a `gemma` idea over 35 words. The cron does one
  in each hour that writes no new idea. The old text stays in the `BUILDS` store under `was:<id>`.

Cloudflare Pages cannot hold a cron trigger, so the schedule lives in a sidecar Worker (`worker/`) that does nothing but call
those three endpoints. It runs every hour: one new idea at 09:00, 12:00, 15:00, 18:00
and 21:00 UTC, and in every other run a brief for one post that has none. Deploy it
with `npx wrangler deploy --config worker/wrangler.jsonc`, and set its secret with
`npx wrangler secret put SPARK_DAEMON_SECRET --config worker/wrangler.jsonc` -- the
value must match the one on the Pages project.

To fire it by hand, POST `/` on the worker with the same bearer.

Backlog: `SPARK_DAEMON_SECRET=... bash scripts/backfill-enrich.sh` enriches every
post that has no spec yet, all at once. The hourly cron does the same one post at a time.

## Native Companions

| Platform | Dir | Bundle ID | Status |
|---|---|---|---|
| iOS | ios/ | com.heyitsmejosh.spark | 3.2 live. 3.3 not sent yet (App Store Connect, 2026-12-23) |
| macOS | macos/ | com.heyitsmejosh.spark | 3.2 live (App Store Connect, 2026-12-23) |
| watchOS | watchos/ | com.heyitsmejosh.spark.watchos | Bundled with iOS; no login UI (view-only without iOS pre-auth) |

Build with `xcodegen generate` in each platform dir. Screenshots in `screenshots/`.

## Release
`asc workflow run ship-ios VERSION:x.y` and `ship-mac`. Both submit for review. The bump step only
edits the generated `.xcodeproj`, so copy the new version and build number into `project.yml`
afterwards or the next `xcodegen generate` reverts them. iOS screenshots: `cd ios && fastlane snapshot`
(it hangs after writing the files; the PNGs are done when they appear). If snapshot hangs mid-run, `ios/scripts/appstore-shots.sh <udid> <outdir> <Spark.app>` does the same job with simctl and AXe and takes about a minute per device. Use a fresh simulator per size (iPhone 14 Plus gives 1284x2778 for the 6.5-inch set, iPad Pro 12.9-inch 6th gen gives 2048x2732).

## The loop

The roadmap loop picks up from `docs/LOOP-HANDOFF.md`. Read it first: it holds the current state, the next steps in order and the restart prompt.

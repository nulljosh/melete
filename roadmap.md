# Flint roadmap

> Priority tier 1 (2026-10-17): live blocker, work first. Order: live blockers, ship pushes, active features, portfolio, exploratory. See ~/Documents/Code/LOOP-HANDOFF.md.

Only what is still open. History lives in git and `CHANGELOG.md`. The loop runs until 4.0.

## Waiting on Apple

## Ship next
- [ ] Delete the 42 junk posts. Backed up in `_attic/thinkpond-junk-posts-2026-10-19.json`, delete is `_attic/thinkpond-delete-junk.sql` (auto mode blocks it; Joshua runs it).
- [ ] Mac Brainstorm store shot: the macOS input-source badge from Create's text editor sticks to the window and lands in the capture. Shoot it from a cold launch that never opens Write.

## Sign-in and mail
- [ ] Sign in with Apple has never had a real round trip on a physical device. Needs a phone in hand.
- [ ] Confirm a password-reset email lands in a real inbox. `/api/health/mail` says the Resend key is alive, not that mail arrives.
- [ ] GitHub and Google sign-in on iOS, plus forgot-password on iOS. Code is done on the web. Blocked on the Google OAuth client.
- [ ] Sign in with Apple on the web. Code is done; the button stays hidden until `APPLE_SERVICES_ID` is set. Needs a Services ID (steps in `wrangler.toml`).

## Cleanup
- [ ] Two probe accounts from August: `probe1786367989`, `probe1786367990b`. Needs Joshua's yes before deleting.

## Toward 4.0
- [ ] iPhone: try an app you built on a real phone: photos from the camera, Save the PDF, Change it, Undo. Only the Mac side has been run (2026-12-30).
- [ ] QA every web screen again, light and dark, desktop and phone, when 4.0 is ready.
- [ ] Launch colour: the simulator shows a white launch frame before the laurel splash although `UILaunchScreen` names `LaunchBackground` and the asset compiles. Check on a phone before 3.2 ships.
- [ ] Store listing: check that the live icon and screenshots show the Flint icon and name. The name is settled: Flint in the app, Flint Ideas in the store from the next version (the live listing still says Thinkpond).


## Ingested 2026-10-26

## Ingested 2026-10-30

## Landing pass, 2026-10-30


## Ingested 2026-11-03

## Ingested 2026-11-13
- [ ] Turn on five simple ideas a day, each built into a small app. The code is in; deploy the site with `npm run deploy`, then the cron with `npx wrangler deploy --config worker/wrangler.jsonc`.

## Ingested 2026-11-18
- [ ] Melete + Macheon: recreate it from first principles and give it our own LLM (it runs gpt-oss-120b on Workers AI today, and the daily idea and brainstorms learn from the board's votes; a model of our own is still open). Macheon is not in this repo. The hourly cron is live (status 2026-12-23). The app is ready for our own model: once one is on Workers AI, put its name in `SPARK_AI_MODEL` in `wrangler.toml` (for a fine-tune, the base model there and the adapter in `SPARK_AI_LORA`) and deploy. Still open: making that model (its own project). `node scripts/training-data.mjs > ideas.jsonl` gathers the voted-up ideas to train it on. The name (Flint) and icon are chosen; the store still says Thinkpond until the next version goes out.

## Ingested 2026-11-29

## Ingested 2026-12-17
- [ ] (Note "Melete") Has hardly been touched. Is it on Product Hunt? Repo shows no PH post: the PH steps in `launch/checklist.md` (launch day, hunter, gallery retake, PH post) are all unticked. Live PH status not checked. Gallery shots are stale (old blue design, `02-feed.jpg` says Spark), so retake them first.

## Ingested 2026-12-19
- [ ] (Note "Melete") Refresh app and promote. Store check 2026-12-23: iOS 3.2 is live and 3.3 has not been sent yet; Mac 3.2 is live. The launch drafts in `launch/` now match the app (new ideas every day, Build it on the web) and link to flint.jaybulb.com (2026-12-28). Still open: sending iOS 3.3 and the promotion steps (Product Hunt post, gallery retake, see 2026-12-17), which are the owner's call.

## Flint, 2026-12-28
- [ ] Build it: test it signed in on the live site (flint.jaybulb.com), start to finish. Open app, Change it and the PDF were checked on a local copy with the real models (2026-12-28).
- [ ] Send the new iPhone and Mac versions to Apple (owner's yes first).
- [ ] Rewrite the ~108 older wordy AI ideas in the feed. The code is in: the cron shortens one in each hour that writes no new idea, about six days for all of them. Deploy the site with `npm run deploy`, then the cron with `npx wrangler deploy --config worker/wrangler.jsonc`, and tick this when the cron log stops saying any were wordy.
- [ ] Project Folder Pack: the built app says its download is ready, but the preview cannot download files. Fix the download.

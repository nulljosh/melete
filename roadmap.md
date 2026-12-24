# Melete roadmap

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
- [ ] Launch colour: the simulator shows a white launch frame before the laurel splash although `UILaunchScreen` names `LaunchBackground` and the asset compiles. Check on a phone before 3.2 ships.
- [ ] 3.2 store listing: rename the App Store name to Melete (free on iOS and Mac as of 2026-10-19), new icon build, new screenshots with the lamp and the Melete name. Apple now refuses "Melete" ("already being used", probed on the 3.2 draft 2026-11-01). Free: Cogitation, Afflatus, Excogitate, Lucubrate. Taken: Mneme Aoede Noesis Inkling Reverie Ponder Ruminate Cogitate Musing Mull Germinate Brood Daydream Ideation Rumination Ideate Incubate Hunch Inspiro Pensive Pensieve Notion. Update 2026-12-23: 3.2 is live on iOS and Mac and the listing says Melete Ideas. Still to check on the live listing: the icon and the screenshots.


## Ingested 2026-10-26

## Ingested 2026-10-30

## Landing pass, 2026-10-30


## Ingested 2026-11-03

## Ingested 2026-11-13
- [ ] Needs a stupid simple name (the store says Melete Ideas as of 2026-12-23; Joshua decides if that settles it).
- [ ] Generate new ideas every minute, day etc, using our LLMs. It could even start building them out. Ideas need to be stupid simple too.

## Ingested 2026-11-18
- [ ] Thinkpond/Melete + Macheon: recreate it from first principles and give it our own LLM (it runs gpt-oss-120b on Workers AI today, and the daily idea and brainstorms learn from the board's votes; a model of our own is still open). The store name is tracked above. Macheon is not in this repo. The hourly cron is in the code; deploy it with `npx wrangler deploy --config worker/wrangler.jsonc`.

## Ingested 2026-11-29

## Ingested 2026-12-17
- [ ] (Note "Melete") Has hardly been touched. Is it on Product Hunt? Repo shows no PH post: the PH steps in `launch/checklist.md` (launch day, hunter, gallery retake, PH post) are all unticked. Live PH status not checked. Gallery shots are stale (old blue design, `02-feed.jpg` says Spark), so retake them first.

## Ingested 2026-12-19
- [ ] (Note "Melete") Refresh app and promote. Store check 2026-12-23: iOS 3.2 is live and 3.3 has not been sent yet; Mac 3.2 is live. Still open: the promotion steps (Product Hunt post, gallery retake, see 2026-12-17), which are the owner's call.

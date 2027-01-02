# Flint loop handoff (2026-12-30, early morning)

## What the loop is

The loop works toward Flint 4.0 one small slice per tick. Each slice is built on the web first, then iOS and Mac, then checked by eye on a screenshot. A slice ends with tests green, a commit by exact path, a push, and CI checked.

Each tick, in order: `asc versions list --app 6785162492` (a rejection jumps the queue), `gh run list --limit 3` (a red run on main or v4 jumps the queue), `git status` (anything unexpected in the tree is somebody else's work until proven otherwise), then the next item below.

Rules that bite:

- Stage by exact path. Never `git add -A` here, and never stash or revert files you did not touch. `node_modules` and `macos/SparkMac.xcodeproj/xcuserdata/` stay untracked.
- Work on branch v4. Main is 3.4.0 and live. PR 195 (Flint 4.0) is a draft and is not released.
- Nothing is sent to Apple, Stripe or a store reply without Joshua's yes. Apple replies are drafts.
- Web deploys are `npm run deploy`. A push deploys nothing. The daily idea worker deploys with `npx wrangler deploy --config worker/wrangler.jsonc`.
- Use only flint.jaybulb.com in any link or text. Never the old names or hosts.
- Colours are native macOS greys and blue, values in `brand/tokens.css`. Joshua rejected green and gold, and navy and orange with coloured cards. Do not bring them back.
- Ideas stay radically simple. Every feature has to earn its place on a card that is only title, pitch and votes.
- Long commands (tests, xcodebuild, fastlane) run in the background, never a wait loop.

## Where things stand

- Live: 3.4.0 on flint.jaybulb.com, GitHub release v3.4.0. Code and every idea are Apache 2.0. Native macOS colours, demo in the hero, recut trailer.
- Branch v4, draft PR 195, not released. Web: New Idea and Brainstorm sit in a toolbar above the feed, replacing the floating buttons. iPhone and Mac built apps remember their data, save PDFs, and have Change it and Undo. Tested on Mac only, with a test page.
- Watch app: signing is fixed (new App Store profile). Archive and export succeed. Nothing is uploaded.
- Daily idea worker (cron) was redeployed 2026-12-30 04:02 local. It now calls flint.jaybulb.com. Not yet verified: the 05:00 local run should give a new idea with a linkedRepo in https://flint.jaybulb.com/api/posts, and the older wordy ideas should start getting shorter.
- PR 195 checks: changes, test and docs are green. The `apps` check is still queued. It sat queued on PR 194 too, and 194 merged without it seeing it pass.
- Not done: Build it has not been tested signed in on the live site. Joshua is not signed in to Flint in Safari. The new iPhone and Mac versions are not submitted to Apple. About 108 older wordy AI ideas in the feed are not rewritten. The built "Project Folder Pack" app says its download is ready, but the preview cannot download files.
- Issues: mirrored from roadmap.md on 2026-12-30 (4 opened).

## Next, in order

1. Check the 05:00 local daily run on https://flint.jaybulb.com/api/posts. Confirm the new idea has a linkedRepo, and that the old wordy ideas are being shortened. If it failed, fix the worker and redeploy.
2. Check PR 195's `apps` check. Make it pass, or say why it cannot run.
3. Try a built app on a real iPhone: photos from the camera, Save the PDF, Change it, Undo.
4. Test Build it signed in on flint.jaybulb.com, start to finish, and fix what breaks. If Joshua is still not signed in, say it is blocked on that and move on.
5. Fix the Project Folder Pack download so the preview can save the file.
6. Rewrite the ~108 older wordy AI ideas in the feed, a few per tick.
7. Full QA of every web screen at 4.0, light and dark, desktop and phone, and every Mac and iPhone screen.
8. Work `roadmap.md` top down.
9. Prepare the iPhone and Mac versions for submission. Do not send them without Joshua's yes.

## Restart prompt

```
/loop towards version 4. make it more native macos colors; no fucking green and gold bro that's horrible.
```

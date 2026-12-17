# Helpdesk Hero — daily change rules

Godot 4.5 web game: an MSP helpdesk sim, hosted on bunny.net. Every day an agent ships an improvement that builds on the game as it is. Sister project of Streetstorm (`sulli1986/dailygamechange`), same pipeline.

## Layout
- `scripts/main.gd` — entry point (Control): screens, career state, saves, summary panel
- `scripts/title.gd` — title screen: login/register/guest, career line, leaderboard
- `scripts/desk.gd` — a shift: queue, SLA timers, ticket view, answering, scoring, reputation
- `scripts/tickets.gd` — ticket generator; one `_make_<kind>()` per ticket type, listed in `KINDS`
- `scripts/touch_scroll.gd` — drag-to-scroll anywhere on touchscreens (ScrollContainer alone only scrolls from empty space); a drag cancels the press it started on, so tappable things in scroll areas must act on release (Buttons do)
- `scripts/career.gd` — career ladder (ranks, +5% pay per rank, end-of-shift promotion review); `career.rank` is persisted and the server keeps the highest
- `scripts/ui.gd` — colours, theme and small UI builders (static)
- `scripts/practice.gd` — Practise a ticket (Day 38): the picker (title screen, P); desk.gd `practice` deals one ticket at a time with no clock, pay, reputation or career, and can deal the same one again from the saved random state. A new ticket kind needs an entry in its `WHERE` and in `UI.GUIDE_TOPICS`. `/play.html#practise=<kind>` opens it directly (the Field guide links there)
- `scripts/kit.gd` — kit and training bought with career pay (Day 39): `career.kit` is a bitmask of `LIST` (append only, never reorder or raise a price); what's left to spend is `coins` minus the prices owned, so `coins` never drops. desk.gd applies the effects (`_perk`, `_course_mult`, `_free_hints`, `_apply_monitor`); on Today's shift only the second monitor and the courses' career pay apply, never anything that changes `base_cash`. A new ticket kind must go in exactly one course. `scripts/shop.gd` is the screen (K on the title, or the shift report)
- `scripts/backup.gd` — Backups tab (Day 40): FS01 backed up at 06:00 and 18:00. A file is a list of versions (`at` = minutes from midnight this morning, `kb`, -1 = deleted) and `version_at()` works out what each backup holds, so tickets only describe what happened to the file; `put_back()` restores, `check()` judges the folder as it ends up
- With the second monitor, tools share the width with the ticket (about 390 px each on a phone on its side), so long labels in a tool must wrap (`UI.wrap`)
- `scripts/shift_log.gd` — the shift review (Day 38), opened from the shift report: desk.gd `history`, every ticket closed and why
- `scripts/whats_new.gd` — in-game changelog panel (V)
- `scripts/demo.gd` — autopilot for the daily promo clip (`-- --demo`), portrait 720x1280
- `scripts/api.gd` — HTTP client for the edge script
- `api/edge-script.ts` — Bunny Edge Script (Deno) + Bunny Database
- `.github/workflows/deploy.yml` — export + upload on push to `main`; archives the build to `/days/day-N/`, rebuilds `/days/index.html`, renders + posts the clip
- `.github/workflows/backfill.yml` — manual: rebuild past days from git history, re-render/repost clips
- `tools/welcome.py` — the welcome page at `/` (what the game is, today's CHANGELOG bullets, how to play, Play button → `/play.html`) and `/privacy.html`; keep its How to play list accurate when controls or core mechanics change
- `tools/guide.py` — the Field guide at `/guide.html` (written by welcome.py): a section per ticket kind (anchor = the kind; the game links to `/guide.html#<kind>` from each result via `UI.open_guide`), plus basics, holds and a glossary. When a ticket type is added or changes how it's worked, add or update its section (and `UI.GUIDE_TOPICS`); keep it technically correct
- `tools/seo.py` — page title/description/share tags, VideoGame schema, crawlable summary, robots.txt + sitemap.xml (keep its copy accurate when the game changes); `tools/version_check.py` — per-build cache busting (cached pages reload when a newer day is out)
- `tools/test_tickets.gd` — ticket sanity test (structure, answer range, variety, no region-specific terms)
- `tools/test_practice.gd` — runs every kind through practice (wrong, same again, right, back from hold) and checks nothing is paid or counted, and that a shift's history fills
- `tools/test_kit.gd` — the shop's money, every kit effect on pay, reputation and calls (and none of it on today's board), and the second monitor's layouts
- `tools/make_clip.sh` — the daily ~27s Short: `clip_text.py` (hook, caption, narration), `clip_voice.py` (voiceover with Piper's public-domain LJ Speech voice, downloaded in CI; renders without a voice if that fails), `make_music.py` (original synthesized backing track), `clip_compose.py` (hook card on frame 0, word-by-word captions, ducked music, end card with the URL)
- `tools/clip_script.json` — today's voiceover lines (`day` must match today's Day N, else lines are made from the CHANGELOG)
- `NOTES.md` — the agent's working notes for multi-day work (goal, done, next, gotchas); not player-facing
- `tools/` — `bunny.sh` (storage helpers), `post_clip.sh`, `days_index.py`, `day_commits.py`, `inject_demo.py`, `inject_analytics.py`

## Daily change procedure
1. Decide today's change yourself; there is no roadmap or task list (David, Day 10). Read `VISION.md` (north star and design rules) and `CHANGELOG.md`, look at the game as it is now (code, and a headless/demo run if useful), and pick the one change players would notice and value most today: a new mechanic or tool step, a fix for something clunky or wrong, an improvement to an existing system, or a site page. Follow the design rules: grow the game as a sim and add a new ticket type at most one day in three.
2. Changes can be any size (David, Day 11): a new system, a rework, or back-end/engine work that lays the groundwork for something bigger over several days, as long as every day still ships something players get and the game still works. Keep the code readable. Anything that spans days goes in `NOTES.md` (goal, done so far, next steps, gotchas, anything David must set up); read it first and keep it current. It's working notes, not a roadmap or task list.
3. Everything stays code-built: Control nodes, StyleBoxFlat, procedural audio. No binary assets.
4. Renderer is GL Compatibility, single-threaded web export. Don't add anything needing threads or SharedArrayBuffer.
5. **Ticket content must be technically correct.** Players include real IT/MSP people. Keep it global and generic: no country- or city-specific businesses, ISPs or slang. Fictional, generic client businesses only (e.g. "Clearwater Dental"); never real company names as clients (vendors like Microsoft/Xero in headers are fine).
6. New persisted fields: add to `career` in main.gd (it's saved whole), and whitelist in `cleanSave()` in `api/edge-script.ts`. Never change existing columns destructively.
7. Validate: `godot --headless --import --quit`, then a short run `godot --headless --quit-after 600` and `godot --headless --quit-after 600 -- --demo`, then `godot --headless --export-release "Web" build/web/index.html`. None may print `SCRIPT ERROR` / `Parse Error`.
   Also run `godot --headless -s tools/test_tickets.gd`; it must print `0 failure(s)` (CI runs it too and blocks the deploy on failure), and `godot --headless -s tools/test_practice.gd` and `godot --headless -s tools/test_kit.gd` likewise. When you add a ticket type, it's covered automatically via `KINDS`.
7b. **Fact-check before committing.** Have an independent reviewer (a fresh subagent that didn't write the change) read the diff and check: every ticket's right answer genuinely follows from its evidence in every random variant; the wrong options are actually wrong; explanations are accurate for current Microsoft 365 / Windows / networking practice; numbers and game logic (SLA, pay, rep, save fields) add up; nothing country-specific. Fix what it finds. If you can't get it to a clean result, don't push: revert and report.
8. Add an entry at the top of `CHANGELOG.md` as `## Day N — YYYY-MM-DD` (Australia/Perth date) followed by 1–3 `- ` bullets written for players (what's new and how to try it, no code talk). This file is shown in-game by the "What's new" panel, and the heading becomes the build's version label.
9. The daily clip is about today's change only. In `scripts/demo.gd` set `first_kind` (and the seed if needed) so the shift opens on the new or changed ticket, and make the autopilot play the new feature at a watchable pace in the first ~15s; keep END_AT about 27s. Write `tools/clip_script.json` for today: `day` = N and 3-4 short spoken lines (under ~14 words each; the first is the hook and plays over frame 0; later lines can set `at` seconds to line up with the demo). Plain spoken words, no key names or symbols; never other games' or brands' names. The hook card, video title and caption come from your first CHANGELOG bullet, so lead with the hook (text before a colon is the on-screen line, under ~40 characters).
10. Commit to `main` with message `Day N: <change>` and push. CI deploys.

## Don't
- **Toolbox design (David):** every tool (Accounts, Remote Control, Network Map, Client Wiki...) is its own tab beside the Ticket tab in `desk.gd`, like the separate admin apps a real service desk uses, never a panel inside the ticket. The ticket tab holds the evidence and the close-out; the work happens in the tool's tab.
- **Originality:** other helpdesk simulators may inspire concepts, but never copy their names, feature or screen names, UI layout, artwork, wording, characters or ticket text, and never name or link them in anything players see. Use our own names from `VISION.md` (Toolbox, Accounts, Remote Control, Network Map, Imaging Bench, Mail Console, Backups, Messages, Client Wiki, Ask a Senior).
- Google AdSense (`ca-pub-1544955300869521`) loads only on content pages: the welcome page `/`, `/privacy.html` and `/guide.html` (`tools/welcome.py`, `tools/guide.py`) and `/days/index.html` (`tools/days_index.py`); `tools/seo.py` writes `ads.txt`. The game is `/play.html`: never put AdSense on the game screen (policy: no ads on screens without publisher content).
- Don't commit secrets. Bunny keys live in GitHub secrets/vars only.
- Don't break old saves: older day builds share the database and send no newer fields; the server ignores out-of-order saves via `seq`.
- Don't rewrite large files for style. Don't change controls without updating the title screen's "How to play" line.

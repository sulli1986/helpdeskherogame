#!/usr/bin/env python3
"""Write the site's welcome page (/index.html), privacy page (/privacy.html) and field guide (/guide.html, tools/guide.py).
Usage: welcome.py SITE_OUT_DIR

The game itself lives at /play.html; the welcome page is what loads first at the site root. It's a
real content page (what the game is, today's changes, how to play), so it's the page that carries
Google AdSense. Never put AdSense on /play.html (policy: no ads on screens without publisher content).
Env: GAME_URL (public https://... address), UMAMI_WEBSITE_ID / GA_MEASUREMENT_ID (analytics),
CONTACT_EMAIL (privacy page contact; optional).
Keep the copy accurate when the game changes; the "Today" card comes from CHANGELOG.md.
"""
import html
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from inject_analytics import tags as analytics_tags  # noqa: E402
from seo import ABOUT, DESC, TITLE, head_tags, site_url  # noqa: E402

ADSENSE = ('<script async src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js'
           '?client=ca-pub-1544955300869521" crossorigin="anonymous"></script>')

CSS = """
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;font:16px/1.6 system-ui,-apple-system,"Segoe UI",sans-serif;background:#0b1020;color:#e8ecf5}
main{max-width:820px;margin:0 auto;padding:36px 16px 64px}
a{color:#5cc8ff}
.hero{text-align:center;padding:28px 0 8px}
.hero h1{font-size:clamp(2.2rem,8vw,3.4rem);line-height:1.1;margin:0 0 10px;letter-spacing:-.02em}
.hero p{color:#b6bfd2;font-size:1.1rem;margin:0 auto 22px;max-width:560px}
.play{display:inline-block;background:#5cc8ff;color:#06101f;font-weight:700;font-size:1.25rem;text-decoration:none;
  padding:14px 40px;border-radius:12px}
.play:hover{background:#86d8ff}
.sub{display:block;margin-top:10px;color:#8d97ad;font-size:.9rem}
section{background:#141b2e;border:1px solid #233056;border-radius:12px;padding:18px 20px;margin:22px 0}
h2{margin:0 0 8px;font-size:1.25rem}
.day{color:#8d97ad;font-weight:400;font-size:.95rem}
ul{margin:8px 0 4px;padding-left:20px;color:#cfd6e4} li+li{margin-top:6px}
section p{margin:8px 0;color:#cfd6e4}
footer{margin-top:36px;color:#8d97ad;font-size:.9rem;text-align:center}
footer a{margin:0 6px}
"""


def page(title: str, desc: str, head_extra: str, body: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{html.escape(title)}</title>
{head_extra}
{ADSENSE}
{analytics_tags()}
<style>{CSS}</style></head><body><main>
{body}
<footer><a href="/play.html">Play</a>·<a href="/guide.html">Field guide</a>·<a href="/days/">Every day so far</a>·<a href="/privacy.html">Privacy</a></footer>
</main></body></html>
"""


def today_card() -> str:
    md = Path("CHANGELOG.md").read_text(encoding="utf-8")
    m = re.search(r"^## Day (\d+)\s*[—-]\s*(\S+)\n(.*?)(?=^## |\Z)", md, re.S | re.M)
    if not m:
        return ""
    bullets = "".join("<li>%s</li>" % html.escape(l[2:].strip()) for l in m.group(3).splitlines() if l.startswith("- "))
    return (f'<section><h2>New today <span class="day">Day {m.group(1)} · {html.escape(m.group(2))}</span></h2>'
            f'<ul>{bullets}</ul><p><a href="/days/">See every day\'s changes and play older versions</a></p></section>')


def welcome(site: str) -> str:
    about = "".join("<p>%s</p>" % html.escape(p) for p in ABOUT[1:])
    body = f"""<div class="hero">
<h1>Helpdesk Hero</h1>
<p>{html.escape(ABOUT[0])}</p>
<a class="play" href="/play.html">Play now</a>
<span class="sub">Free · no download · play as a guest or make an account to save your career</span>
</div>
{today_card()}
<section><h2>New to IT? Read the field guide</h2><p>Every ticket in the game is modelled on real service desk work. The <a href="/guide.html">field guide</a> explains each one: what's really going on (SPF, DKIM and DMARC, shared mailbox permissions, DNS forwarders, BitLocker keys, Autopilot and more), how you work it in the game, and the mistakes that cost you.</p></section>
<section><h2>How it works</h2>{about}</section>
<section><h2>How to play</h2><ul>
<li>Tickets arrive in the queue, from P1 (most urgent, shortest SLA) to P4. Work the urgent ones first.</li>
<li>Open a ticket, read the evidence, then pick your answer with the buttons or keys 1-4.</li>
<li>Some problems arrive as phone calls. Answer before it rings out (the Answer button, or P) and the call is logged straight into your queue. Miss it and you get a voicemail with almost nothing in it: the time it rang is already gone from the SLA, it costs a little reputation, and you have to ring the caller back on the Messages tab to hear what's wrong before you can close it (or use their command prompt).</li>
<li>When a client's internet goes down, the rest of the office rings about it too. Ask each caller on the Messages tab where they're working: anyone in the office is hit by the same outage, so link their ticket to the open one instead of working the fault twice. Linked tickets leave your queue and close (and pay) when you fix the outage, but pay nothing if it escalates or breaches. Someone working from home is on their own internet: talk them through restarting their home router.</li>
<li>Some tickets have several steps (diagnose, fix, verify), and network tickets give you a command prompt to type into. Name the fault only once a test has shown it (a guess counts against you, even a right one), and after the fix, prove it by running the test that failed before, then press Done.</li>
<li>Your tools open in their own tabs beside the ticket, like the separate admin apps a real service desk uses. Lockouts, access requests, shared mailbox access, new-starter licences, MFA attacks, BitLocker recovery keys, lost phones and leavers are done on the Accounts tab (press T or tap it): find the user, check their details (for someone locked out again, their Lockouts, which name the computer still sending their old password, so you can tell them what to fix before you unlock; for an MFA attack, their sign-in log, sessions, MFA methods and inbox rules; for BitLocker, their devices and the key whose ID matches the caller's screen; for a lost phone, the desk phone we rang them back on, their devices in Intune (wipe a company phone, retire their own) and their sign-in methods; for a leaver, their sign-in, sessions, mailbox and licence; for a team's shared mailbox, open the mailbox itself and give the caller Full Access to read it, plus Send As or Send on Behalf if they send from it), make the change, then go back to the Ticket tab and press Done. Driver problems and full disks are fixed on the Remote Control tab: connect to the user's PC, read Device Manager and Settings, and install the right driver from the vendor's page; or, when C: is full, open Storage and File Explorer, remove Windows' temporary files, free up space on synced OneDrive folders, and only clear their Downloads or Recycle Bin once they've said yes on the Messages tab. Reported emails are dealt with on the Mail Console tab: find the email in the message trace, read its headers, then delete a phish from every mailbox and block its sender or link, or release a legitimate email from quarantine. When someone's still waiting on an email, trace it there too: quarantined (release it), delivered to Junk Email or the Inbox's Other tab (tell them where), refused because the sender's domain fails its own DMARC check, or not in the trace at all (ask for the sender's bounce), then tell them on the Messages tab and close it as Done, or Hold when it's waiting on the sender. Printers are sorted out on the Network Map tab: check the print queues, switch ports and DHCP leases, ask the caller to read the printer's screen, then fix it yourself, or log it with the vendor and hold. When the internet is down, the fix step happens on the Network Map too: check the ISP's status page, the modem's lights, the firewall's links, rules and log, and the domain controller's DNS forwarders, DHCP and services, then fix the cause and test it from the user's PC. Laptops for new starters and replacements are set up on the Imaging Bench tab: check the client's laptop standard on the Client Wiki, pick the laptop that's fit to go out (Windows 11 Pro, enough RAM, not reserved for someone else, not one HR asked us to keep, passes its diagnostics), register it in Autopilot with the right group tag, assign it to its user, then wipe and reset it. Deleted, emptied or saved-over files come back from the Backups tab: check the caller can change files in that folder, compare the folder on the file server now with each backup (the size and modified time show which one still has the good version, because a backup copies a bad file too, and some backups fail), then put it back, replace the one there now, or restore a copy beside it, whichever the caller asked for. No backup has it, or it isn't their folder? Restore nothing and hold. The Messages tab (C) is where you talk to the caller when a ticket leaves something out: ask an access requester whether they need to edit the files or only view them (or, for a shared mailbox, whether they'll only read it or reply from it too), ask a locked-out laptop's owner to read you the key ID on their BitLocker screen, tell someone who keeps getting locked out which device to fix, ask what to do with the file that's there now before you restore over it, or ask who should get a leaver's mailbox and whether they want an automatic reply. Their reply arrives a moment later, and guessing instead of asking counts against you. The Client Wiki tab (W) is there on every ticket: each client's own page, with who owns each department's files (and their deputy), the client's procedures, laptop standard and servers. Access requests (shares and team mailboxes) only go ahead when the data's owner or deputy on the wiki approved them, and a leaver's account is only closed when the Managing Director or the HR Manager asked, once their last day is over: block sign-in, revoke their sessions, convert the mailbox to a shared mailbox, give Full Access to the person the requester names, then remove the licence (never delete the account). If something doesn't check out, change nothing and refuse or hold instead. A ticket held because it's waiting on someone (an access request without the owner's approval, a file restore the caller couldn't ask for, a leaver's account the wrong person asked us to close, a licence the client must approve buying, a laptop that has to be ordered, printer toner on order, a vendor's technician) comes back to your queue when the approval, delivery or visit happens, so you can finish it. Check what arrived before you trust it: a restore asked for by another department's owner or deputy still needs that data's own owner or deputy, the wrong toner goes back to the supplier, and after a technician's visit, print a test page from the print server.</li>
<li>Stuck? Press Ask a Senior under the answers (or H) for a hint. Each step has three, from where to look to exactly what to do, and each one you take costs a quarter of that step's pay (the first is free once you've bought the course for that kind of ticket).</li>
<li>Not sure of a ticket type? Practise it: tap Practise a ticket on the title screen (or press P) and pick one of the sixteen, or Surprise me. There's no clock, pay or reputation, the senior's hints are free, a ticket you rightly put on hold to wait for someone comes back straight away, and if you get it wrong you can try the very same ticket again. Practice doesn't count towards your career.</li>
<li>After each shift, tap Review your tickets on the shift report: every ticket you closed or ran out of time on, the ones that went wrong first, with why, and a button to practise that type.</li>
<li>Climb the career ladder, from Trainee through Service Desk Analyst I and II, Service Desk Engineer, Senior Engineer and Team Lead to Service Delivery Manager. Every shift ends with a promotion review: once you've worked enough tickets for the next rank, a good shift (at least five tickets, 75% or more right and no more than two SLA breaches) gets you promoted, and each rank adds about 5% to the pay for every ticket. Ranks never go down. Log in to keep yours.</li>
<li>Spend what you earn on kit and training, from the shift report or the title screen (K). A second monitor keeps the ticket on screen while you work in any tool: beside it on a wide screen, pinned above it on an upright phone. A wireless headset lets calls ring for 20 seconds before voicemail instead of 12. An account manager means wrong calls and SLA breaches cost a quarter less reputation. Four courses (Identity, Networks, Devices and Mail) each pay 15% more on their own tickets and make the senior's first hint on each step free. Buying something never lowers your career total or your leaderboard place, and it's yours for good if you're logged in. To keep today's board fair, only the second monitor helps on Today's shift; a course's extra pay still goes to your career, but doesn't count on the board.</li>
<li>Earn achievements along the way: close an urgent P1 ticket right, prove an internet fix from the caller's PC, finish a ticket that came back from hold, have a shift with no wrong calls or SLA breaches, close every kind of ticket at least once, and more. A banner shows each one as you earn it, your shift report lists the new ones, and the Achievements button on the title screen shows the full list with your progress. Only logged-in players keep them.</li>
<li>Play Today's shift (the button under Start shift, or D) for a shift everyone plays with the same tickets in the same order, new each day (Perth time). Your first go each day goes on today's board once you finish it (quit part-way and that go still used up your place), ranked on what you earned before the extra pay from your rank and courses, so a Trainee and a Team Lead compete on equal pay. Play it again for practice: only the first go counts. When the game's daily update arrives, today's shift gets new tickets and a fresh board. Guests can play it too, but only logged-in players go on the board.</li>
<li>Faster correct fixes pay more. Wrong calls and SLA breaches cost reputation; lose it all and the client walks.</li>
<li>Want to know why a call is right? Tap Field guide under any ticket's result (or on the title screen) for the <a href="/guide.html">field guide</a>: the real IT behind each ticket type, how to work it in the game, and the mistakes that cost you.</li>
<li>Press V in the game for what's new, M to mute.</li>
</ul></section>"""
    head = "\n".join(['<meta name="description" content="%s">' % html.escape(DESC),
                      '<meta name="theme-color" content="#0b1020">'] + head_tags(site, "/"))
    return page(TITLE, DESC, head, body)


def privacy(site: str) -> str:
    email = os.environ.get("CONTACT_EMAIL", "").strip()
    contact = (f'email <a href="mailto:{html.escape(email)}">{html.escape(email)}</a>' if email
               else 'message us on our <a href="https://youtube.com/@dailyaigamechange">YouTube channel</a>')
    canon = f'<link rel="canonical" href="{site}/privacy.html">' if site else ""
    body = f"""<h1>Privacy policy</h1>
<p>Helpdesk Hero is a free browser game that an AI improves with one change every day. This page explains what information the site handles and why.</p>
<section><h2>What we collect</h2><ul>
<li><strong>If you play as a guest:</strong> no account and nothing saved on our servers.</li>
<li><strong>If you create an account:</strong> the username you choose and your password. Passwords are never stored as typed; we keep only a salted, one-way hash. We don't ask for your name, email address or date of birth, so please don't use your real name as your username.</li>
<li><strong>Game progress:</strong> your career cash, shifts played, tickets solved, best shift, rank, achievements, the kit you've bought and playtime, so you can carry on where you left off and appear on the leaderboard. Your username and cash total are shown publicly on the leaderboard. If you finish Today's shift while logged in, your username, that shift's pay and how many tickets you got right are shown on that day's board.</li>
<li><strong>In your browser:</strong> a sign-in token, a backup copy of your latest save and your sound setting are kept in your browser's storage. Clearing your browser data removes them.</li>
</ul></section>
<section><h2>Analytics</h2><p>We count visits and a few game events (for example, starting a shift) with Google Analytics and Umami, and see totals only.</p></section>
<section><h2>Advertising</h2><p>We show ads served by Google AdSense on content pages such as this one (never inside the game) to help cover hosting costs.</p><ul>
<li>Third-party vendors, including Google, use cookies to serve ads based on your prior visits to this site or other websites.</li>
<li>Google's use of advertising cookies enables it and its partners to serve ads to you based on your visits to this and/or other sites on the internet.</li>
<li>You can opt out of personalised advertising in <a href="https://adssettings.google.com" target="_blank" rel="noopener">Google Ads Settings</a>, or opt out of some third-party vendors' cookies at <a href="https://www.aboutads.info/choices" target="_blank" rel="noopener">aboutads.info</a>.</li>
<li>More detail: <a href="https://policies.google.com/technologies/partner-sites" target="_blank" rel="noopener">how Google uses information from sites that use its services</a>.</li>
</ul></section>
<section><h2>Hosting</h2><p>The game and its save server run on <a href="https://bunny.net/privacy" target="_blank" rel="noopener">bunny.net</a>. Like any web host, bunny.net briefly processes your IP address and standard request details to deliver pages and protect against abuse.</p></section>
<section><h2>Your choices</h2><ul>
<li>Play as a guest to keep everything in your browser and nothing on our servers.</li>
<li>Ask us to delete your account and saved progress at any time: {contact}.</li>
<li>Block or clear cookies and local storage in your browser settings.</li>
</ul></section>"""
    return page("Privacy policy · Helpdesk Hero", "How Helpdesk Hero handles your data.",
                '<meta name="description" content="How Helpdesk Hero handles your data: accounts, saves, analytics and advertising.">\n' + canon,
                body)


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    site = site_url(os.environ.get("GAME_URL", ""))
    (out / "index.html").write_text(welcome(site), encoding="utf-8")
    (out / "privacy.html").write_text(privacy(site), encoding="utf-8")
    from guide import guide  # the Field guide (tools/guide.py), on the same content-page shell
    (out / "guide.html").write_text(guide(site), encoding="utf-8")
    print("welcome: wrote %s/index.html + privacy.html + guide.html, site=%s" % (out, site or "(none)"))

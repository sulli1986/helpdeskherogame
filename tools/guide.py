#!/usr/bin/env python3
"""The Field guide (/guide.html): the real IT behind every ticket in Helpdesk Hero.
Usage: guide.py SITE_OUT_DIR   (welcome.py also writes it, so the deploy needs no extra step)

A real content page for players (and for AdSense: it's a content page, like the welcome page).
Each ticket type has its own section, anchored by its kind from scripts/tickets.gd KINDS (plus
"metoo" for outage callers, and "basics" / "holds" / "glossary"), so the game can link straight to it
(desk.gd's Field guide button opens /guide.html#<kind>). When a ticket type is added or changes how
it's worked, update its section here. Keep it technically correct: real IT people read it.
"""
import html
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

TITLE = "Field guide: the real IT behind every ticket · Helpdesk Hero"
DESC = ("How each Helpdesk Hero ticket works in the game and on a real service desk: phishing headers, "
        "SPF, DKIM and DMARC, lockouts, shared mailboxes, outages, BitLocker, Autopilot and more.")

INTRO = [
    "Helpdesk Hero is a simulator: every ticket is modelled on work a real managed service provider (MSP) "
    "service desk does every day, in Microsoft 365, Windows and small-office networks. This guide explains "
    "each ticket type twice: how you work it in the game, and what's really going on, so the habits you "
    "practise in the game are the ones a real service desk expects.",
    "The game simplifies things (tools are mock-ups, a shift is ten minutes, and every client is fictional), "
    "but the reasoning is real. If you're new to IT, read a section before you play that ticket. If you work "
    "in IT already, it explains why the game marks the calls it does.",
]

# Each section: id (the anchor the game links to), title, the ticket's line in the queue, what's really
# going on (paragraphs), how to work it in the game (bullets), and the mistakes that cost you (bullets).
SECTIONS = [
    {
        "id": "basics", "title": "The basics: queue, SLAs and checking before you act",
        "real": [
            "A service desk works a queue of tickets, each with a priority. P1 is urgent (a director locked out "
            "before a meeting, an office with no internet) and P4 can wait. Each priority comes with an SLA, a "
            "service level agreement: how long the MSP has promised the client it will take. Breach it and the "
            "client escalates to their account manager.",
            "The other habit that matters everywhere is checking before you act. Real attackers phone service desks "
            "pretending to be staff, approvals come from the wrong people, and half the evidence in a ticket is "
            "what the caller thinks is wrong rather than what is. A good technician verifies who they're talking "
            "to, reads the evidence, and changes as little as possible.",
        ],
        "game": [
            "Tickets arrive in the queue with an SLA timer. Work the most urgent first; a fast correct fix pays up to 50% more.",
            "Most tickets are worked in a tool on its own tab beside the ticket (Accounts, Remote Control, Mail Console, "
            "Network Map, Imaging Bench, Backups), then closed on the Ticket tab with Done, Hold or Refuse.",
            "The Messages tab is where you ask the caller for details the ticket leaves out, and the Client Wiki tab holds "
            "each client's own notes: who owns which files, procedures, servers and the laptop standard.",
            "Ask a Senior gives up to three hints per step, from where to look to exactly what to do. Each costs a quarter of that step's pay, or the first is free if you've bought the course for that kind of ticket (not on Today's shift).",
            "New to a ticket type? Practise it from the title screen, or from the link at the end of its section here: no clock, no pay, free hints, and "
            "if you get it wrong you can try the same ticket again. After a shift, Review your tickets on the shift report shows why each one was right or wrong.",
        ],
        "avoid": [
            "Guessing instead of asking. If the answer depends on something only the caller knows, ask on Messages first: a right guess still counts against you.",
            "Changing things you didn't need to. Every extra change is something that can break, and the game counts it.",
        ],
    },
    {
        "id": "holds", "title": "Holds: when the right answer is to wait",
        "real": [
            "Plenty of tickets can't be finished by the service desk alone. Access needs the data owner's approval, "
            "a licence costs money the client has to approve, a laptop has to be ordered, toner is on its way, or "
            "the internet provider is fixing a fault. Putting the ticket on hold (often called \"waiting on client\" "
            "or \"waiting on third party\" in a PSA, the ticketing system MSPs use) pauses it honestly instead of "
            "doing something unapproved to close it.",
        ],
        "game": [
            "Press Hold when the ticket is waiting on someone. A right hold counts as a correct ticket.",
            "When the approval, delivery, visit or fix happens, the ticket comes back to your queue (listed under the queue as On hold until then). "
            "Check what arrived before you trust it: the wrong toner, a technician who left the printer unplugged, or an ISP fix that didn't reach this office all happen.",
            "A wrong hold (holding something you could have fixed) escalates like any other wrong call.",
        ],
        "avoid": [],
    },
    {
        "id": "phish", "title": "Suspicious emails: is it phishing?",
        "ticket": "Is this email legit? / Can you release this email?",
        "real": [
            "Email has three authentication checks, and knowing what each proves is most of the job. SPF checks that "
            "the server that sent the message is one the sending domain lists in its DNS. DKIM checks a cryptographic "
            "signature added by the sending domain. DMARC ties them to the address people actually see: it passes "
            "only when SPF or DKIM passes for a domain that matches the visible From address, and the domain owner "
            "publishes a policy (none, quarantine or reject) telling receivers what to do when it fails.",
            "Passing all three proves which domain's mail system sent the message. It does not prove the message is "
            "safe. An attacker who registers a lookalike domain (rnicrosoft-secure.com, with r and n posing as m) "
            "can pass SPF for it. A supplier whose mailbox has been hacked sends phishing that passes everything, "
            "because it really is their mailbox. And free email accounts pass for gmail.com whoever opens them.",
            "So read the whole picture: the real address behind the display name, the domain letter by letter, where "
            "the links really go, what the attachment really is (a .pdf.html file is a web page), and what the email "
            "asks for. Urgent gift cards, a sign-in page on a free web host, or a change of bank details are the "
            "classic signs. A change of bank details is never settled from the headers: the finance team phones the "
            "supplier on a number they already have, never one in the email.",
            "Filters get it wrong both ways. A genuine invoice sent through an invoicing service can be quarantined "
            "as phishing. When the evidence says it's legitimate, release that one message and report the false "
            "positive, rather than allowing the whole sender.",
        ],
        "game": [
            "Open the Mail Console and find the email the caller means in today's message trace: match the subject and the time.",
            "Read its headers: From address, Reply-To, authentication results, links and attachments, plus any note about the sender.",
            "For a phish, delete it from every mailbox that got it, then block the right thing: the lookalike domain the attacker owns, "
            "the single free-mail address, or the link, when a real supplier's mailbox was hacked.",
            "For a legitimate email, block nothing (release it if it's in quarantine). For a bank-details change, change nothing and hold.",
        ],
        "avoid": [
            "Blocking all of gmail.com, or a real supplier's whole domain: that blocks every genuine email from them too.",
            "Trusting \"SPF=pass\" on its own. Ask which domain passed, and whether it's the one it claims to be.",
        ],
    },
    {
        "id": "missing", "title": "Missing emails: tracing where it went",
        "ticket": "Still waiting on an email from <supplier>",
        "real": [
            "When someone says an email never arrived, an Exchange Online message trace shows what happened to "
            "every message that reached the organisation: delivered, quarantined, or refused. Delivered doesn't "
            "always mean in front of them. A message with a spam verdict can be delivered to the Junk Email folder, "
            "and Outlook's Focused Inbox puts mail from senders the user rarely hears from under the Other tab.",
            "A refusal is often not the receiver's fault. If the sending domain publishes a DMARC policy of reject and "
            "the message fails DMARC (sent from a server its SPF record doesn't list, with no DKIM signature for its "
            "own domain), Exchange Online refuses it with 550 5.7.509, as the sender's own policy asks. DKIM can pass "
            "for an email service's domain and still fail DMARC, because that domain doesn't match the sender's "
            "address: DMARC needs alignment. Only the sender's IT can fix that, by adding the service to SPF or "
            "having it sign with DKIM for their own domain.",
            "If the message isn't in the trace at all, it never reached the organisation. The sender's bounce message "
            "(a non-delivery report) usually shows why, and a mistyped domain is the common one.",
        ],
        "game": [
            "Search the trace in the Mail Console and read the status of the message (or notice it isn't there).",
            "Quarantined: release it. Junk Email or the Other tab: tell the caller where it is. Refused for DMARC, or never arrived: tell them why and hold until the sender fixes it and resends.",
            "Tell the caller what you found on the Messages tab. Telling them the wrong thing counts against you.",
            "When the resend comes back, open the newest copy in the trace, not the earlier refused one.",
        ],
        "avoid": [
            "Adding an allow entry or a block for the sender. Neither fixes a message that was refused by the sender's own policy, or one sent to the wrong address.",
        ],
    },
    {
        "id": "lockout", "title": "Account lockouts and password resets",
        "ticket": "Locked out of my account / Locked out AGAIN",
        "real": [
            "A password reset over the phone is one of the most abused requests a service desk gets: an attacker "
            "who can talk the desk into resetting a director's password owns their mailbox. So the caller is "
            "verified first, usually by calling them back on a number already on file. Ringing a number the caller "
            "gives you proves only that they answer their own phone.",
            "Once verified, unlock the account, set a temporary password and require a change at next sign-in, so "
            "only the user ever knows the real one. Many organisations reduce these calls with self-service "
            "password reset, but the verification rule for the calls that do come in stays the same.",
            "The other classic is the user who keeps getting locked out after changing their password. They know "
            "the new one: something else is still trying the old one, and a few bad attempts lock the account "
            "again minutes after every unlock. Each lockout logs event 4740 on a domain controller, and its Caller "
            "Computer Name says where the bad passwords came from: a remote desktop session left open from before "
            "the change, a phone joining Wi-Fi that signs in with the user's own password (the Wi-Fi's RADIUS "
            "server, NPS, shows up as the caller, and its event 6273 gives the device's Wi-Fi address), or an old password saved "
            "in Credential Manager or a mapped drive on their PC. Fix that, then unlock. Resetting the password "
            "again changes nothing for the device that's still using the old one.",
        ],
        "game": [
            "In Accounts, open the caller's account (watch for a colleague with the same first name) and compare the mobile on file with the number we called back.",
            "Verified: Unlock, Reset password and tick Require change at next sign-in, then Done.",
            "Locked out again after changing their password? Read their Lockouts in Accounts: the caller computer is RDS01 (their old session), NPS01 (their phone on the Wi-Fi) or their own PC (an old saved password). Tell them what to fix on the Messages tab, Unlock, and leave the password alone.",
            "Not verified: change nothing and Refuse. Call back on the number on file and flag it to security. Don't talk an unverified caller through the account's devices either.",
        ],
        "avoid": [
            "Being rushed. \"I've got a meeting in ten minutes\" is exactly what a social engineer says too.",
            "Resetting the password of someone who's locked out again: they know it, and the old one is still coming from somewhere.",
            "Telling them to fix the wrong device. Only the caller computer in the lockout events says which one it is.",
        ],
    },
    {
        "id": "share", "title": "Access to a shared folder",
        "ticket": "Need access to the Finance share",
        "real": [
            "Access to company files belongs to the data's owner, usually the head of that department, and their "
            "named deputy. A line manager, a team leader or another department's owner can't approve it, however "
            "senior. MSPs keep the list of owners in the client's documentation so the desk can check every request.",
            "Access is given through groups (a Read group and a Modify group for each share) rather than to "
            "individuals, and at the least privilege the job needs: someone who only reads reports gets Read. A new "
            "group membership applies when the user signs out and back in, because Windows reads groups at sign-in.",
        ],
        "game": [
            "Check the Client Wiki for who owns that department's data and their deputy, and compare it with who approved the request.",
            "Approved by the owner or deputy: ask the caller on Messages whether they need to edit the files or only view them, then add them to the one matching group in Accounts.",
            "Approved by anyone else (or no one): change nothing and hold. The owner's approval comes back later and the ticket returns.",
        ],
        "avoid": [
            "Giving Modify \"to be safe\", or adding both groups.",
        ],
    },
    {
        "id": "mailbox", "title": "Access to a team's shared mailbox",
        "ticket": "Access to the accounts@ mailbox",
        "real": [
            "Shared mailboxes (accounts@, hr@, projects@) belong to a team, and the same data owners who approve "
            "file access approve who reads them. Nobody uses a shared mailbox's password: its sign-in stays "
            "blocked and people open it with their own account, using permissions on the mailbox.",
            "Exchange has three permissions, and they do different things. Full Access opens the mailbox and its "
            "mail but can't send. Send As sends mail that appears to come from the mailbox alone. Send on Behalf "
            "sends mail that shows who sent it (\"Sam on behalf of Accounts\"). Give Send As or Send on Behalf only "
            "to people who reply from the mailbox, and only the one that fits: when someone has both, Exchange uses "
            "Send As. Outlook on the desktop adds a mailbox someone has Full Access to by itself (it can take up "
            "to an hour); in Outlook on the web they add it by hand.",
        ],
        "game": [
            "Check the Client Wiki's owners table: the team mailboxes are listed beside each department's owner and deputy.",
            "Ask the caller on Messages what they'll do in the mailbox: only read it, or reply from it too, and how replies should look.",
            "Open the shared mailbox itself in Accounts and give Full Access, plus Send As or Send on Behalf if they send from it. Then Done.",
        ],
        "avoid": [
            "Resetting the shared mailbox's password or allowing it to sign in: that turns a team mailbox into an account anyone with the password can use.",
        ],
    },
    {
        "id": "printer", "title": "Printers that won't print",
        "ticket": "Printer not printing",
        "real": [
            "Office printers are usually shared from a print server, so a print job goes from the PC to the "
            "server's queue, across the network to the printer's IP address, and then through the printer itself. "
            "Work from the queue outwards: is the queue paused, or stuck behind one job that errored? Does the "
            "printer answer a ping? Is its switch port up? Has its address changed?",
            "Printers should keep the same address, because the print server's port points at it. That's what a "
            "DHCP reservation is for. Without one, a change such as moving DHCP to a new firewall, or a new main "
            "board with a new MAC address, can give the printer a new address and every job goes to the old one.",
            "Some faults aren't the network at all: out of toner, or a hardware fault like a failed fuser that needs "
            "the vendor's technician under the print contract.",
        ],
        "game": [
            "On the Network Map, open the print server and the printer's queue, ping the printer and open its web page.",
            "Check the switch port and the firewall's DHCP leases, and ask the caller to read the printer's own screen.",
            "Fix what you find (cancel the stuck job, resume the queue, update the port and add a reservation, get the cable plugged back in, fit the spare toner). If it needs the vendor, or toner with none spare, log it or order it and hold.",
            "After a hold, check what arrived: read the toner box, and after a technician's visit print a test page from the print server.",
        ],
        "avoid": [
            "Restarting the spooler and clearing the spool folder: that throws away everyone's waiting jobs, and a restart doesn't unpause a queue anyway.",
        ],
    },
    {
        "id": "network", "title": "Internet outages: test, fix, prove it",
        "ticket": "The internet is down!",
        "real": [
            "\"The internet is down\" can mean several different faults, and a few commands tell them apart. ipconfig "
            "shows whether the PC got an address: a 169.254 address means it never got a DHCP lease. Pinging an "
            "outside address such as 1.1.1.1 tests the route out; nslookup tests names. If 1.1.1.1 answers but "
            "names fail, it's DNS. If nothing outside answers, look at the firewall and the internet link.",
            "In a Windows domain, PCs use the domain controller for DNS, and the domain controller forwards outside "
            "lookups to its forwarders. Pointing PCs straight at a public resolver like 8.8.8.8 might load web pages "
            "but breaks Active Directory, so the fix belongs on the server: a forwarder that no longer answers, or a "
            "firewall rule that stops the server's DNS getting out. DHCP has its own failures: the DHCP Server "
            "service stopped, or a Windows DHCP server that was never authorised in Active Directory and so hands "
            "out no leases.",
            "When the fault is the internet provider's (the modem has power and line, but the firewall's link gets no "
            "address and the provider's status page shows an outage), log a fault with them to get a reference, "
            "fail over to a 4G/5G backup if the site has one, and hold. Then check the fix really reached this "
            "office before failing back.",
            "Finally, prove it. Run the test that failed before (nslookup again, ping 1.1.1.1 again; after a "
            "DHCP fix, ipconfig /renew first) from the user's PC. A test that already worked while it was broken proves nothing.",
        ],
        "game": [
            "Diagnose: type ipconfig, ping, nslookup and tracert into the caller's command prompt (or tap the command chips), and name the fault only once a test has shown it.",
            "Fix: on the Network Map, check the provider's status page, the modem's lights, the firewall's links, rules and log, and the domain controller's DNS forwarders, DHCP and services.",
            "Verify: back on the caller's PC, run the test that failed before (after a DHCP fix, run ipconfig /renew first so the PC picks up a lease), then press Done.",
        ],
        "avoid": [
            "Naming the fault before any test showed it. In the game it counts as a guess even when you're right.",
            "Factory-resetting the router or changing PCs' DNS to 8.8.8.8.",
        ],
    },
    {
        "id": "metoo", "title": "One outage, many callers",
        "ticket": "Is the internet down? / No internet for me either",
        "real": [
            "When an office loses its internet, everyone in it rings. Service desks link those calls to the one "
            "open incident (sometimes called a parent or major incident) instead of troubleshooting the same fault "
            "five times, and close them together once it's fixed.",
            "The one to watch is the caller who isn't affected by that fault at all. Someone working from home is "
            "on their own internet connection, so the office outage can't explain it: they need their own fix, "
            "starting with restarting their home router.",
        ],
        "game": [
            "Ask each caller on Messages where they're working.",
            "In the office: link their ticket to the open outage. It leaves your queue and pays when the outage is fixed (nothing if it escalates or breaches).",
            "At home: talk them through restarting their home router.",
        ],
        "avoid": [],
    },
    {
        "id": "licence", "title": "Licensing a new starter",
        "ticket": "New starter Monday",
        "real": [
            "Microsoft 365's business plans stack up. Business Basic has email, Teams and the web and mobile Office "
            "apps. Business Standard adds the desktop apps. Business Premium adds security and device management, "
            "including Intune and Defender for Business. MSPs give each person the cheapest plan that covers what "
            "they need, because the client pays for every licence every month.",
            "No spare licence doesn't always mean buying one. A leaver's licence can be freed once their mailbox "
            "has been converted to a shared mailbox (which needs no licence under 50 GB, with no hold or archive) "
            "and their OneDrive files have been handed over. Buying more is the client's decision, so it waits for "
            "their approval.",
        ],
        "game": [
            "Read what the starter needs and pick the cheapest plan that covers it.",
            "Check the Licences panel in Accounts: assign a spare one, free a leaver's, or hold for the manager to approve buying one.",
        ],
        "avoid": [
            "A cheaper plan that doesn't cover the need, or taking a licence from someone who still works there.",
        ],
    },
    {
        "id": "leaver", "title": "Offboarding a leaver",
        "ticket": "Leaver: please close <name>'s account / URGENT: cut <name>'s access now",
        "real": [
            "Closing a staff member's account is done in a set order. Block sign-in, then revoke their sessions: "
            "blocking alone leaves apps that are already signed in working until their tokens expire. Convert the "
            "mailbox to a shared mailbox while it still has its licence, give whoever takes over their mail Full "
            "Access, set an automatic reply if asked, and only then remove the licence. Remove the licence first "
            "and the unlicensed mailbox is deleted after a 30-day grace period.",
            "Don't delete the account: the shared mailbox lives on it. And check who's asking. Offboarding is "
            "normally requested by HR or a director, once the person's last day is over (or straight away if "
            "they're being let go), because closing the wrong account, or closing it early, is very disruptive.",
        ],
        "game": [
            "Check the Client Wiki: only the Managing Director or the HR Manager can ask.",
            "Ask the requester on Messages who gets the leaver's mail and whether they want an automatic reply.",
            "In Accounts: block sign-in, sign them out everywhere, convert the mailbox, give Full Access, then remove the licence.",
            "Asked by anyone else: hold until HR confirms. Last day still to come: hold.",
        ],
        "avoid": [
            "Removing the licence before converting the mailbox, or deleting the account.",
        ],
    },
    {
        "id": "mfa", "title": "MFA fatigue attacks",
        "ticket": "Authenticator prompts I didn't start",
        "real": [
            "An MFA fatigue attack starts with a stolen password. The attacker signs in again and again, and the "
            "user's phone gets push after push until they approve one to make it stop. Number matching (now standard "
            "in Microsoft Authenticator) makes this much harder, and phishing-resistant methods such as passkeys "
            "stop it.",
            "The sign-in log tells you what happened. If every push was denied, the attacker still knows the "
            "password: reset it. If one was approved, they got in, so reset the password and revoke every session, "
            "and remove anything they left behind: their own authenticator registered on the account, or a hidden "
            "inbox rule that moves replies out of sight. Then check what was sent from the mailbox.",
        ],
        "game": [
            "In Accounts, open the user's sign-in log, sessions, MFA methods and inbox rules.",
            "Approved push: revoke sessions and remove what the attacker added. Always reset the password with a change at next sign-in.",
            "Blocking sign-in while you work is fine, but unblock it before you close the ticket.",
        ],
        "avoid": [
            "Removing the user's own phone or rules, turning MFA off, or trusting the attacker's IP address.",
        ],
    },
    {
        "id": "bitlocker", "title": "BitLocker recovery keys",
        "ticket": "Laptop asking for a BitLocker recovery key",
        "real": [
            "BitLocker encrypts the drive and normally unlocks it silently with the laptop's TPM. A firmware change, "
            "a new dock or a changed BIOS setting can make the TPM refuse, and the laptop asks for its 48-digit "
            "recovery key. Organisations back those keys up to Entra ID or Active Directory, where the desk can "
            "look them up.",
            "A recovery key unlocks the whole drive for whoever is holding the laptop, so the caller is verified "
            "first, on the number on file. Then match the key ID shown on the recovery screen: a user can have keys "
            "for an old laptop, for a data drive, and older keys for the same drive. Only the one with that ID "
            "works. After a key has been read out, it should be rotated (Intune can do this automatically).",
        ],
        "game": [
            "Compare the callback number with the mobile on file in Accounts.",
            "Ask the caller on Messages to read the key ID on their screen, then open their devices and find the key with that ID.",
            "No match, or an unverified caller: read out nothing and Hold (if the caller wasn't verified, call back on the number on file and flag it to security).",
        ],
        "avoid": [
            "Reading out a key that doesn't match: every key read out counts, and a wrong one exposes it for nothing.",
        ],
    },
    {
        "id": "phone", "title": "Lost or stolen phones",
        "ticket": "Lost my phone",
        "real": [
            "A work phone carries the user's email, Teams, files and usually their Authenticator app. When it goes "
            "missing, the desk removes the company's data from it with Intune, signs the account out everywhere, "
            "and takes the lost phone off the account's sign-in methods.",
            "Which Intune action depends on who owns the phone. A company phone (Corporate) gets a Wipe, a factory "
            "reset. On the user's own phone (Personal) the company only manages its own apps and data, so it gets a "
            "Retire, which removes the managed apps, mail and settings and leaves their photos alone; they can erase "
            "the whole phone themselves through their phone maker's find-my-phone service. Both commands wait until "
            "the phone next comes online, so revoking the user's sessions matters too: the phone's apps can't get "
            "new tokens, and the access they already hold runs out within about an hour (straight away in apps "
            "that support continuous access evaluation, such as Outlook and Teams). Intune doesn't offer Wipe for a "
            "personal Android work profile or an iPhone set up with User Enrollment: Retire is the only option there.",
            "\"I've lost my phone, can you reset my MFA?\" is also one of the oldest ways attackers talk a helpdesk "
            "into handing over an account. The usual check, a callback on the mobile on file, reaches the missing "
            "phone, so the desk calls back on another number it already holds, such as their desk phone. To get "
            "the user going on a new phone, a Temporary Access Pass (a time-limited pass, here one use and valid "
            "for an hour) lets them sign in once and set up Authenticator. It's a live way into the account, so it "
            "is only issued once they're holding the new phone. The user should also ask their carrier to block the SIM.",
        ],
        "game": [
            "Compare the extension we rang with the caller's desk phone in Accounts. Different? Change nothing and Hold.",
            "Ask on Messages which phone it was, and whether they have the replacement with them.",
            "In Accounts, under Devices (Intune), Wipe the lost phone if it's Corporate or Retire it if it's Personal. Then revoke all sessions.",
            "Remove the Authenticator on the lost phone (keep Windows Hello: that's their laptop). If their Authenticator is on another phone they still have, leave it.",
            "If their Authenticator was on the lost phone and they have the new one in hand, the client's procedure is to issue a Temporary Access Pass. Then press Done.",
        ],
        "avoid": [
            "Wiping their own phone, their laptop or the phone they still have, or only retiring a lost company phone.",
            "Issuing a pass a day before the new phone arrives, or blocking sign-in: they still need to work.",
        ],
    },
    {
        "id": "driver", "title": "Driver problems",
        "ticket": "New scanner isn't working",
        "real": [
            "When Windows has no driver for a device, Device Manager shows it with Code 28. The device's hardware ID "
            "(its vendor and product IDs, VID and PID) identifies exactly which model it is, which matters when a "
            "vendor sells several similar ones. The driver also has to match the PC: the Windows version and the "
            "processor architecture.",
            "That last one catches people out on Windows on Arm laptops. Apps written for x64 can run there under "
            "emulation, but drivers can't: the device needs an ARM64 driver. If the vendor doesn't make one, the "
            "honest answer is a different device or waiting for the vendor.",
        ],
        "game": [
            "On Remote Control, connect to the user's PC and open Device Manager and Settings.",
            "Read the hardware ID and the processor type, then install the matching driver from the vendor's page, or tell the client there isn't one.",
        ],
        "avoid": [
            "Installing the driver for a similar-looking model, or the x64 driver on an Arm-based PC.",
        ],
    },
    {
        "id": "disk", "title": "Out of disk space",
        "ticket": "PC keeps saying it's out of space",
        "real": [
            "A nearly full system drive slows Windows down and stops updates installing. Some space is always safe to "
            "free: Windows' own temporary files and update leftovers (Settings > System > Storage). OneDrive's Files "
            "On-Demand can free more without deleting anything: a SharePoint library synced with \"Always keep on "
            "this device\" can be set to Free up space, which keeps the files in the cloud and downloads each one "
            "again when it's opened.",
            "Everything else on the drive belongs to the user. Their Downloads folder and Recycle Bin may hold things "
            "they still need, so they're only cleared with their say-so. And if the space is their own work, the fix "
            "is a bigger drive or moving finished work elsewhere, not deleting it to hit a number.",
        ],
        "game": [
            "On Remote Control, open Storage to see what's using the space, and File Explorer for the big folders.",
            "Remove Windows' temporary files, use Free up space on synced libraries, and ask on Messages before clearing Downloads or the Recycle Bin.",
            "Get C: to the client's standard (on the Client Wiki), or hold and raise a bigger drive.",
        ],
        "avoid": [
            "Deleting the user's files without asking, even when they're \"just downloads\".",
        ],
    },
    {
        "id": "restore", "title": "Getting a lost or damaged file back",
        "ticket": "File missing from the Finance share / My spreadsheet is empty / Saved over a file by mistake",
        "real": [
            "Most restores are one file that someone deleted, emptied or saved over. A file deleted from a network "
            "share on another computer doesn't go to the user's own Recycle Bin, so the server's backups (or its shadow copies, "
            "which Windows shows users as Previous Versions, if they're turned on) are where it comes back from.",
            "The newest backup isn't always the right one. A backup copies whatever is there when it runs, so if a "
            "spreadsheet was emptied yesterday afternoon, last night's backup has the empty one. The file's size and "
            "modified time in each backup show where the good version ends, and what the user remembers narrows it "
            "down. When the bad file is about the same size as the good one, their memory may be all there is.",
            "How often backups run decides how much work is lost. With backups at 06:00 and 18:00, something made at "
            "nine and deleted at three was never backed up at all. How much work a "
            "client accepts losing is their recovery point objective (RPO), and it decides how often backups need to run. Backups also fail, which is why MSPs check "
            "every client's backup results daily and test restores, instead of finding out from a lost file.",
            "Before restoring over a file, ask what's in the one that's there now. Someone may have kept working in "
            "it, and then a copy beside it is the safe choice. If other files link to it by name, the good version "
            "has to go back under the same name in the same place.",
            "Who may ask matters too. Someone who can change a folder's files could have changed or deleted that "
            "file themselves, so restoring it for them gives them nothing new. For anyone else, the data's owner "
            "decides: the file may have been removed on purpose, and an old copy can hold things the caller was never "
            "meant to see. When the owner does ask, check nobody removed it on purpose before bringing it back.",
        ],
        "game": [
            "Compare the caller's groups with the folder's access. They need Modify on that folder; otherwise the data's owner or deputy (Client Wiki) has to ask, so restore nothing and hold.",
            "Held because the caller couldn't ask? It comes back when someone asks in the PSA. Check them on the Client Wiki: the data's own owner or deputy counts, another team's owner or deputy doesn't (hold again). If it counts, ask them on Messages whether anyone removed it on purpose, then put it back (asking afterwards counts against you).",
            "On Messages, ask when it went wrong or was last right, and what to do with the one that's there now.",
            "On the Backups tab, open On FS01 now, then each backup, and compare the file's size and modified time. Use the newest good version. Some backups failed, so it may be in an older one.",
            "Pick the file, then put it back, replace the one there now, or restore a copy beside it, as the caller asked. Then press Done.",
            "In none of the backups? It was made and lost between two of them, or the ones that would have caught it failed. Restore nothing and hold.",
        ],
        "avoid": [
            "Restoring the newest backup without looking: it may hold the same empty or wrong file.",
            "Going back further than you need to, which throws away good work.",
            "Restoring because another department's owner or deputy asked, however senior: only that data's own owner or deputy can ask.",
            "Replacing a file someone has kept working in, or leaving a copy under another name when it's needed in place.",
        ],
    },
    {
        "id": "laptop", "title": "Setting up a laptop with Autopilot",
        "ticket": "Laptop for a new starter / Replacement laptop",
        "real": [
            "Windows Autopilot lets an MSP hand out laptops that set themselves up: the laptop's hardware hash is "
            "registered with the client's tenant, a group tag decides which deployment profile and apps it gets, and "
            "when the user turns it on (or after a reset) it joins the organisation and installs everything. It "
            "needs Windows Pro or higher: Home editions can't join Entra ID.",
            "Before a laptop goes out, it has to meet the client's standard (edition, enough RAM for the user's "
            "work, passing hardware diagnostics) and actually be free to give out: not reserved for someone else, "
            "and not a laptop HR asked to keep untouched. A reset wipes it, and that can't be undone.",
        ],
        "game": [
            "Check the client's laptop standard on the Client Wiki.",
            "On the Imaging Bench, pick the laptop that's fit to go out, run diagnostics, register it in Autopilot with the right group tag, assign it to its user (not their namesake), then wipe and reset it.",
            "Nothing fit to go out: order one and hold.",
        ],
        "avoid": [
            "Resetting a laptop that isn't fit to go out, or one HR asked us to keep.",
        ],
    },
]

GLOSSARY = [
    ("MSP", "Managed service provider: a company that runs IT for other businesses, usually for a monthly fee."),
    ("PSA", "Professional services automation: the ticketing and billing system an MSP works in."),
    ("SLA", "Service level agreement: how quickly the MSP has promised to respond to or fix each priority of ticket."),
    ("Entra ID", "Microsoft's cloud identity service (formerly Azure AD): the accounts, groups, sign-in logs and devices behind Microsoft 365."),
    ("Exchange Online", "Microsoft 365's email service: mailboxes, shared mailboxes, mail flow and message trace."),
    ("Intune", "Microsoft's device management service: settings, apps and security for company laptops and phones."),
    ("SPF", "A DNS record listing the servers allowed to send email for a domain."),
    ("DKIM", "A cryptographic signature a domain adds to its outgoing email, checked against a key in its DNS."),
    ("DMARC", "A check that SPF or DKIM passed for the domain in the visible From address, plus that domain's published policy (none, quarantine or reject) for mail that fails."),
    ("Message trace", "A search of what happened to each email that reached the organisation: delivered, quarantined or refused."),
    ("Full Access / Send As / Send on Behalf", "The three shared mailbox permissions: open and read it, send as the mailbox, or send showing who sent it."),
    ("DHCP", "The service that hands PCs and printers their IP addresses (leases). A reservation keeps one device on the same address."),
    ("APIPA", "The 169.254.x.x address Windows gives itself when no DHCP server answers."),
    ("DNS forwarder", "Where a domain controller sends lookups for names outside the organisation."),
    ("BitLocker", "Windows drive encryption. Its recovery key is identified by a key ID shown on the recovery screen."),
    ("Wipe / Retire", "Intune's two ways to clean a device: Wipe resets it to factory settings; Retire removes only the company's managed apps, data and settings."),
    ("Temporary Access Pass", "A time-limited passcode an admin issues in Entra ID so a user can sign in without their usual MFA and set up a new method, such as Authenticator on a new phone."),
    ("Autopilot", "Windows' self-service laptop setup: register the hardware hash and group tag, and the laptop configures itself."),
    ("Account lockout", "After too many wrong passwords the domain locks the account for a while, or until the helpdesk unlocks it. Event 4740 records each lockout and the computer the bad passwords came from."),
    ("RADIUS / NPS", "RADIUS is how Wi-Fi (and VPNs) check a user name and password against the directory; NPS is the Windows Server role that does it."),
    ("Restore point", "One backup's copy of a server or its files, as they were when it ran. Also called a recovery point."),
    ("RPO", "Recovery point objective: the most recent work a client accepts losing, in hours. It decides how often backups run."),
    ("VSS / shadow copies", "Windows' Volume Shadow Copy Service: takes a snapshot of a disk so open files can be backed up, and can keep earlier versions of shared files (Previous Versions)."),
    ("Least privilege", "Giving each person only the access their job needs, and nothing more."),
]


def guide_body() -> str:
    e = html.escape
    toc = "".join('<li><a href="#%s">%s</a></li>' % (s["id"], e(s["title"])) for s in SECTIONS)
    out = ['<h1>Field guide</h1>', '<p class="lede">The real IT behind every ticket in Helpdesk Hero.</p>']
    out += ["<p>%s</p>" % e(p) for p in INTRO]
    out.append('<p><a class="play" href="/play.html">Play Helpdesk Hero</a></p>')
    out.append('<section><h2>Contents</h2><ul>%s<li><a href="#glossary">Glossary</a></li></ul></section>' % toc)
    kinds = re.search(r"^const KINDS := \[(.*?)\]", (Path(__file__).parent.parent / "scripts/tickets.gd").read_text(encoding="utf-8"), re.M).group(1)
    for s in SECTIONS:
        part = ['<section id="%s"><h2>%s</h2>' % (s["id"], e(s["title"]))]
        if s.get("ticket"):
            part.append('<p class="tk">In the queue: %s</p>' % " or ".join(
                "&ldquo;%s&rdquo;" % e(x.strip().strip('"')) for x in s["ticket"].split(" / ")))
        part += ["<p>%s</p>" % e(p) for p in s["real"]]
        if s["game"]:
            part.append("<h3>In the game</h3><ul>%s</ul>" % "".join("<li>%s</li>" % e(x) for x in s["game"]))
        if s["avoid"]:
            part.append("<h3>What costs you</h3><ul>%s</ul>" % "".join("<li>%s</li>" % e(x) for x in s["avoid"]))
        if '"%s"' % s["id"] in kinds:  # a ticket type: the link opens the game straight into practising it (main.gd)
            part.append('<p><a href="/play.html#practise=%s">Practise this ticket in the game</a>: no clock, no account needed.</p>' % s["id"])
        part.append('<p class="top"><a href="#">Back to the top</a></p></section>')
        out.append("".join(part))
    out.append('<section id="glossary"><h2>Glossary</h2><dl>%s</dl></section>' % "".join(
        "<dt>%s</dt><dd>%s</dd>" % (e(t), e(d)) for t, d in GLOSSARY))
    out.append("<p>Spotted something wrong, or something a real service desk does differently? The game changes every day, "
               "and so does this guide. <a href=\"/days/\">See every day's changes</a>.</p>")
    return "\n".join(out)


GUIDE_CSS = """
.lede{color:#b6bfd2;font-size:1.15rem;margin-top:-4px}
h1{font-size:clamp(2rem,7vw,2.8rem);margin:12px 0 4px}
h3{margin:14px 0 4px;font-size:1.02rem;color:#e8ecf5}
.tk{color:#8d97ad;font-style:italic}
.top{font-size:.85rem;margin-bottom:0}
dt{font-weight:700;margin-top:10px} dd{margin:2px 0 0;color:#cfd6e4}
"""


def guide(site: str) -> str:
    from welcome import page  # the shared content-page shell (AdSense, analytics, footer)
    canon = f'<link rel="canonical" href="{site}/guide.html">' if site else ""
    head = "\n".join(['<meta name="description" content="%s">' % html.escape(DESC), canon,
                      "<style>%s</style>" % GUIDE_CSS])
    return page(TITLE, DESC, head, guide_body())


if __name__ == "__main__":
    from seo import site_url
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    (out / "guide.html").write_text(guide(site_url(os.environ.get("GAME_URL", ""))), encoding="utf-8")
    print("guide: wrote %s/guide.html" % out)

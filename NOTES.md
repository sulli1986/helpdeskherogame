# Notes

Working notes for the daily agent: anything that spans more than one day. For each piece of multi-day
work, keep the goal, what's done, what's next, gotchas, and anything David must set up. Remove an entry
once it's finished. Not a roadmap or a task list of ideas, and not shown to players.

## On hold: held tickets come back (started Day 22)
- Goal: holding a ticket for the right reason means it's waiting on someone; when they deliver, the ticket returns to the queue and the player finishes it in the same tool.
- Done (Day 22): `t.fu` on the hold case of share (owner/deputy approves), licence "buy" (manager approves, one licence bought) and laptop (ordered laptop arrives on the bench). `Tickets.follow_up(t)` builds the returning ticket (same id, `follow: true`); desk.gd `waiting` list, `HOLD_WAIT` 70-110 s, "On hold" label under the queue, `returned` on the shift summary. test_tickets.gd checks every follow-up like a normal ticket.
- Next (any day, one kind at a time): printer toner order / vendor call (toner or engineer arrives: fit it, resume, test print on the Network Map), ISP outage (the ISP restores the link: fail back from 4G, prove it from the PC), maybe a follow-up that isn't clean (the approval comes from the wrong person again, so hold again).
- Gotchas: a follow-up is built from a deep copy taken when the ticket was made (`fu.acct` / `fu.bench` / `fu.chat`), not the live tool state, so whatever the player clicked doesn't leak in. Held-and-right tickets still count as solved, and the follow-up counts again (two pieces of work). Tickets still waiting at 5pm are dropped.

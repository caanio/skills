---
name: handover
description: "Turns a session's work into something a human maintainer with zero session context can pick up — backfill ADRs, check README/CONTEXT.md, record production facts and the deploy path, confirm follow-ups and unfixed report findings reached the next-steps list or tracker. Use at completion-gate's wrap-up step 6, when closing out a feature or milestone or before a longer pause, before handing the repo over to another engineer or another machine, or after a change to production config, infrastructure or the deploy path."
argument-hint: "Anything this session touched that's easy to miss (optional)"
---

# handover

Produces the durable, in-repo trail a future maintainer needs — someone who
was never in this conversation, reading only the repo. The target state
throughout is **maintainer-ready**: a human with zero session context can
open the repo cold and tell what changed, why, what's next, and how to run
it in production.

## Scope boundary — these compose, they do not compete

- *Whether this session's work is done enough to ship* → your completion
  gate (this collection ships one: `completion-gate`). Run this skill after
  that gate passes, not instead of it.
- *The mechanics of writing an ADR or maintaining `CONTEXT.md`* → your
  domain-modeling skill — this collection doesn't ship one (e.g.
  `mattpocock/skills`' `domain-modeling`). This skill decides *whether*
  one is owed and *when*; steps 2–3 hand the writing to that skill, or
  do it directly when none is installed.
- *Committing what this skill produces* → your commit-workflow skill (this
  collection ships `git-helper`). This skill writes docs; it does not stage
  or commit them.
- *A scratch note for a fresh **agent** to resume mid-task in the same
  session's tool state* → a conversation-handoff skill, entirely — this
  collection doesn't ship one (e.g. `mattpocock/skills`' `handoff`). That
  targets the next **agent turn**; this skill targets the next **human**,
  further out, and writes durable repo files, not a temp-directory note.
  A fact the next session needs is still this skill's: step 1 lists it
  as a session-only fact and step 5 lands it in the repo.

## Process

Every new file this skill creates goes under `docs/`; the repo root keeps
only the files already there.

1. **Review the session for anything a maintainer needs that isn't in the
   diff**: decisions made, alternatives rejected and why, constraints
   discovered along the way, and **findings**: every item a scan, audit or
   investigation this session judged to affect the project, fixed or
   not — from the report's prose as well as its table, whether the
   report sits in the repo or in a scratch directory; and **session-only
   facts**: what a fresh session needs to continue or to avoid redoing
   work and cannot read from git, the repo's files or the tracker — a
   state you checked, a reply still awaited, an area not yet tested or a
   check that failed, a step left half done, a decision too small for an
   ADR; and **not-done items**: every item of the delivery message's
   not-done part (as your completion gate drafted it, or drafted now),
   one candidate each, a leftover recorded only as a state included (a
   backup left behind is a follow-up). An item that needs no entry (a
   minor item judged not worth doing, a deliberate non-goal) stays off
   the list; it ends in `→ no entry needed: <reason>` in the delivery
   message.
   Wait for any tool or job this session started that is still running;
   one that cannot finish this session is listed with how to read its
   outcome. A secret or personal value is listed as existing, never by
   its value.
   List each candidate before touching any file, tagged with where it
   lands: *architecture decision* (step 2), *top-level docs* (step 3),
   *production* (step 4), *follow-up* or *finding* (step 5); a
   session-only fact or not-done item is a *follow-up*.
   ⚠️ Observed in practice: a wrap-up's final reply said the session could
   be cleared while its findings and next step lived only in the
   conversation; they reached a file only after the user asked again
   before clearing.
   *Done when*: every decision, rejected alternative, discovered
   constraint, finding, session-only fact and not-done item needing an
   entry from the session is on the
   list with a tag, or you've concluded there's nothing beyond the diff
   worth carrying forward.
   An empty list ends this run, not the turn: report one line,
   `handover-skip: <reason>`, then carry on with the step the caller
   has next.

2. **Backfill architecture decisions.** For each candidate from step 1 that
   changes *how* the system is built or *why*, not just *what* changed, and
   isn't already recorded: write or update an ADR under `docs/adr/` (hand
   the mechanics to your domain-modeling skill, or write it directly if none
   is installed). A decision that didn't clear that bar is a session-only
   fact: retag it *follow-up*, and step 5 writes it into its entry.
   *Done when*: every candidate tagged "architecture decision" in step 1 has
   a matching ADR or is retagged *follow-up*.

3. **Check the top-level docs against reality.** Read `README.md` and
   `CONTEXT.md` (or `CONTEXT-MAP.md` if this repo has more than one
   context) and ask of each: does this still describe the system
   accurately after this session? Edit only what's now wrong or missing;
   `CONTEXT.md` edits go through your domain-modeling skill when one is
   installed.
   *Done when*: each of these files that exists was either edited or
   explicitly confirmed still accurate — or `CONTEXT.md` does not exist
   in this repo (your domain-modeling skill creates it lazily, not this
   step).

4. **Record production facts and the deploy path.** If this session touched
   anything that runs in production — config, infrastructure, a runtime
   dependency, a deploy step — write down what's now true about the
   production environment, and the exact steps to deploy this change
   (update the project's existing deployment doc if one exists; start one
   under `docs/` if it doesn't). Open that doc and compare it with this
   session's change before calling it current.
   *Done when*: the deployment doc reflects this session's change, or
   you've confirmed nothing production-facing happened.

5. **Check the follow-ups and findings landed.**
   The next-steps list is the one priority list a fresh session reads
   to learn what's next. Find it: the list the repo's `CLAUDE.md` /
   `AGENTS.md` routes what's-next questions to, or holds itself; with
   neither, an existing `docs/TODO.md` or `TODO.md` (two candidates →
   ask which one); with none of these and at least one open follow-up,
   create `docs/TODO.md` and add a route line to whichever of
   `CLAUDE.md` / `AGENTS.md` the repo loads (neither → tell the user
   the list has no route line). Confirm each *follow-up* candidate from
   step 1 has an entry there — what it is, why it holds its rank, its
   next concrete action, the path to read first. Add any that are
   missing, in priority order, and decide whether each also belongs in
   this project's issue tracker.
   Write each session-only fact into the entry of the work it belongs to,
   as that entry's current state, adding that entry when none exists, and
   update the entry's next concrete action when the fact changes it.
   Give each *finding* a disposition: an issue-tracker or next-steps
   entry, fixed (name the commit), or not handled with its reason. When
   the report is in the repo, write the disposition beside its item
   there; otherwise write it into the next-steps entry that tracks this
   work, adding that entry when none exists: a reason given only in your
   reply is gone once the session is cleared. An entry, new or existing,
   counts once you've opened it and read the finding in it; when the
   entry doesn't name the finding, add the finding to the entry.
   ⚠️ Observed in practice: an affected, unfixed item written only in a
   scratch report's prose, and a report table assigning a finding to an
   existing issue that never mentioned it — both passed every wrap-up
   check that looked only at what the session changed.
   *Done when*: every follow-up candidate has an entry in the next-steps
   list, every session-only fact reads back from its entry once you open
   it, and every finding's disposition points at an entry that names it,
   a commit, or a reason written in the repo.

## Also worth checking

Not gated steps — a maintainer-readiness sweep most sessions miss:

- **Secrets scan the docs you just wrote**, the same way you'd scan a diff
  before a commit — a deploy doc is exactly where a real credential leaks
  in "for reference."
- **This skill's own new files still need a commit.** Steps 2–5 above write
  to the repo but never stage or commit (see Scope boundary) — an ADR or
  a next-steps entry left uncommitted, or committed but unpushed, is invisible
  to the maintainer you're handing this to.

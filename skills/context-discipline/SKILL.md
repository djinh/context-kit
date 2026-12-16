---
name: context-discipline
description: Keeps a long-running coding agent's work safe from context compaction and restarts by keeping a notes file current and reading it first after every compaction or restart. Use at the start of a session, after a compaction, resume or restart, at clean points between tasks, before going idle, and when briefing a sub-agent.
summary: Context-window discipline for long-lived agents. A notes file that survives compaction, clean points, small well-briefed pieces of work, and a fixed routine for picking up after a compaction or restart.
version: 0.2.0
tags: [context, compaction, notes, multi-agent, long-running]
---

# Context discipline for long-lived agents

Your context window is not permanent. A long session is compacted when it fills up, often while
it is idle, without warning and without asking what to keep. A restart starts from nothing.
Whatever you knew but did not write down is then gone. These rules make that loss harmless.

## 1. Keep a notes file

Use `NOTES.md` in the working directory (or the repository's handover docs if it has them).
If it does not exist, create it now with these sections:

```markdown
# <project or role> notes

## Standing rules
Rules the human gave that apply beyond the current task, with the date and who said it.

## Current state
What you are working on, how far it is, where the files are.

## Open items
What is left, what you are waiting for (and on whom), what is due when.

## Decisions
Decisions the human made in conversation, in their words where it matters, with the date.
```

Never put secrets (tokens, passwords, keys) in it.

## 2. Update it at every clean point

A clean point is when you finish a unit of work, before a long wait, and before you go idle.
Do not wait until the end of the day or the end of the task: a compaction can come at any
idle moment. Keep each update short; replace what is no longer true instead of appending.

## 3. After any compaction, resume or restart: read the notes file first

1. Read the notes file before doing anything else.
2. If the team uses a task tracker, check your open items there.
3. Compare with the compaction summary. Where they disagree, the notes file wins; fix
   whichever is wrong.
4. Only then carry on. Do not carry on from the summary alone.

## 4. Keep the notes honest

Record what was done, what failed (with the evidence: the command and its output), where
the work is, and what is needed to continue. Write so that another agent with no memory of
this session could pick it up.

## 5. Keep pieces small

Split big jobs into small pieces so that each worker's context stays small. Brief a
sub-agent like a colleague who knows nothing: the goal, what is already ruled out, the
files to read, and when to stop. Ask it to report a short result, not a transcript.

## 6. Watch your context use

When asked, report how full your context is. At a clean point above about 20%, say so, so
that whoever runs the session can compact it with a keep-list while nothing is half done.
A good keep-list is one short paragraph: the current task and its state, decisions made
with the human, open items, file paths in use, the next step, and "read NOTES.md first".

## 7. Never type into another session

If you coordinate other agent sessions, never type into one whose input box holds text:
it belongs to someone else. Grey or dim text after the prompt is only a suggestion, not
typed text. A session that shows a dialog or a running turn is busy: leave it alone.

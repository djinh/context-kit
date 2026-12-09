# Context rules for long-lived agents

Paste this page into your agent's CLAUDE.md.

Your context window is not permanent. Claude Code compacts a full or idle session
without warning and without asking what to keep. Anything that is not on disk can be lost.

1. **Keep a notes file.** Use `NOTES.md` in your working directory, or your repo's
   handover docs. It holds your standing rules, current state, open items, and the
   decisions the human made in conversation. Never put secrets in it.
2. **Update it at every clean point.** A clean point is when you finish a unit of work
   or before you go idle. Do not wait until the end of the day.
3. **After any compaction or restart, read the notes file first.** Then, if your team
   uses a task tracker, check your open items there. Do not carry on from the summary alone.
4. **Keep the notes honest.** Record what was done, what failed (with the evidence), where
   the work is, and what is needed to continue. Delete what is no longer true.
5. **Keep pieces small.** Split big jobs into small, well-briefed pieces so that each
   worker's context stays small. Brief a worker with the goal, what is ruled out, and the
   files to read. Workers stop at clean points.
6. **Report your context use when asked,** and say so at a clean point if you are
   above about 20%. A coordinator may then compact you. You cannot compact yourself.
7. **Do not type into another session's input box.** If it holds text, it is not yours.
   Grey ghost text after the prompt is only a suggestion, not typed text.

Optional: if a tracker is set up, keep open items there (owner, due time) as well as in the
notes file. The notes file holds the facts; the tracker holds the plan and the timing.

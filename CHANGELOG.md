# Changelog

## 0.1.0 (not released yet)

The first public version. There's no download: you build it yourself with Xcode 26 on macOS 15.6 or later, as described under Install in the README. The app it builds runs on macOS 14 and later.

### What's in it

- **Answering from the card.** When Claude Code or Codex asks for a permission, a card drops from the menu bar. It says in plain words what this comes down to, like “push code” or “permanently delete “build””, with the whole command below. Allowing takes one click. Denying takes a short hold, so it can't happen by accident. Anything risky or unknown has an orange button, and the card says why. Only what is too long for a card, more than 2,000 lines, sends you back to the app that asked.
- **Asking less.** Allow the same everyday thing in the same project a few times in a row and Crewbar asks less often, and in the end no more. `git push` comes up every fourth time at the least, and whatever has an orange button, or goes through whole folders with their hidden files, is always asked. You can switch all of this off.
- **An activity list.** What you allowed, what you denied and what was allowed for you, by day and in plain words.
- **A settings window.** General, Usage and Approvals, in a row at the top. The activity list and Token Hunter have windows of their own, one click away in the menu.
- **Keys from any app.** While a card is up, press 1 to allow or hold 0 to deny. Both stay out of the way while you type, and you can pick other keys. ⌃⌘↩ and ⌃⌘⌫ always work.
- **Scripts can ask too.** `crewbar-ask --run "Name" program args…` puts a command on the card and runs exactly that command if you allow it.
- **What's left of each plan.** One ring per agent for Claude Code, Codex, Antigravity (`agy` 1.5.22 or later) and Cursor (`cursor-agent`). Doubao Work is read from its quota page if you switch that on and allow Accessibility.
- **Today's usage.** Token counts for Claude Code and Codex, each project's share of the day, what each Claude Code session is doing and which Codex tasks are running.
- **Taking turns.** Heavy commands from the agents you have connected go a few at a time: one per 12 GB of memory, four at most, fewer when macOS reports memory is short. No command waits more than about ten minutes.
- **Signing in for the rest.** Gemini, Doubao Work, WorkBuddy and GitHub Copilot show what is left only on their websites. Sign in there once, from the settings, and Crewbar reads the usage page.
- **Token Hunter.** The list of free tokens has its own window, and can fetch a newer list when you click for it.
- **API balances.** Add a key for DeepSeek, Kimi, SiliconFlow or OpenRouter and the panel shows what is left. Off until you do.
- **A widget and notifications.** Small and medium widgets in Notification Center, and a notification when an agent starts waiting for you or stops with an error.
- **Feeds.** Any script can add an agent, a number or one-off credits by writing a small JSON file. See `docs/feeds.md`.
- English and Chinese, following your Mac's language list.

### Known limits

- No download yet. Without a paid Apple developer account the app can't be notarized, so macOS would block a downloaded copy.
- The card works with Claude Code and Codex only. Cursor, Antigravity and Gemini CLI have no official way to hand a pending permission to another app.
- A Codex request waits on the card for up to ten minutes. After that, while Crewbar is paused or your display is mirrored, and whenever Crewbar isn't running, Codex reviews the request by itself and may run it without asking you.
- Crewbar can't tell when a Focus is on, so cards still appear. Use Pause for 1 Hour.
- Commands that Claude Code runs in its sandbox ask for network access without the hook, so you answer those in Claude Code.
- The card can't see what runs behind `npm test`, `make` or `swift build`, or the project's own git hooks, and it can't spot a hard link.
- `bun run` always gets an orange button, and `yarn run` does when the name is also a tool in `node_modules/.bin`: Crewbar doesn't open `package.json`, so it can't tell a script from a tool.
- With a Claude Code too old to keep `~/.claude/sessions`, a session waiting for a permission shows as working.
- An allowance is only as fresh as the last answer. The ring turns pale after six hours and the number goes away after a day. Grok Build, which replaces `cursor-agent` when you update it, isn't read yet.
- Without the Claude desktop app, the Claude Code line has a placeholder icon and no Open button.
- Taking turns can't hold back other tools, or a single job that eats all the memory by itself.
- Not tried yet on macOS 14 or 15. The VoiceOver labels are in, but nobody has listened through them yet.

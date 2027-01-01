# Security

Crewbar answers permission prompts for AI coding agents, so the bugs that matter most are the ones that let something through. If you find one, please tell me privately first.

## Supported versions

Fixes go into `main` and the latest release. Older releases don't get them.

| Version | Supported |
| --- | --- |
| `main` | Yes |
| Latest release (0.1.x once it's out) | Yes |
| Anything older | No |

## Reporting a vulnerability

Please don't open a public issue or discussion. Use GitHub's private reporting instead: open the **Security** tab of this repository, go to **Advisories**, and click **Report a vulnerability**. Only you and I can see the report.

If that button isn't there, private reporting has been switched off by mistake. Open an issue that only says you have something to report, with no details, and I'll switch it back on.

Direct link: https://github.com/yan-debuger/crewbar/security/advisories/new

What helps me most:

- The Crewbar version or commit (`git rev-parse --short HEAD`), and your macOS version.
- Which agent asked, and its version (`claude --version`, `codex --version`).
- The exact command, or better, the hook input. Crewbar reads one JSON object on stdin, like the example in [docs/ask.md](docs/ask.md). If you can pipe it into `crewbar-ask` and get a plain blue Allow button where it should be orange, I can reproduce it in a minute. A failing test in `Tests/CrewbarCoreTests` is even better.
- What the card showed, and what you think it should have shown. The card is left out of screenshots on purpose, so a photo or a description is fine.

## What happens next

- I'll reply within a week, to say whether I could reproduce it.
- If it's real, I'll fix it in a private fork and publish a GitHub security advisory with the release that fixes it. I'll credit you in the advisory unless you'd rather I didn't.
- Please keep it private until the fix is out or 90 days have passed since your report, whichever comes first. If I can't make 90 days, I'll tell you before then and explain why.
- There's no bug bounty. Crewbar is free.

## What counts

Crewbar makes three promises, and anything that breaks one of them is a vulnerability.

1. **You can read what you allow.** If a card has an Allow button, the whole command, page address or edit is on it. What doesn't fit, more than 2,000 lines or about 120 KB, gets no such button.
2. **A plain card is for everyday things.** That means a short command Crewbar can take apart and knows, a web page, or an edit to a file inside the project folder. `git push` is one of them. Everything else gets an orange button and a line that says why. Orange is a warning, not a lock: one click allows that as well, on the mouse and on the keyboard. The key for it is a plain 1 unless you pick another. Crewbar takes it only once nothing has been typed for two seconds, so if you stop writing for that long and then type a 1 while a card is up, it counts as a yes. If that worries you, pick a key with ⌃ in the settings under Approvals, or none. [docs/ask.md](docs/ask.md) has the exact rules.
3. **Crewbar says yes by itself only where you've said it before.** This is on when you install it. It counts one-click requests by folder and by kind. After three yeses in a row it asks every other time, after five every fourth time, and after seven not at all, except once every 30 days. `git push` is asked every fourth time at the least. One no starts the count again.

Some examples:

- **A plain card where it should be orange.** Crewbar splits a command the way a shell would (`Familiar.split` in `Sources/CrewbarCore/Familiar.swift`), and a command gets a plain card only when it knows every program in it and, for those that can do more than read, every flag. If bash or zsh would run your command differently from the way Crewbar reads it, and the card offers a plain Allow, that's a bug. So is a plain Allow for a command or edit that points at `~/.ssh`, at a `.env` file, or through a symbolic link out of the project folder, however the path is spelled: with quotes in the middle of a name, as a pattern like `.e*` that could pick the file up, or under the name of a link inside the project that leads to one. The same goes for a command that prints the environment without opening any file, such as `jq -n env` or `npm run env`. And for one that would run in a folder made up to pass for a git repository, where git follows the folder's own settings (`docs/ask.md` has the details).
- **A card that doesn't show what runs.** Invisible characters that aren't spelled out, text that displays in a different order, or a part of a long command or an edit that is missing from the card. The same goes for `crewbar-ask --run` running anything other than the exact words the card showed.
- **An answer you didn't give.** In its first half second on screen the card takes no yes, in case your finger was already on its way to something else. A yes that gets through then, a short press on Hold to Deny that counts as an answer (VoiceOver aside, see below), one long press that runs on into the next card, or an answer that reaches a different request than the one on the card would all be bugs.
- **A habit that goes too far.** Crewbar must never answer by itself something with an orange button, a command that goes through whole folders with their hidden files (`grep -r`, `rg --hidden`, `rsync -a src out`, `git remote -v`, `git add .`), something a script asked, or anything while it is paused or your display is mirrored. A yes that carries over to another folder or another kind of command, one that never gets a line under Activity, or a habit that survives a no is a bug too.
- **Words that say less than the command does.** The line at the top of a card is worked out from the command, never taken from the agent, and the command always stands below it. Where Crewbar isn’t sure it only says that it is a command. A line that hides a deletion, or something being sent off, is a bug. The record keeps your own answers too, with the first 300 characters of each command and anything that looks like a key or a password covered up. Once it nears 100 KB only the last 400 lines.
- **Another account asking or answering.** The socket at `~/Library/Application Support/Crewbar/ask.sock` only takes connections from your own user account, and only from the helper inside the app. If another account on the same Mac can put a question on your card or read your answer, I want to know.

Breaking the privacy promise in the README counts too: Crewbar making a network request of its own other than asking for the balance behind an API key you added, opening the usage page of a site you signed in to, or fetching the Token Hunter list when you click for it, reading a password or copying a sign-in out of its own store, leaving a sign-in behind after you remove it, sending such a key anywhere but to the company it came from or keeping it outside the keychain, keeping conversation text from `~/.claude/projects`, reading the conversations Codex keeps, or writing anywhere outside the places listed under Private and light.

## What doesn't count

Most of these are written down in [docs/ask.md](docs/ask.md) and the README already.

- **What runs behind a familiar name.** `npm test`, `make` and `swift build` run whatever the project defines, and `git commit` or `git push` can set off the project's own hooks. The card can't see into those.
- **Habits working as described.** Once editing files and running the tests are both no longer asked, an agent can change a file and run it without a card. [docs/ask.md](docs/ask.md) says so. To be asked every time, untick Ask Less About What I Always Allow.
- **A search that comes across a secret.** `cat .env` gets an orange button, but `grep -r` or `rg --hidden` through the project folder gets a plain card, and it reads a `.env` in there along with everything else. So do `grep -r KEY src/*` for the folders the pattern matches, `git diff` for a `.env` that git tracks, and `diff` of two folders. `rsync -a` copies hidden files along with the rest. A shell set up to let `*` match hidden files, such as bash with `dotglob`, picks up more than Crewbar expects. None of these ever becomes a habit: each one is asked, however often you've said yes.
- **A key under a name of its own.** Crewbar goes by names, because it doesn't open your files. The list in `Sources/CrewbarCore/Ask.swift` has the usual ones, from `.env` and `id_rsa` to `.pfx`, `.jks` and `service-account.json`. A password in `notes.txt`, `config.json`, `wp-config.php` or a `.tfvars` file gets a plain card, and so does a `.key` file over 64 KB, which is taken for a Keynote document. If a well-known name is missing from the list, please open an issue.
- **Files that change after you've looked.** Crewbar reads the disk when the card comes up. If a file or link appears or is swapped between then and the moment the command or edit runs, the answer you gave was about the old state. A pattern that starts with a dot is marked orange whether or not anything matches it yet. Others, such as `conf/*`, only when they match a key or password file at that time.
- **What an edit doesn't tell you.** When an agent writes a whole file, the card shows the new contents and doesn't say whether they replace an old file. A very long path is shortened in the middle.
- **Projects in `~/.codex/worktrees`.** Codex keeps whole projects there, so they're treated like any other project folder, although `~/.codex` itself always gets an orange button.
- **Hard links.** A hard link looks like any other file, so Crewbar can't tell where else it lives.
- **Code that already runs as you.** It can run commands without asking anyone, and it can put a question on your card through `crewbar-ask`. `crewbar-ask --run` is a way to ask, not a lock. An app you've given Accessibility can press buttons for you, Crewbar's included. With VoiceOver, a single press is enough on Hold to Deny, because it can't be held there.
- **Codex deciding by itself.** After ten minutes, while Crewbar is paused or your display is mirrored, when Crewbar isn't running, or when you hold the button that hands an oversized request back to it, Codex reviews the request on its own and may run it. That's how Codex treats a hook that gives no answer, and the README says so.
- **Crewbar crashing or not answering**, unless Crewbar itself sends a yes. Without an answer Claude Code shows its own prompt, and Codex decides by itself as above.
- **A command you read and allowed doing harm.** The lists are of everyday uses. They aren't a promise that every listed command is safe in every folder.
- **Bugs in Claude Code or Codex themselves.** Please report those to Anthropic or OpenAI.

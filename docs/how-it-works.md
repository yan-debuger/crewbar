# How Crewbar works

For allowances Crewbar asks each agent's own program: `codex app-server`, `agy usage --json`, and `claude -p /usage`. For Cursor it opens `cursor-agent` in an empty folder of its own and types `/usage`, because that command has no other way to ask. All four answer about your account without running a model, so asking costs no allowance. Crewbar asks when it starts, every 15 minutes, and when you open the panel and the answer is more than two minutes old. Cursor takes close to a gigabyte of memory for about five seconds, so it is asked once an hour, at most every ten minutes when you open the panel, and not at all while memory is short. The menu has no switch for this. To stop it, run `defaults write com.yandebuger.crewbar silent -bool YES` in Terminal; `NO` starts it again. The approach comes from [CodexBar](https://github.com/steipete/CodexBar), which reads far more providers.

Doubao Work has no such command, only a quota page inside its app. If you say yes when Crewbar asks, or turn on Read Its Quota Page from a right-click on Doubao Work’s icon, Crewbar reads that page through Accessibility, the way VoiceOver would. On the way there it asks each element only what kind it is, and each page for its address; the only text it reads is the label on each usage bar. If the app has not made its pages readable that way yet, Crewbar asks it to, with the same switch VoiceOver uses, and turns the switch back afterwards. It looks every five seconds while Doubao Work is in front and once a minute otherwise. Several bars are added up into one number. The page has to be open: on any other page Crewbar keeps the last number, with its age, for up to a day.

Crewbar follows the session files Claude Code already keeps in `~/.claude/projects`. It picks out times, project names, tool and file names, the program each shell command runs, and token counts. Conversation text is never kept. It changes your settings only when you connect an agent, and then only by its own hooks.

Codex lists its tasks in a database in `~/.codex`. Crewbar opens it read-only and takes names, folders, token counts and times. It never opens the conversations, only checks when each file last changed. A task counts as running if something moved within two minutes, so one that has just finished stays a little longer, and a long silent build drops off the list early. Codex counts tokens over the whole life of a task, so for today’s shares Crewbar counts only what was added today, and an older task it sees for the first time starts from there. This database isn’t documented. If its format changes, this part stays empty.

Crewbar goes online by itself for two things only, websites you sign in to and API balances, and both are off until you turn them on in the settings. Besides that there is Check for Updates in Token Hunter, which fetches `token-hunter.json` from this repository once for each click. It takes only short plain text and https addresses from it, follows no redirects, and keeps the list it has when anything looks wrong.

Gemini, Doubao Work, WorkBuddy and GitHub Copilot show what is left on their websites, to whoever is signed in. Sign In… opens the company’s own page, with its real address above it. After that Crewbar opens the usage page out of sight every half hour, at most every ten minutes when you open the panel. It reads only when the address is the right one, takes only percentages and fractions that say “used” or “left”, wants to see the same numbers twice, and closes the page. If a site changes its wording Crewbar may not recognise it, and the settings say so.

API balances are never asked for without a key. With one, it asks the balance address the company documents, every half hour and at most every ten minutes when you open the panel, and it follows no redirects. After an update macOS takes Crewbar for a new program, so you have to click Allow… in the settings once and say yes again.

Answering uses the `PermissionRequest` hook that both Claude Code and Codex document. The hook runs a small helper that hands the question to Crewbar over a socket only your user account can open, and hands your answer back.

Which sessions are still running, and which one is waiting for a permission, comes from the short notes Claude Code keeps in `~/.claude/sessions`. So does the name a session goes by, the same one you see in the Claude app. That folder is not documented. If a later version drops it, Crewbar goes by the session files alone.

A feed is a small JSON file any script can write. This adds a made-up agent with 72% left. Delete the file and its line goes away.

```sh
dir="$HOME/Library/Application Support/Crewbar/feeds"
mkdir -p "$dir"
printf '%s\n' '{"id":"my-agent","name":"My Agent","left":72,"read":'"$(date +%s)"',"jobs":[]}' > "$dir/my-agent.json.tmp"
mv "$dir/my-agent.json.tmp" "$dir/my-agent.json"
```

The fields and rules are in [docs/feeds.md](feeds.md).

Each project's share of today's usage comes from its token counts, weighted by list price, because a cached token costs far less than an output token. It's for comparing projects, not a bill.

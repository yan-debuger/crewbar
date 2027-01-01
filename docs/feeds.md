# Feeds

Crewbar finds the AI tools on your Mac and reads the allowances of Claude Code, Codex, Antigravity and Cursor by itself, and of a few more once you click them. A feed is for everything else: one JSON file per agent in `~/Library/Application Support/Crewbar/feeds/`. Crewbar creates the folder the first time it runs and picks up changes right away.

For an agent Crewbar can also read by itself (ids `claude`, `codex`, `antigravity` and `cursor`), the later reading counts.

## Try it

This adds a made-up agent with 72% left. Delete the file and its line goes away.

```sh
dir="$HOME/Library/Application Support/Crewbar/feeds"
mkdir -p "$dir"
printf '%s\n' '{"id":"my-agent","name":"My Agent","left":72,"read":'"$(date +%s)"',"jobs":[]}' > "$dir/my-agent.json.tmp"
mv "$dir/my-agent.json.tmp" "$dir/my-agent.json"
```

Crewbar reads every file in the folder whose name ends in `.json`, and skips hidden files and anything over 1 MB. So write to a name that doesn't end in `.json`, like `my-agent.json.tmp`, and rename it into place as above. That way Crewbar never reads half a file. Other than that, the file name doesn't matter; the `id` inside does.

## Format

```json
{
  "id": "my-agent",
  "name": "My Agent",
  "app": "My Agent",
  "order": 1,
  "left": 72,
  "resets": 1798502400,
  "read": 1798250000,
  "jobs": [{ "id": "a1", "project": "Paper Garden", "step": "Running tests", "state": "working", "since": 1798249800 }],
  "today": [{ "name": "Paper Garden", "amount": 3.2 }, { "name": "Field Notes", "amount": 1.1 }]
}
```

Times are Unix seconds. A value in milliseconds is ignored.

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `id` | string | yes | Letters, digits, `.`, `_` and `-`, not starting with a dot. If two files use the same id, the one whose file name sorts first wins. |
| `name` | string | yes | Shown on the line. |
| `app` | string | no | An app's name as it appears in /Applications or ~/Applications, without `.app` (spaces are fine), or its bundle id. Used for the icon and the Open button. Leave it out, or name an app that isn't installed, and the line gets a placeholder icon and no Open button. Crewbar also finds common AI apps by itself; `app` (or a matching `id`) is how it knows your feed and that app are the same, so they share one line. |
| `order` | integer | no | Position in the panel, smallest first. Negative numbers work. Leave it out and it counts as 99. Ties go by name. Agents waiting for you still move to the top. |
| `left` | number | no | Percent of the allowance left, 0 to 100. Decimals are fine. Leave it out and the ring stays empty. |
| `resets` | number | no | When the allowance resets. Shown when you open the line. |
| `read` | number | no | When you took the reading. Six hours later, or once `resets` has passed, the widget draws an empty ring. In the panel an old reading gets a paler ring and a ~ before the number, with its age in the line below. A day later the number is no longer shown, and one from before the reset gives way to "Outdated". Leave it out and the time the file was last changed is used. |
| `jobs` | array | no | What the agent is doing now. Leave it out if you can't tell, and Crewbar shows "No status", or whether the app is open when it knows the app. An empty list means idle. If the file has not changed for six hours, its jobs are taken as over and the line shows "No status". |
| `credits` | array | no | Money or tokens that belong to no single agent, such as a monthly gift. A feed with only `credits` gets a small tile for each under the rings, whichever ends first in front, and stays out of the widget. With more than three, the panel shows two, and pointing at the third cell unfolds the rest. |
| `today` | array | no | Where today's usage went. Crewbar turns the amounts into shares. |

Each job:

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `project` | string | yes | A job without it makes Crewbar skip the whole file. |
| `step` | string | no | One short line under the project, like "Running tests". |
| `state` | string | no | `working` (the default), `asking` or `failed`. `asking` turns the menu bar icon orange and sends a notification. `failed` turns it red. Any other value, `done` for example, drops the job. |
| `since` | number | no | When the job started. Leave it out and Crewbar counts from when it first saw the job. After a restart it counts as new and may notify again, so say it if you can. |
| `id` | string | no | Keeps a job's clock steady between rewrites when you leave out `since`. |

Each entry in `credits` needs `name` and `left`, both strings, or the whole file is skipped. Write `left` in its own unit, like "$118" or "820K tokens". `ends` is optional, in Unix seconds; once it has passed, the entry is no longer shown.

```json
{ "id": "loose", "name": "Credits", "credits": [{ "name": "Monthly gift", "left": "$118", "ends": 1799092980 }] }
```

Each entry in `today` needs both `name` (string) and `amount` (number), or the whole file is skipped. Use any unit you like for `amount`, as long as it's the same within the file. Entries with the same name are added up, and amounts of zero or less are ignored.

## When a feed doesn't show up

Crewbar skips a file it can't parse and doesn't log why. That includes a wrong type, like `"left": "72"`, and a missing required field. To check the syntax, run `python3 -m json.tool my-agent.json`. If that passes, compare the fields against the tables above.

## Claude Code

A feed with the id `claude` fills in the built-in Claude Code entry. Its `left`, `resets` and `read` are used, and so are `name` and `app`. Jobs and today's shares still come from the session files, and `order` is ignored: Claude Code is placed first.

Leave out `app` and the line keeps the Claude desktop app's icon and Open button. `name` is required, so write `"name": "Claude Code"` to keep the usual label.

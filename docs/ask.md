# Asking through Crewbar

Any agent or script on your Mac can put a question on the card. You don't need to register anything. Run the helper inside the app and wait for it to finish:

`/Applications/Crewbar.app/Contents/MacOS/crewbar-ask`

## From a script

```sh
/Applications/Crewbar.app/Contents/MacOS/crewbar-ask --run "Nightly Backup" rsync -a ~/Work /Volumes/Backup
```

The card shows the whole command, the folder, and which program asked. If you allow it, the helper turns into that very command, so nothing else can run in its place. Its exit code is the command's own, with two of ours:

| Code | Meaning |
| --- | --- |
| 126 | not allowed |
| 125 | nobody answered, Crewbar isn't running, or cards are off for now |

The card always says it comes from a script, whatever name you give. This is a way to ask, not a lock: a script that wants to can run things without asking.

## From an agent

If your agent has the `PermissionRequest` hook in the form Claude Code and Codex document, point it at `crewbar-ask your-agent`. It reads one JSON object:

```json
{"hook_event_name": "PermissionRequest", "session_id": "42", "cwd": "/work/site", "tool_name": "Bash", "tool_input": {"command": "npm test", "description": "Run the tests"}}
```

and prints this, with `allow` or `deny`:

```json
{"hookSpecificOutput": {"decision": {"behavior": "allow"}, "hookEventName": "PermissionRequest"}}
```

It prints nothing when nobody answered. Then your own prompt decides. Show that prompt alongside if you can, and stop the helper once it has been answered there: the card goes away by itself. If you also write a [feed](feeds.md) with the same id, the card takes its name and icon from there.

To let its commands take turns, point the `PreToolUse` hook at `crewbar-ask --hold your-agent`. It ends when the command may start and prints nothing, so your own permission rules still decide.

## Which cards are plain, and which are marked

One click on Allow is enough on every card, and Hold to Deny takes a moment's pressure. A card for an everyday thing is plain, and Crewbar may stop asking about it (see Habits). A marked card has an orange button and a line that says what to look out for. It comes up every time, and Allow Automatically leaves it alone.

`Bash` with `command`, `description`, `timeout`, `run_in_background` and `sandbox_permissions` (`use_default`, or `require_escalated`, which the card spells out), and `WebFetch` with `url` and `prompt`. These get a plain card when everything that would be allowed is short: up to 400 characters in 8 lines, with no hidden characters. The command has to be an everyday use of a program Crewbar knows, such as `git push`, `npm test`, `swift build` or `rsync -a`. Anything else is answered on the card too, but that card is marked: unknown programs, your own scripts, code passed in quotes (`bash -c`, `python3 -c`), installs, writing to a file with `>`, variables, whatever deletes or forces, and whatever may read a password or key. Each program has its own short list of flags, and one that is not on it counts as unknown. So does a word that starts with `@`, which many programs read as a file of more flags, a test runner pointed outside the folder on the card, and a `make` or `npm run` script named install, deploy, publish or release. A name that is really a link leading out of that folder is marked as well, and so are `grep`, `rg`, `ls` or `du` when told to follow links, or `diff` given a folder with such a link inside. That covers symbolic links. A hard link looks like any other file and doesn't say where else it lives, so Crewbar can't warn you about one. A git clone never brings any along. The lists are in `Sources/CrewbarCore/Familiar.swift`.

Passwords and keys are recognised by place. Hidden folders and the Library in anybody's home folder are marked, whichever way the path is written, and so does a search through a whole home folder. Files with well-known names, such as `.env`, `id_rsa`, `credentials`, `authorized_keys`, `secrets.yaml`, `service-account.json` or anything ending in `.pem`, `.p12`, `.pfx`, `.p8`, `.jks`, `.keystore` or `.ppk`, do so anywhere, and quotes in the middle of a name change nothing. The full list is `known` in `Sources/CrewbarCore/Ask.swift`. Names marked as an example, such as `.env.example` or `secrets.example.yaml`, are left alone. A name that ends in `.key` can also be a Keynote document or a property in code, so in a command it counts when the file is there and no bigger than 64 KB, or when there is no such file and the program would open it or look for it in git history. A name like `deploy_rsa` or `kubeconfig` counts when the file is there. Crewbar looks at the size and doesn't open the file. An edit to either is always marked. So does a pattern that could pick one of them up: any that starts with a dot, such as `.e*`, whether or not there is such a file, and any other, such as `conf/*`, when a file it matches right now is one of them or a link to one. The patterns `git`, `rg` and `grep --include` fill in by themselves are read the same way. `src/*.swift` stays a click.

Keys are often kept in the environment as well, and it takes no file to print that. So `jq -n env`, a `jq` filter that uses `env` or `$ENV`, and `npm run env` (the same with `pnpm`, `yarn` and `bun`) are marked. A field called `.env` in a JSON file is marked too, because of its name. `jq` with a filter from a file or a module (`-f`, `-L`, `import`, `include`) is marked as something Crewbar can't tell: what it would do isn't on the card. `gh` filters what it prints in the same language, so `gh pr list --jq env` is marked as well.

Some programs do more than their name says, and those uses are marked.

- `grep` is plain only with the flags every grep has, long ones spelled out in full. Another grep can go by that name, and ugrep has flags that start a program or write a file. `-d` and `-D` are marked too, because they go into folders without saying `-r`, and so are `-z` and `-Z`, which mean something else to each grep.
- `rg` has its list as well. `--pre` and `--hostname-bin` name a program to run, `-z` starts whatever unpacks that kind of file, and `-L` follows links, so those are marked, like any flag that is not on the list.
- `npm run` and `pnpm run` start only what the project calls by that name. With no such script, `yarn run` goes on to a tool the project has installed, and after `--` that tool takes whatever it is given. So `yarn run` is marked when a tool by that name is in `node_modules/.bin`, here or further up, or when the project keeps its tools the Plug'n'Play way, where Crewbar can't look them up. `bun run` goes on to any program on the Mac and is always marked. `bun test` is not. `-w` and `--workspace` are npm's flags. With `pnpm`, `yarn` or `bun` they are marked, because what npm reads as the name of a workspace would be the script there.
- `gh` is plain for looking at pull requests, issues and runs on GitHub itself. Pointed at another server, with `-R host/owner/name` or an address, it sends that server whatever token it has for it, so that is marked. Without `-R`, `gh` asks the server the project's own remote names. Crewbar doesn't open `.git/config`, so it can't tell you which server that is.
- `git blame` and `git shortlog` with `--output` are marked like `git log --output`, which empties the file it names.
- `rsync` is marked when it copies onto something hidden, such as `.git/hooks`, or copies a folder with hidden files right in it, which land at the top of the other folder. An edit of such a file is marked, so this is too. Hidden files further down are not looked for.
- `.git/config` counts as a place for keys, because an address in it can carry a password. `git remote -v` prints those addresses. It stays plain, but it is asked every time.

A folder can be set up to look like a git repository: `HEAD`, `objects` and `refs` right in it, and next to them a `config` that names a program. When such a folder has no `.git` of its own, git takes it for a repository and runs that program on `git status`. A clone brings a folder like that along like any other. So Crewbar looks upwards from where a command would run, the way git does, and if the first thing it finds is such a folder, the command is marked and the card says why. That goes for any command, since many programs ask git. If you really work inside a bare repository, every command there is marked.

All of this is read from the disk when the card comes up. A file or link put there afterwards, before the command runs, is not looked at again. Neither is what a whole folder holds: `grep -r KEY src/*` and `diff` of two folders go through the hidden files in there on a plain card, and `rsync -a` copies the ones below the top, but they are asked every time (see Habits). And with `dotglob` or a like setting your shell lets `*` match hidden files, which Crewbar doesn't expect.

Projects Codex keeps in `~/.codex/worktrees` still count as projects.

`Edit`, `Write` and `MultiEdit` are plain when the file, once links are followed, is inside the folder on the card, nothing on the way there is hidden (`.git`, `.github`) and neither name is one that keeps passwords or keys (`.env`, `id_rsa`). The card shows the lines that go and the lines that come. An edit anywhere else is marked. What counts is where the file really is, so a link in the folder that leads to a `.env`, a key or a hidden folder is marked too, however many links it takes to get there, and the card says both names: `notes.txt → conf/id_rsa`. A link that points to a file not there yet is always marked, because a write would follow it and make the file.

A command is marked as well when one of its words names a place outside the folder that exists or could be made, such as `/etc/hosts`, `~/notes` or `../other`. A word nothing of which is on the disk, like the pattern `/api/users`, is taken for a word.

Whatever is marked is shown in full, and scrolls when it is long: fields Crewbar doesn't know are listed by name, characters that don't show are spelled out like `⟨U+202E⟩`, and for any other tool everything it was given is listed. Only what is too much for a card, more than 2,000 lines, is sent back to the app that asked.

## Habits

What is plain is counted by folder and by kind, such as `git push`, `npm test`, editing files, or looking at files. After three yeses in a row its kind is asked every other time, after five every fourth time, and after seven no more. One no starts it over, and so does the Ask Every Time link on the card that announces the change. `git push` sends your work to others, so it is asked every fourth time at the least. What is no longer asked comes up again once every 30 days. Whatever is marked is always asked, and so is anything from a script.

A command that goes through whole folders and may pick up a hidden file or a key there is plain, but it never becomes a habit, and one learned before no longer counts: `grep -r`, `rg` with `--hidden`, `-u`, `--no-ignore` or a pattern or type that takes in such names (`-g '*'`, `-g '*.json'`, `-tall`, `-tsh`), `diff` of folders, `rsync` of a folder, `git add` of a folder, `.` or `-A`, and `git stash` with `-u`. The same commands are learned when they name their files or only take kinds of files that hold no keys: `grep -rn --include='*.swift'`, `rg -g '*.ts'`, `git add src/a.swift`, `git add -u`. So is a plain `rg KEY`, which leaves hidden and ignored files out, though not a `conf/server.pem` that is neither. `git diff`, `git log -p` and `git show` are learned too. They only show what git already tracks, so if a `.env` has been committed, its changes can show up there without a card. Given two folders and no `--`, `git diff` counts as `diff`.

Your answers, and each yes Crewbar gives by itself, are written to `~/Library/Application Support/Crewbar/allowed.tsv` (time, folder, kind, command, whose answer, plain words, agent; the last few hundred) and shown under Activity. What looks like a key or a password is covered up first. The counts are in `habits.json` next to it. Neither leaves your Mac.

Once editing files and running the tests are both no longer asked, an agent can change a file and run it without a card. That is the point of a habit, and it is why each of those yeses is in the record. Ask Every Time on either one ends it.

Three things the card cannot show you. `npm test`, `make`, `swift build` and the like run whatever the project has written behind those names, `eslint`, `prettier`, `vitest` and `jest` load the project's own settings file, which can be a program too, and `git commit` or `git push` may set off the project's own hooks. `rsync` copies over older files of the same name, as it always does. And `git switch` to a branch that tracks a file this branch ignores writes over your copy of that file without a word, which is how git works.

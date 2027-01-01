<p align="center"><img src="docs/icon.png" width="112" alt=""></p>
<h1 align="center">Crewbar</h1>
<p align="center">When an AI agent needs your OK, the question comes to you, whatever app you are in.</p>
<p align="center">A menu bar app for Claude Code and Codex · macOS 14 or later · Free and open source (MIT)</p>
<p align="center"><a href="README.zh-CN.md">中文</a></p>
<p align="center"><img src="docs/ask-en.gif" width="416" alt="A card drops from the menu bar: Claude Code wants to push code, with the git push command below, and one click on Allow answers it. The next card wants to delete build, warns that it can't be undone, and holding Deny turns it down."></p>
<p align="center"><sub>No download yet. For now you build it yourself with Xcode 26, see <a href="#install">Install</a>.</sub></p>

You are writing an email. Claude Code, three windows away, wants to push your branch. A small card drops from the menu bar. It says in a few plain words what Claude Code wants to do, with the whole command below. Click Allow and go on typing. Your cursor never left the email.

The rest of the time Crewbar is four quiet bars in the menu bar. Click them to see one ring per agent, filled to show how much is left.

<p align="center"><img src="docs/closed-en.png" width="416" alt="The Crewbar panel just opened. Claude Code has 72% left, Codex 41%, Cursor 88%, and Antigravity 17%, in red. Below are three tiles for credits, and a line that says Claude Code is waiting for you."></p>
<p align="center"><sub>Demo data. The three tiles are one-off credits, the soonest to expire first. Your own numbers fill in once Crewbar is running.</sub></p>

Hover over a ring for a one-line summary, or right-click it and choose Details to see:

- What's left of its allowance, when it resets, and roughly when it runs out if it won't last that long
- What's happening now: project, current step, how long it's been going
- Where today went: each project's share of the usage

<p align="center"><img src="docs/panel-en.png" width="416" alt="Claude Code opened: its jobs, what is left of each limit, and where today's usage went."></p>

**Nothing to set up.** Crewbar finds the AI apps and command-line agents on your Mac by itself and shows which ones are open. For Claude Code, Codex, Antigravity and Cursor it also shows every limit of your plan, how much is left and when it resets, a few seconds after the first launch. Claude Code and Codex come with today's token count too, for Claude Code you see what each session is doing, and for Codex which tasks are running.

## Answering from the card

The first time you open the panel there is a line at the bottom, Approve from the Menu Bar. Click it to connect Claude Code and Codex, both for answering from the card and for taking turns when the Mac is busy. Crewbar shows which files it will change and asks first. Its hooks go after the ones you already have, and turning an agent off in the settings takes that hook out and leaves the rest as it was. Codex also wants you to trust the new hooks once. Crewbar opens its settings for you, but that click has to be yours.

- Allowing takes one click. Denying takes a short hold, so brushing the button doesn't stop anybody's work. A command that deletes, forces or installs something, one that reaches outside the project folder, one that may read passwords or keys, and one Crewbar doesn't recognise gets an orange Allow button, and the card says why. One click runs those too, so when you see orange, look twice.
- Every card can be answered where it is. However long the command, and for a file edit too, all of it is on the card and you can scroll through it. Characters that don't show are spelled out. Only what really doesn't fit sends you back to the app. A familiar command can still do harm, so read before you click.
- To look at it in the app it came from, click the boxed arrow at the top right, or the line that says who is asking.
- Allow the same kind of everyday thing in the same project a few times in a row and Crewbar asks less often: every other time, then every fourth time, then not at all. The card that tells you it will ask less has an Ask Every Time link under it. Say no once and it asks every time again, too. Pushing code is asked every fourth time at the least, never less. Whatever has an orange button is always asked, and so is anything that goes through whole folders, hidden files and all, like `grep -r` or `git add .`.
- What you allow, what you deny and every yes it gives for you is written down. Activity…, behind the ··· button, lists it all by day in plain words, like “Permanently delete “build””, with search and a filter by project. Anything in a command that looks like a key or a password is covered up first. Whatever is asked less often has an Ask Every Time button next to it, and what is no longer asked still comes up once every 30 days. To switch this off, turn off Ask Less Often in the settings, under Approvals.
- When you'd rather not be asked for a while, pick Allow Automatically behind the ··· button: for 1 hour, 3 hours or 24. Until then Crewbar says yes to everyday things for you, and writes each one down in the same place. Anything with an orange button is still asked, and so is a push. The icon carries a small tick while it's on, the menu says when it ends, and a click on that line stops it early.
- When Codex wants to run something outside its sandbox, the card says so, and the button is orange as well.
- The small arrow that points up hides the card. A question from Claude Code stays in Claude Code; answer it there and the card closes. One from Codex waits in the panel for up to ten minutes. After that Codex reviews it by itself and may run it without asking you again.
- If Crewbar isn't running, it's as if it weren't there: Claude Code shows its usual prompt, and Codex reviews the request by itself.
- The card stays away while you're already looking at the app that asks, and it's left out of screenshots.
- Your hands can stay on the keyboard. While a card hangs there, press 1 to allow or hold 0 to deny, from whatever app you're in. While you type, those two stay out of your way: they go faint on the card and count again once you've stopped for two seconds. ⌃⌘↩ and ⌃⌘⌫ do the same and work while you type. You can pick other keys, or none, in the settings under Approvals. With the panel open it's ⌘↩ and ⌘⌫, and the arrow keys reach both buttons too.
- For a meeting, pick Pause for 1 Hour behind the ··· button. Mirroring your display does the same. Codex then reviews its new requests by itself and may run them without asking you.
- A card can be moved. Press anywhere but a button and pull: near the left or right edge of the screen it snaps there, and the next ones come up in that place. Pull it back where it came from to undo that. The panel can be pulled too: let go at the left or right side of the screen and the rings stay there in a column (more on that below); let go anywhere else and it goes back under the icon.

Crewbar makes no network requests of its own unless you add an API key, sign in to a website in its settings or ask Token Hunter for a newer list. It never reads the sign-ins in your apps or your browser. More in [Private and light](#private-and-light).

**Any script can ask too.** Put one line in front of the command. If you allow it, exactly that command runs. [docs/ask.md](docs/ask.md) has the details.

```sh
/Applications/Crewbar.app/Contents/MacOS/crewbar-ask --run "Nightly Backup" rsync -a ~/Work /Volumes/Backup
```

### What works with what

| | Answer from the card | Allowance | Tokens today | Current work |
| --- | --- | --- | --- | --- |
| Claude Code | yes | yes | yes | yes |
| Codex | yes | yes | yes | which tasks are running |
| Antigravity | | yes, with its `agy` command 1.5.22 or later | | |
| Cursor | | yes, with its `cursor-agent` command | | |
| Doubao Work | | after signing in to its website, or from the page inside its app if you switch that on | | |
| Gemini, WorkBuddy, GitHub Copilot | | from the usage page, once you sign in under Settings | | |
| QwenWork, OpenCode, Kiro, Copilot, Ollama and a dozen others | | | | |

Crewbar finds the apps in the last two rows, but none of them has a command yet that says what is left. So out of the box they get no ring, only a small icon in a row below, with a dot under it while the app is open. Click the icon to open the app and check there, or fill the number in with a [feed](docs/feeds.md).

Gemini, Doubao Work, WorkBuddy and GitHub Copilot only say what is left on their own websites. Click Sign In… under Usage in the settings, sign in on their page once, and Crewbar looks at the usage page every half hour. When it can’t be sure of a number it says so and doesn’t guess.

If you pay for an API, add its key in the same place, and what is left at DeepSeek, Kimi (moonshot.cn), SiliconFlow (siliconflow.cn) or OpenRouter gets a small tile below the rings. The key is kept in your keychain and only ever goes to the company it came from.

Looking for more? Token Hunter…, behind the ··· button, has a short list of companies that give tokens away: some refill, some give once. Click Get next to one and its official page opens in your browser. Signing up is up to you. The list ships with the app and says when it was last checked. Click Check for Updates and Crewbar fetches [the newest one](token-hunter.json) from this repository. It never does that by itself.

Doubao Work does show its allowance on a page inside the app. The first time you click its icon in the panel, Crewbar asks whether to read that page. Later the same choice is in the icon's right-click menu, as Read Its Quota Page. Allow Accessibility when macOS asks, and Crewbar reads the usage bars whenever that page is open. If the page has nothing to read yet, it switches on Doubao Work’s own accessibility support for a few seconds, then puts it back. Go to another page and the last number stays for up to a day.

## Taking turns

Four agents that all start a build at once can bring a Mac to its knees. Once an agent is connected, its heavy commands go a few at a time: one for every 12 GB of memory, four at most. When macOS itself reports that memory is short it drops to one, and when it gets worse nothing new starts for a while.

- Reading and searching never wait. Everything else takes a place, and with a place free it starts right away.
- What waits shows up under Queued when you click that agent. Run Now starts it on the spot.
- Crewbar only says "not yet". It never allows a command for you, and it never stops or pauses one that is running.
- After about 8 minutes the waiting ends, even when memory is very short: the commands start one after the other, a few seconds apart, ten minutes at the latest. This only ends the wait. Your agent's own permission rules still apply. If Crewbar isn't running or doesn't answer within two seconds, nothing waits at all.

It adds one hook each for Claude Code and Codex, apart from the ones for answering, and takes them out again when you turn it off. It can't hold back other tools, or a single job that eats all the memory by itself, so it makes a frozen Mac less likely but can't rule it out.

## Menu bar

Crewbar has no Dock icon, and no window unless you open its settings. It sits in the menu bar as four small bars, which turn orange with a count when an agent is waiting for you, and red when a job has failed. Click them and a small panel drops down with a ring for each agent, red below 20%. A thin ring means an agent that can be asked has not answered lately. Apps that can’t be asked sit below as small icons, with a dot under the open ones. The two lines at the bottom tell you what matters most right now, and change to whatever you hover over; the panel stays the same size. Click a ring to go to the session that is waiting, or to open the app. Right-click it for its jobs and where today's usage went. Click anywhere else and the panel goes away.

The ··· button at the bottom right of the panel holds only what you need from day to day: pausing, Allow Automatically, Token Hunter, the activity list, the settings and Quit. Open at Login, the rings at the screen edge, which agents are connected and the shortcuts are in Settings…, which ⌘, opens too while the panel is up. Arrow keys, Return and Escape work the way they do in any menu. Click a session to go to it; one that runs in a terminal brings that terminal forward. In Terminal and iTerm2 it also picks the right tab. macOS asks you about that the first time, and if you say no you just stay on the tab you were on. If a request is stuck and nobody will answer it, click the × beside it to clear it. If your menu bar is too full to show the icon, open the app again and the panel appears.

To keep the rings in sight, pull the panel to the left or right side of the screen and let go, or turn on Show Rings at the Screen Edge in the settings. They stand in a column, slip away after a moment and leave a thin handle. Push the pointer against that edge and they come back. The handle turns orange when an agent is waiting. Click a ring and its details open beside it. The ··· under the last ring is the same menu as in the panel, and so is a right-click. Cards come up at that side too. You can drag the column anywhere; pulled back up under the menu bar icon, it goes back into the panel. They stay out of the way of full-screen apps.

Crewbar can also show one-off credits, like a monthly grant, a trial balance or points about to expire. Give them a feed with only `credits` and each gets a small tile under the rings, whichever ends first in front. With more than three, you see the two that expire soonest. The third tile counts the rest and shows the next expiry date; hover over it to see them all. The date is orange for the last three days.

## Notification Center

<p align="center"><img src="docs/widget.png" width="612" alt="The Crewbar widget in small and medium, light and dark: one ring per agent showing how much is left, and a badge on the one waiting for you."></p>

The widget works like the Batteries widget: four rings in small or medium, and medium adds the numbers. An agent waiting for you comes first, with a badge. What they are doing is in the panel, one click away. With a mouse, click the date and time in the menu bar to open Notification Center.

When an agent starts waiting for you or stops with an error, you also get a notification. That includes Claude Code asking for a permission. It goes away by itself once you've answered.

## Install

There's no download yet. Without a paid Apple developer account the app can't be notarized, so macOS would block a downloaded copy. A copy you build yourself isn't blocked and needs no account.

Build it on macOS 15.6 or later with Xcode 26 or later, because the code needs the macOS 26 SDK. You need the full Xcode: with only the command line tools the build fails. The app it builds runs on macOS 14 and later.

```sh
git clone https://github.com/yan-debuger/crewbar && cd crewbar
scripts/bundle.sh /Applications
open /Applications/Crewbar.app
```

Then look for the four bars in the menu bar. To add the widget, open Notification Center, click Edit Widgets at the bottom and look for Crewbar.

To try it with a made-up crew, run `/Applications/Crewbar.app/Contents/MacOS/Crewbar --demo`. The demo opens its panel by itself and leaves the widget alone. If your real copy is running, you'll see a second icon until you press Control-C in Terminal.

The interface follows your Mac's language: Chinese if it comes before English in your language list, English otherwise.

To update, quit Crewbar, run `git pull`, then run the last two commands again. To remove it, turn off Claude Code, Codex and Open at Login in the settings, quit, and delete `/Applications/Crewbar.app`, `~/Library/Application Support/Crewbar` and `~/Library/Preferences/com.yandebuger.crewbar.plist`.

## How it works

Crewbar asks each agent's own command-line tool for its limits, reads the files Claude Code and Codex already keep, and answers through the `PermissionRequest` hook that Claude Code and Codex document. The approach to allowances comes from [CodexBar](https://github.com/steipete/CodexBar), which reads far more providers. The details are in [docs/how-it-works.md](docs/how-it-works.md), and any script can add an agent or a number with a [feed](docs/feeds.md).

## Private and light

Crewbar never reads the sign-ins in your apps or your browser, and it makes no network requests of its own, apart from three that start with you. One is Check for Updates in Token Hunter, which fetches a list from this repository and sends nothing about you. The other two are in the settings. Add an API key and Crewbar sends it to the company it came from to ask what is left, and nothing else, and keeps it in the keychain until you remove it. The last one is signing in to a website. You do that on the company’s own page. Crewbar doesn’t read what you type and doesn’t copy the sign-in anywhere. Each site gets a store of its own, apart from Safari, and afterwards Crewbar opens only the usage page and picks out the numbers. That sign-in stays on this Mac, so whoever can use your account may be able to get at it, as with a browser you stay signed in to. Removing it deletes it. The programs it asks for allowances go to their own servers, signed in as you already are. It looks for them where they are usually installed and never in your Desktop, Documents, Downloads or cloud folders, so macOS normally has nothing to ask about. There are two exceptions. When you click a session that runs in Terminal or iTerm2, macOS asks whether Crewbar may control that terminal, which it does only to pick the tab. The other is reading Doubao Work’s quota page. It is off until you turn it on, and it needs Accessibility, a permission that would let an app read any window. Crewbar looks only at Doubao Work, and there it reads only the address of the page and the labels of its usage bars. It keeps what it reads in memory and writes only to its own folder, `~/Library/Application Support/Crewbar`, its preferences file, and the hooks for whatever you switch on: one for answering, one for taking turns. The widget runs in a sandbox and can read one folder inside that.

Measured on a Mac mini: about 50 MB of memory and a little over a second of CPU time at launch to read the day so far. With the panel closed and more than a dozen sessions busy, it used 0.33 s of CPU time over 30 s, about 1% of one core. Asking Cursor for its allowance is the one heavy thing: `cursor-agent` takes close to 1 GB and four or five seconds, so that happens once an hour, and not at all while memory is tight. macOS tells it when a file changes, and a tick every 30 seconds clears out sessions that went quiet and takes a look at Codex.

## What it can't see

- Cursor, Antigravity and Gemini CLI have no official way to hand a pending permission to another app, so out of the box the card is for Claude Code and Codex.
- Crewbar can't tell when a Focus is on, so the card still appears then. Use Pause for 1 Hour.
- Commands that Claude Code runs in its sandbox ask for network access without the hook, so those stay in Claude Code.
- With a Claude Code too old to keep `~/.claude/sessions`, a session waiting for a permission shows as working.
- An allowance is as fresh as the last answer. If a program stops answering, or you signed out of it, the ring turns pale after six hours, the number gets a ~ in front, and the line below says how old it is. After a day the number is gone, too old to mean anything. Cursor is asked through `cursor-agent`; Grok Build, which replaces that command when you update it, is not read yet. Once the allowance has reset the old number is gone and the line says "Allowance reset, waiting for an update". The widget draws an empty ring for both.
- The Claude Code line gets its icon and Open button from the Claude desktop app. If you only use Claude Code in a terminal, the line has a placeholder icon and no Open button.

## Who made this

Made by Yan with Yan's Debugger Crew, my multi-agent AI team. The idea of a small always-there view of your agents owes a lot to [Agent HUD](https://github.com/jazzenchen/agent-hud-open). It covers far more agents and platforms, so if you need those, use it. Crewbar stays small and native, stays away from your sign-ins, and shares no code with it.

App icons in the panel and the widget are read from the apps installed on your Mac and belong to their owners. [MIT](LICENSE).

Crewbar is an independent project. It is not affiliated with, endorsed by, or sponsored by Anthropic, OpenAI, Google, the makers of Cursor, or any other company whose tools it works with. Claude and Claude Code are trademarks of Anthropic. ChatGPT and Codex are trademarks of OpenAI. Gemini is a trademark of Google LLC. Other product names belong to their owners and are used here only to say which tool is which.

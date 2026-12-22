# Plugins for AI agents

The Apple logo of a MacBook can show what an AI coding agent is doing, so you can tell from across
the room that it has finished or is waiting for you, with the lid closed too. The interface is one
command of the LogoLight app, and each agent needs only a small plugin that runs that command at the
right moments. The plugins are here: [ZCode's](zcode/), [pi's](pi/) and [Claude Code's](claude/).

| The agent is | Signal | The logo |
|---|---|---|
| Starting on a request, or carrying on after it waited for you | `working` | Nothing blinks. Your effect and brightness are back. |
| Waiting for you: a question, a choice, a permission | `waiting` | Two flashes, over and over, for 5 minutes at most. |
| Finished its response | `done` | Three flashes, for 20 seconds. |
| Gone: its session was closed or killed | `gone` | A session that was working or waiting is forgotten at once. |

The flashes are at full brightness, whatever your brightness, in place of your effect, which comes
back after them. With **Lit with Lid Closed** off and the lid closed, the logo lights for them and
goes dark after. While an agent works, LogoLight keeps the Mac awake behind the closed lid on power,
for an hour from its last signal, so the logo can blink when it finishes or waits. With the logo
switched off, or every display asleep, it lights for the flashing only and is dark again after.
Nothing blinks while Codeman has it.

## The interface

```sh
/path/to/LogoLight.app/Contents/MacOS/LogoLight --signal working|waiting|done|gone [--agent name] [--session id]
```

It's one command of the app, the same for every agent: [docs/agent-signals.md](../docs/agent-signals.md)
is the whole of it, with what the app does with each signal and what a plugin must and mustn't do.
What a plugin needs to know to run it: it returns in about 10 ms, prints nothing, and exits with 0
also when LogoLight isn't running. A plugin looks for the app as below.

## Where the app is

The plugins take LogoLight from `LOGOLIGHT_APP` if that variable is set (the `.app` bundle), and
otherwise look in `/Applications/LogoLight.app` and `~/Applications/LogoLight.app`.

## ZCode

ZCode runs hooks at the moments that matter, and each one calls the command:

| ZCode's hook | Signal |
|---|---|
| `UserPromptSubmit` | `working` |
| `PreToolUse`, before `AskUserQuestion` and `ExitPlanMode` | `waiting` |
| `PermissionRequest` | `waiting` |
| `PostToolUse`, `PostToolUseFailure` | `working` |
| `Stop` | `done` |

ZCode has no hook for a session ending, so nothing sends `gone` for it: an hour after its last
signal at most, LogoLight stops keeping the Mac awake for it.

To install the plugin, which is all there is to it:

1. Have this repository on the Mac, e.g. download it and unzip it. The plugin is in `plugins/zcode`.
2. In ZCode, open **Plugin Marketplace**, click **Add → Add Plugin Marketplace**, and paste the path
   to `plugins/zcode`.
3. Under **Personal**, open **LogoLight** and click **Install**.
4. Start a new session: ZCode loads a session's hooks when the session starts.

The hooks are in [`zcode/logolight/hooks/hooks.json`](zcode/logolight/hooks/hooks.json). Without the
plugin, the same hooks can go under `hooks.events` in `~/.zcode/cli/config.json`, with
`"enabled": true` beside them.

## pi

pi runs an extension's handlers at the moments that matter, and each one calls the command:

| pi's event | Signal |
|---|---|
| `agent_start` | `working` |
| `turn_start` | `working`, so that a long run keeps the Mac awake from its latest turn |
| `ui_prompt_start`, when an extension asks you something (a question, a permission) | `waiting` |
| `ui_prompt_end` | `working` while the run carries on, `gone` when pi is idle |
| `agent_settled` | `done` |
| `session_shutdown` | `gone` |
| `session_start` | `working`, if a run is under way (after a reload) |

To install it, from the repository's directory:

```sh
pi install ./plugins/pi
```

pi loads the package from where it is, so the directory has to stay. `pi remove ./plugins/pi` takes
it out again. The extension is [`pi/extensions/logolight.ts`](pi/extensions/logolight.ts).

## Claude Code

Claude Code runs hooks at the moments that matter, and each one calls the command:

| Claude Code's hook | Signal |
|---|---|
| `UserPromptSubmit` | `working` |
| `PreToolUse`, before `AskUserQuestion` and `ExitPlanMode` | `waiting` |
| `PermissionRequest` | `waiting` |
| `Notification`, for `permission_prompt`, the MCP elicitation dialogs and `agent_needs_input` | `waiting` |
| `PostToolUse`, `PostToolUseFailure` | `working` |
| `Stop` | `done` |
| `Interrupt`, an Esc | `done` |
| `SessionEnd` | `gone` |

The `idle_prompt` notification, sent a minute after a response when you haven't typed, sends
nothing: the response's `done` has shown, and no question waits for you. Claude Code hands a hook
the event as JSON on its standard input, with `session_id` in it, and the launcher takes the
session from there (ZCode's launcher is given it as an argument instead).

To install the plugin, which works in the terminal, in the desktop app's Code tab and in VS Code:

1. Have this repository on the Mac, e.g. download it and unzip it. The marketplace is `plugins/claude`.
2. In Claude Code, add that directory as a marketplace, and install the plugin from it:

   ```text
   /plugin marketplace add /Users/you/Applications/LogoLight/plugins/claude
   /plugin install logolight@logolight-local
   ```

   A relative path has to start with `./`; a bare `owner/repo` is read as a GitHub repository.
3. Start a new session, or run `/reload-plugins`: Claude Code loads a session's hooks when the
   session starts. The desktop app's ordinary chat window isn't Claude Code, and has no hooks.

The hooks are in [`claude/logolight/hooks/hooks.json`](claude/logolight/hooks/hooks.json). A
marketplace added from a local path is used where it is, so edits here apply when the next session
loads the plugin, with nothing to reinstall.

## Another agent

To write a plugin for another agent, follow [the rules in the interface](../docs/agent-signals.md#writing-a-plugin-for-another-agent):
which of its events to send which signal for, sending them one at a time, and keeping out of the
agent's way. The three here are small enough to copy: the ZCode and Claude Code plugins are a
`hooks.json` and a shell script, the pi plugin one TypeScript file.

## Seeing what arrives

Every signal is logged as it reaches the app, with its agent and session:

```sh
/usr/bin/log stream --info --predicate 'process == "LogoLight" AND category == "signal"'
```

(`/usr/bin/log`: in zsh, `log` is a shell builtin, and `log stream` fails with "too many arguments".)

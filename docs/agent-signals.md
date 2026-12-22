# AI agents' signals: the interface

LogoLight can show on the Apple logo what an AI coding agent is doing, so you can tell from across
the room, with the lid closed too, that it has finished or is waiting for you. It blinks with the logo
switched off as well: the logo lights for the blinking only. Any agent can use it:
the interface is one command of the app, and an agent needs only a small plugin that runs that
command at the right moments. The plugins for ZCode, pi and Claude Code are in
[`plugins/`](../plugins/README.md), with what each of them sends and how to install them. This is
the interface itself: what to send,
what the app does with it, and what a plugin must and mustn't do.

In the code, `AgentSignal` (LogoLightCore) is the command and the message, and
`LogoController.signal(_:from:)` is what the app does with one.

## The command

```sh
/path/to/LogoLight.app/Contents/MacOS/LogoLight --signal working|waiting|done|gone [--agent name] [--session id]
```

It's the app's own executable, used as a helper: with `--signal` among its arguments, it hands the
signal to the running app and exits, before it would start an app (`main.swift`;
`AgentSignal.exitStatus(for:)`).

- It returns in about 10 ms, and prints nothing on standard output.
- It exits with 0 also when LogoLight isn't running: there's nothing to tell, and a plugin mustn't
  fail for that. A hook that exits with anything but 0 is an error to the agent that ran it.
- A name that isn't a signal, an option without its value, or anything else where an option should
  be, prints a usage line on standard error and exits with 64 (`EX_USAGE`).
- `--agent` and `--session` come after the signal, in either order.

## The signals

| Signal | The agent | The logo |
| --- | --- | --- |
| `working` | Has started on a request, or carried on after waiting for you | Nothing blinks. The chosen effect and brightness are back. |
| `waiting` | Is waiting for you: a question, a choice, a permission | Two flashes, over and over, for 5 minutes at most. |
| `done` | Has finished its response | Three flashes, for 20 seconds. |
| `gone` | Its session is over: closed, killed, replaced | A session that was `working` or `waiting` is forgotten at once. |

`gone` exists for the case the timeouts can't cover well. ZCode has no hook for a session ending, so
nothing sends it for ZCode: there, an hour after its last signal at most, LogoLight stops keeping the
Mac awake for a session. Claude Code's `SessionEnd` and pi's `session_shutdown` send it. An agent
that runs once and exits, as `pi -p` does, says `done` and is `gone` right after; its finished
blinking plays all the same, because `gone` only ends a session that was `working` or `waiting`.

### The blinking

Each flash is a quick fade up from dark and back, as Morse code's are: 0.04 s each way, at full
brightness, whatever the brightness set. `waiting` is two flashes 0.08 s lit, 0.3 s apart, then
1.1 s dark. `done` is three flashes 0.1 s lit, 0.35 s apart, then 1 s dark. They play in place of the
effect and of a Morse message: a loop comes back afterwards, a message sent once is dropped.

Where the display shows no frame, corebrightnessd holds each rise from exactly dark at its
display-ready gate: asleep with the lid open, that made the flashes of a group 0.83 s apart instead
of 0.35 s. So once a rise in a blink has been held that way, the gaps between that blink's flashes
don't fall all the way to dark: the logo rests just above dark (0.04–0.06 of full, where the LED
gives 1–2% of a flash's brightness), from where the next rise starts at once. It stays so until three
group starts in a row rise at once again. The rest before each group is fully dark, as always, and a
group's first flash still waits at the gate: about 0.5 s with the display asleep, over a lock screen
usually a few ms but now and then 0.2–0.5 s. A flash before such a gap is lit for 0.025 s less, as
its fall is visibly lit for a frame longer, so the flashes keep their length and their distance
(`LogoAnimator.play(_:)`, `LightEmitter.parkJustAboveDark(sleep:)`;
[corebrightnessd.md](corebrightnessd.md), "Switched off, and a sleeping display"). With the screen
unlocked and a display awake, nothing changes: each rise has a frame shown for it.

A blinking ends when:

- its session is `working` or `gone` again;
- its time is up: 5 minutes for `waiting`, 20 seconds for `done`. Long enough to be seen from
  another room, and no longer, so a logo left blinking all night doesn't keep anyone awake;
- you choose an effect or send a Morse message: what you chose shows at once;
- you switch the logo, the display goes to sleep, or the logo is lent to Codeman: a blinking that
  has started ends there. Nothing is started for a signal that comes while the logo is being
  switched or lent to Codeman: that signal is forgotten, not kept for later;
- LogoLight quits.

### With the lid closed

Behind a closed lid the logo is dark unless **Lit with Lid Closed** is on. For a blinking it's lit
anyway: the logo is told the lid is open, as that option does, the keyboard and the displays are told
it's closed, and when the blinking is over the logo goes dark again if the option is off.

### With the logo switched off, or every display asleep

The logo can be dark for two other reasons, and a signal blinks through either: the logo lights for
the blinking only, and is dark again after, as you had it.

- **The logo is switched off.** It's switched on for the blinking, and off again when it's over.
  The switch reads off meanwhile, in the menu and in the Control Center control, and the effect and
  brightness you chose don't play until you switch the logo on. The blinking starts a moment later
  than usual, a tenth of a second or so: off, the logo's fades go on unseen, and switched on it
  would light at once at wherever its fade has got to, so it's made to go dark first. If LogoLight
  dies in the middle of a blink, its next launch switches the logo off again.
- **Every display is asleep.** corebrightnessd has the logo's module darken the logo then, and
  ignore relighting until it's told the display woke. For the blinking it's told so
  ([corebrightnessd.md](corebrightnessd.md), "Switched off, and a sleeping display"). The display
  itself isn't touched: it stays asleep, and the keyboard backlight stays dark with it, with the
  lid open as with it closed. At a real wake, all is as it would have been.

So the switch isn't a mute: to have no blinks at all, disable the plugin.

### Keeping the Mac awake

The blink that matters, `done` or `waiting`, comes after work that can be long. So LogoLight keeps
the Mac awake behind a closed lid, on power, as soon as a session signals, with the logo switched
off too: for an hour from its last `working`, and for a minute after a blinking is over. Without
that, a Mac with its lid closed and nothing else keeping it awake would sleep, and the agent with
it. The app does the keeping as for Lit with Lid Closed (`LidSleepBlocker`; see
[corebrightnessd.md](corebrightnessd.md), "Lid sleep").

## Sessions

Every agent's every session counts by itself, as several run at once: ZCode's sessions, and pi's in
a terminal. `--agent` names the program (`zcode`, `pi`) and `--session` one of its sessions, and the
app keeps what each one said last.

- A session that gets back to `working` ends only its own blinking. Another session's `working`
  doesn't end it.
- Between the sessions, the most urgent asked for shows: one that is `waiting` for you comes before
  one that's `done`. When the waiting one carries on, the done one's blinking shows, for what's left
  of its time.
- A name that's empty counts as none: such a signal has the agent `agent` and no session, and all of
  those count as one session, as every signal did before sessions were told apart.

## On the wire

The helper reaches the app through the Mach port that the Control Center control uses
(`ControlLink`): named after the app's bundle ID, `app.logolight.LogoLight.control`. A signal is the
request `.signal`, and its data is one JSON object, with its keys sorted:

```json
{"agent":"pi","session":"0192ab","signal":"waiting"}
```

The app answers it with its state, as any request. A message that isn't that, or that names a signal
this version doesn't know, is ignored: a plugin made for a later LogoLight can do no harm to an
earlier one, only nothing.

`ControlLink.swift` is compiled into the sandboxed control as well, so it passes the data and knows
nothing about signals; `AgentSignal.Message` is the encoding, at the app's side.

## Writing a plugin for another agent

1. Find your agent's events for the rows of [the table](#the-signals). Send `working` when a request
   starts and each time it carries on, and now and then during a long run, which keeps the Mac awake
   from then. Send `waiting` whenever the agent blocks on its user. Send `done` when it has finished
   for good, not between two steps. Send `gone` when the session closes, if the agent tells: LogoLight
   manages without it.
2. Run the command with `--agent`, and with a `--session` that stays the same for the whole session.
3. Send the signals one at a time, each once the one before has returned, when two can come moments
   apart. Started together they can arrive in the other order, and the logo then shows a state that
   is over: a `working` after a `done` ends its blinking. This happened with pi, whose last turn's
   start and its settling came 2 ms apart.
4. Don't wait on a signal for more than a second or two, and let a failure pass: the agent's work
   matters more than the light. Print nothing on standard output if the agent reads it.
5. Look for the app in `$LOGOLIGHT_APP` if that's set (the `.app` bundle), else in
   `/Applications/LogoLight.app`, else in `~/Applications/LogoLight.app`. Without it, do nothing:
   [`plugins/zcode/logolight/logolight-agent`](../plugins/zcode/logolight/logolight-agent) does that
   in a shell script and hands its arguments on; the pi extension does it in TypeScript.
6. Try it by hand first, and watch the logo:

   ```sh
   /path/to/LogoLight.app/Contents/MacOS/LogoLight --signal done --agent test --session 1
   ```

None of it depends on whether the logo is switched on or a display is awake: the app sees to that
([above](#with-the-logo-switched-off-or-every-display-asleep)), so the plugin is the same on a Mac
whose logo is dark. That's why the ZCode and pi plugins didn't change when LogoLight learned it.

## Checking it

- **The tests**: `AgentSignalTests.swift` has the command, the message, the blinking and what ends
  it, the keep-awake, the lid, a logo switched off, every display asleep, and several sessions at
  once, against a simulated Mac. `ControlLinkTests.swift` has a signal reaching the app with its
  data. `PluginTests.swift` has the three plugins: their manifests, the hooks, that their versions
  follow the app's, and the launchers.
- **The real logo**: `tools/livecheck --signal`, with the lid open or closed. `--display-sleep`
  adds every display asleep: the screen goes dark for about 20 s and comes back by itself. Quit
  LogoLight before it: the app's effects would fight it. It puts the logo back to normal at the end.
- **What arrives**: every signal is logged as it reaches the app, with its agent and session:

  ```sh
  /usr/bin/log stream --info --predicate 'process == "LogoLight" AND category == "signal"'
  ```

  (`/usr/bin/log`: in zsh, `log` is a shell builtin, and `log stream` fails with "too many
  arguments".)

## What isn't covered

- **ZCode says nothing when a session is interrupted** while it waits: no `Stop` fires. Its blinking
  goes on, for its 5 minutes at most.
- **Whether a ZCode subagent's end fires `Stop`** hasn't been looked at. If it does, the logo would
  blink "done" in the middle of a turn; a matcher on the response preview would tell them apart.
- **Seen through the installed app only with the lid open and the built-in display asleep**
  (2026-12-06): with the logo off, `done` blinked in three-flash groups, the keyboard stayed dark,
  and the switch was still off after the blink and after the screen was woken and unlocked. With
  the lid closed and the external display asleep, `tools/livecheck` checked it (77 checks, 0
  failed), and that runs without the app. Not yet seen: that through the installed app, with a
  real agent's signal; the lid closed with no display attached, where the fakes say it works; and
  a whole night of it.
- **What the logo looks like resting just above dark between two flashes of a group hasn't been seen
  by eye** (2026-12-06). It's where a group's flashes used to be 0.83 s apart: the lid open with the
  display asleep, or a lock screen that has held a rise. By its register the LED gives 1.2–1.8% duty
  there for about 0.1 s, against a flash's 17.5%: about the logo at brightness 0.19, at its dimmest
  0.03. The first flash of each group is still late by the gate's wait.
- **Right at the wake of the logo's module, the LED gave one short high reading**, about 6 ms
  before the first flash, in one of three runs of livecheck. Whether the logo gives a frame of light
  then wasn't seen; livecheck ignores flashes under 20 ms.

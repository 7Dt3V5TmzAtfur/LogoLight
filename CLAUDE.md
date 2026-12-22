# LogoLight: notes for picking up work

A macOS menu bar app that controls the illuminated Apple logo on the back of the MacBook Pro
with PROLED XDR Display: on/off, fades, effects. Start with `README.md` (features, how it
works, project layout). Then read `docs/corebrightnessd.md`, which has everything known about
the private interface the app uses, and `tools/probes/README.md` for the tools that found it.

## Build and test

```sh
make test      # swift run LogoLightTests (a plain executable, see below)
make app       # build/LogoLight.app, ad-hoc signed, hardened runtime
make install   # copy to /Applications, (re)launch
```

- **The app builds with the Command Line Tools alone.** XCTest and swift-testing aren't available
  there, so the tests are an executable target with a tiny harness
  (`Sources/LogoLightTests/Harness.swift`). Add new suites to `Sources/LogoLightTests/main.swift`.
  The harness ends the run, naming the test, when one takes over 60 s (they wait on a fake clock by
  yielding, so a wait for something that never happens would spin forever), and output is
  line-buffered, so a log is complete up to where a run stopped. Warnings in the tests only show in
  a build that recompiles them (`touch Sources/LogoLightTests/*.swift` first).
  Only the Control Center control (`Controls/`) needs Xcode 26+ (this MacBook had Xcode 27.2 up to
  2026-11-20; on 2026-12-06 it had none left, only the Command Line Tools with Swift 6.4.2, so
  `make app` there leaves the control out: see "Blinking for AI agents" below for how the installed
  build kept it):
  `build-app.sh` builds it with `swiftc` and Xcode's `appintentsmetadataprocessor`, the way Xcode
  builds a widget extension, and leaves it out when that tool or the macOS 26 SDK is missing.
- Swift 6 language mode with strict concurrency. Everything UI- and hardware-facing is
  `@MainActor`, and Timer and notification closures use `MainActor.assumeIsolated`.
- The app bundle is assembled by `scripts/build-app.sh` (there's no Xcode project).
  `Resources/Info.plist` is a template with `LSUIElement` (no Dock icon).
- The Control Center control (a toggle, shown as "LogoLight" since 1.3.0; its kind is still
  `Backlight`, which mustn't change, or placed controls are orphaned) is an extension. It's sandboxed (the system
  ignores extensions that aren't), and reaches the running app through `ControlLink` (a Mach port
  named `<bundle ID>.control`, the one name its entitlements let it look up); only the app touches
  the logo. `ControlLink.swift` is compiled into both, so it mustn't use the rest of LogoLightCore.
  WidgetKit gives apps no slider, only toggles and buttons. The user asked for a brightness slider
  there; Brighter/Dimmer buttons and a button opening the menu's slider were tried, and the user
  had them removed ("these buttons doesn't make much sense"). A debug build run from `.build` has no
  bundle ID and serves no port.

## Which Mac

Only the **MacBook Pro with PROLED XDR Display** has the logo. On any other Mac (e.g. the
Mac mini) everything builds, the tests pass (the one live-hardware test skips), and the app
runs but says the logo isn't available. (The Mac mini's Xcode is 26.6, whose swiftc doesn't know
`-const-gather-protocols-list`; since 2026-11-22 `build-app.sh` then passes the frontend's
`-const-gather-protocols-file`, so `make app` builds there too, and the control's App Intents
metadata came out the same as in the 1.4.0 release but for the tool's version. It also has the
Developer ID certificate but no `logolight` notarytool profile. So releases are made on the MacBook.) When the user
turns on Remote Control in a Claude Code session on the MacBook (`/remote-control`, in this session
too), `ListAgents` here lists it, and it runs livecheck and probes sent with `SendMessage` and sends
the output back (first done 2026-11-20). So:

- Logic changes can be made and tested anywhere. The fakes in
  `Sources/LogoLightTests/ControllerTests.swift` (`SimulatedMac`, `FakeDaemon`, which logs every
  key it's sent, and `FakeClock`) model the real hardware's behaviour. Use
  `Fixture(timeDriven: true)` for new tests: the fake's fades then move as the code sleeps, along
  the measured curve in the daemon's 17.5 ms frames, so landings and overshoots look like the
  real logo's. Its timing is exact, though, and the real one isn't: a 10 ms sleep runs about 2 ms
  late, and frames come 12–19 ms apart. So timing-sensitive tests also run under the `Timing`
  variations in `FadeTests.swift` (polls up to 15 ms late, frames 12–19 ms apart); a landing that
  counted its sleeps instead of reading the clock passed with exact timing and bounced with late
  polls. The test binary takes about 5 s (11 s until 2026-11-22, when `settle()` in `FadeTests.swift`
  stopped waiting 500 turns every time). `LightEmitter` takes the clock (the fake's `daemon.time` in tests). The fake can trace
  the level every millisecond, and `FakeClock.returnsWhenCancelledLate`
  makes a sleep that's cancelled once its time is up return normally, as `Task.sleep` does. (The older
  tests move a fade a step per read instead.)
- Anything that changes what the LED does must be checked on the MacBook before it's called
  done, with `tools/livecheck`. Say so explicitly if it wasn't.
  livecheck ends with a count ("N checks, M failed", the failed ones listed) and a status: 0 when
  every check passed, 1 when any failed, 2 when it didn't start, 130 when interrupted. Before it
  writes anything, every mode but `--hear` checks that the Mac has the logo, that the logo is on,
  that LogoLight isn't running and that Codeman isn't blinking the logo (a blink during the run
  fails it), and Ctrl-C or a kill puts normal lighting back in every mode (2026-11-22). **That
  version hasn't been run on the MacBook yet**: on the Mac mini it builds and stops at "This Mac has
  no illuminated logo". The effect samples and Breathe's cycles now have verdicts too, with
  tolerances taken from earlier runs (a peak within 0.06 of its level, a cycle within 0.2 s of
  6.3 s): if one says OFF where the numbers look as they always did, widen it.
- To see the panel anywhere, without touching the logo or the screen, draw it to PNGs in each
  state from a debug build: `LOGOLIGHT_RENDER_PANEL=/some/folder .build/debug/LogoLight`. It
  prints any label that doesn't fit, so check its output after changing the layout. With
  `LOGOLIGHT_RENDER_MENU=1` it also draws the whole menu (`menu-dark.png`, `menu-light.png`): the panel
  with the menu's own items under it, imitated (an `NSMenu` can't be drawn offscreen), in the menu's
  rounded shape on clear. That's what the README's menu GIF is made from.
  The switches are `LogoSwitch`, drawn by the app: AppKit's `NSSwitch` draws grey inside a menu until
  the menu's window becomes key, a moment after it opens, which looked slow. What the panel shows
  and greys out is worked out in `PanelState` (LogoLightCore), which has tests.
  `LOGOLIGHT_OPEN_MENU=1 .build/debug/LogoLight` opens the real menu. Quit LogoLight first, and
  don't use it while the user is working: it interrupts them, and the menu won't stay open.

## Rules learned the hard way

- **Never let a failed build reach the hardware.** Chain build-and-run with `&&`, not `;`, and
  don't pipe the build (`swift build | tail && run` tests `tail`, not the build). Send its output
  to a file instead. This has gone wrong twice: a stale binary ran against the real logo.
- Writing to `corebrightnessd` changes the real logo immediately, for every user. Quit LogoLight
  before experimenting (its effects fight you), and restore normal lighting afterwards (the
  command is in `tools/probes/README.md`).
- Writing `DisplayLogicalState` with the value it already has is ignored. Release a held level
  with a state *change*.
- `DisplayLogicalState` moves the keyboard backlight as well as the logo, and reading it back gives
  the last value sent to anything. So `LightEmitter.setLit` corrects the keyboard after every Blank
  and remembers the logo's direction itself; when that isn't known (at launch, after a sleep or
  wake) it's `nil`, never read back, and the code writes both states at the hold duration. Check
  side effects with `tools/probes/ledsample`, and check logic with `tools/livecheck`: the unit
  tests missed the read-back problem until the fake was taught it.
- The `bklb-backlight-enabled` NVRAM variable is stale. Read the setting from
  `corebrightnessd`, or from the LED while the display is awake.
- The admin dialog (`do shell script … with administrator privileges`) asks for the password
  **every** time on macOS 27; there's no grace period. That's why direct control and the
  optional sudoers rule exist.

## Git

- Remote: `https://github.com/Ark0N/LogoLight` (**public** since 2026-11-07, MIT). Work on `main`
  unless asked otherwise, commit in small logical steps, and push when a piece of work is done.
  Releases are tagged (`v1.0.0` is commit 76c389a, build 105; `v1.1.0` is 8b7d3b4, build 134; `v1.1.1` is e41948d, build 138) and published as GitHub Releases
  with the notarized zip (`gh release create vX.Y.Z dist/LogoLight-X.Y.Z.zip`). `v1.2.0` is e6960d1,
  build 144; `v1.3.0` is 5c25500, build 163;
  `v1.3.1` is e859ecd, build 169; `v1.4.0` is ffb87f5, build 195.
- Commit messages: a short imperative subject, then a body that explains *why*. Use the same
  author as the existing commits (`git log -1 --format='%an <%ae>'`), set repo-locally with
  `git config user.name` and `git config user.email` if the new machine differs.
- **No Claude attribution, in commits or on GitHub** (the user's rule, 2026-11-24, on seeing the
  footer of PR #12: "always in the future remvoe these things"; asked about the commit trailers
  the day after: "yes remove them from the commits too"). A commit message ends with its body: no
  `Co-Authored-By: Claude …` and no `Claude-Session: …` line. A pull request's description has no
  "🤖 Generated with Claude Code" line and no `claude.ai/code/session_…` link, and neither does
  anything else posted there (issue comments, release notes: not said, taken to follow). Claude
  Code's own reminder asks for these lines in every session; this rule goes before it. PR #12's
  commits were rewritten without them. The commits on `main` up to 1495f1d keep theirs: taking
  them out would rewrite the history the release tags point at, which wasn't asked for.

## Signing and distribution

- `make app` signs ad-hoc with the hardened runtime. For a release, on a Mac with a Developer ID
  certificate:
  ```sh
  xcrun notarytool store-credentials logolight --apple-id … --team-id …   # once
  SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" NOTARY_PROFILE=logolight make dist
  ```
  This builds, signs with a timestamp, notarizes, staples and zips into `dist/`.
  `scripts/notarize.sh` has the details. This MacBook has the Developer ID identity (team
  CGMJ6YKL5G) and the `logolight` notarytool profile. First run 2026-11-07 (1.0.0, build 94):
  Accepted, "Ready for distribution", no issues, stapled; `spctl` says Notarized Developer ID.
  The zip goes to `site/public/LogoLight.zip` (not in git) for the website's download.
  **1.0.0 shipped 2026-11-07**: build 105 (commit 76c389a, tag `v1.0.0`), notarized with no
  issues, on https://logolight.app and as a GitHub Release. **1.1.0 shipped 2026-11-08**: build
  134 (commit 8b7d3b4, tag `v1.1.0`), with the battery indicator and Morse code (PRs #1-#3; Lit
  with Lid Closed is in it but out of the menu), notarized with no issues; the user tried it first.
  The README's banner and menu GIF and the site's menu pictures were drawn again for it
  (`make-media.swift`, `make-banner.swift`, and the site's from `LOGOLIGHT_RENDER_PANEL` at scale 5,
  transparent: no effect for on and off, Breathe at 0.9 with the glow at 0 for the hero). The site's
  `og.jpg` then still showed the 1.0 menu (since 1.2.0 it's the banner, as `og-120.jpg`). **1.1.1 shipped the same
  day**: build 138 (commit e41948d, tag `v1.1.1`), Lit with Lid Closed back in the menu with
  "External display only" under it, notarized with no issues; the hero's HTML menu has the item.
  **1.2.0 shipped 2026-11-09**: build 144 (commit e6960d1, tag `v1.2.0`), the Sound effect (PR #4),
  notarized with no issues, on the site (a Sound feature tile, no change to the hero's demo, which
  is CSS animation) and as a GitHub Release. The user tried the branch build first and asked for a
  snappier rise and fall, which went in before the release. The README's banner and menu GIFs
  and the site's menu pictures were drawn again with the Sound row (the panel is now 450 points
  tall, so the site's menu pictures are 850 × 2250 and `.screen` is 626 points); the taglines say
  "or glow with your music". The user then asked for the README's menu GIF to "show the whole app
  including the disable password and other options" and to be bigger: since then it's the whole
  menu (`LOGOLIGHT_RENDER_MENU`, 582 points tall with Disable Password and Launch at Login
  checked) at scale 4, 680 × 2328, shown 320 wide, with clear corners edged onto GitHub's page
  colours (`page` in `make-media.swift`). The site's pictures are cached for a day under their names (`_headers`),
  so redrawn ones get a new name: `menu-*-120.png` and `og-120.jpg` (the banner at 1200 × 630,
  `sips -z 630 1200 docs/banner.jpg`). The user saw the old pictures until that was done.
  On a phone the hero's scene was taller than the screen (626 points at 1.25 px each), so Safari's
  floating toolbar covered the menu's last items, and the menu sat right of centre (2026-11-10, the
  user: "on the website this is fucked up"). In one column (≤ 959 px) the scene is now only the corner
  around the menu, 237 × 650 points, with `--pt` taken from the small viewport's height (`100svh`,
  less 155 px for the header and the toolbar), so it's seen whole; the pause button sits under the
  menu. Checked in Chromium at phone sizes, not yet on the user's iPhone. The scene's heights and
  the place of the light over the hero's lid come from `--panel-height` (450) in `style.css`: a
  taller panel (the Charging row's 487 points) needs that one number changed, and the 155 px
  checked. The light was still placed for the 413-point panel after the Sound row made it 450, so
  it sat 3.7 points below the logo (the user: "the lighted mac logo moves down"). **Fetch before
  deploying**: a deploy from a checkout behind `origin/main` put an older `style.css` live for a
  few minutes (2026-11-10). `make deploy` now refuses that.
  **1.3.0 shipped 2026-11-10**: build 163 (commit 5c25500, tag `v1.3.0`), asked for as "rename the
  Backlight text with LogoLight and merge all the PRs and make a new release, update ALL the
  graphics for it". It has the Charging light (PR #5), stepping aside for Codeman (PR #6), external
  displays kept told the lid is closed (PR #7, from p3solutions-co, read before merging), and the
  switch at the top called LogoLight, in the menu and in Control Center (the README and site say
  "the LogoLight switch"). Notarized with no issues, on the site and as a GitHub Release. The
  notarized app was only launched for a few seconds and quit; the user didn't try this build first.
  Every picture was drawn again: the banner, the menu GIFs (the whole menu is 619 points tall,
  680 × 2476), the lid clips, the site's menu pictures (850 × 2435, `menu-*-130.png`) and
  `og-130.jpg`. `control-center.png` (`control-center-130.png` on the site) is the user's
  screenshot with arrows and has no script: the word Backlight was replaced in its heading and its
  fourth step, in the system font sized to match (bold 59.9 px, regular 32.1 px, on #0e1014). The
  site has a Charging feature (`tile-yellow`, `#i-bolt`).
  On the MacBook before the release (Codeman closed): `tools/livecheck --charging` twice and the
  full run, all ok but one line. Breathe while "charging" peaked at the brightness (0.265 at 0.5)
  with cycles of 6.31 and 6.29 s, and switching Charging off landed in 1.0 s with no bounce.
  **Codeman's blinker (`codeman-desktop --logo-blink`) drives the logo while LogoLight is quit**: a
  first run with it going read a peak of 1.0 and cycles of 7.5 and 3.8 s. Check for it before
  livecheck. The one line: `sound: beats at 2 Hz` counted 8, 1 and 6 of 10 beats; 1.2.0's code
  counted 7 twice the same evening, so it isn't from this release, and wasn't looked into.
  **1.4.0 shipped 2026-11-20**: build 195 (commit ffb87f5, the merge of PR #10, tag `v1.4.0`), the
  logo's brightness untied from the display's (issue #9), notarized with no issues ("Ready for
  distribution"), on the site and as a GitHub Release. The user tried the ad-hoc build 194 of the
  branch first: "I tested it, seems to work as it should". It was built, notarized and deployed by
  the MacBook's Claude Code session over Remote Control; the zip was then downloaded from the site,
  its sha256 checked against the MacBook's, and released from the Mac mini. Right after a deploy,
  the edge served the old `LogoLight.zip` and `llms.txt` for about a minute.
  Not checked for 1.3.0: PR #7 with the lid closed (its author measured it), the loan with a real
  Codeman, the plug-in wait with a real charger, and the Charging row and the new name in the real
  menu and in Control Center.
- The website deploys with `make deploy` (`scripts/deploy-site.sh`, since 2026-11-22), which runs
  `npx wrangler deploy` in `site/` only once its checks pass: it fetches and refuses a checkout
  behind `origin/main`, a missing `site/public/LogoLight.zip` (it isn't in git, so a Mac that didn't
  make the release has none, and the download would be a 404), a zip that isn't the version the
  page's JSON-LD names, and one that isn't notarized. `make deploy CHECK=1` only checks. The Mac
  mini has 1.4.0's zip there (the GitHub release's, the same file as the site's). Wrangler is logged
  in with the user's Cloudflare account on the MacBook and, since 2026-11-11, on the Mac mini; the Worker
  "logolight" serves logolight.app and www. The user's browser may be on another device, where
  the usual `wrangler login` can't reach its localhost callback and times out after 2 minutes:
  run `npx wrangler login --device` in the background and give the user the link and code it
  prints (5 minutes to approve). For a new
  version: bump `VERSION`, `make dist`, copy the zip to `site/public/LogoLight.zip`, update the
  version and date in the site's JSON-LD (`index.html`) and `llms.txt` and the sitemap's
  `lastmod`, deploy, tag, `gh release create`, then ping IndexNow (below), and run
  `gh workflow run logolight.yml -R Ark0N/homebrew-tap` (or the tap catches up within a day).
  The release notes follow 1.3.1's: they open with "Install it with [Homebrew](https://brew.sh),
  or download `LogoLight-X.Y.Z.zip` below:" and the command in a `sh` block (the user asked for
  it at the top, 2026-11-12), then what changed, then the download paragraph; from the next
  release on, also `brew upgrade --cask logolight` for those who installed it that way.
- **Homebrew** (2026-11-11, the user's choice): `brew install --cask ark0n/tap/logolight`, from
  the public tap `Ark0N/homebrew-tap` (`Casks/logolight.rb`). Its workflow looks for a newer
  LogoLight release daily, points the cask at it, and pushes that only after `brew style`, `brew
  audit` and a real install and `--zap` uninstall pass on a macOS runner; pushes and PRs get the
  same checks. Homebrew 6+ loads a non-official tap only once it's trusted: installing by the full
  name trusts that cask, so the README's line works as it is (the user installed 1.3.1 that way,
  2026-11-12: "brew install works"). The official homebrew-cask needs a
  more notable repo (far more stars when self-submitted); worth trying once LogoLight has them.
  The cask's `zap` removes the sudoers rule (it's not in `uninstall`, whose `delete` runs `sudo`
  even when there's nothing to delete).
- **Promotion on GitHub** (2026-11-11): the repo has 20 topics (GitHub's limit). LogoLight is in
  jaywcjlove/awesome-mac (Menu Bar Tools, PR #4349); serhii-londar/open-source-mac-os-apps PR
  #2026 waits for that list's batch merges. iCHAIT/awesome-macOS takes PRs only from
  collaborators since 2026-10-21 and closed outside suggestions as not planned, so don't retry it.
  gendotnew/macos-apps (100 open PRs, rare merges) and guyzyl/awesome-macos-apps (the owner
  curates it) aren't worth a PR. The repo has no custom social preview yet (Settings, Social
  preview: `docs/banner.jpg` fits, 2400 × 1260 and 300 KB); GitHub has no API for it.
- SEO and AI search: `robots.txt` welcomes every crawler and lists `sitemap.xml`; `llms.txt` is a
  plain-text summary for AI assistants; `index.html` has JSON-LD (the app, and the FAQ, which must
  match the page's). ChatGPT's search leans on Bing's index, so after a deploy that changes the
  page, tell Bing and the other IndexNow engines (the key file is
  `site/public/5ac2b92d275422183e47b25b5e0e0a4d.txt`):
  `curl "https://api.indexnow.org/indexnow?url=https://logolight.app/&key=5ac2b92d275422183e47b25b5e0e0a4d"`.
- `scripts/make-media.swift` makes the README's GIFs (`docs/media/`) and videos (`site/media/`,
  not uploaded: Safari needs Range requests for `<video>`, which static assets don't answer)
  from the live view's renders, with the effects' real timing. Re-run it after tuning effects.
- **The Mac App Store isn't an option** as the app stands. It relies on private API
  (`CoreBrightness`, App Review guideline 2.5.1), and Mac App Store apps must be sandboxed. The
  fallback path runs `defaults` as root through an admin dialog and can install a sudoers rule,
  neither of which is possible in the sandbox. Distribute it directly instead (Developer ID +
  notarization, e.g. GitHub Releases).
- The direct-control path was verified working with the hardened runtime (ad-hoc), with no
  entitlements needed.

## Decisions (the user's call)

- **Bundle ID**: `app.logolight.LogoLight`, after the user's domain, logolight.app (chosen
  2026-11-07, replacing the placeholder `io.github.logolight.LogoLight`; the user's settings were
  copied over with `defaults export`/`import`). Don't change it after the first release: that
  resets the saved preferences and Launch at Login, and orphans placed Control Center controls.
- **License**: MIT (chosen 2026-11-07); the repo went public with the 1.0.0 release. The website is
  in `site/` (Cloudflare Workers static assets, `logolight.app`). Donations go to
  buymeacoffee.com/arkon and never state an amount (the user's rule). On the site, the Apple
  logo appears only inside LogoLight's own renders (the user's choice, given Apple's trademark
  rules).

## Status

See `git log` for history. Done and verified on the MacBook:
- On/off without a password, with fades.
- Effects (Breathe, Pulse, Heartbeat).
- Brightness, including effects peaking at it and turning on at it (`tools/livecheck`).
- Launch at Login.
- The documented-command fallback with the admin dialog, plus the optional sudoers rule.
- The `make install` flow.

The menu's control panel (`Sources/LogoLight/ControlPanel.swift`) was asked for as "nice sliders
so it looks like an iOS app, keep it simple", then specified: "one slider for turn logo off, then
the other sliders get greyed out, when its on then the other sliders are for the different
effects". So "slider" meant iOS-style switches: one for the logo and one per effect (at most one
on), all greyed out while the logo is off, keeping their state. The Brightness slider is the one
real slider, and greys out with them (one 0.22 s fade of their rows, as soon as the switch is
flipped, not when the logo's fade ends). The user then asked for the whole menu to be "much more
narrower", then "a little bit more narrow" and "remove the about logolight option"
and "the Q shortcut it terrible off to the right side". The menu has no About item and no ⌘Q,
whose shortcut column alone would make it 190 points wide. At their request the panel is 170
wide, measured:
- The widest row is Heartbeat's: the text column starts at 40, the label needs 61 (13 pt; 64 with
  Bold Text), then at least 4, the switch 40 and 8 to the card's edge (the tiles' inset), so 153
  (156); plus the 6-point margins, 165 (168). "Backlight" (the user renamed "Apple Logo", and on 2026-11-10 renamed it again, to
  "LogoLight", which fits: the renderer reports no truncated label) needs
  56.5, Breathe 47.5, Pulse 33. The renderer reports no truncated label.
- The menu's own items need 143 ("Launch at Login", "Quit LogoLight"), or 153 with
  "Disable Password", so the panel sets the menu's width.
- The switches are 40 × 24 with a round knob 20 across, about an iOS switch's proportions: the
  user chose them over a regular `NSSwitch`'s size on macOS 27 (54 × 24 with a 32 × 20 capsule
  knob, which would need a 179-point panel).

The panel's order is the user's: the LogoLight switch (then called Backlight) first ("so its much easier to enable,
disable it"), then the live view, then the brightness slider (its own card), then the effects.
The live view is drawn as the lid of this MacBook Pro in its real proportions and
its own finish, space black or silver (`MacFinish`, read from the device tree's `housing-color` and
Launch Services' device types). They also asked for a live view "so fully synced up": `LogoPreview` shows
`LogoController.liveGlow`, read from the hardware on each frame (a display link, at 60 Hz) while
the menu is open. With the menu closed, only a 10 s refresh runs, which keeps the menu bar icon in
step with changes made elsewhere (every second while the menu is open).

The user also reported "the keyboard is glowing at the same time". The fix keeps the keyboard
steady, on the assumption that this was unwanted; they weren't asked. If they like it, it could
become an option.

Seen working in the real menu: the effect switches and the slider (the user's saved settings
changed).

**Checked on the MacBook with `tools/livecheck`** (2026-11-07, build 87; not yet watched by eye):
- A level in between is eased onto with a few short fades instead of a fade cut short at
  speed (docs/corebrightnessd.md, "Easing onto a level"): the slider, turning on at a brightness,
  a wake or launch, and effect peaks, whose hold is shortened to make up for it. Five slider
  clicks each took 0.35–0.42 s, slowed to 7–19% of their top speed in the last 60 ms, went back
  0.000 and ended within 0.002 of the level. The keyboard's duty dipped by 0.02–0.03 from about
  0.15 during each; whether that shows is for the eye.
- A drag ends at its level; a relaunch after a level held going up goes straight to the saved
  level with no bump; turning on with Pulse chosen rises steadily from dark; a wake handled
  through `scheduleWake` keeps the level; Pulse, Heartbeat and Breathe peak at the brightness
  (Heartbeat 0.007 above it).

**Changed since the last look by eye** (watch the logo):
- The landings above: that each slows to a stop and the keyboard doesn't visibly dim.
- The time a peak's easing takes is taken from the holds after it, so effects keep their cycle
  length; Heartbeat's rest gets shorter by about 0.26 s at brightness 0.5, since its holds after
  the beats are too short. Ask the user whether that rhythm looks right, or whether its beats
  should stay sharp instead.
- Effects have longer rises than falls (starting values in `LogoEffect.cycle`, to tune by eye),
  and turning on with an effect starts it with a rise from dark instead of a separate fade in.
- Nudging the slider at the top and back should end at normal full brightness (livecheck only
  goes back to 1 from a level in between). A followed target missed by more than 0.02 gets a
  new fade, and a fade cancelled as its sleep returns writes nothing more.
- Choosing None, a wake and launch fade over 0.8 s instead of 0.25 s. Sleeps have a 2 ms
  tolerance, and App Nap is held off while animating.
- Without direct control, the first admin dialog also installs the sudoers rule, in one script
  (the install, quietly, then the command), and says so in its prompt; the user asked for the
  password to be needed only once, by default. The menu item is now **Disable Password**.
  Unchecking it sets the app's `KeepsPassword` default, so the rule isn't installed again. To try
  it on the MacBook, the controller has to be given no emitter, since corebrightnessd normally
  takes every change.

**Changed since the last look at the real menu** (drawn offscreen only; open the menu with
`LOGOLIGHT_OPEN_MENU` when the user isn't working):
- The switches' knob can also be dragged. Check that they're blue on the very first frame, and
  that a drag works inside the menu.
- The menu opens on mouse-down. Check a quick click, press-drag-release onto an item, and that
  Option-click toggles the logo without the menu flashing.
- After a flip, the switch stays usable and the rows grey out or come back at once. Flip
  quickly back and forth during a fade: only the last flip should be applied after it, and
  on-off-on shouldn't blink the logo (`tools/livecheck` can't flip the panel's switch).
- A password dialog or an error alert closes the menu first, including when corebrightnessd
  rejects a direct switch and it falls back to the dialog (`willPromptForPassword`). Without
  direct control, a flip that `sudo` makes (the rule is installed) leaves the menu open, with the
  switch disabled until it's done.
- `pkill LogoLight` now quits cleanly (the logo returns to normal), and the make targets wait
  for it to exit before opening the new build. One that's blocked (a password dialog is open)
  can't take the signal until it's answered, so after 2 s they kill it instead (checked with a
  stand-in process only).
- Closing the lid with an external display attached pauses an effect, and opening it resumes
  it; connecting an external display with the lid open changes nothing, also after a sleep and
  wake during which a display was unplugged.

**The Control Center control** (2026-11-07, build 88): built, registered (`pluginkit -mAvvv -p
com.apple.widgetkit-extension` lists `app.logolight.LogoLight.Controls`), and its port checked
against the installed app with a small client built from `ControlLink.swift`: state, off and on
were answered in 2-3 ms, and the logo followed. A sandboxed test client could look the port up
with the entitlement and couldn't without it. Not yet seen by the user: the control in Control
Center's Edit Controls (under LogoLight, "Backlight"), a tap, and the control following the
menu's switch. Update: the user placed Backlight and tapped it; the log shows
`SetBacklightIntent.perform()` running in the extension and the logo turned off. After review: sends are serialized in
the extension (CF shares one remote port per name, and an invalidate lost other callers'
answers), a request that reached the app but wasn't answered isn't sent again (the app may be
showing the password dialog), a request for the state the switch already shows does nothing
(it used to fade the logo out and in), and a tap the fallback path drops while busy fails as "busy".
The app has an icon (`scripts/make-icon.swift`, also put in an asset catalog by `build-app.sh`
when Xcode's actool is there). It has no Apple logo, which Apple doesn't allow in icons. On the
user's Mac, Control Center's gallery kept showing the generic app icon (a grey grid on macOS 26+)
that macOS drew while the app had none: restarting ControlCenter and chronod, re-registering,
new versions, the real SDK and a reboot didn't help. A copy under a fresh bundle ID showed the
icon at once, so new installs are fine. What fixed it was clearing the system icon cache
(`sudo rm -rf /Library/Caches/com.apple.iconservices.store`, then restart), done by the user.
Gallery entries also stuck: chronod only adds or updates a control's kinds, so removed controls
stayed listed until the extension was unregistered (`pluginkit -r`, `lsregister -u`) and
registered again. chronod logs "purging instead because we shouldn't cache it ... isApple? false"
for this extension, as it did for every ad-hoc and Developer ID probe; that may only mean it
fetches the control's description when the gallery is opened.

**The battery indicator** (asked for on Reddit: "if its bright you have a full battery and it slowly
dims as your battery runs out"): a Battery switch under the brightness slider, in its card. While
it's on, the brightness is the battery's charge (100% is normal brightness, handed back to the
system), the slider greys out and shows it, and effects peak at it. The slider's own value is kept
(`LogoController.chosenBrightness`, saved as before) for when it's turned off; the switch is saved
as `FollowsBattery`. The charge comes from IOKit's power sources (`Battery.charge()`), re-read on
`kIOPSNotifyAnyPowerSource` (public; it fires about once a minute here, the percent-only one is
private), on a wake, and at launch, and only while the switch is on. A charge change is eased onto
like a slider click. Checked with `tools/livecheck` (2026-11-08, a stand-in charge stepped 70% →
69% → 40%, Pulse at 40%, off, 100%): every landing within 0.002, smooth, no bounce. Not yet seen
in the real menu, or followed through a real discharge.

**The charging light** (2026-11-09, asked for as "pulse when it's asleep or being charged, like the
sleep light of the old days"; branch `breathe-while-charging`): a Charging switch under Battery, in
the brightness card, saved as `BreathesWhileCharging`, off by default. While it's on and the battery
is charging (`Battery.powerState()`, IOKit's `Is Charging`: false on power when the battery is full
or held at a limit such as Optimized Battery Charging's 80%), Breathe plays in place of the chosen
effect (`LogoAnimator.standInEffect`), peaking at the brightness (or the charge, with Battery on).
The chosen effect keeps its value and its switch, and comes back when charging stops. Choosing an
effect while it breathes doesn't restart the breathing; a Morse message carries on and the breathing
follows it. It stands in for Sound too: the tap stops while it breathes and starts again after, so
Sound chosen for the first time while it breathes asks for its permission (or shows its alert) only
when charging stops. Charging is read only while the switch is on: on `kIOPSNotifyAnyPowerSource` (which also
fires on plugging in and unplugging), on a wake, and at launch. **It starts at the plug-in**: on the
MacBook, macOS said "AC attached; not charging" for about a minute after the charger went in
(`pmset -g batt` every second: plugged in at 18:31:33, "charging" by 18:32:38), so the light started
late, and the user asked for it to breathe "as soon as its plugged in and the battery is not at 100%
... until it really notices that its not charging". A plug-in with the battery not full now starts it
at once (`isAwaitingCharge`), until charging starts (it carries on, without a restart), the Mac is
unplugged, the battery is full, or 2 minutes pass (`chargingStartWait`; a battery still not charging
is taken to be held at a limit). Only a plug-in that's seen starts it, not a launch or the switch
turned on while plugged in. That wait uses its own injected timer (`wait`; `FakeTimer` in the tests),
since `FakeClock`'s sleeps return at once and move the logo's clock. **The asleep half isn't possible**:
nothing runs while the Mac sleeps, and corebrightnessd darkens the logo with the display
(WillSleep/DidSleep give a target of 0, and `bklb-backlight@0` reads `enabled = No`). A display
asleep with the Mac awake might be lit by telling the logo's module `DisplayPowerStateEvent` =
DidWake, as `ClamshellUpdate` is overridden for the lid, but on a laptop the Mac usually sleeps soon
after its display does, and the display-ready gate would hold back every rise from dark. Not tried
for the charging light; done for a signal's blinking ("Blinking with the logo off, or every display
asleep" below).
The row makes the panel 487 points tall (450 before); the pictures were drawn again for 1.3.0.
Built and tested on the Mac mini (256 tests; the panel drawn offscreen, no truncated labels). On the
MacBook, the user saw it breathe slowly with a real charger (a debug build of the branch, before the
plug-in wait), late as above. `tools/livecheck --charging` (a stand-in for charging) passed there on 2026-11-10, before 1.3.0
(see the release's note above). **Not yet seen:** the plug-in wait with a real charger.

**Lit with Lid Closed** (2026-11-08, asked for on Reddit): a menu item, off by default and saved as
`LightsWithLidClosed`, with a second line, "External display only" (`NSMenuItem.subtitle`, macOS
14.4+; 163 points at most, and `NSMenu` measured the menu still 170 wide). The user closed the lid
without an external display, where the Mac sleeps and the logo goes dark with it, and took that
for the option not working; it was out of the menu (1.1.0 shipped without it) until the user asked
for it back, explained in short words that don't widen the menu. With the lid closed and an external display, the logo is told the lid is
open and the keyboard that it's closed (docs/corebrightnessd.md, "The lid"). The app handles the
built-in display going away as a sleep, then a wake a second later, once `CBClamshellState`
shows the daemon has handled the lid; with the option off, that wake darkens a held level, which
the daemon alone left lit (it did before this, too). "Lit with Lid Closed" needs 158 points, so
the menu stays 170 wide. Checked on the MacBook with `tools/livecheck --lid`, the lid really
closed (second run, all ok): with the option off the held logo went dark; with it on it
relit at 0.5, two landings eased on (11% and 10% of top speed at the stop, no bounce), Pulse kept
its cycle (2.16–2.17 s), Heartbeat, off and on, the option off and on, a quit (dark) and a
relaunch (lit) all worked, and the keyboard stayed at 0 throughout and relit when the lid opened.
Not yet seen: the menu item in the real menu, the app's own screen-change handling (livecheck
calls the same controller methods), the logo by eye, and whether the external display changes
when the logo is lit this way.

**Lit with Lid Closed on power, with no display** (2026-11-10, after 1.3.0; the user: "when I close
the lid, while charging for example it still does not glow, still not working try to fix that"). The
user closes the lid with no external display, where the Mac sleeps. `tools/probes/lidawake` (the
user closed the lid for it) showed that kept awake, the Mac lights the logo with the same lid
override (docs/corebrightnessd.md, "The lid"). So while the option and the logo are on and the Mac
is plugged in, the app turns lid sleep off (`LidSleepBlocker`, updated in `updateMenu`): the root
domain's `kPMSetClamshellSleepState`, with `PreventSystemSleep` and `PreventUserIdleSystemSleep`
assertions, the three the probe held. A first build held `PreventSystemSleep` alone: the Mac then
went into a dark wake when the lid closed ("Entering DarkWake state due to 'Clamshell Sleep'" in
`pmset -g log`) and the logo stayed dark; the user: "I closed the lid, its not working...". The
kernel keeps the setting after the process is gone, so the app starts a guard (`LogoLight
--lid-guard <pid>`, the same binary) that turns lid sleep back on when the app exits, however it
ends; killing the app with SIGKILL made the guard exit (that it had reset the setting can't be read
back). The assertions also hold off idle sleep on power while the option is on, which the user
wasn't asked about. Unplugged, it's all released (a Mac in a bag sleeps). `LidObserver` (the root domain's clamshell notification) tells the app the lid moved,
since the built-in display stays online and awake to CoreGraphics; `SystemHardware` counts it as
off while the lid is closed, and `canLight` allows a closed lid with no display connected. The
item's second line is "On power or a display" (160 points). The app logs lid events (`log show
--predicate 'subsystem == "app.logolight.LogoLight"'`). Codeman's own keep-awake (`keepAwake.lid`
in its `desktop.json`) does the same job while Codeman runs. 273 tests pass; an ad-hoc build is
installed on the MacBook and holds the assertions. The probe's last step once left the logo dark
with the lid open (docs/corebrightnessd.md: a client's DidSleep), which the user saw as "no logo on
at all now". **Not yet seen:** the app itself with the lid
really closed (**seen by the user on 2026-11-10 with the second build: "finally its working"**, and
**1.3.1 shipped the same day**: build 169, commit e859ecd, tag `v1.3.1`, notarized with no issues, on
the site and as a GitHub Release, and installed on the MacBook; the README, site and `llms.txt` say
"on power or with an external display", and the README's menu GIFs were drawn again for the item's
second line). Still not seen: the lid opening again, unplugging with the lid closed, and
whether `screensDidSleep` arrives there.

**Lid sleep didn't stay off** (issue #11, momorious, 2026-11-21: with 1.3.1 and 1.4.0 the light went
off at a closed lid on power "until setting gets disabled and re-enabled", and again "the next
time"; the user, 2026-11-24: "take care of that"). The kernel has one bit for lid sleep, and it's
powerd's: powerd turns lid sleep off before the Mac sleeps and back on 5 s after every wake, by what
it wrote last, and the app wrote the bit once (docs/corebrightnessd.md, "Lid sleep"; read from
xnu's and powerd's sources; powerd's own way of keeping lid sleep off for a process, an assertion
with `kIOPMAssertionAppliesOnLidClose`, needs an Apple entitlement). `LidSleepBlocker` moved to LogoLightCore
(`LidSleep.swift`, tests in `LidSleepTests.swift` against `FakePowerManagement`, a fake kernel and
powerd). It writes the bit again on every menu update, every 2 s while it holds, when the lid moves
or a display comes or goes, and after a wake, when it takes its assertions anew first so powerd's
write comes before its own. It also no longer turns lid sleep back on while an external display is
connected: powerd has it off then with the same bit, for clamshell mode, and by the sources 1.3.1
and 1.4.0 put a Mac with its lid closed in front of a display to sleep when the logo or the option
was switched off or the app quit (not reported, not tried). The app logs "lid sleep was back on
while keeping awake" when the kernel says so at a lid event. PR #12 (branch `lid-sleep-kept-off`),
301 tests, merged 2026-11-25 (4a5a26f) at the user's word ("merge the PR and make a new release"),
with its checks still open.
**Not checked on the MacBook** (its session was offline on 2026-11-24 and 25): on the Mac mini, which has
no lid, the real assertions, kernel call and guard were run once from a scratch program. To check:
install the build, sleep the Mac from the Apple menu, wake it, wait 10 s, then close the lid on
power with no display (the logo should stay lit, where 1.4.0 goes dark); and with an external
display and the lid closed, switch the logo off and on and quit LogoLight (the Mac should stay
awake). An executable that uses `SystemLidSleep` has to hand `--lid-guard` to `LidSleep.runGuard`
first thing, as the app's `main.swift` does: the guard is the same executable, and a scratch program
that didn't started itself over and over. Not looked at: plugged in while asleep behind a closed
lid, the app starts holding in a dark wake, where the Mac would then stay, logo dark (read from the
code).
**1.4.1, the release with this fix, isn't out** (2026-11-25): nothing could make the notarized build.
The MacBook's session was offline (the user was travelling with the MacBook), and on the Mac mini
the login keychain can't be used from a Codeman session ("User interaction is not allowed"), so
neither the Developer ID nor a notarytool profile. The version bump waits on the branch
`release-1.4.1`, one commit on `main` ("Make it 1.4.1": the README's download links, `build-app.sh`,
the site's JSON-LD, `llms.txt`, the sitemap). It's kept off `main` until the zip exists: the README
links `releases/latest/download/LogoLight-1.4.1.zip`, a 404 while the latest release is 1.4.0. To
finish, on the MacBook: check out that branch on top of `main`, set its two dates (2026-11-25) to
the day, do the two checks above, `make dist`, then go on as "For a new version" says, fast-forward
`main` to the commit that was built. The notes are written, in a draft release on GitHub (`v1.4.1`,
unpublished, so there's no tag yet; `gh release view v1.4.1`): upload the zip to it (`gh release
upload v1.4.1 dist/LogoLight-1.4.1.zip`) and publish it with `gh release edit v1.4.1 --draft=false
--target main`, which makes the tag.

**Morse code** (PR #1 from johnseth97, 2026-11-07, built on a Mac without the logo; merged
2026-11-08): `MorseCode` (LogoLightCore) turns a message into
`FadeStep`s with standard timing (dot 1 unit, dash 3, gaps 1/3/7, unit 0.2 s = 6 wpm), and
`LogoAnimator.startMorse` plays them once or in a loop, in place of the effect, which comes back
afterwards. Morse always flashes at full brightness: easing onto a level in between takes ≥ 0.15 s
(`land`), which would smear dots. Edges are 0.04 s fades. Tests (`MorseTests.swift`) measure the
flashes in the fake's 1 ms trace. Choosing an effect stops a message; turning the logo off or a
display sleep drops a message sent once and pauses a loop. The panel has a MORSE CODE card: a field,
play (`play.fill`, `stop.fill` while a message is sent) and a loop switch (`repeat`, accent-filled
when on, saved as `MorseLoops`; flipping it while a message is sent changes whether it carries on
after this pass, without restarting it). Loop was first a second play button that looped at once;
the user pressed loop and then play, as in a music player, and play (once) replaced the loop
after one pass, so it's a switch now (2026-11-08). On the MacBook
(`tools/livecheck --morse`, 2026-11-08) the first run cut dots short, one to 34 ms: a rise from
dark waits for corebrightnessd's display-ready gate (a frame from the display), 0–0.17 s with an
idle screen, and the flash was timed from the write. Morse now times each flash from when the logo
starts to rise (`timedFade(… waitingForRise:)`) and keeps every hold, so a held-back rise only
lengthens the gap before it; the fake can hold rises back (`FakeDaemon.riseDelay`). Two runs since:
flashes within 0.017 s of their length, gaps inside a letter 1.05–1.62 units and between letters
3.05–3.29, the keyboard's duty down by at most 0.007. A later run, with nothing changing on screen,
had rises held back the full 0.5 s, so the app now has the display show a frame at each rise from
dark (`onRiseFromDark`: the menu bar icon's opacity goes between 1 and 0.99, which can't be
seen); with that, a looping SOS's gaps stayed within 0.17 units of their length. Effects get it
too. Not yet watched by eye. Typing in the field inside the open menu was checked by the PR's
author (2026-11-07, with `LOGOLIGHT_SIMULATE=1`) and works.
`LOGOLIGHT_SIMULATE=1` (debug) runs the app against `SimulatedEmitterService`, a wall-clock
stand-in for corebrightnessd, so the live view can be watched on any Mac.

**Sound** (2026-11-09, asked for as "sync up the sound that is playing with the lighting"): a
fourth effect switch, "Sound", under Heartbeat in the EFFECTS card (`LogoEffect.sound`, saved as
the effect like the others, peaking at the brightness, paused and resumed with them). The sound
comes from a Core Audio process tap on every app's output (`SystemAudioLevel`, macOS 14.2+; the
row is hidden where `SystemSound.source()` is nil), metered by `LoudnessMeter` (fast-release
envelope against a slowly falling ceiling, 24 dB range, silence below -60 dBFS), and the logo
follows it through `SoundFollower` and `LightEmitter.move`/`holdNow` (docs/corebrightnessd.md,
"Following the sound"): a rise runs until the logo catches the sound, a fall until it drops to it
or to dark, a steady level is held once. The level is `peak × loudness²`. If the tap can't start
(`SoundError`), the effect is dropped, `onSoundFailed` runs, and the app shows an alert that can
open the System Audio Recording Only pane; `Resources/Info.plist` has
`NSAudioCaptureUsageDescription`. Checked on the MacBook with `tools/livecheck --sound` (beats at
2 Hz all peaked, the keyboard didn't dim) and `--hear` (the tap heard a system sound, also from a
hardened-runtime binary with no entitlements, with no permission prompt from Terminal). Not yet
seen: the permission prompt from the app itself (and whether a denial makes the tap fail, which
the alert covers, or deliver silence, which would just leave the logo dark), the logo by eye with
real music, the Sound row in the real menu, and the cost of the 33 Hz polling on battery. The
panel renders show the row fits (no truncated label).

**Lending the logo to Codeman** (2026-11-09, asked for by the user, who also makes Codeman): Codeman's
Mac app blinks the logo with what its AI agents are doing, through the same `DisplayLogicalState`
fades, and declined to while a process named LogoLight ran, so the two never fought. Now LogoLight
steps aside instead: `CodemanLoan` (the contract, also kept in Codeman's
`packages/desktop/src/logo.rs`) reads `~/Library/Application Support/Codeman/logo-fade`, which holds
the blinker's process ID while it moves the logo; `LoanWatcher` looks every second and calls
`LogoController.lend()` / `takeBack()`, taking it back only after the logo has been free for 1.5 s,
since Codeman puts the logo back to normal for a moment between blinks. While lent, `isDisplayAwake`
reads false, so every path that starts an effect or a fade only records the choice; a sleep, a wake,
a launch and a quit write nothing; switching the logo off changes only the setting, with no fade,
and Codeman stops when it sees that. `LogoLightStepsAsideForCodeman` (an integer, 1) in
`Resources/Info.plist` is how Codeman tells this LogoLight from an older one, which it still leaves
the logo to. Codeman waits longer than the watcher's interval after writing the file before it
first moves the logo. Tests: `LoanTests.swift` (244 passed on the Mac mini; four of them fail when
lending doesn't pause or gate the writes). **Not checked on the MacBook**: no `tools/livecheck` run,
and the handover with a real Codeman needs the Codeman side, which isn't released yet. Not decided:
whether the menu should say that Codeman has the logo (the live view already shows its blinking).

**The display's brightness** (2026-11-16, issue #9 from transkatgirl, "Allow logo brightness to be
adjusted independently from display brightness"; the user: "take care of that nd make a new
relase"; branch `display-brightness`, draft PR #10): corebrightnessd lights the logo with
`AppliedNits × Factor`, and `AppliedNits` is the display's nits through `LEPWMBrightnessNitsMapping`,
so a level below 100% dimmed with the display. The first version only raised the level by
`MaxNitsRestriction / AppliedNits` (`LightEmitter.displayHeadroom`); on the MacBook
(`tools/livecheck --display`, a 5 lux room) it held the light where it could, but was fully lit and
still too dim at display 0.40 and below, and strayed on each display change (0.08 → 0.60 lit it to
3 times its light for 1.1 s), since `AppliedNits` ramps over about 0.75 s. The user: "its not 100
working like this". `tools/probes/flatmapping` then showed that a flat mapping, taken at the next
change of the display's nits (even of one; auto-brightness, which is on there, makes them), keeps
`AppliedNits` at the room's maximum at any display brightness: the logo's duty was the same at
display 1.00, 0.30, 0.10 and 0.60 (docs/corebrightnessd.md, "Brightness mappings"). So the app
writes the flat mapping at launch (`LogoController.untieBrightnessFromDisplay()`), saves the
display's own in its preferences (`DisplayBrightnessMapping`, `DefaultsMappingStore`), writes it back
when it quits (`restoreNormalLighting()`), and writes the flat one again if it's lost (every 10 s,
`keepBrightnessUntied()`, and at a wake). The user chose (a): 100% is as bright as macOS makes it
with the display at full, so anyone at 100% gets a brighter logo than before when the display isn't
at full (also those who only switch it on and off), over (b), 100% as the system's own (with the
display down, 99% would be far brighter than 100%). Asked first, the user had chosen it "for
everyone, with no new switch", so the menu and the pictures are unchanged. A mapping is taken only
at a change of the display's nits, and a first version raised the level by the headroom until then;
when the mapping was taken, `AppliedNits` jumped to the maximum within 0.1 s and the logo flashed to
2.6 times its light for half a second. `flatmapping --nudge` showed that writing the display's
brightness back as it is (`DisplayBrightness.rewrite()`, DisplayServices) makes corebrightnessd take a
mapping at once, without the display changing, so the app does that after writing either mapping,
and the headroom is gone (until a mapping is taken, with the display asleep or the logo lent, the
logo dims with the display as before). **Checked on the MacBook** (2026-11-20, 4ba9ab4, through the
MacBook's Claude Code session, see "Which Mac"): `tools/livecheck --display` untied with the display at
0.5 in 0.03 s with the light straight at its level (+0%), held the duty at every display step from
1.00 to 0.08 with no stray, 100% gave the same light at display 0.30 as at full, and quitting put the
display's own mapping in effect at once; the full run was all ok but one landing (0.21 → 0.5 slowed
to 36% of its top speed, ABRUPT; 10% in the run before, and fades are main's code). Pulse's LED duty
read up to 35% over its level once, on the first Pulse after the display steps (display at full,
where both mappings give the same `AppliedNits`), with the `Factor` exactly at the level; not from
this change, not looked into. With the keyboard lit, landings dipped it by 0.01-0.04 and Pulse by
up to 0.05 (from about 0.19). 282 tests pass. The app itself (`make install`, ad-hoc build 194) had
the flat mapping in effect 3 s after launch and the display's own in effect 3 s after a quit, with the
display's brightness unchanged. **Shipped in 1.4.0** (2026-11-20); its notes say the logo no longer
dims with the display, and to lower the slider if it's now too bright.

**Blinking for ZCode** (2026-12-06; the one-byte signal and the single session it describes were
replaced the same day by the next paragraph. Asked for as "zcode（你）结束会话或者需要等待用户选择的时候，
macbook 的灯，闪烁。当macbook 合上盖子也可以"): `AgentSignal` (LogoLightCore) is what an AI agent is
doing. `working`: it has started on a request; nothing blinks, and the Mac is kept awake behind a
closed lid on power, so the logo can blink later. `waiting`: it's waiting for you (a question, a
choice, a permission); two flashes 0.13 s long, 0.3 s apart, then 1.1 s dark, at full brightness,
until the agent is `working` again or 5 min have passed. `done`: it has finished; three flashes
0.14 s long, 0.35 s apart, then 1 s dark, for 20 s. `LogoController.signal(_:)` shows them through
`LogoAnimator.signal`, a stand-in like a Morse message (`play(…, repeats: true)`, each flash timed
from its rise), and the chosen effect or brightness comes back after. A signal reaches the app over
`ControlLink`'s port (`.signal`, one byte of data; `ControlLinkServer.onSignal`), sent by the app's
own executable: `LogoLight --signal working|waiting|done` (`AgentSignal.exitStatus(for:)`, the first
thing `main.swift` looks for, as the lid guard is). It prints nothing and exits 0 when the app isn't
running, so a hook doesn't fail for that; a wrong name prints a usage line and exits 64. ZCode's hooks
were in `~/.zcode/cli/config.json` (created 2026-12-06 with `hooks.enabled: true`, and taken out again
the same day once the plugin was in: the next paragraph):
`UserPromptSubmit`, `PostToolUse` and `PostToolUseFailure` send `working`, `Stop` sends `done`,
`PermissionRequest` and `PreToolUse` for `AskUserQuestion|ExitPlanMode` send `waiting`. ZCode has no
hook for a session being closed and no `Notification` hook, so "done" is the end of each response.
With the lid closed, a signal has the logo told the lid is open, as Lit with Lid Closed does
(`updateLidOverride()` goes by `agentSignal` too), and darkens it again after, if that option is off.
While `keepsAwakeForAgents` (an hour from `working`, a minute past the end of a blink) the app holds
the lid's keep-awake (`updateSleepBlocker()`); its assertions also hold off idle sleep meanwhile, with
the lid open too. Nothing showed with the logo off, lent to Codeman, being switched, or the display
asleep: a signal that couldn't show was forgotten (the first two are dealt with since: "Blinking
with the logo off, or every display asleep" below). Choosing an effect or playing Morse ends a blink; a
sleep, a loan, the switch and quitting end it without resuming anything. Tests in
`AgentSignalTests.swift` (327 on the MacBook). **Checked on the MacBook with the lid really closed**
(clamshell, external display): `tools/livecheck --signal` gave 37 checks, 0 failed (the second run,
display awake): three and two flashes a group, 0.12–0.15 s and 0.10–0.11 s (planned 0.14 and 0.12),
peaks 1.000, back at the brightness (0.265), Pulse back; with the option off, dark, then lit and
blinking behind the closed lid, then dark, the keyboard at 0.000 throughout. The first run had one
line OFF: with the external display asleep at the start, the first flash after the override lasted
0.19–0.21 s (the display-ready gate; livecheck has no `onRiseFromDark`), so the check now leaves the
first flash out and prints it. The installed app, asked by hand: `done` blinked for 20 s and came
back to the brightness (the LED's duty 166‰, flashes, 166‰), `waiting` blinked and `working` ended
it; the helper takes 10 ms and starts no second app. **A hook was seen firing** (2026-12-06 02:51, in a
throwaway session the user agreed to, since the session that wrote the config had started without it:
ZCode's log said `configSourceUser: false`, and it never picked the file up. A new session loads it,
`configSourceUser: true`): `UserPromptSubmit` reached the app as `working` and `Stop` as `done` 2.1 s
later, and the logo blinked behind the closed lid and was back at its duty. Still untried from ZCode:
the `waiting` hooks (`AskUserQuestion`, `ExitPlanMode`, `PermissionRequest`), whether a subagent's end
fires `Stop` (it would blink "done" mid-turn; a matcher on the response preview would tell them apart),
whether `PermissionRequest` fires for every prompt, and whether stderr from a hook is shown. Also not
checked: the blink with the lid closed and no display (the fakes only), the keep-awake with the option
off (the user has it on), and the live view showing a blink. The menu says nothing about it (as for
Codeman). The site's tiles, `llms.txt` and the pictures wait for the release. **The MacBook has no
Xcode any more**, so `build-app.sh` leaves the Control Center control out: the build installed on
2026-12-06 (ad-hoc, "1.4.0", build 1, as the folder isn't a git checkout) kept it by copying
`LogoLightControls.appex` from the installed release in before the signing step. Its Developer ID
signature is untouched, `codesign --verify --deep --strict` passes and `pluginkit` lists it at the new
path; whether it still works in Control Center wasn't seen. The release it replaced is
`build/LogoLight-1.4.0-release.zip` (`ditto -c -k --keepParent`; `ditto -x -k` puts it back; a zip, not
a bundle, so LaunchServices doesn't list a second LogoLight). A next `make app` without Xcode drops the
control again: copy it from `/Applications/LogoLight.app/Contents/PlugIns/` the same way.

**One interface for every agent, and plugins** (2026-12-06, asked for as "抽象出来一个统一的函数？
接口？zcode 单独的一个组件分离出来成插件；因为我后面想把 pi-agent 也增加这个插件，相同的效果"):
the interface is the app's command line, `LogoLight --signal working|waiting|done|gone [--agent name]
[--session id]` (`AgentSignal.exitStatus(for:)`). A message is JSON over the Mach port
(`AgentSignal.Message`: `signal`, `agent`, `session`; `ControlLink.swift` still passes only data).
`LogoController.signal(_:from:)` keeps `agentSessions`, one entry per agent's session with its own
timer: `working` holds the Mac awake an hour, `waiting` and `done` blink for their limit and are owed
`agentGrace` after, and `gone` removes the entry at once, unless it said `done` (it's left to blink:
`pi -p` says `done` and exits right after). What shows is the most urgent asked for between the
sessions: one waiting for you before one that's done, and a session that's back to `working` ends
only its own blinking (`refreshAgentSignal()`). A signal that can't show marks its sessions' entries
as no longer blinking (forgotten, as before), and so do a sleep, a loan, the switch, an effect or
Morse chosen (`endBlinking()`, `dismissAgentSignals()`). A name that's empty counts as none: `--agent`
is `agent` then and `--session` `""`, and all such signals are one session. `plugins/` has the
interface's README and the plugins. `zcode/` is a local marketplace (`logolight-local`) with the
plugin `logolight/`: `.zcode-plugin/plugin.json`, and `hooks/hooks.json` with six hooks, each
`/bin/sh ${CLAUDE_PLUGIN_ROOT}/logolight-agent SIGNAL --agent zcode --session ${CLAUDE_SESSION_ID}`
(`type: process`, `timeoutMs` 2000). The launcher finds the app in `$LOGOLIGHT_APP` (set, it's the
only place looked), `/Applications` and `~/Applications`, and is quiet and exits 0 without it.
`pi/` is a pi package (`package.json` with `pi.extensions`, `extensions/logolight.ts`): `agent_start`
and `turn_start` send `working` (each turn keeps the Mac awake from then), `ui_prompt_start`
`waiting`, `ui_prompt_end` `working`, or `gone` when pi is idle, `agent_settled` `done`,
`session_shutdown` `gone`, and `session_start` `working` if a run is under way. pi has no built-in
permission prompt: every prompt is an extension's `ctx.ui` call, which those events wrap. The
extension finds the app itself, as the launcher does: an extension can't learn its own directory
(`import.meta.url` is a data: URL under jiti 2.7 and `__dirname` only a jiti internal). It sends one
signal at a time, each once the one before returned. **A race, found on the MacBook and fixed:** with
`turn_end` for `working`, it and `agent_settled`'s `done` were two processes started 2 ms apart, and
once `done` reached the app first: the `working` behind it ended the blink. Now `turn_start`, and the
queue. `PluginTests.swift` (6) checks the manifests, the hooks, that the three plugin versions equal
`scripts/build-app.sh`'s default, and the launcher against a stand-in app; 343 tests in all.
**Checked on the MacBook with the lid closed**, on the installed build (ad-hoc, 1.4.0, build 1, the
control carried over again as below): `tools/livecheck --signal` 37 checks, 0 failed; the helper and
the launcher (`done --agent test --session 1`, log: `done from test, session 1`); two sessions, one
`waiting` and one `working`: the blink went on, and `gone` for the first ended it (LED back at 180‰);
`done` then `gone` at once: still blinking; pi in print mode (`working`, `done`, `gone`: three-flash
groups for 20 s after pi had exited); pi over RPC with a gate extension, against timestamps: a
permission prompt (two-flash groups until answered, then the brightness), `done` (three flashes until
an idle question 1 s later), the question (two flashes, then `gone` and the brightness), `gone` at
the exit. **Installed by the user at 04:04 on 2026-12-06**, both. ZCode has `logolight@logolight-local` 1.4.0
in `~/.zcode/cli/plugins/installed_plugins.json` (scope user), installed at
`~/.zcode/cli/plugins/cache/logolight-local/logolight/1.4.0`: byte-identical to the repository, the
launcher still executable there. The market is in `known_marketplaces.json` as a directory source,
and `~/.zcode/cli/config.json` has it under `plugins.enabledPlugins`; that file's `hooks` block, which
held nothing else, was removed at 04:15. pi has `../../Downloads/LogoLight-main/plugins/pi` in
`~/.pi/agent/settings.json` (`pi list` shows the path), so it loads from the repository and follows
edits there. **Seen:** a session resumed after the install (sess_3463a885…) resolved 6 hooks and 12
enabled plugins (before: 0 and 11); the installed hook, called by hand as ZCode calls it
(`/bin/sh <install path>/logolight-agent done --agent zcode --session sess_…`), reached the app; and
the user's own pi run at 04:07 (`working`, `working`, `done`) came from the installed package. **Read
in ZCode's own code** (`zcode.cjs` in the app, 0.18.3): a `process` hook runs with its `command` and
each of its `args` through one template expansion (`CLAUDE_SESSION_ID`, and `CLAUDE_PLUGIN_ROOT` for
a plugin's hook), and the hook schema is strict: `type`, `command`, `args`, `timeoutMs`, `async`,
`shell`, `timeout`, `statusMessage`. **A diagnostic, and its fix:** the manifest named
`hooks/hooks.json`, which ZCode loads by itself from that place, and then warns that the manifest's
copy is ignored (`plugin_hook_invalid`, "Duplicate plugin hooks file ignored"). That was the one
diagnostic of the session above. The key is gone from the manifest, as in the official plugins; the
installed copy keeps it, harmlessly, until the plugin is updated, and the version wasn't bumped for
it (it follows the app's). **Seen firing in a real session** (04:18, in a throwaway session the user agreed to, sess_d4545b42…: the
session doing this work had started at 02:07, before any hooks existed, `configSourceUser: false`, so
it has none). ZCode resolved 6 hooks. `UserPromptSubmit` reached the app 10 ms into its
`user_prompt_hooks` phase as `working`, with the session's id, and `Stop` as `done` 3.1 s later. A
second prompt asking for `AskUserQuestion` gave `working`, then `waiting` twice 19 ms apart
(PreToolUse and PermissionRequest), and the LED blinked two-flash groups behind the closed lid until
the session was interrupted. Each signal came once: the config's hooks are gone. **Interrupting a
session that waits fires no `Stop`**, so its blinking went on, for its 5 minutes at most; `gone` for
that session by hand ended it at once. A session resumed before 04:15 (sess_3463a885…) keeps the
config's hooks in memory until it restarts, and sends everything twice, to no visible effect.

**A Claude Code plugin** (2026-12-23, asked for as "我现在主力使用 claude / claude desktop，帮我补充这个插件"): `plugins/claude/` is a local marketplace (`logolight-local`) with the plugin `logolight/` in Claude Code's layout: `.claude-plugin/plugin.json`, `hooks/hooks.json` and `logolight-agent`. Claude Code puts the event's JSON on a hook's standard input, with `session_id` in it (it has no `${CLAUDE_SESSION_ID}`, which ZCode's hooks use), so this launcher takes the session from there; a `--session` in its arguments wins. Its hooks send `working` for `UserPromptSubmit`, `PostToolUse` and `PostToolUseFailure`; `waiting` for `PreToolUse` before `AskUserQuestion|ExitPlanMode`, for `PermissionRequest`, and for `Notification` of `permission_prompt`, `elicitation_dialog`, `elicitation_url_dialog` or `agent_needs_input`; `done` for `Stop` and for `Interrupt` (an Esc, which also ends a permission prompt's blinking); and `gone` for `SessionEnd`. `idle_prompt` sends nothing: the response's `done` has shown, and no question waits. The calls are exec form (`/bin/sh` with `args`, so `${CLAUDE_PLUGIN_ROOT}` needs no quoting) with a 2 s timeout. Install with `/plugin marketplace add <repo>/plugins/claude`, then `/plugin install logolight@logolight-local`; a marketplace added from a local path is used where it is, so edits apply when the next session loads it. `PluginTests.swift` checks the plugin's layout, its hooks and marketplace, the versions against `build-app.sh`'s, and the launcher's stdin parsing against a stand-in app (367 tests pass). **Checked on the MacBook:** the launcher, given a hook's JSON on its input, had `done` reach the app twice (`/usr/bin/log show --last 15m --info --predicate 'process == "LogoLight" AND category == "signal"'`: "done from claude, session sess_plugin_test"; in zsh, `log` is a builtin, and `log stream` fails with "too many arguments", so the docs now name `/usr/bin/log`). **Not yet installed, or seen firing in a real Claude Code session.**

**Blinking with the logo off, or every display asleep** (2026-12-06, asked for as "我睡觉的时候（关灯黑夜），笔记本 Logo 关着不清扰，只在 ZCode 提问或结束时闪，改成这样——代价是闪的那几十秒会临时把 Logo 打开，闪完再关回去"): the interface and the plugins are unchanged. A signal doesn't say whether the logo is on, and a plugin needn't know: `LogoController.signal(_:from:)` sees to it. **Measured first, with throwaway probes and the app quit:** with `LEBacklightMode = 0` the LED is off (`enabled = No`) and nothing else changes: `LEPWMState.Factor` stays where it was and goes on following every fade, unseen. **Switched on again, the logo lights at once at wherever its fade has got to**, whatever `DisplayLogicalState` says: held at `Factor` 1 by a Blank at the hold duration, `LEBacklightMode = 2` lit it (first reading 461‰ duty), so "hold it dark, then switch on" didn't work; with `Factor` 0 it stayed dark (docs/corebrightnessd.md, "Switched off, and a sleeping display"). **The fake taught the wrong rule first:** it dropped its level to 0 when switched off, which broke five older tests, and their expectations turned out to be the right ones. `FakeDaemon` now keeps `level` as the daemon does and has `light` (0 while switched off or its module is asleep) for traces and peaks, and `moduleAsleep` (`displaySlept()`, `displayWoke()`). **So the logo goes dark first:** `LightEmitter.blankSoon()` (0.04 s, Blank), wait until `fadeLevel` reads 0 (polls every 10 ms, 30 at most), `setSetting(.on)`, then the blink. `showAgentSignal` records what it takes in `SignalLight` (`isOff`, `switchedOn`, `wokeForIt`, `overrodeLid`) and the wait is a task (`signalLightTask`, `readyAgentSignal()`): a signal that comes meanwhile changes what blinks once the logo is dark, and one that ends the blink cancels it. `putBackSignalLight()`, from `endAgentSignal` and `forgetAgentSignal` (so from the switch, a sleep, a loan and quitting too), blanks, switches off, and gives the keyboard and the fade duration back. `status()` reports `.off` while the logo is on for a signal (the menu and the Control Center control say off; `liveGlow` goes by `signalLight` instead). `DefaultsSignalLightStore` (UserDefaults `LogoSwitchedOnForSignal`) is set before the switch and cleared after it's off, and `start()` switches the logo off if a run died in between; if the daemon won't switch it off again, `set(.off)` runs as the user's switch, with its fallback. **Every display asleep** (`reader.isDisplayAwake() == false && reader.isExternalDisplayAwake() == false`): the logo's module is told the display woke (`LightEmitter.wakeForDisplay()`, `DisplayPowerStateEvent = 2`; never 4), which has it light the logo as its logical state says, the display staying asleep. The keyboard is left alone meanwhile (`keepsKeyboardLit = false`: a Blank usually tells it the display is on). **The animator refused to play:** its loop stops when `isDisplayAwake()` is false (a display can go away without a notification), so its closure is now `LogoController.canDriveLogo`, `canLight` or `emitter.isWokenForDisplay`, which is true only while a blink has the module woken (`endDisplayWake()`). `updateSleepBlocker()` keeps the Mac awake for agents with the logo off too. `stopMorse()` leaves a signal's blinking alone (with the logo on for it, `isLitAndAwake` is false, which would have paused it). Tests: 353. `AgentSignalTests.swift` has the off logo, the closed lid with it, a signal ending or changing during the dark wait, the daemon refusing to switch on and off, and every display asleep with the logo on, with the lid closed, and with the logo off; `Fixture.signalLight` is a `MemorySignalLightStore`. **Checked on the MacBook with the lid closed** (external display awake at the start), `tools/livecheck --signal --display-sleep` (new: with the logo off, measured by the LED, `logoDuty()`; `asleepCheck()` puts the display to sleep with `pmset displaysleepnow`, holds idle sleep off with `caffeinate -i`, and wakes it with `caffeinate -u`): **77 checks, 0 failed**, on the third run. Logo off: `done` 3 3 3 (flashes 0.13–0.14 s), `waiting` 2 2 2, the LED off until the first flash and after the last, the setting off after each. Every display asleep, logo on: 3 3 3 and 2 2 2, dark after. Both: 3 3 3, and after the wake the logo is still off. The keyboard was 0.000 throughout. The first run's 13 failures were the check's own (half of the LED's peak duty as the threshold, where the duty varies 0.17–0.65 from one blink to the next; the rise to the first flash counted as a glow); the second run's one (10 flashes, 4 3 3) came from a single sample right at the module's wake that read above half the blink's peak duty (0.65), so flashes under 20 ms are ignored now. **Not done: the installed app hasn't been asked for a blink with its logo off or its display asleep.** The user stopped that test to have this written and committed first, and decides on it after. By hand through the control link, only this much: the logo switched off (LED off, `Factor` 0), `working` lit nothing, `gone` ended the keep-awake, and the logo was switched back on. Also not: the lid open with every display asleep (whether the keyboard stays dark then can only be seen with the lid open), the lid closed with no display attached, and a whole night. **Installed 2026-12-06, after the livecheck runs:** ad-hoc "1.4.0", build 6, from this tree, the control carried over as below. The ad-hoc build 1 it replaced is `build/LogoLight-1.4.0-adhoc-b1.zip`, put back with `ditto -x -k`.

**Checked through the installed app: the lid open, the built-in display asleep** (2026-12-06; the
user unplugged the external display and opened the lid: "先测开盖 + 显示器睡着", chosen over "合盖 +
不接外接屏", which sleeps the Mac). A throwaway script (`/tmp/logolight-scripts/open_lid_test2.py`,
not in the repo) puts the display to sleep, sends `done` and `working` to the installed app, reads
both LEDs from `ioreg -r -c AppleARMPWMDevice` (the `enabled` flag and the duty), wakes the display
and waits for the unlock. **Two mistakes of mine first.** The first script switched the logo back
on at its end whatever it had found, so the user, who had switched it off, found it on after the
test and asked whether the app loses the switch: it doesn't, the script did. Measured with the
second script: the switch off after the blink, with the screen still asleep, and off after the
wake and the login (`probes/state`, `ControlLink.send(.state)`, prints what the app reports; it
was switched back off for the user). And the first script read the LEDs by duty alone, which made
a dark logo look lit (the register keeps its value while the LED is disabled); told of that
flaw, I retracted the keyboard finding too, which the correct read then confirmed. **The keyboard
lights with the flashes** with the lid open: enabled in 299 of 359 samples, a mean duty of 0.095
against 0.128, dark only in the rest between groups (docs/corebrightnessd.md, "Switched off, and a
sleeping display"). `LightEmitter.setLit` now follows every write with a Blank to the keyboards
alone while `keepsKeyboardLit` is off. Without it the test measures 1.278 s of keyboard light
(`FakeDaemon.keyboardLitTime`); with it, installed, the same test read the keyboard at 0.000,
never enabled, the logo's six flashes as before, and the switch off before and after. A test was
added for a wake during the blink: it carries on, and the logo is off after. **Flash pacing:** a
group's flashes started 0.83 s apart (0.35 s planned), each rise waiting about 0.48 s at the
display-ready gate while the built-in display sleeps with the lid open; with the lid closed and the
external display asleep livecheck measured the usual pace. Not changed, as the user has the lid
closed. livecheck wasn't run again for the keyboard change (it needs the logo on at its start and
another display sleep; its display-asleep check would also count each flash as its own group at
this pace): the installed app was measured instead; it has been since, below. The pacing was
changed later that morning, at the user's wish ("A group's flashes came 0.83 s apart where the
display shows no frame", below). **This session's
hooks fire since about 05:49** (`working from zcode, session sess_9a78fd2c…` after each tool use); no `done` from it was
in the log, so whether its `Stop` fires hasn't been seen. 354 tests.

**A logo held at a level stayed lit while the built-in display slept with the lid open (fixed
2026-12-06).** livecheck, rerun for the keyboard change, gave 48 checks, 4 failed, all from
"display asleep: dark LED=0.054": held at brightness 0.5 by a fade, the logo stayed lit for as long
as the display slept, as the app always behaved. **Two fixes missed first.** A Blank written at the
sleep does nothing (the module is asleep by then), and 1.2 s later "Blank, then the module told
awake" did nothing either; both passed their unit test because `FakeDaemon` had the module start a
fade by itself at a client's wake. **Then five probes on the hardware failed with every order of
writes**, and the daemon's log said only that no fade started, so its code was read
(docs/corebrightnessd.md, "Switched off, and a sleeping display", which now says how): at every
change of state, power, lid or nits the module starts a fade only if none toward the same target
is under way, so a held level gets none, and after a client's event 2 only a state that *changes*
starts one; and "display brightness zero", which the daemon sets at a sleep unless LogoLight's flat
mapping is in effect, stops every fade until a real wake. The probes had no flat mapping; livecheck
and the app do. `FakeDaemon` now follows that logic (`evaluate()`, with `fadeEnd`: nothing while
asleep, nothing over a fade toward the same end), and `displayWoke()` starts nothing by itself.
**The fix:** `LogoController.scheduleSleepDarken()` looks 1.2 s after a display sleep (after the
daemon's own fade), and if no display is awake, no signal has the logo and `fadeLevel` is above
0.001, `LightEmitter.darkenAfterSleep()` writes Blank (the module is asleep: it only sets the
state), tells it awake, a hold toward lit (a change; nothing moves) and Blank (a change again; dark
in 0.04 s), and puts the automatic duration back. Measured: "factor ramp 0.27 -> 0.00 over 0.040s",
the PWM off 45 ms later, 1.34 s after the sleep. It runs with the logo switched off too, where
nothing shows. 355 tests; the new one fails with the old order (checked by putting it back). The
tests that race a fade against a sleep now expect the darkening's eight writes. **livecheck with the
lid open then gave 48 checks, 0 failed:** the logo dark after the sleep, the keyboard at 0.000
through every display-asleep blink, flashes 0.115-0.145 s. The pacing with the lid open is as it
was: 0.83 s between flashes. A run with the screen locked and the display left to fall asleep by
itself is worthless (26 checks, 5 failed, "no display is awake"): keep `caffeinate -d` through it.
**Installed 2026-12-06, build 9 from commit 648ff47, and checked through the app with the lid
open** (`/tmp/logolight-scripts/installed_sleepheld2.py`; the app's brightness was set to 0.5 for
the run and put back, the switch left off as it was found): held at 0.053 duty, the logo was dark
1.34 s after `pmset displaysleepnow` (0.79 s after the keyboard). A `done` with the display asleep
blinked in three-flash groups 0.83 s apart, flashes 0.133-0.135 s, the keyboard enabled in 0 of 288
samples, dark after `working`; the same with the logo switched off (0.134-0.154 s, 0 of 287), the
switch off before the blink, after it and after the wake. With the app's own settings (brightness
1, effect none, the user's) nothing is written at a sleep: the daemon's own fade ("factor ramp 1.00
-> 0.00 over 0.170s") had the LED dark 0.20 s after pmset, and at the wake it was lit at full
again.
**Three probes were thrown away first**: one that left the logo switched off (the app quits with the
user's setting), one that judged by the LED while it was off, and one that ran while a touch had
woken the display. Judge by `LEPWMState.Factor`, switch the logo on at the start, and keep hands
off. **The pacing wasn't changed:** the gate holds every rise from exactly 0, so avoiding it means
parking the logo just above dark between flashes, which changes the flashes' shape; the user has
the lid closed at night, where it doesn't happen. It was changed later that morning, at the user's
wish: next paragraph.

**A group's flashes came 0.83 s apart where the display shows no frame (fixed 2026-12-06, later that
morning).** The user had set it aside (“先不管了。还要反汇编费劲”), then asked for every leftover to
be fixed. The cause was known: corebrightnessd's display-ready gate holds every rise from exactly 0.
**I had misread the code first.** A signal's flashes *are* timed from their rise (`waitingForRise`
is on for anything with a `peak`), so each flash came at its full length, 0.5 s late: only its start
was late. **The way around the gate** is never to rise from exactly 0 within a group: the dark step
between two flashes ends just above dark and is held there
(`LightEmitter.parkJustAboveDark(sleep:)`). The rest before the next group goes fully dark, so that
group's first flash still waits. The fake daemon reproduces the hardware to 10 ms: with the fix
turned off, the new test measures 0.832 s between flashes. **Keying it on "the module was woken for
the display" wasn't enough.** A livecheck run with the screen locked and the display awake then
showed the same hold: each rise from dark waited 0.04–0.17 s over the lock screen, and one group
came 0.59 s apart. Nobody had seen it, because livecheck grouped flashes at 0.85 s and didn't
measure the distance within a group (it does now, "pace", and prints how long each rise waited). So
the rule is measured: if a group's first rise from dark waited more than 0.03 s
(`LightEmitter.lastWaitForRise`; not held, it waits 0.01–0.02 s), that group's gaps end above dark.
A first version, with a 0.08 s fall, had 8.5 ms to write the hold in (14 gaps went right, by luck);
0.1 s gives two frames. That fall is visibly lit one frame longer than a quick one (flashes
0.161–0.182 s against 0.137–0.153 s), so a flash before such a gap is lit for 0.025 s less and the
gap is longer by as much. **The cost, to see by eye:** between two flashes of a group the LED reads
0.3–1.8% duty for about 0.1 s, against a flash's 17.5% (about the logo at brightness 0.19, at its
dimmest 0.03), and only where the flashes used to be 0.83 s apart. A park that misses ends dark, and
its next rise waits as before. **livecheck, screen locked: 59 checks, 0 failed.** `done`'s flashes
0.33–0.40 s apart in a group, with the display asleep and with it awake on the lock screen;
`waiting`'s 0.27–0.40; flashes 0.144–0.176 s; the keyboard at 0.000 with the display asleep. 359
tests. **Installed 2026-12-06, build 11 from commit ed1dec9, and checked through the app with the lid
open** (`/tmp/logolight-scripts/installed_pace.py`; the app's brightness was set to 0.5 for the run
and put back, the switch left off as it was found): on the lock screen with the display awake,
`done` blinked in three groups of three, 0.32–0.40 s apart, and `waiting` in four groups of two,
0.26–0.29 s apart, and the logo came back to 0.5 after `working`. With the display asleep, `done`'s
flashes started 0.32–0.35 s apart (logo on and off), the LED reading 0.003–0.017 duty between them,
the keyboard enabled in 0 of 287 and 0 of 288 samples, the switch off after; the held logo was dark
1.33 s after the sleep, as before. **A first run of that script told nothing about the lock
screen:** with the screen locked the display falls asleep again within seconds of a wake unless
something keeps it awake, so the blink ended at one flash and the logo didn't come back after
`working`. The script holds `caffeinate -d` through the run now, as livecheck's does.

**Three follow-ups to that fix, same day.** (1) The parked level is a hold by a fade, so a display
falling asleep in such a gap left it lit: no `signalLight` had been taken (the logo was on and a
display awake, as over a lock screen), so nothing blanked it, and only the check 1.2 s after the
sleep darkened it. `LogoController.displayDidSleep()` now blanks a blinking logo first. livecheck
sleeps the display as a flash ends: the factor was 0.015 and 0.057 as it slept in two runs, the LED
dark at once; through the installed app, 0.02 s after `pmset`. (2) A 0.1 s fall gave one frame under
0.06, with 5 ms to write the hold in. With the app's 12 ms polls it missed once — the daemon log read
0.71, 0.36, 0.17, 0.066, 0.019 as the fall's frames, the hold went in at +97 ms and the fade ended at
+102 ms — and a flash came 0.49–0.60 s late. The fall is now 0.12 s (two frames under the threshold,
0.05 and 0.02) and read every 5 ms; the installed app's log then had 10 falls, 10 holds at 0.04–0.06,
no misses. (3) The lock screen shows a frame at 1–4 ms usually, but at 253 ms now and then: rises
held only now and then made parking flicker within a blink. From the first held rise of a blink the
gaps now rest above dark until three group starts in a row rise at once; one flash already rising
can still be late, which livecheck allows (one slow gap per blink). 363 tests, including one that
toggles a held rise and checks when the gaps stop resting. **Installed build 14 from 8feebf8**, same
lid-open setup: on the lock screen `done` came in three groups of three, 0.31–0.35 s apart, and
`waiting` in four groups of two, 0.28–0.29 s apart; with the display asleep `done`'s flashes started
0.31–0.33 s apart with the logo on and off, the LED reading 0.012–0.018 duty between them, the
keyboard enabled in 0 of 286 and 0 of 287 samples, switch off after. A display sleeping mid-blink
left the LED dark 0.02 s later. Also checked through the installed app: a logo held at 0.5 was dark
1.33 s after the sleep and back at 0.054 duty (from 0.053), steady for 4 s after a real wake, not at
full brightness (`/tmp/logolight-scripts/installed_heldwake.py`); settings put back, logo off.

**The user's night setup, through the installed app (2026-12-06 12:05, build 14).** They reconnected
the external display and closed the lid. With the lid closed, display 3 (`builtin=0`) awake, the app
off, Brightness 1 / Effect none, and both power assertions held, `/tmp/logolight-scripts/night_check.py`
put the monitor to sleep with `pmset displaysleepnow` and asked for `done` through the installed app
with the logo off. It gave 11 flashes in 6 s, in groups 3 3 3 2 (the last cut short by the window),
0.32–0.34 s apart, flashes 0.126–0.150 s; the LED read 0.000 between them — no parked ember here, as
a rise from dark isn't held with the lid closed. The keyboard read 0.000 at 0 of 281 samples, the app
reported off throughout, `working` left it dark, and after the wake the switch was still off (the
keyboard dark as it stays behind the lid); `gone` forgot the test session. `pmset -g log` shows no
new "Clamshell Sleep" entry for this run (the earlier ones were at 05:38–05:51). The display link
retrained successfully at 12:04:51 and 12:06:00 ("ret=0x00000000 after 1 tries"), with no errors on
the Mac's side. Snow on the monitor after some wakes remains what the user saw; nothing in the Mac's
logs explains it, and it needs the monitor itself to judge.

**A sleeping or unplugged external display puts a closed-lid Mac to sleep, LogoLight holding or
not** (seen 2026-12-06 in `pmset -g log` and powerd's log; the user: "一会再说刚才的问题", so
nothing is changed yet). The monitor hangs on a USB-C DP to HDMI converter, and when the display
sleeps its HDMI HPD drops within a second: to macOS an unplug (docs/corebrightnessd.md, "Switched
off, and a sleeping display"). 05:07:19: with the app quit for a probe, "Entering Sleep state due
to 'Clamshell Sleep'" 6 s after `pmset displaysleepnow`. 05:38:02 and 05:51:37: with the app
running and holding the lid's keep-awake, an HPD drop ended in "Entering DarkWake state due to
'Clamshell Sleep'" ("EvaluateClamshell. Disable : 0"); 05:51:37 was the user unplugging the
monitor, 05:38:02 isn't known. HID activity then gave a FullWake that lasted 10 s at a time until
the HPD came back. Earlier the same night the app's hold kept the Mac awake through `pmset
displaysleepnow`; why it didn't at these isn't known. The user saw snow on the monitor after some
of these wakes; the Mac logged link training "after 1 tries" each time.

**Not yet verified:**
- What the logo looks like resting just above dark between two flashes of a group, where flashes
  used to be 0.83 s apart (the lid open with the display asleep, or a lock screen that has held a
  rise). By the LED's register it gives 1.2–1.8% of a flash's duty for about 0.1 s. Nobody has seen
  it by eye; if it shows, the blinking changes are commits ed1dec9, 14ebc23 and 8feebf8, in that
  order.
- The live view animating in the real menu, now driven by a display link at 60 Hz. It has only
  been seen drawn offscreen, and `liveGlow` was checked through `tools/livecheck`.
- The lid closing on a held logo, through the installed app; the unit tests and livecheck handle
  it the same way as a display sleep (docs/corebrightnessd.md, "The lid").
- A way to set the logo's brightness without holding a fade. The `DisplaySelect` route in
  `docs/corebrightnessd.md` turned out to be a dead end (the logo's module ignores the brightness
  keys it would route); `setProperty:withKey:andDisplay:`, which addresses one display, hasn't been
  tried, and might reach the logo without the keyboard.

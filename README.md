# EdgeLauncher

Made by **Khaled** ([@khaledfatah9](https://x.com/khaledfatah9) on X).

An original edge-swipe app launcher, written from scratch as a native tweak source for
[jinsb](https://github.com/34306/jinsb). It is not a port of any existing tweak: no code, assets
or text from InstaLauncher or any other launcher are used. It gives you the same *idea* — launch
any app from the screen edge, over any app — with its own implementation and a smaller feature set.

## What it does

- A slim indicator sits at the right (or left) edge of the screen, over any app.
- **Tap it, press it firmly (haptic touch), long-press it, or swipe inward from it**, and a
  panel slides in with a spring animation.
- **Swipe-to-launch**: swipe from the indicator, continue onto an app (it highlights with a
  haptic tick), and release to launch it. **Flick** the indicator inward instead and the panel
  stays open, so you can tap or scroll at leisure.
- Three panel styles, switchable in the panel itself or in settings:
  - **Classic** — Favourites, Recent (up to 5), Shortcuts, then every app grouped A–Z with a
    letter index down the side.
  - **Dock** (default) — a slim floating strip at the edge, icons only on a solid
    accent-colour background, sized to fit your favourites, recents and shortcuts.
  - **Drawer** — an icon grid; scroll down through every app alphabetically.
- **Favourites** for faster launching: swipe a row in Classic, or long-press an icon in
  Dock/Drawer, to star or unstar. **Recents** are the last apps launched from here.
- **Themes**: System / Dark / Light, accent colour (blue, purple, pink, orange, green, black, white — also
  colours the indicator), panel opacity, corner radius, **compact panel by default** (about 62% of screen height, centred on the indicator —
  panel width, height and icon size are all adjustable in settings) or fullscreen,
  right- or left-handed edge, indicator width / opacity / vertical position.
- **Shortcuts**: list shortcut names in settings (comma-separated) and they appear in the
  panel; tapping one runs it. Activator actions are not available — Activator doesn't exist in
  the jinsb environment — but other tweaks can toggle EdgeLauncher with the Darwin
  notifications `com.edgelauncher.toggle` / `.open` / `.close`.
- Favourites and recents persist in `Library/EdgeLauncher/state.plist` inside the jinsb app
  container. No network code, nothing leaves the device.

## Adding it to jinsb

jinsb's built-in tweaks are compiled into the app, so this step needs macOS with Xcode and
[Theos](https://theos.dev) — but not necessarily *your* Mac. **No Mac? Use the included GitHub
Actions workflow** (`.github/workflows/build-jinsb-edgelauncher.yml`), which builds on a
GitHub-hosted Xcode 27 Mac and gives you an unsigned IPA to sign yourself. Full walkthrough:
`BUILD-WITHOUT-A-MAC.md`. There is no way to add a native tweak from the phone alone, and jinsb
sources (the JavaScript `tweak.js` kind) cannot load native code.

### With a local Mac

1. Clone jinsb and copy this folder's `tweak_sources/EdgeLauncher` into the repo, so you have
   `jinsb-repo/tweak_sources/EdgeLauncher/Tweak.x` (plus its `Makefile`, plist and control file).
2. Optional, for the settings page: paste the block in `jinsb/Prefs-schema.txt` into the
   `Schema()` dictionary in `jinsb/Prefs.m` (for example right before the `@"Themes"` entry).
   Without it, EdgeLauncher runs with defaults: right edge, Classic style.
3. Compile the tweak into the app, from the repo root:

       tools/add_tweak.sh tweak_sources/EdgeLauncher

   This writes `jinsb/Tweaks/EdgeLauncher/EdgeLauncher_Tweak.s`. The Xcode project uses a
   synchronized folder, so the new file is picked up automatically — no project editing.
   The tweak's name in the Tweaks tab comes from that folder name, so keep it `EdgeLauncher`.
4. Build and sign the app as the jinsb README describes, with your own team and bundle ID:

       TEAM=<team id> BID=<bundle id> ./build.sh

   Install the IPA directly with a signing tool that keeps arm64e (not LiveContainer, per the
   jinsb README).
5. In jinsb's **Tweaks** tab, switch **EdgeLauncher** on, then Inject. The indicator should
   appear at the screen edge a second or two later. Note jinsb's rule: a switch chooses what the
   *next* Inject starts; a tweak already running stays until the app ends.

## Standalone Theos build (optional, for testing)

The same source also builds as a plain jailbreak tweak with default settings (no preference
bundle): `make package` in `tweak_sources/EdgeLauncher`, with Theos set up. Change the package
ID and author in `control` first. It filters into SpringBoard only.

## Honest status: untested on a device

This was written without a Mac or an iOS 27 device to build/run it on, by following the patterns
of jinsb's own native tweaks (ClipLog's overlay window and gestures, RealActionButton's app
launching, NetHUD's window handling). Expect a first-build/first-run fix or two. The code is
defensive — private API calls are checked and wrapped, and every step logs with an
`[EdgeLauncher]` prefix — so check the jinsb log first. The log lines to look for:

- `[EdgeLauncher] started ...` — the constructor ran (tweak switched on and injected).
- `[EdgeLauncher] N apps from SBApplicationController` (or `LSApplicationWorkspace`) — app
  enumeration worked. `no apps found` means those private classes/methods differ on your iOS
  version and `elReloadAppsIfNeeded` in `Tweak.x` needs adjusting.
- `[EdgeLauncher] indicator placed: ...` — the edge window is up. If it is placed but not
  visible/tappable, the window level (1100) or scene choice is the place to look.
- `[EdgeLauncher] panel open: ...` and `[EdgeLauncher] launch <bundle id>: ok/refused` — panel
  and launching. `refused` means SpringBoard's `launchApplicationWithIdentifier:suspended:`
  needs a different call on your version.

Known rough edges to verify on device: the indicator strip takes touches that begin on it (keep
it narrow); landscape and foldable/duo display behaviour follows ClipLog's approach but is
unverified here; icons come from a private UIKit method and may be missing for some apps (the
row still works, just without an icon).

## Files

- `tweak_sources/EdgeLauncher/Tweak.x` — the whole tweak (Logos/Objective-C, ARC).
- `tweak_sources/EdgeLauncher/Makefile` — Theos makefile (also tells jinsb's tool to use ARC).
- `tweak_sources/EdgeLauncher/EdgeLauncher.plist` — MobileSubstrate filter (SpringBoard).
- `tweak_sources/EdgeLauncher/control` — Debian package metadata for a standalone build.
- `jinsb/Prefs-schema.txt` — settings schema snippet for `jinsb/Prefs.m`.

## Licence

MIT — see `LICENSE`. jinsb itself and its tweaks keep their own licences; this is a separate
original work meant to be built into your own copy of it.

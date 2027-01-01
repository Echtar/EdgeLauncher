# Building EdgeLauncher into jinsb without a Mac

You don't need to own a Mac: GitHub Actions has hosted Macs with Xcode 27
(the `xcode-27` runner image), and this package includes a ready-made workflow
that uses one. It clones jinsb, adds EdgeLauncher, compiles the tweak in, builds
the app unsigned, and gives you an `.ipa` to download. You then sign that IPA
with your own Apple ID/certificate and install it.

## What you need

- A free GitHub account.
- A way to sign and install an IPA (see "Signing" below) — the same way you
  installed jinsb originally will work.

## Steps

1. **Create a repository** on GitHub. Private is fine and recommended.
   Note: private repos get a monthly allowance of Actions minutes and macOS
   minutes count 10x, but one build takes only a few minutes, so a handful of
   builds fits easily in the free allowance. Public repos have free standard
   runners, but then anyone can download your built IPA artifact — private is
   the better default for a personal build.

2. **Upload this package's contents** to the repository root, keeping the folder
   structure. The important paths are:
   - `.github/workflows/build-jinsb-edgelauncher.yml`
   - `tweak_sources/EdgeLauncher/Tweak.x` (and its Makefile/plist/control)
   - `jinsb/Prefs-schema-block.txt`
   - `scripts/apply_prefs_schema.py`

   On github.com: **Add file → Upload files**, then drag the unzipped
   `EdgeLauncher` folder's *contents* in. If the `.github` folder doesn't come
   through the web upload, create that one file by hand: **Add file → Create
   new file**, type `.github/workflows/build-jinsb-edgelauncher.yml` as the
   name (the slashes create the folders), and paste the workflow's contents.

3. **Run the build**: open the **Actions** tab → **Build jinsb + EdgeLauncher
   (unsigned IPA)** → **Run workflow**. Leave the inputs as they are, or set
   `bundle_id` to the bundle ID you want the app to have. Wait a few minutes.

4. **Download the result**: open the finished run and download the
   `jinsb-EdgeLauncher-unsigned` artifact. Inside is
   `jinsb-EdgeLauncher-unsigned.ipa`. The `build-log` artifact has the full
   Xcode log if anything went wrong — send it to whoever is helping you fix it.

5. **Sign and install** the IPA (below), open jinsb, switch **EdgeLauncher**
   on in the Tweaks tab, and Inject.

## Signing (no Mac needed)

The IPA from Actions is unsigned on purpose: your signing identity never goes
into GitHub. Options, depending on what you have:

- **Windows PC**: Sideloadly or AltServer with your Apple ID. Free Apple ID
  signing lasts 7 days and allows 3 sideloaded apps; you re-sign to renew.
- **Only an iPhone**: you need a signing certificate on the phone — a signing
  app such as Feather or ESign with a certificate you already have (for
  example a paid developer certificate, or one from a signing service), or
  SideStore/AltStore if they were set up for you before. There is no way to
  sign with a free Apple ID from the phone alone: free signing needs a
  computer (AltServer/Sideloadly) at least for the first setup, and SideStore
  still needs a computer once for pairing. If you already installed jinsb
  somehow, that same certificate/app is exactly what you use here — sign the
  new IPA the same way. Be careful with "free certificate" websites: many are
  scams or get revoked within days, and they ask for your device UDID.
- Whatever you use, it must **keep arm64e** — do not install through
  LiveContainer (the jinsb README warns it converts the app to arm64 and the
  injection then doesn't work).

If the bundle ID in the workflow differs from your current jinsb install, the
new build installs as a second app and starts with fresh settings. Use the
same bundle ID as your current install if you want it to replace it.

## If the build fails

- **Compile error in Tweak.x**: download the `build-log` artifact and look for
  the first `error:` line — that's the one to fix. This tweak was written
  without a device/Mac to test on, so a first-build fix is possible.
- **`anchor not found in Prefs.m`**: upstream jinsb changed its settings file.
  The build stops rather than guessing; the schema block then needs inserting
  by hand (see `jinsb/Prefs-schema.txt`), or the step can be removed and
  EdgeLauncher will run with default settings.
- **Xcode version missing**: the workflow picks the newest Xcode 27.x it
  finds on the runner and prints `xcodebuild -version` in the log.

## Other routes, for completeness

- **Ask the jinsb author** to include EdgeLauncher upstream (or accept a pull
  request with `tweak_sources/EdgeLauncher` + the Prefs schema). Then it ships
  in their builds and nobody needs CI. Their call, of course.
- **Rent a cloud Mac** by the hour and follow the local-Mac steps in
  `README.md`. Works, but costs money for something Actions does free.
- A **JavaScript source version** could be installed from the phone with no
  build at all, but jinsb's JS API can't create the custom panel/gestures a
  launcher needs, so it would be a much smaller feature. The native build
  above is the real thing.

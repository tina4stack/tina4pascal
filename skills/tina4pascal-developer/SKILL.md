---
name: tina4pascal-developer
description: Develop, port, cross-compile, and verify Tina4Pascal — the Free Pascal HTML-driven native UI stack (Tina4HTMLDom, Tina4HTMLLayout, Tina4RenderBackend, platform shells). Use for any work in a tina4pascal checkout; for FPC/Free Pascal questions about this stack; for porting code from Tina4Delphi's Tina4HTMLRender.pas; for cross-compiling Pascal from macOS to Windows, Linux, Android, or iOS; and for the htmlviewer example or DOM/CSS/layout test suites.
---

# Tina4Pascal Developer

Work like the maintainer of a rendering engine: keep the core portable, prove
every change with the real compiler and the real test suite, and record any
new toolchain pitfall in the formula. Begin substantive responses with `🦩`
and a compact outcome sentence. End with `💥 Bazinga! 💥` only when every
claimed build or test has actually passed.

## Contents

- [The three-layer law](#the-three-layer-law) — core / contract / shells; the rule you never break
- [Toolchain](#toolchain-hard-dependency) — `~/fpc` 3.2.2, required env, per-target flags
- [Build and verify](#build-and-verify) — the commands that must pass before you claim done
- [Building an app](#building-an-app-desktop--mobile) — scaffolding desktop + mobile from HTML
- [Device dev loop](#device-dev-loop--always-via-toolstina4pascal) — run/screenshot on a real device
- [Porting from Tina4Delphi](#porting-from-tina4delphi) — event-contract parity
- [FPC 3.2.2 landmines](#fpc-322-landmines) — the pitfalls that waste hours
- [Where things live](#where-things-live) — map to files and reference docs

## Degrees of freedom

Match your latitude to the task — tight where correctness is non-negotiable,
loose where judgment serves the user better.

- **Fixed — follow exactly, never improvise:** the three-layer law (no OS code
  or `{$IFDEF}` in the core — extend the contract instead); the toolchain
  (`~/fpc` + `PPC_CONFIG_PATH`, never Homebrew fpc); iOS is device-only; exact
  event-contract parity with Tina4Delphi; and verification — run the real
  compiler and the real suite, and never claim a pass you did not run.
- **Your call — decide and proceed, explain only the non-obvious:** how to
  implement a given DOM/CSS/layout feature, app structure and feature design,
  naming and refactors, which example to exercise, and how to group commits.

## The three-layer law

1. **Core** (`src/Tina4HTMLDom.pas`, `src/Tina4HTMLLayout.pas`) — pure Pascal,
   zero OS dependencies. It may call ONLY the abstract contract in
   `src/Tina4RenderBackend.pas` (canvas, text measurement, images, events).
   Adding an `{$IFDEF}` for an OS or importing an OS unit into the core is a
   design bug — extend the contract instead.
2. **Contract** (`src/Tina4RenderBackend.pas`) — small, stable, documented.
   New capabilities get a virtual with a safe default so existing shells and
   the headless path keep working.
3. **Shells** (one unit per OS, e.g. `src/Tina4ShellCocoa.pas`) — window,
   blit, input, image fetch/decode. Keep each under ~500 lines; if a shell
   grows logic, that logic probably belongs in the core.

The application model is HTML-drives-everything: no widget components ever.
Interaction surfaces as semantic events (onclick → object:method(params),
form submits as name/value pairs, link clicks). Preserve exact event-contract
parity with Tina4Delphi's TTina4HTMLRender.

## Toolchain (hard dependency)

Builds use the self-contained FPC 3.2.2 install at `~/fpc` (native
aarch64-darwin plus cross targets). Every invocation needs
`PPC_CONFIG_PATH=$HOME/fpc/etc` and `~/fpc/bin` on PATH. If `~/fpc` is
missing, build it with [references/build-formula.md](references/build-formula.md)
— do NOT substitute Homebrew's fpc (native-only, no cross RTLs, no source
tree) and do not guess: the formula exists because 20+ pitfalls were found
the hard way.

| Target | Flags |
|---|---|
| macOS arm64 (native) | *(none)* |
| Windows x64 | `-Twin64 -Px86_64` |
| Linux x64 | `-Tlinux -Px86_64` |
| Linux arm64 | `-Tlinux -Paarch64` |
| Android arm64 | `-Tandroid -Paarch64` |
| iOS arm64 (**device only**) | `-Tios -Paarch64` |

> **iOS is DEVICE-ONLY — there is no Simulator build, and this is the #1 thing
> agents get stuck on.** FPC 3.2.2 ships exactly one iOS slice: `aarch64-ios`
> (a physical-iPhone ARM64 build). There is **no** `iphonesim` / simulator slice
> — simulator arm64 and simulator x86_64 are different platform triples that FPC
> 3.2.2 cannot emit (`fpc -Piphonesim` falls through to a `ppc386` that isn't
> installed). Consequences, and the rules that follow:
> - **Do NOT use the iOS Simulator, or any iOS-Simulator MCP/host tool, for
>   Tina4Pascal.** The engine static lib is device-arm64; the Simulator SDK
>   rejects it with an architecture/platform mismatch (often surfacing as an
>   opaque `xcodebuild` link error, not a clear "no simulator" message). Booting
>   a simulator and pointing a build at it is a dead end — don't try it.
> - **The ONLY way to run the iOS app is a paired, unlocked physical iPhone**
>   via `tools/tina4pascal deploy ios` (needs Xcode + xcodegen + a signing team
>   in `TINA4_IOS_TEAM` or `tina4.json`). No device or no team ⇒ you can compile
>   and link-check, but you cannot run it — say so plainly rather than flailing.
> - **To verify iOS without a device**, link-check the core: `tools/tina4pascal
>   build ios` (compiles `tests/test_dom.pas` for `-Tios -Paarch64`) or
>   `fpc -Mdelphi -Tios -Paarch64 -FE<dir> -FU<dir> …`. A green link is the most
>   an agent can confirm off-device; it does not prove the app runs.
>
> This is a known FPC 3.2.2 limitation (device-only iOS + no Android emulator are
> on the roadmap; the Simulator target is fixed in FPC trunk, not 3.2.2).

Always compile with per-target output dirs (`-FE<dir> -FU<dir>`) — FPC drops
unit objects in the cwd and a stale object from another target poisons the
next link with misleading "undefined reference" errors. Release flags:
`-O2 -XX -CX -Xs`. Intel macOS (`-Tdarwin -Px86_64`) is known-broken on
FPC 3.2.2 with modern Xcode; don't chase it, it's fixed in FPC trunk.

## Build and verify

```sh
export PPC_CONFIG_PATH=$HOME/fpc/etc PATH=$HOME/fpc/bin:$PATH

# DOM/CSS test suite — must print "ALL TESTS PASS", exit 0
cd tests && fpc -Mdelphi -Fu../src test_dom.pas && ./test_dom

# viewer example (macOS)
cd examples/htmlviewer && fpc -Mdelphi -Fu../../src htmlviewer.pas
./htmlviewer                       # window; clicks print [event] lines
./htmlviewer --snapshot out.png    # self-screenshot for visual verification

# cross smoke test (link check per target)
fpc -Mdelphi -Twin64 -Px86_64 -FE/tmp/w64 -FU/tmp/w64 -Fu../../src ../../tests/test_dom.pas
```

**RULE — the inventory index is the source of truth for "what's done".**
`docs/CSS-PROPERTY-INDEX.md` and `docs/HTML-ELEMENT-INDEX.md` are how anyone (the
user, the next dev, future-you) knows the coverage state. Keep them honest:

- **Update the row in the SAME commit** that changes the behaviour — never leave
  "I'll fix the docs later". A feature isn't done until its row says so.
- **Never mark ✅ without proof** — a passing reftest pair, or a verified runtime
  check (e.g. a `--script` drive + snapshot for interaction). No proof ⇒ 🟡/❌.
- **Audit against the source, not the old tracker.** These docs have carried stale
  rows (❌ items that were actually implemented, ✅ items only parsed). When you
  touch an area, verify every nearby row against `Tina4HTMLDom`/`Tina4HTMLLayout`
  and correct what's wrong right then.
- **Status legend is exact:** ✅ done+proven · 🟡 partial (state the caveat) ·
  📦 parsed-only, never painted/laid out · ❌ not started · ⬜ intentionally out of
  core scope (shell-owned/metadata). Don't blur these.

Verification discipline: real compiles and real runs, never mocks.

- **W3C reftests** — `tools/run-compliance.sh` runs the `examples/compliance/`
  suite (currently 65/65 green). Every CSS/layout change MUST keep it green;
  add a `<id>-test.html` + `<id>-ref.html` pair for each new feature (the ref
  reproduces the pixels from already-supported primitives; a FAIL is a real
  gap, never edit the 0.5% threshold to force a pass).
- **Visual diff** — `tools/compare.sh <page>` stacks a `--snapshot` PNG over
  headless Chrome at 1024×800 for a page.
- **DOM/CSS unit** — extend `tests/test_dom.pas` with revert-detecting
  assertions (mutation-proof, not print-and-pray).
- **Memory** — `tests/leakcheck.pas` built with `-gh` exercises
  parse→layout→refresh→free (synthetic, or any HTML file arg); heaptrc prints
  a dump only if leaks exist, so silence == clean. Run after touching object
  lifetimes.
- Ignore linker noise: `-macosx_version_min renamed`, `-multiply_defined obsolete`.

Latent-bug watch: FPC does NOT zero record/local fields — an uninitialised
`Single` fed to `MeasureText` returns a garbage-huge width (this caused every
inline-block to stack); an uninitialised `Boolean` (e.g. `AppearanceNone`,
`FontWeight`) makes a control randomly render wrong. Initialise **every** field
of a `TInlineItem`/`TTextRun`/style record you construct — including new ones
you add — and default new style fields in BOTH `TComputedStyle.Default` and the
inherit path in `ForTag`.

## Building an app (desktop + mobile)

An app is a project folder — scaffold one with `tools/tina4pascal new <name>`
(a simple name, no slashes/spaces). It generates the shape EVERY app has:

```
main.pas          # program: uses Tina4App.RunApp — the cross-platform host
app.html          # the UI (a Frond/Twig template; {{ vars }} from the context)
src/AppLogic.pas  # your state + actions, as a portable UNIT
tina4.json        # { name, bundleId, main, appUnits: ["AppLogic"] }
```

Store builds read more switches from `tina4.json` (version, icons, team,
`usesNonExemptEncryption`, `ios.backgroundModes`, `macos.category`,
`store.products`, …). They are all in one table in
`docs/TOOLING-DISTRIBUTION.md` ("tina4.json: every setting that changes a store
build"), with the App Review rejections they prevent. Declare only what the app
uses: an unused iOS background mode is a Guideline 2.5.4 rejection.

Two rules make one project build for all six targets:

1. **The host must be `Tina4App.RunApp`, not a hand-rolled shell loop.** RunApp
   is the shared Win/Linux/macOS host AND it implements `--dump-html`, which the
   mobile build uses to render `app.html` into a static asset the phone bundles.
   A Cocoa-only `main.pas` (the old starter) can't cross-compile and can't
   dump-html, so `build ios`/`build android` fail at "rendered HTML is empty".
   `main.pas` should look for `app.html` in the working dir first (dev + the
   dump-html run happen from the project root), then next to the binary.

2. **App logic lives in a UNIT listed in `tina4.json` "appUnits", never inline in
   the program.** The unit registers its `onclick` actions in its `initialization`
   (via `RegisterAction`) and mutates the DOM through `Tina4Builtins`
   (`FindById(BuiltinsRoot,'id')` + `SetElementText` + `BuiltinsDirty`), so it is
   platform-free. On a mobile build the CLI **splices those units into the engine
   library** — it writes the unit list into a staged `app_units.inc` (a
   `{$I app_units.inc}` at the end of `tina4ios.pas` / `tina4jni.pas`'s `uses`),
   adds the project's `src` dirs to the FPC path, and archives the compiled units
   into `libtina4ios.a` (iOS) / `libtina4.so` (Android). An action that only
   exists in the desktop `program` does NOT exist on the phone — put it in an
   appUnit. Inline program logic is fine for desktop-only tools.

`tools/tina4pascal build <target>` targets `macos · windows · linux ·
linux-arm64 · android · ios` (all six cross-compile from a Mac; `build all`
sweeps them). Project unit search dirs are the project root + `src`, `src/app`,
`src/services` on every target — put shared units in `src/`. The mobile builds
also pull the shared `3d/` units (`ThreePascal`), so keep that path in any new
engine-staging invocation. iOS is **device-only** (see the callout under the
toolchain table). The build produces an unsigned `.app` / a debug APK without a
team or device; signing/install is the device-loop verbs below.

**Release (signed artifacts):** `release <android|ios|win64>` inside a project.
`release win64` builds `build/windows/<name>.exe` and Authenticode-signs it with
the Certum EV cert via SimplySign (log into SimplySign Desktop first) — but the
signing front-end differs by host and is NOT interchangeable: the POSIX
`tools/tina4pascal` (macOS/Linux) signs with **osslsigncode + the SimplySign
PKCS#11 module**, while `tools/tina4pascal.ps1` (Windows) signs with
**signtool.exe from the Windows SDK** against the cert SimplySign mounts as a
virtual smart card in `Cert:\CurrentUser\My`. Same cloud cert, two front-ends —
don't port one's incantation to the other. Signing is opportunistic (unsigned +
a hint when no session/SDK), so plain `build windows` stays unsigned; only
`release` signs. See docs/SIGNING.md.

## Device dev loop — always via `tools/tina4pascal`

Do NOT hand-run `xcodebuild` / `devicectl` / `pymobiledevice3` / `adb` — the CLI
wraps them so the workflow is one command and downstream devs get the same. One
verb, five targets (`android · ios · macos · win64 · linux`):

**RULE — tools before hands, and never let the MCP drift.** If you need
anything from the device/app that `tools/tina4pascal` can't yet do, the fix is
to **add that capability to the CLI**, then **expose it as an `@mcp_tool` in
`tools/mcp/src/routes/tina4pascal.py`** — the CLI and the MCP service move in
lockstep. Never solve it with a one-off raw `xcodebuild`/`devicectl`/`adb`/
`pymobiledevice3` invocation; that capability belongs in the tools so the next
person (and the IDE) gets it for free. A one-off is only acceptable to *discover*
the incantation before you wire it in.


```sh
tools/tina4pascal deploy <target>      # build + install/open + launch
tools/tina4pascal launch <target>      # re-foreground the installed app, NO rebuild
tools/tina4pascal debug  <target>      # build → launch → screenshot → tail log
tools/tina4pascal screenshot <target> [out.png]   # grab the app screen (read the PNG to SEE it)
tools/tina4pascal tap   <target> X Y             # drive it: click
tools/tina4pascal swipe <target> X1 Y1 X2 Y2 [ms] # scroll / drag
tools/tina4pascal text  <target> "…"             # type into the focused field
tools/tina4pascal logs  <target> [-f|N]          # on-device log (android app-pid/crash · ios CoreDevice syslog)
tools/tina4pascal keygen [out.jks] [alias]       # Android: one-time release keystore
tools/tina4pascal release                        # Android: release-SIGNED APK (TINA4_KEYSTORE env)
```

- **iOS device detection** is via `xcrun devicectl` (CoreDevice, iOS 17+), not
  USB `idevice_id` — a network-paired iPhone is found automatically. Screenshots
  and `logs ios` go over the same tunnel (`pymobiledevice3`).
- **`deploy android` rebuilds every ABI** (`build.sh` → all-ABI `.so` → APK); do
  NOT hand-build one ABI (`ABIS=arm64-v8a build.sh`) — a 32-bit device then loads
  a stale `.so` and crashes with `UnsatisfiedLinkError`. Let the tool do it.
- On-device native views (`<video>` overlays) are real OS views over the engine's
  placeholder box: iOS `AVPlayerViewController`, macOS `AVPlayerView`, Android
  `VideoView`+`MediaController`, all driven by the engine's `TinaEmbed*` query.

- **iOS** deploys to a *physical iPhone only* — no Simulator (see the device-only
  callout under the toolchain table; do not reach for a simulator). `screenshot
  ios` uses `pymobiledevice3` over the CoreDevice tunnel (iOS 17+, phone
  unlocked) — this is how you SEE the app on device; capture then `Read` the PNG.
- Live input (`tap/swipe/text`) is wired for **Android** today; on iOS/macOS
  `deploy`/`debug`/`screenshot` work now, live input needs a WebDriverAgent /
  in-app bridge (roadmap). `win64`/`linux` cross-compile only (shells pending).
- An **MCP service** (`tools/mcp/`, a tina4-python app) exposes all of the above
  as `@mcp_tool`s for the IDE/an agent: `cd tools/mcp && uv sync &&
  TINA4_DEBUG=true tina4 serve` → `http://localhost:7146/tina4pascal`. It shells
  out to this same CLI, so keep new device capabilities in the CLI and the MCP
  tool inherits them.
- On-device changes: a Pascal (engine) change needs the shell lib rebuilt
  (`deploy`/`debug` do it); an HTML-only change (e.g. `ios/app/showcase.html`)
  just needs the app rebuilt (still `deploy`), no `.a` rebuild.

## Porting from Tina4Delphi

`Tina4HTMLRender.pas` in tina4stack/tina4delphi is the reference
implementation. Port line-for-line where possible; known substitutions:
TAlphaColor→Cardinal ($AARRGGBB kept), strings are UTF-8 AnsiString (entity
decode emits UTF-8), no inline `var` (hoist declarations), no anonymous
methods (unit-level `constref` comparators), Delphi's count-limited
`Split([':'], 2)` truncates the remainder — replicate by hand. Fixes found
while porting flow BOTH ways: report renderer bugs upstream to tina4delphi.

## FPC 3.2.2 landmines

- **Cocoa `.count` is UNSIGNED** — `for i := 0 to arr.count - 1` underflows to
  ~4e9 when count is 0 (then `objectAtIndex(0)` throws NSRangeException and
  terminates the app). Guard `if arr.count = 0 then Exit` first. This once
  crashed EVERY macOS `--snapshot` (a `<video>`-less page) and reddened the whole
  compliance suite. **Corollary: run `tools/run-compliance.sh` after ANY change
  to the core OR a shell — a shell regression silently breaks every snapshot.**
- An NSException (Obj-C) is NOT caught by Pascal `try/except`; it propagates and
  aborts. Validate inputs before Cocoa calls rather than relying on `except`.
- **Never instantiate generics with objcclass types** (`TList<NSImage>`) —
  internal error 2009092303. Use Classes.TList/TStringList with casts.
- Generics.Collections otherwise works and is API-compatible with Delphi's.
- Cocoa shells: `{$modeswitch objectivec1}` + CocoaAll; `isFlipped=True`
  gives HTML's top-left origin; images via NSData/NSImage (OS handles TLS);
  `drawInRect_..._respectFlipped_hints(..., True, nil)` or images flip.
- The renderer owns scrolling — never OS scroll views; shells only deliver
  deltas (`hasPreciseScrollingDeltas` on macOS; legacy wheel ×24).

## Where things live

See [references/codebase-map.md](references/codebase-map.md) for the file
map, docs/ARCHITECTURE.md (in-repo) for the design rationale, and
[references/build-formula.md](references/build-formula.md) for the complete
cross-toolchain formula with every known pitfall and fix.

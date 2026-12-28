# Tina4Pascal — MASTER

The one-page map of the project: what it is, how it's kept honest, and where the
decisions and plans live. Start here.

Tina4Pascal is a Free Pascal engine that renders HTML + CSS natively — its own DOM,
layout and canvas, no WebView — across macOS, Windows, Linux, Android and iOS, from
one codebase. It is the FPC sibling of Tina4Delphi's `TTina4HTMLRender`.

## Architecture in one breath

Three layers, strictly separated (ADR-0001): **core** (pure Pascal renderer) →
**contract** (`Tina4RenderBackend`, abstract virtuals) → **shells** (one per OS).
Apps are HTML, not widgets; interaction is semantic events (ADR-0002). Read
`docs/ARCHITECTURE.md` for the rationale and `skills/tina4pascal-developer/` for the
working guide.

## Verify before you claim

A claimed pass must be a real pass. The harnesses (run with `PPC_CONFIG_PATH=$HOME/fpc/etc`,
`~/fpc/bin` on PATH):

| Check | Command | Bar |
|---|---|---|
| Portable suite | `tools/tina4pascal test` | all suites pass |
| Layout compliance (ours-vs-ours reftests) | `sh tools/run-compliance.sh` | 0 fail |
| Raster reftests | `sh tools/run-raster-tests.sh` | 0 fail |
| **ours-vs-Chrome** (the truth check) | `TINA4_CHROME=… ./tools/compare-all.sh` | ≤2% diff, 0 unexpected |

`docs/CSS-PROPERTY-INDEX.md` and `docs/HTML-ELEMENT-INDEX.md` are the source of
truth for coverage — keep them honest.

## Build & release

- Targets + flags: see `skills/tina4pascal-developer/` (macOS native; `-Twin64`,
  `-Tlinux`, `-Tandroid -Paarch64`, `-Tios -Paarch64`). Toolchain is vendored FPC
  3.2.2 at `~/fpc` via `toolchain/build-crosses.sh` (ADR-0003). iOS is device-only
  (ADR-0005). Android is gradle-free (ADR-0006).
- Release: `tools/release-windows.sh` / `release-macos.sh` — Authenticode + GPG +
  SHA-256 (ADR-0007).

## Planning discipline

Every substantive maintenance task gets a **plan doc**; every lasting design choice
gets an **ADR**. Conventions and templates: [`plan/README.md`](plan/README.md).

### Decisions (ADRs) — `plan/adr/`
- [ADR-0001](plan/adr/0001-three-layer-architecture.md) — three-layer architecture
- [ADR-0002](plan/adr/0002-html-drives-everything.md) — HTML drives everything
- [ADR-0003](plan/adr/0003-vendored-fpc-toolchain.md) — vendored FPC 3.2.2 toolchain
- [ADR-0004](plan/adr/0004-macos-ios-os-tls.md) — macOS/iOS use OS TLS, not OpenSSL
- [ADR-0005](plan/adr/0005-ios-device-only.md) — iOS is device-only
- [ADR-0006](plan/adr/0006-gradle-free-android.md) — gradle-free Android packaging
- [ADR-0007](plan/adr/0007-signed-releases.md) — signed, verifiable releases
- [ADR-0008](plan/adr/0008-text-editing-and-highlighting.md) — `<codearea>`, highlighter registry, text-edit model
- [ADR-0009](plan/adr/0009-inline-script-extract-compile.md) — inline `<script type="text/pascal">` extracted + compiled
- [ADR-0010](plan/adr/0010-code-folding.md) — `<codearea>` code folding by indentation
- [ADR-0011](plan/adr/0011-transform-percent-resolution.md) — `translate()` `%` resolves against the element's own box
- [ADR-0012](plan/adr/0012-onmousemove-event.md) — `onmousemove` DOM event dispatched to app code
- [ADR-0013](plan/adr/0013-builtins-dom-node-api.md) — runtime DOM node primitives in Tina4Builtins
- [ADR-0014](plan/adr/0014-dynamic-node-animation-and-viewport.md) — dynamically-added nodes animate; apps can read the viewport
- [ADR-0015](plan/adr/0015-ios-safe-area-css-values.md) — native safe-area insets flow through CSS environment values
- [ADR-0016](plan/adr/0016-iframe-hosts-the-os-web-view.md) — `<iframe>` hosts the OS's own web view for external content; the engine still has none
- [ADR-0017](plan/adr/0017-in-app-purchases-store-adapters.md) — in-app purchases: one portable contract, a store adapter per platform, a local ledger on desktop
- [ADR-0018](plan/adr/0018-pinned-maven-closures-for-store-sdks.md) — store SDKs (Play, Amazon) from sha256-pinned Maven locks, AARs and manifest merge without Gradle, one store per build, linked only into apps that sell
- [ADR-0019](plan/adr/0019-device-screen-recording.md) — `record android|ios`: device screen video over USB from a CLI-built Tina4 Record app; physical devices win over simulators
- [ADR-0020](plan/adr/0020-export-compliance-from-tina4-json.md) — export compliance: `usesNonExemptEncryption` is the developer's answer; never defaulted
- [ADR-0021](plan/adr/0021-ios-background-modes-opt-in.md) — iOS background modes are opt-in per project; background location answers `unavailable` without the mode
- [ADR-0022](plan/adr/0022-release-check-gates-publish.md) — `release check` audits the built artifact; `publish` uploads nothing that fails it (proposed)

### Drift tracker — `plan/drift/`
- [framework-gaps](plan/drift/framework-gaps.md) — standing table of claim-vs-code gaps; read before promising a capability ([how to maintain](plan/drift/README.md))
- [os-parity](plan/drift/os-parity.md) — per-OS capability matrix (macOS/Win/Linux/iOS/Android)

### Task plans — `plan/`
- [code-editing-highlighting](plan/code-editing-highlighting.md) — `<codearea>` + Tina4Highlight
- [code-folding](plan/code-folding.md) — `<codearea>` indentation folding (Tina4CodeFold)
- [android-emulator-kitchen-sink](plan/android-emulator-kitchen-sink.md)
- [ios-device-tooling-maintenance](plan/ios-device-tooling-maintenance.md)
- [mcp-surface-audit](plan/mcp-surface-audit.md)
- [mobile-scroll-render-optimizations](plan/mobile-scroll-render-optimizations.md)
- [svg-close-path-strokes](plan/svg-close-path-strokes.md) — preserve the closing edge in stroked SVG paths
- [readme-mobile-emulators](plan/readme-mobile-emulators.md)
- [fixed-hit-testing-after-scroll](plan/fixed-hit-testing-after-scroll.md) — restore fixed-control taps after document scrolling
- [ios-safe-area-env-and-footer](plan/ios-safe-area-env-and-footer.md) — expose iOS insets for safe fixed footers
- [purchases](plan/purchases.md) — in-app purchases (App Store, Google Play, Amazon Fire) behind Tina4Purchases
- [device-record](plan/device-record.md) — `tina4pascal record android|ios` for App Review screen recordings
- [app-icons](plan/app-icons.md) — full-bleed default icon; one Mac icon rule for `dev` and `release macos`; built icons tested against their source
- [encryption-declaration](plan/encryption-declaration.md) — `usesNonExemptEncryption` in tina4.json writes the export-compliance key for iOS and Mac (ADR-0020)
- [ios-background-modes](plan/ios-background-modes.md) — iOS background modes only from tina4.json `ios.backgroundModes`; guarded background location (ADR-0021)
- [developer-release-kit](plan/developer-release-kit.md) — `release check`, export errors, `doctor` store access, `store screenshots`, purchase testing (ADR-0022, planning)

## Skills

- `skills/tina4pascal-developer/` — building apps & features, porting, cross-compiling.
- `skills/tina4pascal-maintainer/` — maintaining the library: plan/ADR discipline,
  verification, PR review, releases.

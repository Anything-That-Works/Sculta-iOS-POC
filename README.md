# Sculta iOS POC

Runs [Sculta](https://github.com/wrong-nebula/sculta) (pure-Rust headless 3D modeling engine) **on-device in an iPhone/iPad app**.
Type a `Sculta-Pipe` script → get a studio render, an interactive 3D view, and the engine's manifold/volume report. Fully offline.

```
┌────────────── SwiftUI ──────────────┐
│ TextEditor ─ Run ─ Render │ 3D │ Report │
└───────────────┬─────────────────────┘
                │ await engine.run(script)
        ScultaEngine.swift  (@MainActor)
                │ WKWebView.callAsyncJavaScript
        ┌───────▼────────────── hidden WKWebView ───────────────┐
        │ bridge.mjs → edge.mjs → sculta.wasm (1.4 MB, JIT)     │
        │ eval → exportBytes("stl") + exportViewPngBytes(quad)  │
        └───────┬───────────────────────────────────────────────┘
                │ base64 (STL + PNG)
   STLMesh.swift → SCNGeometry → ModelView (SceneKit, orbit/zoom)
```

## Run it

```bash
brew install xcodegen          # or follow "Manual setup" below
xcodegen generate
open ScultaPOC.xcodeproj       # set your Team under Signing, pick a simulator/device, ⌘R
```

The engine files are already vendored in `ScultaPOC/Web/sculta/` (from upstream `main`, v0.4.6).
`scripts/refresh_sculta.sh` re-pulls them (`SCULTA_REF=<tag>` to pin).

**Manual setup (no XcodeGen):** New Xcode ▸ iOS App (SwiftUI, iOS 16.4+) → delete the template `ContentView`/`App` files →
drag in the five `.swift` files → drag the `Web` folder in as a **folder reference** (blue folder, "Create folder references", target checked).

## What was verified (and what wasn't)

Verified in this sandbox (Node, with WKWebView stubs, running the real `bridge.mjs` + `edge.mjs` + `sculta.wasm`):
- Engine loads from raw WASM bytes; four presets evaluate strict/watertight; first run ≈100 ms (WASM warm-up), later runs ≈5–30 ms.
- `exportBytes("stl")` is **binary STL, Z-up**; PNG render is valid; script errors come back as readable strings.

**Not verified: the Swift/Xcode side.** There is no Swift toolchain in the sandbox, so the Swift files were proofread but never compiled or run. Expect to fix a typo or two on first build. The riskiest pieces, in order:
1. `BundleSchemeHandler` + module loading under the custom `sculta-app://` scheme (if the status line stays on "Loading engine…" or shows an error, open Safari ▸ Develop ▸ *your simulator* ▸ Sculta host — DEBUG builds are inspectable).
2. `callAsyncJavaScript` return-value bridging (dictionary of strings/numbers).
3. SceneKit framing/orientation (model is rotated −90° about X for Z-up → Y-up).

## License ⚠️

Sculta is **GPL-3.0-or-later**. This POC bundles it (`Web/sculta/LICENSE`). Shipping a closed-source app that contains it — particularly through the App Store, whose terms are widely considered incompatible with GPL — isn't straightforward. If this goes beyond a POC, either open-source the app under GPL-compatible terms or ask the author about a commercial license. (Not legal advice.)

## Next steps

- **Native instead of WASM:** the repo is a 6-crate Rust workspace; a thin `staticlib` with a C ABI built for `aarch64-apple-ios{,-sim}` → XCFramework would drop the WebView and base64 hops. Worth it only if profiling says so — WASM here is already single-digit ms for small parts.
- **Agent angle:** Sculta is built for LLM authoring (`engine.spec()` is a ~485-token language reference; a GBNF grammar ships in the repo). Feed `spec()` to an LLM, let it write the script, show the render.
- **Export/share:** `session.exportBytes("step" | "3mf" | "glb")` are available through the same bridge — add a `ShareLink`.
- **Units:** pass `unit: "mm"` in `scultaRun` options (or `units("mm")` in the script).
- SceneKit is in maintenance mode on iOS 26+; use RealityKit for a production viewer.

// Glue between Swift (WKWebView.callAsyncJavaScript) and the Sculta WASM engine.
// Swift calls: await window.scultaRun(script, { strict, size, view, unit })
import { loadSculta } from "./sculta/lib/edge.mjs";

const post = (msg) => {
  try { window.webkit.messageHandlers.scultaStatus.postMessage(msg); } catch (_) { /* not in WKWebView */ }
};

function toBase64(bytes) {
  let bin = "";
  const CHUNK = 0x8000;
  for (let i = 0; i < bytes.length; i += CHUNK) {
    bin += String.fromCharCode.apply(null, bytes.subarray(i, i + CHUNK));
  }
  return btoa(bin);
}

let engine = null;
let session = null;

function run(src, opts = {}) {
  const { strict = true, size = 640, view = "quad", unit } = opts;
  try {
    if (!engine) throw new Error("engine not ready");
    if (session) { try { session.free(); } catch (_) {} }
    session = engine.createSession();
    if (unit) session.setUnit(unit);

    const obs = session.eval(src, { strict });
    if (!obs.ok) return { error: obs.text || "evaluation failed" };

    // Copy out of WASM memory immediately (these are views into the heap).
    const stl = toBase64(session.exportBytes("stl"));
    const png = toBase64(session.exportViewPngBytes({ size, view }));

    return {
      report: obs.text,
      warnings: obs.warnings ?? [],
      elapsedMs: obs.elapsed_ms ?? 0,
      stl,
      png,
    };
  } catch (e) {
    return { error: String((e && e.message) || e) };
  }
}

window.scultaRun = run;

(async () => {
  const res = await fetch(new URL("./sculta/wasm/sculta.wasm", import.meta.url));
  if (!res.ok) throw new Error(`sculta.wasm: HTTP ${res.status}`);
  engine = await loadSculta(await res.arrayBuffer());
  post({ state: "ready" });
})().catch((e) => post({ state: "error", detail: String((e && e.stack) || e) }));

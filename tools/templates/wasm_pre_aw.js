// Zenoo Wasm AudioWorklet (COOP/COEP / SharedArrayBuffer) 事前チェック
(function() {
  if (typeof window === "undefined") return;
  if (typeof SharedArrayBuffer === "undefined" || !window.crossOriginIsolated) {
    var msg = "Error: AudioWorklet ビルドには COOP / COEP HTTP ヘッダが必要です（Cloudflare Pages 等の _headers 設定、または zenoo serve を使用してください）";
    console.error("[Zenoo] AudioWorklet build requires Cross-Origin Isolation (COOP: same-origin, COEP: require-corp).");
    if (typeof Module !== "undefined" && typeof Module.setStatus === "function") {
      Module.setStatus(msg);
    } else if (typeof document !== "undefined") {
      var el = document.getElementById("status");
      if (el) {
        el.style.display = "block";
        el.innerText = msg;
      }
    }
  }
})();

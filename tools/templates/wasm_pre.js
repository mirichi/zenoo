// Zenoo Wasm IDBFS (/save) 自動マウント・永続化ブリッジ
(function() {
  if (typeof Module === "undefined") {
    globalThis.Module = {};
  }
  if (!Module.preRun) {
    Module.preRun = [];
  } else if (!Array.isArray(Module.preRun)) {
    Module.preRun = [Module.preRun];
  }

  Module.preRun.push(function() {
    if (typeof FS === "undefined" || typeof IDBFS === "undefined") return;
    try {
      FS.mkdir("/save");
    } catch (e) {
      // 既に存在する場合は無視
    }
    var mounted = false;
    try {
      FS.mount(IDBFS, {}, "/save");
      mounted = true;
    } catch (e) {
      console.warn("[Zenoo] IDBFS mount failed:", e);
    }
    if (mounted) {
      var addDep = (typeof addRunDependency === "function")
        ? addRunDependency
        : function(id) { if (Module.addRunDependency) Module.addRunDependency(id); };
      var remDep = (typeof removeRunDependency === "function")
        ? removeRunDependency
        : function(id) { if (Module.removeRunDependency) Module.removeRunDependency(id); };

      addDep("zenoo-idbfs");
      try {
        FS.syncfs(true, function(err) {
          if (err) {
            console.warn("[Zenoo] IDBFS initial sync error:", err);
          }
          remDep("zenoo-idbfs");
        });
      } catch (e) {
        console.warn("[Zenoo] IDBFS initial sync failed:", e);
        remDep("zenoo-idbfs");
      }
    }
  });

  if (typeof window !== "undefined") {
    window.__zen_sync_fs = function() {
      if (typeof FS === "undefined" || typeof IDBFS === "undefined") return;
      if (window.__zen_fs_syncing) {
        window.__zen_fs_sync_queued = true;
        return;
      }
      window.__zen_fs_syncing = true;
      try {
        FS.syncfs(false, function(err) {
          window.__zen_fs_syncing = false;
          if (err) {
            console.warn("[Zenoo] IDBFS save sync error:", err);
          }
          if (window.__zen_fs_sync_queued) {
            window.__zen_fs_sync_queued = false;
            window.__zen_sync_fs();
          }
        });
      } catch (e) {
        window.__zen_fs_syncing = false;
      }
    };

    if (!window.__zen_fs_listeners_installed) {
      window.__zen_fs_listeners_installed = true;
      window.addEventListener("pagehide", function() {
        window.__zen_sync_fs();
      });
      if (typeof document !== "undefined") {
        document.addEventListener("visibilitychange", function() {
          if (document.visibilityState === "hidden" || document.hidden) {
            window.__zen_sync_fs();
          }
        });
      }
    }
  }
})();

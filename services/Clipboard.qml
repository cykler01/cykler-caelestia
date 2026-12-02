pragma Singleton
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Models
import qs.services
Singleton {
  id: root
  readonly property alias model: clipModel
  readonly property alias count: clipModel.count
  property alias search: clipModel.search
  readonly property var terminalClasses: ["kitty", "alacritty", "foot", "wezterm", "org.wezfurlong.wezterm", "ghostty", "com.mitchellh.ghostty", "konsole", "gnome-terminal"]
  function pruneExpired(): void { clipModel.pruneExpired(); }
  function copyItem(id: string): void { clipModel.copyItem(id); }
  function pasteItem(id: string): void { clipModel.copyItem(id); pasteTimer.restart(); }
  function togglePin(id: string): void { clipModel.togglePin(id); }
  function removeItem(id: string): void { clipModel.removeItem(id); }
  function clearUnpinned(): void { clipModel.clearUnpinned(); }
  Timer { id: pasteTimer; interval: 65; repeat: false; onTriggered: { const cls = (Hypr.activeToplevel?.lastIpcObject?.class ?? "").toLowerCase(); const isTerm = root.terminalClasses.some(t => cls.includes(t)); Hypr.dispatch("sendshortcut", isTerm ? "CTRL SHIFT, V, activewindow" : "CTRL, V, activewindow"); } }
  ClipboardModel { id: clipModel; enabled: GlobalConfig.launcher.enableClipboard; maxItems: GlobalConfig.launcher.clipboardMaxItems; expire24h: GlobalConfig.launcher.clipboardExpire24h; maxBytes: GlobalConfig.launcher.clipboardMaxBytes }
}

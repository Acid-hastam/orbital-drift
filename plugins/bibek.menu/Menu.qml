import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "MenuModel.js" as MenuModel
import "FuzzySearch.js" as FuzzySearch
import "/usr/share/omarchy/shell/services/AppSearch.js" as AppSearch

Item {
  id: root

  // Injected by omarchy-shell when this plugin is summoned.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  // Plugin lifecycle hooks. The host calls open(payloadJson) after
  // `omarchy-shell shell summon omarchy.menu ...` and close() when hidden.
  property string pendingInitialMenu: "root"

  function open(payloadJson) {
    var payload = ({});
    try {
      payload = JSON.parse(payloadJson || "{}");
    } catch (e) {
      payload = ({});
    }
    if (payload.fontFamily)
      root.fontFamily = payload.fontFamily;
    if (payload.mode === "keybindings") {
      root.openKeybindings();
    } else if (payload.mode === "select" || payload.mode === "input") {
      root.openDmenu(payload);
    } else {
      if (!root.appLibrary)
        root.refreshFallbackHides();
      root.openRoute(payload.initialMenu || payload.menu || "root");
    }
  }

  function close() {
    root.cancel();
  }

  function refresh() {
    root.loadConfigs();
    root.refreshKeybindings();
    return "ok";
  }

  function ping() {
    return "ok";
  }

  property string fontFamily: Style.font.menuFamily
  // JSONC menu definitions. The shell parses both at startup and merges
  // the user file on top of the defaults, so the keybind → IPC → visible
  // path doesn't have to shell out to bash + jq on every open.
  property string defaultMenuPath: omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
  property string userMenuPath: Quickshell.env("HOME") + "/.config/omarchy/extensions/omarchy-menu.jsonc"
  property var defaultMenuItems: []
  property var userMenuItems: []
  property bool opened: false
  property string mode: "menu"
  readonly property bool dmenuActive: mode === "select" || mode === "input" || mode === "keybindings"
  property string dmenuPrompt: ""
  property var dmenuOptions: []
  property string keybindingsRaw: ""
  property var keybindingsEntries: []
  property var keybindingsOptions: []
  property bool keybindingsLoaded: false
  property bool keybindingsRefreshPending: false
  property string selectionFile: ""
  property string doneFile: ""
  property int dmenuWidth: 300
  property int dmenuMaxHeight: 0
  property bool requestActive: false
  property bool rowsLoaded: false
  property string activeMenu: "root"
  property string filterText: ""
  property int selectedIndex: 0
  property bool cursorActive: false
  property int requestSerial: 0
  property int applySerial: 0
  property var items: ({})
  property var itemOrder: []
  property var navStack: []
  property var providersLoaded: ({})
  property var providerQueue: []
  property int providerRevision: 0

  // Shared application engine (entries, hidden filters, icons, launch,
  // removal), owned by the shell and also used by the standalone launcher.
  readonly property var appLibrary: root.shell ? root.shell.appLibrary : null
  property var fallbackHiddenIds: ({})
  property string fallbackConfiguredHides: ""
  property string searchEngineRaw: ""
  property string defaultAgentRaw: ""
  property string agentDirectoryRaw: ""
  property bool sendToAgentEnabled: true

  function fallbackBase() {
    var base = String(root.omarchyPath || "");
    return base.length > 0 ? base : "/usr/share/omarchy";
  }
  function fallbackDesktops() {
    return [Quickshell.env("XDG_CURRENT_DESKTOP"), Quickshell.env("XDG_SESSION_DESKTOP"), Quickshell.env("DESKTOP_SESSION")].filter(function (v) {
      return String(v || "").length > 0;
    }).join(":");
  }
  function fallbackIsHidden(entry) {
    var id = String((entry && entry.id) || "");
    if (!id)
      return true;
    if (id.slice(-8) === ".desktop")
      id = id.slice(0, -8);
    return root.fallbackHiddenIds[id] === true;
  }
  function fallbackEntries(query) {
    var values = [];
    try {
      values = DesktopEntries.applications.values || [];
    } catch (e) {
      return [];
    }
    return AppSearch.sortedEntries(values, query, root.fallbackIsHidden);
  }
  function fallbackName(entry) {
    return AppSearch.entryName(entry);
  }
  function fallbackSubtext(entry) {
    return AppSearch.entrySubtext(entry);
  }
  function fallbackIcon(icon) {
    var value = String(icon || "");
    if (value.length === 0)
      return Quickshell.iconPath("application-x-executable", true);
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0)
      return value;
    if (value.charAt(0) === "/")
      return Util.fileUrl(value);
    var themed = Quickshell.iconPath(value, true);
    if (themed.length > 0)
      return themed;
    return Quickshell.iconPath("application-x-executable", true);
  }
  function fallbackLaunch(appId) {
    var id = String(appId || "");
    if (!id)
      return;
    // Keep the .desktop suffix or ids like org.telegram.desktop won't resolve.
    Quickshell.execDetached(["uwsm-app", "--", "gtk-launch", id + ".desktop"]);
  }
  function fallbackRemove(appId, label) {
    var id = String(appId || "");
    if (!id)
      return;
    Quickshell.execDetached([root.fallbackBase() + "/bin/omarchy-remove-launcher-entry", id, String(label || id)]);
  }
  function refreshAppsIfLoaded() {
    root.providersLoaded["apps"] = true;
    root.mergeAppRows();
  }
  function loadFallbackHides(rawText) {
    var next = ({});
    var lines = String(rawText || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
      var id = lines[i].trim();
      if (id.slice(-8) === ".desktop")
        id = id.slice(0, -8);
      if (id.length > 0)
        next[id] = true;
    }
    root.fallbackHiddenIds = next;
    if (root.providersLoaded["apps"])
      root.mergeAppRows();
  }
  function refreshFallbackHides() {
    fallbackHidesScan.running = false;
    fallbackHidesScan.command = ["bash", root.fallbackBase() + "/shell/services/hidden-entries.sh", root.fallbackDesktops()];
    fallbackHidesScan.running = true;
  }
  function searchEngineTemplate() {
    var raw = String(root.searchEngineRaw || "").trim();
    if (raw.length === 0)
      raw = "google";
    if (raw.indexOf("%s") >= 0)
      return {
        "name": "Web",
        "url": raw
      };
    var presets = {
      "google": ["Google", "https://www.google.com/search?q=%s"],
      "duckduckgo": ["DuckDuckGo", "https://duckduckgo.com/?q=%s"],
      "bing": ["Bing", "https://www.bing.com/search?q=%s"],
      "brave": ["Brave", "https://search.brave.com/search?q=%s"]
    };
    var hit = presets[raw.toLowerCase()];
    if (hit)
      return {
        "name": hit[0],
        "url": hit[1]
      };
    return {
      "name": "Google",
      "url": presets.google[1]
    };
  }
  function searchEngineUrl(query) {
    var template = root.searchEngineTemplate().url;
    return template.replace("%s", encodeURIComponent(query).replace(/'/g, "%27"));
  }

  function configBool(value, fallback) {
    if (typeof value === "boolean")
      return value;
    var text = String(value === undefined || value === null ? "" : value).trim().toLowerCase();
    if (text === "true" || text === "1")
      return true;
    if (text === "false" || text === "0")
      return false;
    return fallback;
  }

  // The default agent's own row in the shipped menu carries the label and icon
  // Omarchy uses for it, so the bottom row matches the Setup > Defaults entry
  // instead of hardcoding a second copy of the agent list.
  function agentEntry() {
    var id = String(root.defaultAgentRaw || "").trim();
    return id ? root.item("setup.default.agent." + id) : null;
  }
  function agentName() {
    var entry = root.agentEntry();
    var fallback = String(root.defaultAgentRaw || "").trim();
    return entry && entry.label ? entry.label : fallback;
  }

  // Blank or "~" means the home directory. Relative paths hang off home so
  // the setting stays portable across machines.
  function agentDirectory() {
    var raw = String(root.agentDirectoryRaw || "").trim();
    var home = Quickshell.env("HOME");
    if (raw.length === 0 || raw === "~")
      return home;
    if (raw.indexOf("~/") === 0)
      return home + raw.slice(1);
    if (raw.charAt(0) === "/")
      return raw;
    return home + "/" + raw;
  }
  // The query goes over stdin, not in an argument list, then gets pasted into
  // the agent's prompt input once its terminal takes focus. Omarchy launches
  // agents with tool-approval prompts disabled, so the agent opens unattended.
  function launchAgent(query) {
    var text = String(query || "");
    if (!text)
      return;
    var base = String(root.omarchyPath || "");
    if (base.length === 0)
      base = "/usr/share/omarchy";
    if (agentProc.running)
      root.killProc(agentProc);
    root.pendingAgentQuery = text;
    agentProc.command = [root.agentScriptPath, base + "/bin/omarchy", Quickshell.env("HOME"), root.agentDirectory(), String(root.utf8Length(text))];
    agentProc.running = true;
    agentWatchdog.restart();
  }

  FileView {
    id: fallbackHidesFile
    path: root.fallbackBase() + "/default/omarchy/launcher.hides"
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.fallbackConfiguredHides = text();
      root.loadFallbackHides(text() + "\n" + fallbackHidesOutput.text);
    }
    onFileChanged: fallbackHidesFile.reload()
    onLoadFailed: {
      root.fallbackConfiguredHides = "";
      root.loadFallbackHides(fallbackHidesOutput.text);
    }
  }
  QtObject {
    id: fallbackHidesOutput
    property string text: ""
  }
  Process {
    id: fallbackHidesScan
    stdout: SplitParser {
      onRead: function (line) {
        fallbackHidesOutput.text += line + "\n";
      }
    }
    onStarted: fallbackHidesOutput.text = ""
    onExited: function (exitCode) {
      if (exitCode !== 0)
        return;
      root.loadFallbackHides(root.fallbackConfiguredHides + "\n" + fallbackHidesOutput.text);
    }
  }
  function loadEngineConfig(rawText) {
    var value = "";
    var agentDirectory = "";
    var sendToAgent = true;
    try {
      var parsed = JSON.parse(String(rawText || ""));
      if (parsed && typeof parsed.searchEngine === "string")
        value = parsed.searchEngine.trim();
      if (parsed && typeof parsed.agentDirectory === "string")
        agentDirectory = parsed.agentDirectory.trim();
      sendToAgent = root.configBool(parsed && parsed.sendToAgent, true);
    } catch (e) {}
    root.searchEngineRaw = value;
    root.agentDirectoryRaw = agentDirectory;
    root.sendToAgentEnabled = sendToAgent;
  }
  property bool deleteConfirmOpen: false
  property var deleteTarget: null
  onOpenedChanged: if (!opened) {
    deleteConfirmOpen = false;
    deleteTarget = null;
  }
  // Orbital Drift A · Slate Stripe + Pixel Sprites helpers (per-icon color on root & submenus).
  function categoryAccent(itemId) {
    var id = String(itemId || "").toLowerCase();
    // Exact root categories
    if (id === "apps") return "#5ce1e6";
    if (id === "appearance") return "#b38cd9";
    if (id === "trigger") return "#6cb4f5";
    if (id === "setup") return "#f0be67";
    if (id === "install") return "#6fd6a7";
    if (id === "remove") return "#e06c75";
    if (id === "update") return "#6fd6a7";
    if (id === "learn") return "#91cbff";
    if (id === "system") return "#e08456";
    // Per-submenu semantic colors (unique accent spread across sibling rows)
    if (id.indexOf("background") >= 0 || id.indexOf("wallpaper") >= 0 || id.indexOf("image") >= 0) return "#6fd6a7";
    if (id.indexOf("font") >= 0) return "#f0be67";
    if (id.indexOf("icons") >= 0) return "#5ce1e6";
    if (id.indexOf("top-bar") >= 0) return "#6cb4f5";
    if (id.indexOf("dock") >= 0) return "#e08456";
    if (id.indexOf("workspace") >= 0) return "#5ce1e6";
    if (id.indexOf("branding") >= 0) return "#e06c75";
    if (id.indexOf("windows") >= 0) return "#91cbff";
    if (id.indexOf("theme") >= 0 || id.indexOf("style") >= 0) return "#b38cd9";
    if (id.indexOf("animation") >= 0) return "#f0be67";
    if (id.indexOf("emoji") >= 0) return "#f0be67";
    if (id.indexOf("reminder") >= 0) return "#e08456";
    if (id.indexOf("toggle") >= 0) return "#6fd6a7";
    if (id.indexOf("transcode") >= 0) return "#b38cd9";
    if (id.indexOf("capture") >= 0) return "#5ce1e6";
    if (id.indexOf("clipboard") >= 0) return "#f0be67";
    if (id.indexOf("share") >= 0) return "#6cb4f5";
    if (id.indexOf("tests") >= 0) return "#91cbff";
    if (id.indexOf("hardware") >= 0) return "#e06c75";
    if (id.indexOf("dictation") >= 0) return "#e06c75";
    if (id.indexOf("herdr") >= 0) return "#b38cd9";
    if (id.indexOf("keybinding") >= 0) return "#f0be67";
    if (id.indexOf("keyboard") >= 0) return "#f0be67";
    if (id.indexOf("input") >= 0) return "#5ce1e6";
    if (id.indexOf("network") >= 0) return "#6cb4f5";
    if (id.indexOf("browser") >= 0) return "#5ce1e6";
    if (id.indexOf("webapp") >= 0) return "#6cb4f5";
    if (id.indexOf("region") >= 0) return "#91cbff";
    if (id.indexOf("default") >= 0) return "#f0be67";
    if (id.indexOf("git") >= 0) return "#e08456";
    if (id.indexOf("config") >= 0) return "#5ce1e6";
    if (id.indexOf("plugin") >= 0) return "#b38cd9";
    if (id.indexOf("lock") >= 0) return "#f0be67";
    if (id.indexOf("firmware") >= 0) return "#e08456";
    if (id.indexOf("password") >= 0) return "#f0be67";
    if (id.indexOf("security") >= 0) return "#e06c75";
    if (id.indexOf("gaming") >= 0 || id.indexOf("games") >= 0) return "#6fd6a7";
    if (id.indexOf(".ai") >= 0 || id.indexOf("agent") >= 0) return "#5ce1e6";
    if (id.indexOf("aur") >= 0) return "#6cb4f5";
    if (id.indexOf("cli") >= 0) return "#6fd6a7";
    if (id.indexOf("tui") >= 0) return "#91cbff";
    if (id.indexOf("terminal") >= 0) return "#5ce1e6";
    if (id.indexOf("development") >= 0) return "#f0be67";
    if (id.indexOf("editor") >= 0) return "#b38cd9";
    if (id.indexOf("preinstall") >= 0) return "#91cbff";
    if (id.indexOf("service") >= 0) return "#e08456";
    if (id.indexOf("factory-reset") >= 0) return "#e06c75";
    if (id.indexOf("package") >= 0) return "#e08456";
    if (id.indexOf("screensaver") >= 0) return "#6cb4f5";
    if (id.indexOf("hibernate") >= 0) return "#91cbff";
    if (id.indexOf("suspend") >= 0) return "#b38cd9";
    if (id.indexOf("logout") >= 0) return "#f0be67";
    if (id.indexOf("snapshot") >= 0) return "#91cbff";
    if (id.indexOf("process") >= 0) return "#5ce1e6";
    if (id.indexOf("reboot") >= 0) return "#6fd6a7";
    if (id.indexOf("shutdown") >= 0) return "#e06c75";
    if (id.indexOf("channel") >= 0) return "#b38cd9";
    if (id.indexOf("time") >= 0) return "#f0be67";
    if (id.indexOf("kernel") >= 0) return "#e08456";
    if (id.indexOf("hyprland") >= 0) return "#5ce1e6";
    if (id.indexOf("community") >= 0) return "#6fd6a7";
    if (id.indexOf("about") >= 0) return "#91cbff";
    // Category fallbacks
    var top = id.split(".")[0];
    if (top === "apps") return "#5ce1e6";
    if (top === "appearance") return "#b38cd9";
    if (top === "trigger") return "#6cb4f5";
    if (top === "setup") return "#f0be67";
    if (top === "install") return "#6fd6a7";
    if (top === "remove") return "#e06c75";
    if (top === "update") return "#6fd6a7";
    if (top === "learn") return "#91cbff";
    if (top === "system") return "#e08456";
    return "#485182";
  }
  function resolvePixelSprite(itemId) {
    var id = String(itemId || "").toLowerCase();
    if (!id || id.indexOf("dmenu.") === 0 || id === "calc.result" || id === "search.web" || id === "agent.prompt")
      return "";
    if (id.indexOf("apps.") === 0)
      return "";
    // Exact root categories
    if (id === "apps" || id === "appearance" || id === "trigger"
      || id === "setup" || id === "install" || id === "remove"
      || id === "update" || id === "learn" || id === "system")
      return id;
    // Specific submenu keyword mappings (zero duplicates across all 8 submenus)
    if (id.indexOf("background") >= 0 || id.indexOf("wallpaper") >= 0 || id.indexOf("image") >= 0) return "wallpaper";
    if (id.indexOf("font") >= 0) return "font";
    if (id.indexOf("icons") >= 0) return "icons";
    if (id.indexOf("branding") >= 0) return "branding";
    if (id.indexOf("theme") >= 0 || id.indexOf("style") >= 0) return "appearance";
    if (id.indexOf("top-bar") >= 0) return "topbar";
    if (id.indexOf("dock") >= 0) return "dock";
    if (id.indexOf("workspace") >= 0 || id.indexOf("hyprland") >= 0) return "layout";
    if (id.indexOf("windows") >= 0 || id.indexOf("screensaver") >= 0) return "window";
    if (id.indexOf("animation") >= 0) return "spark";
    if (id.indexOf("emoji") >= 0) return "smile";
    if (id.indexOf("reminder") >= 0) return "bell";
    if (id.indexOf("toggle") >= 0) return "switch";
    if (id.indexOf("transcode") >= 0) return "film";
    if (id.indexOf("capture") >= 0) return "camera";
    if (id.indexOf("clipboard") >= 0) return "clipboard";
    if (id.indexOf("share") >= 0) return "share";
    if (id.indexOf("tests") >= 0) return "flask";
    if (id.indexOf("dictation") >= 0) return "mic";
    if (id.indexOf("herdr") >= 0) return "herdr";
    if (id.indexOf("keybinding") >= 0 || id.indexOf("keyboard") >= 0) return "keyboard";
    if (id.indexOf("input") >= 0) return "mouse";
    if (id.indexOf("network") >= 0) return "wifi";
    if (id.indexOf("browser") >= 0) return "browser";
    if (id.indexOf("webapp") >= 0) return "network";
    if (id.indexOf("region") >= 0) return "globe";
    if (id.indexOf("default") >= 0) return "star";
    if (id.indexOf("git") >= 0) return "git";
    if (id.indexOf("config") >= 0) return "sliders";
    if (id.indexOf("plugin") >= 0) return "puzzle";
    if (id.indexOf("firmware") >= 0) return "setup";
    if (id.indexOf("password") >= 0) return "key";
    if (id.indexOf("lock") >= 0 || id.indexOf("security") >= 0) return "shield";
    if (id.indexOf("gaming") >= 0 || id.indexOf("games") >= 0) return "gamepad";
    if (id.indexOf(".ai") >= 0 || id.indexOf("agent") >= 0) return "bot";
    if (id.indexOf("aur") >= 0) return "aur";
    if (id.indexOf("cli") >= 0) return "cli";
    if (id.indexOf("tui") >= 0) return "layers";
    if (id.indexOf("terminal") >= 0) return "terminal";
    if (id.indexOf("development") >= 0) return "code";
    if (id.indexOf("editor") >= 0) return "pencil";
    if (id.indexOf("preinstall") >= 0) return "wrench";
    if (id.indexOf("service") >= 0) return "service";
    if (id.indexOf("factory-reset") >= 0) return "skull";
    if (id.indexOf("package") >= 0) return "package";
    if (id.indexOf("hibernate") >= 0) return "flake";
    if (id.indexOf("suspend") >= 0) return "moon";
    if (id.indexOf("logout") >= 0) return "logout";
    if (id.indexOf("snapshot") >= 0) return "history";
    if (id.indexOf("process") >= 0) return "process";
    if (id.indexOf("reboot") >= 0) return "update";
    if (id.indexOf("shutdown") >= 0) return "system";
    if (id.indexOf("channel") >= 0) return "tag";
    if (id.indexOf("time") >= 0) return "clock";
    if (id.indexOf("kernel") >= 0) return "chip";
    if (id.indexOf("hardware") >= 0) return id.indexOf("trigger.") === 0 ? "chip" : "wrench";
    if (id.indexOf("about") >= 0 || id.indexOf("community") >= 0) return "info";
    // Category fallbacks
    var top = id.split(".")[0];
    if (top === "remove") return "remove";
    if (top === "install") return "install";
    if (top === "update") return "update";
    if (top === "learn") return "learn";
    if (top === "setup") return "setup";
    if (top === "appearance") return "appearance";
    if (top === "trigger") return "trigger";
    if (top === "system") return "system";
    return "";
  }

  component MenuPixelSprite: Item {
    id: spr
    property string spriteId: ""
    property color tint: "#5ce1e6"
    property color bgPunch: "#0a0c1a"
    property bool active: false

    implicitWidth: 16
    implicitHeight: 16
    width: 16
    height: 16

    // apps: 3x3 pixel cartridge grid
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "apps"
      Rectangle { x: 0;  y: 0;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 6;  y: 0;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 12; y: 0;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 0;  y: 6;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 6;  y: 6;  width: 4; height: 4; color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 12; y: 6;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 0;  y: 12; width: 4; height: 4; color: spr.tint }
      Rectangle { x: 6;  y: 12; width: 4; height: 4; color: spr.tint }
      Rectangle { x: 12; y: 12; width: 4; height: 4; color: spr.tint }
    }

    // appearance: pixel painter palette with colored paint dots
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "appearance"
      Rectangle { x: 4; y: 2;  width: 8;  height: 2; color: spr.tint }
      Rectangle { x: 2; y: 4;  width: 12; height: 2; color: spr.tint }
      Rectangle { x: 0; y: 6;  width: 16; height: 4; color: spr.tint }
      Rectangle { x: 2; y: 10; width: 10; height: 2; color: spr.tint }
      Rectangle { x: 4; y: 12; width: 6;  height: 2; color: spr.tint }
      // Paint dots & thumb hole
      Rectangle { x: 4;  y: 4; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#f0be67" }
      Rectangle { x: 8;  y: 4; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#5ce1e6" }
      Rectangle { x: 2;  y: 8; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#e06c75" }
      Rectangle { x: 10; y: 8; width: 2; height: 2; color: spr.bgPunch }
    }

    // trigger: pixel launch rocket
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "trigger"
      Rectangle { x: 7;  y: 0;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 5;  y: 2;  width: 6; height: 2; color: spr.tint }
      Rectangle { x: 4;  y: 4;  width: 8; height: 6; color: spr.tint }
      Rectangle { x: 6;  y: 5;  width: 4; height: 3; color: spr.active ? spr.bgPunch : "#f4f7ff" }
      Rectangle { x: 2;  y: 8;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 12; y: 8;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 6;  y: 10; width: 4; height: 2; color: spr.tint }
      Rectangle { x: 6;  y: 12; width: 4; height: 2; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 7;  y: 14; width: 2; height: 2; color: spr.active ? spr.tint : "#ffd580" }
    }

    // setup: symmetric 8-bit pixel gear
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "setup"
      Rectangle { x: 6;  y: 0;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 6;  y: 12; width: 4; height: 4; color: spr.tint }
      Rectangle { x: 0;  y: 6;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 12; y: 6;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 2;  y: 2;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 12; y: 2;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 2;  y: 12; width: 2; height: 2; color: spr.tint }
      Rectangle { x: 12; y: 12; width: 2; height: 2; color: spr.tint }
      Rectangle { x: 4;  y: 4;  width: 8; height: 8; color: spr.tint }
      Rectangle { x: 6;  y: 6;  width: 4; height: 4; color: spr.bgPunch }
    }

    // install: pixel download arrow into cartridge tray
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "install"
      Rectangle { x: 6;  y: 0;  width: 4;  height: 6; color: spr.tint }
      Rectangle { x: 3;  y: 6;  width: 10; height: 2; color: spr.tint }
      Rectangle { x: 5;  y: 8;  width: 6;  height: 2; color: spr.tint }
      Rectangle { x: 7;  y: 10; width: 2;  height: 2; color: spr.active ? spr.tint : "#ffd580" }
      Rectangle { x: 0;  y: 10; width: 2;  height: 6; color: spr.tint }
      Rectangle { x: 14; y: 10; width: 2;  height: 6; color: spr.tint }
      Rectangle { x: 0;  y: 14; width: 16; height: 2; color: spr.tint }
    }

    // remove: crisp 8-bit trash bin
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "remove"
      Rectangle { x: 6; y: 0;  width: 4;  height: 2;  color: spr.tint }
      Rectangle { x: 2; y: 2;  width: 12; height: 2;  color: spr.tint }
      Rectangle { x: 3; y: 5;  width: 10; height: 10; color: spr.tint }
      Rectangle { x: 5; y: 7;  width: 2;  height: 6;  color: spr.bgPunch }
      Rectangle { x: 9; y: 7;  width: 2;  height: 6;  color: spr.bgPunch }
    }

    // update: opposing pixel sync arrows
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "update"
      Rectangle { x: 4;  y: 2;  width: 8; height: 2; color: spr.tint }
      Rectangle { x: 2;  y: 4;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 10; y: 0;  width: 2; height: 6; color: spr.tint }
      Rectangle { x: 12; y: 2;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 4;  y: 12; width: 8; height: 2; color: spr.tint }
      Rectangle { x: 12; y: 8;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 4;  y: 10; width: 2; height: 6; color: spr.tint }
      Rectangle { x: 2;  y: 12; width: 2; height: 2; color: spr.tint }
    }

    // learn: open pixel manual with gold star spark
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "learn"
      Rectangle { x: 7;  y: 0; width: 2; height: 2; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 1;  y: 4; width: 6; height: 10; color: spr.tint }
      Rectangle { x: 9;  y: 4; width: 6; height: 10; color: spr.tint }
      Rectangle { x: 7;  y: 5; width: 2; height: 10; color: spr.active ? spr.tint : "#dfe6fa" }
      Rectangle { x: 2;  y: 6; width: 4; height: 1; color: spr.bgPunch }
      Rectangle { x: 2;  y: 9; width: 4; height: 1; color: spr.bgPunch }
      Rectangle { x: 10; y: 6; width: 4; height: 1; color: spr.bgPunch }
      Rectangle { x: 10; y: 9; width: 4; height: 1; color: spr.bgPunch }
    }

    // system: pixel power emblem
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "system"
      Rectangle { x: 7;  y: 1;  width: 2; height: 7; color: spr.active ? spr.tint : "#ffd580" }
      Rectangle { x: 4;  y: 3;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 10; y: 3;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 2;  y: 5;  width: 2; height: 7; color: spr.tint }
      Rectangle { x: 12; y: 5;  width: 2; height: 7; color: spr.tint }
      Rectangle { x: 4;  y: 12; width: 2; height: 2; color: spr.tint }
      Rectangle { x: 10; y: 12; width: 2; height: 2; color: spr.tint }
      Rectangle { x: 6;  y: 14; width: 4; height: 2; color: spr.tint }
    }

    // wallpaper: framed pixel mountain + sun
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "wallpaper"
      Rectangle { x: 0;  y: 2;  width: 16; height: 12; color: spr.tint }
      Rectangle { x: 2;  y: 4;  width: 12; height: 8;  color: spr.bgPunch }
      Rectangle { x: 10; y: 5;  width: 2;  height: 2;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 3;  y: 9;  width: 6;  height: 3;  color: spr.active ? spr.tint : "#6fd6a7" }
      Rectangle { x: 5;  y: 7;  width: 2;  height: 2;  color: spr.active ? spr.tint : "#6fd6a7" }
      Rectangle { x: 9;  y: 8;  width: 4;  height: 4;  color: spr.active ? spr.tint : "#5ce1e6" }
    }

    // font: crisp serif pixel T/A glyph
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "font"
      Rectangle { x: 2; y: 2;  width: 12; height: 2; color: spr.tint }
      Rectangle { x: 2; y: 4;  width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 12; y: 4; width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 7; y: 4;  width: 2;  height: 9; color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 4; y: 13; width: 8;  height: 2; color: spr.tint }
    }

    // window: retro pixel frame with title dots
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "window"
      Rectangle { x: 0; y: 2; width: 16; height: 12; color: spr.tint }
      Rectangle { x: 2; y: 6; width: 12; height: 6;  color: spr.bgPunch }
      Rectangle { x: 2; y: 3; width: 2;  height: 2;  color: spr.active ? spr.bgPunch : "#e06c75" }
      Rectangle { x: 5; y: 3; width: 2;  height: 2;  color: spr.active ? spr.bgPunch : "#f0be67" }
      Rectangle { x: 8; y: 3; width: 2;  height: 2;  color: spr.active ? spr.bgPunch : "#6fd6a7" }
    }

    // spark: 8-bit star sparkle
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "spark"
      Rectangle { x: 7;  y: 0;  width: 2;  height: 16; color: spr.tint }
      Rectangle { x: 0;  y: 7;  width: 16; height: 2;  color: spr.tint }
      Rectangle { x: 4;  y: 4;  width: 8;  height: 8;  color: spr.tint }
      Rectangle { x: 6;  y: 6;  width: 4;  height: 4;  color: spr.active ? spr.bgPunch : "#f4f7ff" }
    }

    // camera: pixel camera housing + lens
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "camera"
      Rectangle { x: 5; y: 2; width: 6;  height: 2;  color: spr.tint }
      Rectangle { x: 1; y: 4; width: 14; height: 10; color: spr.tint }
      Rectangle { x: 5; y: 6; width: 6;  height: 6;  color: spr.bgPunch }
      Rectangle { x: 7; y: 8; width: 2;  height: 2;  color: spr.active ? spr.tint : "#5ce1e6" }
      Rectangle { x: 12; y: 5; width: 2; height: 2;  color: spr.active ? spr.bgPunch : "#e06c75" }
    }

    // clipboard: pixel board + clip + text lines
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "clipboard"
      Rectangle { x: 5; y: 0; width: 6;  height: 3;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 2; y: 2; width: 12; height: 13; color: spr.tint }
      Rectangle { x: 4; y: 5; width: 8;  height: 8;  color: spr.bgPunch }
      Rectangle { x: 5; y: 6; width: 6;  height: 2;  color: spr.tint }
      Rectangle { x: 5; y: 9; width: 4;  height: 2;  color: spr.tint }
    }

    // keyboard: compact pixel keycap deck
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "keyboard"
      Rectangle { x: 0; y: 3; width: 16; height: 10; color: spr.tint }
      Rectangle { x: 2; y: 5; width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 5; y: 5; width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 8; y: 5; width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 11; y: 5; width: 3; height: 2;  color: spr.bgPunch }
      Rectangle { x: 2; y: 9; width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 5; y: 9; width: 6;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 12; y: 9; width: 2; height: 2;  color: spr.bgPunch }
    }

    // network: pixel globe / relay grid
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "network"
      Rectangle { x: 4; y: 1;  width: 8;  height: 2; color: spr.tint }
      Rectangle { x: 2; y: 3;  width: 12; height: 10; color: spr.tint }
      Rectangle { x: 4; y: 13; width: 8;  height: 2; color: spr.tint }
      Rectangle { x: 4; y: 4;  width: 8;  height: 8; color: spr.bgPunch }
      Rectangle { x: 7; y: 2;  width: 2;  height: 12; color: spr.tint }
      Rectangle { x: 2; y: 7;  width: 12; height: 2; color: spr.tint }
    }

    // shield: pixel lock / security shield
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "shield"
      Rectangle { x: 5; y: 1;  width: 6;  height: 2; color: spr.tint }
      Rectangle { x: 4; y: 3;  width: 2;  height: 4; color: spr.tint }
      Rectangle { x: 10; y: 3; width: 2;  height: 4; color: spr.tint }
      Rectangle { x: 2; y: 6;  width: 12; height: 9; color: spr.tint }
      Rectangle { x: 7; y: 9;  width: 2;  height: 4; color: spr.bgPunch }
      Rectangle { x: 6; y: 9;  width: 4;  height: 2; color: spr.bgPunch }
    }

    // terminal: retro >_ prompt screen
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "terminal"
      Rectangle { x: 0; y: 2; width: 16; height: 12; color: spr.tint }
      Rectangle { x: 2; y: 4; width: 12; height: 8;  color: spr.bgPunch }
      Rectangle { x: 3; y: 5; width: 2;  height: 2;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 5; y: 7; width: 2;  height: 2;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 3; y: 9; width: 2;  height: 2;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 8; y: 9; width: 5;  height: 2;  color: spr.active ? spr.tint : "#5ce1e6" }
    }

    // gamepad: retro pixel controller
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "gamepad"
      Rectangle { x: 2; y: 4; width: 12; height: 8; color: spr.tint }
      Rectangle { x: 0; y: 6; width: 16; height: 5; color: spr.tint }
      Rectangle { x: 3; y: 6; width: 2;  height: 4; color: spr.bgPunch }
      Rectangle { x: 2; y: 7; width: 4;  height: 2; color: spr.bgPunch }
      Rectangle { x: 10; y: 6; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#e06c75" }
      Rectangle { x: 12; y: 8; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#6fd6a7" }
    }

    // bot: tiny Space Bot pixel head
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "bot"
      Rectangle { x: 3; y: 1;  width: 2;  height: 3; color: spr.tint }
      Rectangle { x: 11; y: 1; width: 2;  height: 3; color: spr.tint }
      Rectangle { x: 1; y: 4;  width: 14; height: 10; color: spr.tint }
      Rectangle { x: 3; y: 7;  width: 10; height: 4; color: spr.bgPunch }
      Rectangle { x: 4; y: 8;  width: 2;  height: 2; color: spr.active ? spr.tint : "#5ce1e6" }
      Rectangle { x: 10; y: 8; width: 2;  height: 2; color: spr.active ? spr.tint : "#5ce1e6" }
    }

    // package: pixel crate / box
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "package"
      Rectangle { x: 1; y: 2; width: 14; height: 12; color: spr.tint }
      Rectangle { x: 1; y: 5; width: 14; height: 2;  color: spr.bgPunch }
      Rectangle { x: 7; y: 2; width: 2;  height: 12; color: spr.bgPunch }
    }

    // info: pixel i badge
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "info"
      Rectangle { x: 2; y: 1; width: 12; height: 14; color: spr.tint }
      Rectangle { x: 7; y: 3; width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 7; y: 7; width: 2;  height: 6;  color: spr.bgPunch }
    }

    // moon: pixel crescent moon
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "moon"
      Rectangle { x: 4; y: 1;  width: 6; height: 2; color: spr.tint }
      Rectangle { x: 2; y: 3;  width: 6; height: 10; color: spr.tint }
      Rectangle { x: 4; y: 13; width: 8; height: 2; color: spr.tint }
      Rectangle { x: 8; y: 11; width: 4; height: 2; color: spr.tint }
      Rectangle { x: 10; y: 3; width: 2; height: 2; color: spr.active ? spr.tint : "#f0be67" }
    }

    // logout: pixel door + exit arrow
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "logout"
      Rectangle { x: 1; y: 1;  width: 7; height: 14; color: spr.tint }
      Rectangle { x: 3; y: 3;  width: 5; height: 10; color: spr.bgPunch }
      Rectangle { x: 6; y: 7;  width: 8; height: 2;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 11; y: 5; width: 2; height: 6;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 13; y: 7; width: 2; height: 2;  color: spr.active ? spr.tint : "#f0be67" }
    }

    // topbar: screen frame with gold top rail
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "topbar"
      Rectangle { x: 0; y: 2; width: 16; height: 12; color: spr.tint }
      Rectangle { x: 2; y: 6; width: 12; height: 6;  color: spr.bgPunch }
      Rectangle { x: 2; y: 3; width: 12; height: 2;  color: spr.active ? spr.bgPunch : "#f0be67" }
    }

    // dock: screen frame with bottom icon rail
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "dock"
      Rectangle { x: 0; y: 2; width: 16; height: 12; color: spr.tint }
      Rectangle { x: 2; y: 4; width: 12; height: 6;  color: spr.bgPunch }
      Rectangle { x: 3; y: 10; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#5ce1e6" }
      Rectangle { x: 7; y: 10; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#f0be67" }
      Rectangle { x: 11; y: 10; width: 2; height: 2; color: spr.active ? spr.bgPunch : "#6fd6a7" }
    }

    // layout: asymmetric tiling workspace panes
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "layout"
      Rectangle { x: 1; y: 2; width: 7; height: 12; color: spr.tint }
      Rectangle { x: 10; y: 2; width: 5; height: 5; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 10; y: 9; width: 5; height: 5; color: spr.active ? spr.tint : "#b38cd9" }
    }

    // branding: pixel crest badge with star spark
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "branding"
      Rectangle { x: 6; y: 0; width: 4; height: 4; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 2; y: 4; width: 12; height: 9; color: spr.tint }
      Rectangle { x: 4; y: 13; width: 8; height: 2; color: spr.tint }
      Rectangle { x: 6; y: 6; width: 4; height: 4; color: spr.active ? spr.bgPunch : "#5ce1e6" }
    }

    // git: branching commit graph nodes
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "git"
      Rectangle { x: 2;  y: 1;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 3;  y: 5;  width: 2; height: 6; color: spr.tint }
      Rectangle { x: 2;  y: 11; width: 4; height: 4; color: spr.tint }
      Rectangle { x: 10; y: 3;  width: 4; height: 4; color: spr.active ? spr.tint : "#5ce1e6" }
      Rectangle { x: 11; y: 7;  width: 2; height: 3; color: spr.tint }
      Rectangle { x: 5;  y: 8;  width: 6; height: 2; color: spr.tint }
    }

    // sliders: 3 horizontal mixer/config faders
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "sliders"
      Rectangle { x: 1; y: 3;  width: 14; height: 2; color: spr.tint }
      Rectangle { x: 9; y: 1;  width: 4;  height: 6; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 1; y: 8;  width: 14; height: 2; color: spr.tint }
      Rectangle { x: 3; y: 6;  width: 4;  height: 6; color: spr.active ? spr.tint : "#b38cd9" }
      Rectangle { x: 1; y: 13; width: 14; height: 2; color: spr.tint }
      Rectangle { x: 10; y: 11; width: 4; height: 5; color: spr.active ? spr.tint : "#6fd6a7" }
    }

    // puzzle: plugin block
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "puzzle"
      Rectangle { x: 6;  y: 0;  width: 4; height: 3; color: spr.tint }
      Rectangle { x: 1;  y: 3;  width: 11; height: 11; color: spr.tint }
      Rectangle { x: 12; y: 6;  width: 3; height: 4; color: spr.tint }
      Rectangle { x: 4;  y: 11; width: 4; height: 3; color: spr.bgPunch }
      Rectangle { x: 4;  y: 5;  width: 4; height: 4; color: spr.active ? spr.bgPunch : "#f0be67" }
    }

    // mouse: compact pointer device
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "mouse"
      Rectangle { x: 4; y: 1;  width: 8;  height: 14; color: spr.tint }
      Rectangle { x: 2; y: 3;  width: 12; height: 10; color: spr.tint }
      Rectangle { x: 7; y: 2;  width: 2;  height: 5;  color: spr.bgPunch }
      Rectangle { x: 3; y: 6;  width: 10; height: 1;  color: spr.bgPunch }
      Rectangle { x: 7; y: 3;  width: 2;  height: 2;  color: spr.active ? spr.tint : "#f0be67" }
    }

    // globe: region map sphere
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "globe"
      Rectangle { x: 4; y: 1;  width: 8;  height: 14; color: spr.tint }
      Rectangle { x: 2; y: 3;  width: 12; height: 10; color: spr.tint }
      Rectangle { x: 4; y: 3;  width: 4;  height: 4;  color: spr.active ? spr.bgPunch : "#6fd6a7" }
      Rectangle { x: 8; y: 7;  width: 4;  height: 5;  color: spr.active ? spr.bgPunch : "#6fd6a7" }
      Rectangle { x: 4; y: 10; width: 2;  height: 3;  color: spr.active ? spr.bgPunch : "#f0be67" }
    }

    // star: defaults / favorites
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "star"
      Rectangle { x: 7; y: 0;  width: 2;  height: 4; color: spr.tint }
      Rectangle { x: 5; y: 4;  width: 6;  height: 2; color: spr.tint }
      Rectangle { x: 1; y: 6;  width: 14; height: 2; color: spr.tint }
      Rectangle { x: 3; y: 8;  width: 10; height: 2; color: spr.tint }
      Rectangle { x: 4; y: 10; width: 3;  height: 4; color: spr.tint }
      Rectangle { x: 9; y: 10; width: 3;  height: 4; color: spr.tint }
      Rectangle { x: 6; y: 6;  width: 4;  height: 2; color: spr.active ? spr.bgPunch : "#f4f7ff" }
    }

    // icons: 2x2 colored pixel swatches
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "icons"
      Rectangle { x: 1; y: 1; width: 6; height: 6; color: spr.tint }
      Rectangle { x: 9; y: 1; width: 6; height: 6; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 1; y: 9; width: 6; height: 6; color: spr.active ? spr.tint : "#b38cd9" }
      Rectangle { x: 9; y: 9; width: 6; height: 6; color: spr.active ? spr.tint : "#6fd6a7" }
    }

    // wifi: signal arcs
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "wifi"
      Rectangle { x: 1; y: 3;  width: 14; height: 2; color: spr.tint }
      Rectangle { x: 0; y: 5;  width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 14; y: 5; width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 3; y: 7;  width: 10; height: 2; color: spr.tint }
      Rectangle { x: 5; y: 10; width: 6;  height: 2; color: spr.tint }
      Rectangle { x: 6; y: 13; width: 4;  height: 3; color: spr.active ? spr.tint : "#f0be67" }
    }

    // film: transcode video strip
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "film"
      Rectangle { x: 1;  y: 2;  width: 14; height: 12; color: spr.tint }
      Rectangle { x: 4;  y: 4;  width: 8;  height: 8;  color: spr.bgPunch }
      Rectangle { x: 2;  y: 4;  width: 1;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 2;  y: 10; width: 1;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 13; y: 4;  width: 1;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 13; y: 10; width: 1;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 6;  y: 6;  width: 4;  height: 4;  color: spr.active ? spr.tint : "#f0be67" }
    }

    // smile: pixel emoji face
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "smile"
      Rectangle { x: 3; y: 1;  width: 10; height: 14; color: spr.tint }
      Rectangle { x: 1; y: 3;  width: 14; height: 10; color: spr.tint }
      Rectangle { x: 4; y: 5;  width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 10; y: 5; width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 4; y: 9;  width: 2;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 6; y: 11; width: 4;  height: 2;  color: spr.bgPunch }
      Rectangle { x: 10; y: 9; width: 2;  height: 2;  color: spr.bgPunch }
    }

    // bell: reminder alert bell
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "bell"
      Rectangle { x: 7; y: 0;  width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 4; y: 2;  width: 8;  height: 3; color: spr.tint }
      Rectangle { x: 3; y: 5;  width: 10; height: 5; color: spr.tint }
      Rectangle { x: 1; y: 10; width: 14; height: 2; color: spr.tint }
      Rectangle { x: 6; y: 13; width: 4;  height: 2; color: spr.active ? spr.tint : "#f0be67" }
    }

    // switch: toggle pill
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "switch"
      Rectangle { x: 0; y: 4; width: 16; height: 8; color: spr.tint }
      Rectangle { x: 2; y: 6; width: 12; height: 4; color: spr.bgPunch }
      Rectangle { x: 9; y: 6; width: 5;  height: 4; color: spr.active ? spr.tint : "#f4f7ff" }
    }

    // clock: dial hands
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "clock"
      Rectangle { x: 4; y: 1;  width: 8;  height: 14; color: spr.tint }
      Rectangle { x: 1; y: 4;  width: 14; height: 8;  color: spr.tint }
      Rectangle { x: 3; y: 3;  width: 10; height: 10; color: spr.bgPunch }
      Rectangle { x: 7; y: 4;  width: 2;  height: 5;  color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 7; y: 7;  width: 5;  height: 2;  color: spr.tint }
    }

    // tag: update channel badge
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "tag"
      Rectangle { x: 1; y: 4; width: 10; height: 8; color: spr.tint }
      Rectangle { x: 11; y: 5; width: 2; height: 6; color: spr.tint }
      Rectangle { x: 13; y: 7; width: 2; height: 2; color: spr.tint }
      Rectangle { x: 4; y: 7; width: 2;  height: 2; color: spr.bgPunch }
    }

    // chip: kernel / hardware IC
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "chip"
      Rectangle { x: 3;  y: 3;  width: 10; height: 10; color: spr.tint }
      Rectangle { x: 5;  y: 5;  width: 6;  height: 6;  color: spr.bgPunch }
      Rectangle { x: 7;  y: 7;  width: 2;  height: 2;  color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 5;  y: 0;  width: 2;  height: 3;  color: spr.tint }
      Rectangle { x: 9;  y: 0;  width: 2;  height: 3;  color: spr.tint }
      Rectangle { x: 5;  y: 13; width: 2;  height: 3;  color: spr.tint }
      Rectangle { x: 9;  y: 13; width: 2;  height: 3;  color: spr.tint }
      Rectangle { x: 0;  y: 5;  width: 3;  height: 2;  color: spr.tint }
      Rectangle { x: 0;  y: 9;  width: 3;  height: 2;  color: spr.tint }
      Rectangle { x: 13; y: 5;  width: 3;  height: 2;  color: spr.tint }
      Rectangle { x: 13; y: 9;  width: 3;  height: 2;  color: spr.tint }
    }

    // wrench: tools / preinstalls
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "wrench"
      Rectangle { x: 10; y: 1;  width: 5; height: 5; color: spr.tint }
      Rectangle { x: 12; y: 1;  width: 3; height: 3; color: spr.bgPunch }
      Rectangle { x: 7;  y: 5;  width: 4; height: 3; color: spr.tint }
      Rectangle { x: 4;  y: 8;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 1;  y: 11; width: 4; height: 4; color: spr.tint }
    }

    // code: angle brackets <>
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "code"
      Rectangle { x: 4;  y: 4;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 2;  y: 6;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 4;  y: 10; width: 2; height: 2; color: spr.tint }
      Rectangle { x: 7;  y: 4;  width: 2; height: 8; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 10; y: 4;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 12; y: 6;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 10; y: 10; width: 2; height: 2; color: spr.tint }
    }

    // pencil: editor nib
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "pencil"
      Rectangle { x: 11; y: 1;  width: 4; height: 4; color: spr.active ? spr.tint : "#e06c75" }
      Rectangle { x: 8;  y: 4;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 5;  y: 7;  width: 4; height: 4; color: spr.tint }
      Rectangle { x: 2;  y: 10; width: 4; height: 4; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 1;  y: 13; width: 2; height: 2; color: spr.active ? spr.tint : "#f4f7ff" }
    }

    // browser: compass ring
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "browser"
      Rectangle { x: 3; y: 1;  width: 10; height: 14; color: spr.tint }
      Rectangle { x: 1; y: 3;  width: 14; height: 10; color: spr.tint }
      Rectangle { x: 3; y: 3;  width: 10; height: 10; color: spr.bgPunch }
      Rectangle { x: 8; y: 4;  width: 3;  height: 4;  color: spr.active ? spr.tint : "#e06c75" }
      Rectangle { x: 5; y: 8;  width: 3;  height: 4;  color: spr.active ? spr.tint : "#f4f7ff" }
    }

    // service: stacked server blades
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "service"
      Rectangle { x: 1;  y: 1;  width: 14; height: 4; color: spr.tint }
      Rectangle { x: 11; y: 2;  width: 2;  height: 2; color: spr.active ? spr.bgPunch : "#6fd6a7" }
      Rectangle { x: 1;  y: 6;  width: 14; height: 4; color: spr.tint }
      Rectangle { x: 11; y: 7;  width: 2;  height: 2; color: spr.active ? spr.bgPunch : "#f0be67" }
      Rectangle { x: 1;  y: 11; width: 14; height: 4; color: spr.tint }
      Rectangle { x: 11; y: 12; width: 2;  height: 2; color: spr.active ? spr.bgPunch : "#5ce1e6" }
    }

    // history: rewind clock arrow for snapshots
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "history"
      Rectangle { x: 4; y: 2;  width: 8; height: 2; color: spr.tint }
      Rectangle { x: 12; y: 4; width: 2; height: 8; color: spr.tint }
      Rectangle { x: 4; y: 12; width: 8; height: 2; color: spr.tint }
      Rectangle { x: 2; y: 4;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 0; y: 5;  width: 6; height: 2; color: spr.tint }
      Rectangle { x: 7; y: 5;  width: 2; height: 4; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 7; y: 8;  width: 4; height: 2; color: spr.active ? spr.tint : "#f0be67" }
    }

    // flake: hibernate snowflake
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "flake"
      Rectangle { x: 7;  y: 1;  width: 2;  height: 14; color: spr.tint }
      Rectangle { x: 1;  y: 7;  width: 14; height: 2;  color: spr.tint }
      Rectangle { x: 3;  y: 3;  width: 2;  height: 2;  color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 11; y: 3;  width: 2;  height: 2;  color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 3;  y: 11; width: 2;  height: 2;  color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 11; y: 11; width: 2;  height: 2;  color: spr.active ? spr.tint : "#f4f7ff" }
    }

    // flask: test beaker
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "flask"
      Rectangle { x: 5; y: 1;  width: 6;  height: 2; color: spr.tint }
      Rectangle { x: 6; y: 3;  width: 4;  height: 4; color: spr.tint }
      Rectangle { x: 4; y: 7;  width: 8;  height: 3; color: spr.tint }
      Rectangle { x: 2; y: 10; width: 12; height: 5; color: spr.active ? spr.tint : "#5ce1e6" }
    }

    // mic: dictation microphone
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "mic"
      Rectangle { x: 5; y: 1;  width: 6; height: 7; color: spr.tint }
      Rectangle { x: 3; y: 6;  width: 2; height: 4; color: spr.tint }
      Rectangle { x: 11; y: 6; width: 2; height: 4; color: spr.tint }
      Rectangle { x: 5; y: 9;  width: 6; height: 2; color: spr.tint }
      Rectangle { x: 7; y: 11; width: 2; height: 3; color: spr.tint }
      Rectangle { x: 5; y: 13; width: 6; height: 2; color: spr.tint }
    }

    // skull: factory reset caution
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "skull"
      Rectangle { x: 3; y: 1;  width: 10; height: 10; color: spr.tint }
      Rectangle { x: 5; y: 11; width: 6;  height: 4;  color: spr.tint }
      Rectangle { x: 4; y: 5;  width: 3;  height: 3;  color: spr.bgPunch }
      Rectangle { x: 9; y: 5;  width: 3;  height: 3;  color: spr.bgPunch }
      Rectangle { x: 7; y: 12; width: 2;  height: 3;  color: spr.bgPunch }
    }

    // aur: faceted pixel gem
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "aur"
      Rectangle { x: 5; y: 1;  width: 6;  height: 2; color: spr.active ? spr.tint : "#f4f7ff" }
      Rectangle { x: 2; y: 3;  width: 12; height: 4; color: spr.tint }
      Rectangle { x: 3; y: 7;  width: 10; height: 3; color: spr.tint }
      Rectangle { x: 5; y: 10; width: 6;  height: 3; color: spr.tint }
      Rectangle { x: 7; y: 13; width: 2;  height: 2; color: spr.tint }
    }

    // layers: stacked TUI panels
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "layers"
      Rectangle { x: 2; y: 1;  width: 12; height: 3; color: spr.tint }
      Rectangle { x: 0; y: 6;  width: 16; height: 3; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 2; y: 11; width: 12; height: 3; color: spr.tint }
    }

    // cli: $_ prompt
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "cli"
      Rectangle { x: 2; y: 3;  width: 4; height: 2; color: spr.tint }
      Rectangle { x: 1; y: 5;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 2; y: 7;  width: 4; height: 2; color: spr.tint }
      Rectangle { x: 5; y: 9;  width: 2; height: 2; color: spr.tint }
      Rectangle { x: 1; y: 11; width: 5; height: 2; color: spr.tint }
      Rectangle { x: 3; y: 1;  width: 2; height: 14; color: spr.tint }
      Rectangle { x: 9; y: 11; width: 6; height: 2; color: spr.active ? spr.tint : "#f0be67" }
    }

    // key: password key
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "key"
      Rectangle { x: 1;  y: 4; width: 6; height: 8; color: spr.tint }
      Rectangle { x: 3;  y: 6; width: 2; height: 4; color: spr.bgPunch }
      Rectangle { x: 7;  y: 7; width: 8; height: 2; color: spr.tint }
      Rectangle { x: 11; y: 9; width: 2; height: 3; color: spr.tint }
      Rectangle { x: 14; y: 9; width: 1; height: 2; color: spr.tint }
    }

    // process: heartbeat activity wave
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "process"
      Rectangle { x: 0;  y: 8;  width: 4; height: 2; color: spr.tint }
      Rectangle { x: 4;  y: 4;  width: 2; height: 6; color: spr.tint }
      Rectangle { x: 6;  y: 1;  width: 2; height: 14; color: spr.active ? spr.tint : "#f0be67" }
      Rectangle { x: 8;  y: 10; width: 2; height: 5; color: spr.tint }
      Rectangle { x: 10; y: 8;  width: 6; height: 2; color: spr.tint }
    }

    // share: upload arrow node
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "share"
      Rectangle { x: 7;  y: 1;  width: 2;  height: 9; color: spr.tint }
      Rectangle { x: 5;  y: 3;  width: 6;  height: 2; color: spr.tint }
      Rectangle { x: 3;  y: 5;  width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 11; y: 5;  width: 2;  height: 2; color: spr.tint }
      Rectangle { x: 1;  y: 11; width: 14; height: 4; color: spr.tint }
      Rectangle { x: 3;  y: 11; width: 10; height: 2; color: spr.bgPunch }
    }

    // herdr: paired twin panes / shortcut cards
    Item {
      anchors.fill: parent
      visible: spr.spriteId === "herdr"
      Rectangle { x: 1; y: 2; width: 6; height: 12; color: spr.tint }
      Rectangle { x: 9; y: 2; width: 6; height: 12; color: spr.active ? spr.tint : "#5ce1e6" }
      Rectangle { x: 3; y: 5; width: 2; height: 6;  color: spr.bgPunch }
      Rectangle { x: 11; y: 5; width: 2; height: 6; color: spr.bgPunch }
    }
  }

  // Bound to the central [menu] section in shell.toml via Color.qml.
  // Each color already includes its alpha companion (composed in the
  // singleton), so consumers can drop them straight into a Rectangle.
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.accent
  property var borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, Math.max(3, Style.space(3)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.accent
  property color selectedText: "#060812"
  property color selectedBorder: "#ffd580"
  property var selectedBorderSpec: Border.surfaceSpec("menu", "selected-border", selectedBorder, 1)
  readonly property real rowReservedBorderLeft: Border.left(selectedBorderSpec)
  readonly property real rowReservedBorderRight: Border.right(selectedBorderSpec)
  readonly property int cornerRadius: 0
  property int contentMargin: Style.space(14)
  property int titleBarHeight: Style.space(30)
  property int headerHeight: Math.max(Style.space(32), Style.font.body + Style.space(12))
  property int footerHeight: Style.space(26)
  property int contentSpacing: Style.space(10)
  property int baseRowHeight: Math.max(Style.space(42), Style.font.body + Style.space(18))
  property int detailRowHeight: Math.max(Style.space(52), Style.font.body + Style.font.caption + Style.space(20))
  // How much of the first hidden row stays visible at the fold: enough to
  // read as a cut-off row rather than a bottom border.
  property int rowPeek: Math.round(baseRowHeight * 0.55)
  property int rowSpacing: Style.space(6)
  property int dividerHeight: Style.space(16)
  property bool searchDivider: false
  property int layoutSerial: 0
  readonly property bool isAppsGrid: root.activeMenu === "apps" && !root.dmenuActive
  property int gridCellMinWidth: 132
  property int gridCellHeight: 110
  property int gridColumns: Math.max(1, Math.floor(resultsViewport.width / root.gridCellMinWidth))
  function gridRowsHeight() {
    var cols = Math.max(1, root.gridColumns);
    var rows = Math.max(1, Math.ceil(displayModel.count / cols));
    var full = rows * root.gridCellHeight + (rows - 1) * root.rowSpacing;
    return Math.min(full, root.availableRowsHeight());
  }
  property int cardWidth: Math.min(root.dmenuActive ? Style.space(root.dmenuWidth) : ((root.activeMenu === "trigger.capture.screenrecord" || root.activeMenu === "appearance.font" || root.activeMenu === "update.kernel") ? Style.space(580) : (root.activeMenu === "apps" ? Style.space(840) : Style.space(430))), panel.width - Style.gapsOut * 2)
  property int visibleRowsHeight: root.dmenuActive ? dmenuRowListHeight(layoutSerial, displayModel.count, filterText) : (root.isAppsGrid ? root.gridRowsHeight() : rowListHeight(layoutSerial, displayModel.count, filterText, searchDivider))
  readonly property int chromeHeight: contentMargin * 2 + titleBarHeight + 2 + contentSpacing + headerHeight + contentSpacing + contentSpacing + footerHeight
  property int cardHeight: root.dmenuActive ? Math.min(chromeHeight + (mode === "input" ? 0 : visibleRowsHeight), panel.height - Style.gapsOut * 2) : Math.min(chromeHeight + visibleRowsHeight, panel.height - Style.gapsOut * 2)

  readonly property string writeScriptPath: Qt.resolvedUrl("scripts/write-result").toString().replace(/^file:\/\//, "")
  readonly property string agentScriptPath: Qt.resolvedUrl("scripts/send-to-agent").toString().replace(/^file:\/\//, "")
  property string pendingSelection: ""
  property string pendingAgentQuery: ""
  property bool pendingHasSelection: false

  function safeSelectionText(s) {
    var text = String(s);
    try {
      unescape(encodeURIComponent(text));
      return text;
    } catch (e) {
      return text.replace(/[\uD800-\uDFFF]/g, "\uFFFD");
    }
  }

  function utf8Length(s) {
    return unescape(encodeURIComponent(s)).length;
  }

  function finishRequest(selection) {
    if (!root.requestActive || !root.doneFile) {
      root.opened = false;
      return;
    }
    var activeSelectionFile = root.selectionFile;
    var activeDoneFile = root.doneFile;
    root.requestActive = false;
    root.selectionFile = "";
    root.doneFile = "";
    if (resultProc.running)
      root.killProc(resultProc);
    if (selection === null || selection === undefined) {
      root.pendingHasSelection = false;
      root.pendingSelection = "";
      resultProc.command = [root.writeScriptPath, activeDoneFile];
    } else {
      var text = root.safeSelectionText(selection);
      root.pendingHasSelection = true;
      root.pendingSelection = text;
      resultProc.command = [root.writeScriptPath, activeDoneFile, activeSelectionFile, String(root.utf8Length(text))];
    }
    resultProc.running = true;
  }

  function runAction(action) {
    var command = String(action || "");
    if (!command)
      return;
    Util.execDetached(command);
  }

  // Menu rows only surface their detail while a search is narrowing them;
  // dmenu rows carry caller-supplied subtext that must always be visible.
  function rowHeightForDetail(detail) {
    return (root.filterText || root.dmenuActive) && detail ? root.detailRowHeight : root.baseRowHeight;
  }

  // Height the card can devote to rows before running off the screen, or
  // past the frozen top edge once a search has pinned the card in place.
  // Uses panel.cardTop rather than effectiveCardTop: the centered top is
  // derived from the card height, which this value feeds.
  function availableRowsHeight() {
    var top = panel.cardTop >= 0 ? panel.cardTop : Style.gapsOut;
    var available = panel.height - top - Style.gapsOut - root.chromeHeight;
    // The starting menu sets the ceiling along with the offset: drilling into
    // a longer submenu scrolls behind the fold instead of growing the card.
    if (panel.maxRowsHeight >= 0)
      available = Math.min(available, panel.maxRowsHeight);
    // A card that swallows the whole screen reads as a page, not a menu.
    return Math.min(available, Math.round(panel.height * 0.7));
  }

  // When every row fits, the list gets its full height. When they don't,
  // the card must end mid-row: a clipped row is what tells the eye there is
  // more below the fold, so never come out even on a row boundary.
  function foldedListHeight(totals, available) {
    var count = totals.length;
    if (count === 0)
      return root.baseRowHeight;
    if (totals[count - 1] <= available)
      return totals[count - 1];
    var peek = root.rowPeek;
    var full = 0;
    while (full < count && totals[full] <= available)
      full++;
    while (full > 1 && totals[full - 1] + root.rowSpacing + peek > available)
      full--;
    if (full < 1)
      return Math.max(available, root.baseRowHeight);
    return totals[full - 1] + root.rowSpacing + peek;
  }

  function rowListHeight(_serial, _count, _filter, _divider) {
    if (displayModel.count === 0)
      return root.baseRowHeight;
    var totals = [];
    var total = 0;
    var previousSection = "";
    for (var i = 0; i < displayModel.count; i++) {
      var row = displayModel.get(i);
      if (i > 0)
        total += root.rowSpacing;
      if (row.section === "drilldown" && previousSection !== "drilldown")
        total += root.dividerHeight;
      total += root.rowHeightForDetail(row.detail);
      previousSection = row.section;
      totals.push(total);
    }
    return foldedListHeight(totals, availableRowsHeight());
  }

  function dmenuRowListHeight(_serial, _count, _filter) {
    if (root.mode === "input")
      return 0;
    if (displayModel.count === 0)
      return root.baseRowHeight;
    var available = availableRowsHeight();
    if (root.dmenuMaxHeight > 0)
      available = Math.min(available, Style.space(root.dmenuMaxHeight));
    var totals = [];
    var total = 0;
    for (var i = 0; i < displayModel.count; i++) {
      if (i > 0)
        total += root.rowSpacing;
      total += root.rowHeightForDetail(displayModel.get(i).detail);
      totals.push(total);
    }
    return foldedListHeight(totals, available);
  }

  function item(id) {
    return root.items[id] || null;
  }

  // ------------------------------------------------------------------
  // JSONC → normalized item array. Mirrors the bash bin's jq pipeline so
  // the on-disk authoring format stays untouched.
  // ------------------------------------------------------------------
  function stripJsonc(raw) {
    return MenuModel.stripJsonc(raw);
  }

  function normalizeAliases(value) {
    return MenuModel.normalizeAliases(value);
  }

  function normalizeItem(id, raw) {
    return MenuModel.normalizeItem(id, raw);
  }

  function parseMenuJsonc(raw) {
    return MenuModel.parseMenuJsonc(raw);
  }

  // Merge defaults + user extension. Later entries override earlier ones
  // on a per-key basis (so the user can tweak label/icon/action without
  // re-declaring the whole row).
  function rebuildItemsFromSources() {
    var mergedMenu = MenuModel.mergeMenuSources(root.defaultMenuItems, root.userMenuItems);
    root.providerRevision += 1;
    root.providersLoaded = ({});
    root.providerQueue = [];
    root.items = mergedMenu.items;
    root.itemOrder = mergedMenu.itemOrder;
    root.rowsLoaded = true;
    root.evaluateGuards();

    // If there's a pending open request, execute it now that configs are loaded
    if (root.pendingInitialMenu && root.pendingInitialMenu !== "root" && !root.opened) {
      var menu = root.pendingInitialMenu;
      root.pendingInitialMenu = "root";
      root.openRoute(menu);
    }
    if (root.opened) {
      root.rebuildDisplay();
      if (!root.dmenuActive) {
        if (root.filterText.trim())
          root.loadProvidersForSearch();
        else
          root.loadProviderForMenu(root.activeMenu);
      }
    }
  }

  // Each known provider is a tiny bash one-liner that enumerates a list and
  // emits one tab-delimited row per item: `label\tvalue\tcurrent`. The shell
  // turns those into menu items children of `menuId`. A `volatile` provider
  // re-runs every time its submenu is entered, so a font installed since the
  // shell started shows up without restarting it.
  readonly property var providers: ({
      "fonts": {
        "script": "current=$(omarchy-font-current 2>/dev/null); omarchy-font-list 2>/dev/null | while read -r f; do [[ -z $f ]] && continue; printf '%s\\t%s\\t%s\\n' \"$f\" \"$f\" \"$current\"; done",
        "icon": "",
        "volatile": true,
        "actionFor": function (value) {
          return "omarchy-font-set " + Util.shellQuote(value);
        }
      },
      "power-profiles": {
        "script": "current=$(powerprofilesctl get 2>/dev/null); omarchy-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
        "icon": "\udb81\udc0b",
        "actionFor": function (value) {
          return "omarchy-powerprofiles-set autodetect " + Util.shellQuote(value);
        }
      }
    })

  function slugify(value) {
    return MenuModel.slugify(value);
  }

  // The apps provider is QML-native: rows come from the shared AppLibrary
  // (DesktopEntries) instead of a bash enumeration, so they carry image
  // icons, launch feedback, and uninstall support like the launcher.
  function mergeAppRows() {
    var useLib = !!root.appLibrary;
    var rows = useLib ? root.appLibrary.sortedEntries("") : root.fallbackEntries("");
    var appRows = [];
    for (var j = 0; j < rows.length; j++) {
      var entry = rows[j].entry;
      var appId = String(entry.id || "");
      if (!appId)
        continue;
      var subtext = useLib ? root.appLibrary.entrySubtext(entry) : root.fallbackSubtext(entry);
      var aliases = subtext ? [subtext] : [];
      try {
        if (entry.keywords && typeof entry.keywords.join === "function")
          aliases = aliases.concat(entry.keywords);
      } catch (e) {}
      appRows.push({
        "id": "apps." + appId,
        "parent": "apps",
        "kind": "app",
        "icon": "",
        "appIcon": String(entry.icon || ""),
        "appId": appId,
        "label": useLib ? root.appLibrary.entryName(entry) : root.fallbackName(entry),
        "title": "",
        "target": "",
        "description": subtext,
        "action": "",
        "provider": "",
        "aliases": aliases,
        "when": "",
        "checked": "",
        "order": 0
      });
    }
    var merged = MenuModel.mergeAppRows(root.items, root.itemOrder, appRows);
    root.items = merged.items;
    root.itemOrder = merged.itemOrder;
    if (root.opened)
      root.rebuildDisplay();
  }

  function startProviderForMenu(id) {
    var entry = root.item(id);
    if (!entry || !entry.provider || root.providersLoaded[id])
      return;
    if (entry.provider === "apps") {
      root.providersLoaded[id] = true;
      root.mergeAppRows();
      return;
    }
    var spec = root.providers[entry.provider];
    if (!spec)
      return;
    root.providersLoaded[id] = true;
    providerProc.menuId = id;
    providerProc.providerKey = entry.provider;
    providerProc.revision = root.providerRevision;
    providerProc.collected = "";
    providerProc.command = ["bash", "-lc", spec.script];
    providerProc.running = true;
  }

  function mergeProviderRows(rows, menuId, providerKey) {
    var spec = root.providers[providerKey];
    if (!spec)
      return;
    var lines = String(rows || "").split("\n");
    var providerRows = [];
    var takenIds = ({});
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      if (!line)
        continue;
      var parts = line.split("\t");
      var label = parts[0] || "";
      var value = parts[1] || parts[0] || "";
      var current = parts[2] || "";
      if (!label)
        continue;
      // Distinct values can slugify alike: Fira Code and Fira-Code both give
      // fira-code, and a repeated id is dropped, which would silently lose a
      // row from the list. Nudge it until it is the row's own.
      var rowId = menuId + "." + root.slugify(value);
      while (takenIds[rowId])
        rowId += "-";
      takenIds[rowId] = true;
      providerRows.push({
        "id": rowId,
        "parent": menuId,
        "kind": "action",
        "icon": (value === current) ? "✓" : (spec.icon || ""),
        "label": label,
        "title": "",
        "target": "",
        "description": "",
        "action": spec.actionFor(value),
        "provider": "",
        "aliases": [],
        "when": "",
        "checked": "",
        "order": 0
      });
    }
    var merged = MenuModel.swapProviderRows(root.items, root.itemOrder, menuId, providerRows);
    root.items = merged.items;
    root.itemOrder = merged.itemOrder;
    if (root.opened)
      root.rebuildDisplay();
  }

  function startNextProvider() {
    if (providerProc.running)
      return;
    while (root.providerQueue.length > 0) {
      var id = root.providerQueue.shift();
      var entry = root.item(id);
      if (!entry || !entry.provider || root.providersLoaded[id])
        continue;
      root.startProviderForMenu(id);
      return;
    }
  }

  // Entering a submenu is the one moment a volatile list is worth paying for
  // again: it may have been reshaped by the last pick from it. Search doesn't
  // invalidate, or every keystroke would restart the same enumeration.
  function invalidateVolatileProvider(id) {
    var entry = root.item(id);
    var spec = entry && entry.provider ? root.providers[entry.provider] : null;
    if (spec && spec.volatile)
      root.providersLoaded[id] = false;
  }

  function loadProviderForMenu(id) {
    var entry = root.item(id);
    if (!entry || !entry.provider || root.providersLoaded[id])
      return;

    // Native providers don't touch providerProc, so they never need to queue.
    if (entry.provider === "apps") {
      root.startProviderForMenu(id);
      return;
    }
    if (providerProc.running) {
      if (root.providerQueue.indexOf(id) < 0)
        root.providerQueue = root.providerQueue.concat([id]);
      return;
    }
    root.startProviderForMenu(id);
  }

  function loadProvidersForSearch() {
    var active = root.item(root.activeMenu) ? root.activeMenu : "root";
    for (var i = 0; i < root.itemOrder.length; i++) {
      var entry = root.item(root.itemOrder[i]);
      if (!entry || !entry.provider || root.providersLoaded[entry.id])
        continue;
      if (active !== "root" && entry.id !== active && !root.isDescendantOf(entry.id, active))
        continue;
      root.loadProviderForMenu(entry.id);
    }
  }

  function depthFor(id) {
    return MenuModel.depthFor(root.items, id);
  }

  function pathFor(id) {
    return MenuModel.pathFor(root.items, id);
  }

  function parentPathFor(id) {
    return MenuModel.parentPathFor(root.items, id);
  }

  function isDescendantOf(id, ancestorId) {
    return MenuModel.isDescendantOf(root.items, id, ancestorId);
  }

  function childCount(id) {
    return MenuModel.childCount(root.items, root.itemOrder, id);
  }

  // Guarded items are hidden when their `when:` evaluates false. Static
  // submenus are also hidden when none of their descendants are visible;
  // provider-backed menus stay visible because their rows load on demand.
  function isVisible(entry) {
    return MenuModel.isVisible(root.items, root.itemOrder, root.whenResults, entry);
  }

  // Label with the ✓ marker baked in when `checked:` evaluated truthy.
  function labelFor(entry) {
    return MenuModel.labelFor(entry, root.checkedResults);
  }

  function searchableToken(value) {
    return MenuModel.searchableToken(value);
  }

  function leafIdFor(id) {
    return MenuModel.leafIdFor(id);
  }

  function nameSearchText(entry) {
    return MenuModel.nameSearchText(entry);
  }

  function termInSearchWords(term, text) {
    return MenuModel.termInSearchWords(term, text);
  }

  function descriptionTextMatches(query, text) {
    return MenuModel.descriptionTextMatches(query, text);
  }

  function fuzzyBookmark(entry) {
    return {
      "title": MenuModel.labelFor(entry, root.checkedResults),
      "domain": (entry.aliases || []).join(" "),
      "tags": [entry.description || "", entry.appId || ""],
      "link": entry.id
    };
  }
  function fuzzyScore(entry, query) {
    try {
      return FuzzySearch.scoreBookmark(String(query || ""), root.fuzzyBookmark(entry));
    } catch (e) {
      return -1;
    }
  }
  function matchesQuery(entry, query) {
    if (!entry || entry.id === "root")
      return false;
    if (!root.isVisible(entry))
      return false;
    return root.fuzzyScore(entry, query) >= 0;
  }

  function searchScore(entry, query) {
    var fuzzy = root.fuzzyScore(entry, query);
    if (fuzzy < 0)
      return 1e15;
    return -fuzzy * 1000 + MenuModel.depthFor(root.items, entry.id) * 25 + entry.order;
  }

  function displayRow(entry, detail, score, section) {
    return MenuModel.displayRow(root.items, root.itemOrder, root.checkedResults, entry, detail, score, section);
  }

  function rebuildDmenuDisplay() {
    displayModel.clear();
    root.searchDivider = false;
    if (root.mode === "input") {
      layoutSerial += 1;
      return;
    }
    var query = root.filterText.trim().toLowerCase();
    for (var i = 0; i < root.dmenuOptions.length; i++) {
      // An option is "<label>", "<glyph>\t<label>", or
      // "<glyph>\t<label>\t<subtext>". The glyph never comes back with the
      // selection; the subtext renders under the label, filters alongside it,
      // and returns with the selection as a stable key for same-named rows.
      var parts = String(root.dmenuOptions[i] || "").split("\t");
      var icon = parts.length > 1 ? parts.shift() : "";
      var label = parts.shift() || "";
      var detail = parts.join("\t");
      if (query && label.toLowerCase().indexOf(query) < 0 && detail.toLowerCase().indexOf(query) < 0)
        continue;
      displayModel.append({
        "itemId": "dmenu." + i,
        "kind": "dmenu",
        "icon": icon,
        "iconFont": "",
        "appIcon": "",
        "appId": "",
        "label": label,
        "target": "",
        "detail": detail,
        "path": "",
        "childCount": 0,
        "action": "",
        "provider": "",
        "score": i,
        "section": ""
      });
    }
    layoutSerial += 1;
    if (displayModel.count === 0)
      selectedIndex = 0;
    else if (selectedIndex >= displayModel.count)
      selectedIndex = displayModel.count - 1;
    else if (selectedIndex < 0)
      selectedIndex = 0;
    Qt.callLater(function () {
      if (displayModel.count > 0)
        root.revealCursor();
    });
  }

  function rebuildDisplay() {
    if (root.dmenuActive) {
      root.rebuildDmenuDisplay();
      return;
    }
    displayModel.clear();
    if (!root.rowsLoaded)
      return;
    var active = root.item(root.activeMenu) ? root.activeMenu : "root";
    root.activeMenu = active;
    var rows = [];
    var query = root.filterText.trim();
    root.searchDivider = false;
    if (query) {
      var currentRows = [];
      var drilldownRows = [];
      for (var i = 0; i < root.itemOrder.length; i++) {
        var entry = root.item(root.itemOrder[i]);
        if (!entry || entry.id === "root")
          continue;
        if (!root.isDescendantOf(entry.id, active))
          continue;
        if (!root.matchesQuery(entry, query))
          continue;
        var detail = root.parentPathFor(entry.id);
        var row = root.displayRow(entry, detail, root.searchScore(entry, query));
        if (entry.parent === active)
          currentRows.push(row);
        else
          drilldownRows.push(row);
      }
      var searchSort = function (a, b) {
        if (a.score !== b.score)
          return a.score - b.score;
        return a.path.localeCompare(b.path);
      };
      currentRows.sort(searchSort);
      drilldownRows.sort(searchSort);
      root.searchDivider = currentRows.length > 0 && drilldownRows.length > 0;
      if (root.searchDivider) {
        for (var d = 0; d < drilldownRows.length; d++)
          drilldownRows[d].section = "drilldown";
      }
      rows = currentRows.concat(drilldownRows);
      if (active === "root") {
        var calcResult = MenuModel.calcEvaluate(query);
        if (calcResult !== null) {
          rows.unshift({
            "itemId": "calc.result",
            "kind": "calc",
            "icon": "",
            "iconFont": "",
            "appIcon": "",
            "appId": "",
            "label": "= " + String(calcResult),
            "target": "",
            "detail": "Copy result",
            "path": "",
            "childCount": 0,
            "action": "",
            "provider": "",
            "score": -1e15,
            "section": ""
          });
        }
        var engine = root.searchEngineTemplate();
        var engineHost = engine.url.split("/")[2] || engine.name;
        rows.push({
          "itemId": "search.web",
          "kind": "action",
          "icon": "",
          "iconFont": "JetBrainsMono Nerd Font",
          "appIcon": "",
          "appId": "",
          "label": "Search " + engine.name,
          "target": "",
          "detail": "'" + query + "' on " + engineHost,
          "path": "",
          "childCount": 0,
          "action": "omarchy-launch-webapp '" + root.searchEngineUrl(query) + "'",
          "provider": "",
          "score": 1e15,
          "section": ""
        });
        if (root.sendToAgentEnabled && root.defaultAgentRaw) {
          var agent = root.agentEntry();
          rows.push({
            "itemId": "agent.prompt",
            "kind": "action",
            "icon": agent ? agent.icon : "󰚩",
            "iconFont": agent && agent.iconFont ? agent.iconFont : "omarchy",
            "appIcon": "",
            "appId": "",
            "label": "Send to " + root.agentName(),
            "target": "",
            "detail": "'" + query + "'",
            "path": "",
            "childCount": 0,
            "action": "",
            "provider": "",
            "score": 1e15,
            "section": ""
          });
        }
      }
    } else {
      for (var j = 0; j < root.itemOrder.length; j++) {
        var child = root.item(root.itemOrder[j]);
        if (!child || child.parent !== active)
          continue;
        if (!root.isVisible(child))
          continue;
        rows.push(root.displayRow(child, child.description, child.order));
      }

      // DesktopEntries can reorder its values when an application starts.
      // Keep the Apps menu alphabetical independently of provider refreshes.
      if (active === "apps") {
        rows.sort(function (a, b) {
          var aLabel = String(a.label || "").toLowerCase();
          var bLabel = String(b.label || "").toLowerCase();
          if (aLabel < bLabel)
            return -1;
          if (aLabel > bLabel)
            return 1;
          var aId = String(a.itemId || "");
          var bId = String(b.itemId || "");
          if (aId < bId)
            return -1;
          if (aId > bId)
            return 1;
          return 0;
        });
      }
    }
    for (var k = 0; k < rows.length; k++)
      displayModel.append(rows[k]);
    layoutSerial += 1;
    if (displayModel.count === 0)
      selectedIndex = 0;
    else if (selectedIndex >= displayModel.count)
      selectedIndex = displayModel.count - 1;
    else if (selectedIndex < 0)
      selectedIndex = 0;
    Qt.callLater(function () {
      if (displayModel.count > 0)
        root.revealCursor();
    });
  }

  // Contain alone parks the cursor row flush with the viewport edge, hiding
  // the neighbor entirely and losing the fold affordance. Keep the next
  // hidden row peeking past the cursor in the direction of travel.
  function revealCursor() {
    if (displayModel.count === 0)
      return;
    if (root.isAppsGrid) {
      appGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
      return;
    }
    resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    var item = resultList.itemAtIndex(root.selectedIndex);
    if (!item)
      return;
    var reach = root.rowPeek + root.rowSpacing;
    if (root.selectedIndex < displayModel.count - 1) {
      var maxY = Math.max(resultList.originY, resultList.originY + resultList.contentHeight - resultList.height);
      var overhang = item.y + item.height + reach - (resultList.contentY + resultList.height);
      if (overhang > 0)
        resultList.contentY = Math.min(resultList.contentY + overhang, maxY);
    }
    if (root.selectedIndex > 0) {
      var underhang = resultList.contentY - (item.y - reach);
      if (underhang > 0)
        resultList.contentY = Math.max(resultList.contentY - underhang, resultList.originY);
    }
  }

  function select(delta) {
    if (displayModel.count === 0)
      return;
    root.disarmPointer();
    if (!cursorActive) {
      cursorActive = true;
      selectedIndex = delta < 0 ? displayModel.count - 1 : 0;
    } else {
      selectedIndex = (selectedIndex + delta + displayModel.count) % displayModel.count;
    }
    revealCursor();
  }

  function setFilter(nextFilter) {
    panel.freezeCardTop();
    root.filterText = nextFilter;
    root.selectedIndex = 0;
    root.cursorActive = root.mode !== "input";
    root.disarmPointer();
    if (!root.dmenuActive && root.filterText.trim())
      root.loadProvidersForSearch();
    root.rebuildDisplay();
  }

  function setActiveMenu(id, pushHistory, fromPointer) {
    panel.freezeCardTop();
    if (!root.item(id))
      id = "root";
    if (pushHistory && id !== root.activeMenu)
      root.navStack = root.navStack.concat([root.activeMenu]);
    root.activeMenu = id;
    root.filterText = "";
    root.selectedIndex = 0;
    root.cursorActive = true;
    if (fromPointer)
      pointerGate.allowInitialSample();
    else
      root.disarmPointer();
    root.rebuildDisplay();
    root.invalidateVolatileProvider(id);
    if (id === "apps")
      root.refreshAppsIfLoaded();
    root.loadProviderForMenu(id);
  }

  function goBack() {
    if (root.activeMenu === "root")
      return false;
    if (root.navStack.length > 0) {
      var previous = root.navStack[root.navStack.length - 1];
      root.navStack = root.navStack.slice(0, root.navStack.length - 1);
      root.setActiveMenu(previous, false);
      return true;
    }
    var active = root.item(root.activeMenu);
    root.setActiveMenu((active && active.parent) ? active.parent : "root", false);
    return true;
  }

  function activateIndex(index, fromPointer) {
    if (root.deleteConfirmOpen)
      return;
    if (root.dmenuActive) {
      if (root.mode === "input") {
        root.applyDmenuSelection(root.filterText);
        return;
      }
      if (index < 0 || index >= displayModel.count)
        return;
      var picked = displayModel.get(index);
      if (root.mode === "keybindings") {
        var kbEntry = root.keybindingsEntries[Number(picked.itemId.substring(6))];
        applySerial = requestSerial;
        opened = false;
        filterText = "";
        if (kbEntry && kbEntry.dispatcher)
          Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-menu-keybindings", "--dispatch", kbEntry.dispatcher, kbEntry.arg]);
        return;
      }
      root.applyDmenuSelection(picked.detail ? picked.label + "\t" + picked.detail : picked.label);
      return;
    }
    if (index < 0 || index >= displayModel.count)
      return;
    var row = displayModel.get(index);
    if (row.kind === "calc") {
      var result = String(row.label || "").replace(/^=\s*/, "");
      applySerial = requestSerial;
      opened = false;
      filterText = "";
      if (result)
        Quickshell.execDetached(["wl-copy", result]);
    } else if (row.kind === "menu" || row.kind === "link") {
      root.setActiveMenu(row.target || row.itemId, true, fromPointer);
    } else if (row.kind === "app") {
      var appId = row.appId;
      var label = row.label;
      applySerial = requestSerial;
      opened = false;
      filterText = "";
      if (root.appLibrary)
        root.appLibrary.launch(appId, label);
      else
        root.fallbackLaunch(appId);
    } else {
      root.applySelected(row.itemId, row.action);
    }
  }

  function requestDeleteSelected() {
    if (!root.cursorActive || root.selectedIndex < 0 || root.selectedIndex >= displayModel.count)
      return;
    var row = displayModel.get(root.selectedIndex);
    if (!row || row.kind !== "app")
      return;
    root.deleteTarget = {
      "appId": row.appId,
      "label": row.label
    };
    deleteConfirm.selectedIndex = 1;
    root.deleteConfirmOpen = true;
  }

  function cancelDelete() {
    root.deleteConfirmOpen = false;
    root.deleteTarget = null;
    deleteConfirm.selectedIndex = 1;
    root.disarmPointer();
    Qt.callLater(function () {
      keyCatcher.forceActiveFocus();
    });
  }

  function confirmDelete() {
    var target = root.deleteTarget;
    root.deleteConfirmOpen = false;
    root.deleteTarget = null;
    if (!target)
      return;
    root.cancel();
    if (root.appLibrary)
      root.appLibrary.remove(target.appId, target.label);
    else
      root.fallbackRemove(target.appId, target.label);
  }

  function applyDmenuSelection(value) {
    applySerial = requestSerial;
    opened = false;
    filterText = "";
    root.finishRequest(value);
  }

  function applySelected(id, action) {
    if (!id) {
      cancel();
      return;
    }
    applySerial = requestSerial;
    opened = false;
    var query = root.filterText.trim();
    filterText = "";
    // The agent row keeps its query out of the action string, so hand it to
    // the launch helper over stdin instead.
    if (id === "agent.prompt") {
      root.launchAgent(query);
      return;
    }
    root.runAction(action);
  }

  function cancel() {
    if (root.dmenuActive)
      root.finishRequest(null);
    opened = false;
    filterText = "";
  }

  function openExistingMenu(initialMenu) {
    requestSerial += 1;
    mode = "menu";
    requestActive = false;
    selectionFile = "";
    doneFile = "";
    activeMenu = root.item(initialMenu) ? initialMenu : "root";
    navStack = [];
    filterText = "";
    selectedIndex = 0;
    cursorActive = true;
    root.disarmPointer();
    root.evaluateGuards();
    root.loadConfigs();
    opened = true;
    rebuildDisplay();
    refreshAppsIfLoaded();
    invalidateVolatileProvider(activeMenu);
    loadProviderForMenu(activeMenu);
    // The shell may start before first-install packages have finished placing
    // their icons. Refresh here even when the desktop entry list did not change.
    if (root.appLibrary)
      root.appLibrary.refreshIcons();
    Qt.callLater(function () {
      keyCatcher.forceActiveFocus();
    });
  }

  function openDmenu(payload) {
    requestSerial += 1;
    mode = payload.mode === "input" ? "input" : "select";
    dmenuPrompt = String(payload.prompt || (mode === "input" ? "Input" : "Select"));
    dmenuOptions = Array.isArray(payload.options) ? payload.options : [];
    selectionFile = String(payload.selectionFile || "");
    doneFile = String(payload.doneFile || "");
    requestActive = !!doneFile;
    dmenuWidth = Math.max(1, Number(payload.width || 300));
    dmenuMaxHeight = Math.max(0, Number(payload.maxHeight || 0));
    activeMenu = "root";
    navStack = [];
    filterText = "";
    selectedIndex = 0;
    cursorActive = mode !== "input";
    root.disarmPointer();
    root.loadConfigs();
    opened = true;
    rebuildDisplay();
    Qt.callLater(function () {
      keyCatcher.forceActiveFocus();
    });
  }

  function keybindingsTitle() {
    var entry = root.item("learn.keybindings");
    return (entry && entry.label) ? entry.label : "Keybindings";
  }

  function refreshKeybindings() {
    if (keybindingsProc.running) {
      root.keybindingsRefreshPending = true;
      return;
    }
    root.keybindingsRefreshPending = false;
    keybindingsProc.collected = "";
    keybindingsProc.command = [root.omarchyPath + "/bin/omarchy-menu-keybindings", "--records"];
    keybindingsProc.running = true;
  }

  function openKeybindings() {
    requestSerial += 1;
    mode = "keybindings";
    dmenuPrompt = root.keybindingsTitle();
    dmenuOptions = root.keybindingsOptions;
    selectionFile = "";
    doneFile = "";
    requestActive = false;
    dmenuWidth = 800;
    dmenuMaxHeight = 500;
    activeMenu = "root";
    navStack = [];
    filterText = "";
    selectedIndex = 0;
    cursorActive = true;
    panel.cardTop = -1;
    panel.maxRowsHeight = -1;
    root.disarmPointer();
    root.loadConfigs();
    opened = true;
    rebuildDisplay();
    keybindingsPreloadTimer.stop();
    root.refreshKeybindings();
    Qt.callLater(function () {
      keyCatcher.forceActiveFocus();
    });
  }
  ListModel {
    id: displayModel
  }

  // ----------------------------------------------------------- route surface
  // The menu is opened through the standard plugin lifecycle:
  // `omarchy-shell shell summon omarchy.menu '{"menu":"system"}'`.
  // Callers may pass a real id (`system`, `setup.power`) or an alias declared
  // in JSONC (`power`, `reminder-set`). Unknown strings fall through to the
  // id-as-route behavior so misspellings still attempt to open the literal id.
  function resolveRoute(input) {
    return MenuModel.resolveRoute(root.items, root.itemOrder, input);
  }

  function openRoute(initialMenu) {
    var id = root.resolveRoute(initialMenu);
    var entry = root.items[id];
    // If the resolved id is an action (i.e. the user invoked an alias for
    // a leaf, e.g. `omarchy menu summon screenrecord-stop`), run it directly
    // instead of opening an action with no children.
    if (entry && entry.kind === "action" && entry.action) {
      root.cancel();
      root.runAction(entry.action);
      return "ok";
    }
    // If it's a link (a redirect to another menu), follow the link.
    if (entry && entry.kind === "link" && entry.target)
      id = entry.target;
    root.pendingInitialMenu = id;
    root.openExistingMenu(id);
    return "ok";
  }

  function disarmPointer() {
    pointerGate.reset();
  }

  function selectFromPointer(index, item, mouse) {
    if (!pointerGate.moved(item, mouse))
      return;
    root.cursorActive = true;
    root.selectedIndex = index;
  }

  Process {
    id: providerProc
    property string menuId: ""
    property string providerKey: ""
    property string collected: ""
    property int revision: 0
    stdout: SplitParser {
      onRead: function (data) {
        providerProc.collected += data + "\n";
      }
    }
    onExited: {
      if (providerProc.revision === root.providerRevision) {
        root.mergeProviderRows(providerProc.collected, providerProc.menuId, providerProc.providerKey);
        if (root.filterText.trim())
          root.loadProvidersForSearch();
      }
      root.startNextProvider();
    }
  }

  Process {
    id: resultProc
    stdinEnabled: true
    onStarted: {
      if (root.pendingHasSelection)
        resultProc.write(root.pendingSelection);
      root.pendingHasSelection = false;
      root.pendingSelection = "";
    }
    onExited: {
      if (root.applySerial === root.requestSerial)
        root.opened = false;
    }
  }

  Process {
    id: agentProc
    stdinEnabled: true
    onStarted: {
      agentProc.write(root.pendingAgentQuery);
      root.pendingAgentQuery = "";
    }
    onExited: {
      agentWatchdog.stop();
      root.pendingAgentQuery = "";
    }
  }

  // A helper that never exits (for example a write that did not reach its
  // stdin) must not keep a query in memory forever.
  Timer {
    id: agentWatchdog
    interval: 15000
    repeat: false
    onTriggered: {
      if (agentProc.running)
        root.killProc(agentProc);
    }
  }

  // Keep keybinding records warm so the keybindings menu opens with rows on
  // the first frame and refreshes on Hyprland config/layout changes.
  Process {
    id: keybindingsProc
    property string collected: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: keybindingsProc.collected = text
    }
    onExited: function (exitCode, exitStatus) {
      if (exitCode === 0 && exitStatus === 0 && keybindingsProc.collected.length > 0) {
        var firstLoad = !root.keybindingsLoaded;
        if (keybindingsProc.collected !== root.keybindingsRaw) {
          var parsed = MenuModel.parseKeybindingsRecords(keybindingsProc.collected);
          root.keybindingsRaw = keybindingsProc.collected;
          root.keybindingsEntries = parsed.entries;
          root.keybindingsOptions = parsed.options;
          root.keybindingsLoaded = true;
          if (root.opened && root.mode === "keybindings") {
            if (firstLoad) {
              panel.cardTop = -1;
              panel.maxRowsHeight = -1;
            }
            root.dmenuOptions = root.keybindingsOptions;
            root.rebuildDisplay();
          }
        } else if (firstLoad) {
          root.keybindingsLoaded = true;
        }
      }
      if (root.keybindingsRefreshPending)
        Qt.callLater(function () {
          root.refreshKeybindings();
        });
    }
  }

  Timer {
    id: keybindingsPreloadTimer
    interval: 1000
    repeat: false
    running: true
    onTriggered: root.refreshKeybindings()
  }

  Timer {
    id: keybindingsRefreshTimer
    interval: 250
    repeat: false
    onTriggered: root.refreshKeybindings()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event || !event.name)
        return;
      var name = String(event.name);
      if (name === "configreloaded" || name.indexOf("activelayout") !== -1)
        keybindingsRefreshTimer.restart();
    }
  }

  PointerMoveGate {
    id: pointerGate
    referenceItem: card
  }

  Connections {
    target: root.appLibrary
    function onAppsChanged() {
      if (root.providersLoaded["apps"])
        root.mergeAppRows();
    }
  }

  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() {
      if (!root.appLibrary) {
        root.refreshFallbackHides();
        root.refreshAppsIfLoaded();
      }
    }
  }

  onAppLibraryChanged: {
    if (root.providersLoaded["apps"])
      root.mergeAppRows();
  }

  // The JSONC sources are re-read (bounded, no-follow) at startup, on open,
  // and every 10s, so live edits to the default file (or the user extension
  // at ~/.config/omarchy/extensions/omarchy-menu.jsonc) take effect without
  // restarting the shell.
  property int maxConfigBytes: 262144
  property int configTimeoutMs: 5000
  readonly property string readScriptPath: Qt.resolvedUrl("scripts/read-config").toString().replace(/^file:\/\//, "")
  property var configQueue: []
  property string configStage: ""
  property string engineRaw: ""
  property string defaultRaw: ""
  property string userRaw: ""

  function killProc(proc) {
    try {
      proc.signal(9);
    } catch (e) {}
    proc.running = false;
  }

  function loadConfigs() {
    if (configProc.running)
      return;
    root.configQueue = [
      {
        "kind": "engine",
        "path": Quickshell.env("HOME") + "/.config/omarchy/menu.json"
      },
      {
        "kind": "agent",
        "path": Quickshell.env("HOME") + "/.config/omarchy/defaults/agent"
      },
      {
        "kind": "default",
        "path": root.defaultMenuPath
      },
      {
        "kind": "user",
        "path": root.userMenuPath
      }
    ];
    root.nextConfig();
  }

  function nextConfig() {
    if (root.configQueue.length === 0)
      return;
    var job = root.configQueue[0];
    root.configStage = job.kind;
    configProc.collected = "";
    configProc.collectedBytes = 0;
    configProc.overflowed = false;
    configProc.timedOut = false;
    configProc.command = [root.readScriptPath, job.path, String(root.maxConfigBytes)];
    configWatchdog.restart();
    configProc.running = true;
  }

  function applyConfig(kind, ok, raw) {
    if (kind === "engine") {
      var engineText = ok ? String(raw || "") : "";
      if (engineText === root.engineRaw)
        return;
      root.engineRaw = engineText;
      root.loadEngineConfig(root.engineRaw);
      return;
    }
    if (kind === "agent") {
      var agentId = ok ? String(raw || "").trim() : "";
      if (agentId === root.defaultAgentRaw)
        return;
      root.defaultAgentRaw = agentId;
      return;
    }
    if (!ok) {
      if (kind === "user" && root.userRaw !== "") {
        root.userRaw = "";
        root.userMenuItems = [];
        root.rebuildItemsFromSources();
      }
      return;
    }
    var next = String(raw || "");
    if (kind === "default") {
      if (next === root.defaultRaw)
        return;
      root.defaultRaw = next;
      root.defaultMenuItems = root.parseMenuJsonc(next);
    } else {
      if (next === root.userRaw)
        return;
      root.userRaw = next;
      root.userMenuItems = root.parseMenuJsonc(next);
    }
    root.rebuildItemsFromSources();
  }

  Timer {
    id: configWatchdog
    interval: root.configTimeoutMs
    repeat: false
    onTriggered: {
      if (configProc.running) {
        configProc.timedOut = true;
        configProc.collected = "";
        configProc.collectedBytes = 0;
        root.killProc(configProc);
      }
    }
  }

  Timer {
    id: configPoll
    interval: 10000
    repeat: true
    running: true
    onTriggered: root.loadConfigs()
  }

  Process {
    id: configProc
    property string collected: ""
    property int collectedBytes: 0
    property bool overflowed: false
    property bool timedOut: false
    stdout: SplitParser {
      onRead: function (data) {
        if (configProc.overflowed || configProc.timedOut)
          return;
        var chunk = String(data + "\n");
        if (configProc.collectedBytes + chunk.length > root.maxConfigBytes) {
          configProc.overflowed = true;
          configProc.collected = "";
          configProc.collectedBytes = 0;
          root.killProc(configProc);
          return;
        }
        configProc.collected += chunk;
        configProc.collectedBytes += chunk.length;
      }
    }
    stderr: SplitParser {
      onRead: function (data) {
        if (configProc.overflowed || configProc.timedOut)
          return;
        configProc.collectedBytes += String(data + "\n").length;
        if (configProc.collectedBytes > root.maxConfigBytes) {
          configProc.overflowed = true;
          configProc.collected = "";
          configProc.collectedBytes = 0;
          root.killProc(configProc);
        }
      }
    }
    onExited: function (exitCode) {
      configWatchdog.stop();
      var ok = !configProc.overflowed && !configProc.timedOut && exitCode === 0;
      var output = String(configProc.collected);
      configProc.collected = "";
      configProc.collectedBytes = 0;
      configProc.overflowed = false;
      configProc.timedOut = false;
      var stage = root.configStage;
      if (root.configQueue.length > 0)
        root.configQueue.shift();
      root.applyConfig(stage, ok, output);
      root.nextConfig();
    }
  }

  Component.onCompleted: root.loadConfigs()

  // ---------------------------------------------------------------- guards
  // `when:` (visibility) and `checked:` (✓ marker) are bash expressions the
  // shell wasn't allowed to evaluate before the perf rewrite. Now the shell
  // batches them into one bash subprocess per (re)load so the open path
  // never has to wait on them.
  property var whenResults: ({})       // id → true|false (allow visibility)
  property var checkedResults: ({})    // id → true|false (show ✓)
  property bool guardsPending: false

  function evaluateGuards() {
    // Process ignores a command change while it is running, and `collected`
    // belongs to the run in flight, so a second evaluation cannot overwrite
    // the first: it would throw away the lines already read and never start.
    // The surviving tail then lands as the whole answer, and every id lost
    // with it goes back to showing, since a `when:` only hides on an explicit
    // false. Wait for the run in flight and evaluate once it lands instead.
    if (guardProc.running) {
      root.guardsPending = true;
      return;
    }
    root.guardsPending = false;
    var script = MenuModel.guardScript(root.items);
    if (!script) {
      root.whenResults = ({});
      root.checkedResults = ({});
      return;
    }
    guardProc.collected = "";
    guardProc.command = ["bash", "-lc", script];
    guardProc.running = true;
  }

  Process {
    id: guardProc
    property string collected: ""
    stdout: SplitParser {
      onRead: function (data) {
        guardProc.collected += data + "\n";
      }
    }
    onExited: function (exitCode, exitStatus) {
      // A batch that was killed rather than finished has only told us about
      // the rows it reached, and a row whose `when:` went unanswered shows.
      // Keep the last complete set rather than let a half-read one through.
      // A signal leaves the exit code at 0, so the status is what tells us.
      if (exitCode !== 0 || exitStatus !== 0) {
        if (root.guardsPending)
          Qt.callLater(function () {
            root.evaluateGuards();
          });
        return;
      }
      var nextWhen = ({});
      var nextChecked = ({});
      var lines = guardProc.collected.split("\n");
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line)
          continue;
        var colon = line.lastIndexOf(":");
        if (colon < 0)
          continue;
        var value = line.substring(colon + 1) === "1";
        var rest = line.substring(0, colon);
        var tagAt = rest.lastIndexOf(":");
        if (tagAt < 0)
          continue;
        var id = rest.substring(0, tagAt);
        var tag = rest.substring(tagAt + 1);
        if (tag === "w")
          nextWhen[id] = value;
        else if (tag === "c")
          nextChecked[id] = value;
      }
      root.whenResults = nextWhen;
      root.checkedResults = nextChecked;
      if (root.opened)
        root.rebuildDisplay();
      // Run the evaluation that had to stand aside. Deferred by a turn so the
      // process is settled before its command is set again.
      if (root.guardsPending)
        Qt.callLater(function () {
          root.evaluateGuards();
        });
    }
  }
  PanelWindow {
    id: panel
    visible: root.opened && root.rowsLoaded
    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    // The card opens centered exactly as always. The first search keystroke
    // or submenu move freezes the top line where it currently sits, from
    // then on the card grows and shrinks downward instead of re-centering
    // on every resize, which made the menu jump around. The rows height is
    // frozen at the same moment, so the starting menu also caps how tall the
    // card may grow from there. Closing unfreezes both.
    property int cardTop: -1
    property int maxRowsHeight: -1
    readonly property int centeredTop: Math.max(Style.gapsOut, Math.round((height - root.cardHeight) / 2))
    readonly property int effectiveCardTop: cardTop >= 0 ? cardTop : centeredTop
    function freezeCardTop() {
      if (visible && cardTop < 0) {
        cardTop = effectiveCardTop;
        maxRowsHeight = root.visibleRowsHeight;
      }
    }
    onVisibleChanged: if (!visible) {
      cardTop = -1;
      maxRowsHeight = -1;
    }

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.cancel()
    }

    // Hard 6px pixel drop shadow matching Clean Deck V1.
    Rectangle {
      x: card.x + 6
      y: card.y + 6
      width: card.width
      height: card.height
      radius: 0
      color: "#060812"
      border.width: 1
      border.color: Commons.Color.muted
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: Math.min(root.cardHeight, panel.height - Style.gapsOut - panel.effectiveCardTop)
      radius: root.cornerRadius
      anchors.horizontalCenter: parent.horizontalCenter
      y: panel.effectiveCardTop
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea {
        anchors.fill: parent
        onClicked: {}
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        z: root.deleteConfirmOpen ? 20 : 0
        focus: true

        // Map physical evdev+8 keycodes to US ASCII so typing and Ctrl shortcuts
        // work in English even while the active Hyprland layout is Persian (ir).
        // Free-text input prompts (mode === "input") keep the native layout text.
        readonly property var usKeyMap: ({
          49: ["`", "~"],
          10: ["1", "!"], 11: ["2", "@"], 12: ["3", "#"], 13: ["4", "$"], 14: ["5", "%"],
          15: ["6", "^"], 16: ["7", "&"], 17: ["8", "*"], 18: ["9", "("], 19: ["0", ")"],
          20: ["-", "_"], 21: ["=", "+"],
          24: ["q", "Q"], 25: ["w", "W"], 26: ["e", "E"], 27: ["r", "R"], 28: ["t", "T"],
          29: ["y", "Y"], 30: ["u", "U"], 31: ["i", "I"], 32: ["o", "O"], 33: ["p", "P"],
          34: ["[", "{"], 35: ["]", "}"], 51: ["\\", "|"],
          38: ["a", "A"], 39: ["s", "S"], 40: ["d", "D"], 41: ["f", "F"], 42: ["g", "G"],
          43: ["h", "H"], 44: ["j", "J"], 45: ["k", "K"], 46: ["l", "L"],
          47: [";", ":"], 48: ["'", "\""],
          52: ["z", "Z"], 53: ["x", "X"], 54: ["c", "C"], 55: ["v", "V"], 56: ["b", "B"],
          57: ["n", "N"], 58: ["m", "M"],
          59: [",", "<"], 60: [".", ">"], 61: ["/", "?"],
          65: [" ", " "]
        })

        function isCtrlKey(event, qtKey, scanCode) {
          return event.modifiers === Qt.ControlModifier && (event.key === qtKey || event.nativeScanCode === scanCode);
        }

        function usKeyText(event) {
          if ((event.modifiers & ~(Qt.ShiftModifier | Qt.KeypadModifier)) !== 0)
            return "";
          if (root.mode !== "input") {
            var pair = usKeyMap[event.nativeScanCode];
            if (pair)
              return (event.modifiers & Qt.ShiftModifier) ? pair[1] : pair[0];
          }
          if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127)
            return event.text;
          return "";
        }

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function (event) {
          if (root.deleteConfirmOpen) {
            if (deleteConfirm.handleKey(event))
              event.accepted = true;
            return;
          }
          if (event.key === Qt.Key_Delete) {
            root.requestDeleteSelected();
            event.accepted = true;
          } else if (event.key === Qt.Key_Escape) {
            if (root.filterText)
              root.setFilter("");
            else
              root.cancel();
            event.accepted = true;
          } else if (isCtrlKey(event, Qt.Key_J, 44) || isCtrlKey(event, Qt.Key_N, 57)) {
            root.select(root.isAppsGrid ? root.gridColumns : 1);
            event.accepted = true;
          } else if (isCtrlKey(event, Qt.Key_K, 45) || isCtrlKey(event, Qt.Key_P, 33)) {
            root.select(root.isAppsGrid ? -root.gridColumns : -1);
            event.accepted = true;
          } else if (event.key === Qt.Key_Home) {
            if (displayModel.count > 0) {
              root.disarmPointer();
              root.cursorActive = true;
              root.selectedIndex = 0;
              root.revealCursor();
            }
            event.accepted = true;
          } else if (event.key === Qt.Key_End) {
            if (displayModel.count > 0) {
              root.disarmPointer();
              root.cursorActive = true;
              root.selectedIndex = displayModel.count - 1;
              root.revealCursor();
            }
            event.accepted = true;
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText));
            event.accepted = true;
          } else if (root.filterText && isCtrlKey(event, Qt.Key_U, 30)) {
            root.setFilter("");
            event.accepted = true;
          } else if ((event.key === Qt.Key_Backspace || ((event.key === Qt.Key_Left || isCtrlKey(event, Qt.Key_H, 43)) && !root.isAppsGrid)) && !root.filterText) {
            root.goBack();
            event.accepted = true;
          } else if (event.key === Qt.Key_Up) {
            root.select(root.isAppsGrid ? -root.gridColumns : -1);
            event.accepted = true;
          } else if (event.key === Qt.Key_Down) {
            root.select(root.isAppsGrid ? root.gridColumns : 1);
            event.accepted = true;
          } else if ((event.key === Qt.Key_Left || isCtrlKey(event, Qt.Key_H, 43)) && root.isAppsGrid) {
            root.select(-1);
            event.accepted = true;
          } else if ((event.key === Qt.Key_Right || isCtrlKey(event, Qt.Key_L, 46)) && root.isAppsGrid) {
            root.select(1);
            event.accepted = true;
          } else if (event.key === Qt.Key_PageUp) {
            root.select(root.isAppsGrid ? -root.gridColumns * 3 : -6);
            event.accepted = true;
          } else if (event.key === Qt.Key_PageDown) {
            root.select(root.isAppsGrid ? root.gridColumns * 3 : 6);
            event.accepted = true;
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || ((event.key === Qt.Key_Right || isCtrlKey(event, Qt.Key_L, 46)) && !root.isAppsGrid)) {
            if (root.dmenuActive) {
              if (root.mode === "input")
                root.applyDmenuSelection(root.filterText);
              else if (displayModel.count > 0)
                root.activateIndex(root.cursorActive ? root.selectedIndex : 0);
            } else if (root.cursorActive)
              root.activateIndex(root.selectedIndex);
            else if (displayModel.count > 0)
              root.cursorActive = true;
            event.accepted = true;
          } else {
            var ch = usKeyText(event);
            if (ch) {
              root.setFilter(root.filterText + ch);
              event.accepted = true;
            }
          }
        }

        ConfirmDialog {
          id: deleteConfirm

          anchors.fill: parent
          opened: root.deleteConfirmOpen
          z: 10
          message: "Do you want to uninstall " + ((root.deleteTarget && root.deleteTarget.label) || "") + "?"
          confirmText: "Uninstall"
          background: root.background
          foreground: root.foreground
          scrim: root.scrim
          selectedBackground: root.selectedBackground
          selectedText: root.selectedText
          fontFamily: root.fontFamily
          cornerRadius: root.cornerRadius
          onCanceled: root.cancelDelete()
          onConfirmed: root.confirmDelete()
        }
      }

      Column {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: root.contentSpacing

        // Clean Deck V1 Title Band + Gold 2px rule
        Column {
          width: parent.width
          spacing: 0

          Rectangle {
            width: parent.width
            height: root.titleBarHeight
            radius: 0
            color: "#1a1f3d"

            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u25C8 " + (root.dmenuActive ? root.dmenuPrompt : (root.activeMenu === "root" ? "ORBITAL MENU" : ((root.item(root.activeMenu) ? (root.item(root.activeMenu).title || root.item(root.activeMenu).label) : "MENU").toUpperCase())))
              color: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Text {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: displayModel.count + " ITEMS"
              color: Commons.Color.notifications.countdown
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              renderType: Text.QtRendering

              SequentialAnimation on opacity {
                running: panel.visible && !Style.reduceMotion
                loops: Animation.Infinite
                NumberAnimation { from: 1.0; to: 0.55; duration: 1200; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.55; to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
              }
            }
          }

          Rectangle {
            width: parent.width
            height: 2
            color: Commons.Color.accent
          }
        }

        // Recessed search/filter bar with >_ prompt
        Rectangle {
          width: parent.width
          height: root.headerHeight
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: root.filterText ? Commons.Color.accent : Commons.Color.muted

          Row {
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: ">_"
              color: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Text {
              id: searchText
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, parent.width - Style.space(34))
              text: root.filterText || "Filter commands..."
              color: root.foreground
              opacity: root.filterText ? 1 : 0.52
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              elide: root.filterText ? Text.ElideLeft : Text.ElideRight
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              anchors.verticalCenterOffset: 4
              width: 7
              height: 2
              color: Commons.Color.notifications.countdown
              visible: panel.visible && root.mode !== "input"
              SequentialAnimation on opacity {
                running: panel.visible && !Style.reduceMotion
                loops: Animation.Infinite
                NumberAnimation { from: 1; to: 1; duration: 500 }
                NumberAnimation { from: 0; to: 0; duration: 500 }
              }
            }
          }
        }

        Item {
          id: resultsViewport
          width: parent.width
          height: root.visibleRowsHeight

          ListView {
            id: resultList
            anchors.fill: parent
            visible: !root.isAppsGrid
            model: displayModel
            clip: true
            spacing: root.rowSpacing
            boundsBehavior: Flickable.StopAtBounds

            section.property: "section"
            section.criteria: ViewSection.FullString
            section.delegate: Item {
              required property string section

              width: ListView.view.width
              height: section === "drilldown" ? root.dividerHeight : 0
              visible: section === "drilldown"

              Rectangle {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(4)
                anchors.right: parent.right
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                height: Style.spacing.hairline
                color: Util.alpha(root.foreground, 0.2)
              }
            }

            delegate: BorderSurface {
              id: row
              required property int index
              required property string itemId
              required property string kind
              required property string icon
              required property string iconFont
              required property string appIcon
              required property string appId
              required property string label
              required property string target
              required property string detail
              required property string path
              required property string action
              required property int childCount

              readonly property bool hasCursor: root.cursorActive && row.index === root.selectedIndex
              readonly property bool isApp: row.kind === "app"
              readonly property string pixelSpriteId: row.isApp ? "" : root.resolvePixelSprite(row.itemId)
              readonly property bool usePixelSprite: pixelSpriteId.length > 0
              readonly property bool hasIcon: row.icon.length > 0 || row.isApp || row.usePixelSprite
              readonly property color stripeColor: root.categoryAccent(row.itemId)
              property real arrowShift: 0

              width: ListView.view.width - 3
              height: root.rowHeightForDetail(row.detail)
              radius: 0
              color: row.hasCursor ? root.selectedBackground : "#0a0c1a"
              borderSpec: row.hasCursor
                ? root.selectedBorderSpec
                : Border.surfaceSpec("menu", "inactive-border", "#28305c", 1)

              // Left 2px category accent stripe matching the top bar's Slate + Stripe grammar.
              Rectangle {
                visible: !row.hasCursor
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 2
                color: row.stripeColor
                z: 2
              }

              // Animated sliding selector arrow on the active gold-invert row.
              SequentialAnimation {
                running: row.hasCursor && panel.visible && !Style.reduceMotion
                loops: Animation.Infinite
                onRunningChanged: if (!running) row.arrowShift = 0
                NumberAnimation { target: row; property: "arrowShift"; from: 0; to: 3; duration: 420; easing.type: Easing.InOutSine }
                NumberAnimation { target: row; property: "arrowShift"; from: 3; to: 0; duration: 420; easing.type: Easing.InOutSine }
              }

              // Hard 3px pixel shadow behind the active row only.
              Rectangle {
                visible: row.hasCursor
                z: -1
                x: 3
                y: 3
                width: parent.width
                height: parent.height
                radius: 0
                color: "#060812"
              }

              // Crisp sliding ▸ slot for active row.
              Text {
                id: activeArrow
                visible: row.hasCursor
                textFormat: Text.PlainText
                text: "\u25B8"
                color: "#060812"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                renderType: Text.QtRendering
                x: root.rowReservedBorderLeft + Style.space(5) + Math.round(row.arrowShift)
                y: Math.round((parent.height - height) / 2)
              }

              // Unified icon column: pixel sprite for root categories, Nerd Font for sub-items, Image for apps.
              Item {
                id: iconSlot
                visible: row.hasIcon
                width: Style.space(26)
                height: Style.space(24)
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.space(row.hasCursor ? 18 : 11)
                anchors.verticalCenter: parent.verticalCenter

                Behavior on anchors.leftMargin {
                  enabled: panel.visible && !Style.reduceMotion
                  NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                }

                MenuPixelSprite {
                  anchors.centerIn: parent
                  visible: row.usePixelSprite
                  spriteId: row.pixelSpriteId
                  tint: row.hasCursor ? "#060812" : row.stripeColor
                  bgPunch: row.hasCursor ? root.selectedBackground : "#0a0c1a"
                  active: row.hasCursor
                }

                Text {
                  id: iconText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  visible: row.hasIcon && !row.isApp && !row.usePixelSprite
                  text: row.icon
                  color: row.hasCursor ? "#060812" : row.stripeColor
                  font.family: row.iconFont.length > 0 ? row.iconFont : root.fontFamily
                  font.pixelSize: Style.font.icon
                  horizontalAlignment: Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                }

                Image {
                  id: appIconImage
                  anchors.centerIn: parent
                  visible: row.isApp
                  width: Style.font.iconLarge
                  height: Style.font.iconLarge
                  fillMode: Image.PreserveAspectFit
                  smooth: false
                  mipmap: false
                  sourceSize.width: width * Screen.devicePixelRatio
                  sourceSize.height: height * Screen.devicePixelRatio
                  source: row.isApp ? (root.appLibrary ? root.appLibrary.iconSource(row.appIcon) : root.fallbackIcon(row.appIcon)) : ""
                  asynchronous: true
                }
              }

              Column {
                id: contentColumn
                anchors.left: row.hasIcon ? iconSlot.right : parent.left
                anchors.leftMargin: row.hasIcon ? Style.space(7) : root.rowReservedBorderLeft + Style.space(row.hasCursor ? 20 : 14)
                anchors.right: trail.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  id: labelText
                  textFormat: Text.PlainText
                  width: parent.width
                  text: row.label
                  color: row.hasCursor ? "#060812" : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.subtitle
                  font.bold: row.hasCursor
                  renderType: Text.QtRendering
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: row.detail
                  visible: (root.filterText || row.kind === "dmenu") && row.detail.length > 0
                  color: row.hasCursor ? "#060812" : root.foreground
                  opacity: row.hasCursor ? 0.78 : 0.56
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  renderType: Text.QtRendering
                  elide: Text.ElideRight
                }
              }

              // Retro module tag badge on the right (GRID / SUB / CMD)
              Rectangle {
                id: trail
                anchors.right: parent.right
                anchors.rightMargin: root.rowReservedBorderRight + Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                width: tagLabel.implicitWidth + Style.space(10)
                height: Style.space(18)
                radius: 0
                color: row.hasCursor ? "#060812" : "#12162b"
                border.width: row.hasCursor ? 0 : 1
                border.color: row.target === "apps" ? row.stripeColor : "#28305c"

                Text {
                  id: tagLabel
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: row.target === "apps" ? "GRID" : (row.kind === "menu" || row.kind === "link" ? "SUB" : "CMD")
                  color: row.hasCursor ? Commons.Color.accent : (row.target === "apps" ? row.stripeColor : "#91a0c9")
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  renderType: Text.QtRendering
                }
              }

              MouseArea {
                id: mouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectFromPointer(row.index, row, {
                  "x": mouseArea.mouseX,
                  "y": mouseArea.mouseY
                })
                onPositionChanged: function (mouse) {
                  root.selectFromPointer(row.index, row, mouse);
                }
                onClicked: {
                  root.cursorActive = true;
                  root.selectedIndex = row.index;
                  root.activateIndex(row.index, true);
                }
              }
            }
          }

          GridView {
            id: appGrid
            anchors.fill: parent
            visible: root.isAppsGrid
            model: displayModel
            clip: true
            cellWidth: Math.floor(parent.width / Math.max(1, root.gridColumns))
            cellHeight: root.gridCellHeight
            boundsBehavior: Flickable.StopAtBounds

            delegate: Item {
              id: cell
              required property int index
              required property string kind
              required property string label
              required property string appIcon
              required property string appId
              width: GridView.view.cellWidth
              height: root.gridCellHeight

              readonly property bool hasCursor: root.cursorActive && cell.index === root.selectedIndex
              readonly property bool isApp: cell.kind === "app"

              Rectangle {
                visible: cell.hasCursor
                x: mSlot.x + 3
                y: mSlot.y + 3
                width: mSlot.width
                height: mSlot.height
                radius: 0
                color: "#060812"
              }

              Rectangle {
                id: mSlot
                anchors.fill: parent
                anchors.margins: 5
                radius: 0
                color: cell.hasCursor ? "#1a1f3d" : "#0a0c1a"
                border.width: cell.hasCursor ? 2 : 1
                border.color: cell.hasCursor ? Commons.Color.accent : "#28305c"

                Image {
                  anchors.horizontalCenter: parent.horizontalCenter
                  anchors.top: parent.top
                  anchors.topMargin: Style.space(12)
                  width: 48
                  height: 48
                  visible: cell.isApp
                  fillMode: Image.PreserveAspectFit
                  smooth: false
                  mipmap: false
                  sourceSize.width: width * Screen.devicePixelRatio
                  sourceSize.height: height * Screen.devicePixelRatio
                  source: cell.isApp ? (root.appLibrary ? root.appLibrary.iconSource(cell.appIcon) : root.fallbackIcon(cell.appIcon)) : ""
                  asynchronous: true
                }

                Rectangle {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.margins: 6
                  height: Math.max(Style.space(22), mLabel.contentHeight + Style.space(6))
                  radius: 0
                  color: cell.hasCursor ? Commons.Color.accent : "transparent"

                  Text {
                    id: mLabel
                    anchors.centerIn: parent
                    width: parent.width - Style.space(8)
                    textFormat: Text.PlainText
                    text: cell.label
                    color: cell.hasCursor ? "#060812" : root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: cell.hasCursor
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                  }
                }
              }

              MouseArea {
                id: cellMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectFromPointer(cell.index, cell, {
                  "x": cellMouse.mouseX,
                  "y": cellMouse.mouseY
                })
                onPositionChanged: function (mouse) {
                  root.selectFromPointer(cell.index, cell, mouse);
                }
                onClicked: {
                  root.cursorActive = true;
                  root.selectedIndex = cell.index;
                  root.activateIndex(cell.index, true);
                }
              }
            }
          }

          // Scroll scrims. The clipped row already marks the fold at rest;
          // these keep both edges honest once the list has been scrolled,
          // when content hides above the card top as well as below. Strength
          // tracks the distance still hidden past each edge rather than
          // animating on a clock, so a programmatic jump (wrapping from the
          // last row back to the first) lands with the fade already applied.
          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.min(Style.space(28), parent.height / 2)
            visible: opacity > 0
            opacity: resultList.contentHeight > resultList.height ? Math.max(0, Math.min(1, (resultList.contentY - resultList.originY) / height)) : 0
            gradient: Gradient {
              GradientStop {
                position: 0
                color: root.background
              }
              GradientStop {
                position: 1
                color: Util.alpha(root.background, 0)
              }
            }
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.min(Style.space(28), parent.height / 2)
            visible: opacity > 0
            opacity: resultList.contentHeight > resultList.height ? Math.max(0, Math.min(1, (resultList.originY + resultList.contentHeight - resultList.height - resultList.contentY) / height)) : 0
            gradient: Gradient {
              GradientStop {
                position: 0
                color: Util.alpha(root.background, 0)
              }
              GradientStop {
                position: 1
                color: root.background
              }
            }
          }

          Column {
            anchors.centerIn: parent
            spacing: Style.space(8)
            visible: displayModel.count === 0 && root.mode !== "input"

            Text {
              text: "󰈉"
              color: Commons.Color.accent
              opacity: 0.85
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              horizontalAlignment: Text.AlignHCenter
              width: Style.space(320)
            }

            Text {
              textFormat: Text.PlainText
              text: root.filterText ? "No matches for “" + root.filterText + "”" : "Nothing here yet"
              color: root.foreground
              opacity: 0.7
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              horizontalAlignment: Text.AlignHCenter
              width: Style.space(320)
            }
          }
        }

        // Clean Deck V1 footer status bar
        Rectangle {
          width: parent.width
          height: root.footerHeight
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: "#28305c"

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u2191\u2193 MOVE \u00B7 \u21B5 OPEN"
            color: "#6f7ba8"
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "ESC CLOSE"
            color: Commons.Color.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }
      }
    }
  }
}

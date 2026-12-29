// The names a card's icon may go by, best first. Toast.qml looks them up in
// the icon theme and the desktop entries, in the shell like
// the dock does; nothing here touches a file.
.pragma library
.import "Security.js" as Security

// A name as an icon file would spell it: "Google Chrome" -> google-chrome.
function slug(text) {
  return String(text || "").slice(0, 256).toLowerCase()
    .replace(/[^a-z0-9._-]+/g, "-").replace(/^[-.]+|[-.]+$/g, "").slice(0, 100)
}

function unique(names) {
  var out = []
  for (var i = 0; i < names.length; i++)
    if (names[i] && out.indexOf(names[i]) < 0) out.push(names[i])
  return out
}

// app.slack.com -> app.slack.com, slack. The middle label is almost always the
// name of the thing; the site is never fetched, only named.
var SITE_PREFIXES = ["www", "app", "web", "my", "m"]
function siteNames(source) {
  var host = Security.canonicalHostname(String(source || ""))
  if (!host) return []
  var labels = host.split(".").filter(function(label) { return SITE_PREFIXES.indexOf(label) < 0 })
  var names = [host]
  if (labels.length >= 2) names.push(labels[labels.length - 2])
  if (labels.length) names.push(labels[0])
  return unique(names)
}

// Notification senders often emit friendly names ("Telegram Desktop",
// "Spotify", "OBS") that differ from the Orbital Drift pixel SVG filenames.
var PIXEL_ALIASES = {
  "alacritty": ["Alacritty"],
  "terminal": ["utilities-terminal", "Alacritty"],
  "foot": ["utilities-terminal", "Alacritty"],
  "shell": ["utilities-terminal"],
  "telegram": ["org.telegram.desktop"],
  "telegram-desktop": ["org.telegram.desktop"],
  "telegramdesktop": ["org.telegram.desktop"],
  "spotify": ["spotify-client", "spotify-terminal"],
  "spotify-client": ["spotify-client"],
  "spotiterm": ["spotify-terminal", "spotify-client"],
  "discord": ["discord"],
  "vesktop": ["discord"],
  "vencord": ["discord"],
  "obs": ["com.obsproject.Studio"],
  "obs-studio": ["com.obsproject.Studio"],
  "teamspeak": ["teamspeak3"],
  "teamspeak-3": ["teamspeak3"],
  "ts3": ["teamspeak3"],
  "ts3client": ["teamspeak3"],
  "localsend": ["localsend"],
  "nearby": ["localsend"],
  "oma-nearby": ["localsend"],
  "oma.nearby": ["localsend"],
  "gpu-screen-recorder": ["gpu-screen-recorder"],
  "gpu-screen-recorder-ui": ["gpu-screen-recorder"],
  "gsr": ["gpu-screen-recorder"],
  "gsr-ui": ["gpu-screen-recorder"],
  "gsr-notify": ["gpu-screen-recorder"],
  "disks": ["org.gnome.DiskUtility"],
  "gnome-disks": ["org.gnome.DiskUtility"],
  "document-viewer": ["org.gnome.Papers"],
  "papers": ["org.gnome.Papers"],
  "evince": ["org.gnome.Papers"],
  "openrgb": ["org.openrgb.OpenRGB"],
  "deadlock": ["steam_icon_1422450"],
  "antigravity": ["antigravity", "omarchy-agent-agy"],
  "agy": ["omarchy-agent-agy", "antigravity"],
  "settings": ["applications-system"],
  "system": ["applications-system"],
  "files": ["folio"],
  "nautilus": ["folio"],
  "file-manager": ["folio"],
  "screenshot": ["omasnap"],
  "omasnap": ["omasnap"],
  "omaview": ["omaview"],
  "omacut": ["omacut"],
  "monologue": ["monologue"],
  "plain": ["plain"],
  "hype": ["hype"],
  "signed": ["signed"],
  "cmake": ["CMakeSetup"],
  "cmakesetup": ["CMakeSetup"],
  "vscode": ["omarchy-agent"],
  "neovim": ["nvim"],
  "vim": ["nvim"],
  "google-chrome": ["chromium"],
  "chrome": ["chromium"],
  "librewolf": ["firefox"],
  "acid.todo": ["acid-todo-reminder", "acid-todo"],
  "acid-todo": ["acid-todo", "acid-todo-reminder"],
  "acid-todo-reminder": ["acid-todo-reminder", "acid-todo"],
  "todo": ["acid-todo"],
  "reminder": ["acid-todo-reminder", "acid-todo"],
  "reminders": ["acid-todo-reminder", "acid-todo"]
}

function expandAliases(names) {
  var out = []
  for (var i = 0; i < names.length; i++) {
    var name = String(names[i] || "")
    if (!name) continue
    out.push(name)
    var key = slug(name)
    var extra = PIXEL_ALIASES[key] || PIXEL_ALIASES[name.toLowerCase()]
    if (extra) {
      for (var j = 0; j < extra.length; j++) out.push(extra[j])
    }
  }
  return out
}

// What to look for, in order. A site comes first and its browser last, and a
// site's names only as exact icon names: a fuzzy desktop-entry match on
// a domain label is how mail.google.com ends up wearing Google Contacts. The
// hint of a browser notification always names the browser, so it waits too.
// An anonymous sender (omarchy-action, notify-send) names no app: looked up,
// omarchy-action resolves to the Omarchy logo, covering the glyph it sent.
function candidates(row) {
  row = row || {}
  var site = String(row.groupKey || "").indexOf("web:") === 0 ? siteNames(row.source) : []
  var appIcon = String(row.appIcon || ""), source = String(row.source || ""), app = String(row.app || "")
  if (app === "omarchy-action" || app === "notify-send") app = source = ""
  var own = [appIcon, source, app]
  var themed = site.length ? site : [appIcon]
  for (var i = 0; i < own.length; i++) themed = themed.concat([own[i], slug(own[i])])
  themed = expandAliases(themed)
  return {
    themed: unique(themed.map(function(name) { return /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,255}$/.test(name) ? name : "" })),
    entries: unique(site.length ? [appIcon, app] : own)
  }
}

// A one-colour icon to tint with the theme's text colour, known by the
// freedesktop -symbolic name, as an image://icon/ name or a file path.
function isSymbolic(source) {
  var text = String(source || "").split("?")[0]
  return /-symbolic$/.test(text) || text.indexOf("/symbolic/") >= 0 || /-symbolic\.[A-Za-z]+$/.test(text)
}

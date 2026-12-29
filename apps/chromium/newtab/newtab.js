// Orbital Drift (Night Voyage) — Chromium Space Home
// Exact 8 pinned shortcuts & 16x16 pixel SVGs ported 1:1 from Firefox userContent.css

const PIXEL_ICONS = {
  "ip-api.com": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='4' y='3' width='6' height='1' fill='%235ce1e6'/%3E%3Crect x='2' y='4' width='2' height='1' fill='%235ce1e6'/%3E%3Crect x='10' y='4' width='2' height='1' fill='%235ce1e6'/%3E%3Crect x='1' y='5' width='1' height='6' fill='%235ce1e6'/%3E%3Crect x='12' y='5' width='1' height='6' fill='%235ce1e6'/%3E%3Crect x='2' y='11' width='2' height='1' fill='%235ce1e6'/%3E%3Crect x='10' y='11' width='2' height='1' fill='%235ce1e6'/%3E%3Crect x='4' y='12' width='6' height='1' fill='%235ce1e6'/%3E%3Crect x='2' y='5' width='10' height='6' fill='%23102542'/%3E%3Crect x='4' y='4' width='6' height='8' fill='%23102542'/%3E%3Crect x='2' y='7' width='10' height='1' fill='%235ce1e6'/%3E%3Crect x='3' y='10' width='8' height='1' fill='%232c7f99'/%3E%3Crect x='6' y='4' width='1' height='8' fill='%232c7f99'/%3E%3Crect x='4' y='5' width='1' height='6' fill='%231f5d78'/%3E%3Crect x='9' y='5' width='1' height='6' fill='%231f5d78'/%3E%3Crect x='10' y='1' width='4' height='1' fill='%23ffd580'/%3E%3Crect x='9' y='2' width='6' height='3' fill='%23f0be67'/%3E%3Crect x='11' y='3' width='2' height='1' fill='%23060812'/%3E%3Crect x='10' y='5' width='4' height='1' fill='%23d99b38'/%3E%3Crect x='11' y='6' width='2' height='1' fill='%23d99b38'/%3E%3Crect x='11' y='7' width='1' height='1' fill='%23ffd580'/%3E%3C/svg%3E",
  "github.com": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='3' y='2' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='11' y='2' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='4' y='3' width='8' height='1' fill='%23dfe6fa'/%3E%3Crect x='3' y='4' width='10' height='5' fill='%23dfe6fa'/%3E%3Crect x='2' y='5' width='12' height='3' fill='%23dfe6fa'/%3E%3Crect x='4' y='5' width='8' height='3' fill='%23161b33'/%3E%3Crect x='5' y='6' width='2' height='2' fill='%235ce1e6'/%3E%3Crect x='9' y='6' width='2' height='2' fill='%235ce1e6'/%3E%3Crect x='4' y='9' width='8' height='1' fill='%23b38cd9'/%3E%3Crect x='5' y='10' width='6' height='3' fill='%23dfe6fa'/%3E%3Crect x='3' y='10' width='2' height='2' fill='%23b38cd9'/%3E%3Crect x='2' y='9' width='1' height='2' fill='%23b38cd9'/%3E%3Crect x='5' y='13' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='9' y='13' width='2' height='2' fill='%23dfe6fa'/%3E%3C/svg%3E",
  "store.steampowered.com": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='5' y='1' width='6' height='1' fill='%2366c0f4'/%3E%3Crect x='3' y='2' width='2' height='1' fill='%2366c0f4'/%3E%3Crect x='11' y='2' width='2' height='1' fill='%2366c0f4'/%3E%3Crect x='2' y='3' width='1' height='2' fill='%2366c0f4'/%3E%3Crect x='13' y='3' width='1' height='2' fill='%2366c0f4'/%3E%3Crect x='1' y='5' width='1' height='6' fill='%233b86b8'/%3E%3Crect x='14' y='5' width='1' height='6' fill='%233b86b8'/%3E%3Crect x='2' y='11' width='1' height='2' fill='%232a5d82'/%3E%3Crect x='13' y='11' width='1' height='2' fill='%232a5d82'/%3E%3Crect x='3' y='13' width='2' height='1' fill='%231c3f59'/%3E%3Crect x='11' y='13' width='2' height='1' fill='%231c3f59'/%3E%3Crect x='5' y='14' width='6' height='1' fill='%231c3f59'/%3E%3Crect x='5' y='2' width='6' height='12' fill='%2317304a'/%3E%3Crect x='3' y='3' width='10' height='10' fill='%2317304a'/%3E%3Crect x='2' y='5' width='12' height='6' fill='%2317304a'/%3E%3Crect x='8' y='3' width='4' height='1' fill='%23dfe6fa'/%3E%3Crect x='7' y='4' width='1' height='4' fill='%23dfe6fa'/%3E%3Crect x='12' y='4' width='1' height='4' fill='%23dfe6fa'/%3E%3Crect x='8' y='8' width='4' height='1' fill='%23dfe6fa'/%3E%3Crect x='9' y='5' width='2' height='2' fill='%2366c0f4'/%3E%3Crect x='6' y='7' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='5' y='8' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='4' y='9' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='7' y='8' width='2' height='1' fill='%23dfe6fa'/%3E%3Crect x='1' y='9' width='3' height='2' fill='%23dfe6fa'/%3E%3Crect x='3' y='10' width='3' height='3' fill='%23dfe6fa'/%3E%3Crect x='4' y='11' width='1' height='1' fill='%2317304a'/%3E%3C/svg%3E",
  "steamdb.info": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='2' y='2' width='8' height='1' fill='%2385f2f7'/%3E%3Crect x='1' y='3' width='10' height='2' fill='%232c7f99'/%3E%3Crect x='2' y='4' width='8' height='1' fill='%23143a52'/%3E%3Crect x='1' y='6' width='10' height='2' fill='%232c7f99'/%3E%3Crect x='2' y='6' width='8' height='1' fill='%235ce1e6'/%3E%3Crect x='1' y='9' width='10' height='3' fill='%231d4d6b'/%3E%3Crect x='2' y='9' width='8' height='1' fill='%235ce1e6'/%3E%3Crect x='3' y='12' width='6' height='1' fill='%23143a52'/%3E%3Crect x='9' y='7' width='4' height='1' fill='%23ffd580'/%3E%3Crect x='8' y='8' width='6' height='4' fill='%23f0be67'/%3E%3Crect x='9' y='12' width='4' height='1' fill='%23d99b38'/%3E%3Crect x='10' y='9' width='2' height='2' fill='%23060812'/%3E%3Crect x='6' y='11' width='3' height='2' fill='%23dfe6fa'/%3E%3Crect x='4' y='12' width='2' height='2' fill='%23dfe6fa'/%3E%3Crect x='5' y='13' width='1' height='1' fill='%23060812'/%3E%3C/svg%3E",
  "youtube.com": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='2' y='3' width='12' height='1' fill='%23ff949d'/%3E%3Crect x='1' y='4' width='14' height='8' fill='%23e06c75'/%3E%3Crect x='2' y='12' width='12' height='1' fill='%23a83b46'/%3E%3Crect x='1' y='11' width='1' height='1' fill='%23a83b46'/%3E%3Crect x='14' y='11' width='1' height='1' fill='%23a83b46'/%3E%3Crect x='6' y='5' width='1' height='6' fill='%23fff7eb'/%3E%3Crect x='7' y='6' width='1' height='4' fill='%23fff7eb'/%3E%3Crect x='8' y='6' width='1' height='4' fill='%23fff7eb'/%3E%3Crect x='9' y='7' width='1' height='2' fill='%23fff7eb'/%3E%3Crect x='10' y='7' width='1' height='1' fill='%23ffd580'/%3E%3C/svg%3E",
  "twitch.tv": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='3' y='1' width='11' height='1' fill='%23cca9f0'/%3E%3Crect x='2' y='2' width='12' height='9' fill='%239d70d4'/%3E%3Crect x='13' y='2' width='1' height='9' fill='%23734ca6'/%3E%3Crect x='4' y='3' width='8' height='6' fill='%23dfe6fa'/%3E%3Crect x='6' y='4' width='1' height='3' fill='%23462575'/%3E%3Crect x='9' y='4' width='1' height='3' fill='%23462575'/%3E%3Crect x='3' y='11' width='9' height='1' fill='%23734ca6'/%3E%3Crect x='4' y='12' width='3' height='2' fill='%239d70d4'/%3E%3Crect x='7' y='12' width='1' height='1' fill='%23734ca6'/%3E%3Crect x='5' y='14' width='1' height='1' fill='%23734ca6'/%3E%3C/svg%3E",
  "plugins.omarchy.org": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='4' y='1' width='2' height='4' fill='%23f0be67'/%3E%3Crect x='4' y='1' width='1' height='2' fill='%23ffd580'/%3E%3Crect x='10' y='1' width='2' height='4' fill='%23f0be67'/%3E%3Crect x='10' y='1' width='1' height='2' fill='%23ffd580'/%3E%3Crect x='2' y='5' width='12' height='1' fill='%23a2f2cc'/%3E%3Crect x='2' y='6' width='12' height='3' fill='%236fd6a7'/%3E%3Crect x='2' y='9' width='12' height='1' fill='%233a8c68'/%3E%3Crect x='4' y='7' width='2' height='1' fill='%23060812'/%3E%3Crect x='7' y='7' width='2' height='1' fill='%235ce1e6'/%3E%3Crect x='10' y='7' width='2' height='1' fill='%23060812'/%3E%3Crect x='5' y='10' width='6' height='1' fill='%233a8c68'/%3E%3Crect x='7' y='11' width='2' height='3' fill='%236fd6a7'/%3E%3Crect x='9' y='13' width='4' height='1' fill='%235ce1e6'/%3E%3Crect x='12' y='11' width='1' height='2' fill='%235ce1e6'/%3E%3C/svg%3E",
  "open.spotify.com": "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' shape-rendering='crispEdges'%3E%3Crect x='5' y='1' width='6' height='1' fill='%238df0c1'/%3E%3Crect x='3' y='2' width='10' height='1' fill='%236fd6a7'/%3E%3Crect x='2' y='3' width='12' height='2' fill='%2332c27a'/%3E%3Crect x='1' y='5' width='14' height='6' fill='%232db571'/%3E%3Crect x='2' y='11' width='12' height='2' fill='%23228c58'/%3E%3Crect x='3' y='13' width='10' height='1' fill='%23186640'/%3E%3Crect x='5' y='14' width='6' height='1' fill='%23124d30'/%3E%3Crect x='4' y='5' width='6' height='1' fill='%23060812'/%3E%3Crect x='10' y='6' width='2' height='1' fill='%23060812'/%3E%3Crect x='4' y='8' width='5' height='1' fill='%23060812'/%3E%3Crect x='9' y='9' width='2' height='1' fill='%23060812'/%3E%3Crect x='5' y='11' width='3' height='1' fill='%23060812'/%3E%3Crect x='8' y='12' width='1' height='1' fill='%23060812'/%3E%3C/svg%3E",
};

const DEFAULT_PINS = [
  { label: "ip-api",  url: "https://ip-api.com/",            acc: "#5ce1e6", edge: "#1e5f70", glow: "rgba(92,225,230,0.34)" },
  { label: "github",  url: "https://github.com/",            acc: "#b38cd9", edge: "#4e3470", glow: "rgba(179,140,217,0.36)" },
  { label: "steam",   url: "https://store.steampowered.com/",acc: "#66c0f4", edge: "#1f4f73", glow: "rgba(102,192,244,0.36)" },
  { label: "steamdb", url: "https://steamdb.info/",          acc: "#5ce1e6", edge: "#5c4b23", glow: "rgba(240,190,103,0.32)" },
  { label: "youtube", url: "https://www.youtube.com/",       acc: "#e06c75", edge: "#6b262f", glow: "rgba(224,108,117,0.36)" },
  { label: "twitch",  url: "https://www.twitch.tv/",         acc: "#9d70d4", edge: "#462575", glow: "rgba(157,112,212,0.36)" },
  { label: "plugins", url: "https://plugins.omarchy.org/",   acc: "#6fd6a7", edge: "#245c44", glow: "rgba(111,214,167,0.34)" },
  { label: "spotify", url: "https://open.spotify.com/",      acc: "#32c27a", edge: "#16593a", glow: "rgba(50,194,122,0.34)" },
];

const ENGINES = [
  { key: "G",   name: "Google",     url: "https://www.google.com/search?q=", placeholder: "Search with Google or enter address…" },
  { key: "DDG", name: "DuckDuckGo", url: "https://duckduckgo.com/?q=",       placeholder: "Search with DuckDuckGo…" },
  { key: "YT",  name: "YouTube",    url: "https://www.youtube.com/results?search_query=", placeholder: "Search YouTube…" },
  { key: "GH",  name: "GitHub",     url: "https://github.com/search?q=",     placeholder: "Search GitHub repos…" },
];

const STORAGE_PINS = "od_pins_v1";
const STORAGE_PREFS = "od_prefs_v1";

function loadPins() {
  try {
    const raw = localStorage.getItem(STORAGE_PINS);
    const parsed = raw ? JSON.parse(raw) : null;
    if (Array.isArray(parsed) && parsed.length) return parsed;
  } catch {}
  return DEFAULT_PINS.slice();
}

function savePins(pins) {
  localStorage.setItem(STORAGE_PINS, JSON.stringify(pins));
}

function loadPrefs() {
  try {
    const raw = localStorage.getItem(STORAGE_PREFS);
    if (raw) return { anim: true, hud: true, engine: 0, ...JSON.parse(raw) };
  } catch {}
  return { anim: true, hud: true, engine: 0 };
}

function savePrefs(prefs) {
  localStorage.setItem(STORAGE_PREFS, JSON.stringify(prefs));
}

function pixelIconFor(url) {
  const u = String(url || "").toLowerCase();
  for (const host of Object.keys(PIXEL_ICONS)) {
    if (u.includes(host)) return PIXEL_ICONS[host];
  }
  return "";
}

function safeHref(url) {
  const s = String(url || "").trim();
  if (/^https?:\/\//i.test(s)) return s;
  return "https://" + s.replace(/^\/+/, "");
}

// ----- Jalali (Shamsi) conversion (pure JS, zero deps) -----
function toJalali(gy, gm, gd) {
  const g_d_m = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  let jy = gy <= 1600 ? 0 : 979;
  gy -= gy <= 1600 ? 621 : 1600;
  const gy2 = gm > 2 ? gy + 1 : gy;
  let days = 365 * gy + Math.floor((gy2 + 3) / 4) - Math.floor((gy2 + 99) / 100) + Math.floor((gy2 + 399) / 400) - 80 + gd + g_d_m[gm - 1];
  jy += 33 * Math.floor(days / 12053);
  days %= 12053;
  jy += 4 * Math.floor(days / 1461);
  days %= 1461;
  if (days > 365) { jy += Math.floor((days - 1) / 365); days = (days - 1) % 365; }
  const jm = days < 186 ? 1 + Math.floor(days / 31) : 7 + Math.floor((days - 186) / 30);
  const jd = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
  return { jy, jm, jd };
}

const J_MONTHS = ["", "Farvardin", "Ordibehesht", "Khordad", "Tir", "Mordad", "Shahrivar", "Mehr", "Aban", "Azar", "Dey", "Bahman", "Esfand"];
const J_DAYS = ["Yekshanbe", "Doshanbe", "Seshanbe", "Chaharshanbe", "Panjshanbe", "Jomeh", "Shanbe"];

function updateClock() {
  const now = new Date();
  const hh = String(now.getHours()).padStart(2, "0");
  const mm = String(now.getMinutes()).padStart(2, "0");
  document.getElementById("hudClock").textContent = `${hh}:${mm}`;
  const j = toJalali(now.getFullYear(), now.getMonth() + 1, now.getDate());
  document.getElementById("hudDate").textContent = `${J_DAYS[now.getDay()]} ${j.jd} ${J_MONTHS[j.jm]}`;
}

// ----- Render Keycaps -----
let pins = loadPins();
let prefs = loadPrefs();

function renderPins() {
  const grid = document.getElementById("keycapsGrid");
  grid.innerHTML = "";
  pins.forEach((pin, idx) => {
    const a = document.createElement("a");
    a.className = "od-keycap";
    a.href = safeHref(pin.url);
    a.style.setProperty("--od-acc", pin.acc || "#f0be67");
    a.style.setProperty("--od-edge", pin.edge || "#5c4b23");
    a.style.setProperty("--od-glow", pin.glow || "rgba(240,190,103,0.28)");

    const tile = document.createElement("div");
    tile.className = "od-tile";
    const icon = pixelIconFor(pin.url);
    if (icon) {
      const img = document.createElement("img");
      img.src = icon;
      img.alt = pin.label;
      tile.appendChild(img);
    } else {
      const sp = document.createElement("span");
      sp.className = "od-tile-fallback";
      sp.textContent = (pin.label || "?").slice(0, 1).toUpperCase();
      tile.appendChild(sp);
    }

    // Delete button for custom added pins beyond the core 8
    if (idx >= DEFAULT_PINS.length) {
      const del = document.createElement("button");
      del.className = "od-del-btn";
      del.type = "button";
      del.textContent = "✕";
      del.title = "Remove shortcut";
      del.addEventListener("click", (e) => {
        e.preventDefault();
        e.stopPropagation();
        pins.splice(idx, 1);
        savePins(pins);
        renderPins();
      });
      tile.appendChild(del);
    }

    const lbl = document.createElement("span");
    lbl.className = "od-label";
    lbl.textContent = pin.label;

    a.appendChild(tile);
    a.appendChild(lbl);
    grid.appendChild(a);
  });
}

function applyPrefs() {
  document.body.classList.toggle("no-anim", !prefs.anim);
  document.getElementById("hudCard").classList.toggle("hidden", !prefs.hud);
  document.getElementById("animToggle").checked = !!prefs.anim;
  document.getElementById("hudToggle").checked = !!prefs.hud;
  const eng = ENGINES[prefs.engine % ENGINES.length];
  document.getElementById("engineIcon").textContent = eng.key;
  document.getElementById("engineBtn").title = `${eng.name} — click or press Tab to switch`;
  document.getElementById("searchInput").placeholder = eng.placeholder;
}

// ----- Search Handling -----
function looksLikeUrl(s) {
  return /^(https?:\/\/|localhost[:/]|[\w-]+(\.[\w-]+)+([/?#]|$))/i.test(s) && !s.includes(" ");
}

document.getElementById("searchForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const q = document.getElementById("searchInput").value.trim();
  if (!q) return;
  if (looksLikeUrl(q)) {
    location.href = /^https?:\/\//i.test(q) ? q : "https://" + q;
  } else {
    const eng = ENGINES[prefs.engine % ENGINES.length];
    location.href = eng.url + encodeURIComponent(q);
  }
});

document.getElementById("engineBtn").addEventListener("click", () => {
  prefs.engine = (prefs.engine + 1) % ENGINES.length;
  savePrefs(prefs);
  applyPrefs();
  document.getElementById("searchInput").focus();
});

// Keyboard shortcuts: / focuses search, Tab cycles engine, 1-8 launches keycaps when input unfocused
document.addEventListener("keydown", (e) => {
  const input = document.getElementById("searchInput");
  const inField = document.activeElement && (document.activeElement.tagName === "INPUT" || document.activeElement.tagName === "TEXTAREA");
  if (e.key === "/" && !inField) {
    e.preventDefault();
    input.focus();
  } else if (e.key === "Tab" && document.activeElement === input) {
    e.preventDefault();
    prefs.engine = (prefs.engine + 1) % ENGINES.length;
    savePrefs(prefs);
    applyPrefs();
  } else if (!inField && e.key >= "1" && e.key <= "9") {
    const idx = Number(e.key) - 1;
    if (pins[idx]) location.href = safeHref(pins[idx].url);
  } else if (e.key === "Escape") {
    document.getElementById("customizePanel").classList.add("hidden");
  }
});

// ----- Customize Drawer -----
const panel = document.getElementById("customizePanel");
document.getElementById("customizeBtn").addEventListener("click", () => panel.classList.toggle("hidden"));
document.getElementById("closePanelBtn").addEventListener("click", () => panel.classList.add("hidden"));
document.getElementById("animToggle").addEventListener("change", (e) => {
  prefs.anim = e.target.checked; savePrefs(prefs); applyPrefs();
});
document.getElementById("hudToggle").addEventListener("change", (e) => {
  prefs.hud = e.target.checked; savePrefs(prefs); applyPrefs();
});
document.getElementById("addShortcutBtn").addEventListener("click", () => {
  document.getElementById("addForm").classList.toggle("hidden");
});
document.getElementById("resetPinsBtn").addEventListener("click", () => {
  pins = DEFAULT_PINS.slice();
  savePins(pins);
  renderPins();
});
document.getElementById("addForm").addEventListener("submit", (e) => {
  e.preventDefault();
  const label = document.getElementById("newLabel").value.trim().slice(0, 16);
  const url = document.getElementById("newUrl").value.trim();
  if (!label || !url) return;
  pins.push({ label, url: safeHref(url), acc: "#f0be67", edge: "#5c4b23", glow: "rgba(240,190,103,0.3)" });
  savePins(pins);
  renderPins();
  e.target.reset();
  e.target.classList.add("hidden");
});

applyPrefs();
renderPins();
updateClock();
setInterval(updateClock, 15000);

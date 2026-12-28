const assert = require("assert")
const fs = require("fs")
const path = require("path")
const Model = require("../InputOsdModel.js")

const sampleXkb = `
models:
- name: pc105
  vendor: Generic
  description: Generic 105-key PC
layouts:
- layout: 'us'
  variant: ''
  brief: 'en'
  description: English (US)
- layout: 'tr'
  variant: ''
  brief: 'tr'
  description: Turkish
- layout: 'ir'
  variant: ''
  brief: 'fa'
  description: Persian
options:
- option: 'grp:alts_toggle'
  description: Both Alts together
`

const tables = Model.parseXkbTables(sampleXkb)

// 1. XKB brief and script glyph mapping
assert.strictEqual(Model.shortLabel("English (US)", tables), "EN")
assert.strictEqual(Model.shortLabel("Turkish", tables), "TR")
assert.strictEqual(Model.shortLabel("Persian", tables), "FA")
assert.strictEqual(Model.shortLabel("constructor", tables), "CON")
assert.strictEqual(Model.scriptGlyphFor("EN", false), "Aa")
assert.strictEqual(Model.scriptGlyphFor("TR", false), "Ğ")
assert.strictEqual(Model.scriptGlyphFor("FA", false), "ف")
assert.strictEqual(Model.scriptGlyphFor("あ", true), "日")

// 2. Untyped keyboard filtering (fcitx5 virtual keyboard, ACPI buttons, WMI hotkeys)
assert.strictEqual(Model.isTypedKeyboard("at-translated-set-2-keyboard"), true)
assert.strictEqual(Model.isTypedKeyboard("hl-virtual-keyboard-fcitx5"), false)
assert.strictEqual(Model.isTypedKeyboard("power-button"), false)
assert.strictEqual(Model.isTypedKeyboard("dell-wmi-hotkeys"), false)
assert.strictEqual(Model.isTypedKeyboard("video-bus"), false)

// 3. Active layout event parsing
assert.strictEqual(Model.parseActiveLayoutEvent({ data: "hl-virtual-keyboard-fcitx5,English (US)" }), null)
assert.deepStrictEqual(
  Model.parseActiveLayoutEvent({ data: "at-translated-set-2-keyboard,Turkish" }),
  { keyboardName: "at-translated-set-2-keyboard", layoutFull: "Turkish" }
)
assert.deepStrictEqual(
  Model.parseActiveLayoutEvent({ parse: () => ["at-translated-set-2-keyboard", "English (US, intl.)"] }),
  { keyboardName: "at-translated-set-2-keyboard", layoutFull: "English (US, intl.)" }
)

// 4. Multi-layout resolution matches Super+I cycle order
const trState = Model.resolveDisplayState({
  layoutFull: "Turkish",
  layoutIndex: 0,
  layoutCsv: "us,tr,ir",
  variantCsv: ",,",
  xkbTables: tables,
  inputState: { methods: ["keyboard-us"], current: "keyboard-us" },
  fallbackName: "Keyboard"
})
assert.strictEqual(trState.valid, true)
assert.strictEqual(trState.code, "TR")
assert.strictEqual(trState.name, "Turkish")
assert.strictEqual(trState.scriptGlyph, "Ğ")
assert.strictEqual(trState.isInputMethod, false)
assert.deepStrictEqual(trState.items, [
  { code: "EN", active: false },
  { code: "TR", active: true },
  { code: "FA", active: false }
])

// 5. Fcitx5 composition engine resolution
const mozcState = Model.resolveDisplayState({
  layoutFull: "English (US)",
  layoutIndex: 0,
  layoutCsv: "us,tr,ir",
  variantCsv: ",,",
  xkbTables: tables,
  inputState: {
    methods: ["keyboard-us", "mozc", "pinyin"],
    current: "mozc",
    name: "Mozc",
    label: "あ",
    language: "ja"
  },
  fallbackName: "Keyboard"
})
assert.strictEqual(mozcState.valid, true)
assert.strictEqual(mozcState.code, "あ")
assert.strictEqual(mozcState.name, "Mozc")
assert.strictEqual(mozcState.scriptGlyph, "日")
assert.strictEqual(mozcState.isInputMethod, true)
assert.deepStrictEqual(mozcState.items, [
  { code: "EN", active: false },
  { code: "TR", active: false },
  { code: "FA", active: false },
  { code: "あ", active: true },
  { code: "拼", active: false }
])

// 6. Safety: markup-shaped input and control characters are bounded and rendered via PlainText only
const hostile = '<img src="https://example.invalid/tracker">\n\t<b>Evil</b>' + "x".repeat(200)
const safe = Model.resolveDisplayState({
  layoutFull: hostile,
  layoutIndex: 0,
  layoutCsv: "us",
  variantCsv: "",
  xkbTables: tables,
  inputState: {},
  fallbackName: "Keyboard"
})
assert.strictEqual(safe.valid, true)
assert.ok(safe.name.length <= 80, "display name must be length-bounded")
assert.ok(!/[\x00-\x1f\x7f]/.test(safe.name), "control characters must be stripped")

const pluginDir = path.resolve(__dirname, "..")
const qmlFiles = fs.readdirSync(pluginDir).filter(f => f.endsWith(".qml"))
for (const file of qmlFiles) {
  const src = fs.readFileSync(path.join(pluginDir, file), "utf8")
  if (file === "PlainText.qml") {
    assert.ok(src.includes("textFormat: Text.PlainText"), "PlainText.qml must enforce Text.PlainText")
  } else {
    assert.ok(!/\bText\s*\{/.test(src), `${file} must use PlainText instead of raw Text`)
  }
}

console.log("All com.codazzel.input-osd unit & safety tests passed.")

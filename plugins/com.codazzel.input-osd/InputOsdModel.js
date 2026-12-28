// Pure-JS state and formatting helpers for com.codazzel.input-osd.
// Kept Qt-free so it can be unit tested directly under node.

var UNTYPED_KEYBOARDS = /^(hl-virtual-keyboard|power-button|sleep-button|lid-switch|video-bus)|(-wmi-hotkeys|-wireless-radio-control)(-\d+)?$/
var MAX_TEXT_LENGTH = 80
var MAX_CODE_LENGTH = 4
var MAX_ITEMS = 8

var IM_LABELS = {
  mozc: "あ",
  anthy: "あ",
  kkc: "あ",
  skk: "あ",
  hangul: "한",
  pinyin: "拼",
  shuangpin: "拼",
  rime: "中",
  chewing: "注",
  cangjie5: "倉",
  cangjie3: "倉",
  wbx: "五",
  unikey: "VI",
  bamboo: "VI"
}

var SCRIPT_GLYPHS = {
  EN: "Aa",
  TR: "Ğ",
  FA: "ف",
  AR: "ع",
  UR: "ا",
  HE: "א",
  RU: "Я",
  UK: "Ї",
  BG: "Ж",
  SR: "Ћ",
  EL: "Ω",
  HY: "Ա",
  KA: "ქ",
  HI: "अ",
  BN: "অ",
  TH: "ก",
  JA: "あ",
  KO: "한",
  ZH: "中",
  DE: "Ü",
  FR: "Ç",
  ES: "Ñ",
  PT: "Ã",
  IT: "À",
  PL: "Ł",
  CS: "Č",
  SK: "Č",
  SV: "Å",
  DA: "Ø",
  NO: "Ø",
  FI: "Ä",
  IS: "Þ",
  VI: "Đ",
  "あ": "日",
  "한": "가",
  "拼": "中",
  "注": "中",
  "倉": "中",
  "五": "中",
  "中": "文"
}

function sanitizeText(value, maxLen) {
  var limit = typeof maxLen === "number" && maxLen > 0 ? maxLen : MAX_TEXT_LENGTH
  var cleaned = String(value === undefined || value === null ? "" : value)
    .replace(/[\x00-\x1f\x7f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
  return cleaned.length > limit ? cleaned.substring(0, limit) : cleaned
}

function isTypedKeyboard(name) {
  return !UNTYPED_KEYBOARDS.test(String(name || ""))
}

function layoutIndex(keyboard) {
  var idx = Number(keyboard && keyboard.active_layout_index)
  return isFinite(idx) && idx >= 0 ? Math.floor(idx) : 0
}

function selectKeyboard(typed, namedByEvent) {
  var keyboards = Array.isArray(typed) ? typed : []
  if (keyboards.length === 0) return null

  for (var i = 0; i < keyboards.length; i++) {
    if (keyboards[i] && keyboards[i].name === namedByEvent) return keyboards[i]
  }

  var best = keyboards[0]
  for (var j = 1; j < keyboards.length; j++) {
    if (layoutIndex(keyboards[j]) > layoutIndex(best)) best = keyboards[j]
  }
  return best
}

function parseActiveLayoutEvent(event) {
  var parts = null
  try {
    if (event && typeof event.parse === "function") parts = event.parse(2)
  } catch (e) {
  }

  if (!parts) {
    var raw = String(event && event.data ? event.data : "")
    var comma = raw.indexOf(",")
    parts = comma === -1 ? [raw, ""] : [raw.substring(0, comma), raw.substring(comma + 1)]
  }

  var keyboardName = sanitizeText(parts[0], 128)
  if (!keyboardName || !isTypedKeyboard(keyboardName)) return null

  return {
    keyboardName: keyboardName,
    layoutFull: sanitizeText(parts[1], MAX_TEXT_LENGTH)
  }
}

function unquoteYaml(raw) {
  var s = String(raw || "").trim()
  if (s.length >= 2 && ((s.charAt(0) === "'" && s.charAt(s.length - 1) === "'") ||
      (s.charAt(0) === '"' && s.charAt(s.length - 1) === '"'))) {
    return s.substring(1, s.length - 1)
  }
  return s
}

function parseXkbTables(text) {
  var byDescription = Object.create(null)
  var byLayoutVariant = Object.create(null)
  var inLayouts = false
  var current = null

  function commit(entry) {
    if (!entry) return
    if (entry.brief && entry.description) {
      byDescription[entry.description] = entry.brief
    }
    if (entry.layout) {
      var key = entry.layout + ":" + (entry.variant || "")
      if (!byLayoutVariant[key]) {
        byLayoutVariant[key] = {
          brief: entry.brief || "",
          description: entry.description || ""
        }
      }
    }
  }

  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    if (/^[a-z_]+:/.test(line)) {
      commit(current)
      current = null
      inLayouts = (line.indexOf("layouts:") === 0)
      continue
    }
    if (!inLayouts) continue

    var startMatch = line.match(/^- layout:\s*(.*)$/)
    if (startMatch) {
      commit(current)
      current = {
        layout: unquoteYaml(startMatch[1]),
        variant: "",
        brief: "",
        description: ""
      }
      continue
    }
    if (!current) continue

    var field = line.match(/^  (variant|brief|description):\s*(.*)$/)
    if (!field) continue
    current[field[1]] = unquoteYaml(field[2])
  }
  commit(current)

  return {
    byDescription: byDescription,
    byLayoutVariant: byLayoutVariant
  }
}

function formatCode(raw) {
  var cleaned = sanitizeText(raw, 24)
  if (!cleaned) return ""
  var head = cleaned.split("-")[0]
  return head.substring(0, 3).toUpperCase()
}

function shortLabel(description, xkbTables) {
  var cleanDesc = sanitizeText(description, MAX_TEXT_LENGTH)
  if (!cleanDesc) return ""

  var byDescription = xkbTables && xkbTables.byDescription ? xkbTables.byDescription : null
  var brief = byDescription && Object.prototype.hasOwnProperty.call(byDescription, cleanDesc)
    ? byDescription[cleanDesc]
    : ""
  if (typeof brief === "string" && brief) return formatCode(brief)

  var firstWord = cleanDesc.split(/\s+/)[0] || cleanDesc
  return firstWord.substring(0, 3).toUpperCase()
}

function scriptGlyphFor(code, isInputMethod) {
  var key = sanitizeText(code, MAX_CODE_LENGTH)
  if (key && Object.prototype.hasOwnProperty.call(SCRIPT_GLYPHS, key)) {
    return SCRIPT_GLYPHS[key]
  }
  var upper = key.toUpperCase()
  if (upper && Object.prototype.hasOwnProperty.call(SCRIPT_GLYPHS, upper)) {
    return SCRIPT_GLYPHS[upper]
  }
  return isInputMethod ? "文" : "Aa"
}

function imShortLabel(methodId, state) {
  var id = sanitizeText(methodId, 64)
  if (!id) return ""
  if (state && state.current === id && state.label) {
    var explicit = sanitizeText(state.label, MAX_CODE_LENGTH)
    if (explicit) return explicit
  }
  if (Object.prototype.hasOwnProperty.call(IM_LABELS, id)) return IM_LABELS[id]
  if (state && state.current === id && (state.language || state.name)) {
    return shortLabel(state.language || state.name, null)
  }
  return formatCode(id.replace(/^keyboard-/, ""))
}

function parseConfiguredLayouts(layoutCsv, variantCsv, xkbTables) {
  var rawLayouts = String(layoutCsv || "").split(",")
  var rawVariants = String(variantCsv || "").split(",")
  var byLV = xkbTables && xkbTables.byLayoutVariant ? xkbTables.byLayoutVariant : null
  var out = []

  for (var i = 0; i < rawLayouts.length && out.length < MAX_ITEMS; i++) {
    var layout = sanitizeText(rawLayouts[i], 32)
    if (!layout) continue
    var variant = sanitizeText(rawVariants[i] || "", 32)
    var info = null
    if (byLV) {
      var exactKey = layout + ":" + variant
      if (Object.prototype.hasOwnProperty.call(byLV, exactKey)) info = byLV[exactKey]
      else if (Object.prototype.hasOwnProperty.call(byLV, layout + ":")) info = byLV[layout + ":"]
    }
    var code = info && info.brief ? formatCode(info.brief) : formatCode(layout)
    var description = info && info.description ? sanitizeText(info.description, MAX_TEXT_LENGTH) : layout.toUpperCase()
    out.push({
      layout: layout,
      variant: variant,
      code: code,
      description: description
    })
  }
  return out
}

function resolveDisplayState(params) {
  var p = params || {}
  var xkbTables = p.xkbTables || null
  var inputState = p.inputState || ({})
  var fallbackName = sanitizeText(p.fallbackName || "Keyboard", 40)
  var layoutFull = sanitizeText(p.layoutFull || "", MAX_TEXT_LENGTH)
  var configured = parseConfiguredLayouts(p.layoutCsv, p.variantCsv, xkbTables)

  var currentIm = sanitizeText(inputState.current || "", 64)
  var methods = Array.isArray(inputState.methods) ? inputState.methods : []
  var isCompositionIm = currentIm !== "" && currentIm.indexOf("keyboard-") !== 0

  var activeLayoutIdx = -1
  if (configured.length > 0) {
    var givenIdx = Number(p.layoutIndex)
    var validGiven = isFinite(givenIdx) && givenIdx >= 0 && givenIdx < configured.length
      ? Math.floor(givenIdx)
      : -1
    if (validGiven >= 0 && (!layoutFull || configured[validGiven].description === layoutFull)) {
      activeLayoutIdx = validGiven
    } else if (layoutFull) {
      for (var i = 0; i < configured.length; i++) {
        if (configured[i].description === layoutFull) {
          activeLayoutIdx = i
          break
        }
      }
    }
    if (activeLayoutIdx === -1 && validGiven >= 0) {
      activeLayoutIdx = validGiven
    }
  }

  var code = ""
  var name = ""
  if (isCompositionIm) {
    code = imShortLabel(currentIm, inputState)
    name = sanitizeText(String(inputState.name || "").replace(/^Keyboard - /, ""), MAX_TEXT_LENGTH) || currentIm
  } else {
    code = shortLabel(layoutFull, xkbTables)
    if (!code && activeLayoutIdx >= 0) code = configured[activeLayoutIdx].code
    name = layoutFull || (activeLayoutIdx >= 0 ? configured[activeLayoutIdx].description : "")
  }

  if (!code && !name) {
    return {
      valid: false,
      key: "",
      code: "",
      name: "",
      scriptGlyph: "",
      isInputMethod: false,
      items: []
    }
  }

  if (!name) name = fallbackName
  if (!code) code = shortLabel(name, xkbTables)

  var items = []
  var primaryKeyboardFound = false
  for (var m = 0; m < methods.length && items.length < MAX_ITEMS; m++) {
    var methodId = sanitizeText(methods[m], 64)
    if (!methodId) continue
    if (methodId.indexOf("keyboard-") === 0) {
      if (!primaryKeyboardFound && configured.length > 0) {
        primaryKeyboardFound = true
        for (var k = 0; k < configured.length && items.length < MAX_ITEMS; k++) {
          items.push({
            code: configured[k].code,
            active: !isCompositionIm && k === activeLayoutIdx
          })
        }
      } else if (!primaryKeyboardFound) {
        primaryKeyboardFound = true
        items.push({
          code: imShortLabel(methodId, inputState) || code,
          active: !isCompositionIm
        })
      }
    } else {
      items.push({
        code: imShortLabel(methodId, inputState),
        active: isCompositionIm && currentIm === methodId
      })
    }
  }

  if (items.length === 0 && configured.length > 0) {
    for (var c = 0; c < configured.length && items.length < MAX_ITEMS; c++) {
      items.push({
        code: configured[c].code,
        active: !isCompositionIm && c === activeLayoutIdx
      })
    }
  }

  var key = isCompositionIm
    ? "im:" + currentIm + ":" + code
    : "kb:" + activeLayoutIdx + ":" + code + ":" + name

  return {
    valid: true,
    key: key,
    code: code,
    name: name,
    scriptGlyph: scriptGlyphFor(code, isCompositionIm),
    isInputMethod: isCompositionIm,
    items: items
  }
}

function parsePreviewItems(csv, activeCode) {
  var parts = String(csv || "").split(",")
  var active = sanitizeText(activeCode, MAX_CODE_LENGTH)
  var out = []
  for (var i = 0; i < parts.length && out.length < MAX_ITEMS; i++) {
    var item = sanitizeText(parts[i], MAX_CODE_LENGTH)
    if (!item) continue
    out.push({
      code: item,
      active: item === active
    })
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    sanitizeText: sanitizeText,
    isTypedKeyboard: isTypedKeyboard,
    selectKeyboard: selectKeyboard,
    parseActiveLayoutEvent: parseActiveLayoutEvent,
    parseXkbTables: parseXkbTables,
    shortLabel: shortLabel,
    scriptGlyphFor: scriptGlyphFor,
    imShortLabel: imShortLabel,
    parseConfiguredLayouts: parseConfiguredLayouts,
    resolveDisplayState: resolveDisplayState,
    parsePreviewItems: parsePreviewItems
  }
}

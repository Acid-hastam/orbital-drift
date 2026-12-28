import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "InputOsdModel.js" as Model

Item {
  id: root
  visible: false

  property var shell: null
  property var manifest: null

  // Tracked keyboard and input-method state.
  property string layoutFull: ""
  property string layoutCsv: ""
  property string variantCsv: ""
  property int layoutIndex: 0
  property string keyboardName: ""
  property string typedKeyboardName: ""
  property bool keyboardUnresolved: false
  property bool refreshPending: false
  property var xkbTables: ({ byDescription: ({}), byLayoutVariant: ({}) })

  // Baseline guard so startup, xkb table loads, and config reloads do not flash the OSD.
  property bool baselineEstablished: false
  property string lastKey: ""
  property string lastInputMethod: ""

  // Active OSD state.
  property bool surfaceOpen: false
  property bool cardVisible: false
  property int displayDuration: 1250
  property string displayCode: ""
  property string displayName: ""
  property string displayScriptGlyph: "Aa"
  property bool displayIsIm: false
  property var displayItems: []
  property real countdownProgress: 1.0

  readonly property var inputState: Commons.InputMethodState.state

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function currentResolvedState() {
    return Model.resolveDisplayState({
      layoutFull: root.layoutFull,
      layoutIndex: root.layoutIndex,
      layoutCsv: root.layoutCsv,
      variantCsv: root.variantCsv,
      xkbTables: root.xkbTables,
      inputState: root.inputState,
      fallbackName: strings.t("fallback.keyboard")
    })
  }

  function startCountdown(durationMs) {
    countdownAnim.stop()
    var animMs = Style.duration(durationMs)
    if (animMs > 0) {
      root.countdownProgress = 1.0
      countdownAnim.duration = animMs
      countdownAnim.start()
    } else {
      root.countdownProgress = 1.0
    }
  }

  function present(code, name, scriptGlyph, isIm, items, durationMs) {
    var cleanCode = Model.sanitizeText(code, 4)
    var cleanName = Model.sanitizeText(name, 80)
    if (!cleanCode && !cleanName) return

    closeSurfaceTimer.stop()
    root.displayCode = cleanCode
    root.displayName = cleanName
    root.displayScriptGlyph = Model.sanitizeText(scriptGlyph, 4) || Model.scriptGlyphFor(cleanCode, isIm === true)
    root.displayIsIm = isIm === true
    root.displayItems = (items && items.length > 0) ? items : []
    root.displayDuration = typeof durationMs === "number" && durationMs > 0 ? durationMs : 1250

    if (!root.surfaceOpen) {
      root.cardVisible = false
      root.surfaceOpen = true
    }
    if (panel.contentRevealed) {
      root.cardVisible = true
    }

    root.startCountdown(root.displayDuration)
    hideTimer.interval = root.displayDuration
    hideTimer.restart()
  }

  function dismiss() {
    hideTimer.stop()
    countdownAnim.stop()
    root.cardVisible = false
    var exitMs = Style.duration(120)
    if (exitMs > 0) {
      closeSurfaceTimer.interval = exitMs + 20
      closeSurfaceTimer.restart()
    } else {
      closeSurfaceTimer.stop()
      root.surfaceOpen = false
    }
  }

  function syncState(allowDisplay) {
    var resolved = currentResolvedState()
    if (!resolved.valid) return

    if (!root.baselineEstablished) {
      root.baselineEstablished = true
      root.lastKey = resolved.key
      root.lastInputMethod = Model.sanitizeText(root.inputState && root.inputState.current, 64)
      return
    }

    if (resolved.key === root.lastKey) {
      if (root.surfaceOpen) {
        root.displayCode = resolved.code
        root.displayName = resolved.name
        root.displayScriptGlyph = resolved.scriptGlyph
        root.displayIsIm = resolved.isInputMethod
        root.displayItems = resolved.items
      }
      return
    }

    root.lastKey = resolved.key
    if (allowDisplay) {
      root.present(resolved.code, resolved.name, resolved.scriptGlyph, resolved.isInputMethod, resolved.items, 1250)
    } else if (root.surfaceOpen) {
      root.displayCode = resolved.code
      root.displayName = resolved.name
      root.displayScriptGlyph = resolved.scriptGlyph
      root.displayIsIm = resolved.isInputMethod
      root.displayItems = resolved.items
    }
  }

  function refreshDevices() {
    if (queryProc.running) {
      root.refreshPending = true
      return
    }
    root.refreshPending = false
    queryProc.running = true
  }

  onInputStateChanged: {
    var nextIm = Model.sanitizeText(root.inputState && root.inputState.current, 64)
    if (!root.baselineEstablished) {
      root.lastInputMethod = nextIm
      return
    }
    if (nextIm !== root.lastInputMethod) {
      root.lastInputMethod = nextIm
      root.syncState(true)
    }
  }

  Component.onCompleted: {
    xkbProc.running = true
    refreshDevices()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event || !event.name) return
      var name = String(event.name)
      if (name === "activelayout") {
        var parsed = Model.parseActiveLayoutEvent(event)
        if (parsed) {
          root.typedKeyboardName = parsed.keyboardName
          if (parsed.layoutFull) {
            root.layoutFull = parsed.layoutFull
            root.syncState(true)
          }
          root.refreshDevices()
        }
      } else if (name === "configreloaded") {
        root.refreshDevices()
      }
    }
  }

  Connections {
    target: InputDevices
    function onChanged() { root.refreshDevices() }
  }

  Process {
    id: queryProc
    command: ["hyprctl", "-j", "devices"]
    onRunningChanged: {
      if (running) {
        stallTimer.restart()
        return
      }
      stallTimer.stop()
      if (root.refreshPending) root.refreshDevices()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var listed
        try {
          listed = JSON.parse(text || "{}").keyboards
        } catch (e) {
          root.keyboardUnresolved = true
          return
        }
        if (!Array.isArray(listed)) {
          root.keyboardUnresolved = true
          return
        }

        var typed = listed.filter(function(k) { return k && Model.isTypedKeyboard(k.name) })
        var kb = Model.selectKeyboard(typed, root.typedKeyboardName)
        if (!kb || !kb.active_keymap) {
          root.keyboardUnresolved = true
          return
        }

        var prevIndex = root.layoutIndex
        var prevFull = root.layoutFull
        var hadBaseline = root.baselineEstablished

        root.keyboardUnresolved = false
        root.keyboardName = Model.sanitizeText(kb.name, 128)
        root.layoutCsv = Model.sanitizeText(kb.layout, 256)
        root.variantCsv = Model.sanitizeText(kb.variant, 256)
        root.layoutIndex = Number(kb.active_layout_index) || 0
        root.layoutFull = Model.sanitizeText(kb.active_keymap, 80)

        var layoutChanged = hadBaseline && (root.layoutFull !== prevFull || root.layoutIndex !== prevIndex)
        root.syncState(layoutChanged)
      }
    }
  }

  Process {
    id: xkbProc
    command: ["xkbcli", "list", "--load-exotic"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.xkbTables = Model.parseXkbTables(text)
        root.syncState(false)
      }
    }
  }

  NumberAnimation {
    id: countdownAnim
    target: root
    property: "countdownProgress"
    from: 1.0
    to: 0.0
    easing.type: Easing.Linear
  }

  Timer {
    id: hideTimer
    interval: root.displayDuration
    onTriggered: root.dismiss()
  }

  Timer {
    id: closeSurfaceTimer
    interval: 140
    onTriggered: {
      if (!root.cardVisible) root.surfaceOpen = false
    }
  }

  Timer {
    id: retryTimer
    interval: 600
    onTriggered: root.refreshDevices()
  }

  Timer {
    id: stallTimer
    interval: 5000
    onTriggered: {
      queryProc.running = false
      retryTimer.restart()
    }
  }

  Timer {
    interval: 10000
    running: !root.keyboardName || root.keyboardUnresolved
    repeat: true
    onTriggered: root.refreshDevices()
  }

  ShellIpc {
    target: "com.codazzel.input-osd"
    function show(): string {
      var resolved = root.currentResolvedState()
      if (!resolved.valid) return "empty"
      root.present(resolved.code, resolved.name, resolved.scriptGlyph, resolved.isInputMethod, resolved.items, 1250)
      return "ok"
    }
    function preview(code: string, name: string, itemsCsv: string): string {
      var cleanCode = Model.sanitizeText(code || "EN", 4)
      var cleanName = Model.sanitizeText(name || strings.t("fallback.keyboard"), 80)
      var items = Model.parsePreviewItems(itemsCsv || "", cleanCode)
      root.present(cleanCode, cleanName, Model.scriptGlyphFor(cleanCode, false), false, items, 2000)
      return "ok"
    }
    function hide(): string {
      root.dismiss()
      return "ok"
    }
    function state(): string {
      var resolved = root.currentResolvedState()
      return JSON.stringify({
        open: root.surfaceOpen,
        visible: root.cardVisible,
        code: resolved.code,
        name: resolved.name,
        scriptGlyph: resolved.scriptGlyph,
        isInputMethod: resolved.isInputMethod,
        items: resolved.items
      })
    }
  }

  OverlayWindow {
    id: panel
    shown: root.surfaceOpen
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "codazzel-input-osd"
    // Visual-only overlay: keep input region empty so clicks pass straight through.
    mask: Region {}

    onContentRevealedChanged: {
      if (contentRevealed && root.surfaceOpen) {
        root.cardVisible = true
      }
    }

    InputOsdCard {
      id: card
      anchors.centerIn: parent

      code: root.displayCode
      label: root.displayName
      scriptGlyph: root.displayScriptGlyph
      kicker: root.displayIsIm ? strings.t("kicker.inputMethod") : strings.t("kicker.keyboard")
      isInputMethod: root.displayIsIm
      items: root.displayItems
      countdownProgress: root.countdownProgress

      opacity: root.cardVisible ? 1 : 0
      scale: root.cardVisible ? 1 : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: root.cardVisible ? Style.duration(180) : Style.duration(120)
          easing.type: Easing.OutCubic
        }
      }

      Behavior on scale {
        NumberAnimation {
          duration: root.cardVisible ? Style.duration(180) : Style.duration(120)
          easing.type: root.cardVisible ? Easing.Bezier : Easing.OutCubic
          easing.bezierCurve: Style.easeOut
        }
      }
    }
  }
}

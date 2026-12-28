import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// ATK Dragonfly A9 bar widget and compact tabbed control panel.
// Communicates with the mouse via bin/atk-a9-ctl over /dev/hidraw*.
Panel {
  id: root
  moduleName: "local.atk-a9"
  ipcTarget: "local.atk-a9"

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string cliPath: pluginDir + "/bin/atk-a9-ctl"
  readonly property var cli: ["python3", cliPath]

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dimForeground: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var status: null
  property string error: ""
  property bool busy: false
  property string pendingArmed: ""
  property string activeTab: "settings"
  property int optimisticDpi: -1
  property var queuedArgs: null

  readonly property bool connected: !!(status && status.connected)
  readonly property bool online: !!(status && status.connected && status.online !== false)
  readonly property bool permissionDenied: !!(status && status.permission_denied)
  readonly property bool wireless: connected && status.link === "wireless"
  readonly property var dev: (status && status.device) ? status.device : ({})
  readonly property var bat: (status && status.battery) ? status.battery : ({})
  readonly property var cfg: (status && status.config) ? status.config : null
  readonly property var dpiCfg: (cfg && cfg.dpi) ? cfg.dpi : null

  readonly property bool showBattery: online && bat.percent !== null && bat.percent !== undefined && isFinite(Number(bat.percent))
  readonly property bool isCharging: online && !!bat.charging
  readonly property real batteryFraction: showBattery ? Math.max(0, Math.min(1, Number(bat.percent) / 100)) : 0

  readonly property var stages: (dpiCfg && dpiCfg.stages) ? dpiCfg.stages : []
  readonly property var stageColors: (dpiCfg && dpiCfg.colors) ? dpiCfg.colors : []
  readonly property int activeStage: dpiCfg ? Number(dpiCfg.current) + 1 : 0
  readonly property int activeDpi: (activeStage >= 1 && activeStage <= stages.length) ? Number(stages[activeStage - 1]) : 0
  readonly property int effectiveDpi: optimisticDpi > 0 ? optimisticDpi : activeDpi
  readonly property int dpiMin: dpiCfg ? Number(dpiCfg.min) : 100
  readonly property int dpiMax: dpiCfg ? Number(dpiCfg.max) : 18000
  readonly property int dpiStep: dpiCfg ? Number(dpiCfg.step) : 50
  readonly property int maxStages: dpiCfg ? Number(dpiCfg.max_stages) : 8
  readonly property var supportedRates: (cfg && cfg.supported_rates) ? cfg.supported_rates : [125, 250, 500, 1000]
  readonly property var buttonsList: (cfg && cfg.buttons) ? cfg.buttons : []

  readonly property string barTooltip: {
    var name = Model.sanitizeText(dev.model_name || strings.t("title"))
    if (!connected) return name + " — " + strings.t("status.notConnected")
    if (!online) return name + " — " + strings.t("status.asleep")
    var parts = [name]
    if (status.link === "wired") parts.push(strings.t("status.wired"))
    if (activeDpi > 0) parts.push(Commons.I18n.formatNumber(activeDpi) + " DPI")
    if (cfg && cfg.rate) parts.push(Commons.I18n.formatNumber(Number(cfg.rate)) + " Hz")
    if (showBattery) {
      var bStr = Commons.I18n.formatNumber(Math.round(batteryFraction * 100)) + "%"
      if (bat.charging) bStr += " (" + strings.t("status.charging") + ")"
      parts.push(bStr)
    }
    return Model.sanitizeText(parts.join(" · "))
  }

  function statusSummary() {
    if (!status) return strings.t("status.noData")
    if (!connected) return strings.t("status.notConnected")
    var parts = [status.link === "wired" ? strings.t("status.wired") : strings.t("status.wireless")]
    if (!online) {
      parts.push(strings.t("status.asleep"))
    } else {
      if (showBattery) {
        var b = Commons.I18n.formatNumber(Math.round(batteryFraction * 100)) + "%"
        if (bat.charging) b += " " + strings.t("status.charging")
        parts.push(b)
      }
      if (bat.voltage_mv) {
        parts.push(Commons.I18n.formatNumber(Number(bat.voltage_mv) / 1000, 2) + " V")
      }
      if (dev.firmware) {
        parts.push("v" + String(dev.firmware))
      }
    }
    return parts.join(" · ")
  }

  function refresh() {
    if (!statusProc.running && !actionProc.running) statusProc.running = true
  }

  function updateStatus(raw) {
    var next = Model.parseStatus(raw)
    if (!next) return
    status = next
    optimisticDpi = -1
    error = (next.error && next.connected && next.online) ? Model.sanitizeText(next.error) : ""
  }

  function run(args) {
    if (actionProc.running) {
      queuedArgs = args
      return
    }
    error = ""
    busy = true
    actionProc.command = root.cli.concat(args)
    actionProc.running = true
  }

  function selectStage(n) { optimisticDpi = -1; run(["dpi", "stage", String(n)]) }
  function cycleStage() { optimisticDpi = -1; run(["dpi", "cycle"]) }
  function setStageDpi(n, dpi) {
    var snapped = Model.clampDpi(dpi, dpiMin, dpiMax, dpiStep)
    optimisticDpi = snapped
    run(["dpi", "set", String(n), String(snapped)])
  }
  function addStage() {
    if (stages.length >= maxStages) return
    run(["dpi", "add"])
  }
  function removeStage() {
    if (stages.length <= 1) return
    run(["dpi", "remove"])
  }
  function setStageColor(n, hex) { run(["dpi", "color", String(n), String(hex)]) }
  function setRate(hz) { run(["rate", String(hz)]) }
  function setLod(val) { run(["lod", String(val)]) }
  function setDebounce(ms) { run(["debounce", String(ms)]) }
  function setSleep(sec) { run(["sleep", String(sec)]) }
  function setFlag(name, on) { run(["set", name, on ? "on" : "off"]) }
  function setSensorMode(mode) { run(["sensor-mode", String(mode)]) }
  function setLedMode(mode) { run(["led", String(mode)]) }
  function setKey(button, action) { run(["key", String(button), String(action)]) }
  function resetButtons() {
    if (pendingArmed !== "reset") { pendingArmed = "reset"; disarm.restart(); return }
    pendingArmed = ""
    run(["reset-buttons"])
  }
  function grantAccess() {
    if (grantProc.running) return
    error = ""
    busy = true
    grantProc.running = true
  }

  Timer { id: disarm; interval: 4000; onTriggered: root.pendingArmed = "" }

  onOpenedChanged: if (opened) { error = ""; pendingArmed = ""; optimisticDpi = -1; refresh() }

  // Refresh immediately when USB/HID input devices connect or disconnect.
  Connections {
    target: Commons.InputDevices
    function onChanged() { root.refresh() }
  }

  // Keep bar tooltip & battery synced; pause background polls while dragging or busy.
  Timer { interval: 60000; running: !root.busy; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
  Timer { interval: 15000; running: root.opened && !root.busy; repeat: true; onTriggered: root.refresh() }

  Process {
    id: statusProc
    command: root.cli.concat(["status", "--json"])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateStatus(text) }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && !root.status) root.error = strings.t("hint.noCli")
    }
  }

  Process {
    id: actionProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var t = String(text || "").trim()
        if (t !== "") root.error = Model.sanitizeText(t.replace(/^atk-a9-ctl:\s*/, ""))
      }
    }
    onExited: function() {
      if (root.queuedArgs) {
        var nextArgs = root.queuedArgs
        root.queuedArgs = null
        actionProc.command = root.cli.concat(nextArgs)
        actionProc.running = true
        return
      }
      root.busy = false
      root.refresh()
    }
  }

  Process {
    id: grantProc
    command: ["pkexec", "sh", "-c",
      "install -m 0644 \"$1\" /etc/udev/rules.d/70-atk-a9.rules && udevadm control --reload-rules && udevadm trigger --subsystem-match=hidraw",
      "sh", root.pluginDir + "/udev/70-atk-a9.rules"]
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var t = String(text || "").trim()
        if (t !== "") root.error = Model.sanitizeText(t)
      }
    }
    onExited: function(code) {
      root.busy = false
      if (code === 0) root.error = strings.t("hint.granted")
      root.refresh()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    hasVisualContent: true
    keepSpace: true
    slotSize: Style.space(28)
    opacity: root.online ? 1.0 : 0.5
    labelText: (!vertical && root.isCharging && root.showBattery) ? Commons.I18n.formatNumber(Math.round(root.batteryFraction * 100)) + "%" : ""
    tooltipText: root.barTooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.online && root.stages.length > 1) root.cycleStage()
        else root.refresh()
        return
      }
      root.toggle()
    }
  }

  // A · Mini Ship Mouse pixel bar icon (refined mouse silhouette + slow calm float & thruster pulse).
  Item {
    id: miniShipMouse
    z: 10
    width: 14
    height: 18
    anchors.verticalCenter: button.verticalCenter
    x: button.labelText === "" ? Math.round((button.width - width) / 2) : Style.space(6)
    opacity: root.online ? 1.0 : 0.55

    Item {
      id: miniMouseBody
      x: 1
      y: 2
      width: 12
      height: 15

      // Slow, calm orbital hover bob (4.8s full cycle).
      SequentialAnimation on y {
        running: root.online && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 3; to: 1; duration: 2400; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1; to: 3; duration: 2400; easing.type: Easing.InOutSine }
      }

      // Rounded top left & right mouse buttons with dark click divider.
      Rectangle { x: 2; y: 0; width: 3; height: 1; color: "#f4f7ff" }
      Rectangle { x: 1; y: 1; width: 4; height: 4; color: "#f4f7ff" }
      Rectangle { x: 7; y: 0; width: 3; height: 1; color: "#dfe6fa" }
      Rectangle { x: 7; y: 1; width: 4; height: 4; color: "#dfe6fa" }

      // Crisp dark center seam + horizontal button split.
      Rectangle { x: 5; y: 0; width: 2; height: 5; color: "#060812" }
      Rectangle { x: 1; y: 5; width: 10; height: 1; color: "#060812" }

      // Distinct glowing scroll wheel centered between buttons.
      Rectangle {
        x: 5; y: 1; width: 2; height: 3; color: root.isCharging ? "#6fd6a7" : (root.online ? "#5ce1e6" : "#6f7ba8")
        SequentialAnimation on opacity {
          running: root.online && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 1.0; to: 0.6; duration: 1600; easing.type: Easing.InOutSine }
          NumberAnimation { from: 0.6; to: 1.0; duration: 1600; easing.type: Easing.InOutSine }
        }
      }

      // Rounded lower palm body with side grip rails.
      Rectangle { x: 1; y: 6; width: 10; height: 3; color: "#dfe6fa" }
      Rectangle { x: 1; y: 6; width: 1; height: 3; color: "#6cb4f5" }
      Rectangle { x: 10; y: 6; width: 1; height: 3; color: "#6cb4f5" }
      Rectangle { x: 5; y: 7; width: 2; height: 1; color: root.isCharging ? "#6fd6a7" : (root.online ? "#5ce1e6" : "#485182") }
      Rectangle { x: 2; y: 9; width: 8; height: 1; color: "#91a0c9" }

      // Dark thruster rim so rear curve stays unmistakably mouse-shaped.
      Rectangle { x: 3; y: 10; width: 6; height: 1; color: root.online ? "#28305c" : "#1a1f3d" }

      // Calm breathing ship thruster flames (short, separated plumes).
      Rectangle {
        visible: root.online
        x: 3; y: 11; width: 1; height: 1; color: "#5ce1e6"
        SequentialAnimation on height {
          running: root.online && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 1; to: 2; duration: 850; easing.type: Easing.InOutSine }
          NumberAnimation { from: 2; to: 1; duration: 850; easing.type: Easing.InOutSine }
        }
      }
      Rectangle {
        visible: root.online
        x: 5; y: 11; width: 2; height: 2; color: "#f0be67"
        SequentialAnimation on height {
          running: root.online && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 1; to: 3; duration: 1050; easing.type: Easing.InOutSine }
          NumberAnimation { from: 3; to: 1; duration: 1050; easing.type: Easing.InOutSine }
        }
      }
      Rectangle {
        visible: root.online
        x: 8; y: 11; width: 1; height: 1; color: "#5ce1e6"
        SequentialAnimation on height {
          running: root.online && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 1; to: 2; duration: 850; easing.type: Easing.InOutSine }
          NumberAnimation { from: 2; to: 1; duration: 850; easing.type: Easing.InOutSine }
        }
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(566))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      property int liveSliderDpi: dpiSlider.dragging
        ? Model.clampDpi(dpiSlider.liveValue, root.dpiMin, root.dpiMax, root.dpiStep)
        : 0
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(8)

        // ---------- Starfighter Blueprint Header Strip ----------
        Column {
          width: parent.width
          spacing: Style.space(4)

          Item {
            width: parent.width
            height: Style.space(20)
            Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "◈ ATK A9 BLUEPRINT"; color: "#5ce1e6"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; font.letterSpacing: 1 }
            Rectangle {
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              width: hangarBatBadge.implicitWidth + Style.space(10); height: Style.space(18); radius: 0
              color: "#060812"; border.width: 1
              border.color: root.online ? (root.batteryFraction <= 0.2 ? "#e06c75" : "#6fd6a7") : "#485182"
              Text {
                id: hangarBatBadge; textFormat: Text.PlainText; anchors.centerIn: parent
                text: root.showBattery
                  ? (Commons.I18n.formatNumber(Math.round(root.batteryFraction * 100)) + "%" + (root.bat.voltage_mv ? " · " + Commons.I18n.formatNumber(Number(root.bat.voltage_mv) / 1000, 2) + "V" : ""))
                  : (root.online ? "ONLINE" : "STANDBY")
                color: root.online ? (root.batteryFraction <= 0.2 ? "#e06c75" : "#6fd6a7") : "#6f7ba8"
                font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
              }
            }
          }
          Rectangle { width: parent.width; height: 2; color: "#5ce1e6" }
        }

        // ---------- 2-Column Split Blueprint Deck ----------
        Row {
          width: parent.width
          spacing: Style.space(10)

          // LEFT COLUMN: Scanning Blueprint Grid + Hovering Mouse-Ship + Battery + Tabs + Sync.
          Column {
            width: Style.space(160)
            spacing: Style.space(6)

            Rectangle {
              id: hangarHero
              width: parent.width
              height: Style.space(188)
              radius: 0
              color: "#060812"
              border.width: 1
              border.color: "#28305c"
              clip: true

              readonly property int activeRate: (root.cfg && root.cfg.rate) ? Number(root.cfg.rate) : 1000
              readonly property int thrusterMs: activeRate >= 1000 ? 420 : (activeRate >= 500 ? 540 : 680)

              // Fine blueprint pixel grid lines.
              Repeater { model: 11; Rectangle { required property int index; y: (index + 1) * 16; width: hangarHero.width; height: 1; color: "#141936" } }
              Repeater { model: 8; Rectangle { required property int index; x: (index + 1) * 20; height: hangarHero.height; width: 1; color: "#141936" } }

              // Subtle cyan blueprint scanline.
              Rectangle {
                width: parent.width; height: 1; color: "#5ce1e6"; opacity: 0.35
                NumberAnimation on y { running: root.opened && !Style.reduceMotion; loops: Animation.Infinite; from: 0; to: hangarHero.height; duration: 2400 }
              }

              // Detailed hovering pixel Mouse-Rocket matching the bar Mini Ship Mouse + layered rocket fire.
              Item {
                id: shipSprite
                width: 42; height: 84
                anchors.horizontalCenter: parent.horizontalCenter
                y: 20

                SequentialAnimation on y {
                  running: root.opened && root.online && !Style.reduceMotion
                  loops: Animation.Infinite
                  NumberAnimation { from: 22; to: 15; duration: 2000; easing.type: Easing.InOutSine }
                  NumberAnimation { from: 15; to: 22; duration: 2000; easing.type: Easing.InOutSine }
                }

                // Side gaming mouse thumb buttons (left flank cue).
                Rectangle { x: 3; y: 18; width: 3; height: 5; color: root.online ? "#5ce1e6" : "#485182" }
                Rectangle { x: 3; y: 25; width: 3; height: 5; color: root.online ? "#485182" : "#28305c" }

                // Rounded top left & right mouse buttons.
                Rectangle { x: 10; y: 0; width: 9; height: 3; color: "#f4f7ff" }
                Rectangle { x: 7; y: 3; width: 12; height: 3; color: "#f4f7ff" }
                Rectangle { x: 6; y: 6; width: 13; height: 15; color: "#f4f7ff" }
                Rectangle { x: 6; y: 6; width: 2; height: 15; color: "#ffffff" }

                Rectangle { x: 23; y: 0; width: 9; height: 3; color: "#dfe6fa" }
                Rectangle { x: 23; y: 3; width: 12; height: 3; color: "#dfe6fa" }
                Rectangle { x: 23; y: 6; width: 13; height: 15; color: "#dfe6fa" }
                Rectangle { x: 34; y: 6; width: 2; height: 15; color: "#b5c5ec" }

                // Crisp dark button split seams.
                Rectangle { x: 19; y: 0; width: 4; height: 22; color: "#060812" }
                Rectangle { x: 6; y: 21; width: 30; height: 3; color: "#060812" }

                // Recessed glowing scroll wheel with subtle pixel tread.
                Rectangle { x: 18; y: 5; width: 6; height: 13; color: "#0a0c1a" }
                Rectangle {
                  x: 19; y: 6; width: 4; height: 11
                  color: root.isCharging ? "#6fd6a7" : (root.online ? "#5ce1e6" : "#6f7ba8")
                  SequentialAnimation on opacity {
                    running: root.opened && root.online && !Style.reduceMotion
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.65; duration: 1400; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.65; to: 1.0; duration: 1400; easing.type: Easing.InOutSine }
                  }
                }
                Rectangle { x: 19; y: 8; width: 4; height: 1; color: "#060812"; opacity: 0.55 }
                Rectangle { x: 19; y: 12; width: 4; height: 1; color: "#060812"; opacity: 0.55 }

                // Sculpted palm shell, side grips, highlight curve & center LED.
                Rectangle { x: 6; y: 24; width: 30; height: 15; color: "#dfe6fa" }
                Rectangle { x: 6; y: 24; width: 3; height: 15; color: "#6cb4f5" }
                Rectangle { x: 33; y: 24; width: 3; height: 15; color: "#6cb4f5" }
                Rectangle { x: 11; y: 25; width: 20; height: 2; color: "#f4f7ff" }
                Rectangle {
                  x: 18; y: 31; width: 6; height: 3
                  color: root.isCharging ? "#6fd6a7" : (root.online ? "#5ce1e6" : "#485182")
                  SequentialAnimation on opacity {
                    running: root.opened && root.online && !Style.reduceMotion
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.45; duration: 1500; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.45; to: 1.0; duration: 1500; easing.type: Easing.InOutSine }
                  }
                }

                // Rounded mouse rear & dark armored rocket nozzles.
                Rectangle { x: 9; y: 39; width: 24; height: 4; color: "#91a0c9" }
                Rectangle { x: 12; y: 43; width: 18; height: 3; color: "#6f7ba8" }
                Rectangle { x: 10; y: 44; width: 4; height: 5; color: "#28305c" }
                Rectangle { x: 28; y: 44; width: 4; height: 5; color: "#28305c" }
                Rectangle { x: 14; y: 46; width: 14; height: 4; color: "#28305c"; border.width: 1; border.color: "#485182" }

                // Side cyan stabilizer rocket jets.
                Rectangle {
                  visible: root.online
                  x: 10; y: 49; width: 4; height: 9; color: "#5ce1e6"
                  SequentialAnimation on height {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 6; to: 13; duration: hangarHero.thrusterMs; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 13; to: 6; duration: hangarHero.thrusterMs; easing.type: Easing.InOutSine }
                  }
                }
                Rectangle { visible: root.online; x: 11; y: 49; width: 2; height: 4; color: "#f4f7ff" }

                Rectangle {
                  visible: root.online
                  x: 28; y: 49; width: 4; height: 9; color: "#5ce1e6"
                  SequentialAnimation on height {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 12; to: 6; duration: hangarHero.thrusterMs; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 6; to: 12; duration: hangarHero.thrusterMs; easing.type: Easing.InOutSine }
                  }
                }
                Rectangle { visible: root.online; x: 29; y: 49; width: 2; height: 4; color: "#f4f7ff" }

                // Layered fiery main rocket exhaust plume (orange -> gold -> white-yellow core).
                Rectangle {
                  visible: root.online
                  x: 15; y: 50; width: 12; height: 20; color: "#ff8c42"
                  SequentialAnimation on height {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 14; to: 23; duration: hangarHero.thrusterMs + 80; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 23; to: 14; duration: hangarHero.thrusterMs + 80; easing.type: Easing.InOutSine }
                  }
                }
                Rectangle {
                  visible: root.online
                  x: 17; y: 50; width: 8; height: 14; color: "#f0be67"
                  SequentialAnimation on height {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 10; to: 17; duration: hangarHero.thrusterMs + 40; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 17; to: 10; duration: hangarHero.thrusterMs + 40; easing.type: Easing.InOutSine }
                  }
                }
                Rectangle {
                  visible: root.online
                  x: 19; y: 50; width: 4; height: 8; color: "#fff0b3"
                  SequentialAnimation on height {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 6; to: 11; duration: hangarHero.thrusterMs; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 11; to: 6; duration: hangarHero.thrusterMs; easing.type: Easing.InOutSine }
                  }
                }

                // Subtle pixel flame tip & drifting embers.
                Rectangle {
                  id: ember1
                  visible: root.online
                  x: 19; y: 69; width: 4; height: 4; color: "#e06c75"
                  ParallelAnimation {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { target: ember1; property: "y"; from: 64; to: 82; duration: 900 }
                    NumberAnimation { target: ember1; property: "opacity"; from: 0.95; to: 0; duration: 900 }
                  }
                }
                Rectangle {
                  id: ember2
                  visible: root.online
                  x: 13; y: 64; width: 3; height: 3; color: "#f0be67"
                  ParallelAnimation {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    PauseAnimation { duration: 300 }
                    NumberAnimation { target: ember2; property: "y"; from: 62; to: 80; duration: 1050 }
                    SequentialAnimation {
                      NumberAnimation { target: ember2; property: "opacity"; from: 0; to: 0.85; duration: 160 }
                      NumberAnimation { target: ember2; property: "opacity"; from: 0.85; to: 0; duration: 890 }
                    }
                  }
                }
                Rectangle {
                  id: ember3
                  visible: root.online
                  x: 26; y: 64; width: 3; height: 3; color: "#5ce1e6"
                  ParallelAnimation {
                    running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite
                    PauseAnimation { duration: 550 }
                    NumberAnimation { target: ember3; property: "y"; from: 60; to: 79; duration: 1150 }
                    SequentialAnimation {
                      NumberAnimation { target: ember3; property: "opacity"; from: 0; to: 0.85; duration: 160 }
                      NumberAnimation { target: ember3; property: "opacity"; from: 0.85; to: 0; duration: 990 }
                    }
                  }
                }
              }

              // DPI & Hz callout pinned at bottom of blueprint viewport.
              Column {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(10)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: root.online && root.effectiveDpi > 0
                    ? Commons.I18n.formatNumber(panel.loadedContent && panel.loadedContent.liveSliderDpi > 0 ? panel.loadedContent.liveSliderDpi : root.effectiveDpi)
                    : "—"
                  color: "#f4f7ff"; font.family: root.fontFamily; font.pixelSize: 28; font.bold: true
                }
                Row {
                  anchors.horizontalCenter: parent.horizontalCenter
                  spacing: 5
                  Rectangle {
                    width: 6; height: 6; anchors.verticalCenter: parent.verticalCenter
                    color: root.online ? "#5ce1e6" : "#485182"
                    SequentialAnimation on opacity { running: root.opened && root.online && !Style.reduceMotion; loops: Animation.Infinite; NumberAnimation { from: 1; to: 0.2; duration: 500 } NumberAnimation { from: 0.2; to: 1; duration: 500 } }
                  }
                  Text { textFormat: Text.PlainText; text: "DPI · " + hangarHero.activeRate + "Hz"; color: "#f0be67"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: root.dev.firmware ? ("v" + String(root.dev.firmware) + " · " + (root.wireless ? "2.4G" : "USB")) : ""
                  color: "#6f7ba8"; font.family: root.fontFamily; font.pixelSize: 9
                }
              }
            }

            // Segmented pixel battery bar.
            Rectangle {
              id: segBatTrack
              visible: root.showBattery
              width: parent.width; height: Style.space(10); radius: 0
              color: "#060812"; border.width: 1; border.color: "#28305c"
              readonly property int segs: 10
              readonly property int lit: Math.round(root.batteryFraction * segs)
              Row {
                anchors.fill: parent; anchors.margins: 2; spacing: 2
                Repeater {
                  model: segBatTrack.segs
                  Rectangle {
                    required property int index
                    width: (segBatTrack.width - 4 - (segBatTrack.segs - 1) * 2) / segBatTrack.segs
                    height: segBatTrack.height - 4; radius: 0
                    color: index < segBatTrack.lit ? (root.batteryFraction <= 0.2 ? "#e06c75" : (index >= 8 ? "#f0be67" : "#6fd6a7")) : "#1a1f3d"
                  }
                }
              }
            }

            // Compact 2x2 hardware spec telemetry strip (clean keycap cells).
            Grid {
              visible: !!root.cfg
              width: parent.width
              columns: 2
              spacing: 4

              Rectangle {
                width: (parent.width - 4) / 2; height: Style.space(30); radius: 0
                color: "#060812"; border.width: 1; border.color: "#28305c"
                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 2; color: "#141936" }
                Column {
                  anchors.centerIn: parent; anchors.verticalCenterOffset: -1; spacing: 0
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: "LINK"; color: "#6f7ba8"; font.family: root.fontFamily; font.pixelSize: 8; font.bold: true }
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: root.wireless ? "2.4G" : "USB"; color: "#5ce1e6"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
              }
              Rectangle {
                width: (parent.width - 4) / 2; height: Style.space(30); radius: 0
                color: "#060812"; border.width: 1; border.color: "#28305c"
                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 2; color: "#141936" }
                Column {
                  anchors.centerIn: parent; anchors.verticalCenterOffset: -1; spacing: 0
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: "MODE"; color: "#6f7ba8"; font.family: root.fontFamily; font.pixelSize: 8; font.bold: true }
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: (root.cfg && Number(root.cfg.sensor_mode) >= 1) ? "COMP" : "LOW"; color: "#f0be67"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
              }
              Rectangle {
                width: (parent.width - 4) / 2; height: Style.space(30); radius: 0
                color: "#060812"; border.width: 1; border.color: "#28305c"
                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 2; color: "#141936" }
                Column {
                  anchors.centerIn: parent; anchors.verticalCenterOffset: -1; spacing: 0
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: "LOD"; color: "#6f7ba8"; font.family: root.fontFamily; font.pixelSize: 8; font.bold: true }
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: (root.cfg && root.cfg.lod_mm !== undefined) ? (Number(root.cfg.lod_mm).toFixed(1) + "mm") : "—"; color: "#dfe6fa"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
              }
              Rectangle {
                width: (parent.width - 4) / 2; height: Style.space(30); radius: 0
                color: "#060812"; border.width: 1; border.color: "#28305c"
                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 2; color: "#141936" }
                Column {
                  anchors.centerIn: parent; anchors.verticalCenterOffset: -1; spacing: 0
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: "DEBOUNCE"; color: "#6f7ba8"; font.family: root.fontFamily; font.pixelSize: 8; font.bold: true }
                  Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: (root.cfg && root.cfg.debounce_ms !== undefined) ? (String(root.cfg.debounce_ms) + "ms") : "—"; color: "#6fd6a7"; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
              }
            }

            // Hard-Shadow Keycap tab switches.
            Row {
              visible: !!root.cfg
              width: parent.width
              spacing: 4
              KeycapBtn {
                width: (parent.width - 4) / 2
                height: Style.space(26)
                text: "SET"
                tone: "cyan"
                active: root.activeTab === "settings"
                onClicked: root.activeTab = "settings"
              }
              KeycapBtn {
                width: (parent.width - 4) / 2
                height: Style.space(26)
                text: "BTN"
                tone: "cyan"
                active: root.activeTab === "buttons"
                onClicked: root.activeTab = "buttons"
              }
            }

            KeycapBtn {
              width: parent.width
              height: Style.space(26)
              iconText: "󰑓"
              text: strings.t("footer.refresh").toUpperCase()
              enabled: !root.busy
              onClicked: root.refresh()
            }

            KeycapBtn {
              visible: !!root.cfg && root.activeTab === "buttons"
              width: parent.width
              height: Style.space(26)
              text: root.pendingArmed === "reset" ? strings.t("footer.confirmReset") : strings.t("footer.resetButtons")
              tone: "gold"
              active: root.pendingArmed === "reset"
              enabled: !root.busy
              onClicked: root.resetButtons()
            }
          }

          // RIGHT COLUMN: Compact Controls (Settings / Buttons).
          Column {
            id: rightCol
            width: parent.width - Style.space(160) - Style.space(10)
            spacing: Style.space(5)

            Text {
              visible: !root.connected || !root.online
              width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
              text: root.connected && !root.online ? strings.t("hint.asleep") : ((root.status && root.status.error) ? Model.sanitizeText(root.status.error) : strings.t("hint.notConnected"))
              color: root.dimForeground; font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall
            }

            KeycapBtn {
              visible: root.permissionDenied; width: parent.width; height: Style.space(28); iconText: "󰌾"
              text: strings.t("hint.grantAccess"); tone: "cyan"; enabled: !root.busy
              onClicked: root.grantAccess()
            }

        // ============================================================
        // TAB 1: SETTINGS (DPI, Polling, Sensor, Power & Lighting)
        // ============================================================
        Column {
          width: parent.width
          spacing: Style.space(7)
          visible: !!root.cfg && root.activeTab === "settings"

          // ---------- DPI stages ----------
          Item {
            width: parent.width
            height: Style.space(20)
            Text {
              id: dpiHeader
              textFormat: Text.PlainText
              text: "◈ " + strings.t("section.dpi").toUpperCase()
              color: "#5ce1e6"
              font.family: root.fontFamily; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8
              anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            }
            Row {
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
              KeycapBtn { width: Style.space(22); height: Style.space(18); text: "−"; enabled: root.stages.length > 1 && !root.busy; onClicked: root.removeStage() }
              KeycapBtn { width: Style.space(22); height: Style.space(18); text: "+"; enabled: root.stages.length < root.maxStages && !root.busy; onClicked: root.addStage() }
            }
          }

          Grid {
            id: stageGrid
            width: parent.width
            columns: root.stages.length <= 4 ? Math.max(1, root.stages.length) : 4
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
              model: root.stages.length
              KeycapBtn {
                required property int index
                readonly property int stageDpi: (index < root.stages.length) ? Number(root.stages[index]) : 0
                width: stageGrid.cellWidth
                height: Style.space(26)
                text: Commons.I18n.formatNumber(stageDpi)
                tone: "gold"
                active: root.activeStage === index + 1
                pipColor: (index < root.stageColors.length && root.stageColors[index]) ? root.stageColors[index] : "transparent"
                onClicked: root.selectStage(index + 1)
              }
            }
          }

          // Stepped pixel DPI slider + -50 / +50 keycap nudge
          Item {
            width: parent.width
            height: Style.space(22)
            visible: root.activeStage > 0

            PixelDpiBar {
              id: dpiSlider
              anchors.left: parent.left
              anchors.right: nudgeRow.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              minimum: root.dpiMin
              maximum: root.dpiMax
              step: root.dpiStep
              value: root.effectiveDpi
              onReleased: function(v) { root.setStageDpi(root.activeStage, v) }
            }

            Row {
              id: nudgeRow
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: 4

              KeycapBtn {
                width: Style.space(20); height: Style.space(20); text: "−"
                enabled: root.effectiveDpi > root.dpiMin
                onClicked: root.setStageDpi(root.activeStage, root.effectiveDpi - root.dpiStep)
              }
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(
                  dpiSlider.dragging
                    ? Model.clampDpi(dpiSlider.liveValue, root.dpiMin, root.dpiMax, root.dpiStep)
                    : root.effectiveDpi
                )
                color: Commons.Color.accent
                font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
                width: Style.space(42)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
              }
              KeycapBtn {
                width: Style.space(20); height: Style.space(20); text: "+"
                enabled: root.effectiveDpi < root.dpiMax
                onClicked: root.setStageDpi(root.activeStage, root.effectiveDpi + root.dpiStep)
              }
            }
          }

          // Stage color swatches (sharp pixel keycap squares)
          SettingRow {
            visible: root.stageColors.length > 0 && root.activeStage > 0
            label: strings.t("dpi.color")
            Row {
              spacing: Style.space(5)
              Repeater {
                model: Model.STAGE_COLORS.length
                Rectangle {
                  required property int index
                  readonly property string hex: Model.STAGE_COLORS[index]
                  readonly property string currentColor: (root.activeStage > 0 && root.activeStage <= root.stageColors.length)
                    ? String(root.stageColors[root.activeStage - 1]).toLowerCase() : ""
                  readonly property bool selected: currentColor === hex.toLowerCase()
                  width: Style.space(16); height: Style.space(16); radius: 0
                  color: "#060812"
                  border.width: selected ? 2 : 1
                  border.color: selected ? "#ffd580" : "#28305c"
                  Rectangle {
                    anchors.fill: parent; anchors.margins: 2; radius: 0; color: hex
                  }
                  MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: root.setStageColor(root.activeStage, hex)
                  }
                }
              }
            }
          }

          // ---------- Polling rate ----------
          Text {
            textFormat: Text.PlainText
            text: "◈ " + strings.t("section.polling").toUpperCase()
            color: "#5ce1e6"
            font.family: root.fontFamily; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8
          }

          Row {
            id: rateRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * Math.max(0, root.supportedRates.length - 1)) / Math.max(1, root.supportedRates.length)
            Repeater {
              model: root.supportedRates.length
              KeycapBtn {
                required property int index
                readonly property int hz: (index < root.supportedRates.length) ? Number(root.supportedRates[index]) : 1000
                width: rateRow.cellWidth
                height: Style.space(26)
                text: Commons.I18n.formatNumber(hz) + " Hz"
                tone: "gold"
                active: !!root.cfg && Number(root.cfg.rate) === hz
                onClicked: root.setRate(hz)
              }
            }
          }

          // ---------- Sensor & Performance ----------
          Text {
            textFormat: Text.PlainText
            text: "◈ " + strings.t("section.sensor").toUpperCase()
            color: "#5ce1e6"
            font.family: root.fontFamily; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8
          }

          SettingRow {
            visible: root.cfg && root.cfg.sensor_mode !== null && root.cfg.sensor_mode !== undefined
            label: strings.t("sensor.mode")
            Row {
              spacing: Style.space(6)
              KeycapBtn {
                width: Style.space(86); height: Style.space(24)
                text: strings.t("sensor.basic"); tone: "gold"
                active: !!(root.cfg && Number(root.cfg.sensor_mode) === 0)
                onClicked: root.setSensorMode(0)
              }
              KeycapBtn {
                width: Style.space(98); height: Style.space(24)
                text: strings.t("sensor.competitive"); tone: "gold"
                active: !!(root.cfg && Number(root.cfg.sensor_mode) >= 1)
                onClicked: root.setSensorMode(1)
              }
            }
          }

          SettingRow {
            label: strings.t("sensor.lod")
            Row {
              spacing: Style.space(6)
              Repeater {
                model: 3
                KeycapBtn {
                  required property int index
                  readonly property string lodVal: ["0.7", "1.0", "2.0"][index]
                  width: Style.space(58); height: Style.space(24)
                  text: lodVal + " mm"; tone: "cyan"
                  active: !!root.cfg && Number(root.cfg.lod_mm).toFixed(1) === lodVal
                  onClicked: root.setLod(lodVal)
                }
              }
            }
          }

          Row {
            id: flagRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * 2) / 3

            KeycapBtn {
              width: flagRow.cellWidth; height: Style.space(24)
              text: strings.t("sensor.motionSync"); tone: "mint"
              active: !!(root.cfg && root.cfg.motion_sync)
              onClicked: root.setFlag("motion-sync", !(root.cfg && root.cfg.motion_sync))
            }
            KeycapBtn {
              width: flagRow.cellWidth; height: Style.space(24)
              text: strings.t("sensor.ripple"); tone: "mint"
              active: !!(root.cfg && root.cfg.ripple)
              onClicked: root.setFlag("ripple", !(root.cfg && root.cfg.ripple))
            }
            KeycapBtn {
              width: flagRow.cellWidth; height: Style.space(24)
              text: strings.t("sensor.angleSnap"); tone: "mint"
              active: !!(root.cfg && root.cfg.angle_snap)
              onClicked: root.setFlag("angle-snap", !(root.cfg && root.cfg.angle_snap))
            }
          }

          // ---------- Power & Lighting ----------
          SettingRow {
            label: strings.t("power.sleep")
            Dropdown {
              width: Style.spacing.dropdownWidth
              showLabel: false
              fontFamily: root.fontFamily
              options: Model.sleepOptions(strings.t("unit.sec"), strings.t("unit.min"))
              value: root.cfg ? String(root.cfg.sleep_seconds) : ""
              onChanged: function(v) {
                if (root.cfg && v !== String(root.cfg.sleep_seconds)) root.setSleep(v)
              }
            }
          }

          SettingRow {
            label: strings.t("power.debounce")
            Dropdown {
              width: Style.spacing.dropdownWidth
              showLabel: false
              fontFamily: root.fontFamily
              options: Model.debounceOptions()
              value: root.cfg ? String(root.cfg.debounce_ms) : ""
              onChanged: function(v) {
                if (root.cfg && v !== String(root.cfg.debounce_ms)) root.setDebounce(v)
              }
            }
          }

          SettingRow {
            label: strings.t("power.led")
            Row {
              spacing: Style.space(6)
              Repeater {
                model: 3
                KeycapBtn {
                  required property int index
                  readonly property string modeKey: ["off", "steady", "breathing"][index]
                  readonly property int modeNum: [0, 1, 2][index]
                  width: Style.space(index === 2 ? 78 : (index === 1 ? 62 : 46))
                  height: Style.space(24)
                  text: strings.t("led." + modeKey); tone: "gold"
                  active: !!(root.cfg && root.cfg.led && Number(root.cfg.led.mode) === modeNum)
                  onClicked: root.setLedMode(modeKey)
                }
              }
            }
          }
        }

        // ============================================================
        // TAB 2: BUTTONS
        // ============================================================
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: !!root.cfg && root.activeTab === "buttons"

          Text {
            textFormat: Text.PlainText
            text: "◈ " + strings.t("section.buttons").toUpperCase()
            color: "#5ce1e6"
            font.family: root.fontFamily; font.pixelSize: 9; font.bold: true; font.letterSpacing: 0.8
          }

          Repeater {
            model: root.buttonsList.length
            SettingRow {
              required property int index
              readonly property var btn: (index < root.buttonsList.length) ? root.buttonsList[index] : ({ id: index + 1, action_id: "", action_label: "" })
              label: strings.t("btn." + btn.id)
              Dropdown {
                width: Style.spacing.dropdownWidth
                showLabel: false
                fontFamily: root.fontFamily
                options: {
                  var base = [
                    { value: "left", label: strings.t("act.left") },
                    { value: "right", label: strings.t("act.right") },
                    { value: "middle", label: strings.t("act.middle") },
                    { value: "back", label: strings.t("act.back") },
                    { value: "forward", label: strings.t("act.forward") },
                    { value: "dpi_cycle", label: strings.t("act.dpi_cycle") },
                    { value: "dpi_up", label: strings.t("act.dpi_up") },
                    { value: "dpi_down", label: strings.t("act.dpi_down") },
                    { value: "disabled", label: strings.t("act.disabled") }
                  ]
                  var cur = String(btn.action_id || "")
                  if (cur !== "" && !base.some(function(o) { return o.value === cur })) {
                    base.push({ value: cur, label: Model.sanitizeText(btn.action_label || cur) })
                  }
                  return base
                }
                value: String(btn.action_id || "")
                onChanged: function(v) {
                  if (v !== String(btn.action_id || "")) root.setKey(btn.id, v)
                }
              }
            }
          }
        }

        }
        } // end Row

        Text {
          visible: root.error !== ""
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.error
          color: Commons.Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  // D · Hard-Shadow Keycap mechanical pixel button.
  component KeycapBtn: Item {
    id: kc
    property string text: ""
    property string iconText: ""
    property string tone: "gold" // "gold" | "cyan" | "mint"
    property bool active: false
    property bool enabled: true
    property string pipColor: "transparent"
    signal clicked()

    implicitHeight: Style.space(26)
    opacity: enabled ? 1.0 : 0.4

    readonly property color actBg: tone === "cyan" ? "#5ce1e6" : (tone === "mint" ? "#0d2120" : "#f0be67")
    readonly property color actBorder: tone === "cyan" ? "#a5f3fc" : (tone === "mint" ? "#6fd6a7" : "#ffd580")
    readonly property color actLip: tone === "cyan" ? "#1e8899" : (tone === "mint" ? "#2e7d60" : "#b8862d")
    readonly property color actText: tone === "mint" ? "#6fd6a7" : "#060812"
    readonly property bool hot: kcMouse.containsMouse && kc.enabled
    readonly property bool down: kcMouse.pressed && kc.enabled

    Rectangle {
      id: kcFace
      anchors.fill: parent
      anchors.topMargin: kc.down ? 1 : 0
      anchors.bottomMargin: kc.down ? -1 : 0
      radius: 0
      color: kc.active ? kc.actBg : (kc.hot ? "#1a1f3d" : "#0f1226")
      border.width: 1
      border.color: kc.active ? kc.actBorder : (kc.hot ? "#5ce1e6" : "#485182")

      Rectangle {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: kc.down ? 1 : 3
        color: kc.active ? kc.actLip : (kc.hot ? "#3d5a80" : "#28305c")
      }

      Row {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: kc.down ? 0 : -1
        spacing: 4
        Text {
          visible: kc.iconText !== ""
          textFormat: Text.PlainText
          text: kc.iconText
          color: kc.active ? kc.actText : (kc.hot ? "#f4f7ff" : "#91a0c9")
          font.family: root.fontFamily; font.pixelSize: Style.font.caption
        }
        Text {
          textFormat: Text.PlainText
          text: kc.text
          color: kc.active ? kc.actText : (kc.hot ? "#f4f7ff" : "#91a0c9")
          font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: kc.active
        }
      }

      Rectangle {
        visible: kc.pipColor !== "transparent" && kc.pipColor !== ""
        width: 5; height: 5; radius: 0
        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 3
        color: kc.pipColor
        border.width: kc.active ? 1 : 0
        border.color: "#060812"
      }
    }

    MouseArea {
      id: kcMouse
      anchors.fill: parent
      enabled: kc.enabled
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: kc.clicked()
    }
  }

  // Interactive stepped pixel DPI bar replacing generic round-dot slider.
  component PixelDpiBar: Item {
    id: dbar
    property int minimum: 100
    property int maximum: 18000
    property int step: 50
    property int value: 1600
    property int liveValue: value
    property bool dragging: false
    property int segments: 12

    onValueChanged: if (!dragging) liveValue = value
    signal released(int v)

    implicitHeight: Style.space(16)
    readonly property real frac: Math.max(0, Math.min(1, (liveValue - minimum) / Math.max(1, maximum - minimum)))
    readonly property int lit: Math.max(1, Math.min(segments, Math.round(frac * segments)))
    readonly property bool hot: dbarMouse.containsMouse || dragging

    Rectangle {
      id: dbarTrack
      anchors.fill: parent
      radius: 0
      color: "#060812"
      border.width: 1
      border.color: dbar.hot ? "#5ce1e6" : "#28305c"

      Row {
        anchors.fill: parent; anchors.margins: 3; spacing: 2
        Repeater {
          model: dbar.segments
          Rectangle {
            required property int index
            width: (dbarTrack.width - 6 - (dbar.segments - 1) * 2) / dbar.segments
            height: dbarTrack.height - 6; radius: 0
            color: index < dbar.lit ? (index >= dbar.segments - 2 ? "#f0be67" : "#5ce1e6") : "#1a1f3d"
          }
        }
      }
    }

    MouseArea {
      id: dbarMouse
      anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor

      function valAt(px) {
        var f = Math.max(0, Math.min(1, px / Math.max(1, dbar.width)))
        var raw = dbar.minimum + f * (dbar.maximum - dbar.minimum)
        return Model.clampDpi(raw, dbar.minimum, dbar.maximum, dbar.step)
      }

      onPressed: function(mouse) { dbar.dragging = true; dbar.liveValue = valAt(mouse.x) }
      onPositionChanged: function(mouse) { if (dbar.dragging) dbar.liveValue = valAt(mouse.x) }
      onReleased: { if (!dbar.dragging) return; dbar.dragging = false; dbar.released(dbar.liveValue) }
      onCanceled: { dbar.dragging = false; dbar.liveValue = dbar.value }
      onWheel: function(wheel) {
        if (wheel.angleDelta.y === 0) return
        var v = Model.clampDpi(dbar.liveValue + (wheel.angleDelta.y > 0 ? dbar.step : -dbar.step), dbar.minimum, dbar.maximum, dbar.step)
        dbar.liveValue = v; dbar.released(v)
      }
    }
  }

  component SettingRow: Item {
    id: settingRow
    property string label: ""
    default property alias control: controlSlot.children
    width: parent ? parent.width : 0
    implicitHeight: Math.max(settingLabel.implicitHeight, controlSlot.childrenRect.height)

    Text {
      id: settingLabel
      textFormat: Text.PlainText
      text: settingRow.label
      color: "#91a0c9"
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      anchors.left: parent.left
      anchors.right: controlSlot.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      elide: Text.ElideRight
    }
    Item {
      id: controlSlot
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: childrenRect.width
      height: childrenRect.height
    }
  }
}

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "acid.pixel-monitor"
  implicitWidth: root.vertical ? root.barSize : button.implicitWidth
  implicitHeight: root.vertical ? Style.space(26) : (root.bar ? root.bar.barSize : Style.bar.sizeHorizontal)

  property bool popupOpen: false
  // "ram" | "cpu" | "tmp"
  property string mode: "ram"
  property int cpuPercent: 0
  property int ramPercent: 0
  property int swapPercent: 0
  property int diskPercent: 0
  property int tempC: 0
  property string memDetail: ""
  property var prevTotal: 0
  property var prevIdle: 0

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() { popupOpen = false }
  function open() { popupOpen = true }
  function toggle() { popupOpen = !popupOpen }

  function cycleMode() {
    if (mode === "ram") mode = "cpu"
    else if (mode === "cpu") mode = "tmp"
    else mode = "ram"
  }

  readonly property int activePercent: {
    if (mode === "cpu") return cpuPercent
    if (mode === "tmp") return Math.max(0, Math.min(100, Math.round((tempC - 25) * 100 / 70)))
    return ramPercent
  }

  readonly property string activeLabel: mode === "cpu" ? strings.t("cpu") : (mode === "tmp" ? strings.t("tmp") : strings.t("ram"))
  readonly property string activeValueText: mode === "tmp" ? (tempC > 0 ? (tempC + "\u00B0") : "--") : (activePercent + "%")
  readonly property color activeColor: activePercent >= 80 ? "#e06c75" : (activePercent >= 55 ? "#f0be67" : "#5ce1e6")

  function parseStats(raw) {
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (line.indexOf("CPU ") === 0) {
        var p = line.split(/\s+/)
        if (p.length >= 6) {
          var u = parseInt(p[1], 10) || 0
          var n = parseInt(p[2], 10) || 0
          var s = parseInt(p[3], 10) || 0
          var id = parseInt(p[4], 10) || 0
          var io = parseInt(p[5], 10) || 0
          var total = u + n + s + id + io
          var idleAll = id + io
          if (root.prevTotal > 0 && total > root.prevTotal) {
            var dt = total - root.prevTotal
            var di = idleAll - root.prevIdle
            root.cpuPercent = Math.max(0, Math.min(100, Math.round((dt - di) * 100 / dt)))
          }
          root.prevTotal = total
          root.prevIdle = idleAll
        }
      } else if (line.indexOf("MEM ") === 0) {
        var mp = line.split(/\s+/)
        if (mp.length >= 4) {
          var tot = parseInt(mp[1], 10) || 0
          var avail = parseInt(mp[2], 10) || 0
          var swpT = parseInt(mp[3], 10) || 0
          var swpF = parseInt(mp[4], 10) || 0
          if (tot > 0) {
            var used = tot - avail
            root.ramPercent = Math.max(0, Math.min(100, Math.round(used * 100 / tot)))
            root.memDetail = (used / 1048576).toFixed(1) + "/" + (tot / 1048576).toFixed(1) + "G"
          }
          root.swapPercent = swpT > 0 ? Math.max(0, Math.min(100, Math.round((swpT - swpF) * 100 / swpT))) : 0
        }
      } else if (line.indexOf("DSK ") === 0) {
        var dp = parseInt(line.slice(4), 10)
        if (!isNaN(dp)) root.diskPercent = Math.max(0, Math.min(100, dp))
      } else if (line.indexOf("TMP ") === 0) {
        var tc = parseInt(line.slice(4), 10)
        if (!isNaN(tc)) root.tempC = Math.max(0, Math.min(125, tc))
      }
    }
  }

  ShellIpc {
    target: "acid.pixel-monitor"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function cycle(): void { root.cycleMode() }
  }

  Process {
    id: pollProc
    command: [
      "sh", "-c",
      "head -n1 /proc/stat | sed 's/^cpu/CPU/'; " +
      "awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}/SwapTotal/{st=$2}/SwapFree/{sf=$2}END{printf \"MEM %d %d %d %d\\n\",t,a,st,sf}' /proc/meminfo; " +
      "df -P / 2>/dev/null | awk 'NR==2{gsub(\"%\",\"\",$5); printf \"DSK %d\\n\",$5}'; " +
      "for z in /sys/class/hwmon/hwmon*/temp*_input /sys/class/thermal/thermal_zone*/temp; do " +
      "  [ -r \"$z\" ] && v=$(cat \"$z\" 2>/dev/null) && [ \"$v\" -gt 15000 ] 2>/dev/null && printf 'TMP %d\\n' $((v/1000)) && break; " +
      "done"
    ]
    stdout: StdioCollector {
      onStreamFinished: root.parseStats(text)
    }
  }

  Timer {
    interval: root.popupOpen ? 1500 : 3000
    repeat: true
    triggeredOnStart: true
    running: true
    onTriggered: {
      if (!pollProc.running) pollProc.running = true
    }
  }

  component DeckMeter: RowLayout {
    id: dm
    property string labelText: ""
    property int pct: 0
    property string valueText: ""
    property color hiColor: "#5ce1e6"
    Layout.fillWidth: true
    spacing: Style.space(8)

    Text {
      textFormat: Text.PlainText
      text: dm.labelText
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      color: "#6cb4f5"
      Layout.preferredWidth: Style.space(32)
    }

    Row {
      spacing: 2
      Repeater {
        model: 10
        Rectangle {
          required property int index
          readonly property bool lit: dm.pct >= ((index + 1) * 10 - 3)
          readonly property color cellCol: index >= 8 ? "#e06c75" : (index >= 5 ? "#f0be67" : dm.hiColor)
          width: Style.space(10)
          height: Style.space(13)
          radius: 0
          color: lit ? cellCol : "#1a1f3d"
          border.width: 1
          border.color: lit ? cellCol : "#28305c"

          Rectangle {
            visible: parent.lit
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 2
            color: "#f4f7ff"
            opacity: 0.45
          }
        }
      }
    }

    Text {
      textFormat: Text.PlainText
      text: dm.valueText
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      color: "#f4f7ff"
      horizontalAlignment: Text.AlignRight
      Layout.fillWidth: true
    }
  }

  WidgetButton {
    id: button
    anchors.centerIn: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    horizontalMargin: 0
    verticalPadding: 0
    fixedWidth: root.vertical ? Style.space(24) : (barRow.implicitWidth + Style.space(18))
    fixedHeight: Style.space(24)
    tooltipText: strings.t("tooltip")

    // 2px hard pixel drop shadow
    Rectangle {
      x: 2
      y: 2
      width: parent.width
      height: parent.height
      radius: 0
      color: "#060812"
    }

    // Unified 24px Fuel Cells cartridge
    Rectangle {
      anchors.fill: parent
      radius: 0
      color: root.popupOpen ? "#1a1f3d" : "#0f1226"
      border.width: 1
      border.color: (root.popupOpen || button.tooltipHovered)
        ? Commons.Color.accent
        : (root.activePercent >= 80 ? "#e06c75" : "#28305c")

      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 2
        color: root.activePercent >= 80 ? "#e06c75" : "#e08456"
      }

      Row {
        id: barRow
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 1
        spacing: Style.space(6)

        Text {
          visible: !root.vertical
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          renderType: Text.QtRendering
          text: root.activeLabel
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: false
          color: "#f4f7ff"
        }

        // 5 vertical stepped pixel fuel cells
        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2
          Repeater {
            model: root.vertical ? 3 : 5
            Rectangle {
              required property int index
              readonly property int step: root.vertical ? 33 : 20
              readonly property bool lit: root.activePercent >= ((index + 1) * step - 8)
              readonly property color cellCol: index >= 4 ? "#e06c75" : (index >= 2 ? "#f0be67" : "#5ce1e6")
              width: root.vertical ? 4 : 5
              height: Style.space(12)
              radius: 0
              color: lit ? cellCol : "#1a1f3d"

              Rectangle {
                visible: parent.lit
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 2
                color: "#f4f7ff"
                opacity: 0.55
              }
            }
          }
        }

        // Live percentage right beside the fuel cells
        Text {
          visible: !root.vertical
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          renderType: Text.QtRendering
          text: root.activeValueText
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: false
          color: "#5ce1e6"
        }
      }
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.cycleMode()
      else if (mouseButton === Qt.MiddleButton) { if (root.bar) root.bar.run("xdg-terminal-exec -e btop") }
      else root.popupOpen = !root.popupOpen
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(276))
    contentHeight: popup.fittedContentHeight(col.implicitHeight)

    ColumnLayout {
      id: col
      width: parent.width
      spacing: Style.space(9)

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)
        Rectangle { width: 5; height: 14; color: "#e08456" }
        Text {
          textFormat: Text.PlainText
          text: strings.t("title")
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
          color: Commons.Color.accent
          Layout.fillWidth: true
        }
        Rectangle {
          color: "#060812"
          border.width: 1
          border.color: "#5ce1e6"
          implicitWidth: tg.implicitWidth + 8
          implicitHeight: 18
          Text {
            id: tg
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("tag")
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: "#5ce1e6"
          }
        }
      }

      Rectangle { Layout.fillWidth: true; height: 1; color: "#28305c" }

      DeckMeter { labelText: strings.t("ram"); pct: root.ramPercent; valueText: root.ramPercent + "%"; hiColor: "#5ce1e6" }
      Text {
        visible: root.memDetail !== ""
        textFormat: Text.PlainText
        text: "MEMORY: " + root.memDetail
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: "#6f7ba8"
      }
      DeckMeter { labelText: strings.t("cpu"); pct: root.cpuPercent; valueText: root.cpuPercent + "%"; hiColor: "#6fd6a7" }
      DeckMeter {
        visible: root.tempC > 0
        labelText: strings.t("tmp")
        pct: Math.max(0, Math.min(100, Math.round((root.tempC - 25) * 100 / 70)))
        valueText: root.tempC + "\u00B0C"
        hiColor: "#6cb4f5"
      }
      DeckMeter { labelText: strings.t("swap"); pct: root.swapPercent; valueText: root.swapPercent + "%"; hiColor: "#b38cd9" }
      DeckMeter { labelText: strings.t("disk"); pct: root.diskPercent; valueText: root.diskPercent + "%"; hiColor: "#6cb4f5" }

      Rectangle { Layout.fillWidth: true; height: 1; color: "#28305c" }

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)

        Rectangle {
          Layout.fillWidth: true
          implicitHeight: Style.space(26)
          color: mArea.containsMouse ? Commons.Color.accent : "#060812"
          border.width: 1
          border.color: mArea.containsMouse ? Commons.Color.accent : "#485182"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("cycleMode") + ": " + root.activeLabel
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            color: mArea.containsMouse ? "#060812" : "#dfe6fa"
          }
          MouseArea {
            id: mArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.cycleMode()
          }
        }

        Rectangle {
          Layout.fillWidth: true
          implicitHeight: Style.space(26)
          color: bArea.containsMouse ? Commons.Color.accent : "#060812"
          border.width: 1
          border.color: bArea.containsMouse ? Commons.Color.accent : "#e08456"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("openBtop")
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            color: bArea.containsMouse ? "#060812" : "#e08456"
          }
          MouseArea {
            id: bArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.close()
              if (root.bar) root.bar.run("xdg-terminal-exec -e btop")
            }
          }
        }
      }
    }
  }
}

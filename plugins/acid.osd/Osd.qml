import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OsdModel.js" as OsdModel

Item {
  id: root

  property bool opened: false
  property string icon: ""
  property string message: ""
  property string iconKey: ""
  property int value: 0
  property int maxValue: 100
  property bool hasProgress: true
  property int duration: 1200

  readonly property bool mediaOsd: iconKey.indexOf("media") === 0 || iconKey.indexOf("player") === 0

  // The card is built out of measured columns instead of fixed widths, so it
  // keeps exactly `pad` between border and content on every side whatever
  // glyph or message it carries. Messages grow with their text up to
  // `maxMessageWidth` and elide beyond it.
  readonly property int pad: Style.space(16)
  readonly property int gap: Style.space(16)
  // A glyph next to a message reads airier than it measures: the icon outline
  // and the letterforms both fall away from their ink extremes, so the space
  // between them opens up well past the nominal gap. Text takes two thirds of
  // it; the progress bar's hard edge keeps the full gap.
  readonly property int messageGap: Math.round(root.gap * 2 / 3)
  readonly property int barWidth: Style.space(142)
  readonly property int maxMessageWidth: root.mediaOsd ? Style.space(325) : Style.space(190)

  // Nerd Font glyphs draw well outside their monospace cell, so the icon
  // column is measured by ink rather than by advance width. Progress OSDs pin
  // it to the widest glyph the model can return, so the bar doesn't shift when
  // volume crosses an icon threshold.
  readonly property int iconInkWidth: Math.ceil(iconMetrics.tightBoundingRect.width)
  readonly property int iconWidth: root.hasProgress
    ? Math.max(root.iconInkWidth, Math.ceil(widestIconMetrics.tightBoundingRect.width))
    : root.iconInkWidth
  // Same idea for the readout: it is as wide as the longest percentage so the
  // digits don't jitter between 9% and 100%.
  readonly property int valueWidth: Math.ceil(Math.max(valueMetrics.advanceWidth, messageMetrics.advanceWidth))
  readonly property int messageWidth: Math.min(Math.ceil(messageMetrics.advanceWidth), root.maxMessageWidth)
  readonly property int contentWidth: root.hasProgress
    ? root.iconWidth + root.gap + root.barWidth + root.gap + root.valueWidth
    : (root.message === "" ? root.iconWidth : root.iconWidth + root.messageGap + root.messageWidth)

  function iconFor(name, percent) {
    return OsdModel.iconFor(name, percent)
  }

  function show(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, audioSink) {
    var port = audioSink ? PulseAudio.ports[audioSink] : PulseAudio.defaultPort
    var next = OsdModel.stateForShow(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, Commons.I18n.formatNumber, port)
    // Update before opening so a fresh OSD starts at its new value; only
    // subsequent updates while it remains open animate the progress bar.
    iconKey = next.iconKey
    maxValue = next.maxValue
    hasProgress = next.hasProgress
    value = next.value
    message = next.message
    icon = next.icon
    duration = next.duration
    opened = true
    if (duration > 0) hideTimer.restart()
    else hideTimer.stop()
  }

  function open(payloadJson) {
    try {
      var p = JSON.parse(payloadJson || "{}")
      show(p.icon || "", p.message || "", p.value === undefined ? "" : String(p.value), p.max === undefined ? "100" : String(p.max), p.progressText || "", p.duration === undefined ? "1200" : String(p.duration), p.audioSink)
      return true
    } catch (e) {
      return false
    }
  }

  function close() { opened = false }

  Timer {
    id: hideTimer
    interval: root.duration
    onTriggered: root.opened = false
  }

  TextMetrics {
    id: messageMetrics
    font.family: Style.font.family
    font.bold: true
    font.pixelSize: Style.font.title
    text: root.message
  }

  TextMetrics {
    id: valueMetrics
    font: messageMetrics.font
    text: Commons.I18n.formatNumber(100) + "%"
  }

  TextMetrics {
    id: iconMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.displayLarge
    text: root.icon
  }

  TextMetrics {
    id: widestIconMetrics
    font: iconMetrics.font
    text: OsdModel.widestIcon
  }

  ShellIpc {
    target: "osd"
    function show(payloadJson: string): string {
      return root.open(payloadJson) ? "ok" : "invalid payload: " + payloadJson
    }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  readonly property bool isVolume: iconKey.indexOf("volume") >= 0
  readonly property bool isBrightness: iconKey.indexOf("brightness") >= 0 || iconKey.indexOf("display") >= 0
  readonly property bool isMuted: iconKey.indexOf("muted") >= 0 || iconKey.indexOf("mute") >= 0 || (hasProgress && value === 0 && !isBrightness)
  readonly property bool isMic: iconKey.indexOf("mic") >= 0 || iconKey.indexOf("input") >= 0
  readonly property color accentColor: isMuted ? "#e06c75" : (isBrightness ? "#f0be67" : (isMic ? "#b38cd9" : "#5ce1e6"))
  readonly property string badgeText: isMuted ? "MUTE" : (isBrightness ? "BRI" : (isMic ? "MIC" : (isVolume || hasProgress ? "VOL" : "OSD")))
  readonly property string headerText: isBrightness ? "BRIGHTNESS" : (isMic ? "MICROPHONE" : (hasProgress ? (isMuted ? "AUDIO MUTED" : "VOLUME") : "STATUS"))

  readonly property int padX: Style.space(8)
  readonly property int padY: Style.space(7)
  readonly property int cardWidth: root.hasProgress ? Style.space(226) : Math.min(Style.space(300), Math.max(Style.space(160), root.iconWidth + root.messageWidth + 76))

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-osd"
    // Visual-only surface: keep the layer-shell input region empty so the OSD
    // never blocks clicks to the desktop below it.
    mask: Region {}

    // Hard retro pixel drop shadow behind the compact Night Voyage OSD.
    Rectangle {
      x: card.x + 3
      y: card.y + 3
      width: card.width
      height: card.height
      radius: 0
      color: "#03040a"
      opacity: card.opacity * 0.96
      visible: card.opacity > 0.01
    }

    Rectangle {
      id: card
      width: root.cardWidth
      height: Style.space(42)
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(74)
      color: "#0f1226"
      border.width: 2
      border.color: root.isMuted ? "#e06c75" : "#28305c"
      radius: 0
      opacity: root.opened ? 1 : 0

      // Top status accent rail
      Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 2
        color: root.accentColor
      }

      // Left accent stripe
      Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: 3
        color: root.accentColor
      }

      Row {
        anchors.fill: parent
        anchors.leftMargin: root.padX + 2
        anchors.rightMargin: root.padX
        anchors.topMargin: root.padY
        anchors.bottomMargin: root.padY
        spacing: Style.space(8)

        // Compact boxed pixel icon
        Rectangle {
          id: iconStage
          width: 26
          height: 26
          anchors.verticalCenter: parent.verticalCenter
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: root.isMuted ? "#e06c75" : "#28305c"

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: root.icon
            font.family: Style.font.family
            font.pixelSize: Style.font.body + 2
            color: root.accentColor
          }
        }

        // Single-row compact 8-cell stepped pixel meter
        Row {
          visible: root.hasProgress
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - iconStage.width - osdBadge.width - Style.space(16)
          spacing: 3

          Repeater {
            model: 8

            Rectangle {
              required property int index
              readonly property real ratio: root.maxValue > 0 ? Math.max(0, Math.min(1, root.value / root.maxValue)) : 0
              readonly property int activeCount: Math.round(ratio * 8)
              width: Math.floor((parent.width - 21) / 8)
              height: 8
              radius: 0
              color: index < activeCount
                ? (root.isMuted ? "#e06c75"
                   : root.isBrightness ? (index >= 6 ? "#ffd580" : "#f0be67")
                   : (index >= 6 ? "#f0be67" : (index >= 4 ? "#6fd6a7" : "#5ce1e6")))
                : "#141933"
              border.width: 1
              border.color: index < activeCount
                ? (root.isMuted ? "#e06c75"
                   : root.isBrightness ? "#f0be67"
                   : (index >= 6 ? "#f0be67" : (index >= 4 ? "#6fd6a7" : "#5ce1e6")))
                : "#28305c"
            }
          }
        }

        // Text-only message (non-progress OSD)
        Text {
          visible: !root.hasProgress && root.message !== ""
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - iconStage.width - osdBadge.width - Style.space(16)
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: root.message.toUpperCase()
          color: "#dfe6fa"
          font.family: Style.font.family
          font.pixelSize: Math.max(12, Style.font.bodySmall)
          font.bold: true
        }

        // Crisp readout badge
        Rectangle {
          id: osdBadge
          anchors.verticalCenter: parent.verticalCenter
          width: root.hasProgress ? Style.space(38) : (osdBadgeTxt.implicitWidth + 10)
          height: Style.space(20)
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: root.accentColor

          Text {
            id: osdBadgeTxt
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: root.hasProgress ? (root.message || (Math.round(root.value) + "%")) : root.badgeText
            color: root.accentColor
            font.family: Style.font.family
            font.pixelSize: Math.max(11, Style.font.caption)
            font.bold: true
          }
        }
      }

      // Bottom subtle rail
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 3
        height: 2
        color: "#1a1f3d"

        Rectangle {
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: root.hasProgress && root.maxValue > 0
            ? Math.round(parent.width * Math.max(0, Math.min(1, root.value / root.maxValue)))
            : parent.width
          color: root.accentColor
        }
      }
    }
  }
}

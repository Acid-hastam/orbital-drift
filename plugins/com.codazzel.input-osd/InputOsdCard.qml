import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Compact yet crisp A · Mech Key Drop OSD card for language switches.
BorderSurface {
  id: card

  property string code: ""
  property string label: ""
  property string scriptGlyph: "Aa"
  property string kicker: "Keyboard Layout"
  property bool isInputMethod: false
  property var items: []
  property real countdownProgress: 1.0

  readonly property bool isPersian: String(code || "").toUpperCase().indexOf("FA") >= 0
  readonly property color accentCol: isPersian ? "#f0be67" : "#5ce1e6"
  readonly property int padX: Style.space(12)
  readonly property int padY: Style.space(10)
  readonly property int gap: Style.space(12)
  readonly property int maxLabelWidth: Style.space(180)
  readonly property int labelWidth: Math.min(Math.ceil(labelMetrics.advanceWidth), maxLabelWidth)
  readonly property int contentColWidth: Math.max(Style.space(96), labelWidth, pillsRow.visible ? pillsRow.implicitWidth : 0)

  implicitWidth: card.borderLeft + padX + keycap.implicitWidth + gap + contentColWidth + padX + card.borderRight
  implicitHeight: card.borderTop + padY + Math.max(keycap.implicitHeight, contentColumn.implicitHeight) + padY + Style.space(3) + card.borderBottom
  width: implicitWidth
  height: implicitHeight

  color: "#0a0c1a"
  borderSpec: Border.flat(card.accentCol, 2)
  radius: 0

  // Hard pixel drop shadow beneath the card.
  Rectangle {
    z: -1
    x: 4
    y: 4
    width: parent.width
    height: parent.height
    radius: 0
    color: "#060812"
    opacity: 0.92
  }

  TextMetrics {
    id: labelMetrics
    font.family: Style.font.family
    font.bold: true
    font.pixelSize: Style.font.title
    text: card.label
  }

  Row {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: progressTrack.top
    anchors.topMargin: card.borderTop + card.padY
    anchors.rightMargin: card.borderRight + card.padX
    anchors.bottomMargin: card.padY - Style.space(2)
    anchors.leftMargin: card.borderLeft + card.padX
    spacing: card.gap

    KeycapGraphic {
      id: keycap
      anchors.verticalCenter: parent.verticalCenter
      code: card.code
      scriptGlyph: card.scriptGlyph
      isInputMethod: card.isInputMethod
    }

    Column {
      id: contentColumn
      width: card.contentColWidth
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)

      PlainText {
        text: "◈ " + card.kicker.toUpperCase()
        font.pixelSize: Math.max(9, Style.font.caption - 1)
        font.bold: true
        color: "#91a0c9"
      }

      PlainText {
        width: card.labelWidth
        text: card.label
        font: labelMetrics.font
        color: "#f4f7ff"
        elide: Text.ElideRight
        maximumLineCount: 1
      }

      Row {
        id: pillsRow
        visible: !!card.items && card.items.length > 1
        spacing: Style.space(4)

        Repeater {
          model: card.items ? card.items.length : 0

          Rectangle {
            required property int index
            readonly property var entry: card.items && index >= 0 && index < card.items.length ? card.items[index] : null
            readonly property bool isActive: !!(entry && entry.active)

            implicitWidth: pillText.implicitWidth + Style.space(12)
            implicitHeight: pillText.implicitHeight + Style.space(4)
            radius: 0
            color: isActive ? card.accentCol : "#060812"
            border.width: 1
            border.color: isActive ? card.accentCol : "#28305c"

            PlainText {
              id: pillText
              anchors.centerIn: parent
              text: entry && entry.code ? String(entry.code) : ""
              font.pixelSize: Style.font.caption
              font.bold: isActive
              color: isActive ? "#060812" : "#6f7ba8"
            }
          }
        }
      }
    }
  }

  // Crisp cyan/gold countdown bar draining along the bottom.
  Rectangle {
    id: progressTrack
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: card.borderLeft
    anchors.rightMargin: card.borderRight
    anchors.bottomMargin: card.borderBottom
    height: 3
    color: "#060812"

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: Math.max(0, Math.min(parent.width, parent.width * card.countdownProgress))
      color: card.isPersian ? "#5ce1e6" : "#f0be67"
    }
  }
}

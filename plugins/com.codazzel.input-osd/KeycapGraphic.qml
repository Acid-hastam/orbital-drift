import QtQuick
import qs.Commons
import qs.Commons as Commons

// A · Mech Key Drop: tactile 0px pixel mechanical keycap with press-drop bounce on switch.
Item {
  id: keycap

  property string code: "EN"
  property string scriptGlyph: "Aa"
  property bool isInputMethod: false

  readonly property bool isPersian: String(code || "").toUpperCase().indexOf("FA") >= 0
  readonly property color accentCol: isPersian ? "#f0be67" : "#5ce1e6"
  readonly property int capSize: Style.space(46)
  readonly property int lipDepth: Style.space(4)

  implicitWidth: capSize
  implicitHeight: capSize
  width: implicitWidth
  height: implicitHeight

  onCodeChanged: if (!Style.reduceMotion) dropAnim.restart()
  Component.onCompleted: if (!Style.reduceMotion) dropAnim.restart()

  // Recessed switch socket beneath the keycap.
  Rectangle {
    anchors.fill: parent
    radius: 0
    color: "#060812"
    border.width: 1
    border.color: keycap.accentCol
  }

  // Sculpted 3D pixel keycap face that drops down once on layout change.
  Rectangle {
    id: face
    x: 2
    y: 1
    width: parent.width - 4
    height: parent.height - keycap.lipDepth - 1
    radius: 0
    color: keycap.isPersian ? "#1a1f3d" : "#0e1530"
    border.width: 2
    border.color: keycap.accentCol

    SequentialAnimation on y {
      id: dropAnim
      running: false
      NumberAnimation { from: 1; to: 4; duration: Style.duration(90); easing.type: Easing.InQuad }
      NumberAnimation { from: 4; to: 1; duration: Style.duration(150); easing.type: Easing.OutCubic }
    }

    // Thick bottom mechanical lip attached to the face.
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.bottom
      height: keycap.lipDepth
      color: keycap.accentCol
    }

    // Corner native script legend (e.g. "ف").
    PlainText {
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.rightMargin: Style.space(4)
      anchors.topMargin: Style.space(2)
      text: keycap.scriptGlyph
      font.pixelSize: Math.max(9, Style.font.caption - 1)
      font.bold: true
      color: keycap.isPersian ? "#5ce1e6" : "#91a0c9"
      visible: keycap.scriptGlyph !== "" && keycap.scriptGlyph !== keycap.code
    }

    // Bold layout code centered inside the keycap.
    PlainText {
      anchors.centerIn: parent
      anchors.verticalCenterOffset: 2
      text: keycap.code
      font.pixelSize: Style.font.title
      font.bold: true
      color: keycap.isPersian ? "#ffd580" : "#5ce1e6"
    }
  }
}

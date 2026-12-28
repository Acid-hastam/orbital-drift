import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// B · Corner Reticle Start button — 4 animated cyan L-brackets around gold Omarchy glyph.
BarWidget {
  id: root
  moduleName: "bibek.menu"

  implicitWidth: root.vertical ? root.barSize : Style.space(30)
  implicitHeight: root.vertical ? Style.space(26) : (root.bar ? root.bar.barSize : Style.bar.sizeHorizontal)

  property int pulse: 0
  Timer {
    interval: 650
    repeat: true
    running: !root.vertical
    onTriggered: root.pulse = (root.pulse + 1) % 2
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
    fixedWidth: Style.space(28)
    fixedHeight: Style.space(24)

    readonly property int pad: button.tooltipHovered ? 1 : (root.pulse === 0 ? 2 : 3)

    // 2px hard pixel drop shadow
    Rectangle {
      x: 2
      y: 2
      width: parent.width
      height: parent.height
      radius: 0
      color: "#060812"
    }

    Rectangle {
      anchors.fill: parent
      radius: 0
      color: button.tooltipHovered ? "#1a1f3d" : "#0f1226"
      border.width: 1
      border.color: button.tooltipHovered ? Commons.Color.accent : "#485182"

      // 4 animated L-shaped corner reticle brackets
      Item {
        id: reticle
        anchors.fill: parent
        anchors.margins: button.pad

        Behavior on anchors.margins {
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
        }

        // Top-left
        Rectangle { x: 0; y: 0; width: 5; height: 2; color: Commons.Color.notifications.countdown }
        Rectangle { x: 0; y: 0; width: 2; height: 5; color: Commons.Color.notifications.countdown }
        // Top-right
        Rectangle { anchors.right: parent.right; y: 0; width: 5; height: 2; color: Commons.Color.notifications.countdown }
        Rectangle { anchors.right: parent.right; y: 0; width: 2; height: 5; color: Commons.Color.notifications.countdown }
        // Bottom-left
        Rectangle { x: 0; anchors.bottom: parent.bottom; width: 5; height: 2; color: Commons.Color.notifications.countdown }
        Rectangle { x: 0; anchors.bottom: parent.bottom; width: 2; height: 5; color: Commons.Color.notifications.countdown }
        // Bottom-right
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 5; height: 2; color: Commons.Color.notifications.countdown }
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 2; height: 5; color: Commons.Color.notifications.countdown }
      }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\ue900"
        font.family: "omarchy"
        font.pixelSize: Style.font.bodySmall
        color: button.tooltipHovered ? "#ffd580" : Commons.Color.accent
      }
    }

    onPressed: function (btn) {
      if (!root.bar) return;
      if (btn === Qt.RightButton)
        root.bar.run("xdg-terminal-exec");
      else
        root.bar.run("omarchy-shell shell toggle bibek.menu '{\"menu\":\"root\"}'");
    }
  }
}

import QtQuick
import qs.Commons
import qs.Commons as Commons

// A · Pixel Signal Waves icon for oma.nearby (LocalSend).
// Pulses gently when listening; flips to a bouncing gold download arrow on incoming/active transfer.
Item {
  id: root

  property real iconSize: Style.font.icon
  property color color: Commons.Color.foreground
  property bool active: false
  property bool receiving: false
  property int waveTick: 0

  width: iconSize
  height: iconSize
  implicitWidth: iconSize
  implicitHeight: iconSize

  readonly property real u: Math.min(width, height) / 12
  function px(v) { return Math.round(v * u) }

  Timer {
    interval: root.receiving ? 190 : 520
    repeat: true
    running: root.visible && (root.active || root.receiving) && !Style.reduceMotion
    onTriggered: root.waveTick = (root.waveTick + 1) % 4
  }

  // Listening / idle: crisp pulsing pixel signal waves
  Item {
    visible: !root.receiving
    anchors.fill: parent

    Rectangle { x: root.px(2); y: root.px(2);  width: root.px(2); height: root.px(2); color: root.active ? "#5ce1e6" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 0 ? 0.35 : 1.0 }
    Rectangle { x: root.px(4); y: root.px(1);  width: root.px(4); height: root.px(2); color: root.active ? "#5ce1e6" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 0 ? 0.35 : 1.0 }
    Rectangle { x: root.px(8); y: root.px(2);  width: root.px(2); height: root.px(2); color: root.active ? "#5ce1e6" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 0 ? 0.35 : 1.0 }

    Rectangle { x: root.px(4); y: root.px(4);  width: root.px(4); height: root.px(2); color: root.active ? "#6fd6a7" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 1 ? 0.4 : 1.0 }
    Rectangle { x: root.px(5); y: root.px(7);  width: root.px(2); height: root.px(2); color: root.active ? "#f0be67" : root.color }

    Rectangle { x: root.px(2); y: root.px(8);  width: root.px(2); height: root.px(2); color: root.active ? "#5ce1e6" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 2 ? 0.35 : 1.0 }
    Rectangle { x: root.px(8); y: root.px(8);  width: root.px(2); height: root.px(2); color: root.active ? "#5ce1e6" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 2 ? 0.35 : 1.0 }
    Rectangle { x: root.px(4); y: root.px(10); width: root.px(4); height: root.px(1); color: root.active ? "#6fd6a7" : root.color; opacity: root.active && !Style.reduceMotion && root.waveTick === 2 ? 0.35 : 1.0 }
  }

  // Incoming / transferring: bouncing gold pixel download arrow into mint tray
  Item {
    visible: root.receiving
    anchors.fill: parent

    Item {
      anchors.fill: parent
      y: Style.reduceMotion ? 0 : (root.waveTick % 2 === 0 ? -1 : 1)
      Rectangle { x: root.px(5); y: root.px(1); width: root.px(2); height: root.px(6); color: "#f0be67" }
      Rectangle { x: root.px(3); y: root.px(5); width: root.px(6); height: root.px(2); color: "#f0be67" }
      Rectangle { x: root.px(5); y: root.px(7); width: root.px(2); height: root.px(2); color: "#5ce1e6" }
    }
    Rectangle { x: root.px(2); y: root.px(10); width: root.px(8); height: root.px(2); color: "#6fd6a7" }
  }
}

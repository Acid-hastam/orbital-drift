import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.system-update"

  readonly property var updateService: bar && bar.shell ? bar.shell.firstPartyServiceFor("omarchy.system-update") : null
  readonly property bool updateAvailable: !!(updateService && updateService.updateAvailable)

  function runUpdate() {
    if (root.bar) root.bar.run("omarchy-launch-floating-terminal-with-presentation omarchy-update")
  }

  visible: updateAvailable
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
    tooltipText: I18n.t("bar.pendingUpdates")
    onPressed: root.runUpdate()
  }

  // A · Bouncing Download Arrow pixel sprite (visible only when an update is pending).
  Item {
    id: updGlyph
    z: 10
    width: 14
    height: 16
    anchors.centerIn: button

    Item {
      id: updArrow
      x: 2
      y: 2
      width: 10
      height: 12

      SequentialAnimation on y {
        running: root.updateAvailable && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 1; to: 4; duration: 750; easing.type: Easing.InOutSine }
        NumberAnimation { from: 4; to: 1; duration: 750; easing.type: Easing.InOutSine }
      }

      // Mint download arrow stem & head with gold tip pixel.
      Rectangle { x: 4; y: 0; width: 2; height: 6; color: "#6fd6a7" }
      Rectangle { x: 0; y: 4; width: 10; height: 2; color: "#6fd6a7" }
      Rectangle { x: 2; y: 6; width: 6; height: 2; color: "#6fd6a7" }
      Rectangle { x: 4; y: 8; width: 2; height: 2; color: "#f0be67" }
    }

    // Crisp bottom tray dock bar inside chip.
    Rectangle {
      x: 2
      y: 13
      width: 10
      height: 2
      color: "#3d5a80"
    }
  }
}

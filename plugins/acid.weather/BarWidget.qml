import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.weather"

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  function refresh() {
    if (panelLoader.item && panelLoader.item.refresh) panelLoader.item.refresh()
  }

  function togglePanel() {
    if (panelLoader.item && panelLoader.item.toggle) panelLoader.item.toggle()
  }

  // Shape contract for shell.summon/hide/toggle routing (Bar.findPanelWidget
  // requires open/close/opened on the bar-widget root). Open maps to the
  // panel's hotkey path so summoning suppresses the center hover reveal,
  // matching what the old per-plugin IpcHandler did.
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item && panelLoader.item.openFromHotkey) panelLoader.item.openFromHotkey()
  }

  function close() {
    if (panelLoader.item && panelLoader.item.close) panelLoader.item.close()
  }

  // Forwarded so this widget can stand in for the panel as the bar's popout
  // identity: Bar.requestPopout prefers closeForPopoutSwitch over close, and
  // KeyboardPanel reads popoutSwitchClosing back off its owner.
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  visible: panelLoader.item && panelLoader.item.label !== ""
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    hasVisualContent: true
    keepSpace: true
    slotSize: Style.space(28)
    tooltipText: ""

    onPressed: function(b) {
      if (!root.bar) return
      if (b === Qt.RightButton) root.bar.run("omarchy-notification-send \"$(omarchy-weather-status)\"")
      else if (b === Qt.MiddleButton) root.refresh()
      else root.togglePanel()
    }
  }

  // A · Floating Pixel Moon / Sun / Rain Cloud sprite.
  Item {
    id: wxGlyph
    anchors.centerIn: button
    z: 10
    width: 22
    height: 20

    readonly property string rawLbl: panelLoader.item ? String(panelLoader.item.label || "") : ""
    readonly property var curDesc: panelLoader.item && panelLoader.item.current && panelLoader.item.current.weatherDesc && panelLoader.item.current.weatherDesc[0]
      ? String(panelLoader.item.current.weatherDesc[0].value || "").toLowerCase() : ""
    readonly property bool isRainy: curDesc.indexOf("rain") >= 0 || curDesc.indexOf("drizzle") >= 0 || curDesc.indexOf("shower") >= 0
      || rawLbl === "\ue318" || rawLbl === "\uf0595" || rawLbl === "\udb81\udd96"
    readonly property bool isSun: curDesc.indexOf("sun") >= 0 || (curDesc.indexOf("clear") >= 0 && new Date().getHours() >= 6 && new Date().getHours() < 18)

    Item {
      id: skySprite
      anchors.horizontalCenter: parent.horizontalCenter
      width: 18
      height: 16
      y: 2

      SequentialAnimation on y {
        running: !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 3; to: 1; duration: 1300; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1; to: 3; duration: 1300; easing.type: Easing.InOutSine }
      }

      Item {
        visible: wxGlyph.isRainy
        anchors.fill: parent
        Rectangle { x: 4; y: 2; width: 10; height: 4; color: "#91a0c9" }
        Rectangle { x: 2; y: 4; width: 14; height: 4; color: "#6cb4f5" }
        Rectangle {
          x: 5; y: 9; width: 2; height: 4; color: "#5ce1e6"
          NumberAnimation on y {
            running: wxGlyph.isRainy && !Style.reduceMotion
            loops: Animation.Infinite
            from: 8; to: 14; duration: 750
          }
        }
        Rectangle {
          x: 11; y: 11; width: 2; height: 4; color: "#5ce1e6"
          NumberAnimation on y {
            running: wxGlyph.isRainy && !Style.reduceMotion
            loops: Animation.Infinite
            from: 8; to: 14; duration: 920
          }
        }
      }

      Item {
        visible: !wxGlyph.isRainy && wxGlyph.isSun
        anchors.fill: parent
        Rectangle { x: 8; y: 0; width: 2; height: 2; color: "#f0be67" }
        Rectangle { x: 8; y: 14; width: 2; height: 2; color: "#f0be67" }
        Rectangle { x: 1; y: 7; width: 2; height: 2; color: "#f0be67" }
        Rectangle { x: 15; y: 7; width: 2; height: 2; color: "#f0be67" }
        Rectangle { x: 5; y: 4; width: 8; height: 8; color: "#ffd580" }
        Rectangle { x: 6; y: 5; width: 6; height: 6; color: "#f0be67" }
      }

      Item {
        visible: !wxGlyph.isRainy && !wxGlyph.isSun
        anchors.fill: parent
        Rectangle { x: 6; y: 1; width: 6; height: 2; color: "#f0be67" }
        Rectangle { x: 3; y: 3; width: 5; height: 2; color: "#ffd580" }
        Rectangle { x: 2; y: 5; width: 4; height: 6; color: "#ffd580" }
        Rectangle { x: 3; y: 11; width: 6; height: 2; color: "#f0be67" }
        Rectangle { x: 8; y: 9; width: 4; height: 2; color: "#f0be67" }
        Rectangle {
          x: 13; y: 2; width: 3; height: 3; color: "#5ce1e6"
          SequentialAnimation on opacity {
            running: !wxGlyph.isRainy && !wxGlyph.isSun && !Style.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { from: 0.25; to: 1; duration: 950 }
            NumberAnimation { from: 1; to: 0.25; duration: 950 }
          }
        }
      }
    }
  }
}

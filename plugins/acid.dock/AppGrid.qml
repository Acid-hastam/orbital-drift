import QtQuick
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Every app on one grid. Type to narrow it, arrows to move, Enter to launch.
Item {
  id: root

  property var appLibrary: null
  property var dock: null

  property bool opened: false
  // While an app is dragged out toward the dock, the grid steps aside so the
  // dock shows through, and the app's icon follows the pointer. The grid keeps
  // the pointer for as long as the button is held, and tells the dock where it
  // is.
  property bool dragging: false
  property var dragEntry: null
  property point dragPoint
  // The app waiting on the user to confirm uninstalling it.
  property var uninstallEntry: null
  // The app whose menu is open, and where it opened.
  property var menuEntry: null
  property point menuPoint
  property string filterText: ""
  property int selectedIndex: 0
  property var apps: []
  // "novpn" launches directly on host; "vpn" launches inside the isolated vpn namespace (Turkey WireGuard).
  property string launchMode: "novpn"

  readonly property int iconSize: Math.round(48 * Style.fontScale)
  readonly property int labelHeight: Math.ceil(labelMetrics.height) + Style.space(6)
  readonly property int versionHeight: Math.ceil(versionMetrics.height)
  readonly property int cellGutter: Style.space(5)
  readonly property int cellPadding: Style.space(10)
  readonly property int cellWidth: Math.round(132 * Style.fontScale)
  readonly property int cellHeight: Math.round(110 * Style.fontScale)
  readonly property int maxColumns: 6
  readonly property int visibleRows: 4
  readonly property int borderWidth: Math.max(3, Style.space(3))
  readonly property int contentMargin: Style.space(14)
  readonly property int inset: contentMargin + borderWidth
  readonly property int headerHeight: Math.max(Style.space(38), Style.font.body + Style.spacing.controlPaddingY * 2)
  readonly property int headerSpacing: Style.space(14)
  readonly property int footerHeight: Style.space(28)
  readonly property int footerSpacing: Style.space(12)
  readonly property int screenMargin: Style.space(40)

  // The card fits whole columns, and the grid sits centered in it so any
  // leftover width splits evenly on both sides.
  readonly property int cardWidth: Math.min(panel.width - screenMargin * 2, maxColumns * cellWidth + inset * 2)
  readonly property int columns: Math.max(1, Math.floor((cardWidth - inset * 2) / cellWidth))
  readonly property int gridWidth: columns * cellWidth
  readonly property int cardHeight: Math.min(panel.height - screenMargin * 2, inset * 2 + headerHeight + 2 + headerSpacing + visibleRows * cellHeight + footerSpacing + footerHeight)

  function open() {
    root.selectedIndex = 0
    if (root.appLibrary) {
      root.appLibrary.refreshIcons()
      root.appLibrary.refreshVersions()
    }
    // The cells from last time are reused when nothing changed, so the grid
    // opens with its icons already drawn.
    if (root.appsStale || root.filterText !== "" || root.apps.length === 0) {
      root.filterText = ""
      root.rebuild()
    } else {
      grid.positionViewAtBeginning()
    }
    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    if (root.dragging && root.dock) root.dock.endExternalDrag()
    root.opened = false
    root.uninstallEntry = null
    root.dragging = false
    root.dragEntry = null
    root.menuEntry = null
  }

  function dragTo(entry, point) {
    if (!root.dragging) {
      root.menuEntry = null
      root.dragEntry = entry
      root.dragging = true
    }
    root.dragPoint = point
    if (root.dock) root.dock.moveExternalDrag(panel.screen, point.x, point.y)
  }

  function dropDrag() {
    var entry = root.dragEntry
    if (entry && root.dock) root.dock.dropExternalDrag(panel.screen, root.dragPoint.x, root.dragPoint.y, String(entry.id || ""), root.launchMode)
    root.close()
  }

  function requestUninstall(entry) {
    if (!entry) return
    root.menuEntry = null
    uninstallConfirm.selectedIndex = 1
    root.uninstallEntry = entry
  }

  function cancelUninstall() {
    root.uninstallEntry = null
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function confirmUninstall() {
    var entry = root.uninstallEntry
    root.uninstallEntry = null
    // The grid stays open: the app drops out of it once it is gone, and only
    // an uninstall that needs a terminal closes it.
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    if (entry && root.appLibrary) root.appLibrary.remove(entry.id, root.appLibrary.entryName(entry))
  }

  function openMenu(entry, point) {
    root.menuEntry = entry
    root.menuPoint = point
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function rebuild() {
    root.appsStale = false
    var rows = root.appLibrary ? root.appLibrary.sortedEntries(root.filterText) : []
    root.apps = rows.map(function(row) { return row.entry })
    root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, root.apps.length - 1))
    grid.positionViewAtBeginning()
  }

  // Apps came or went while the grid is open: keep the user where they were.
  function refresh() {
    var position = grid.contentY
    root.rebuild()
    grid.forceLayout()
    grid.contentY = Math.max(0, Math.min(position, grid.contentHeight - grid.height))
  }

  function setFilter(text) {
    root.filterText = text
    root.selectedIndex = 0
    root.rebuild()
  }

  function select(delta) {
    if (root.apps.length === 0) return
    root.selectedIndex = Math.max(0, Math.min(root.apps.length - 1, root.selectedIndex + delta))
    grid.positionViewAtIndex(root.selectedIndex, GridView.Contain)
  }

  function toggleLaunchMode() {
    if (root.launchMode === "novpn") root.launchMode = "vpn-de"
    else if (root.launchMode === "vpn-de") root.launchMode = "vpn-tr"
    else root.launchMode = "novpn"
  }

  function launchEntryWithMode(entry, mode) {
    if (!entry || !root.appLibrary) return
    var name = root.appLibrary.entryName(entry)
    if (mode === "vpn-de") {
      root.appLibrary.beginLaunchFeedback(name)
      Util.execArgv(["/usr/local/bin/vpn-launch", "--profile", "germany", String(entry.id)])
      return
    }
    if (mode === "vpn-tr") {
      root.appLibrary.beginLaunchFeedback(name)
      Util.execArgv(["/usr/local/bin/vpn-launch", "--profile", "turkey", String(entry.id)])
      return
    }
    if (root.dock) root.dock.launchDirect(entry)
    else root.appLibrary.launch(entry.id, name)
  }

  function launch(index) {
    var entry = root.apps[index]
    if (!entry || !root.appLibrary) return
    var mode = root.launchMode
    root.close()
    root.launchEntryWithMode(entry, mode)
  }

  FontMetrics {
    id: labelMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  FontMetrics {
    id: versionMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.caption
  }

  // Apps installed or removed while the grid is closed are picked up when it
  // next opens.
  property bool appsStale: false

  Connections {
    target: root.appLibrary
    function onAppsChanged() {
      if (root.opened) root.refresh()
      else root.appsStale = true
    }
    function onRemovalNeedsTerminal() {
      if (root.opened) root.close()
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-dock-apps"
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.dragging ? 0 : 1

      Behavior on opacity {
        id: scrimFade
        NumberAnimation { duration: Style.duration(scrimFade.targetValue > 0 ? 150 : 100); easing.type: Easing.OutCubic }
      }
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: {
        if (root.menuEntry) root.menuEntry = null
        else root.close()
      }
    }

    // Hard 6px pixel drop shadow matching Clean Deck V1.
    Rectangle {
      x: card.x + 6
      y: card.y + 6
      width: card.width
      height: card.height
      radius: 0
      color: "#060812"
      border.width: 1
      border.color: Commons.Color.muted
      opacity: card.opacity
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      anchors.centerIn: parent
      radius: 0
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, root.borderWidth)
      padding: root.contentMargin
      opacity: root.dragging ? 0 : 1

      Behavior on opacity {
        id: cardFade
        NumberAnimation { duration: Style.duration(cardFade.targetValue > 0 ? 150 : 100); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.menuEntry = null
      }

      ConfirmDialog {
        id: uninstallConfirm

        anchors.fill: parent
        opened: !!root.uninstallEntry
        z: 10
        message: Commons.I18n.t("common.uninstallConfirm").arg(root.uninstallEntry && root.appLibrary ? root.appLibrary.entryName(root.uninstallEntry) : "")
        confirmText: Commons.I18n.t("common.uninstall")
        background: Commons.Color.menu.background
        foreground: Commons.Color.menu.text
        scrim: Commons.Color.menu.scrim
        selectedBackground: Commons.Color.menu.selectedBackground
        selectedText: Commons.Color.menu.selectedText
        fontFamily: Style.font.menuFamily
        cornerRadius: Style.cornerRadius
        onCanceled: root.cancelUninstall()
        onConfirmed: root.confirmUninstall()
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        // Map physical evdev+8 keycodes to US ASCII so typing works in English
        // even while the active Hyprland keyboard layout is Persian (ir).
        readonly property var usKeyMap: ({
          49: ["`", "~"],
          10: ["1", "!"], 11: ["2", "@"], 12: ["3", "#"], 13: ["4", "$"], 14: ["5", "%"],
          15: ["6", "^"], 16: ["7", "&"], 17: ["8", "*"], 18: ["9", "("], 19: ["0", ")"],
          20: ["-", "_"], 21: ["=", "+"],
          24: ["q", "Q"], 25: ["w", "W"], 26: ["e", "E"], 27: ["r", "R"], 28: ["t", "T"],
          29: ["y", "Y"], 30: ["u", "U"], 31: ["i", "I"], 32: ["o", "O"], 33: ["p", "P"],
          34: ["[", "{"], 35: ["]", "}"], 51: ["\\", "|"],
          38: ["a", "A"], 39: ["s", "S"], 40: ["d", "D"], 41: ["f", "F"], 42: ["g", "G"],
          43: ["h", "H"], 44: ["j", "J"], 45: ["k", "K"], 46: ["l", "L"],
          47: [";", ":"], 48: ["'", "\""],
          52: ["z", "Z"], 53: ["x", "X"], 54: ["c", "C"], 55: ["v", "V"], 56: ["b", "B"],
          57: ["n", "N"], 58: ["m", "M"],
          59: [",", "<"], 60: [".", ">"], 61: ["/", "?"],
          65: [" ", " "]
        })

        function usKeyText(event) {
          if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) !== 0)
            return ""
          var pair = usKeyMap[event.nativeScanCode]
          if (pair)
            return (event.modifiers & Qt.ShiftModifier) ? pair[1] : pair[0]
          if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127)
            return event.text
          return ""
        }

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (root.uninstallEntry) {
            if (uninstallConfirm.handleKey(event)) event.accepted = true
            return
          }
          if (event.key === Qt.Key_Delete) {
            root.requestUninstall(root.apps[root.selectedIndex])
          } else if (event.key === Qt.Key_Escape) {
            if (root.menuEntry) root.menuEntry = null
            else if (root.filterText) root.setFilter("")
            else root.close()
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
          } else if (root.filterText && event.modifiers === Qt.ControlModifier && event.nativeScanCode === 30) {
            root.setFilter("")
          } else if (Util.readingKey(event) === Qt.Key_Left) {
            root.select(-1)
          } else if (Util.readingKey(event) === Qt.Key_Right) {
            root.select(1)
          } else if (event.key === Qt.Key_Up) {
            root.select(-root.columns)
          } else if (event.key === Qt.Key_Down) {
            root.select(root.columns)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.launch(root.selectedIndex)
          } else if (event.key === Qt.Key_Tab || ((event.modifiers & Qt.AltModifier) && (event.key === Qt.Key_V || event.nativeScanCode === 55))) {
            root.toggleLaunchMode()
          } else {
            var ch = usKeyText(event)
            if (!ch) return
            root.setFilter(root.filterText + ch)
          }
          event.accepted = true
        }
      }

      Column {
        width: root.gridWidth
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: card.contentTopInset
        anchors.bottomMargin: card.contentBottomInset
        spacing: 0

        // Top Clean Deck header strip (◈ APPS | >_ Search | VPN tabs)
        Rectangle {
          width: parent.width
          height: root.headerHeight
          radius: 0
          color: "#1a1f3d"

          Row {
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(6)
            spacing: Style.space(8)

            Text {
              id: deckTitle
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\u25C8 APPS"
              color: Commons.Color.accent
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(Style.space(140), parent.width - deckTitle.width - routeGroup.width - parent.spacing * 2)
              height: root.headerHeight - Style.space(10)
              radius: 0
              color: "#060812"
              border.width: 1
              border.color: root.filterText ? Commons.Color.accent : Commons.Color.muted

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(6)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: ">_"
                  color: Commons.Color.notifications.countdown
                  font.family: Style.font.menuFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - Style.space(22)
                  textFormat: Text.PlainText
                  text: root.filterText || ("Search " + root.apps.length + " apps...")
                  color: Commons.Color.menu.text
                  opacity: root.filterText ? 1 : 0.58
                  font.family: Style.font.menuFamily
                  font.pixelSize: Style.font.body
                  elide: Text.ElideRight
                }
              }
            }

            Row {
              id: routeGroup
              y: Math.round((parent.height - height) / 2)
              spacing: Style.space(5)

              Repeater {
                model: [
                  { value: "novpn",  label: "No VPN", stripe: "#f0be67" },
                  { value: "vpn-de", label: "VPN DE", stripe: "#5ce1e6" },
                  { value: "vpn-tr", label: "VPN TR", stripe: "#6fd6a7" }
                ]

                delegate: Rectangle {
                  id: vpnChip
                  required property var modelData
                  readonly property bool active: root.launchMode === modelData.value

                  width: chipRow.implicitWidth + Style.space(14)
                  height: root.headerHeight - Style.space(10)
                  radius: 0
                  color: vpnChip.active ? "#1a1f3d" : (chipMouse.containsMouse ? "#131730" : "#0a0c1a")
                  border.width: 1
                  border.color: vpnChip.active ? vpnChip.modelData.stripe : "#28305c"

                  // Slate Frame + Color Stripe matching the top bar grammar.
                  Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: vpnChip.active ? 3 : 2
                    color: vpnChip.modelData.stripe
                  }

                  Row {
                    id: chipRow
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 1
                    spacing: Style.space(4)

                    Rectangle {
                      visible: vpnChip.active
                      anchors.verticalCenter: parent.verticalCenter
                      width: 4
                      height: 4
                      radius: 0
                      color: vpnChip.modelData.stripe
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: vpnChip.modelData.label
                      color: vpnChip.active ? "#f4f7ff" : "#91a0c9"
                      font.family: Style.font.menuFamily
                      font.pixelSize: Style.font.caption
                      font.bold: vpnChip.active
                      renderType: Text.QtRendering
                    }
                  }

                  MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.launchMode = vpnChip.modelData.value
                      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
                    }
                  }
                }
              }
            }
          }
        }

        // Gold 2px divider under header
        Rectangle {
          width: parent.width
          height: 2
          color: Commons.Color.accent
        }

        Item { width: parent.width; height: root.headerSpacing }

        Item {
          width: parent.width
          height: parent.height - root.headerHeight - 2 - root.headerSpacing - root.footerSpacing - root.footerHeight

          GridView {
            id: grid
            objectName: "appGrid"
            anchors.fill: parent
            model: root.apps
            clip: true
            cellWidth: root.cellWidth
            cellHeight: root.cellHeight
            boundsBehavior: Flickable.StopAtBounds

            // Mouse wheels keep the grid's own scrolling.
            WheelHandler {
              acceptedDevices: PointerDevice.TouchPad
              target: null
              onWheel: function(event) {
                var bottom = grid.originY + Math.max(0, grid.contentHeight - grid.height)
                grid.contentY = Math.max(grid.originY, Math.min(bottom, grid.contentY - event.pixelDelta.y * Style.touchpadScrollFactor))
              }
            }

            delegate: Item {
              id: cell

              required property int index
              required property var modelData
              readonly property bool selected: index === root.selectedIndex
              property point pressPoint
              // A press that wanders is a drag in the making, not a click.
              property bool moved: false

              width: root.cellWidth
              height: root.cellHeight

              // Hard 4px pixel drop shadow for the active cartridge only.
              Rectangle {
                visible: cell.selected
                x: slotRect.x + 4
                y: slotRect.y + 4
                width: slotRect.width
                height: slotRect.height
                radius: 0
                color: "#060812"
              }

              // Spacious Clean Deck cartridge box with Reticle Lock on selection.
              Rectangle {
                id: slotRect
                anchors.fill: parent
                anchors.margins: 5
                radius: 0
                color: cell.selected ? "#1a1f3d" : "#0a0c1a"
                border.width: 1
                border.color: cell.selected ? "#485182" : "#28305c"

                property color reticleColor: Commons.Color.notifications.countdown
                property real bobOffset: 0

                SequentialAnimation on reticleColor {
                  running: cell.selected && root.opened && !Style.reduceMotion
                  loops: Animation.Infinite
                  ColorAnimation { from: "#5ce1e6"; to: "#f0be67"; duration: 900; easing.type: Easing.InOutSine }
                  ColorAnimation { from: "#f0be67"; to: "#5ce1e6"; duration: 900; easing.type: Easing.InOutSine }
                }

                SequentialAnimation {
                  running: cell.selected && root.opened && !Style.reduceMotion
                  loops: Animation.Infinite
                  onRunningChanged: if (!running) slotRect.bobOffset = 0
                  NumberAnimation { target: slotRect; property: "bobOffset"; from: 0; to: -2.5; duration: 750; easing.type: Easing.InOutSine }
                  NumberAnimation { target: slotRect; property: "bobOffset"; from: -2.5; to: 0; duration: 750; easing.type: Easing.InOutSine }
                }

                // 4 corner target reticle brackets (┌ ┐ └ ┘) locking onto selected tile.
                Item {
                  visible: cell.selected
                  anchors.fill: parent
                  anchors.margins: -1
                  z: 5

                  // Top-left ┌
                  Rectangle { x: 0; y: 0; width: 12; height: 2; color: slotRect.reticleColor }
                  Rectangle { x: 0; y: 0; width: 2; height: 12; color: slotRect.reticleColor }
                  // Top-right ┐
                  Rectangle { anchors.right: parent.right; y: 0; width: 12; height: 2; color: slotRect.reticleColor }
                  Rectangle { anchors.right: parent.right; y: 0; width: 2; height: 12; color: slotRect.reticleColor }
                  // Bottom-left └
                  Rectangle { x: 0; anchors.bottom: parent.bottom; width: 12; height: 2; color: slotRect.reticleColor }
                  Rectangle { x: 0; anchors.bottom: parent.bottom; width: 2; height: 12; color: slotRect.reticleColor }
                  // Bottom-right ┘
                  Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 12; height: 2; color: slotRect.reticleColor }
                  Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 2; height: 12; color: slotRect.reticleColor }
                }

                Image {
                  id: icon
                  anchors.horizontalCenter: parent.horizontalCenter
                  anchors.top: parent.top
                  anchors.topMargin: Style.space(12)
                  width: root.iconSize
                  height: root.iconSize
                  sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
                  source: root.appLibrary ? root.appLibrary.iconSource(cell.modelData.icon) : ""
                  fillMode: Image.PreserveAspectFit
                  asynchronous: false
                  smooth: false
                  mipmap: false

                  transform: Translate {
                    y: (cell.selected ? -2.5 : 0) + slotRect.bobOffset
                  }
                }

                // Crisp gold name ribbon on active cartridge, clean readable Terminess 12px.
                Rectangle {
                  id: nameRibbon
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.margins: 6
                  height: Math.max(Style.space(22), label.contentHeight + Style.space(6))
                  radius: 0
                  color: cell.selected ? Commons.Color.accent : "transparent"

                  Text {
                    id: label
                    anchors.centerIn: parent
                    width: parent.width - Style.space(8)
                    textFormat: Text.PlainText
                    text: root.appLibrary ? root.appLibrary.entryName(cell.modelData) : ""
                    color: cell.selected ? "#060812" : Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.body
                    font.bold: cell.selected
                    renderType: Text.QtRendering
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                // The grid would otherwise take a dragging press for a scroll.
                preventStealing: true
                onContainsMouseChanged: if (containsMouse && !root.dragging && !root.menuEntry) root.selectedIndex = cell.index
                onPressed: function(event) {
                  cell.moved = false
                  cell.pressPoint = Qt.point(event.x, event.y)
                }
                onPositionChanged: function(event) {
                  if (!(pressedButtons & Qt.LeftButton)) return
                  if (!cell.moved && Math.hypot(event.x - cell.pressPoint.x, event.y - cell.pressPoint.y) > Style.space(4)) cell.moved = true
                  if (cell.moved) root.dragTo(cell.modelData, cell.mapToItem(panel.contentItem, event.x, event.y))
                }
                onReleased: function(event) {
                  if (root.dragging && event.button === Qt.LeftButton) root.dropDrag()
                }
                onCanceled: if (root.dragging) root.close()
                onClicked: function(event) {
                  if (cell.moved) return
                  root.selectedIndex = cell.index
                  if (event.button === Qt.RightButton) {
                    root.openMenu(cell.modelData, cell.mapToItem(panel.contentItem, event.x, event.y))
                    return
                  }
                  if (root.menuEntry) {
                    root.menuEntry = null
                    return
                  }
                  root.launch(cell.index)
                }
              }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: root.apps.length === 0
            textFormat: Text.PlainText
            text: Commons.I18n.t("dock.noAppsMatch").arg(root.filterText)
            color: Commons.Color.menu.text
            opacity: 0.7
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.title
          }
        }

        Item { width: parent.width; height: root.footerSpacing }

        // Clean Deck bottom status bar
        Rectangle {
          width: parent.width
          height: root.footerHeight
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: "#28305c"

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            Text {
              textFormat: Text.PlainText
              text: "Selected:"
              color: "#6f7ba8"
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              textFormat: Text.PlainText
              text: (root.apps[root.selectedIndex] && root.appLibrary) ? root.appLibrary.entryName(root.apps[root.selectedIndex]) : "—"
              color: Commons.Color.notifications.countdown
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Text {
              readonly property string ver: (root.apps[root.selectedIndex] && root.appLibrary) ? root.appLibrary.version(root.apps[root.selectedIndex]) : ""
              visible: ver.length > 0
              textFormat: Text.PlainText
              text: "\u00B7 " + ver
              color: "#6f7ba8"
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
            }
          }

          Text {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.apps.length + " apps \u00B7 \u21B5 Launch \u00B7 Tab VPN \u00B7 Esc Close"
            color: Commons.Color.accent
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
    // The dragged app's icon, under the pointer.
    Image {
      visible: root.dragging && !!root.dragEntry
      x: root.dragPoint.x - width / 2
      y: root.dragPoint.y - height / 2
      width: root.iconSize
      height: root.iconSize
      sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
      source: root.dragEntry && root.appLibrary ? root.appLibrary.iconSource(root.dragEntry.icon) : ""
      fillMode: Image.PreserveAspectFit
      smooth: false
      mipmap: false
    }

    // Right-click on an app: open it, or keep it in the dock or take it out.
    BorderSurface {
      id: menu
      objectName: "appGridMenu"

      readonly property var entry: root.menuEntry
      readonly property bool pinned: !!entry && !!root.dock && root.dock.isPinned(String(entry.id || ""))

      visible: !!entry && !root.dragging
      width: Math.max(Style.space(160), menuColumn.implicitWidth) + padding * 2
      height: menuColumn.implicitHeight + padding * 2
      // Opens along the reading direction from the pointer.
      x: LayoutMirroring.enabled
        ? Math.max(Style.gapsOut, root.menuPoint.x - width)
        : Math.min(root.menuPoint.x, panel.width - width - Style.gapsOut)
      y: Math.min(root.menuPoint.y, panel.height - height - Style.gapsOut)
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
      padding: Style.spacing.sm

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
      }

      Column {
        id: menuColumn
        x: menu.contentLeftInset
        y: menu.contentTopInset
        width: menu.width - menu.contentLeftInset - menu.contentRightInset

        MenuRow {
          text: "Open (No VPN)"
          onTriggered: {
            var entry = menu.entry
            root.close()
            root.launchEntryWithMode(entry, "novpn")
          }
        }

        MenuRow {
          text: "Open (VPN DE)"
          onTriggered: {
            var entry = menu.entry
            root.close()
            root.launchEntryWithMode(entry, "vpn-de")
          }
        }

        MenuRow {
          text: "Open (VPN TR)"
          onTriggered: {
            var entry = menu.entry
            root.close()
            root.launchEntryWithMode(entry, "vpn-tr")
          }
        }

        MenuRow {
          visible: !!root.dock
          text: menu.pinned ? Commons.I18n.t("dock.removeFromDock") : Commons.I18n.t("dock.keepInDock")
          onTriggered: {
            if (root.dock && menu.entry) {
              var key = String(menu.entry.id || "")
              if (typeof root.dock.setPinnedWithVpn === "function")
                root.dock.setPinnedWithVpn(key, !menu.pinned, root.launchMode)
              else
                root.dock.setPinned(key, !menu.pinned)
            }
            root.menuEntry = null
          }
        }

        MenuRow {
          text: Commons.I18n.t("dock.uninstall")
          onTriggered: root.requestUninstall(menu.entry)
        }
      }
    }
  }

  component MenuRow: Rectangle {
    id: row

    property string text: ""
    signal triggered()

    width: parent ? parent.width : 0
    height: visible ? Style.spacing.popupRowHeight : 0
    radius: Style.cornerRadius
    color: rowMouse.containsMouse ? Style.hoverFill : "transparent"

    Text {
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      textFormat: Text.PlainText
      text: row.text
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.triggered()
    }
  }
}

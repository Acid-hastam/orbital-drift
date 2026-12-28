import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// One screen's dock. Mapped only while this screen is on a workspace that has
// one, so a session with the tiled dock turned off holds no live layer surface
// and dmabuf swapchain on its tiled workspaces. Under a fullscreen window it
// stays mapped and as it was, since the compositor keeps it out of sight:
// mapping it again would bring the dock in several frames late on the way
// back to a workspace that shows it.
PanelWindow {
  id: window
  visible: window.present
  // Right-to-left languages read this window mirrored.
  Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }


  property var dock: null

  // Live desktop state for the synced dock pet (DND sleep, MPRIS music headphones, launch hop).
  property bool dndActive: false
  readonly property string quietPath: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/quiet.json"
  readonly property bool musicPlaying: {
    var list = Mpris.players ? Mpris.players.values : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].isPlaying) return true
    }
    return false
  }
  readonly property string petMood: window.dndActive ? "sleep" : (window.musicPlaying ? "music" : "idle")

  function parseQuiet(rawText) {
    try {
      var obj = JSON.parse(String(rawText || "{}"))
      window.dndActive = obj.dnd === true
    } catch (e) {
    }
  }

  FileView {
    id: quietFile
    path: window.quietPath
    watchChanges: true
    preload: true
    printErrors: false
    onLoaded: window.parseQuiet(text())
    onFileChanged: reload()
  }

  Connections {
    target: window.dock
    function onLaunchesChanged() {
      dockPet.triggerHop()
    }
  }

  readonly property string position: dock ? dock.position : "bottom"
  readonly property bool vertical: dock ? dock.vertical : false
  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property int workspaceId: workspace ? workspace.id : -1
  // The most fullscreen window on the workspace, as Hyprland counts it: 1 is
  // maximized, and 2 or 3 fullscreen.
  readonly property int fullscreenMode: currentFullscreenMode()

  function currentFullscreenMode() {
    var mode = 0
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
      var ipc = toplevel.lastIpcObject
      mode = Math.max(mode, ipc && ipc.fullscreen ? ipc.fullscreen : 0)
    }
    return mode
  }

  // Whether a fullscreen window is over the dock, worked out afresh: asked in
  // the middle of a switch of workspace, the properties above may not have
  // caught up with it yet.
  function covered() {
    return currentFullscreenMode() >= 2
  }
  readonly property bool floating: !!dock && dock.isFloating(workspaceId)
  // Whether the workspace has a window on it. One minimized to the dock waits
  // on a workspace of its own, so it does not count.
  readonly property bool occupied: {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
    }
    return false
  }
  // An auto dock is glassy once its workspace has a window, and clear on
  // the wallpaper of an empty one.
  readonly property bool glassy: !!dock && (dock.background === "glassy" || (dock.background === "auto" && occupied))
  readonly property bool present: !!dock && dock.visibility !== "off" && (floating || !!workspace)
  readonly property bool shown: present && fullscreenMode < 2
  // A hidden dock waits off screen until the pointer reaches its edge, and
  // stays while the pointer, a menu, or a drag still needs it. As it comes, the
  // dock stays out on an empty workspace, where it is the way to start
  // something, and hides once the workspace has a window. It can also be set to
  // stay out always or to hide always. A maximized window hides it either way,
  // so it can still be called up.
  readonly property bool autohide: !!dock && (dock.visibility === "hidden" || fullscreenMode === 1 || (dock.visibility === "first-app" && occupied))
  property bool revealed: false
  readonly property bool menuOpen: menuItem !== null || settingsMenu
  readonly property bool tucked: autohide && !(revealed || menuOpen || dragging || movingDock || holdOpen || insertIndex >= 0)
  readonly property bool contentShown: shown && !tucked

  readonly property int gap: Style.spacing.xs
  readonly property int iconSize: Math.round(36 * Style.fontScale)
  // Each slot includes the gap at the screen edge. These offsets keep the
  // icons and shelf inset when the extra space comes before them.
  readonly property int iconInset: Style.spacing.md
  readonly property int slotSize: iconSize + iconInset * 2
  readonly property int leftInset: position === "left" ? gap : 0
  readonly property int topInset: position === "top" ? gap : 0
  // An app that is starting pulses down to this.
  readonly property real pulseOpacity: 0.7
  // Room inward of the dock for its menus: the tallest, the apps button's,
  // has five rows.
  readonly property int popupRoom: Style.spacing.popupRowHeight * 5 + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap * 2
  // A submenu opens beside the menu, which a vertical dock needs the width for.
  // It is as wide as the widest choice any of the submenus holds, so none is
  // clipped by the window, and the window does not resize as one opens.
  readonly property int submenuRoom: Math.max(Style.space(140), Math.ceil(submenu.widestOf(false))) + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap
  // Icons pop away from the screen edge.
  readonly property int popOrigin: position === "top" ? Item.Top
    : position === "left" ? Item.Left
    : position === "right" ? Item.Right
    : Item.Bottom

  // The app being dragged along the dock, how far the pointer has taken it,
  // and the slot it would land in.
  property int dragIndex: -1
  property int dropIndex: -1
  property real dragOffset: 0
  readonly property bool dragging: dragIndex >= 0
  // Off while a drop resets the slots: they snap to where the reorder puts
  // them rather than sliding back from where they stepped aside. Set before
  // the drag state changes, so the slots never see the reset animated.
  property bool animateShifts: true
  // After a drop the slots have moved under a pointer that has not, so what
  // they think is hovered is stale until it moves again.
  property bool hoverStale: false
  property point dropPoint
  // Where an app dragged in from the app grid would land, or -1.
  property int insertIndex: -1
  // The apps button dragged toward another screen edge moves the dock there,
  // to any edge but the bar's.
  property bool movingDock: false
  // A dock that has just moved stays out a moment, auto-hide or not, so it is
  // seen to have arrived rather than vanishing as it lands.
  property bool holdOpen: false

  function holdOpenBriefly() {
    window.holdOpen = true
    holdTimer.restart()
  }

  // A move asked for here: by the drag or the Position menu. The saved
  // position lands a moment later, so the dock is held open from the request
  // and again from its arrival. A position that arrives unasked, as the saved
  // one does at startup, holds nothing open.
  property bool moveRequested: false

  function moveTo(edge) {
    window.moveRequested = true
    window.holdOpenBriefly()
    Util.execDetached("omarchy-dock position " + edge)
  }

  onPositionChanged: {
    if (!window.moveRequested) return
    window.moveRequested = false
    window.holdOpenBriefly()
  }

  Timer {
    id: holdTimer
    interval: 1000
    onTriggered: {
      window.holdOpen = false
      if (window.autohide) hideTimer.restart()
    }
  }

  // The edge the pointer is nearest while the dock is dragged, shown by the
  // outline that previews the move.
  function trackMove(point) {
    if (!window.dock) return
    window.dock.moveScreen = window.screen
    window.dock.moveLength = window.vertical ? body.height : body.width
    window.dock.moveThickness = window.slotSize
    window.dock.moveEdge = DockModel.nearestEdge(point.x, point.y, window.screen.width, window.screen.height, window.barEdge)
  }

  function endMove() {
    window.movingDock = false
    if (!window.dock) return
    window.dock.moveEdge = ""
    window.dock.moveScreen = null
  }
  // The bar's edge, which the dock keeps off. A hidden bar holds none.
  readonly property string barEdge: dock && dock.shell && dock.shell.bar && !dock.shell.bar.barHidden ? String(dock.shell.bar.position || "top") : ""

  // Where this window sits on its screen, which a point from the app grid's
  // fullscreen surface is given in: against its edge, clear of the space
  // other surfaces such as the bar reserve. Hyprland lists that space as
  // left, top, right, bottom.
  function origin() {
    var reserved = monitor && monitor.lastIpcObject && monitor.lastIpcObject.reserved ? monitor.lastIpcObject.reserved : [0, 0, 0, 0]
    var left = reserved[0] || 0, top = reserved[1] || 0, right = reserved[2] || 0, bottom = reserved[3] || 0
    var x = window.position === "right" ? screen.width - right - window.width : left
    var y = window.position === "bottom" ? screen.height - bottom - window.height : top
    return Qt.point(x, y)
  }

  // An app from the app grid lands where the pointer is, once it is over the
  // dock or close to it on the inward side.
  function moveExternalDrag(screenX, screenY) {
    var at = window.origin()
    var point = Qt.point(screenX - at.x - body.x, screenY - at.y - body.y)
    var reach = window.slotSize
    var along = window.vertical ? point.y : point.x
    var across = window.vertical ? point.x : point.y
    var length = window.vertical ? body.height : body.width
    var depth = window.vertical ? body.width : body.height
    var near = along >= -window.slotSize && along <= length + window.slotSize && across >= -reach && across <= depth + reach
    if (window.shown && window.autohide && near) window.revealed = true
    window.insertIndex = window.shown && near ? window.slotIndexAt(point) : -1
  }

  function dropExternalDrag(screenX, screenY, key) {
    window.moveExternalDrag(screenX, screenY)
    window.settleShifts()
    if (window.insertIndex >= 0 && key && window.dock) window.dock.pinAt(key, window.insertIndex)
    window.endExternalDrag()
  }

  function endExternalDrag() {
    window.insertIndex = -1
    if (window.autohide) hideTimer.restart()
  }

  // The slot a point along the dock falls before, counting from the first app,
  // which comes after the apps button.
  function slotIndexAt(point) {
    var along = window.vertical ? point.y : point.x
    var first = window.slotSize
    var count = window.dock ? window.dock.itemModel.count : 0
    return Math.max(0, Math.min(count, Math.round((along - first) / window.slotSize)))
  }
  property var menuItem: null
  property Item menuSlot: null
  // The apps button's menu: where the dock sits, the layout, and when the dock
  // is out. Each opens its choices in a submenu beside it, on hover as a menu
  // bar's do, or on a click.
  property bool settingsMenu: false
  property string openSubmenu: ""
  // Whether the submenu opens on the near side of the menu, for the rows'
  // marks to point that way.
  readonly property bool submenuBefore: submenu.x < menu.x

  onWorkspaceIdChanged: if (dock) dock.readMode(workspaceId)
  onShownChanged: {
    if (shown) return
    closeMenu()
    endMove()
    window.revealed = false
  }
  Component.onCompleted: if (dock) dock.readMode(workspaceId)

  function openMenu(item, slot) {
    window.settingsMenu = false
    window.menuItem = item
    window.menuSlot = slot
  }

  function openSettingsMenu(slot) {
    window.menuItem = null
    window.openSubmenu = ""
    window.settingsMenu = true
    window.menuSlot = slot
  }

  // The layout picked here goes to the workspace the dock is on and becomes
  // the default every workspace uses, as under Appearance > Workspace Layout.
  // Other workspaces with windows on them keep the layout they have. The
  // layout commands act on the focused workspace, so a choice on another
  // screen's dock focuses that screen first. The default is saved only when
  // it changes, as saving it reloads Hyprland, and not at all for a workspace
  // that cannot take a layout, such as a named one.
  function setLayout(mode) {
    var command = "omarchy-hyprland-workspace-layout-toggle " + mode
      + " && if [[ $(omarchy-hyprland-workspace-layout-default) != \"" + mode + "\" ]]; then omarchy-hyprland-workspace-layout-default " + mode + "; fi"
    if (window.monitor && !window.monitor.focused)
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + window.monitor.name + "\" })") + " >/dev/null && { " + command + "; }"
    Util.execDetached(command)
  }

  function settleShifts() {
    window.animateShifts = false
    Qt.callLater(function() { window.animateShifts = true })
  }

  function endDrag() {
    window.settleShifts()
    window.hoverStale = true
    window.dragIndex = -1
    window.dropIndex = -1
    window.dragOffset = 0
  }

  function closeMenu() {
    window.menuItem = null
    window.settingsMenu = false
    window.openSubmenu = ""
    window.menuSlot = null
    if (window.autohide) hideTimer.restart()
  }

  // Places the menu inward of the dock, centered on a slot.
  function popupX(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, slot.width / 2, 0).x
    if (window.position === "left") return body.x + body.width + window.gap
    if (window.position === "right") return body.x - window.gap - popup.width
    return Math.max(window.gap, Math.min(window.width - popup.width - window.gap, center - popup.width / 2))
  }

  // A submenu sits beside the menu, away from the dock, with its first row
  // level with the row that opened it, as far as the room inward of the dock
  // allows. It overlaps the menu by a border, as macOS's do, so the two share
  // one edge rather than standing a sliver apart.
  function submenuX(popup) {
    var after = menu.x + menu.width - Style.normalBorderWidth
    var before = menu.x - popup.width + Style.normalBorderWidth
    if (window.position === "left") return after
    if (window.position === "right") return before
    if (Commons.I18n.rightToLeft) return before >= window.gap ? before : after
    return after + popup.width <= window.width - window.gap ? after : before
  }

  function submenuY(row, popup) {
    if (!row) return 0
    var top = menu.y + menuColumn.y + row.y - popup.contentTopInset
    var low = window.position === "top" ? body.y + body.height + window.gap : window.gap
    var high = window.position === "bottom" ? body.y - window.gap - popup.height : window.height - popup.height - window.gap
    return Math.max(low, Math.min(high, top))
  }

  function popupY(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, 0, slot.height / 2).y
    if (window.position === "top") return body.y + body.height + window.gap
    if (window.position === "bottom") return body.y - window.gap - Style.space(14) - popup.height
    return Math.max(window.gap, Math.min(window.height - popup.height - window.gap, center - popup.height / 2))
  }

  color: "transparent"
  WlrLayershell.namespace: "omarchy-dock"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  // Kept clear of the bar's reserved edge, without reserving one of its own:
  // floating windows go where they are put.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0

  anchors {
    top: window.position !== "bottom"
    bottom: window.position !== "top"
    left: window.position !== "right"
    right: window.position !== "left"
  }

  implicitWidth: window.vertical ? window.gap + window.slotSize + window.popupRoom + window.submenuRoom : 0
  implicitHeight: window.vertical ? 0 : window.gap + window.slotSize + window.popupRoom

  mask: Region {
    item: window.contentShown ? body : null

    Region { item: window.shown && window.autohide ? edgeTrigger : null }
    Region { item: menu.visible ? menu : null }
    Region { item: submenu.visible ? submenu : null }
  }

  onAutohideChanged: window.revealed = false

  Timer {
    id: hideTimer
    // Long enough to cross a gap between the edge and the icons, no longer.
    interval: 150
    onTriggered: {
      if (!bodyHover.hovered && !edgeHover.hovered && !window.menuOpen && !window.dragging && !window.movingDock && !window.holdOpen) window.revealed = false
    }
  }

  // The zone that brings an auto-hidden dock back and keeps it out. Tucked, it
  // is a strip along the screen edge, running past both ends of the dock so a
  // pointer aimed at the last icon still lands in it. Out, it reaches around
  // the dock by half its depth, so a pointer straying just off the icons does
  // not send the dock away.
  Item {
    id: edgeTrigger

    readonly property int margin: Math.round((window.slotSize + window.gap) / 2)
    readonly property int depth: window.tucked ? (window.gap + Style.spacing.xxs) * 2 : window.gap + window.slotSize + margin
    readonly property int length: (window.vertical ? body.height : body.width) + margin * 2

    x: window.position === "left" ? 0 : window.position === "right" ? window.width - depth : body.x - margin
    y: window.position === "top" ? 0 : window.position === "bottom" ? window.height - depth : body.y - margin
    width: window.vertical ? depth : length
    height: window.vertical ? length : depth

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) window.revealed = true
        else hideTimer.restart()
      }
    }
  }

  HyprlandFocusGrab {
    active: window.menuOpen
    windows: [window]
    onCleared: window.closeMenu()
  }

  // A glassy dock stands its icons on a see-through shelf of the theme's
  // background, which Hyprland blurs behind (the dock-glassy toggle, as for a
  // glassy bar); a clear one leaves them bare on whatever is under them. An
  // auto dock goes by its workspace having a window and not by what the
  // dock is over: any choice made by that was wrong on some window.
  //
  // The shelf belongs to the dock, and slides and dims with it. It wraps the
  // icons and not the slots the icons sit in, so it is slim and stands clear
  // of the screen edge, with more room past the ends than across: equal
  // room looks tighter at the ends, where the icons' own shapes fall away.
  // Along a side it is as wide as the slots: icons are as wide as they get
  // more often than as tall, and a slim shelf pinches them.
  Rectangle {
    readonly property int inset: window.iconInset - Style.spacing.sm
    readonly property int past: Style.spacing.xxs

    id: shelf

    // The window that makes an auto dock glassy can also send the dock
    // off, and the shelf would flash onto it as it left. A dock on its way out
    // stays as it was, and has the shelf the next time it comes. Asked once
    // everything the window changes has settled, in whichever order the
    // bindings update.
    property bool on: false
    readonly property bool leaving: window.tucked && body.tuck < body.tuckTarget

    function place() {
      if (!(window.glassy && leaving)) on = window.glassy
    }

    onLeavingChanged: place()
    Component.onCompleted: place()

    Connections {
      target: window
      function onGlassyChanged() { Qt.callLater(shelf.place) }
    }

    visible: window.present && body.tuck < window.slotSize + window.gap
    opacity: body.opacity
    color: Util.alpha(Commons.Color.bar.background, 0.94)
    radius: 0
    border.width: 2
    border.color: Commons.Color.muted
    x: window.vertical ? body.x + window.leftInset : body.x - past
    y: window.vertical ? body.y - past : body.y + window.topInset + inset
    width: window.vertical ? window.slotSize : body.width + past * 2
    height: window.vertical ? body.height + past * 2 : window.slotSize - inset * 2

    // Gold pixel top/inner accent bar on the dock shelf.
    Rectangle {
      anchors.top: parent.top
      anchors.left: parent.left
      width: window.vertical ? 2 : parent.width
      height: window.vertical ? parent.height : 2
      color: Commons.Color.accent
    }

    // Living synced pixel space-cat/bot patrolling the top gold dock rail:
    //   - sleep (DND ON): rests flat on a pixel pillow, closed lavender eyes, floating golden z
    //   - music (MPRIS playing): glowing cyan headphones, rhythmic beat bob, floating cyan ♪
    //   - idle (normal): happy walking cyan-eyed pixel pet
    //   - app launch: playful upward hop
    Item {
      id: dockPet
      visible: !window.vertical && shelf.visible && parent.width > 64
      property real petX: 12
      property int dir: 1
      property int stepFrame: 0
      property bool blinking: false
      property real hopOffset: 0
      property real beatBob: 0
      property real floatZ1: 0
      property real floatZ2: 0
      property real floatNote: 0
      property real breathOffset: 0

      readonly property bool sleeping: window.petMood === "sleep"
      readonly property bool vibing: window.petMood === "music"

      function triggerHop() {
        if (!visible || Style.reduceMotion) return
        hopAnim.restart()
      }

      x: Math.round(petX)
      y: -14 - Math.round(hopOffset) - Math.round(vibing ? beatBob : 0) + (sleeping ? 0 : (stepFrame === 0 ? 0 : 1))
      width: 16
      height: 14
      z: 10

      Timer {
        interval: dockPet.vibing ? 240 : 280
        repeat: true
        running: dockPet.visible && !dockPet.sleeping && !Style.reduceMotion
        onTriggered: {
          dockPet.stepFrame = (dockPet.stepFrame + 1) % 2
          dockPet.blinking = (Math.floor(Date.now() / 400) % 9 === 0)
          var maxX = Math.max(12, shelf.width - 28)
          var step = dockPet.vibing ? 2 : 4
          var nextX = dockPet.petX + dockPet.dir * step
          if (nextX >= maxX) {
            dockPet.petX = maxX
            dockPet.dir = -1
          } else if (nextX <= 8) {
            dockPet.petX = 8
            dockPet.dir = 1
          } else {
            dockPet.petX = nextX
          }
        }
      }

      SequentialAnimation {
        id: hopAnim
        NumberAnimation { target: dockPet; property: "hopOffset"; from: 0; to: 11; duration: 135; easing.type: Easing.OutQuad }
        NumberAnimation { target: dockPet; property: "hopOffset"; from: 11; to: 0; duration: 145; easing.type: Easing.InQuad }
        NumberAnimation { target: dockPet; property: "hopOffset"; from: 0; to: 4; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: dockPet; property: "hopOffset"; from: 4; to: 0; duration: 95; easing.type: Easing.InQuad }
      }

      // Music groove bob
      SequentialAnimation {
        running: dockPet.visible && dockPet.vibing && !Style.reduceMotion
        loops: Animation.Infinite
        onRunningChanged: if (!running) dockPet.beatBob = 0
        NumberAnimation { target: dockPet; property: "beatBob"; from: 0; to: 2.5; duration: 210; easing.type: Easing.OutCubic }
        NumberAnimation { target: dockPet; property: "beatBob"; from: 2.5; to: 0; duration: 210; easing.type: Easing.InCubic }
      }

      // Gentle breathing while asleep
      SequentialAnimation {
        running: dockPet.visible && dockPet.sleeping && !Style.reduceMotion
        loops: Animation.Infinite
        onRunningChanged: if (!running) dockPet.breathOffset = 0
        NumberAnimation { target: dockPet; property: "breathOffset"; from: 0; to: 1; duration: 1200; easing.type: Easing.InOutSine }
        NumberAnimation { target: dockPet; property: "breathOffset"; from: 1; to: 0; duration: 1200; easing.type: Easing.InOutSine }
      }

      // Floating golden z / Z cycle when DND is ON
      NumberAnimation {
        running: dockPet.visible && dockPet.sleeping && !Style.reduceMotion
        loops: Animation.Infinite
        target: dockPet; property: "floatZ1"; from: 0; to: 1; duration: 1800
      }
      NumberAnimation {
        running: dockPet.visible && dockPet.sleeping && !Style.reduceMotion
        loops: Animation.Infinite
        target: dockPet; property: "floatZ2"; from: 0; to: 1; duration: 1800
      }

      // Floating cyan ♪ cycle when music is playing
      NumberAnimation {
        running: dockPet.visible && dockPet.vibing && !Style.reduceMotion
        loops: Animation.Infinite
        target: dockPet; property: "floatNote"; from: 0; to: 1; duration: 1500
      }

      // ---- Floating symbols above head (with 1px dark drop shadow for crisp readability over any wallpaper) ----
      Item {
        visible: dockPet.sleeping
        x: 12 + Math.round(dockPet.floatZ1 * 4)
        y: -5 - Math.round(dockPet.floatZ1 * 12)
        opacity: Style.reduceMotion ? 1.0 : (dockPet.floatZ1 < 0.2 ? dockPet.floatZ1 * 5 : (dockPet.floatZ1 > 0.72 ? (1 - dockPet.floatZ1) / 0.28 : 1.0))
        Text {
          x: 1; y: 1
          textFormat: Text.PlainText
          text: "z"
          color: "#060812"
          font.family: Style.font.menuFamily
          font.pixelSize: 10
          font.bold: true
          renderType: Text.QtRendering
        }
        Text {
          textFormat: Text.PlainText
          text: "z"
          color: "#ffe4a3"
          font.family: Style.font.menuFamily
          font.pixelSize: 10
          font.bold: true
          renderType: Text.QtRendering
        }
      }
      Item {
        visible: dockPet.sleeping
        x: 18 + Math.round(((dockPet.floatZ2 + 0.5) % 1) * 5)
        y: -9 - Math.round(((dockPet.floatZ2 + 0.5) % 1) * 14)
        opacity: {
          if (Style.reduceMotion) return 0.92
          var t = (dockPet.floatZ2 + 0.5) % 1
          return t < 0.2 ? t * 5 : (t > 0.72 ? (1 - t) / 0.28 : 1.0)
        }
        Text {
          x: 1; y: 1
          textFormat: Text.PlainText
          text: "Z"
          color: "#060812"
          font.family: Style.font.menuFamily
          font.pixelSize: 11
          font.bold: true
          renderType: Text.QtRendering
        }
        Text {
          textFormat: Text.PlainText
          text: "Z"
          color: "#f0be67"
          font.family: Style.font.menuFamily
          font.pixelSize: 11
          font.bold: true
          renderType: Text.QtRendering
        }
      }
      Item {
        visible: dockPet.vibing
        x: 16 + Math.round(Math.sin(dockPet.floatNote * Math.PI * 2) * 3)
        y: -7 - Math.round(dockPet.floatNote * 13)
        opacity: Style.reduceMotion ? 1.0 : (dockPet.floatNote < 0.18 ? dockPet.floatNote / 0.18 : (dockPet.floatNote > 0.72 ? (1 - dockPet.floatNote) / 0.28 : 1.0))
        Text {
          x: 1; y: 1
          textFormat: Text.PlainText
          text: "\u266A"
          color: "#060812"
          font.family: Style.font.menuFamily
          font.pixelSize: 11
          font.bold: true
          renderType: Text.QtRendering
        }
        Text {
          textFormat: Text.PlainText
          text: "\u266A"
          color: "#5ce1e6"
          font.family: Style.font.menuFamily
          font.pixelSize: 11
          font.bold: true
          renderType: Text.QtRendering
        }
      }

      // ---- Sleeping state (DND ON): tiny pillow + tucked body + lavender closed eyes ----
      Item {
        anchors.fill: parent
        visible: dockPet.sleeping

        // Pixel pillow resting flush on the top gold rail
        Rectangle { x: -3; y: 10; width: 22; height: 4; color: "#6f7ba8" }
        Rectangle { x: -2; y: 10; width: 20; height: 1; color: "#dfe6fa" }
        Rectangle { x: -3; y: 13; width: 22; height: 1; color: "#28305c" }

        // Tucked tail
        Rectangle { x: -2; y: 8; width: 3; height: 2; color: Commons.Color.accent }
        // Ears (lowered for nap)
        Rectangle { x: 1; y: 4 - Math.round(dockPet.breathOffset * 0.5); width: 3; height: 2; color: Commons.Color.accent }
        Rectangle { x: 12; y: 4 - Math.round(dockPet.breathOffset * 0.5); width: 3; height: 2; color: Commons.Color.accent }
        // Flattened sleeping head/body loaf
        Rectangle { x: 0; y: 6 - Math.round(dockPet.breathOffset); width: 16; height: 6 + Math.round(dockPet.breathOffset); color: Commons.Color.accent }
        Rectangle { x: 0; y: 6 - Math.round(dockPet.breathOffset); width: 16; height: 1; color: "#ffe4a3" }
        // Dark visor
        Rectangle { x: 2; y: 8 - Math.round(dockPet.breathOffset); width: 12; height: 3; color: "#060812" }
        // Closed lavender dash eyes (- -)
        Rectangle { x: 4; y: 9 - Math.round(dockPet.breathOffset); width: 3; height: 1; color: "#b38cd9" }
        Rectangle { x: 9; y: 9 - Math.round(dockPet.breathOffset); width: 3; height: 1; color: "#b38cd9" }
      }

      // ---- Upright state (Idle & Music): walking cat + optional cyan headphones ----
      Item {
        anchors.fill: parent
        visible: !dockPet.sleeping

        // Tail (clears headphone earcups when music is playing)
        Rectangle {
          x: dockPet.dir > 0 ? (dockPet.vibing ? -5 : -3) : (dockPet.vibing ? 18 : 16)
          y: 6 + dockPet.stepFrame
          width: 3
          height: 2
          color: Commons.Color.accent
        }
        // Ears
        Rectangle { x: 1; y: 0; width: 3; height: 3; color: Commons.Color.accent }
        Rectangle { x: 12; y: 0; width: 3; height: 3; color: Commons.Color.accent }
        // Head / helmet
        Rectangle { x: 1; y: 3; width: 14; height: 9; color: Commons.Color.accent }
        Rectangle { x: 1; y: 3; width: 14; height: 1; color: "#ffe4a3" }
        // Dark visor
        Rectangle { x: 3; y: 5; width: 10; height: 5; color: "#060812" }
        // Glowing cyan blinking eyes
        Rectangle {
          x: dockPet.dir > 0 ? 6 : 4
          y: dockPet.blinking ? 7 : 6
          width: 2
          height: dockPet.blinking ? 1 : 2
          color: dockPet.vibing ? "#91f2f5" : Commons.Color.notifications.countdown
        }
        Rectangle {
          x: dockPet.dir > 0 ? 10 : 8
          y: dockPet.blinking ? 7 : 6
          width: 2
          height: dockPet.blinking ? 1 : 2
          color: dockPet.vibing ? "#91f2f5" : Commons.Color.notifications.countdown
        }
        // Glowing cyan pixel headphones overlay when music is playing!
        Item {
          anchors.fill: parent
          visible: dockPet.vibing
          // Top headband arch
          Rectangle { x: 0; y: -1; width: 16; height: 2; color: "#5ce1e6" }
          Rectangle { x: 4; y: -1; width: 8; height: 1; color: "#d6faff" }
          Rectangle { x: -1; y: 0; width: 2; height: 5; color: "#5ce1e6" }
          Rectangle { x: 15; y: 0; width: 2; height: 5; color: "#5ce1e6" }
          // Left & right earcups
          Rectangle { x: -2; y: 4; width: 3; height: 6; color: "#5ce1e6" }
          Rectangle { x: -1; y: 5; width: 1; height: 4; color: "#060812" }
          Rectangle { x: 15; y: 4; width: 3; height: 6; color: "#5ce1e6" }
          Rectangle { x: 16; y: 5; width: 1; height: 4; color: "#060812" }
        }
        // Walking rust-orange feet
        Rectangle {
          x: 3 + (dockPet.stepFrame === 0 ? 0 : 1)
          y: 12
          width: 3
          height: 2
          color: "#e08456"
        }
        Rectangle {
          x: 10 - (dockPet.stepFrame === 0 ? 0 : 1)
          y: 12
          width: 3
          height: 2
          color: "#e08456"
        }
      }
    }
  }

  Item {
    id: body

    // Dimmed while the dock is being dragged to another edge.
    opacity: window.movingDock ? 0.45 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    // The strip keeps its order in every language, like the bar: drags and
    // drops reckon slots along x from the first app. Only the menu mirrors.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    width: slots.implicitWidth
    height: slots.implicitHeight
    // How far the dock is tucked past its edge. Auto-hide slides it, but only
    // on the workspace it was already out on: a dock that was not shown, or
    // one arriving with a switch of workspace, is where it belongs at once.
    // Switching happens all day, and a dock sliding off as the windows come
    // in says nothing about where either went.
    readonly property real tuckTarget: window.tucked ? window.slotSize + window.gap : 0
    property real tuck: 0
    // The workspace the dock has been placed on. It follows a switch only
    // once everything the switch changes has settled, so whatever comes of
    // the switch finds the two apart, in whichever order the bindings update.
    property int tuckWorkspace: -1

    // Under a fullscreen window the dock is out of sight and stays where it
    // was on the workspace before. The compositor brings a layer it hid back
    // as last drawn, some frames before the shell can draw it again, and the
    // workspace gone back to is most often the one just left: tucked here, the
    // wallpaper would stand without its dock for those frames.
    function placeTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      if (window.present && tuckWorkspace === window.workspaceId) {
        tuckMotion.to = tuckTarget
        tuckMotion.start()
      } else {
        tuck = tuckTarget
      }
    }

    function catchUpTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      tuck = tuckTarget
    }

    function settleWorkspace() {
      tuckWorkspace = window.workspaceId
    }

    onTuckTargetChanged: placeTuck()
    Component.onCompleted: {
      settleWorkspace()
      tuck = tuckTarget
    }

    Connections {
      target: window
      function onWorkspaceIdChanged() { Qt.callLater(body.settleWorkspace) }
      function onShownChanged() { body.catchUpTuck() }
    }

    // Tucking away is quicker than coming back, though not so quick that the
    // dock seems to vanish rather than slide off. A gentler curve than
    // Style.easeOut, which crosses the short slide in a frame or two.
    NumberAnimation {
      id: tuckMotion
      target: body
      property: "tuck"
      duration: Style.duration(tuckMotion.to > 0 ? 156 : 180)
      easing.type: Easing.OutCubic
    }

    x: window.position === "left" ? -tuck
      : window.position === "right" ? window.width - width + tuck
      : Math.round((window.width - width) / 2)
    y: window.position === "top" ? -tuck
      : window.position === "bottom" ? window.height - height + tuck
      : Math.round((window.height - height) / 2)

    HoverHandler {
      id: bodyHover
      onHoveredChanged: if (!hovered && window.autohide) hideTimer.restart()
      // Only a real move clears it: the release itself reports the pointer too.
      onPointChanged: {
        if (!window.hoverStale || window.dragging) return
        var at = point.position
        if (Math.hypot(at.x - window.dropPoint.x, at.y - window.dropPoint.y) > Style.space(4)) window.hoverStale = false
      }
    }

    Grid {
      id: slots
      anchors.centerIn: parent
      columns: window.vertical ? 1 : appRepeater.count + 1

      AppsSlot {}

      Repeater {
        id: appRepeater
        model: window.dock ? window.dock.itemModel : null

        delegate: AppSlot {}
      }
    }
  }

  component Slot: Item {
    id: slot

    // Only the dragged icon is lifted while a drag is on; none of the others
    // pop as it passes over them.
    property bool hovered: mouse.containsMouse && !window.hoverStale && !window.dragging
    property bool pressed: mouse.pressed
    property alias mouse: mouse

    width: window.slotSize + (window.vertical ? window.gap : 0)
    height: window.slotSize + (window.vertical ? 0 : window.gap)

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    }
  }

  component AppsSlot: Slot {
    id: appsSlot

    property real displayedShift: window.insertIndex >= 0 ? -window.slotSize / 2 : 0
    property point pressPoint
    property bool dragged: false

    mouse.cursorShape: window.movingDock ? Qt.ClosedHandCursor : Qt.PointingHandCursor

    // Where the pointer is on the screen, which the dock's edge is chosen by.
    function screenPoint(event) {
      var at = window.origin()
      var point = appsSlot.mapToItem(window.contentItem, event.x, event.y)
      return Qt.point(at.x + point.x, at.y + point.y)
    }

    // Only the left button drags; another pressed meanwhile is no part of it.
    // A drag dropped away from the button is followed by no click to clear
    // its mark, so any press outside a drag starts clean.
    mouse.onPressed: function(event) {
      if (!window.movingDock) appsSlot.dragged = false
      if (event.button === Qt.LeftButton) appsSlot.pressPoint = Qt.point(event.x, event.y)
    }

    // Past a short way from where it was pressed, the press is a move of the
    // whole dock rather than a click. From then on the dock dims and an
    // outline shows the edge it would land on.
    mouse.onPositionChanged: function(event) {
      if (!(appsSlot.mouse.pressedButtons & Qt.LeftButton)) return
      if (!window.movingDock) {
        if (Math.hypot(event.x - appsSlot.pressPoint.x, event.y - appsSlot.pressPoint.y) < Style.space(6)) return
        window.closeMenu()
        appsSlot.dragged = true
        window.movingDock = true
      }
      window.trackMove(appsSlot.screenPoint(event))
    }

    mouse.onReleased: function(event) {
      if (!window.movingDock || event.button !== Qt.LeftButton) return
      window.trackMove(appsSlot.screenPoint(event))
      var edge = window.dock ? window.dock.moveEdge : ""
      window.endMove()
      if (edge && edge !== window.position) window.moveTo(edge)
      else if (window.autohide) hideTimer.restart()
    }

    mouse.onCanceled: {
      window.endMove()
      if (window.autohide) hideTimer.restart()
    }

    Behavior on displayedShift {
      enabled: window.animateShifts
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    transform: Translate {
      x: window.vertical ? 0 : appsSlot.displayedShift
      y: window.vertical ? appsSlot.displayedShift : 0
    }

    mouse.onClicked: function(event) {
      // A drag ends in a release over the button, which is not a click on it.
      if (appsSlot.dragged) {
        appsSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openSettingsMenu(appsSlot)
        return
      }
      window.closeMenu()
      if (window.dock) window.dock.openApps()
    }

    // Arcade Cartridge Pad launcher button (exact integer pixel layout inside 36x36).
    // Inset to 30x30 with center-origin hover scale so it never overlaps the top gold shelf rail.
    Item {
      id: cartridgeIcon
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      scale: appsSlot.hovered ? 1.06 : 1
      transformOrigin: Item.Center

      property int ledPhase: 0
      readonly property bool animating: appsSlot.hovered && shelf.visible && !Style.reduceMotion
      readonly property real s: width / 36

      function px(v) { return Math.round(v * s) }

      function waveColor(idleHex, activeA, activeB, offset) {
        if (!animating) return idleHex
        return ((ledPhase + offset) % 2 === 0) ? activeA : activeB
      }

      Behavior on scale {
        NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
      }

      Connections {
        target: appsSlot
        function onHoveredChanged() {
          if (!appsSlot.hovered) cartridgeIcon.ledPhase = 0
        }
      }

      Timer {
        interval: 220
        repeat: true
        running: cartridgeIcon.animating
        onTriggered: cartridgeIcon.ledPhase = (cartridgeIcon.ledPhase + 1) % 4
      }

      // Outer crisp dark border (30x30 centered in 36x36)
      Rectangle {
        x: cartridgeIcon.px(3)
        y: cartridgeIcon.px(3)
        width: cartridgeIcon.px(30)
        height: cartridgeIcon.px(30)
        radius: 0
        color: "#060812"
      }

      // Top gold cartridge rail + cyan notch
      Rectangle {
        x: cartridgeIcon.px(5)
        y: cartridgeIcon.px(5)
        width: cartridgeIcon.px(26)
        height: cartridgeIcon.px(3)
        radius: 0
        color: Commons.Color.accent
      }
      Rectangle {
        x: cartridgeIcon.px(8)
        y: cartridgeIcon.px(5)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(3)
        radius: 0
        color: "#5ce1e6"
      }

      // Cartridge body
      Rectangle {
        x: cartridgeIcon.px(5)
        y: cartridgeIcon.px(8)
        width: cartridgeIcon.px(26)
        height: cartridgeIcon.px(20)
        radius: 0
        color: "#1a2042"
      }

      // Lower shadow bezel
      Rectangle {
        x: cartridgeIcon.px(5)
        y: cartridgeIcon.px(28)
        width: cartridgeIcon.px(26)
        height: cartridgeIcon.px(3)
        radius: 0
        color: "#0e1226"
      }

      // LED row 1 (6x6 pads, 2px gaps)
      Rectangle {
        x: cartridgeIcon.px(7)
        y: cartridgeIcon.px(10)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(6)
        radius: 0
        color: cartridgeIcon.waveColor("#5ce1e6", "#5ce1e6", "#f0be67", 0)
      }
      Rectangle {
        x: cartridgeIcon.px(15)
        y: cartridgeIcon.px(10)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(6)
        radius: 0
        color: cartridgeIcon.waveColor("#3b467a", "#3b467a", "#5ce1e6", 2)
      }
      Rectangle {
        x: cartridgeIcon.px(23)
        y: cartridgeIcon.px(10)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(6)
        radius: 0
        color: cartridgeIcon.waveColor("#f0be67", "#f0be67", "#6fd6a7", 1)
      }

      // LED row 2 (6x6 pads, 2px gaps)
      Rectangle {
        x: cartridgeIcon.px(7)
        y: cartridgeIcon.px(18)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(6)
        radius: 0
        color: cartridgeIcon.waveColor("#3b467a", "#3b467a", "#5ce1e6", 2)
      }
      Rectangle {
        x: cartridgeIcon.px(15)
        y: cartridgeIcon.px(18)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(6)
        radius: 0
        color: cartridgeIcon.waveColor(Commons.Color.bar.text, "#5ce1e6", "#f0be67", 0)
      }
      Rectangle {
        x: cartridgeIcon.px(23)
        y: cartridgeIcon.px(18)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(6)
        radius: 0
        color: cartridgeIcon.waveColor("#3b467a", "#f0be67", "#6fd6a7", 1)
      }

      // Bottom status pips (6x2)
      Rectangle {
        x: cartridgeIcon.px(7)
        y: cartridgeIcon.px(26)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(2)
        radius: 0
        color: Commons.Color.accent
      }
      Rectangle {
        x: cartridgeIcon.px(15)
        y: cartridgeIcon.px(26)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(2)
        radius: 0
        color: "#5ce1e6"
      }
      Rectangle {
        x: cartridgeIcon.px(23)
        y: cartridgeIcon.px(26)
        width: cartridgeIcon.px(6)
        height: cartridgeIcon.px(2)
        radius: 0
        color: "#6fd6a7"
      }
    }
  }

  component AppSlot: Slot {
    id: appSlot

    required property int index
    required property string key
    readonly property var modelData: window.dock ? window.dock.itemFor(key) : null
    readonly property bool launching: !!window.dock && window.dock.isLaunching(key)
    readonly property bool lifted: window.dragIndex === index
    property point pressPoint
    property bool dragged: false
    property real pulse: 1

    // Slots between where the dragged app was and where it would land step
    // aside to make room; the dragged one follows the pointer.
    readonly property real shift: window.insertIndex >= 0 ? (index >= window.insertIndex ? 1 : -1) * window.slotSize / 2
      : !window.dragging ? 0
      : lifted ? window.dragOffset
      : (window.dragIndex < index && index <= window.dropIndex) ? -window.slotSize
      : (window.dropIndex <= index && index < window.dragIndex) ? window.slotSize
      : 0
    property real displayedShift: shift

    // Only while dragging: once the drop reorders the slots, they are already
    // where they were shown.
    Behavior on displayedShift {
      enabled: window.animateShifts && ((window.dragging && !appSlot.lifted) || window.insertIndex >= 0)
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    z: lifted ? 1 : 0

    // The slot, and the pointer handling in it, stays where it is; only the
    // icon moves. Reading the pointer through a slot that moves with it would
    // feed each move back into the next.
    function bodyPoint(event) {
      return appSlot.mapToItem(body, event.x, event.y)
    }

    mouse.onPressed: function(event) {
      appSlot.dragged = false
      if (event.button === Qt.LeftButton) appSlot.pressPoint = appSlot.bodyPoint(event)
    }

    mouse.onPositionChanged: function(event) {
      if (!(appSlot.mouse.pressedButtons & Qt.LeftButton)) return
      var point = appSlot.bodyPoint(event)
      var delta = window.vertical ? point.y - appSlot.pressPoint.y : point.x - appSlot.pressPoint.x
      // A press that wanders is a drag in the making, not a click.
      if (Math.hypot(point.x - appSlot.pressPoint.x, point.y - appSlot.pressPoint.y) > Style.space(4)) appSlot.dragged = true
      if (!window.dragging) {
        if (Math.abs(delta) < Style.space(6)) return
        window.closeMenu()
        // The landing slot first: with the dragged slot set and no landing
        // slot yet, every slot before it would count as in between and step
        // aside for a moment.
        window.dropIndex = appSlot.index
        window.dragIndex = appSlot.index
      }
      if (!appSlot.lifted) return
      window.dragOffset = delta
      window.dropIndex = DockModel.dropIndex(appSlot.index, delta, window.slotSize, appRepeater.count)
    }

    mouse.onReleased: function(event) {
      if (!appSlot.lifted) return
      window.dropPoint = appSlot.mapToItem(body, event.x, event.y)
      var from = window.dragIndex
      var to = window.dropIndex
      appSlot.dragged = true
      window.endDrag()
      window.dock.moveItem(from, to)
    }

    mouse.onCanceled: if (appSlot.lifted) window.endDrag()

    mouse.onClicked: function(event) {
      // A drag ends in a release over the app, which is not a click on it.
      if (appSlot.dragged) {
        appSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openMenu(appSlot.modelData, appSlot)
        return
      }
      window.closeMenu()
      dockPet.triggerHop()
      if (event.button === Qt.MiddleButton) window.dock.launch(appSlot.modelData)
      else window.dock.activate(appSlot.modelData)
    }

    // Apps are drawn in full, running or not, and one that is starting pulses.
    AppIcon {
      x: window.leftInset + window.iconInset
      y: window.topInset + window.iconInset
      width: window.iconSize
      height: window.iconSize
      source: window.dock && appSlot.modelData ? window.dock.iconFor(appSlot.modelData) : ""
      opacity: appSlot.launching ? appSlot.pulse : 1
      transform: Translate {
        x: window.vertical ? 0 : appSlot.displayedShift
        y: window.vertical ? appSlot.displayedShift : 0
      }
      scale: appSlot.lifted || appSlot.hovered ? 1.15 : 1
      transformOrigin: window.popOrigin

      Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    // With animations off it holds still rather than spinning through
    // zero-length steps.
    SequentialAnimation {
      running: appSlot.launching && !Style.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) appSlot.pulse = 1

      NumberAnimation { target: appSlot; property: "pulse"; from: 1; to: window.pulseOpacity; duration: Style.duration(500); easing.type: Easing.InOutSine }
      NumberAnimation { target: appSlot; property: "pulse"; to: 1; duration: Style.duration(500); easing.type: Easing.InOutSine }
    }
  }

  // A theme switch redraws Omarchy's app icons. The icon on screen stays until
  // its successor has loaded, rather than blanking while it loads, and the new
  // one fades in over it like the bar's palette.
  component AppIcon: Item {
    id: appIcon

    property url source

    function reveal() {
      if (current.status !== Image.Loading && previous.source.toString() !== "") fadeIn.restart()
    }

    onSourceChanged: {
      fadeIn.stop()
      // Set while the current image still holds it, so it comes from the
      // cache. One still loading leaves the icon on screen where it is.
      if (current.status === Image.Ready) previous.source = current.source
      current.opacity = previous.source.toString() !== "" ? 0 : 1
      current.source = appIcon.source
      appIcon.reveal()
    }
    Component.onCompleted: current.source = appIcon.source

    Image {
      id: previous
      anchors.fill: parent
      sourceSize: current.sourceSize
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: false
      mipmap: false
    }

    Image {
      id: current
      anchors.fill: parent
      sourceSize: Qt.size(window.iconSize * 2, window.iconSize * 2)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: false
      mipmap: false
      onStatusChanged: appIcon.reveal()
    }

    NumberAnimation {
      id: fadeIn
      target: current
      property: "opacity"
      to: 1
      duration: Style.duration(250)
      easing.type: Easing.OutCubic
      onFinished: previous.source = ""
    }
  }

  BorderSurface {
    id: menu

    readonly property var item: window.menuItem
    readonly property bool hasEntry: !!item && !!window.dock && !!window.dock.entryFor(item)
    readonly property bool running: !!item && item.windows.length > 0

    visible: window.contentShown && (!!item || window.settingsMenu)
    width: window.settingsMenu
      ? Math.max(Style.space(156), menuColumn.implicitWidth) + padding * 2
      : Style.space(226)
    height: (window.settingsMenu ? menuColumn.implicitHeight : arcadeAppMenu.implicitHeight) + padding * 2
    x: window.popupX(window.menuSlot, menu)
    y: window.popupY(window.menuSlot, menu)
    radius: 0
    color: "#0a0c1a"
    borderSpec: Border.flat("#f0be67", 2)
    padding: Style.spacing.sm

    // D1 · Arcade Tile Grid right-click menu for pinned/running apps
    Column {
      id: arcadeAppMenu
      visible: !window.settingsMenu && menu.hasEntry
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset
      spacing: Style.space(6)

      readonly property var appEntry: (menu.item && window.dock) ? window.dock.entryFor(menu.item) : null
      readonly property string appLabel: appEntry && appEntry.name
        ? String(appEntry.name).toUpperCase().slice(0, 18)
        : (menu.item && menu.item.key ? String(menu.item.key).toUpperCase().slice(0, 18) : "APP")
      readonly property bool isPinned: !!menu.item && !!menu.item.pinned
      readonly property string vpnMode: (menu.item && window.dock) ? window.dock.vpnModeForPin(menu.item.key) : ""
      readonly property int tileGap: Style.space(5)
      readonly property int halfW: Math.floor((width - tileGap) / 2)

      Item {
        width: parent.width
        height: Style.space(18)

        Text {
          anchors.left: parent.left
          anchors.right: dockBadge.left
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: "◆ " + arcadeAppMenu.appLabel
          color: "#f0be67"
          font.family: Style.font.family
          font.pixelSize: Math.max(10, Style.font.caption)
          font.bold: true
          font.letterSpacing: 1
        }

        Rectangle {
          id: dockBadge
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: dockBadgeTxt.implicitWidth + 8
          height: Style.space(14)
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: menu.running ? "#6fd6a7" : "#28305c"
          Text {
            id: dockBadgeTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: menu.running ? "RUN" : "PIN"
            color: menu.running ? "#6fd6a7" : "#6f7ba8"
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption - 1)
            font.bold: true
          }
        }
      }

      Rectangle { width: parent.width; height: 2; color: "#f0be67" }

      // Row 1: Launch (+ NEW when running) + Pin / Unpin
      Row {
        width: parent.width
        spacing: arcadeAppMenu.tileGap

        Rectangle {
          visible: menu.running
          width: arcadeAppMenu.halfW
          height: Style.space(30)
          radius: 0
          color: newTileMA.containsMouse ? "#5ce1e6" : "#0e1226"
          border.width: 1
          border.color: "#5ce1e6"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "+ NEW"
            color: newTileMA.containsMouse ? "#060812" : "#5ce1e6"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          MouseArea {
            id: newTileMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: { window.dock.launch(menu.item); window.closeMenu() }
          }
        }

        Rectangle {
          width: menu.running ? (arcadeAppMenu.width - arcadeAppMenu.halfW - arcadeAppMenu.tileGap) : arcadeAppMenu.width
          height: Style.space(30)
          radius: 0
          color: pinTileMA.containsMouse ? "#f0be67" : "#0e1226"
          border.width: 1
          border.color: "#f0be67"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: arcadeAppMenu.isPinned ? "× UNPIN" : "+ PIN"
            color: pinTileMA.containsMouse ? "#060812" : "#f0be67"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          MouseArea {
            id: pinTileMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: { window.dock.setPinned(menu.item.key, !menu.item.pinned); window.closeMenu() }
          }
        }
      }

      // Row 2: VPN pinning toggles (always side-by-side inside the box)
      Row {
        visible: arcadeAppMenu.isPinned
        width: parent.width
        spacing: arcadeAppMenu.tileGap

        Rectangle {
          width: arcadeAppMenu.halfW
          height: Style.space(30)
          radius: 0
          readonly property bool activeDe: arcadeAppMenu.vpnMode === "vpn-de"
          color: deTileMA.containsMouse || activeDe ? "#6fd6a7" : "#0e1226"
          border.width: 1
          border.color: deTileMA.containsMouse || activeDe ? "#6fd6a7" : "#28305c"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: parent.activeDe ? "■ DE VPN" : "DE VPN"
            color: deTileMA.containsMouse || parent.activeDe ? "#060812" : "#6fd6a7"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          MouseArea {
            id: deTileMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (menu.item && window.dock) {
                var next = window.dock.vpnModeForPin(menu.item.key) === "vpn-de" ? "" : "vpn-de"
                window.dock.setVpnPinned(menu.item.key, next)
              }
              window.closeMenu()
            }
          }
        }

        Rectangle {
          width: arcadeAppMenu.width - arcadeAppMenu.halfW - arcadeAppMenu.tileGap
          height: Style.space(30)
          radius: 0
          readonly property bool activeTr: arcadeAppMenu.vpnMode === "vpn-tr"
          color: trTileMA.containsMouse || activeTr ? "#5ce1e6" : "#0e1226"
          border.width: 1
          border.color: trTileMA.containsMouse || activeTr ? "#5ce1e6" : "#28305c"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: parent.activeTr ? "■ TR VPN" : "TR VPN"
            color: trTileMA.containsMouse || parent.activeTr ? "#060812" : "#91a0c9"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          MouseArea {
            id: trTileMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (menu.item && window.dock) {
                var next = window.dock.vpnModeForPin(menu.item.key) === "vpn-tr" ? "" : "vpn-tr"
                window.dock.setVpnPinned(menu.item.key, next)
              }
              window.closeMenu()
            }
          }
        }
      }

      Rectangle {
        visible: menu.running
        width: parent.width
        height: Style.space(28)
        radius: 0
        color: quitTileMA.containsMouse ? "#e06c75" : "#0e1226"
        border.width: 1
        border.color: "#e06c75"
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "■ QUIT APP"
          color: quitTileMA.containsMouse ? "#060812" : "#e06c75"
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
        MouseArea {
          id: quitTileMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: { window.dock.quit(menu.item); window.closeMenu() }
        }
      }
    }

    // Settings menu (cartridge right-click)
    Column {
      id: menuColumn
      visible: window.settingsMenu
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset

      PopupMenuRow {
        id: positionRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.position")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "position"
        onHoveredChanged: if (hovered) window.openSubmenu = "position"
        onTriggered: window.openSubmenu = "position"
      }

      PopupMenuRow {
        id: layoutRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.layout")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "layout"
        onHoveredChanged: if (hovered) window.openSubmenu = "layout"
        onTriggered: window.openSubmenu = "layout"
      }

      PopupMenuRow {
        id: visibilityRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.visibility")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "visibility"
        onHoveredChanged: if (hovered) window.openSubmenu = "visibility"
        onTriggered: window.openSubmenu = "visibility"
      }

      PopupMenuRow {
        id: backgroundRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.background")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "background"
        onHoveredChanged: if (hovered) window.openSubmenu = "background"
        onTriggered: window.openSubmenu = "background"
      }
    }
  }

  BorderSurface {
    id: submenu

    // Wide enough for its longest choice with its tick, which a translation
    // can make longer than any in English: of the choices showing, or of every
    // submenu's.
    function widestOf(showing) {
      var width = 0
      for (var i = 0; i < submenuColumn.children.length; i++) {
        var choice = submenuColumn.children[i]
        if ((choice.visible || !showing) && choice.contentWidth > width) width = choice.contentWidth
      }
      return width
    }
    readonly property Item row: window.openSubmenu === "position" ? positionRow
      : window.openSubmenu === "layout" ? layoutRow
      : window.openSubmenu === "visibility" ? visibilityRow
      : window.openSubmenu === "background" ? backgroundRow
      : null

    visible: menu.visible && window.settingsMenu && !!row
    width: Math.max(Style.space(140), Math.ceil(widestOf(true))) + padding * 2
    height: submenuColumn.implicitHeight + padding * 2
    x: window.submenuX(submenu)
    y: window.submenuY(row, submenu)
    radius: 0
    color: "#0a0c1a"
    borderSpec: Border.flat("#f0be67", 2)
    padding: Style.spacing.sm

    Column {
      id: submenuColumn
      x: submenu.contentLeftInset
      y: submenu.contentTopInset
      width: submenu.width - submenu.contentLeftInset - submenu.contentRightInset

      Repeater {
        model: [["top", Commons.I18n.t("dock.positionTop")], ["bottom", Commons.I18n.t("dock.positionBottom")], ["left", Commons.I18n.t("dock.positionLeft")], ["right", Commons.I18n.t("dock.positionRight")]]

        // Each row acts, then closes the menu: the actions read its item.
        delegate: PopupMenuRow {
          required property var modelData

          // The bar's edge is no place for the dock, so it isn't offered.
          visible: window.openSubmenu === "position" && modelData[0] !== window.barEdge
          text: modelData[1]
          checked: window.position === modelData[0]
          onTriggered: {
            if (modelData[0] !== window.position) window.moveTo(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["dwindle", Commons.I18n.t("dock.layoutTiling")], ["floating", Commons.I18n.t("dock.layoutFloating")], ["scrolling", Commons.I18n.t("dock.layoutScrolling")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "layout"
          text: modelData[1]
          // The layout of the workspace being looked at, which picking one
          // switches along with the default.
          checked: !!window.dock && (window.dock.modes[window.workspaceId] || "dwindle") === modelData[0]
          onTriggered: {
            window.setLayout(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["always", Commons.I18n.t("dock.visibilityAlways")], ["first-app", Commons.I18n.t("dock.visibilityFirstApp")], ["hidden", Commons.I18n.t("dock.visibilityHidden")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "visibility"
          text: modelData[1]
          checked: !!window.dock && window.dock.visibility === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock visibility " + modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["auto", Commons.I18n.t("dock.backgroundAuto")], ["glassy", Commons.I18n.t("dock.backgroundGlassy")], ["none", Commons.I18n.t("dock.backgroundClear")]]

        delegate: PopupMenuRow {
          required property var modelData

          visible: window.openSubmenu === "background"
          text: modelData[1]
          checked: !!window.dock && window.dock.background === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock background " + modelData[0])
            window.closeMenu()
          }
        }
      }
    }
  }
}

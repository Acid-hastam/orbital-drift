import Quickshell
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TrayModel.js" as TrayModel

BarWidget {
  id: root
  moduleName: "omarchy.tray"

  property bool expanded: false
  property bool managePopupOpen: false
  property bool trayMenuOpen: false
  property var activeTrayItem: null
  property var activeTrayAnchor: null
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property var pinnedIds: settings.pinned instanceof Array ? settings.pinned : []
  readonly property var hiddenIds: settings.hidden instanceof Array ? settings.hidden : []
  readonly property var pinnedItems: bucket("pinned")
  readonly property var drawerItems: bucket("drawer")
  readonly property var allItems: bucket("all")
  readonly property int drawerCount: drawerItems.length
  readonly property int trayItemExtent: Style.bar.iconSlot
  readonly property int trayItemGap: 0
  readonly property int trayJoinGap: 0
  // Bar widgets dragged into the tray section sit in the drawer after the
  // app icons. The bar draws them into sectionHost, and outlines it while a
  // widget is dragged, as it does the center box.
  property Item sectionHost: null
  // The part of the tray section the drawer shows, in the tray ({ x, y,
  // width, height }), or null while it shows none of it. It moves with the
  // drawer's contents as they slide in and out, and is cut to the drawer as
  // they are, so the bar's outline of it never reaches past the tray.
  readonly property var sectionShown: trayContent.item ? trayContent.item.sectionShown : null
  readonly property int sectionCount: bar && bar.layoutConfig && Array.isArray(bar.layoutConfig.tray) ? bar.layoutConfig.tray.length : 0
  readonly property real sectionExtent: sectionHost ? (vertical ? sectionHost.implicitHeight : sectionHost.implicitWidth) : 0
  readonly property bool hasDrawer: allItems.length > 0 || sectionCount > 0 || barDragging
  readonly property int drawerExtent: drawerCount * trayItemExtent + Math.max(0, drawerCount - 1) * trayItemGap + sectionExtent
  // A widget being dragged along the bar opens the drawer, to show where it
  // can go, and so does any panel open from the tray or the tray section.
  readonly property bool barDragging: !!bar && bar.traySectionDragActive === true
  readonly property bool holdOpen: trayMenuOpen || managePopupOpen || barDragging || (!!bar && bar.traySectionPopoutOpen === true)
  // The mark under the bar sits under the icon whose menu is open.
  readonly property Item openPanelIndicatorItem: trayMenuOpen ? activeTrayAnchor : null
  // Expand briskly on hover and collapse slightly faster so the drawer stays crisp.
  readonly property int expandDuration: 200
  readonly property int collapseDuration: 135
  readonly property bool drawerOpen: expanded || holdOpen
  property real revealProgress: 0
  readonly property real revealExtent: drawerExtent * revealProgress
  // The pinned icons sit against the tray's fixed edge with the chevron past
  // them. Opening, the drawer grows the tray between the two and pushes the
  // chevron out of the way, while the pointer that opened it stays over the
  // drawer. A centered tray keeps the end-fixed arrangement.
  readonly property bool fixedAtStart: fixedEdge === "start"
  // The edge the tray section's widgets grow from: the one the pinned icons
  // keep to, beside which the section opens.
  readonly property string sectionEdge: fixedAtStart ? "start" : "end"

  // Submenu drill-down state. QsMenuEntry.display() renders a *platform* menu,
  // which Quickshell refuses unless the shell root sets `//@ pragma
  // UseQApplication` - omarchy's shell.qml does not, so every submenu click was
  // a silent no-op ("Cannot display PlatformMenuEntry as quickshell was not
  // started in QApplication mode" in the shell log) and apps whose whole UI is
  // submenus, e.g. radiotray-ng's station list, were unusable. QsMenuEntry
  // inherits QsMenuHandle, so a child entry can feed a nested QsMenuOpener and
  // render inside this popup instead of going through the platform. Each level
  // keeps its own live opener: a child entry is owned by its parent opener's
  // model, so collapsing the stack to a single opener would destroy the very
  // entry being displayed (submenu turns up empty).
  property var submenuStack: []
  readonly property int submenuDepth: submenuStack.length
  readonly property string currentTitle: submenuDepth > 0 ? submenuStack[submenuDepth - 1].title : ""
  readonly property var currentChildren: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].opener.children
    : trayMenuOpener.children

  // Changing level rebuilds the row delegates synchronously, so the next
  // row lands under a cursor that hasn't moved. Submenu clicks used to be
  // silent no-ops, which trained users to click them twice, and that second
  // click would now fire whatever entry took the spot. Ignore row clicks for
  // a beat after each level change; a deliberate follow-up click is slower.
  property bool menuLevelSettling: false

  Component {
    id: submenuOpenerComponent
    QsMenuOpener {}
  }

  Timer {
    id: menuLevelSettleTimer
    interval: 250
    onTriggered: root.menuLevelSettling = false
  }

  function settleMenuLevel() {
    menuLevelSettling = true
    menuLevelSettleTimer.restart()
  }

  function resetTrayMenu() {
    menuLevelSettling = false
    menuLevelSettleTimer.stop()
    // Flickable keeps its offset across a model swap whenever the new content
    // is still tall enough to hold it, so a menu dismissed while scrolled
    // would otherwise reopen part-way down with its first entries off screen.
    trayMenuFlick.contentY = 0
    // Clear the reactive stack before tearing anything down, so no binding can
    // read a partially-destroyed opener while this runs. Then destroy deepest
    // first: an inner opener's menu entry is owned by its parent's children
    // model, so destroying a parent first would invalidate an entry a still-
    // live child opener references.
    var openers = submenuStack
    submenuStack = []
    for (var i = openers.length - 1; i >= 0; i--) openers[i].opener.destroy()
  }

  function enterSubmenu(entry, title) {
    var opener = submenuOpenerComponent.createObject(root, { menu: entry })
    if (!opener) return
    var stack = submenuStack.slice()
    stack.push({ opener: opener, title: title })
    submenuStack = stack
    settleMenuLevel()
  }

  function leaveSubmenu() {
    if (submenuStack.length === 0) return
    var stack = submenuStack.slice()
    var top = stack.pop()
    submenuStack = stack
    top.opener.destroy()
    settleMenuLevel()
  }

  function close() {
    managePopupOpen = false
    trayMenuOpen = false
  }

  function openTrayMenu(item, anchorItem, mouse) {
    if (!item) return

    // Apps that draw their own context menu (Windows apps under Wine) publish
    // no D-Bus menu, and Quickshell can only show D-Bus menus. Ask the app
    // for its menu instead.
    if (!item.hasMenu) {
      Util.execArgv(["omarchy-tray-context-menu", item.id])
      return
    }

    if (!item.menu) {
      var point = anchorItem.QsWindow.contentItem.mapFromItem(anchorItem, mouse.x, mouse.y)
      item.display(anchorItem.QsWindow.window, point.x, point.y)
      return
    }

    // Reset before switching items: trayMenuOpener.menu binds to
    // activeTrayItem.menu, so assigning a new item invalidates the old root's
    // children immediately, before any nested opener referencing them would
    // otherwise get torn down.
    resetTrayMenu()
    activeTrayItem = item
    activeTrayAnchor = anchorItem
    trayMenuOpen = true
  }

  function isTelegramItem(item) {
    if (!item) return false
    var hay = (String(item.id || "") + " " + String(item.title || "") + " " + String(item.tooltipTitle || "")).toLowerCase()
    return hay.indexOf("telegram") >= 0
  }

  function isTelegramAttention(item) {
    if (!item) return false
    if (item.status === Status.NeedsAttention) return true
    var ic = String(item.icon || "").toLowerCase()
    return ic.indexOf("attention") >= 0 || ic.indexOf("unread") >= 0 || ic.indexOf("msg") >= 0
  }

  function menuRowAccent(labelText) {
    var s = String(labelText || "").toLowerCase()
    if (s.indexOf("quit") >= 0 || s.indexOf("exit") >= 0 || s.indexOf("close") >= 0 || s.indexOf("stop") >= 0) return "#e06c75"
    if (s.indexOf("mute") >= 0 || s.indexOf("disable") >= 0 || s.indexOf("notif") >= 0 || s.indexOf("silent") >= 0 || s.indexOf("pause") >= 0) return "#f0be67"
    if (s.indexOf("open") >= 0 || s.indexOf("show") >= 0 || s.indexOf("start") >= 0 || s.indexOf("record") >= 0) return "#5ce1e6"
    if (s.indexOf("setting") >= 0 || s.indexOf("pref") >= 0 || s.indexOf("config") >= 0) return "#b38cd9"
    return "#6fd6a7"
  }

  function menuRowSprite(labelText) {
    var s = String(labelText || "").toLowerCase()
    if (s.indexOf("quit") >= 0 || s.indexOf("exit") >= 0 || s.indexOf("close") >= 0) return "quit"
    if (s.indexOf("mute") >= 0 || s.indexOf("disable") >= 0 || s.indexOf("notif") >= 0 || s.indexOf("silent") >= 0) return "bell"
    if (s.indexOf("open") >= 0 || s.indexOf("show") >= 0) return "open"
    return "dot"
  }

  function trayIconSource(icon) {
    // Quickshell already resolves the tray icon into a ready-to-use image://
    // URL, including a "?path=" fallback search dir for apps that ship their
    // tray icon outside a standard theme (e.g. Steam's flat public/ dir). Hand
    // it straight to IconImage; guessing a theme sub-directory here only broke
    // apps whose layout didn't match the guess.
    return String(icon || "")
  }

  // Symbolic icons ship a fixed fill (light or dark) that the host is meant
  // to recolor to its foreground; detect them by the freedesktop "-symbolic"
  // name suffix so they can be tinted instead of rendered as-is.
  function iconIsSymbolic(icon) {
    var name = String(icon || "").split("?")[0]
    return name.slice(-9) === "-symbolic"
  }

  function trayTooltip(item) {
    return item.tooltipTitle || item.title || item.id || ""
  }

  function classifyItem(item) {
    var iid = String(item.id || "")
    if (hiddenIds.indexOf(iid) !== -1) return "hidden"
    if (pinnedIds.indexOf(iid) !== -1) return "pinned"
    return "drawer"
  }

  function ownedByOmarchy(item) {
    var layout = root.bar && root.bar.layoutConfig ? root.bar.layoutConfig : null
    return TrayModel.ownedByOmarchy(item, layout)
  }

  function bucket(category) {
    var values = SystemTray.items.values
    var result = []
    for (var i = 0; i < values.length; i++) {
      var item = values[i]
      if (item.status === Status.Passive) continue
      if (ownedByOmarchy(item)) continue
      if (category === "all") {
        result.push(item)
        continue
      }
      if (classifyItem(item) === category) result.push(item)
    }
    return result
  }

  function persistTrayState(pinned, hidden) {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function") return
    var id = root.moduleName || "omarchy.tray"
    root.bar.shell.updateEntryInline(id, { id: id, pinned: pinned, hidden: hidden })
  }

  function togglePin(iid) {
    var p = pinnedIds.slice(), h = hiddenIds.slice()
    var idx = p.indexOf(iid)
    if (idx !== -1) p.splice(idx, 1)
    else {
      p.push(iid)
      var hi = h.indexOf(iid)
      if (hi !== -1) h.splice(hi, 1)
    }
    persistTrayState(p, h)
  }

  function toggleHide(iid) {
    var p = pinnedIds.slice(), h = hiddenIds.slice()
    var idx = h.indexOf(iid)
    if (idx !== -1) h.splice(idx, 1)
    else {
      h.push(iid)
      var pi = p.indexOf(iid)
      if (pi !== -1) p.splice(pi, 1)
    }
    persistTrayState(p, h)
  }

  visible: pinnedItems.length > 0 || hasDrawer
  clip: false
  implicitWidth: root.vertical ? root.barSize : trayContent.implicitWidth
  implicitHeight: root.vertical ? trayContent.implicitHeight : root.barSize

  Component.onCompleted: revealProgress = drawerOpen ? 1 : 0

  onDrawerOpenChanged: {
    revealAnimation.stop()
    var target = drawerOpen ? 1 : 0
    var duration = Style.duration(drawerOpen ? expandDuration : collapseDuration)
    if (duration <= 0) {
      revealProgress = target
      return
    }
    revealAnimation.to = target
    revealAnimation.duration = duration
    revealAnimation.start()
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }

  // The section from `start`, `length` long along the bar, as far as the
  // drawer's clip from `clipStart`, `clipLength` long, shows it
  // (TrayModel.shownSpan).
  function shownSection(clipStart, clipLength, start, length) {
    var span = TrayModel.shownSpan(clipStart, clipLength, start, length)
    if (!span) return null
    return vertical
      ? { x: 0, y: span.start, width: barSize, height: span.length }
      : { x: span.start, y: 0, width: span.length, height: barSize }
  }

  Loader {
    id: trayContent
    anchors.fill: parent
    sourceComponent: root.vertical ? verticalTray : horizontalTray
  }

  Component {
    id: horizontalTray

    Item {
      id: horizontalTrayRoot

      readonly property int chevronWidth: root.hasDrawer ? expandIcon.implicitWidth : 0
      readonly property var sectionShown: root.shownSection(drawerArea.x + trayClip.x, trayClip.width, drawerArea.x + trayClip.x + drawerContent.x + section.x, section.width)

      implicitWidth: pinnedRow.implicitWidth + chevronWidth + root.revealExtent
      implicitHeight: root.barSize

      Item {
        id: drawerArea
        x: root.fixedAtStart ? pinnedRow.implicitWidth : 0
        width: horizontalTrayRoot.chevronWidth + root.revealExtent
        height: root.barSize
        visible: root.hasDrawer

        HoverHandler {
          onHoveredChanged: root.expanded = hovered
        }

        BarIconButton {
          id: expandIcon
          bar: root.bar
          width: implicitWidth
          height: implicitHeight
          x: root.fixedAtStart ? root.revealExtent : 0
          slotSize: Style.space(28)
          text: ""
          hasVisualContent: true
          keepSpace: true
          onPressed: function(button) {
            if (button === Qt.LeftButton || button === Qt.RightButton) root.managePopupOpen = !root.managePopupOpen
          }
        }

        // A · Crisp Pixel Chevron (◂ / ▸) replacing blurry Nerd Font glyph.
        Item {
          z: 10
          width: 10
          height: 10
          anchors.centerIn: expandIcon
          readonly property bool pointRight: root.fixedAtStart ? !root.drawerOpen : root.drawerOpen
          readonly property color chevCol: (root.drawerOpen || expandIcon.tooltipHovered) ? "#5ce1e6" : "#dfe6fa"
          readonly property color tipCol: (root.drawerOpen || expandIcon.tooltipHovered) ? "#f0be67" : "#5ce1e6"

          // Left-pointing ◂ (default when tray is on right edge, closed)
          Item {
            visible: !parent.pointRight
            anchors.centerIn: parent
            width: 5; height: 9
            Rectangle { x: 4; y: 0; width: 1; height: 9; color: parent.parent.chevCol }
            Rectangle { x: 3; y: 1; width: 1; height: 7; color: parent.parent.chevCol }
            Rectangle { x: 2; y: 2; width: 1; height: 5; color: parent.parent.chevCol }
            Rectangle { x: 1; y: 3; width: 1; height: 3; color: parent.parent.chevCol }
            Rectangle { x: 0; y: 4; width: 1; height: 1; color: parent.parent.tipCol }
          }

          // Right-pointing ▸ (when expanded or fixed at start)
          Item {
            visible: parent.pointRight
            anchors.centerIn: parent
            width: 5; height: 9
            Rectangle { x: 0; y: 0; width: 1; height: 9; color: parent.parent.chevCol }
            Rectangle { x: 1; y: 1; width: 1; height: 7; color: parent.parent.chevCol }
            Rectangle { x: 2; y: 2; width: 1; height: 5; color: parent.parent.chevCol }
            Rectangle { x: 3; y: 3; width: 1; height: 3; color: parent.parent.chevCol }
            Rectangle { x: 4; y: 4; width: 1; height: 1; color: parent.parent.tipCol }
          }
        }

        // The icons and the tray section travel out with the chevron from
        // beside the pinned icons, the section nearest them.
        Item {
          id: trayClip
          x: root.fixedAtStart ? 0 : expandIcon.width
          anchors.verticalCenter: parent.verticalCenter
          width: root.revealExtent
          height: root.barSize
          clip: true

          Item {
            id: drawerContent
            x: root.fixedAtStart ? root.revealExtent - root.drawerExtent : 0
            width: root.drawerExtent
            height: root.barSize

            Row {
              id: trayIcons
              x: root.fixedAtStart ? root.sectionExtent : 0
              anchors.verticalCenter: parent.verticalCenter
              spacing: root.trayItemGap
              layer.enabled: true

              Repeater {
                model: root.drawerItems
                TrayItem {}
              }
            }

            // Placed by hand: a Row leaves a child with no width where it
            // was, and an empty section has none.
            SectionArea {
              id: section
              x: root.fixedAtStart ? 0 : trayIcons.width
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }
      }

      Row {
        id: pinnedRow
        x: root.fixedAtStart ? 0 : drawerArea.width
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.trayItemGap
        leftPadding: !root.fixedAtStart && root.pinnedItems.length > 0 && root.allItems.length > 0 ? root.trayJoinGap : 0
        rightPadding: root.fixedAtStart && root.pinnedItems.length > 0 && root.allItems.length > 0 ? root.trayJoinGap : 0
        Repeater {
          model: root.pinnedItems
          TrayItem {}
        }
      }
    }
  }

  Component {
    id: verticalTray

    Item {
      id: verticalTrayRoot

      readonly property int chevronHeight: root.hasDrawer ? expandIcon.implicitHeight : 0
      readonly property var sectionShown: root.shownSection(drawerArea.y + trayClip.y, trayClip.height, drawerArea.y + trayClip.y + drawerContent.y + section.y, section.height)

      implicitWidth: root.barSize
      implicitHeight: pinnedCol.implicitHeight + chevronHeight + root.revealExtent

      Item {
        id: drawerArea
        y: root.fixedAtStart ? pinnedCol.implicitHeight : 0
        width: root.barSize
        height: verticalTrayRoot.chevronHeight + root.revealExtent
        visible: root.hasDrawer

        HoverHandler {
          onHoveredChanged: root.expanded = hovered
        }

        BarIconButton {
          id: expandIcon
          bar: root.bar
          width: implicitWidth
          height: implicitHeight
          y: root.fixedAtStart ? root.revealExtent : 0
          text: root.fixedAtStart ? "\uf054" : "\uf053"
          textRotation: 90
          onPressed: function(button) {
            if (button === Qt.LeftButton || button === Qt.RightButton) root.managePopupOpen = !root.managePopupOpen
          }
        }

        // The icons and the tray section travel out with the chevron from
        // beside the pinned icons, the section nearest them.
        Item {
          id: trayClip
          y: root.fixedAtStart ? 0 : expandIcon.height
          anchors.horizontalCenter: parent.horizontalCenter
          width: root.barSize
          height: root.revealExtent
          clip: true

          Item {
            id: drawerContent
            y: root.fixedAtStart ? root.revealExtent - root.drawerExtent : 0
            width: root.barSize
            height: root.drawerExtent

            Column {
              id: trayIcons
              y: root.fixedAtStart ? root.sectionExtent : 0
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: root.trayItemGap
              layer.enabled: true

              Repeater {
                model: root.drawerItems
                TrayItem {}
              }
            }

            // Placed by hand: a Column leaves a child with no height where it
            // was, and an empty section has none.
            SectionArea {
              id: section
              y: root.fixedAtStart ? 0 : trayIcons.height
              anchors.horizontalCenter: parent.horizontalCenter
            }
          }
        }
      }

      Column {
        id: pinnedCol
        y: root.fixedAtStart ? 0 : drawerArea.height
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: root.trayItemGap
        topPadding: !root.fixedAtStart && root.pinnedItems.length > 0 && root.allItems.length > 0 ? root.trayJoinGap : 0
        bottomPadding: root.fixedAtStart && root.pinnedItems.length > 0 && root.allItems.length > 0 ? root.trayJoinGap : 0
        Repeater {
          model: root.pinnedItems
          TrayItem {}
        }
      }
    }
  }

  PopupCard {
    id: managePopup
    anchorItem: root
    owner: root
    bar: root.bar
    open: root.managePopupOpen
    onVisibleChanged: if (!visible) manageFlick.contentY = 0
    padding: Style.space(10)
    borderSpec: Border.flat("#f0be67", 2)
    contentWidth: managePopup.fittedContentWidth(Style.space(324))
    contentHeight: managePopup.fittedContentHeight(
      manageHeader.implicitHeight + (root.allItems.length > 0 ? manageColumn.spacing + manageListColumn.implicitHeight : 0),
      Style.space(420)
    )

    Column {
      id: manageColumn
      anchors.fill: parent
      spacing: Style.space(8)

      Column {
        id: manageHeader
        width: parent.width
        spacing: Style.space(5)

        Item {
          width: parent.width
          height: Style.space(18)

          Text {
            text: "◆ " + Commons.I18n.t("tray.title").toUpperCase()
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: "#f0be67"
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            font.letterSpacing: 1
          }

          Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: trayCntTxt.implicitWidth + 10
            height: Style.space(16)
            radius: 0
            color: "#060812"
            border.width: 1
            border.color: "#5ce1e6"
            Text {
              id: trayCntTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(root.allItems.length) + " ACTIVE"
              color: "#5ce1e6"
              font.family: root.fontFamily
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }
        }

        Rectangle {
          width: parent.width
          height: 2
          color: "#f0be67"
        }

        Text {
          text: Commons.I18n.t("tray.help")
          textFormat: Text.PlainText
          color: "#91a0c9"
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          width: parent.width
        }

        Text {
          visible: root.allItems.length === 0
          text: Commons.I18n.t("tray.empty")
          textFormat: Text.PlainText
          color: "#6f7ba8"
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.italic: true
        }
      }

      Flickable {
        id: manageFlick
        visible: root.allItems.length > 0
        width: manageColumn.width
        height: Math.max(0, manageColumn.height - manageHeader.height - manageColumn.spacing)
        contentWidth: width
        contentHeight: manageListColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height

        ScrollBar.vertical: ScrollBar {
          id: manageScrollBar
          policy: ScrollBar.AsNeeded
        }

        WheelScroll {
          flickable: manageFlick
          stepHeight: 36 + manageListColumn.spacing
        }

        Column {
          id: manageListColumn
          width: manageFlick.width - (manageFlick.interactive ? manageScrollBar.width + Style.space(4) : 0)
          spacing: Style.space(6)

          Repeater {
            model: root.allItems
            delegate: Rectangle {
              id: rowRoot
              required property var modelData
              required property int index
              width: manageListColumn.width
              implicitHeight: Style.space(36)
              radius: 0
              color: "#0e1226"
              border.width: 1
              border.color: "#28305c"

              readonly property string itemId: String(modelData.id || "")
              readonly property string displayName: {
                var t = String(modelData.title || "").trim()
                if (t) return t
                var tt = String(modelData.tooltipTitle || "").trim()
                if (tt) return tt
                var id = String(modelData.id || "")
                var slash = id.lastIndexOf("/")
                return slash !== -1 ? id.substring(slash + 1) : (id || Commons.I18n.t("tray.unknown"))
              }
              readonly property bool isPinned: root.pinnedIds.indexOf(itemId) !== -1
              readonly property bool isHidden: root.hiddenIds.indexOf(itemId) !== -1

              Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 2
                color: rowRoot.isPinned ? "#f0be67" : (rowRoot.isHidden ? "#6f7ba8" : (root.isTelegramItem(rowRoot.modelData) ? "#5ce1e6" : "#6fd6a7"))
              }

              TrayIcon {
                id: rowIcon
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                width: 16
                height: 16
                icon: rowRoot.modelData.icon
                itemData: rowRoot.modelData
              }

              Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: rowIcon.right
                anchors.leftMargin: Style.space(9)
                anchors.right: rowHideBtn.left
                anchors.rightMargin: Style.space(8)
                text: rowRoot.displayName
                color: rowRoot.isHidden ? "#6f7ba8" : "#dfe6fa"
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
              }

              Rectangle {
                id: rowPinBtn
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Style.space(7)
                width: pinLbl.implicitWidth + 12
                height: Style.space(22)
                radius: 0
                color: pinMA.containsMouse || rowRoot.isPinned ? "#f0be67" : "#060812"
                border.width: 1
                border.color: rowRoot.isPinned || pinMA.containsMouse ? "#f0be67" : "#485182"
                Text {
                  id: pinLbl
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: rowRoot.isPinned ? "UNPIN" : "PIN"
                  color: pinMA.containsMouse || rowRoot.isPinned ? "#060812" : "#f0be67"
                  font.family: root.fontFamily
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                }
                MouseArea { id: pinMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.togglePin(rowRoot.itemId) }
              }

              Rectangle {
                id: rowHideBtn
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: rowPinBtn.left
                anchors.rightMargin: Style.space(5)
                width: hideLbl.implicitWidth + 12
                height: Style.space(22)
                radius: 0
                color: hideMA.containsMouse || rowRoot.isHidden ? "#5ce1e6" : "#060812"
                border.width: 1
                border.color: rowRoot.isHidden || hideMA.containsMouse ? "#5ce1e6" : "#485182"
                Text {
                  id: hideLbl
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: rowRoot.isHidden ? "SHOW" : "HIDE"
                  color: hideMA.containsMouse || rowRoot.isHidden ? "#060812" : "#5ce1e6"
                  font.family: root.fontFamily
                  font.pixelSize: Math.max(9, Style.font.caption - 1)
                  font.bold: true
                }
                MouseArea { id: hideMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleHide(rowRoot.itemId) }
              }
            }
          }
        }
      }
    }
  }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }

  // A · Slate Stripe Cartridge context menu for Telegram & all tray apps
  PopupCard {
    id: trayMenuPopup
    anchorItem: root.activeTrayAnchor || root
    owner: root
    bar: root.bar
    open: root.trayMenuOpen
    onVisibleChanged: if (!visible) root.resetTrayMenu()
    padding: Style.space(8)
    borderSpec: Border.flat("#f0be67", 2)
    contentWidth: trayMenuPopup.fittedContentWidth(Style.space(244))
    contentHeight: trayMenuPopup.fittedContentHeight(menuTopStrip.implicitHeight + menuHeaderHeight + trayMenuColumn.implicitHeight + Style.space(4), Style.space(440))

    readonly property int menuHeaderHeight: menuHeader.visible ? menuHeader.implicitHeight : 0
    readonly property string rootBadgeTitle: {
      if (root.isTelegramItem(root.activeTrayItem)) return "TELEGRAM"
      var t = root.activeTrayItem ? String(root.activeTrayItem.title || root.activeTrayItem.id || "TRAY") : "TRAY"
      var slash = t.lastIndexOf("/")
      return (slash >= 0 ? t.substring(slash + 1) : t).toUpperCase().slice(0, 16)
    }

    Column {
      id: trayMenuLayout
      anchors.fill: parent
      spacing: Style.space(4)

      // Top gold-accent cartridge header
      Column {
        id: menuTopStrip
        width: trayMenuLayout.width
        spacing: Style.space(4)

        Item {
          width: parent.width
          height: Style.space(18)

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "◆ " + (root.submenuDepth > 0 ? String(root.currentTitle || trayMenuPopup.rootBadgeTitle).toUpperCase() : trayMenuPopup.rootBadgeTitle)
            color: root.isTelegramItem(root.activeTrayItem) ? "#5ce1e6" : "#f0be67"
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption)
            font.bold: true
            font.letterSpacing: 1
          }

          Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: trayTagTxt.implicitWidth + 8
            height: Style.space(14)
            radius: 0
            color: "#060812"
            border.width: 1
            border.color: "#28305c"
            Text {
              id: trayTagTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "TRAY"
              color: "#6f7ba8"
              font.family: root.fontFamily
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }
        }

        Rectangle {
          width: parent.width
          height: 2
          color: "#f0be67"
        }
      }

      // Back header for drilled-into submenus
      Column {
        id: menuHeader
        visible: root.submenuDepth > 0
        width: trayMenuLayout.width
        spacing: Style.space(4)

        Rectangle {
          id: menuBackRow
          width: menuHeader.width
          implicitHeight: Style.space(28)
          radius: 0
          color: backMouse.containsMouse ? "#1a1f3d" : "#0e1226"
          border.width: 1
          border.color: backMouse.containsMouse ? "#f0be67" : "#28305c"

          Rectangle { anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 2; color: "#f0be67" }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            textFormat: Text.PlainText
            text: "◂ BACK"
            color: "#f0be67"
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            id: backMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (root.menuLevelSettling) return
              trayMenuFlick.contentY = 0
              root.leaveSubmenu()
            }
          }
        }
      }

      Flickable {
        id: trayMenuFlick
        width: trayMenuLayout.width
        height: Math.max(0, trayMenuLayout.height - menuTopStrip.implicitHeight - trayMenuPopup.menuHeaderHeight - trayMenuLayout.spacing * (menuHeader.visible ? 2 : 1))
        contentWidth: width
        contentHeight: trayMenuColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height

        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        WheelScroll {
          flickable: trayMenuFlick
          stepHeight: Style.space(32)
        }

        Column {
          id: trayMenuColumn
          width: trayMenuFlick.width
          spacing: Style.space(4)

          Repeater {
            model: root.currentChildren

            delegate: Item {
              id: menuRow
              required property var modelData
              required property int index

              readonly property string rowText: String(modelData.text || "")
              readonly property string activeTitle: root.activeTrayItem ? String(root.activeTrayItem.title || root.activeTrayItem.id || "") : ""
              readonly property bool atRoot: root.submenuDepth === 0
              readonly property bool rootTitleEntry: atRoot && index === 0 && modelData.hasChildren && rowText.toLowerCase() === activeTitle.toLowerCase()
              readonly property bool leadingSeparator: atRoot && modelData.isSeparator && index <= 1
              readonly property bool hiddenRow: rootTitleEntry || leadingSeparator
              readonly property color accentCol: root.menuRowAccent(rowText)
              readonly property string spriteKind: root.menuRowSprite(rowText)
              readonly property bool hovered: rowMouse.containsMouse && modelData.enabled

              visible: !hiddenRow
              width: trayMenuColumn.width
              implicitHeight: hiddenRow ? 0 : (modelData.isSeparator ? Style.space(8) : Style.space(30))
              opacity: modelData.enabled ? 1.0 : 0.45

              // Dashed pixel separator
              Row {
                visible: menuRow.modelData.isSeparator
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                  model: Math.max(4, Math.floor(trayMenuColumn.width / 10))
                  Rectangle { width: 6; height: 1; color: "#28305c" }
                }
              }

              // Slate + Stripe cartridge row
              Rectangle {
                visible: !menuRow.modelData.isSeparator
                anchors.fill: parent
                radius: 0
                color: menuRow.hovered ? "#171d3d" : "#0e1226"
                border.width: 1
                border.color: menuRow.hovered ? menuRow.accentCol : "#1e2447"

                Rectangle {
                  anchors.left: parent.left
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  width: 2
                  color: menuRow.accentCol
                }

                // Pixel mini-sprite or checkbox slot on left
                Item {
                  id: leftGlyphSlot
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  width: 12
                  height: 12

                  // Checkbox square for toggle items
                  Rectangle {
                    visible: menuRow.modelData.buttonType !== QsMenuButtonType.None
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: 0
                    color: menuRow.modelData.checkState === Qt.Checked ? "#5ce1e6" : "#060812"
                    border.width: 1
                    border.color: menuRow.modelData.checkState === Qt.Checked ? "#5ce1e6" : "#485182"
                  }

                  // Open paper-plane/arrow pixel sprite
                  Item {
                    visible: menuRow.modelData.buttonType === QsMenuButtonType.None && menuRow.spriteKind === "open"
                    anchors.centerIn: parent
                    width: 10; height: 10
                    Rectangle { x: 6; y: 1; width: 3; height: 3; color: "#5ce1e6" }
                    Rectangle { x: 2; y: 4; width: 6; height: 2; color: "#5ce1e6" }
                    Rectangle { x: 4; y: 6; width: 3; height: 3; color: "#f4f7ff" }
                  }

                  // Bell / mute pixel sprite
                  Item {
                    visible: menuRow.modelData.buttonType === QsMenuButtonType.None && menuRow.spriteKind === "bell"
                    anchors.centerIn: parent
                    width: 10; height: 10
                    Rectangle { x: 4; y: 0; width: 2; height: 2; color: "#f0be67" }
                    Rectangle { x: 2; y: 2; width: 6; height: 5; color: "#f0be67" }
                    Rectangle { x: 1; y: 7; width: 8; height: 1; color: "#f0be67" }
                    Rectangle { x: 4; y: 8; width: 2; height: 2; color: "#e08456" }
                  }

                  // Quit X pixel sprite
                  Item {
                    visible: menuRow.modelData.buttonType === QsMenuButtonType.None && menuRow.spriteKind === "quit"
                    anchors.centerIn: parent
                    width: 10; height: 10
                    Rectangle { x: 1; y: 1; width: 2; height: 2; color: "#e06c75" }
                    Rectangle { x: 7; y: 1; width: 2; height: 2; color: "#e06c75" }
                    Rectangle { x: 3; y: 3; width: 4; height: 4; color: "#e06c75" }
                    Rectangle { x: 1; y: 7; width: 2; height: 2; color: "#e06c75" }
                    Rectangle { x: 7; y: 7; width: 2; height: 2; color: "#e06c75" }
                  }

                  // Default square pip
                  Rectangle {
                    visible: menuRow.modelData.buttonType === QsMenuButtonType.None && menuRow.spriteKind === "dot" && String(menuRow.modelData.icon || "") === ""
                    anchors.centerIn: parent
                    width: 5
                    height: 5
                    radius: 0
                    color: menuRow.accentCol
                  }

                  Image {
                    visible: menuRow.modelData.buttonType === QsMenuButtonType.None && menuRow.spriteKind === "dot" && String(menuRow.modelData.icon || "") !== ""
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: width * Screen.devicePixelRatio
                    sourceSize.height: height * Screen.devicePixelRatio
                    source: menuRow.modelData.icon
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: leftGlyphSlot.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: submenuGlyph.left
                  anchors.rightMargin: Style.space(8)
                  text: menuRow.rowText
                  color: menuRow.spriteKind === "quit" ? "#e06c75" : (menuRow.hovered ? "#f4f7ff" : "#dfe6fa")
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: menuRow.hovered
                  elide: Text.ElideRight
                }

                Text {
                  id: submenuGlyph
                  visible: menuRow.modelData.hasChildren
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(8)
                  textFormat: Text.PlainText
                  text: "▸"
                  color: menuRow.accentCol
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: !menuRow.modelData.isSeparator && menuRow.modelData.enabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  if (root.menuLevelSettling) return
                  if (menuRow.modelData.hasChildren) {
                    trayMenuFlick.contentY = 0
                    root.enterSubmenu(menuRow.modelData, menuRow.rowText)
                  } else {
                    menuRow.modelData.triggered()
                    root.close()
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // Renders a tray icon, recoloring symbolic icons to the bar foreground so
  // they stay visible on any theme (a raw symbolic icon keeps its baked-in
  // fill and disappears against a matching background).
  component TrayIcon: Item {
    id: trayIconRoot
    required property var icon
    property var itemData: null
    readonly property bool isTg: root.isTelegramItem(trayIconRoot.itemData)
    readonly property bool tgUnread: isTg && root.isTelegramAttention(trayIconRoot.itemData)
    readonly property bool symbolic: !isTg && root.iconIsSymbolic(icon)

    // A · Pixel Paper Plane for Telegram inside tray & manage popup
    Item {
      visible: trayIconRoot.isTg
      anchors.fill: parent

      readonly property real u: Math.min(width, height) / 12
      function px(v) { return Math.round(v * u) }

      Rectangle { x: parent.px(9); y: parent.px(2); width: parent.px(2); height: parent.px(2); color: "#f4f7ff" }
      Rectangle { x: parent.px(6); y: parent.px(3); width: parent.px(4); height: parent.px(2); color: "#5ce1e6" }
      Rectangle { x: parent.px(3); y: parent.px(4); width: parent.px(6); height: parent.px(2); color: "#5ce1e6" }
      Rectangle { x: parent.px(1); y: parent.px(5); width: parent.px(7); height: parent.px(1); color: "#f4f7ff" }
      Rectangle { x: parent.px(4); y: parent.px(6); width: parent.px(5); height: parent.px(2); color: "#29a9eb" }
      Rectangle { x: parent.px(5); y: parent.px(8); width: parent.px(2); height: parent.px(2); color: "#29a9eb" }
      Rectangle { x: parent.px(7); y: parent.px(7); width: parent.px(2); height: parent.px(2); color: "#5ce1e6" }
      Rectangle { x: parent.px(8); y: parent.px(5); width: parent.px(2); height: parent.px(3); color: "#5ce1e6" }

      // Pulsing coral unread badge dot when Telegram requests attention
      Rectangle {
        visible: trayIconRoot.tgUnread
        x: Math.max(0, parent.width - parent.px(4))
        y: 0
        width: Math.max(4, parent.px(4))
        height: Math.max(4, parent.px(4))
        radius: 0
        color: "#e06c75"
        border.width: 1
        border.color: "#060812"

        SequentialAnimation on opacity {
          running: trayIconRoot.visible && trayIconRoot.tgUnread && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 1.0; to: 0.35; duration: 600; easing.type: Easing.InOutSine }
          NumberAnimation { from: 0.35; to: 1.0; duration: 600; easing.type: Easing.InOutSine }
        }
      }
    }

    Image {
      id: trayIconImage
      anchors.fill: parent
      fillMode: Image.PreserveAspectFit
      sourceSize.width: Math.round(Math.min(width, height) * Screen.devicePixelRatio)
      sourceSize.height: Math.round(Math.min(width, height) * Screen.devicePixelRatio)
      source: trayIconRoot.isTg ? "" : root.trayIconSource(trayIconRoot.icon)
      visible: !trayIconRoot.isTg && !trayIconRoot.symbolic
      layer.enabled: !trayIconRoot.isTg && trayIconRoot.symbolic
    }

    Rectangle {
      anchors.fill: trayIconImage
      color: root.foreground
      visible: !trayIconRoot.isTg && trayIconRoot.symbolic
      layer.enabled: !trayIconRoot.isTg && trayIconRoot.symbolic
      layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: trayIconImage
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
      }
    }
  }

  // The tray section's place in the drawer: the bar parents its widgets here.
  // Empty, it takes no room.
  component SectionArea: Item {
    id: sectionArea
    implicitWidth: childrenRect.width
    implicitHeight: childrenRect.height

    Component.onCompleted: root.sectionHost = sectionArea
    // The bar can tear this area down after the widget itself is gone
    // (a plugin rescan destroys them in its own order), so unregister
    // only while the widget is still there to unregister from.
    Component.onDestruction: if (root && root.sectionHost === sectionArea) root.sectionHost = null
  }

  component TrayItem: Item {
    id: trayItemRoot

    required property var modelData

    visible: modelData.status !== Status.Passive
    implicitWidth: visible ? root.trayItemExtent : 0
    implicitHeight: visible ? root.trayItemExtent : 0

    function displayMenu(mouse) {
      root.openTrayMenu(trayItemRoot.modelData, trayItemRoot, mouse)
    }

    TrayIcon {
      x: Math.round((parent.width - width) / 2)
      y: Math.round((parent.height - height) / 2)
      width: Style.bar.iconSize
      height: Style.bar.iconSize
      icon: trayItemRoot.modelData.icon
      itemData: trayItemRoot.modelData
    }

    MouseArea {
      id: mouseArea
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar) root.bar.showTooltip(trayItemRoot, root.trayTooltip(modelData))
      onExited: if (root.bar) root.bar.hideTooltip(trayItemRoot)
      onPressed: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          trayItemRoot.displayMenu(mouse)
          mouse.accepted = true
        }
      }
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          mouse.accepted = true
        } else if (mouse.button === Qt.MiddleButton) {
          trayItemRoot.modelData.secondaryActivate()
        } else if (trayItemRoot.modelData.onlyMenu) {
          trayItemRoot.displayMenu(mouse)
        } else {
          trayItemRoot.modelData.activate()
        }
      }
      // A double-click's second click lands here, not in onClicked.
      onDoubleClicked: function(mouse) {
        if (mouse.button === Qt.LeftButton && TrayModel.activatesOnDoubleClick(trayItemRoot.modelData))
          trayItemRoot.modelData.activate()
      }
      onWheel: function(wheel) {
        trayItemRoot.modelData.scroll(wheel.angleDelta.y, false)
      }
    }

    readonly property bool tooltipHovered: visible && opacity > 0 && mouseArea.containsMouse
  }
}

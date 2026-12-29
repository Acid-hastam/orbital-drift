import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TimeParser.js" as TimeParser

BarWidget {
  id: root
  moduleName: "acid.todo"

  readonly property string dataPath: Quickshell.env("HOME") + "/.local/state/omarchy/acid-todo.json"
  readonly property double expireMs: 5 * 60 * 60 * 1000 // 5 hours after check-off
  property bool popupOpen: false
  property bool pickerOpen: false
  property int nextId: 1
  property bool blinking: false
  property real catHopY: 0
  property real catCheckOpacity: 0
  property real catCheckY: 0
  property real breathOffset: 0
  property real floatZ: 0
  property int tailTick: 0
  property double nowMs: Date.now()
  property int copiedItemId: -1
  property int scrollItemId: -1

  // Optional picked date from the mini Shamsi calendar
  property double pickedDateMs: 0
  property int viewJy: 1405
  property int viewJm: 10

  // Live parsed preview while typing
  readonly property var liveParsed: {
    var base = root.pickedDateMs > 0 ? new Date(root.pickedDateMs) : new Date()
    var res = TimeParser.parseReminder(taskInput ? taskInput.text : "", base)
    if (root.pickedDateMs > 0) {
      var pDate = new Date(root.pickedDateMs)
      if (res.hasTime) {
        var t = new Date(res.dueAt)
        var merged = new Date(pDate.getFullYear(), pDate.getMonth(), pDate.getDate(), t.getHours(), t.getMinutes(), 0, 0)
        return { dueAt: merged.getTime(), label: TimeParser.formatBadge(merged.getTime(), new Date()), hasDate: true, hasTime: true }
      }
      var def = new Date(pDate.getFullYear(), pDate.getMonth(), pDate.getDate(), 9, 0, 0, 0)
      return { dueAt: def.getTime(), label: TimeParser.formatBadge(def.getTime(), new Date()), hasDate: true, hasTime: false }
    }
    return res
  }

  readonly property int pendingCount: {
    var n = 0
    for (var i = 0; i < todoModel.count; i++) {
      if (!todoModel.get(i).done) n++
    }
    return n
  }
  readonly property int doneCount: todoModel.count - pendingCount
  readonly property int scheduledCount: {
    var n = 0
    for (var i = 0; i < todoModel.count; i++) {
      var r = todoModel.get(i)
      if (!r.done && r.dueAt > 0 && !r.notified) n++
    }
    return n
  }
  readonly property bool allClear: pendingCount === 0
  readonly property bool hasAnyItems: todoModel.count > 0

  implicitWidth: barBtn.implicitWidth
  implicitHeight: barBtn.implicitHeight

  function isRtlText(s) {
    return /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/.test(String(s || ""))
  }

  function isExpanded(id) {
    return !!(expandedIds && expandedIds[id])
  }

  function toggleExpand(id) {
    var next = Object.assign({}, expandedIds || {})
    if (next[id]) delete next[id]
    else next[id] = true
    expandedIds = next
  }

  function formatTimeLeft(doneAtMs) {
    var left = Math.max(0, expireMs - (nowMs - Number(doneAtMs || 0)))
    var mins = Math.ceil(left / 60000)
    var h = Math.floor(mins / 60)
    var m = mins % 60
    if (h > 0) return m > 0 ? (h + "h" + m + "m") : (h + "h")
    return Math.max(1, m) + "m"
  }

  function dueLabel(dueAtMs) {
    if (!dueAtMs || dueAtMs <= 0) return ""
    return TimeParser.formatBadge(dueAtMs, new Date(nowMs))
  }

  function syncPickerToNow() {
    var j = TimeParser.toJalali(new Date())
    root.viewJy = j.jy
    root.viewJm = j.jm
  }

  function stepMonth(delta) {
    var m = root.viewJm + delta
    var y = root.viewJy
    if (m < 1) { m = 12; y -= 1 }
    else if (m > 12) { m = 1; y += 1 }
    root.viewJm = m
    root.viewJy = y
  }

  function buildCalendarCells(jy, jm) {
    var len = TimeParser.jalaliMonthLength(jy, jm)
    var firstG = TimeParser.jalaliToDate(jy, jm, 1, 12, 0)
    // Persian week starts Saturday: Sat=0, Sun=1, Mon=2, Tue=3, Wed=4, Thu=5, Fri=6
    var offset = (firstG.getDay() + 1) % 7
    var cells = []
    for (var i = 0; i < offset; i++) cells.push({ day: 0, ms: 0, gLabel: "" })
    var today = new Date()
    var tj = TimeParser.toJalali(today)
    var selDate = root.pickedDateMs > 0 ? new Date(root.pickedDateMs) : null
    var sj = selDate ? TimeParser.toJalali(selDate) : null
    for (var d = 1; d <= len; d++) {
      var g = TimeParser.jalaliToDate(jy, jm, d, 9, 0)
      cells.push({
        day: d,
        ms: g.getTime(),
        gLabel: String(g.getDate()),
        isToday: (tj.jy === jy && tj.jm === jm && tj.jd === d),
        isSelected: !!(sj && sj.jy === jy && sj.jm === jm && sj.jd === d)
      })
    }
    return cells
  }

  function close() {
    popupOpen = false
    pickerOpen = false
    scrollItemId = -1
  }

  function toggle() {
    popupOpen = !popupOpen
    if (popupOpen) {
      root.nowMs = Date.now()
      root.pruneExpired()
      root.syncPickerToNow()
      if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(barBtn)
      Qt.callLater(function() { taskInput.forceActiveFocus() })
    } else {
      pickerOpen = false
    }
  }

  function fireReminderNotification(text, dueAtMs) {
    var cleanTitle = "󰥔  Alo! Yaaadet nareee!"
    var when = TimeParser.formatBadge(dueAtMs, new Date())
    var body = String(text || "") + (when ? ("  (" + when + ")") : "")
    Util.execArgv(["notify-send", "-a", "acid.todo", "-i", "acid-todo-reminder", "-u", "normal", "-t", "9000", cleanTitle, body])
  }

  function checkRemindersAndExpiry() {
    var now = Date.now()
    root.nowMs = now
    var changed = false
    for (var i = todoModel.count - 1; i >= 0; i--) {
      var row = todoModel.get(i)
      if (row.done && row.doneAt > 0 && (now - row.doneAt) >= root.expireMs) {
        todoModel.remove(i)
        changed = true
        continue
      }
      if (!row.done && row.dueAt > 0 && !row.notified && now >= row.dueAt) {
        todoModel.setProperty(i, "notified", true)
        changed = true
        root.fireReminderNotification(row.text, row.dueAt)
      }
    }
    if (changed) saveItems()
  }

  function pruneExpired() {
    root.checkRemindersAndExpiry()
  }

  function loadItems(raw) {
    try {
      var parsed = JSON.parse(String(raw || "[]"))
      var list = Array.isArray(parsed) ? parsed : (parsed && Array.isArray(parsed.items) ? parsed.items : [])
      todoModel.clear()
      var now = Date.now()
      root.nowMs = now
      var maxId = 0
      var pruned = false
      for (var i = 0; i < list.length && i < 60; i++) {
        var entry = list[i]
        var txt = String(entry && entry.text !== undefined ? entry.text : entry || "").trim().slice(0, 240)
        if (!txt) continue
        var id = Number(entry && entry.id) || (i + 1)
        var done = !!(entry && entry.done)
        var doneAt = done ? (Number(entry && entry.doneAt) || now) : 0
        var dueAt = Number(entry && entry.dueAt) || 0
        var notified = !!(entry && entry.notified)
        if (done && (now - doneAt) >= root.expireMs) {
          pruned = true
          continue
        }
        if (id > maxId) maxId = id
        todoModel.append({ itemId: id, text: txt, done: done, doneAt: doneAt, dueAt: dueAt, notified: notified })
      }
      root.nextId = maxId + 1
      if (pruned) saveItems()
    } catch (e) {}
  }

  function saveItems() {
    var out = []
    for (var i = 0; i < todoModel.count; i++) {
      var row = todoModel.get(i)
      if (!row) continue
      out.push({
        id: row.itemId,
        text: row.text,
        done: !!row.done,
        doneAt: row.done ? Number(row.doneAt || 0) : 0,
        dueAt: Number(row.dueAt || 0),
        notified: !!row.notified
      })
    }
    var json = JSON.stringify({ items: out }, null, 2) + "\n"
    Util.execArgv(["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf "%s" "$2" > "$1"', "sh", root.dataPath, json])
  }

  function addTask(rawText) {
    var clean = String(rawText || "").replace(/\s+/g, " ").trim().slice(0, 240)
    if (!clean) return
    var info = TimeParser.parseReminder(clean, root.pickedDateMs > 0 ? new Date(root.pickedDateMs) : new Date())
    var dueAt = info.dueAt || 0
    if (root.pickedDateMs > 0) {
      var pDate = new Date(root.pickedDateMs)
      if (info.hasTime) {
        var t = new Date(info.dueAt)
        dueAt = new Date(pDate.getFullYear(), pDate.getMonth(), pDate.getDate(), t.getHours(), t.getMinutes(), 0, 0).getTime()
      } else {
        dueAt = new Date(pDate.getFullYear(), pDate.getMonth(), pDate.getDate(), 9, 0, 0, 0).getTime()
      }
    }
    todoModel.append({ itemId: root.nextId++, text: clean, done: false, doneAt: 0, dueAt: dueAt, notified: false })
    taskInput.text = ""
    root.pickedDateMs = 0
    root.pickerOpen = false
    saveItems()
    if (!Style.reduceMotion) catHopAnim.restart()
    Qt.callLater(function() {
      if (tasksFlick && tasksCol && tasksCol.implicitHeight > tasksFlick.height)
        tasksFlick.contentY = Math.max(0, tasksCol.implicitHeight - tasksFlick.height)
    })
  }

  function toggleDoneTask(id) {
    for (var i = 0; i < todoModel.count; i++) {
      var row = todoModel.get(i)
      if (row.itemId === id) {
        var nextDone = !row.done
        var now = Date.now()
        root.nowMs = now
        todoModel.setProperty(i, "done", nextDone)
        todoModel.setProperty(i, "doneAt", nextDone ? now : 0)
        if (nextDone && !Style.reduceMotion) {
          catHopAnim.restart()
          catCheckAnim.restart()
        }
        saveItems()
        return
      }
    }
  }

  function copyTask(id, text) {
    var clean = String(text || "").trim()
    if (!clean) return
    Util.execArgv(["wl-copy", "--", clean])
    root.copiedItemId = id
    copiedTimer.restart()
  }

  function removeTaskById(id) {
    for (var i = 0; i < todoModel.count; i++) {
      if (todoModel.get(i).itemId === id) {
        todoModel.remove(i)
        break
      }
    }
    saveItems()
  }

  ListModel { id: todoModel }

  FileView {
    id: todoFile
    path: root.dataPath
    preload: true
    printErrors: false
    onLoaded: root.loadItems(text())
  }

  // Clears the mint COPIED flash after right-click copy.
  Timer {
    id: copiedTimer
    interval: 1100
    onTriggered: root.copiedItemId = -1
  }

  // Fires scheduled reminders on time & prunes expired 5h done items (only runs when needed).
  Timer {
    interval: 15000
    repeat: true
    running: root.doneCount > 0 || root.scheduledCount > 0
    onTriggered: root.checkRemindersAndExpiry()
  }

  // Subtle idle cat blink & tail wag (runs only while popup is open)
  Timer {
    interval: 340
    repeat: true
    running: root.popupOpen && !Style.reduceMotion
    onTriggered: {
      root.tailTick = (root.tailTick + 1) % 2
      root.blinking = (Math.floor(Date.now() / 340) % 9 === 0)
    }
  }

  SequentialAnimation {
    id: catHopAnim
    NumberAnimation { target: root; property: "catHopY"; from: 0; to: 10; duration: 120; easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "catHopY"; from: 10; to: 0; duration: 140; easing.type: Easing.InQuad }
    NumberAnimation { target: root; property: "catHopY"; from: 0; to: 4; duration: 85; easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "catHopY"; from: 4; to: 0; duration: 90; easing.type: Easing.InQuad }
  }

  ParallelAnimation {
    id: catCheckAnim
    NumberAnimation { target: root; property: "catCheckY"; from: 0; to: -18; duration: 520; easing.type: Easing.OutCubic }
    SequentialAnimation {
      NumberAnimation { target: root; property: "catCheckOpacity"; from: 0; to: 1; duration: 110 }
      PauseAnimation { duration: 180 }
      NumberAnimation { target: root; property: "catCheckOpacity"; from: 1; to: 0; duration: 230 }
    }
  }

  SequentialAnimation {
    running: root.popupOpen && root.allClear && !Style.reduceMotion
    loops: Animation.Infinite
    onRunningChanged: if (!running) root.breathOffset = 0
    NumberAnimation { target: root; property: "breathOffset"; from: 0; to: 1; duration: 1100; easing.type: Easing.InOutSine }
    NumberAnimation { target: root; property: "breathOffset"; from: 1; to: 0; duration: 1100; easing.type: Easing.InOutSine }
  }

  NumberAnimation {
    running: root.popupOpen && root.allClear && !Style.reduceMotion
    loops: Animation.Infinite
    target: root; property: "floatZ"; from: 0; to: 1; duration: 1900
  }

  // ---- Top-bar chip using WidgetButton so height & border match neighbors 100% ----
  WidgetButton {
    id: barBtn
    anchors.fill: parent
    bar: root.bar
    text: ""
    hasVisualContent: true
    keepSpace: true
    fixedWidth: Math.max(Style.space(28), chipRow.implicitWidth + Style.space(14))
    tooltipText: root.allClear ? "To-Do: All clear!" : ("To-Do: " + root.pendingCount + " left")
    onPressed: function() { root.toggle() }
  }

  Row {
    id: chipRow
    anchors.centerIn: barBtn
    z: 10
    spacing: Style.space(5)

    // A · Cat Clipboard pixel sprite (Task / Reminder / All Clear)
    Item {
      width: 16
      height: 15
      anchors.verticalCenter: parent.verticalCenter

      // Cat ears peaking over top of clipboard
      Rectangle { x: 2;  y: 0; width: 3; height: 2; color: "#f0be67" }
      Rectangle { x: 2;  y: 0; width: 2; height: 1; color: "#ffe4a3" }
      Rectangle { x: 9;  y: 0; width: 3; height: 2; color: "#f0be67" }
      Rectangle { x: 10; y: 0; width: 2; height: 1; color: "#ffe4a3" }

      // Cat head + visor eyes
      Rectangle { x: 2; y: 2; width: 10; height: 3; color: "#f0be67" }
      Rectangle { x: 4; y: 3; width: 2; height: 1; color: root.allClear ? "#b38cd9" : "#5ce1e6" }
      Rectangle { x: 8; y: 3; width: 2; height: 1; color: root.allClear ? "#b38cd9" : "#5ce1e6" }

      // Clipboard frame (mint when all clear, slate otherwise)
      Rectangle { x: 1; y: 5; width: 12; height: 10; color: root.allClear ? "#6fd6a7" : "#28305c" }
      Rectangle { x: 2; y: 6; width: 10; height: 8;  color: "#060812" }

      // Task lines inside clipboard
      Item {
        visible: !root.allClear
        anchors.fill: parent
        Rectangle { x: 3; y: 7;  width: 2; height: 2; color: "#6fd6a7" }
        Rectangle { x: 6; y: 7;  width: 5; height: 1; color: "#dfe6fa" }
        Rectangle { x: 3; y: 10; width: 2; height: 2; color: "#f0be67" }
        Rectangle { x: 6; y: 10; width: 4; height: 1; color: "#dfe6fa" }
        Rectangle { x: 3; y: 12; width: 2; height: 1; color: "#5ce1e6" }
        Rectangle { x: 6; y: 12; width: 5; height: 1; color: "#91a0c9" }
      }

      // Big mint checkmark when all clear
      Item {
        visible: root.allClear
        anchors.fill: parent
        Rectangle { x: 3; y: 10; width: 2; height: 2; color: "#6fd6a7" }
        Rectangle { x: 5; y: 11; width: 2; height: 2; color: "#6fd6a7" }
        Rectangle { x: 7; y: 9;  width: 2; height: 3; color: "#6fd6a7" }
        Rectangle { x: 9; y: 7;  width: 2; height: 3; color: "#6fd6a7" }
      }

      // Glowing cyan reminder pip when any scheduled reminder is pending
      Rectangle {
        visible: !root.allClear && root.scheduledCount > 0
        x: 12; y: 1; width: 4; height: 4; color: "#060812"
        Rectangle { x: 1; y: 1; width: 2; height: 2; color: "#5ce1e6" }
      }
    }

    Text {
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      text: root.allClear ? "✓" : String(root.pendingCount)
      color: root.allClear ? "#6fd6a7" : "#f0be67"
      font.family: Style.font.family
      font.pixelSize: Math.max(12, Style.font.caption)
      font.bold: true
    }
  }

  // ---- Interactive Wayland Overlay Popup ----
  PanelWindow {
    id: popupWin
    readonly property var parentScreen: root.QsWindow.window ? root.QsWindow.window.screen : null
    screen: parentScreen
    visible: root.popupOpen
    color: "transparent"

    WlrLayershell.namespace: "acid-todo-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.popupOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors { top: true; bottom: true; left: true; right: true }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    readonly property real chipCenterX: {
      if (!root.QsWindow.window) return screen ? screen.width / 2 : 960
      var p = barBtn.mapToItem(root.QsWindow.window.contentItem, barBtn.width / 2, barBtn.height)
      return p.x
    }
    readonly property real cardWidth: Style.space(452)
    readonly property real barTopOffset: (root.bar ? root.bar.barSize : Style.space(28)) + Style.gapsOut + 14

    Item {
      id: cardContainer
      width: popupWin.cardWidth + 4
      height: cardBox.height + 24
      x: {
        var sw = popupWin.screen ? popupWin.screen.width : 1920
        var desired = Math.round(popupWin.chipCenterX - popupWin.cardWidth / 2)
        return Math.max(Style.gapsOut, Math.min(sw - width - Style.gapsOut, desired))
      }
      y: Math.round(popupWin.barTopOffset - 16)

      MouseArea { anchors.fill: parent; onClicked: {} }

      // Hard pixel drop shadow
      Rectangle {
        x: 4
        y: 20
        width: cardBox.width
        height: cardBox.height
        radius: 0
        color: "#03040a"
      }

      // Perched Golden Dock Cat
      Item {
        id: perchedCat
        z: 5
        x: cardBox.width - 54
        y: Math.round(2 - root.catHopY)
        width: 34
        height: 16

        Text {
          textFormat: Text.PlainText
          visible: root.catCheckOpacity > 0.02
          x: 11
          y: Math.round(-6 + root.catCheckY)
          opacity: root.catCheckOpacity
          text: "✓"
          color: "#6fd6a7"
          font.family: Style.font.family
          font.pixelSize: 13
          font.bold: true
        }

        Text {
          textFormat: Text.PlainText
          visible: root.allClear
          x: 24 + Math.round(root.floatZ * 5)
          y: -4 - Math.round(root.floatZ * 12)
          opacity: Style.reduceMotion ? 1 : (root.floatZ < 0.2 ? root.floatZ * 5 : (root.floatZ > 0.7 ? (1 - root.floatZ) / 0.3 : 1))
          text: "z"
          color: "#ffe4a3"
          font.family: Style.font.family
          font.pixelSize: 11
          font.bold: true
        }

        Item {
          anchors.fill: parent
          visible: root.allClear
          Rectangle { x: 0; y: 12; width: 32; height: 4; color: "#6f7ba8" }
          Rectangle { x: 1; y: 12; width: 30; height: 1; color: "#dfe6fa" }
          Rectangle { x: 5; y: 5 - Math.round(root.breathOffset); width: 5; height: 3; color: "#f0be67" }
          Rectangle { x: 22; y: 5 - Math.round(root.breathOffset); width: 5; height: 3; color: "#f0be67" }
          Rectangle { x: 4; y: 7 - Math.round(root.breathOffset); width: 24; height: 6 + Math.round(root.breathOffset); color: "#f0be67" }
          Rectangle { x: 4; y: 7 - Math.round(root.breathOffset); width: 24; height: 1; color: "#ffe4a3" }
          Rectangle { x: 8; y: 9 - Math.round(root.breathOffset); width: 16; height: 3; color: "#060812" }
          Rectangle { x: 10; y: 10 - Math.round(root.breathOffset); width: 4; height: 1; color: "#b38cd9" }
          Rectangle { x: 18; y: 10 - Math.round(root.breathOffset); width: 4; height: 1; color: "#b38cd9" }
        }

        Item {
          anchors.fill: parent
          visible: !root.allClear
          Rectangle { x: -4; y: 9 + root.tailTick * 2; width: 6; height: 3; color: "#f0be67" }
          Rectangle { x: 2;  y: 0; width: 5; height: 4; color: "#f0be67" }
          Rectangle { x: 2;  y: 0; width: 5; height: 1; color: "#ffe4a3" }
          Rectangle { x: 21; y: 0; width: 5; height: 4; color: "#f0be67" }
          Rectangle { x: 21; y: 0; width: 5; height: 1; color: "#ffe4a3" }
          Rectangle { x: 1; y: 4; width: 26; height: 12; color: "#f0be67" }
          Rectangle { x: 1; y: 4; width: 26; height: 1; color: "#ffe4a3" }
          Rectangle { x: 5; y: 7; width: 18; height: 6; color: "#060812" }
          Rectangle { x: 8;  y: root.blinking ? 10 : 8; width: 4; height: root.blinking ? 1 : 3; color: "#5ce1e6" }
          Rectangle { x: 16; y: root.blinking ? 10 : 8; width: 4; height: root.blinking ? 1 : 3; color: "#5ce1e6" }
        }
      }

      Rectangle {
        id: cardBox
        x: 0
        y: 16
        width: popupWin.cardWidth
        height: contentCol.implicitHeight
        radius: 0
        color: "#0f1226"
        border.width: 2
        border.color: "#28305c"

        Rectangle {
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: 2
          color: root.allClear ? "#6fd6a7" : "#f0be67"
        }

        Column {
          id: contentCol
          width: parent.width

          // Header
          Rectangle {
            width: parent.width
            height: Style.space(34)
            color: "#141933"

            Rectangle {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: "#28305c"
            }

            Text {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "◆ TASKS"
              color: root.allClear ? "#6fd6a7" : "#f0be67"
              font.family: Style.font.family
              font.pixelSize: 15
              font.bold: true
            }

            Row {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(11)
              anchors.verticalCenter: parent.verticalCenter
              spacing: 6

              Rectangle {
                visible: root.doneCount > 0
                width: doneChipTxt.implicitWidth + 10
                height: Style.space(19)
                color: "#060812"
                border.width: 1
                border.color: "#6fd6a7"

                Text {
                  id: doneChipTxt
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: "✓ " + root.doneCount + " · 5H"
                  color: "#6fd6a7"
                  font.family: Style.font.family
                  font.pixelSize: 12
                  font.bold: true
                }
              }

              Rectangle {
                width: cntTxt.implicitWidth + 10
                height: Style.space(19)
                color: "#060812"
                border.width: 1
                border.color: root.allClear ? "#6fd6a7" : "#f0be67"

                Text {
                  id: cntTxt
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: root.allClear ? "ALL CLEAR" : (root.pendingCount + " LEFT")
                  color: root.allClear ? "#6fd6a7" : "#f0be67"
                  font.family: Style.font.family
                  font.pixelSize: 12
                  font.bold: true
                }
              }
            }
          }

          // Tasks list
          Item {
            id: listContainer
            width: parent.width
            implicitHeight: !root.hasAnyItems ? Style.space(54) : Math.min(Style.space(310), tasksCol.implicitHeight + Style.space(16))
            clip: true

            Text {
              anchors.centerIn: parent
              visible: !root.hasAnyItems
              textFormat: Text.PlainText
              text: "All clear · cat is napping zZ"
              color: "#b4c2e8"
              font.family: Style.font.family
              font.pixelSize: 13
              font.bold: true
            }

            Flickable {
              id: tasksFlick
              anchors.fill: parent
              anchors.margins: Style.space(8)
              visible: root.hasAnyItems
              contentHeight: tasksCol.implicitHeight
              clip: true

              Column {
                id: tasksCol
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: todoModel

                  delegate: Rectangle {
                    id: taskRow
                    required property int index
                    required property int itemId
                    required property string text
                    required property bool done
                    required property double doneAt
                    required property double dueAt
                    required property bool notified

                    readonly property bool rtl: root.isRtlText(taskRow.text)
                    readonly property bool hasDue: taskRow.dueAt > 0
                    readonly property string dueText: taskRow.hasDue ? root.dueLabel(taskRow.dueAt) : ""
                    readonly property bool isOverdue: taskRow.hasDue && !taskRow.done && (taskRow.notified || root.nowMs >= taskRow.dueAt)
                    readonly property bool isCopied: root.copiedItemId === taskRow.itemId
                    readonly property color rowBg: taskRow.isCopied ? "#102822" : (taskRow.done ? "#0d1c1c" : (taskRow.isOverdue ? "#23141c" : (rowHover.hovered ? "#0e172c" : "#0a0c1a")))
                    readonly property real overflowPx: Math.max(0, taskTxt.implicitWidth - taskViewport.width)
                    readonly property bool overflows: overflowPx > 2
                    readonly property bool marqueeActive: taskRow.overflows && (rowHover.hovered || root.scrollItemId === taskRow.itemId)
                    property real scrollProgress: 0

                    // Strictly fixed height: NEVER shakes, NEVER duplicates, NEVER covers neighbors!
                    width: tasksCol.width
                    height: Style.space(34)
                    color: taskRow.rowBg
                    border.width: 1
                    border.color: taskRow.isCopied ? "#6fd6a7" : (taskRow.done ? "#3f8c70" : (taskRow.isOverdue ? "#e06c75" : (rowHover.hovered ? "#5ce1e6" : "#28305c")))
                    clip: true

                    Behavior on border.color {
                      ColorAnimation { duration: Style.duration(100) }
                    }

                    onMarqueeActiveChanged: {
                      if (!marqueeActive) {
                        marqueeAnim.stop()
                        scrollProgress = 0
                      } else if (!Style.reduceMotion) {
                        marqueeAnim.restart()
                      } else {
                        scrollProgress = 1
                      }
                    }

                    SequentialAnimation {
                      id: marqueeAnim
                      loops: Animation.Infinite
                      PauseAnimation { duration: 180 }
                      NumberAnimation {
                        target: taskRow
                        property: "scrollProgress"
                        from: 0
                        to: 1
                        duration: Math.max(850, Math.min(3400, Math.round(taskRow.overflowPx * 18)))
                        easing.type: Easing.Linear
                      }
                      PauseAnimation { duration: 750 }
                      NumberAnimation {
                        target: taskRow
                        property: "scrollProgress"
                        to: 0
                        duration: 420
                        easing.type: Easing.OutCubic
                      }
                      PauseAnimation { duration: 550 }
                    }

                    HoverHandler { id: rowHover }

                    Item {
                      id: chkArea
                      x: 0; y: 0
                      width: 30
                      height: taskRow.height

                      Rectangle {
                        x: 8
                        y: Math.round((parent.height - 16) / 2)
                        width: 16
                        height: 16
                        color: taskRow.done ? "#6fd6a7" : "#060812"
                        border.width: 2
                        border.color: taskRow.done ? "#6fd6a7" : (chkMouse.containsMouse ? "#6fd6a7" : "#8090bf")

                        Text {
                          visible: taskRow.done
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: "✓"
                          color: "#060812"
                          font.family: Style.font.family
                          font.pixelSize: 12
                          font.bold: true
                        }
                      }

                      MouseArea {
                        id: chkMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                          if (mouse.button === Qt.RightButton) root.copyTask(taskRow.itemId, taskRow.text)
                          else root.toggleDoneTask(taskRow.itemId)
                        }
                      }
                    }

                    MouseArea {
                      anchors.left: chkArea.right
                      anchors.right: rightCtrl.left
                      anchors.top: parent.top
                      anchors.bottom: parent.bottom
                      acceptedButtons: Qt.LeftButton | Qt.RightButton
                      cursorShape: Qt.PointingHandCursor
                      onClicked: function(mouse) {
                        if (mouse.button === Qt.RightButton) root.copyTask(taskRow.itemId, taskRow.text)
                        else root.toggleDoneTask(taskRow.itemId)
                      }
                    }

                    Text {
                      id: numTxt
                      x: 32
                      y: Math.round((parent.height - height) / 2)
                      textFormat: Text.PlainText
                      text: (taskRow.index + 1 < 10 ? "0" : "") + (taskRow.index + 1)
                      color: taskRow.done ? "#6fd6a7" : "#ffd580"
                      opacity: taskRow.done ? 0.85 : 1.0
                      font.family: Style.font.family
                      font.pixelSize: 13
                      font.bold: true
                    }

                    // Clipped single-line viewport with smooth in-row hover marquee for very long tasks
                    Item {
                      id: taskViewport
                      anchors.left: numTxt.right
                      anchors.leftMargin: 8
                      anchors.right: rightCtrl.left
                      anchors.rightMargin: 6
                      anchors.top: parent.top
                      anchors.topMargin: 1
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: 1
                      clip: true

                      Text {
                        id: taskTxt
                        readonly property real startX: taskRow.rtl ? (taskViewport.width - implicitWidth) : 0
                        readonly property real endX: taskRow.rtl ? 0 : (taskViewport.width - implicitWidth)
                        x: taskRow.overflows
                          ? Math.round(startX + (endX - startX) * taskRow.scrollProgress)
                          : (taskRow.rtl ? Math.round(taskViewport.width - implicitWidth) : 0)
                        y: Math.round((parent.height - height) / 2)
                        textFormat: Text.PlainText
                        text: taskRow.text
                        wrapMode: Text.NoWrap
                        elide: Text.ElideNone
                        color: taskRow.done ? "#6fd6a7" : "#eef3ff"
                        opacity: taskRow.done ? 0.78 : 1.0
                        font.family: taskRow.rtl ? "Vazirmatn NL" : Style.font.family
                        font.pixelSize: 13
                        font.bold: !taskRow.rtl
                        font.weight: taskRow.rtl ? Font.DemiBold : Font.Bold
                        font.strikeout: taskRow.done
                      }

                      // Soft edge fade on the clipped tail end (RTL fades left, LTR fades right)
                      Rectangle {
                        visible: taskRow.overflows && taskRow.scrollProgress < 0.96
                        width: 20
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.left: taskRow.rtl ? parent.left : undefined
                        anchors.right: taskRow.rtl ? undefined : parent.right
                        gradient: Gradient {
                          orientation: Gradient.Horizontal
                          GradientStop { position: 0.0; color: taskRow.rtl ? taskRow.rowBg : "transparent" }
                          GradientStop { position: 1.0; color: taskRow.rtl ? "transparent" : taskRow.rowBg }
                        }
                      }

                      // Soft edge fade on the scrolled-past start edge while panning
                      Rectangle {
                        visible: taskRow.overflows && taskRow.scrollProgress > 0.04
                        width: 20
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: taskRow.rtl ? parent.right : undefined
                        anchors.left: taskRow.rtl ? undefined : parent.left
                        gradient: Gradient {
                          orientation: Gradient.Horizontal
                          GradientStop { position: 0.0; color: taskRow.rtl ? "transparent" : taskRow.rowBg }
                          GradientStop { position: 1.0; color: taskRow.rtl ? taskRow.rowBg : "transparent" }
                        }
                      }
                    }

                    Row {
                      id: rightCtrl
                      anchors.right: parent.right
                      anchors.rightMargin: 7
                      y: Math.round((parent.height - height) / 2)
                      spacing: 5

                      // Right-click copied flash badge
                      Rectangle {
                        visible: taskRow.isCopied
                        anchors.verticalCenter: parent.verticalCenter
                        width: copiedBadgeTxt.implicitWidth + 8
                        height: 17
                        color: "#060812"
                        border.width: 1
                        border.color: "#6fd6a7"

                        Text {
                          id: copiedBadgeTxt
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: "COPIED"
                          color: "#6fd6a7"
                          font.family: Style.font.family
                          font.pixelSize: 10
                          font.bold: true
                        }
                      }

                      // Scheduled reminder badge (gold/cyan/coral)
                      Rectangle {
                        visible: !taskRow.isCopied && taskRow.hasDue && !taskRow.done && !rowHover.hovered
                        anchors.verticalCenter: parent.verticalCenter
                        width: dueTxt.implicitWidth + 8
                        height: 17
                        color: "#060812"
                        border.width: 1
                        border.color: taskRow.isOverdue ? "#e06c75" : "#5ce1e6"

                        Text {
                          id: dueTxt
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: taskRow.isOverdue ? "DUE" : ("󰥔 " + taskRow.dueText)
                          color: taskRow.isOverdue ? "#e06c75" : "#5ce1e6"
                          font.family: Style.font.family
                          font.pixelSize: 11
                          font.bold: true
                        }
                      }

                      // 5h done expiry timer
                      Text {
                        visible: !taskRow.isCopied && taskRow.done && !rowHover.hovered
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: root.formatTimeLeft(taskRow.doneAt)
                        color: "#6fd6a7"
                        font.family: Style.font.family
                        font.pixelSize: 11
                        font.bold: true
                      }

                      // Overflow scroll indicator (only shown when text genuinely exceeds the row)
                      Rectangle {
                        visible: !taskRow.isCopied && taskRow.overflows && !rowHover.hovered
                        width: 16; height: 16
                        color: "#060812"
                        border.width: 1
                        border.color: "#28305c"

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: "⋯"
                          color: "#5ce1e6"
                          font.family: Style.font.family
                          font.pixelSize: 11
                          font.bold: true
                        }
                      }

                      Item {
                        visible: !taskRow.isCopied && rowHover.hovered
                        width: 16; height: 16

                        Text {
                          anchors.centerIn: parent
                          textFormat: Text.PlainText
                          text: "✕"
                          color: delMouse.containsMouse ? "#e06c75" : "#91a0c9"
                          font.family: Style.font.family
                          font.pixelSize: 12
                          font.bold: true
                        }

                        MouseArea {
                          id: delMouse
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: root.removeTaskById(taskRow.itemId)
                        }
                      }
                    }
                  }
                }
              }
            }

            // Minimal 2px pixel scrollbar when list has more items than viewport height
            Rectangle {
              visible: root.hasAnyItems && tasksFlick.contentHeight > tasksFlick.height + 2
              anchors.right: parent.right
              anchors.rightMargin: 2
              width: 2
              y: tasksFlick.y + Math.round((tasksFlick.contentY / Math.max(1, tasksFlick.contentHeight)) * tasksFlick.height)
              height: Math.max(16, Math.round((tasksFlick.height / Math.max(1, tasksFlick.contentHeight)) * tasksFlick.height))
              color: "#5ce1e6"
              opacity: 0.65
            }
          }

          // Collapsible Mini Shamsi + Gregorian Date Picker (click 📅 button)
          Rectangle {
            visible: root.pickerOpen
            width: parent.width
            implicitHeight: calCol.implicitHeight + Style.space(14)
            color: "#080b18"

            Rectangle {
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: "#28305c"
            }

            Column {
              id: calCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(8)
              spacing: 6

              // Month navigation header
              Item {
                width: parent.width
                height: 22

                Rectangle {
                  anchors.left: parent.left
                  width: 24; height: 22
                  color: "#141933"; border.width: 1; border.color: "#28305c"
                  Text { anchors.centerIn: parent; text: "‹"; color: "#5ce1e6"; font.family: Style.font.family; font.pixelSize: 14; font.bold: true }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.stepMonth(-1) }
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: TimeParser.J_MONTHS_FULL[root.viewJm] + " " + root.viewJy
                  color: "#ffd580"
                  font.family: Style.font.family
                  font.pixelSize: 13
                  font.bold: true
                }

                Rectangle {
                  anchors.right: parent.right
                  width: 24; height: 22
                  color: "#141933"; border.width: 1; border.color: "#28305c"
                  Text { anchors.centerIn: parent; text: "›"; color: "#5ce1e6"; font.family: Style.font.family; font.pixelSize: 14; font.bold: true }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.stepMonth(1) }
                }
              }

              // Weekday header (Sat -> Fri)
              Row {
                width: parent.width
                Repeater {
                  model: ["Sh", "Ye", "Do", "Se", "Ch", "Pa", "Jo"]
                  Text {
                    required property string modelData
                    width: calCol.width / 7
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: modelData
                    color: modelData === "Jo" ? "#e06c75" : "#91a0c9"
                    font.family: Style.font.family
                    font.pixelSize: 11
                    font.bold: true
                  }
                }
              }

              // Days grid
              Grid {
                width: parent.width
                columns: 7
                rowSpacing: 3

                Repeater {
                  model: root.buildCalendarCells(root.viewJy, root.viewJm)
                  delegate: Item {
                    required property var modelData
                    width: calCol.width / 7
                    height: 24

                    Rectangle {
                      visible: modelData.day > 0
                      anchors.fill: parent
                      anchors.margins: 1
                      color: modelData.isSelected ? "#5ce1e6" : (modelData.isToday ? "#1a1f3d" : (dayMouse.containsMouse ? "#28305c" : "#0f1226"))
                      border.width: 1
                      border.color: modelData.isSelected ? "#5ce1e6" : (modelData.isToday ? "#f0be67" : "#1a1f3d")

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: modelData.day > 0 ? String(modelData.day) : ""
                        color: modelData.isSelected ? "#060812" : (modelData.isToday ? "#ffd580" : "#dfe6fa")
                        font.family: Style.font.family
                        font.pixelSize: 12
                        font.bold: true
                      }

                      MouseArea {
                        id: dayMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          root.pickedDateMs = modelData.ms
                          root.pickerOpen = false
                          Qt.callLater(function() { taskInput.forceActiveFocus() })
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          // Live parsed reminder preview chip (shows while typing "ساعت ۵.۳۰" or after picking a date)
          Rectangle {
            visible: root.liveParsed.dueAt > 0
            width: parent.width
            height: 24
            color: "#0b1424"

            Rectangle {
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: "#28305c"
            }

            Row {
              anchors.left: parent.left
              anchors.leftMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              spacing: 6

              Text {
                textFormat: Text.PlainText
                text: "󰥔 " + (root.liveParsed.label || "")
                color: "#5ce1e6"
                font.family: Style.font.family
                font.pixelSize: 12
                font.bold: true
              }

              Text {
                visible: root.pickedDateMs > 0
                textFormat: Text.PlainText
                text: TimeParser.formatDateLong(new Date(root.pickedDateMs))
                color: "#ffd580"
                font.family: Style.font.family
                font.pixelSize: 11
                font.bold: true
              }
            }

            Text {
              visible: root.pickedDateMs > 0
              anchors.right: parent.right
              anchors.rightMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "✕"
              color: "#e06c75"
              font.family: Style.font.family
              font.pixelSize: 11
              font.bold: true
              MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                cursorShape: Qt.PointingHandCursor
                onClicked: root.pickedDateMs = 0
              }
            }
          }

          // Bottom add-task input row + 📅 Shamsi Date Picker + [+]
          Rectangle {
            width: parent.width
            height: Style.space(44)
            color: "#0a0c1a"

            Rectangle {
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: "#28305c"
            }

            Row {
              anchors.fill: parent
              anchors.margins: Style.space(8)
              spacing: 6

              Rectangle {
                width: parent.width - 72
                height: parent.height
                color: "#060812"
                border.width: 1
                border.color: taskInput.activeFocus ? "#f0be67" : "#28305c"

                Text {
                  visible: taskInput.text.length === 0
                  anchors.left: parent.left
                  anchors.leftMargin: 10
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "Task or \"saat 5:30\"..."
                  color: "#7f8cb8"
                  font.family: Style.font.family
                  font.pixelSize: 12
                  font.bold: true
                }

                TextInput {
                  id: taskInput
                  anchors.fill: parent
                  anchors.leftMargin: 10
                  anchors.rightMargin: 10
                  verticalAlignment: TextInput.AlignVCenter
                  color: "#eef3ff"
                  selectionColor: "#28305c"
                  selectedTextColor: "#ffd580"
                  font.family: root.isRtlText(text) ? "Vazirmatn NL" : Style.font.family
                  font.pixelSize: 13
                  font.bold: !root.isRtlText(text)
                  font.weight: root.isRtlText(text) ? Font.DemiBold : Font.Bold
                  clip: true
                  maximumLength: 240
                  horizontalAlignment: root.isRtlText(text) ? TextInput.AlignRight : TextInput.AlignLeft
                  Keys.onReturnPressed: root.addTask(taskInput.text)
                  Keys.onEnterPressed: root.addTask(taskInput.text)
                  Keys.onEscapePressed: root.close()
                }
              }

              // Mini Shamsi Calendar toggle button
              Rectangle {
                width: 30
                height: parent.height
                color: root.pickerOpen || root.pickedDateMs > 0 ? "#1a2f3d" : (calBtnMouse.containsMouse ? "#28305c" : "#141933")
                border.width: 1
                border.color: root.pickerOpen || root.pickedDateMs > 0 ? "#5ce1e6" : "#28305c"

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "󰃭"
                  color: root.pickerOpen || root.pickedDateMs > 0 ? "#5ce1e6" : "#ffd580"
                  font.family: Style.font.family
                  font.pixelSize: 15
                }

                MouseArea {
                  id: calBtnMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.pickerOpen = !root.pickerOpen
                    if (root.pickerOpen) root.syncPickerToNow()
                  }
                }
              }

              Rectangle {
                width: 30
                height: parent.height
                color: addMouse.containsMouse ? "#28305c" : "#1a1f3d"
                border.width: 1
                border.color: "#f0be67"

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "+"
                  color: "#f0be67"
                  font.family: Style.font.family
                  font.pixelSize: 16
                  font.bold: true
                }

                MouseArea {
                  id: addMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.addTask(taskInput.text)
                }
              }
            }
          }
        }
      }
    }
  }

  ShellIpc {
    target: "acid.todo"
    function toggle(): void { root.toggle() }
    function open(): void { root.popupOpen = true }
    function close(): void { root.close() }
    function toggleCalendar(): void { root.pickerOpen = !root.pickerOpen; if (root.pickerOpen) root.syncPickerToNow() }
    function add(text: string): void { root.addTask(text) }
    function check(num: string): void {
      var idx = parseInt(num, 10) - 1
      if (!isNaN(idx) && idx >= 0 && idx < todoModel.count)
        root.toggleDoneTask(todoModel.get(idx).itemId)
    }
    function expand(num: string): void {
      var idx = parseInt(num, 10) - 1
      if (!isNaN(idx) && idx >= 0 && idx < todoModel.count) {
        var id = todoModel.get(idx).itemId
        root.scrollItemId = (root.scrollItemId === id) ? -1 : id
      }
    }
    function remove(num: string): void {
      var idx = parseInt(num, 10) - 1
      if (!isNaN(idx) && idx >= 0 && idx < todoModel.count)
        root.removeTaskById(todoModel.get(idx).itemId)
    }
    function clear(): void {
      todoModel.clear()
      root.pickedDateMs = 0
      root.saveItems()
    }
    function doneByText(text: string): void {
      var needle = String(text || "").trim()
      if (!needle) return
      for (var i = 0; i < todoModel.count; i++) {
        var row = todoModel.get(i)
        if (!row.done && String(row.text || "").trim() === needle) {
          root.toggleDoneTask(row.itemId)
          return
        }
      }
      for (var j = 0; j < todoModel.count; j++) {
        var row2 = todoModel.get(j)
        if (!row2.done && row2.notified && String(row2.text || "").indexOf(needle) >= 0) {
          root.toggleDoneTask(row2.itemId)
          return
        }
      }
    }
    function snoozeByText(text: string, mins: string): void {
      var needle = String(text || "").trim()
      var m = parseInt(mins, 10)
      if (!needle || isNaN(m) || m <= 0) m = 10
      var target = Date.now() + m * 60 * 1000
      for (var i = 0; i < todoModel.count; i++) {
        var row = todoModel.get(i)
        if (!row.done && String(row.text || "").trim() === needle) {
          todoModel.setProperty(i, "dueAt", target)
          todoModel.setProperty(i, "notified", false)
          root.saveItems()
          return
        }
      }
    }
    function count(): string { return String(root.pendingCount) }
    function parseTest(text: string): string {
      return JSON.stringify(TimeParser.parseReminder(text, new Date()))
    }
  }
}

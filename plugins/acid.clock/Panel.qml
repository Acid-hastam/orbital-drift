import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The clock's calendar popup: a quiet month grid with both Gregorian and
// Shamsi (Iranian Solar Hijri) calendars in clean Latin/Finglish typography.
//
// BarWidget.qml owns the bar label and hands this panel the button to
// anchor against.
Panel {
  id: root
  moduleName: "acid.clock"
  ipcTarget: "omarchy.clock"
  manageIpc: false

  property var anchorItem: null

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // ---- Today. The wall clock keeps this honest across midnight so the
  //      highlight rolls over without the panel being reopened.
  property date today: new Date()
  readonly property string todayKey: Model.keyForDate(today)
  readonly property var todayJalali: Model.gregorianToJalali(today.getFullYear(), today.getMonth(), today.getDate())

  // ---- Calendar system: "gregorian" or "jalali" (Shamsi).
  readonly property string calendarSystem: Model.sanitizeCalendarSystem(setting("calendarSystem", "gregorian"))
  readonly property bool isShamsi: calendarSystem === "jalali"
  readonly property bool showSecondaryDates: setting("showSecondaryDates", true) !== false

  // The month on screen, stored in the active calendar's coordinates.
  property int viewYear: isShamsi ? todayJalali.year : today.getFullYear()
  property int viewMonth: isShamsi ? todayJalali.month : today.getMonth()
  property real wheelAccumulator: 0

  readonly property bool viewingCurrentMonth: isShamsi
    ? (viewYear === todayJalali.year && viewMonth === todayJalali.month)
    : (viewYear === today.getFullYear() && viewMonth === today.getMonth())

  // Pinned to today in the active calendar system.
  readonly property real yearDone: isShamsi
    ? Model.jalaliYearProgress(todayJalali.year, todayJalali.month, todayJalali.day)
    : Model.yearProgress(today.getFullYear(), today.getMonth(), today.getDate())
  readonly property int yearDonePercent: isShamsi
    ? Model.jalaliYearProgressPercent(todayJalali.year, todayJalali.month, todayJalali.day)
    : Model.yearProgressPercent(today.getFullYear(), today.getMonth(), today.getDate())
  readonly property int activeTodayYear: isShamsi ? todayJalali.year : today.getFullYear()

  // Memento mori: stored in Gregorian year so switching calendar systems
  // never invalidates a saved birthYear.
  readonly property int birthYear: Model.parseBirthYear(setting("birthYear", 0), today.getFullYear())
  readonly property int age: Model.ageFromBirthYear(birthYear, today.getFullYear())
  readonly property int lifeExpectancy: Model.parseLifeExpectancy(setting("lifeExpectancy", 0))
  readonly property real lifeDone: Model.lifeProgress(age, lifeExpectancy)
  readonly property int lifeDonePercent: Model.lifeProgressPercent(age, lifeExpectancy)
  property bool editingLife: false

  // Week start is stored independently for each calendar system:
  // Gregorian follows the locale default (usually Monday), Shamsi defaults to Saturday.
  readonly property var labelLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property int weekStart: isShamsi
    ? Model.normalizedWeekStart(setting("jalaliWeekStartDay", null), 6)
    : Model.normalizedWeekStart(setting("weekStartDay", null), labelLocale.firstDayOfWeek)
  readonly property int nextWeekStart: isShamsi
    ? Model.toggledJalaliWeekStart(weekStart)
    : Model.toggledWeekStart(weekStart)
  readonly property string nextWeekStartLabel: strings.t("calendar.weekdayLong." + nextWeekStart)

  readonly property var weekdays: Model.weekdayOrder(weekStart)
  readonly property var weeks: isShamsi
    ? Model.jalaliMonthGrid(viewYear, viewMonth, weekStart, todayKey)
    : Model.monthGrid(viewYear, viewMonth, weekStart, todayKey)

  readonly property string heroPrimaryText: isShamsi
    ? strings.t("calendar.dayMonth").arg(String(todayJalali.day)).arg(shamsiMonthName(todayJalali.month))
    : strings.t("calendar.dayMonth").arg(gregorianMonthName(today.getMonth())).arg(String(today.getDate()))

  readonly property string heroSecondaryText: isShamsi
    ? (Model.shamsiWeekdayName(today.getDay()) + " • " + strings.t("calendar.fullDate").arg(String(today.getDate())).arg(gregorianMonthName(today.getMonth())).arg(String(today.getFullYear())))
    : strings.t("calendar.fullDate").arg(String(todayJalali.day)).arg(shamsiMonthName(todayJalali.month)).arg(String(todayJalali.year))

  readonly property string monthYearLabel: isShamsi
    ? strings.t("calendar.monthYear").arg(shamsiMonthName(viewMonth)).arg(String(viewYear))
    : strings.t("calendar.monthYear").arg(gregorianMonthName(viewMonth)).arg(String(viewYear))

  readonly property string secondaryRangeLabel: {
    var range = Model.secondaryMonthRange(calendarSystem, viewYear, viewMonth)
    var sName = isShamsi ? gregorianMonthName(range.startMonth) : shamsiMonthName(range.startMonth)
    var eName = isShamsi ? gregorianMonthName(range.endMonth) : shamsiMonthName(range.endMonth)
    if (range.startYear === range.endYear && range.startMonth === range.endMonth)
      return strings.t("calendar.rangeSingle").arg(sName).arg(String(range.startYear))
    if (range.startYear === range.endYear)
      return strings.t("calendar.rangeSameYear").arg(sName).arg(eName).arg(String(range.endYear))
    return strings.t("calendar.rangeCrossYear").arg(sName).arg(String(range.startYear)).arg(eName).arg(String(range.endYear))
  }

  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int cellWidth: Style.space(36)
  readonly property int cellHeight: Style.space(25)
  readonly property int cellSpacing: Style.space(2)
  readonly property int weekColumnWidth: Style.space(18)
  readonly property int gutterWidth: Style.space(6)

  function shamsiMonthName(index) {
    return strings.t("calendar.shamsiMonth." + index)
  }

  function shamsiMonthShort(index) {
    return strings.t("calendar.shamsiMonthShort." + index)
  }

  function gregorianMonthName(index) {
    return strings.t("calendar.monthLong." + index)
  }

  function gregorianMonthShort(index) {
    return strings.t("calendar.monthShort." + index)
  }

  function weekdayLabel(weekday) {
    return strings.t("calendar.weekdayShort." + weekday)
  }

  function dayTooltipText(day) {
    var wd = isShamsi
      ? (Model.shamsiWeekdayName(day.weekday) + " (" + strings.t("calendar.weekdayLong." + day.weekday) + ")")
      : strings.t("calendar.weekdayLong." + day.weekday)
    var g = strings.t("calendar.fullDate").arg(String(day.day)).arg(gregorianMonthName(day.month)).arg(String(day.year))
    var j = strings.t("calendar.fullDate").arg(String(day.jDay)).arg(shamsiMonthName(day.jMonth)).arg(String(day.jYear))
    return isShamsi
      ? (wd + "\n" + j + "\n" + g)
      : (wd + "\n" + g + "\n" + j)
  }

  function open() {
    refresh()
    root.controller.show()
  }

  function close() {
    if (root.editingLife) root.cancelEditingLife()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function refresh() {
    root.today = new Date()
    root.goToToday()
  }

  function resync() {
    clock.resync()
  }

  function goToToday() {
    if (root.isShamsi) {
      var j = Model.gregorianToJalali(today.getFullYear(), today.getMonth(), today.getDate())
      root.viewYear = j.year
      root.viewMonth = j.month
    } else {
      root.viewYear = today.getFullYear()
      root.viewMonth = today.getMonth()
    }
  }

  function moveMonth(delta) {
    var next = root.isShamsi
      ? Model.stepJalaliMonth(viewYear, viewMonth, delta)
      : Model.stepMonth(viewYear, viewMonth, delta)
    root.viewYear = next.year
    root.viewMonth = next.month
  }

  function moveYear(delta) {
    moveMonth(delta * 12)
  }

  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]

    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function setCalendarSystem(system) {
    var next = Model.sanitizeCalendarSystem(system)
    if (next === root.calendarSystem) return

    var wasCurrent = root.viewingCurrentMonth
    var anchorYear = root.viewYear
    var anchorMonth = root.viewMonth

    persistSettings({ calendarSystem: next })

    if (wasCurrent) {
      if (next === "jalali") {
        var tj = Model.gregorianToJalali(today.getFullYear(), today.getMonth(), today.getDate())
        root.viewYear = tj.year
        root.viewMonth = tj.month
      } else {
        root.viewYear = today.getFullYear()
        root.viewMonth = today.getMonth()
      }
      return
    }

    // Preserve the approximate month being browsed when switching systems.
    if (next === "jalali") {
      var mappedJ = Model.gregorianToJalali(anchorYear, anchorMonth, 15)
      root.viewYear = mappedJ.year
      root.viewMonth = mappedJ.month
    } else {
      var mappedG = Model.jalaliToGregorian(anchorYear, anchorMonth, 15)
      root.viewYear = mappedG.year
      root.viewMonth = mappedG.month
    }
  }

  function toggleCalendarSystem() {
    setCalendarSystem(Model.toggledCalendarSystem(root.calendarSystem))
  }

  function toggleSecondaryDates() {
    persistSettings({ showSecondaryDates: !root.showSecondaryDates })
  }

  function setWeekStart(day) {
    var next = Model.normalizedWeekStart(day, root.weekStart)
    if (next === root.weekStart) return
    if (root.isShamsi)
      persistSettings({ jalaliWeekStartDay: Model.weekStartSettingName(next) })
    else
      persistSettings({ weekStartDay: Model.weekStartSettingName(next) })
  }

  function toggleWeekStart() {
    setWeekStart(root.nextWeekStart)
  }

  function startEditingLife() {
    root.editingLife = true
    Qt.callLater(function() {
      var content = panel.loadedContent
      if (!content) return
      var bornField = content.bornField
      var expectancyField = content.expectancyField
      bornField.text = root.birthYear > 0 ? String(root.birthYear) : ""
      expectancyField.text = String(root.lifeExpectancy)
      bornField.selectAll()
      bornField.forceActiveFocus()
    })
  }

  function cancelEditingLife() {
    root.editingLife = false
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  function handleLifeKey(event, other) {
    if (event.key === Qt.Key_Escape) {
      root.cancelEditingLife()
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.commitLife()
      event.accepted = true
    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      other.selectAll()
      other.forceActiveFocus()
      event.accepted = true
    }
  }

  function clearLife() {
    if (root.birthYear <= 0) return
    persistSettings({ birthYear: 0 })
  }

  function commitLife() {
    var content = panel.loadedContent
    if (!content) return
    var bornField = content.bornField
    var expectancyField = content.expectancyField
    var born = Model.parseBirthYear(bornField.text, today.getFullYear())
    var span = Model.parseLifeExpectancy(expectancyField.text)
    if (born !== root.birthYear || span !== root.lifeExpectancy)
      persistSettings({ birthYear: born, lifeExpectancy: span })
    cancelEditingLife()
  }

  WallClock {
    id: clock
    onDateChanged: {
      if (Model.keyForDate(clock.date) === String(root.todayKey)) return
      var followToday = root.viewingCurrentMonth
      root.today = clock.date
      if (followToday) root.goToToday()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(516))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias bornField: bornField
      property alias expectancyField: expectancyField
      implicitHeight: calendarColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editingLife
      onMoveRequested: function(dx, dy) {
        if (dx !== 0) root.moveMonth(dx)
        if (dy !== 0) root.moveYear(dy)
      }
      onActivateRequested: root.goToToday()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "[") root.moveMonth(-1)
        else if (t === "]") root.moveMonth(1)
        else if (t === "{") root.moveYear(-1)
        else if (t === "}") root.moveYear(1)
        else if (t === "t" || t === "T") root.goToToday()
        else if (t === "w" || t === "W") root.toggleWeekStart()
        else if (t === "c" || t === "C" || t === "s" || t === "S") root.toggleCalendarSystem()
        else if (t === "d" || t === "D") root.toggleSecondaryDates()
      }

      Flickable {
        id: calendarScroll
        anchors.fill: parent
        contentWidth: calendarColumn.width
        contentHeight: calendarColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height || contentWidth > width

        Column {
          id: calendarColumn
          width: calendarScroll.width
          spacing: Style.space(6)

          // ---- Almanac Deck top header strip.
          Column {
            width: parent.width
            spacing: Style.space(4)

            Item {
              width: parent.width
              height: Style.space(20)

              Text {
                textFormat: Text.PlainText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "◈ " + (root.isShamsi ? "ALMANAC · SHAMSI" : "ALMANAC · GREGORIAN")
                color: Commons.Color.accent
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1
              }

              Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: yrBadgeText.implicitWidth + Style.space(10)
                height: Style.space(18)
                radius: 0
                color: "#060812"
                border.width: 1
                border.color: "#5ce1e6"

                Text {
                  id: yrBadgeText
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: String(root.yearDonePercent) + "% YR"
                  color: "#5ce1e6"
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }

            Rectangle {
              width: parent.width
              height: 2
              color: Commons.Color.accent
            }
          }

          // ---- Hybrid: A · Split Pocket Deck (2-col compact) + D · Constellation & Comet animations.
          Row {
            width: parent.width
            spacing: Style.space(14)

            // LEFT COLUMN: Constellation sky hero + comet year bar + compact Greg/Shamsi switcher.
            Column {
              width: Style.space(156)
              spacing: Style.space(6)

              Rectangle {
                id: heroConstellation
                width: parent.width
                height: Style.space(148)
                radius: 0
                color: "#0a0c1a"
                border.width: 1
                border.color: "#3d5a80"
                clip: true

                // Connected pulsing constellation lines (top & bottom wings).
                Item {
                  anchors.fill: parent
                  SequentialAnimation on opacity {
                    running: root.opened && !Style.reduceMotion
                    loops: Animation.Infinite
                    NumberAnimation { from: 0.35; to: 1.0; duration: 1500; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.0; to: 0.35; duration: 1500; easing.type: Easing.InOutSine }
                  }
                  Rectangle { x: 14; y: 18; width: 28; height: 1; rotation: 22; transformOrigin: Item.TopLeft; color: "#5ce1e6" }
                  Rectangle { x: 40; y: 29; width: 22; height: 1; rotation: -30; transformOrigin: Item.TopLeft; color: "#5ce1e6" }
                  Rectangle { x: 96; y: 26; width: 24; height: 1; rotation: 18; transformOrigin: Item.TopLeft; color: "#b38cd9" }
                  Rectangle { x: 119; y: 33; width: 24; height: 1; rotation: -26; transformOrigin: Item.TopLeft; color: "#b38cd9" }
                  Rectangle { x: 18; y: 126; width: 30; height: 1; rotation: -18; transformOrigin: Item.TopLeft; color: "#f0be67" }
                  Rectangle { x: 46; y: 117; width: 22; height: 1; rotation: 26; transformOrigin: Item.TopLeft; color: "#f0be67" }
                  Rectangle { x: 92; y: 120; width: 24; height: 1; rotation: -22; transformOrigin: Item.TopLeft; color: "#6cb4f5" }
                  Rectangle { x: 114; y: 111; width: 24; height: 1; rotation: 28; transformOrigin: Item.TopLeft; color: "#6cb4f5" }
                }

                // Visible pixel cross-sparkle star top-left (cyan).
                Item {
                  x: 11; y: 14; width: 7; height: 7
                  Rectangle { x: 3; y: 0; width: 1; height: 7; color: "#5ce1e6" }
                  Rectangle { x: 0; y: 3; width: 7; height: 1; color: "#5ce1e6" }
                  Rectangle { x: 2; y: 2; width: 3; height: 3; color: "#f4f7ff" }
                  SequentialAnimation on opacity {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 0.25; to: 1.0; duration: 950; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.0; to: 0.25; duration: 950; easing.type: Easing.InOutSine }
                  }
                  SequentialAnimation on scale {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 0.7; to: 1.25; duration: 950; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.25; to: 0.7; duration: 950; easing.type: Easing.InOutSine }
                  }
                }

                // Small vertex star top-left inner.
                Rectangle {
                  x: 38; y: 27; width: 4; height: 4; color: "#dfe6fa"
                  SequentialAnimation on opacity {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.2; duration: 1200; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.2; to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
                  }
                }

                // Visible pixel cross-sparkle star top-right (lavender).
                Item {
                  x: 137; y: 18; width: 7; height: 7
                  Rectangle { x: 3; y: 0; width: 1; height: 7; color: "#b38cd9" }
                  Rectangle { x: 0; y: 3; width: 7; height: 1; color: "#b38cd9" }
                  Rectangle { x: 2; y: 2; width: 3; height: 3; color: "#f4f7ff" }
                  SequentialAnimation on opacity {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.2; duration: 1100; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.2; to: 1.0; duration: 1100; easing.type: Easing.InOutSine }
                  }
                  SequentialAnimation on scale {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 1.2; to: 0.7; duration: 1100; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.7; to: 1.2; duration: 1100; easing.type: Easing.InOutSine }
                  }
                }

                // Floating pixel ringed planet in upper-center sky.
                Item {
                  id: miniSaturn
                  x: 68; y: 15; width: 22; height: 12
                  SequentialAnimation on y {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 13; to: 19; duration: 2200; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 19; to: 13; duration: 2200; easing.type: Easing.InOutSine }
                  }
                  Rectangle { x: 6; y: 1; width: 10; height: 10; color: "#6cb4f5" }
                  Rectangle { x: 8; y: 2; width: 4; height: 4; color: "#dfe6fa" }
                  Rectangle { x: 1; y: 5; width: 20; height: 2; color: "#f0be67" }
                  Rectangle { x: 14; y: 2; width: 2; height: 2; color: "#3d5a80" }
                }

                // Periodic diagonal pixel shooting star above date.
                Item {
                  id: clkMeteor
                  x: 162; y: 6; width: 28; height: 10; opacity: 0
                  Rectangle { x: 0; y: 7; width: 4; height: 3; color: "#fff0b3" }
                  Rectangle { x: 4; y: 5; width: 6; height: 2; color: "#5ce1e6"; opacity: 0.9 }
                  Rectangle { x: 10; y: 3; width: 8; height: 2; color: "#6cb4f5"; opacity: 0.55 }
                  Rectangle { x: 18; y: 1; width: 8; height: 1; color: "#b38cd9"; opacity: 0.3 }
                  ParallelAnimation {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    SequentialAnimation {
                      PauseAnimation { duration: 1800 }
                      NumberAnimation { target: clkMeteor; property: "opacity"; from: 0; to: 1; duration: 120 }
                      NumberAnimation { target: clkMeteor; property: "opacity"; from: 1; to: 0; duration: 780 }
                    }
                    SequentialAnimation {
                      PauseAnimation { duration: 1800 }
                      NumberAnimation { target: clkMeteor; property: "x"; from: 158; to: -32; duration: 900; easing.type: Easing.InQuad }
                    }
                    SequentialAnimation {
                      PauseAnimation { duration: 1800 }
                      NumberAnimation { target: clkMeteor; property: "y"; from: 4; to: 42; duration: 900; easing.type: Easing.InQuad }
                    }
                  }
                }

                // Visible pixel cross-sparkle star bottom-left (gold).
                Item {
                  x: 15; y: 123; width: 7; height: 7
                  Rectangle { x: 3; y: 0; width: 1; height: 7; color: "#f0be67" }
                  Rectangle { x: 0; y: 3; width: 7; height: 1; color: "#f0be67" }
                  Rectangle { x: 2; y: 2; width: 3; height: 3; color: "#fff0b3" }
                  SequentialAnimation on opacity {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 0.3; to: 1.0; duration: 1050; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.0; to: 0.3; duration: 1050; easing.type: Easing.InOutSine }
                  }
                  SequentialAnimation on scale {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 0.75; to: 1.25; duration: 1050; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.25; to: 0.75; duration: 1050; easing.type: Easing.InOutSine }
                  }
                }

                // Bottom sweeping golden horizon comet dot.
                Item {
                  id: bottomSweep
                  y: 118; x: 10; width: 14; height: 4
                  Rectangle { x: 10; y: 0; width: 4; height: 4; color: "#ffd580" }
                  Rectangle { x: 5; y: 1; width: 5; height: 2; color: "#5ce1e6"; opacity: 0.75 }
                  Rectangle { x: 0; y: 1; width: 5; height: 1; color: "#6cb4f5"; opacity: 0.35 }
                  ParallelAnimation {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    SequentialAnimation {
                      NumberAnimation { target: bottomSweep; property: "x"; from: -16; to: 160; duration: 3400; easing.type: Easing.InOutSine }
                    }
                    SequentialAnimation {
                      NumberAnimation { target: bottomSweep; property: "opacity"; from: 0.2; to: 1.0; duration: 600 }
                      PauseAnimation { duration: 2200 }
                      NumberAnimation { target: bottomSweep; property: "opacity"; from: 1.0; to: 0.2; duration: 600 }
                    }
                  }
                }

                // Visible pixel cross-sparkle star bottom-right (cyan/blue).
                Item {
                  x: 134; y: 121; width: 7; height: 7
                  Rectangle { x: 3; y: 0; width: 1; height: 7; color: "#6cb4f5" }
                  Rectangle { x: 0; y: 3; width: 7; height: 1; color: "#6cb4f5" }
                  Rectangle { x: 2; y: 2; width: 3; height: 3; color: "#dfe6fa" }
                  SequentialAnimation on opacity {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.25; duration: 1300; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.25; to: 1.0; duration: 1300; easing.type: Easing.InOutSine }
                  }
                  SequentialAnimation on scale {
                    running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                    NumberAnimation { from: 1.15; to: 0.7; duration: 1300; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.7; to: 1.15; duration: 1300; easing.type: Easing.InOutSine }
                  }
                }

                Column {
                  id: heroColumn
                  anchors.centerIn: parent
                  width: parent.width - 12
                  spacing: Style.space(4)

                  Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: heroRow.implicitWidth
                    height: heroRow.implicitHeight

                    Row {
                      id: heroRow
                      spacing: 5
                      Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: "★"
                        color: Commons.Color.accent
                        font.family: root.contentFontFamily
                        font.pixelSize: Style.font.body
                        SequentialAnimation on scale {
                          running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                          NumberAnimation { from: 0.85; to: 1.3; duration: 900; easing.type: Easing.InOutSine }
                          NumberAnimation { from: 1.3; to: 0.85; duration: 900; easing.type: Easing.InOutSine }
                        }
                        SequentialAnimation on opacity {
                          running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                          NumberAnimation { from: 0.65; to: 1.0; duration: 900; easing.type: Easing.InOutSine }
                          NumberAnimation { from: 1.0; to: 0.65; duration: 900; easing.type: Easing.InOutSine }
                        }
                      }
                      Text {
                        id: heroDate
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.heroPrimaryText
                        color: heroMouse.containsMouse ? Commons.Color.accent : "#f4f7ff"
                        font.family: root.contentFontFamily
                        font.pixelSize: 22
                        font.bold: true
                      }
                    }

                    MouseArea {
                      id: heroMouse
                      anchors.fill: parent
                      enabled: !root.viewingCurrentMonth
                      hoverEnabled: enabled
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.goToToday()
                      PanelToolTip { visible: heroMouse.containsMouse; text: Commons.I18n.t("clock.backToToday"); fontFamily: root.contentFontFamily }
                    }
                  }

                  Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    height: secondaryHeroText.implicitHeight + 2
                    Text {
                      id: secondaryHeroText
                      width: parent.width
                      horizontalAlignment: Text.AlignHCenter
                      wrapMode: Text.WordWrap
                      textFormat: Text.PlainText
                      text: root.heroSecondaryText
                      color: secondaryHeroMouse.containsMouse ? Commons.Color.accent : "#91a0c9"
                      font.family: root.contentFontFamily
                      font.pixelSize: Math.max(9, Style.font.caption - 1)
                    }
                    MouseArea {
                      id: secondaryHeroMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.toggleCalendarSystem()
                      PanelToolTip { visible: secondaryHeroMouse.containsMouse; text: root.isShamsi ? strings.t("calendar.switchToGregorian") : strings.t("calendar.switchToShamsi"); fontFamily: root.contentFontFamily }
                    }
                  }
                }
              }

              // Year progress rail with blinking golden comet tip.
              Item {
                id: yearBlock
                width: parent.width
                height: Style.space(22)

                TapHandler {
                  enabled: !root.editingLife
                  onDoubleTapped: root.startEditingLife()
                }

                Row {
                  visible: root.editingLife
                  anchors.centerIn: parent
                  spacing: 4
                  TextField { id: bornField; width: Style.space(52); placeholderText: "Yr"; foreground: root.contentForeground; font.family: root.contentFontFamily; inputMethodHints: Qt.ImhDigitsOnly; Keys.onPressed: function(event) { root.handleLifeKey(event, expectancyField) } }
                  TextField { id: expectancyField; width: Style.space(42); placeholderText: "90"; foreground: root.contentForeground; font.family: root.contentFontFamily; inputMethodHints: Qt.ImhDigitsOnly; Keys.onPressed: function(event) { root.handleLifeKey(event, bornField) } }
                }

                Column {
                  visible: !root.editingLife
                  width: parent.width
                  spacing: 3

                  Item {
                    width: parent.width
                    height: Style.space(11)
                    Text { id: yearLabel; textFormat: Text.PlainText; anchors.left: parent.left; text: String(root.activeTodayYear); color: "#91a0c9"; font.family: root.contentFontFamily; font.pixelSize: Math.max(9, Style.font.caption - 1) }
                    Text { id: yearPercent; textFormat: Text.PlainText; anchors.right: parent.right; text: String(root.yearDonePercent) + "%"; color: Commons.Color.accent; font.family: root.contentFontFamily; font.pixelSize: Math.max(9, Style.font.caption - 1); font.bold: true }
                  }

                  Rectangle {
                    id: yearTrack
                    width: parent.width
                    height: Style.space(8)
                    radius: 0
                    color: "#060812"
                    border.width: 1
                    border.color: "#28305c"

                    Rectangle {
                      width: Math.max(2, Math.round((parent.width - 2) * root.yearDone))
                      x: 1; y: 1; height: parent.height - 2; radius: 0
                      clip: true
                      gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#6cb4f5" }
                        GradientStop { position: 1.0; color: "#f0be67" }
                      }
                      Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

                      // Moving shimmer pulse along the filled year progress bar.
                      Rectangle {
                        id: barShimmer
                        width: 16; height: parent.height; color: "#fff0b3"; opacity: 0.55
                        NumberAnimation on x {
                          running: root.opened && !Style.reduceMotion; loops: Animation.Infinite
                          from: -16; to: yearTrack.width; duration: 2400; easing.type: Easing.InOutSine
                        }
                      }
                    }

                    Rectangle {
                      id: cometTip
                      width: 8; height: 8; radius: 0; y: 0
                      x: Math.max(0, Math.min(yearTrack.width - width, Math.round(yearTrack.width * root.yearDone) - 4))
                      color: "#fff0b3"
                      border.width: 1; border.color: "#f0be67"
                      SequentialAnimation on opacity {
                        running: root.opened && !Style.reduceMotion
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.35; to: 1.0; duration: 480; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.0; to: 0.35; duration: 480; easing.type: Easing.InOutSine }
                      }
                    }
                  }
                }
              }

              // Optional memento mori rail.
              Item {
                visible: root.birthYear > 0
                width: parent.width
                height: visible ? lifeBlock.height : 0
                Item {
                  id: lifeBlock
                  width: parent.width
                  height: Style.space(14)
                  Text { id: lifeLabel; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: Commons.I18n.t("clock.life"); textFormat: Text.PlainText; color: "#91a0c9"; font.family: root.contentFontFamily; font.pixelSize: 9 }
                  Text { id: lifePercent; textFormat: Text.PlainText; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: String(root.lifeDonePercent) + "%"; color: "#5ce1e6"; font.family: root.contentFontFamily; font.pixelSize: 9 }
                  Rectangle {
                    anchors.left: lifeLabel.right; anchors.right: lifePercent.left; anchors.leftMargin: 6; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                    height: 6; radius: 0; color: "#060812"; border.width: 1; border.color: "#28305c"
                    Rectangle { x: 1; y: 1; width: Math.max(0, Math.round((parent.width - 2) * root.lifeDone)); height: parent.height - 2; color: "#5ce1e6" }
                  }
                  TapHandler { onDoubleTapped: root.clearLife() }
                }
              }

              // Compact Greg | Shamsi switcher.
              Rectangle {
                id: switcher
                readonly property int optionWidth: Math.floor((parent.width - 4) / 2)
                readonly property int pad: 2
                width: parent.width
                height: Style.space(24)
                radius: 0
                color: "#060812"
                border.width: 1
                border.color: "#485182"

                Rectangle {
                  id: switcherThumb
                  y: switcher.pad
                  x: root.isShamsi ? (switcher.pad + switcher.optionWidth) : switcher.pad
                  width: switcher.optionWidth
                  height: switcher.height - switcher.pad * 2
                  radius: 0
                  color: Commons.Color.accent
                  border.width: 1; border.color: "#ffd580"
                  Behavior on x { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
                }

                Item {
                  x: switcher.pad; y: switcher.pad; width: switcher.optionWidth; height: switcher.height - switcher.pad * 2
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("calendar.gregorian"); color: !root.isShamsi ? "#060812" : (gregBtnMouse.containsMouse ? "#f4f7ff" : "#6f7ba8"); font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; font.bold: !root.isShamsi }
                  MouseArea { id: gregBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setCalendarSystem("gregorian") }
                }
                Item {
                  x: switcher.pad + switcher.optionWidth; y: switcher.pad; width: switcher.optionWidth; height: switcher.height - switcher.pad * 2
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("calendar.shamsi"); color: root.isShamsi ? "#060812" : (shamsiBtnMouse.containsMouse ? "#f4f7ff" : "#6f7ba8"); font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; font.bold: root.isShamsi }
                  MouseArea { id: shamsiBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setCalendarSystem("jalali") }
                }
              }
            }

            // RIGHT COLUMN: Compact 7x6 month grid + slim < DEY 1405 > bar.
            Column {
              width: parent.width - Style.space(156) - Style.space(14)
              spacing: Style.space(4)

              Item {
                width: parent.width
                height: gridColumn.height

                WheelHandler {
                  onWheel: function(event) {
                    var wheel = Util.wheelSteps(root.wheelAccumulator, event.angleDelta.y)
                    root.wheelAccumulator = wheel.remainder
                    if (wheel.steps !== 0) root.moveMonth(-wheel.steps)
                  }
                }

                Column {
                  id: gridColumn
                  anchors.horizontalCenter: parent.horizontalCenter
                  spacing: 2

                  Row {
                    id: headerRow
                    spacing: root.cellSpacing

                    Rectangle {
                      width: root.weekColumnWidth; height: Style.space(14); radius: 0
                      color: weekStartMouse.containsMouse ? "#1a1f3d" : "transparent"
                      Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("calendar.weekLabel"); color: "#6f7ba8"; font.family: root.contentFontFamily; font.pixelSize: 9; font.bold: true }
                      MouseArea { id: weekStartMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleWeekStart() }
                    }
                    Item { width: root.gutterWidth; height: Style.space(14) }
                    Repeater {
                      model: root.weekdays
                      Text {
                        textFormat: Text.PlainText; required property var modelData
                        width: root.cellWidth; height: Style.space(14)
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: root.weekdayLabel(modelData).slice(0, 2)
                        color: root.isShamsi && modelData === 5 ? "#b38cd9" : "#6f7ba8"
                        font.family: root.contentFontFamily; font.pixelSize: 9; font.bold: true
                      }
                    }
                  }

                  Repeater {
                    model: root.weeks
                    Row {
                      required property var modelData
                      spacing: root.cellSpacing

                      Text {
                        textFormat: Text.PlainText; width: root.weekColumnWidth; height: root.cellHeight
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: String(modelData.week); color: "#485182"
                        font.family: root.contentFontFamily; font.pixelSize: 9
                      }
                      Item { width: root.gutterWidth; height: root.cellHeight }

                      Repeater {
                        model: modelData.days
                        Rectangle {
                          id: dayCell
                          required property var modelData
                          readonly property int primaryDay: root.isShamsi ? modelData.jDay : modelData.day
                          readonly property int secondaryDay: root.isShamsi ? modelData.day : modelData.jDay
                          readonly property bool secondaryMonthStart: secondaryDay === 1

                          width: root.cellWidth - 2; height: root.cellHeight - 2; radius: 0
                          color: dayCell.modelData.today ? "#1a1f3d" : (dayHover.containsMouse ? "#28305c" : (dayCell.modelData.inMonth ? "#0a0c1a" : "transparent"))
                          border.width: dayCell.modelData.today ? 2 : (dayCell.modelData.inMonth ? 1 : 0)
                          border.color: dayCell.modelData.today ? "#5ce1e6" : (dayHover.containsMouse ? Commons.Color.accent : "#1a1f3d")

                          Text {
                            textFormat: Text.PlainText
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.horizontalCenterOffset: root.showSecondaryDates ? -4 : 0
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: root.showSecondaryDates ? -2 : 0
                            text: String(dayCell.primaryDay)
                            color: dayCell.modelData.today ? Commons.Color.accent : (dayCell.modelData.inMonth ? (dayCell.modelData.weekend ? "#b38cd9" : "#f4f7ff") : "#485182")
                            font.family: root.contentFontFamily
                            font.pixelSize: Style.font.caption
                            font.bold: dayCell.modelData.today
                          }

                          Text {
                            visible: root.showSecondaryDates
                            textFormat: Text.PlainText
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            anchors.rightMargin: 2; anchors.bottomMargin: 1
                            text: String(dayCell.secondaryDay)
                            color: dayCell.secondaryMonthStart && dayCell.modelData.inMonth ? "#f0be67" : "#6f7ba8"
                            opacity: dayCell.modelData.inMonth ? 0.55 : 0.25
                            font.family: root.contentFontFamily
                            font.pixelSize: 8
                          }

                          MouseArea {
                            id: dayHover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton
                            PanelToolTip { visible: dayHover.containsMouse; text: root.dayTooltipText(dayCell.modelData); fontFamily: root.contentFontFamily }
                          }
                        }
                      }
                    }
                  }
                }
              }

              // Slim month stepping strip.
              Item {
                id: monthNav
                width: Math.min(parent.width, gridColumn.width)
                anchors.horizontalCenter: parent.horizontalCenter
                height: Style.space(26)

                Rectangle {
                  anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(24); height: Style.space(22); radius: 0
                  color: prevMonthMouse.containsMouse ? "#1a1f3d" : "#060812"
                  border.width: 1; border.color: prevMonthMouse.containsMouse ? Commons.Color.accent : "#485182"
                  Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "◂"; color: prevMonthMouse.containsMouse ? Commons.Color.accent : "#dfe6fa"; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
                  MouseArea { id: prevMonthMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.moveMonth(-1) }
                }

                Column {
                  anchors.centerIn: parent
                  spacing: 0
                  Text { id: monthLabel; textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: root.monthYearLabel.toUpperCase(); color: "#dfe6fa"; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                  Text { id: secondaryMonthLabel; textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: root.secondaryRangeLabel; color: "#6f7ba8"; font.family: root.contentFontFamily; font.pixelSize: 9 }
                }

                  // Exact symmetric 24x22 pixel button with guaranteed horizontal fit.
                Rectangle {
                  anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(24); height: Style.space(22); radius: 0
                  color: nextMonthMouse.containsMouse ? "#1a1f3d" : "#060812"
                  border.width: 1; border.color: nextMonthMouse.containsMouse ? Commons.Color.accent : "#485182"
                  Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "▸"; color: nextMonthMouse.containsMouse ? Commons.Color.accent : "#dfe6fa"; font.family: root.contentFontFamily; font.pixelSize: Style.font.caption }
                  MouseArea { id: nextMonthMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.moveMonth(1) }
                }
              }
            }
          }
        }
      }
    }
  }
}

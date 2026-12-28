import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Date/time label for the bar, and the host for the calendar popup.
//
// Left click reveals the calendar — asking "what is the date?" is what a
// click on a clock means — right click walks the common label formats, and
// middle click opens the timezone picker.
BarWidget {
  id: root
  moduleName: "acid.clock"

  property date displayDate: clock.date

  readonly property string calendarSystem: Model.sanitizeCalendarSystem(setting("calendarSystem", "gregorian"))
  readonly property bool isShamsi: calendarSystem === "jalali"

  readonly property string configuredFormat: vertical
    ? setting("verticalFormat", "HH\n—\nmm")
    : setting("format", "dddd d MMMM HH:mm")
  readonly property string configuredAltFormat: vertical
    ? setting("verticalFormatAlt", "dd\nMMM\n'W'ww\n''yy")
    : setting("formatAlt", "d MMMM 'W'ww yyyy")

  readonly property var formatRing: Model.clockFormatRing(configuredFormat, configuredAltFormat, Model.clockFormats(vertical))

  // What the bar shows is what shell.json stores, so a cycled format is the
  // format from then on rather than something that reverts on restart.
  readonly property string activeFormat: configuredFormat

  // A seconds label needs the clock to tick sixty times as often, and a
  // repaint a second is a price only the formats that print seconds pay.
  readonly property bool showsSeconds: Model.clockNeedsSeconds(activeFormat)
  readonly property string displayText: formatted(displayDate)
  readonly property var verticalLines: displayText.split("\n")

  function refresh() {
    displayDate = new Date()
    if (panelLoader.item && panelLoader.item.refresh) panelLoader.item.refresh()
  }

  // The timer stops during suspend, so after a wake the label kept the time
  // from before it for up to a minute. Resyncing re-reads the time and arms
  // its next tick from now, and onDateChanged below puts the result on the
  // label. Unlike refresh() this leaves a month the user is browsing in the
  // calendar where it is.
  function resync() {
    clock.resync()
    if (panelLoader.item && panelLoader.item.resync) panelLoader.item.resync()
  }

  function cycleFormat() {
    var current = String(configuredFormat)
    var next = Model.nextClockFormat(formatRing, current)
    if (next === "" || next === current) return

    var entry = { id: root.moduleName }
    for (var key in root.settings) if (key !== "id") entry[key] = root.settings[key]
    entry[vertical ? "verticalFormat" : "format"] = next

    // Applied locally first so the label changes on the click itself; the
    // shell.json write comes back through the bar as the same value.
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  // Day and month names follow the Omarchy language, not the system locale,
  // which only catches up at the next login.
  readonly property var formatLocale: Qt.locale(I18n.formatLocale)

  // The ISO week goes in as a literal, so its digits are localized here the
  // way Qt localizes the rest of the format.
  function formatted(date) {
    if (root.isShamsi)
      return date.toLocaleString(root.formatLocale, Model.jalaliQtFormat(date, activeFormat))
    var week = Model.isoWeekLiteral(date.getFullYear(), date.getMonth(), date.getDate())
    week = week.split("").map(function(digit) { return I18n.formatNumber(digit) }).join("")
    return date.toLocaleString(root.formatLocale, activeFormat.replace(/ww/g, week))
  }

  // ---- Calendar popup. Shape contract for shell.summon/hide/toggle
  //      routing: Bar.findPanelWidget requires open/close/opened on the
  //      bar-widget root.
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function toggleWeekStart() {
    if (panelLoader.item) panelLoader.item.toggleWeekStart()
  }

  function toggleCalendarSystem() {
    if (panelLoader.item) panelLoader.item.toggleCalendarSystem()
  }

  function setCalendarSystem(system) {
    if (panelLoader.item) panelLoader.item.setCalendarSystem(system)
  }

  function toggleSecondaryDates() {
    if (panelLoader.item) panelLoader.item.toggleSecondaryDates()
  }

  // The clock fills more slot than it paints a mark for, at both
  // orientations: horizontally it is a text label in a padded slot, so the
  // dot takes the label width; vertically it is a stack of icon-sized lines,
  // so the dot takes one line — the same mark every icon widget gets, rather
  // than a rule running the height of the whole stack.
  readonly property real openPanelIndicatorWidth: button.labelWidth
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))

  // Forwarded so this widget can stand in for the panel as the bar's popout
  // identity: Bar.requestPopout prefers closeForPopoutSwitch over close, and
  // KeyboardPanel reads popoutSwitchClosing back off its owner.
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("moduleName" in target) target.moduleName = root.moduleName
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  WallClock {
    id: clock
    step: root.showsSeconds ? 1000 : 60000
    onDateChanged: root.displayDate = date
  }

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

  ShellIpc {
    target: "omarchy.clock"

    function refresh(): void { root.broadcast("refresh") }
    function resync(): void { root.broadcast("resync") }
    function cycleFormat(): void { root.cycleFormat() }
    function toggleWeekStart(): void { root.toggleWeekStart() }
    function toggleCalendarSystem(): void { root.toggleCalendarSystem() }
    function setCalendarSystem(system: string): void { root.setCalendarSystem(system) }
    function toggleSecondaryDates(): void { root.toggleSecondaryDates() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
  }

  property int sandFrame: 0
  Timer {
    interval: 550
    repeat: true
    running: !root.vertical
    onTriggered: root.sandFrame = (root.sandFrame + 1) % 3
  }
  readonly property real dayProgress: {
    var d = root.displayDate
    return Math.max(0.02, Math.min(1.0, (d.getHours() * 60 + d.getMinutes()) / 1440.0))
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: root.vertical ? root.verticalLines.length > 0 : root.displayText !== ""
    fixedWidth: root.vertical ? root.barSize : (clockContent.implicitWidth + Style.space(20))
    fixedHeight: root.vertical ? root.verticalLines.length * Style.bar.iconSlot : (root.bar ? root.bar.barSize : Style.bar.sizeHorizontal)
    horizontalMargin: 0
    verticalPadding: 0
    tooltipText: I18n.t("clock.toggleFormat")
    pressFeedbackButtons: Qt.NoButton

    // 2px hard pixel drop shadow
    Rectangle {
      visible: !root.vertical
      x: 2
      y: Math.round((parent.height - Style.space(24)) / 2) + 2
      width: parent.width
      height: Style.space(24)
      radius: 0
      color: "#060812"
    }

    // Flagship center 24px HUD clock cartridge (Hourglass + Full Shamsi Date + Day Progress Rail)
    Rectangle {
      visible: !root.vertical
      x: 0
      y: Math.round((parent.height - Style.space(24)) / 2)
      width: parent.width
      height: Style.space(24)
      radius: 0
      color: "#1a1f3d"
      border.width: 1
      border.color: button.tooltipHovered ? "#ffd580" : Commons.Color.accent

      // 2px gold top rail
      Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 2
        color: Commons.Color.accent
      }

      // Live Day Progress Rail along bottom inner edge (from model C!)
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 1
        anchors.rightMargin: 1
        anchors.bottomMargin: 1
        height: 2
        color: "#060812"

        Rectangle {
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: Math.max(2, Math.round(parent.width * root.dayProgress))
          color: Commons.Color.notifications.countdown
        }
      }

      Row {
        id: clockContent
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 0
        spacing: Style.space(8)

        // Animated 10x14 Pixel Hourglass (from model B!)
        Item {
          anchors.verticalCenter: parent.verticalCenter
          width: 10
          height: 14

          // Top & bottom gold caps
          Rectangle { x: 0; y: 0; width: 10; height: 2; color: Commons.Color.accent }
          Rectangle { x: 0; y: 12; width: 10; height: 2; color: Commons.Color.accent }
          // Upper glass & cyan sand
          Rectangle { x: 1; y: 2; width: 8; height: 2; color: root.sandFrame < 2 ? Commons.Color.notifications.countdown : "#28305c" }
          Rectangle { x: 2; y: 4; width: 6; height: 2; color: Commons.Color.notifications.countdown }
          // Neck
          Rectangle { x: 4; y: 6; width: 2; height: 2; color: Commons.Color.accent }
          // Falling gold sand grain
          Rectangle { x: 4; y: 6 + root.sandFrame * 2; width: 2; height: 2; color: "#ffd580" }
          // Lower pile
          Rectangle { x: 2; y: 10; width: 6; height: 2; color: Commons.Color.accent }
          Rectangle { visible: root.sandFrame >= 1; x: 3; y: 8; width: 4; height: 2; color: "#ffd580" }
        }

        // Full Shamsi date + time
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.displayText
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          color: "#f4f7ff"
        }
      }
    }

    onPressed: function(b) {
      if (b === Qt.RightButton) root.cycleFormat()
      else if (b === Qt.MiddleButton) { if (root.bar) root.bar.run("omarchy-menu-timezone") }
      else root.togglePanel()
    }

    Column {
      visible: root.vertical
      anchors.fill: parent

      Repeater {
        model: root.verticalLines

        OpticalGlyph {
          required property string modelData
          width: button.width
          height: Style.bar.iconSlot
          text: modelData
          fontFamily: button.fontFamily
          fontSize: modelData.length > 3
            ? button.fontSize * 0.9
            : button.fontSize
          color: button.foreground
        }
      }
    }
  }
}

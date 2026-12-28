import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Sun.js" as Sun

// A city's 24 hours, midnight to midnight: its real daylight lit, a marker at
// now (the sun by day, tonight's moon by night), and sunrise/sunset arrows
// while the row is hovered. Dragging along it scrubs every clock.
Item {
  id: strip

  property bool ready: false
  property int offsetMinutes: 0
  property real progress: 0
  // The fixed civil band's answer, for a city with no coordinates yet.
  property bool fallbackLit: false
  // { lat, lon } from the fetcher's geocode, or null.
  property var place: null
  property double nowMs: 0
  property bool hovered: false
  property bool hour24: false
  property var words: null
  property real moonPhase: 0
  property color foreground: Commons.Color.foreground
  property color fainter: Qt.darker(foreground, 2.1)
  property color daylightMarker: "#E5C736"
  property string fontFamily: Style.font.family

  readonly property int trackHeight: Style.space(22)

  // The day runs the way the language reads, like a slider: midnight at the
  // right and the evening at the left in a right-to-left layout. Everything
  // on the strip is placed by x, so it flips here; fractions stay in day order.
  readonly property bool mirrored: LayoutMirroring.enabled
  function stripFraction(fraction) { return mirrored ? 1 - fraction : fraction }

  // Which arrow's time is showing: its index, or Model.NO_CHIP.
  property int shownChip: Model.NO_CHIP

  signal scrubStarted(real fraction)
  signal scrubMoved(real fraction)
  signal scrubEnded()
  signal moonShowRequested()

  function dismissChips() { shownChip = Model.NO_CHIP }

  // Decided against the value read on press, so either delivery order of a
  // tap and the release underneath it lands the same way.
  function dismissUnlessChanged(atPress) {
    shownChip = Model.chipAfterRelease(shownChip, atPress)
  }

  onHoveredChanged: if (!hovered) dismissChips()

  height: Style.space(26)

  // Keyed to local midnight, not the ticking clock, so the sun and the
  // Repeaters below rebuild once a day rather than once a second.
  readonly property double dayMs: ready ? Sun.localMidnightMs(nowMs, offsetMinutes) : 0

  readonly property var sun: {
    if (!ready || !place || place.lat === undefined || place.lon === undefined) return null
    // Local noon: the instant furthest from either edge of the day.
    return Sun.sunTimes(place.lat, place.lon, dayMs + 43200000, offsetMinutes)
  }

  // Empty in polar day and night, when the sun does not cross the horizon.
  readonly property var sunMarks: {
    if (!sun || sun.kind !== "normal") return []
    var out = []
    var up = Sun.eventMark(sun.riseMinutes)
    var down = Sun.eventMark(sun.setMinutes)
    if (up !== null) out.push({ x: up, minutes: sun.riseMinutes, rising: true, label: Commons.I18n.t("elsewhen.sunriseAt") })
    if (down !== null) out.push({ x: down, minutes: sun.setMinutes, rising: false, label: Commons.I18n.t("elsewhen.sunsetAt") })
    return out
  }

  // Read from the band that is drawn, so the sun never sits in the dark.
  readonly property bool litNow: sun ? Sun.litAt(sun, ready ? progress * 1440 : 0)
                                     : (ready && fallbackLit)

  // B · 24-Block Solar Grid: real sunrise/sunset colored hourly pixel blocks + blinking active hour.
  Column {
    id: track
    visible: strip.ready
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2

    readonly property int currentHour: Math.max(0, Math.min(23, Math.floor((strip.ready ? strip.progress : 0) * 24)))

    function isHourLit(h) {
      var mins = h * 60 + 30
      if (strip.sun) return Sun.litAt(strip.sun, mins)
      var frac = (h + 0.5) / 24
      return frac >= Model.daylightStart() && frac <= Model.daylightEnd()
    }

    function isHourTwilight(h) {
      if (!strip.sun || strip.sun.kind !== "normal") return false
      var mins = h * 60 + 30
      return Math.abs(mins - strip.sun.riseMinutes) < 75 || Math.abs(mins - strip.sun.setMinutes) < 75
    }

    Rectangle {
      id: blockFrame
      width: parent.width
      height: Style.space(12)
      radius: 0
      color: "#060812"
      border.width: 1
      border.color: strip.hovered ? "#5ce1e6" : "#28305c"

      Row {
        anchors.fill: parent
        anchors.margins: 2
        spacing: 2

        Repeater {
          model: 24

          Rectangle {
            required property int index
            readonly property int hourIdx: strip.mirrored ? (23 - index) : index
            readonly property bool isNow: hourIdx === track.currentHour
            readonly property bool lit: track.isHourLit(hourIdx)
            readonly property bool dusk: track.isHourTwilight(hourIdx)

            width: Math.max(2, (blockFrame.width - 4 - 23 * 2) / 24)
            height: blockFrame.height - 4
            radius: 0
            color: isNow
              ? "#f0be67"
              : (lit ? "#3d5a80" : (dusk ? "#28427a" : "#1a1f3d"))
            border.width: isNow ? 1 : 0
            border.color: "#fff0b3"

            SequentialAnimation on opacity {
              running: isNow && !Style.reduceMotion
              loops: Animation.Infinite
              NumberAnimation { from: 1.0; to: 0.45; duration: 750; easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.45; to: 1.0; duration: 750; easing.type: Easing.InOutSine }
            }
          }
        }
      }
    }

    Item {
      width: parent.width
      height: Style.space(9)
      Text { anchors.left: parent.left; textFormat: Text.PlainText; text: strip.mirrored ? "24" : "00"; color: "#485182"; font.family: strip.fontFamily; font.pixelSize: 8 }
      Text { x: Math.round(parent.width * 0.25 - implicitWidth / 2); textFormat: Text.PlainText; text: strip.mirrored ? "18" : "06"; color: "#485182"; font.family: strip.fontFamily; font.pixelSize: 8 }
      Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: "12"; color: "#6f7ba8"; font.family: strip.fontFamily; font.pixelSize: 8 }
      Text { x: Math.round(parent.width * 0.75 - implicitWidth / 2); textFormat: Text.PlainText; text: strip.mirrored ? "06" : "18"; color: "#485182"; font.family: strip.fontFamily; font.pixelSize: 8 }
      Text { anchors.right: parent.right; textFormat: Text.PlainText; text: strip.mirrored ? "00" : "24"; color: "#485182"; font.family: strip.fontFamily; font.pixelSize: 8 }
    }
  }

  // Hidden anchor tracker keeping arrow covered / MoonTap logic working cleanly.
  Item {
    id: nowMarker
    width: Math.max(8, Style.space(10))
    height: width
    x: Math.round(track.width * strip.stripFraction(strip.ready ? strip.progress : 0) - width / 2)
    y: 0
    visible: false
  }

  // Scrub, or Shift-click the moon to run its phase show. The arrows below are
  // later siblings, so their taps never reach this.
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.SizeHorCursor
    preventStealing: true
    enabled: strip.ready

    property bool showing: false
    property int chipAtPress: Model.NO_CHIP

    function onMoon(mouse) {
      if (strip.litNow) return false
      return Math.abs(mouse.x - (nowMarker.x + nowMarker.width / 2)) <= nowMarker.width
    }

    function finish() {
      if (!showing) strip.scrubEnded()
      strip.dismissUnlessChanged(chipAtPress)
      showing = false
    }

    onPressed: function(mouse) {
      showing = (mouse.modifiers & Qt.ShiftModifier) !== 0 && onMoon(mouse)
      chipAtPress = strip.shownChip
      if (showing) strip.moonShowRequested()
      else strip.scrubStarted(strip.stripFraction(mouse.x / width))
    }
    onPositionChanged: function(mouse) {
      if (!showing) strip.scrubMoved(strip.stripFraction(mouse.x / width))
    }
    onReleased: finish()
    onCanceled: finish()
  }

  // Sunrise and sunset, just outside the lit band they point at.
  Repeater {
    model: strip.sunMarks

    Item {
      id: arrow
      required property var modelData
      required property int index
      readonly property bool rising: modelData.rising

      // A finger-sized box around a caption-sized glyph, tucked towards the band.
      width: Style.space(14)
      height: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      // Each arrow sits on the dark side of its mark, which swaps sides
      // when the day runs right to left.
      x: Model.arrowBox(strip.stripFraction(arrow.modelData.x), strip.width, arrow.width, Style.space(3),
                        strip.mirrored ? !arrow.rising : arrow.rising)

      // Hidden while the now marker stands on it. nowMarker.x, not progress,
      // so it reappears exactly as the eased marker clears.
      readonly property bool covered: {
        var markerX = nowMarker.x
        if (!strip.ready) return false
        return Model.arrowCovered(arrow.x, arrow.width, markerX + nowMarker.width / 2,
                                  nowMarker.width, Style.space(4))
      }

      // Gone rather than faded, so a hidden arrow is also untappable.
      opacity: strip.hovered && !arrow.covered ? 1 : 0
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(160) } }

      // Sunrise sits a little high and sunset a little low: a cue that needs no reading.
      transform: Translate { y: arrow.rising ? -Style.space(2) : Style.space(2) }

      onCoveredChanged: if (arrow.covered && strip.shownChip === arrow.index) strip.dismissChips()

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: arrow.rising ? "\u2191" : "\u2193"
        color: arrowHover.hovered || strip.shownChip === arrow.index ? strip.foreground : strip.fainter
        font.family: strip.fontFamily
        font.pixelSize: Style.font.caption
      }

      HoverHandler {
        id: arrowHover
        cursorShape: Qt.PointingHandCursor
      }

      TapHandler {
        // Read on press, so a dismissal that already ran underneath cannot
        // make an open chip look shut.
        property int atPress: Model.NO_CHIP
        onPressedChanged: if (pressed) atPress = strip.shownChip
        onTapped: strip.shownChip = Model.chipAfterTap(atPress, arrow.index)
      }

      PanelToolTip {
        visible: strip.shownChip === arrow.index
        delay: 0
        closePolicy: Popup.NoAutoClose
        text: arrow.modelData.label
          .arg(Model.formatMinuteOfDay(arrow.modelData.minutes, strip.hour24, strip.words))
        fontFamily: strip.fontFamily
      }
    }
  }
}

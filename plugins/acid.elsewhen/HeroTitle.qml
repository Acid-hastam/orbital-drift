import QtQuick
import qs.Commons
import qs.Commons as Commons
import "GlobeModel.js" as Solar

// "World [globe] Clock" under an arched caption. The little globe is the door
// into globe mode and, once the big globe has left it, the cross back out.
Column {
  id: hero

  property string caption: ""
  property color captionColor: dim
  property bool captionClickable: false
  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property string fontFamily: Style.font.family

  // 0 is the list, 1 is the globe filling the panel.
  property real zoom: 0
  property bool globeEnabled: true
  property real bigGlobeOpacity: 0

  // Where the little globe rests, and the city it marks.
  property real restLon: 0
  property bool markerShown: false
  property real markerLat: 0
  property real markerLon: 0

  readonly property Item icon: heroIcon
  readonly property bool iconHovered: heroMouse.containsMouse
  readonly property real spin: heroIcon.spin

  signal captionClicked()
  signal globeClicked(bool slow)

  // Three turns that land on `lon`; null replays the last endpoints.
  function spinOpening(lon) {
    globeSpin.stop()
    if (lon !== null) {
      globeSpin.from = lon - 1080
      globeSpin.to = lon
    }
    globeSpin.restart()
  }

  // `from` is passed in: once the focus changes, the rest binding has already moved spin.
  function turn(from, lon) {
    globeSpin.stop()
    focusSpin.from = from
    focusSpin.to = from + Solar.shortestTurn(from, lon)
    focusSpin.restart()
  }

  spacing: Style.space(6)

  // A · Orbiting Satellite Globe header frame.
  Column {
    width: parent.width
    spacing: Style.space(6)

    Item {
      width: parent.width
      height: Style.space(22)

      Text {
        textFormat: Text.PlainText
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: "◈ WORLD ORBIT"
        color: Commons.Color.accent
        font.family: hero.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        font.letterSpacing: 1
      }

      Rectangle {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: satStatusTxt.implicitWidth + Style.space(10)
        height: Style.space(18)
        radius: 0
        color: "#060812"
        border.width: 1
        border.color: "#5ce1e6"

        Text {
          id: satStatusTxt
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: "LIVE SAT"
          color: "#5ce1e6"
          font.family: hero.fontFamily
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

  Rectangle {
    width: parent.width
    height: Math.max(Style.space(70), orbitRow.implicitHeight + Style.space(20))
    radius: 0
    color: "#060812"
    border.width: 1
    border.color: "#28305c"

    // Twinkling star pixels around the orbiting globe.
    Rectangle {
      x: 16; y: 12; width: 2; height: 2; color: "#f0be67"
      SequentialAnimation on opacity {
        running: hero.visible && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 0.25; to: 1; duration: 1100 }
        NumberAnimation { from: 1; to: 0.25; duration: 1100 }
      }
    }
    Rectangle {
      x: parent.width - 20; y: 18; width: 2; height: 2; color: "#5ce1e6"
      SequentialAnimation on opacity {
        running: hero.visible && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 0.9; to: 0.2; duration: 1400 }
        NumberAnimation { from: 0.2; to: 0.9; duration: 1400 }
      }
    }
    Rectangle {
      x: 34; y: parent.height - 14; width: 2; height: 2; color: "#dfe6fa"
      SequentialAnimation on opacity {
        running: hero.visible && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 0.2; to: 0.95; duration: 1600 }
        NumberAnimation { from: 0.95; to: 0.2; duration: 1600 }
      }
    }

    Column {
      id: orbitRow
      anchors.centerIn: parent
      width: parent.width - Style.space(16)
      spacing: Style.space(4)

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: hero.caption
        color: hero.captionColor
        font.family: hero.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight

        MouseArea {
          anchors.fill: parent
          enabled: hero.captionClickable
          cursorShape: Qt.PointingHandCursor
          onClicked: hero.captionClicked()
        }
      }

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(16)

        TitleWord { text: Commons.I18n.t("elsewhen.world") }

        Item {
          id: heroIcon
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Math.round(Style.font.display * 1.45)
          implicitHeight: Math.round(Style.font.display * 1.45)

          property real spin: 0
          property real orbitAngle: 0

          NumberAnimation on orbitAngle {
            running: hero.visible && hero.bigGlobeOpacity < 0.5 && !Style.reduceMotion
            loops: Animation.Infinite
            from: 0; to: Math.PI * 2
            duration: 3600
          }

          Binding {
            target: heroIcon
            property: "spin"
            value: hero.restLon
            when: !globeSpin.running && !focusSpin.running
            restoreMode: Binding.RestoreNone
          }

          rotation: Solar.AXIAL_TILT

          // Orbiting golden pixel satellite around the MiniGlobe.
          Rectangle {
            width: 5
            height: 5
            radius: 0
            color: "#f0be67"
            border.width: 1
            border.color: "#060812"
            z: Math.sin(heroIcon.orbitAngle) >= 0 ? 3 : -1
            opacity: 1 - hero.bigGlobeOpacity
            x: (heroIcon.width / 2) + Math.cos(heroIcon.orbitAngle) * (heroIcon.width * 0.62) - 2.5
            y: (heroIcon.height / 2) + Math.sin(heroIcon.orbitAngle) * (heroIcon.height * 0.34) - 2.5
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "\u00d7"
            color: heroMouse.containsMouse ? hero.foreground : hero.dim
            font.family: hero.fontFamily
            font.pixelSize: Math.round(heroIcon.width * 0.72)
            rotation: -Solar.AXIAL_TILT
            opacity: Util.clamp((hero.zoom - 0.2) / 0.35, 0, 1)
            visible: opacity > 0
          }

          MiniGlobe {
            anchors.fill: parent
            opacity: 1 - hero.bigGlobeOpacity
            visible: opacity > 0
            spin: heroIcon.spin
            color: "#6cb4f5"
            bold: true
            showMarker: hero.markerShown
            markerLat: hero.markerLat
            markerLon: hero.markerLon
          }

          MouseArea {
            id: heroMouse
            anchors.fill: parent
            enabled: hero.globeEnabled
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              hero.globeClicked((mouse.modifiers & Qt.ShiftModifier) !== 0)
            }
          }

          NumberAnimation {
            id: globeSpin
            target: heroIcon
            property: "spin"
            duration: Style.duration(1250)
            easing.type: Easing.OutQuart
          }

          NumberAnimation {
            id: focusSpin
            target: heroIcon
            property: "spin"
            duration: Style.duration(700)
            easing.type: Easing.OutCubic
          }
        }

        TitleWord { text: Commons.I18n.t("elsewhen.clock") }
      }
    }
  }

  component TitleWord: Text {
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    color: hero.foreground
    font.family: hero.fontFamily
    font.pixelSize: Style.font.title
    font.weight: Font.DemiBold
  }
}

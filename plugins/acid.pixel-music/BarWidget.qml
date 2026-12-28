import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "acid.pixel-music"
  implicitWidth: root.vertical ? root.barSize : barChip.implicitWidth
  implicitHeight: root.vertical ? Style.space(26) : (root.bar ? root.bar.barSize : Style.bar.sizeHorizontal)

  property bool popupOpen: false
  property int selectedIndex: 0
  property int spinTick: 0
  property real posSec: 0

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var players: {
    var raw = Mpris.players ? Mpris.players.values : []
    var out = []
    for (var i = 0; i < raw.length; i++) {
      if (raw[i]) out.push(raw[i])
    }
    return out
  }

  // Prefer the selected player if valid, otherwise pick a playing player first.
  readonly property var activePlayer: {
    if (players.length === 0) return null
    if (selectedIndex >= 0 && selectedIndex < players.length) {
      var chosen = players[selectedIndex]
      if (chosen && (chosen.isPlaying || chosen.trackTitle || chosen.trackArtist)) return chosen
    }
    for (var i = 0; i < players.length; i++) {
      if (players[i].isPlaying) return players[i]
    }
    for (var j = 0; j < players.length; j++) {
      if (players[j].trackTitle || players[j].trackArtist) return players[j]
    }
    return players[0]
  }

  readonly property bool hasPlayer: activePlayer !== null
  readonly property bool isPlaying: hasPlayer && !!activePlayer.isPlaying
  readonly property string title: hasPlayer ? String(activePlayer.trackTitle || "") : ""
  readonly property string artist: hasPlayer ? String(activePlayer.trackArtist || "") : ""
  readonly property string album: hasPlayer ? String(activePlayer.trackAlbum || "") : ""
  readonly property string artUrl: hasPlayer ? String(activePlayer.trackArtUrl || "") : ""
  readonly property string playerName: {
    if (!hasPlayer) return "IDLE"
    var raw = String(activePlayer.identity || activePlayer.desktopEntry || "MEDIA")
    return raw.toUpperCase().slice(0, 12)
  }
  readonly property real lengthSec: (hasPlayer && activePlayer.length > 0) ? Number(activePlayer.length) : 0
  readonly property string barLabelText: {
    if (!hasPlayer || (title === "" && artist === "")) return strings.t("idle")
    if (artist !== "" && title !== "") return artist + " - " + title
    return title !== "" ? title : artist
  }
  readonly property var vinylGlints: [[3, 2], [10, 4], [9, 11], [2, 9]]

  function close() { popupOpen = false }
  function open() { popupOpen = true }
  function toggle() { popupOpen = !popupOpen }

  function cyclePlayer() {
    if (players.length <= 1) return
    selectedIndex = (selectedIndex + 1) % players.length
  }

  function playPause() {
    if (!activePlayer) return
    if (activePlayer.isPlaying && activePlayer.canPause) activePlayer.pause()
    else if (!activePlayer.isPlaying && activePlayer.canPlay) activePlayer.play()
    else if (activePlayer.canTogglePlaying) activePlayer.togglePlaying()
  }

  function nextTrack() {
    if (activePlayer && activePlayer.canGoNext) activePlayer.next()
  }

  function prevTrack() {
    if (activePlayer && activePlayer.canGoPrevious) activePlayer.previous()
  }

  function seekToRatio(ratio) {
    if (!activePlayer || !activePlayer.canSeek || lengthSec <= 0) return
    var clamped = Math.max(0, Math.min(1, ratio))
    var target = clamped * lengthSec
    try {
      activePlayer.position = target
      root.posSec = target
    } catch (e) {}
  }

  readonly property var pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var playbackStreams: {
    var out = []
    for (var i = 0; i < pwNodes.length; i++) {
      var n = pwNodes[i]
      if (!n || !n.isStream) continue
      var cls = String(n.type || "")
      if (n.isSink === true || cls.indexOf("Stream/Output/Audio") !== -1 || cls.indexOf("AudioOutStream") !== -1) {
        if (String(n.name || "").indexOf("omarchy_speaker_tuning") === 0) continue
        out.push(n)
      }
    }
    return out
  }

  // Match the active MPRIS player to its PipeWire playback stream safely using node.name/description.
  readonly property var playerStream: {
    if (!hasPlayer || playbackStreams.length === 0) return null
    var idKey = String(activePlayer.identity || "").toLowerCase().trim()
    var deskKey = String(activePlayer.desktopEntry || "").toLowerCase().trim()
    var keys = []
    if (deskKey !== "") keys.push(deskKey)
    if (idKey !== "" && idKey !== deskKey) keys.push(idKey)
    var best = null
    for (var i = 0; i < playbackStreams.length; i++) {
      var n = playbackStreams[i]
      var nName = String(n.name || "").toLowerCase()
      var nDesc = String(n.description || "").toLowerCase()
      for (var k = 0; k < keys.length; k++) {
        var key = keys[k]
        if (nName === key || (key.length >= 3 && (nName.indexOf(key) !== -1 || nDesc.indexOf(key) !== -1))) {
          if (n.audio) return n
          if (!best) best = n
        }
      }
      if (keys.indexOf("spotify") !== -1 && (nName === "audio-src" || nName.indexOf("spotify") !== -1)) {
        if (n.audio) return n
        if (!best) best = n
      }
    }
    return best
  }
  readonly property bool hasPlayerStream: !!(playerStream && playerStream.audio)
  readonly property bool playerMuted: hasPlayerStream && !!playerStream.audio.muted
  readonly property real playerVolume: hasPlayerStream ? Number(playerStream.audio.volume) : 0

  PwObjectTracker { objects: root.playbackStreams }

  function togglePlayerMute() {
    if (!hasPlayerStream) return
    playerStream.audio.muted = !playerStream.audio.muted
  }

  function nudgeVolume(delta) {
    if (!hasPlayerStream) return
    var step = delta > 0 ? 0.05 : (delta < 0 ? -0.05 : 0)
    if (step === 0) return
    var cur = Number(playerStream.audio.volume) || 0
    playerStream.audio.volume = Math.max(0, Math.min(1.5, cur + step))
  }

  function formatTime(sec) {
    var s = Math.max(0, Math.floor(Number(sec) || 0))
    var m = Math.floor(s / 60)
    var r = s % 60
    return m + ":" + (r < 10 ? "0" : "") + r
  }

  // Vinyl spin timer runs ONLY while audio is playing (zero idle CPU).
  Timer {
    interval: 280
    repeat: true
    running: root.isPlaying && !root.vertical
    onTriggered: root.spinTick = (root.spinTick + 1) % 4
  }

  // Track position sync runs ONLY while popup is open.
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.popupOpen && root.hasPlayer
    onTriggered: {
      if (root.activePlayer) {
        try { root.posSec = Number(root.activePlayer.position) || 0 } catch (e) {}
      }
    }
  }

  ShellIpc {
    target: "acid.pixel-music"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function playPause(): void { root.playPause() }
    function next(): void { root.nextTrack() }
    function prev(): void { root.prevTrack() }
    function toggleMute(): void { root.togglePlayerMute() }
    function volumeUp(): void { root.nudgeVolume(1) }
    function volumeDown(): void { root.nudgeVolume(-1) }
  }

  component DeckBtn: Rectangle {
    id: db
    property string labelText: ""
    property bool primary: false
    property bool dangerActive: false
    property color edgeColor: "#485182"
    property bool dim: false
    signal clicked()

    Layout.fillWidth: true
    implicitHeight: Style.space(26)
    radius: 0
    opacity: dim ? 0.45 : 1
    color: db.dangerActive
      ? (dbArea.containsMouse ? "#ff858d" : "#e06c75")
      : (db.primary
        ? (dbArea.containsMouse ? "#ffd580" : Commons.Color.accent)
        : (dbArea.containsMouse ? "#1a1f3d" : "#060812"))
    border.width: 1
    border.color: db.dangerActive ? "#ffb3b8" : (db.primary ? "#ffd580" : (dbArea.containsMouse ? Commons.Color.accent : db.edgeColor))

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: db.labelText
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
      color: (db.primary || db.dangerActive) ? "#060812" : (dbArea.containsMouse ? Commons.Color.accent : "#dfe6fa")
    }

    MouseArea {
      id: dbArea
      anchors.fill: parent
      hoverEnabled: true
      enabled: !db.dim
      cursorShape: db.dim ? Qt.ArrowCursor : Qt.PointingHandCursor
      onClicked: db.clicked()
    }
  }

  WidgetButton {
    id: barChip
    anchors.centerIn: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    horizontalMargin: 0
    verticalPadding: 0
    fixedWidth: root.vertical ? Style.space(24) : (chipRow.implicitWidth + Style.space(18))
    fixedHeight: Style.space(24)
    tooltipText: strings.t("tooltip")

    // 2px hard pixel drop shadow
    Rectangle {
      x: 2
      y: 2
      width: parent.width
      height: parent.height
      radius: 0
      color: "#060812"
    }

    // Unified 24px Orbital Vinyl chip
    Rectangle {
      anchors.fill: parent
      radius: 0
      color: root.popupOpen ? "#1a1f3d" : "#0f1226"
      border.width: 1
      border.color: root.popupOpen || root.isPlaying || barChip.tooltipHovered ? Commons.Color.accent : "#28305c"

      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 2
        color: root.isPlaying ? Commons.Color.accent : (root.hasPlayer ? Commons.Color.notifications.countdown : "#485182")
      }

      Row {
        id: chipRow
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 1
        spacing: Style.space(7)

        // Spinning 16x16 pixel vinyl disc + cyan needle
        Item {
          anchors.verticalCenter: parent.verticalCenter
          width: 16
          height: 16

          Rectangle { x: 2; y: 0; width: 12; height: 16; color: "#060812" }
          Rectangle { x: 0; y: 2; width: 16; height: 12; color: "#060812" }
          Rectangle { x: 3; y: 1; width: 10; height: 14; color: "#28305c" }
          Rectangle { x: 1; y: 3; width: 14; height: 10; color: "#28305c" }
          Rectangle { x: 5; y: 5; width: 6; height: 6; color: root.isPlaying ? Commons.Color.accent : "#6f7ba8" }
          Rectangle { x: 7; y: 7; width: 2; height: 2; color: "#060812" }
          Rectangle {
            visible: root.hasPlayer
            x: root.vinylGlints[root.spinTick][0]
            y: root.vinylGlints[root.spinTick][1]
            width: 2
            height: 2
            color: root.isPlaying ? "#f4f7ff" : "#6f7ba8"
          }
          Rectangle { x: 13; y: 1; width: 2; height: 6; color: "#dfe6fa" }
          Rectangle { x: 11; y: 7; width: 3; height: 2; color: root.isPlaying ? Commons.Color.notifications.countdown : "#6f7ba8" }
        }

        Text {
          id: chipLabel
          visible: !root.vertical
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(Style.space(210), implicitWidth)
          textFormat: Text.PlainText
          text: root.barLabelText
          elide: Text.ElideRight
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: root.isPlaying
          color: root.isPlaying ? "#f4f7ff" : (root.hasPlayer ? "#91a0c9" : "#6f7ba8")
        }
      }
    }

    onPressed: function(btn) {
      if (btn === Qt.RightButton) root.playPause()
      else if (btn === Qt.MiddleButton) root.nextTrack()
      else root.popupOpen = !root.popupOpen
    }
    onWheelMoved: function(delta) {
      root.nudgeVolume(delta)
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(304))
    contentHeight: popup.fittedContentHeight(deckCol.implicitHeight)

    ColumnLayout {
      id: deckCol
      width: parent.width
      spacing: Style.space(10)

      // Header
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)

        Rectangle { width: 5; height: 14; color: Commons.Color.accent }

        Text {
          textFormat: Text.PlainText
          text: strings.t("title")
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
          color: Commons.Color.accent
          Layout.fillWidth: true
        }

        // Clickable player source badge (cycles players if >1)
        Rectangle {
          color: "#060812"
          border.width: 1
          border.color: root.players.length > 1 ? Commons.Color.notifications.countdown : "#485182"
          implicitWidth: srcLabel.implicitWidth + 10
          implicitHeight: 18

          Text {
            id: srcLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.players.length > 1 ? (root.playerName + " \u25B8") : root.playerName
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: root.isPlaying ? Commons.Color.notifications.countdown : "#dfe6fa"
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: root.players.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.cyclePlayer()
          }
        }
      }

      Rectangle { Layout.fillWidth: true; height: 1; color: "#28305c" }

      // Cover art / giant spinning pixel vinyl + metadata
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(12)

        Rectangle {
          width: Style.space(64)
          height: Style.space(64)
          color: "#060812"
          border.width: 2
          border.color: root.isPlaying ? Commons.Color.accent : "#485182"

          Image {
            id: coverImg
            anchors.fill: parent
            anchors.margins: 2
            visible: root.artUrl !== "" && status === Image.Ready
            source: root.artUrl
            fillMode: Image.PreserveAspectCrop
            smooth: true
            asynchronous: true
          }

          // Fallback chunky spinning pixel vinyl when no cover art is available
          Item {
            visible: !coverImg.visible
            anchors.centerIn: parent
            width: 48
            height: 48

            Rectangle { x: 8; y: 2; width: 32; height: 44; color: "#1a1f3d" }
            Rectangle { x: 2; y: 8; width: 44; height: 32; color: "#1a1f3d" }
            Rectangle { x: 12; y: 6; width: 24; height: 36; color: "#28305c" }
            Rectangle { x: 6; y: 12; width: 36; height: 24; color: "#28305c" }
            Rectangle { x: 16; y: 16; width: 16; height: 16; color: root.isPlaying ? Commons.Color.accent : "#485182" }
            Rectangle { x: 22; y: 22; width: 4; height: 4; color: "#060812" }
            Rectangle {
              x: root.vinylGlints[root.spinTick][0] * 3 + 4
              y: root.vinylGlints[root.spinTick][1] * 3 + 4
              width: 4; height: 4
              color: root.isPlaying ? "#f4f7ff" : "#6f7ba8"
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(4)

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.title !== "" ? root.title : strings.t("idle")
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            color: "#f4f7ff"
            elide: Text.ElideRight
            maximumLineCount: 2
            wrapMode: Text.WordWrap
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.artist !== "" ? root.artist : strings.t("idleSub")
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            color: Commons.Color.notifications.countdown
            elide: Text.ElideRight
          }

          Text {
            visible: root.album !== ""
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.album
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: "#6f7ba8"
            elide: Text.ElideRight
          }
        }
      }

      // Interactive 16-block segmented pixel progress / seek bar
      ColumnLayout {
        visible: root.hasPlayer && root.lengthSec > 0
        Layout.fillWidth: true
        spacing: Style.space(4)

        Item {
          id: seekArea
          Layout.fillWidth: true
          height: Style.space(12)
          readonly property real ratio: root.lengthSec > 0 ? Math.max(0, Math.min(1, root.posSec / root.lengthSec)) : 0

          Row {
            anchors.fill: parent
            spacing: 2
            Repeater {
              model: 16
              Rectangle {
                required property int index
                readonly property bool lit: seekArea.ratio >= ((index + 0.5) / 16)
                width: Math.max(4, Math.floor((seekArea.width - 30) / 16))
                height: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                color: lit ? Commons.Color.notifications.countdown : "#1a1f3d"
                border.width: 1
                border.color: lit ? Commons.Color.accent : "#28305c"
              }
            }
          }

          MouseArea {
            anchors.fill: parent
            enabled: root.hasPlayer && root.activePlayer.canSeek
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: function(m) { root.seekToRatio(m.x / Math.max(1, width)) }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          Text {
            textFormat: Text.PlainText
            text: root.formatTime(root.posSec)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: "#f0be67"
            Layout.fillWidth: true
          }
          Text {
            textFormat: Text.PlainText
            text: root.formatTime(root.lengthSec)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: "#6f7ba8"
          }
        }
      }

      // Transport buttons
      RowLayout {
        visible: root.hasPlayer
        Layout.fillWidth: true
        spacing: Style.space(6)

        DeckBtn {
          labelText: strings.t("prev")
          dim: !root.hasPlayer || !root.activePlayer.canGoPrevious
          onClicked: root.prevTrack()
        }
        DeckBtn {
          labelText: root.isPlaying ? strings.t("pause") : strings.t("play")
          primary: true
          onClicked: root.playPause()
        }
        DeckBtn {
          labelText: strings.t("next")
          dim: !root.hasPlayer || !root.activePlayer.canGoNext
          onClicked: root.nextTrack()
        }
      }

      // Quick per-player volume strip (targets active MPRIS stream, e.g. Spotify)
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(6)

        DeckBtn {
          labelText: strings.t("volDown")
          edgeColor: "#6cb4f5"
          dim: !root.hasPlayerStream
          onClicked: root.nudgeVolume(-1)
        }
        DeckBtn {
          labelText: root.playerMuted ? strings.t("muted") : strings.t("mute")
          dangerActive: root.playerMuted
          edgeColor: "#e06c75"
          dim: !root.hasPlayerStream
          onClicked: root.togglePlayerMute()
        }
        DeckBtn {
          labelText: strings.t("volUp")
          edgeColor: "#5ce1e6"
          dim: !root.hasPlayerStream
          onClicked: root.nudgeVolume(1)
        }
      }

      // Launch Spotify shortcut when nothing is playing
      DeckBtn {
        visible: !root.hasPlayer
        labelText: strings.t("openSpotify")
        primary: true
        onClicked: {
          root.close()
          if (root.bar) root.bar.run("gtk-launch spotify || spotify")
        }
      }
    }
  }
}

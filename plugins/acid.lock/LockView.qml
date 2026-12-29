import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Jalali.js" as Jalali

Item {
  id: root

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property string backgroundVersionPrefix: "v"
  property size wallpaperDecodeSize: Qt.size(0, 0)
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool syncingPasswordText: false
  property bool viewReady: false

  readonly property string placeholderText: Commons.I18n.t("lock.enterPassword")
  readonly property int fieldWidth: 420
  readonly property int fieldHeight: 62
  readonly property int outlineThickness: 2
  readonly property int fieldFontSize: Math.round(Style.font.heading * 1.05)
  readonly property int passwordDotFontSize: Math.round(Style.font.heading * 1.1)
  readonly property int passwordDotLetterSpacing: Math.round(Style.font.heading * 0.22)
  readonly property color vaultAccent: errorState
    ? "#e06c75"
    : (authenticatingPassword ? "#5ce1e6" : Commons.Color.accent)
  readonly property real fingerprintReserve: fingerprintConfigured ? Math.round(fingerprintIcon.implicitWidth + 12) : 0
  // Shrink the dots to fit once the password outgrows the field, so every
  // keystroke stays visible — otherwise long passwords clip with no feedback.
  readonly property real passwordDotScale: dotMetrics.advanceWidth > 0
    ? Math.min(1, (passwordInput.width - 4) / dotMetrics.advanceWidth)
    : 1
  readonly property bool showPasswordCursor: inputEnabled && !authenticatingPassword && failureMessage.length === 0
  readonly property bool errorState: failureMessage.length > 0
  readonly property var inputBorderSpec: Border.flat(root.vaultAccent, root.outlineThickness)

  // Live date/time for the Orbital Vault header (only ticks while lock view is visible).
  property date nowDate: new Date()
  property bool colonLit: true

  Timer {
    interval: 1000
    repeat: true
    running: root.visible
    triggeredOnStart: true
    onTriggered: {
      root.nowDate = new Date()
      root.colonLit = !root.colonLit
    }
  }

  // A video wallpaper shows its still poster: nothing plays behind the lock.
  readonly property bool video: Util.isVideoPath(root.backgroundPath)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()

  function forcePasswordFocus() {
    passwordInput.forceActiveFocus()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  // Waking a DPMS-blanked display can stall the compositor for seconds while
  // the monitor modesets, so the wake key's release arrives late and client-side
  // key repeat floods the field with that character. A held key has no business
  // typing a password; only holding Backspace/Delete to clear stays useful.
  function dropsAutoRepeat(key) {
    return key !== Qt.Key_Backspace && key !== Qt.Key_Delete
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  // The field loses focus while a password is checked (it is disabled then),
  // and forcing focus onto it would not stick until the check ends.
  function restorePasswordFocus() {
    if (inputEnabled && passwordInput.enabled && !passwordInput.activeFocus) forcePasswordFocus()
  }

  onPasswordTextChanged: syncPasswordText()
  // Shake on a wrong password, not on initial construction or reset to 0.
  onFailedAttemptsChanged: {
    if (!viewReady) return
    if (failedAttempts > 0 && !Style.reduceMotion) {
      shakeAnimation.restart()
    } else {
      shakeAnimation.stop()
      shakeTransform.x = 0
    }
  }
  onInputEnabledChanged: {
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // A VT switch, which the NVIDIA driver forces around every suspend, takes the
  // keyboard away and Qt drops the field's focus with it. Nothing gives it back
  // when the keyboard returns, so typing went nowhere until the field was clicked.
  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    viewReady = true
    syncPasswordText()
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // Measures the masked password at full size; passwordDotScale compares this
  // against the field width to decide how far the dots must shrink to fit.
  TextMetrics {
    id: dotMetrics
    font.family: Style.font.family
    font.pixelSize: root.passwordDotFontSize
    font.letterSpacing: root.passwordDotLetterSpacing
    text: "\u25A0".repeat(passwordInput.text.length)
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    BackgroundMedia {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      versionPrefix: root.backgroundVersionPrefix
      // Decode only once sized, at the lock's own size: an unsized first
      // request decoded the file at its native resolution, then again once
      // sized. That size is what the lock service keeps decoded ahead of the
      // lock, so the first frame has the wallpaper.
      cached: true
      constrainDecode: true
      decodeSize: root.wallpaperDecodeSize.width > 0 && root.wallpaperDecodeSize.height > 0
        ? root.wallpaperDecodeSize
        : Qt.size(width, height)
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25
      contrast: -0.08
    }

    // Gentle cosmic tint + 2-layer drifting pixel stars (only active while lock screen is visible).
    Rectangle {
      anchors.fill: parent
      color: "#060812"
      opacity: 0.48
    }

    Item {
      id: starfield
      anchors.fill: parent
      clip: true

      readonly property var stars: [
        { x: 0.08, y: 0.14, s: 2, c: "#dfe6fa", d: 18000 },
        { x: 0.17, y: 0.31, s: 3, c: "#f0be67", d: 24000 },
        { x: 0.25, y: 0.11, s: 2, c: "#5ce1e6", d: 20000 },
        { x: 0.33, y: 0.72, s: 2, c: "#dfe6fa", d: 26000 },
        { x: 0.42, y: 0.22, s: 3, c: "#b38cd9", d: 22000 },
        { x: 0.54, y: 0.16, s: 2, c: "#dfe6fa", d: 19000 },
        { x: 0.63, y: 0.81, s: 3, c: "#f0be67", d: 25000 },
        { x: 0.71, y: 0.27, s: 2, c: "#5ce1e6", d: 21000 },
        { x: 0.79, y: 0.63, s: 2, c: "#dfe6fa", d: 23000 },
        { x: 0.88, y: 0.19, s: 3, c: "#6cb4f5", d: 27000 },
        { x: 0.12, y: 0.78, s: 2, c: "#b38cd9", d: 22000 },
        { x: 0.22, y: 0.58, s: 2, c: "#dfe6fa", d: 28000 },
        { x: 0.48, y: 0.86, s: 2, c: "#5ce1e6", d: 24000 },
        { x: 0.84, y: 0.46, s: 2, c: "#f0be67", d: 20000 },
        { x: 0.92, y: 0.76, s: 3, c: "#dfe6fa", d: 26000 },
        { x: 0.66, y: 0.09, s: 2, c: "#dfe6fa", d: 21000 }
      ]

      Repeater {
        model: starfield.stars
        Rectangle {
          required property var modelData
          required property int index
          width: modelData.s
          height: modelData.s
          radius: 0
          color: modelData.c
          x: starfield.width * modelData.x
          y: starfield.height * modelData.y
          opacity: 0.75

          SequentialAnimation on opacity {
            running: root.visible && !Style.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { from: 0.28; to: 0.92; duration: 1400 + (index % 5) * 450; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.92; to: 0.28; duration: 1400 + (index % 5) * 450; easing.type: Easing.InOutSine }
          }
        }
      }

      // ---- Combo A + C: Slow Aurora Horizon, Ringed Planet, Moon, Drifting Stars & Dual Meteors ----
      // C · Pixel Aurora Horizon bands along bottom edge
      Item {
        id: auroraLayer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 150
        property real sway: 0

        SequentialAnimation on sway {
          running: root.visible && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: -28; to: 28; duration: 5400; easing.type: Easing.InOutSine }
          NumberAnimation { from: 28; to: -28; duration: 5400; easing.type: Easing.InOutSine }
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 54
          color: "#141933"
          opacity: 0.55
        }
        Rectangle {
          x: Math.round(parent.width * 0.04 + auroraLayer.sway)
          y: parent.height - 86
          width: Math.round(parent.width * 0.52)
          height: 28
          color: "#5ce1e6"
          opacity: 0.14
        }
        Rectangle {
          x: Math.round(parent.width * 0.36 - auroraLayer.sway * 0.8)
          y: parent.height - 104
          width: Math.round(parent.width * 0.54)
          height: 30
          color: "#b38cd9"
          opacity: 0.15
        }
        Rectangle {
          x: Math.round(parent.width * 0.18 + auroraLayer.sway * 0.5)
          y: parent.height - 68
          width: Math.round(parent.width * 0.62)
          height: 16
          color: "#6fd6a7"
          opacity: 0.11
        }
      }

      // Drifting horizontal parallax pixel stars
      Repeater {
        model: [
          { y: 0.16, s: 2, c: "#dfe6fa", dur: 22000, delay: 0 },
          { y: 0.34, s: 3, c: "#5ce1e6", dur: 19000, delay: 4000 },
          { y: 0.48, s: 2, c: "#f0be67", dur: 26000, delay: 9000 },
          { y: 0.66, s: 2, c: "#b38cd9", dur: 21000, delay: 2000 },
          { y: 0.79, s: 3, c: "#dfe6fa", dur: 24000, delay: 11000 },
          { y: 0.25, s: 2, c: "#91cbff", dur: 20000, delay: 7000 }
        ]
        Rectangle {
          id: driftStar
          required property var modelData
          width: modelData.s
          height: modelData.s
          radius: 0
          color: modelData.c
          y: Math.round(starfield.height * modelData.y)
          x: starfield.width + 10
          opacity: 0.72

          SequentialAnimation on x {
            running: root.visible && !Style.reduceMotion
            loops: Animation.Infinite
            PauseAnimation { duration: driftStar.modelData.delay }
            NumberAnimation { from: starfield.width + 12; to: -16; duration: driftStar.modelData.dur; easing.type: Easing.Linear }
          }
        }
      }

      // A · Floating Ringed Pixel Planet (upper-left, 4px crisp pixel grid)
      Item {
        id: ringedPlanet
        x: Math.round(starfield.width * 0.08)
        y: Math.round(starfield.height * 0.14)
        width: 96
        height: 72
        property real bobY: 0

        SequentialAnimation on bobY {
          running: root.visible && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 0; to: -8; duration: 4200; easing.type: Easing.InOutSine }
          NumberAnimation { from: -8; to: 0; duration: 4200; easing.type: Easing.InOutSine }
        }

        Item {
          width: 96
          height: 72
          y: Math.round(ringedPlanet.bobY)

          // Back ring wing
          Rectangle { x: 4;  y: 36; width: 20; height: 4; color: "#5ce1e6"; opacity: 0.8 }
          Rectangle { x: 16; y: 32; width: 16; height: 4; color: "#f0be67"; opacity: 0.75 }
          // Planet sphere (shaded pixel disc)
          Rectangle { x: 32; y: 12; width: 32; height: 4;  color: "#6f539c" }
          Rectangle { x: 24; y: 16; width: 48; height: 4;  color: "#b38cd9" }
          Rectangle { x: 20; y: 20; width: 56; height: 8;  color: "#b38cd9" }
          Rectangle { x: 20; y: 28; width: 56; height: 16; color: "#8e6abf" }
          Rectangle { x: 24; y: 44; width: 48; height: 8;  color: "#6f539c" }
          Rectangle { x: 32; y: 52; width: 32; height: 4;  color: "#485182" }
          // Lit crescent highlight + subtle band
          Rectangle { x: 28; y: 20; width: 16; height: 8; color: "#dfe6fa"; opacity: 0.35 }
          Rectangle { x: 24; y: 28; width: 28; height: 4; color: "#dfe6fa"; opacity: 0.16 }
          Rectangle { x: 20; y: 36; width: 56; height: 4; color: "#5c4285"; opacity: 0.45 }
          // Front ring arc cutting across
          Rectangle { x: 12; y: 40; width: 20; height: 4; color: "#f0be67" }
          Rectangle { x: 28; y: 40; width: 44; height: 4; color: "#f0be67" }
          Rectangle { x: 64; y: 36; width: 24; height: 4; color: "#5ce1e6" }
          Rectangle { x: 76; y: 32; width: 16; height: 4; color: "#f0be67" }
        }
      }

      // A · Floating Cratered Pixel Moon (upper-right)
      Item {
        id: pixelMoon
        x: Math.round(starfield.width * 0.83)
        y: Math.round(starfield.height * 0.21)
        width: 44
        height: 44
        property real bobY: 0

        SequentialAnimation on bobY {
          running: root.visible && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: -5; to: 5; duration: 5000; easing.type: Easing.InOutSine }
          NumberAnimation { from: 5; to: -5; duration: 5000; easing.type: Easing.InOutSine }
        }

        Item {
          width: 44
          height: 44
          y: Math.round(pixelMoon.bobY)
          Rectangle { x: 12; y: 4;  width: 20; height: 4;  color: "#dfe6fa" }
          Rectangle { x: 8;  y: 8;  width: 28; height: 4;  color: "#dfe6fa" }
          Rectangle { x: 4;  y: 12; width: 36; height: 20; color: "#b6c2e6" }
          Rectangle { x: 8;  y: 32; width: 28; height: 4;  color: "#91a0c9" }
          Rectangle { x: 12; y: 36; width: 20; height: 4;  color: "#6f7ba8" }
          // Craters
          Rectangle { x: 12; y: 12; width: 8; height: 8; color: "#91a0c9" }
          Rectangle { x: 24; y: 20; width: 8; height: 8; color: "#6f7ba8" }
          Rectangle { x: 16; y: 28; width: 4; height: 4; color: "#6f7ba8" }
        }
      }

      // C · Dual diagonal shooting stars (cyan/lavender comet + gold meteor)
      Item {
        id: meteorCyan
        property real prog: 0
        x: Math.round(starfield.width * 0.92 - prog * starfield.width * 0.62)
        y: Math.round(starfield.height * 0.06 + prog * starfield.height * 0.36)
        opacity: prog > 0.02 && prog < 0.72 ? (prog < 0.12 ? (prog - 0.02) * 10 : (prog > 0.5 ? (0.72 - prog) / 0.22 : 1)) : 0

        SequentialAnimation on prog {
          running: root.visible && !Style.reduceMotion
          loops: Animation.Infinite
          PauseAnimation { duration: 1800 }
          NumberAnimation { from: 0; to: 1; duration: 1500; easing.type: Easing.InQuad }
          PauseAnimation { duration: 4800 }
        }

        Rectangle { x: 0;  y: 0;  width: 6;  height: 4; color: "#f4f7ff" }
        Rectangle { x: 6;  y: -2; width: 12; height: 3; color: "#5ce1e6" }
        Rectangle { x: 18; y: -5; width: 16; height: 2; color: "#b38cd9" }
        Rectangle { x: 34; y: -7; width: 14; height: 2; color: "#5ce1e6"; opacity: 0.45 }
      }

      Item {
        id: meteorGold
        property real prog: 0
        x: Math.round(starfield.width * 0.68 - prog * starfield.width * 0.52)
        y: Math.round(starfield.height * 0.03 + prog * starfield.height * 0.30)
        opacity: prog > 0.02 && prog < 0.70 ? (prog < 0.12 ? (prog - 0.02) * 10 : (prog > 0.48 ? (0.70 - prog) / 0.22 : 1)) : 0

        SequentialAnimation on prog {
          running: root.visible && !Style.reduceMotion
          loops: Animation.Infinite
          PauseAnimation { duration: 4600 }
          NumberAnimation { from: 0; to: 1; duration: 1250; easing.type: Easing.InQuad }
          PauseAnimation { duration: 5200 }
        }

        Rectangle { x: 0;  y: 0;  width: 6;  height: 4; color: "#fff0b3" }
        Rectangle { x: 6;  y: -2; width: 12; height: 3; color: "#f0be67" }
        Rectangle { x: 18; y: -5; width: 14; height: 2; color: "#e08456" }
        Rectangle { x: 32; y: -7; width: 12; height: 2; color: "#f0be67"; opacity: 0.4 }
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: { root.wakeRequested(); root.forcePasswordFocus() }
      onPositionChanged: root.wakeRequested()
    }

    // Centered pixel clock + Finglish Shamsi date badge above the Orbital Vault.
    Column {
      anchors.bottom: vaultCard.top
      anchors.bottomMargin: Style.space(38)
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(8)

      Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: clockRow.implicitWidth + 4
        height: clockRow.implicitHeight + 4

        // Crisp 2px pixel drop shadow under clock digits
        Row {
          x: 3
          y: 3
          spacing: 2
          Text { textFormat: Text.PlainText; text: Qt.formatDateTime(root.nowDate, "HH"); color: "#060812"; font.family: Style.font.family; font.pixelSize: 66; font.bold: true }
          Text { textFormat: Text.PlainText; text: ":"; color: "#060812"; opacity: root.colonLit ? 0.9 : 0.25; font.family: Style.font.family; font.pixelSize: 66; font.bold: true }
          Text { textFormat: Text.PlainText; text: Qt.formatDateTime(root.nowDate, "mm"); color: "#060812"; font.family: Style.font.family; font.pixelSize: 66; font.bold: true }
        }

        Row {
          id: clockRow
          spacing: 2
          Text { textFormat: Text.PlainText; text: Qt.formatDateTime(root.nowDate, "HH"); color: "#f4f7ff"; font.family: Style.font.family; font.pixelSize: 66; font.bold: true }
          Text { textFormat: Text.PlainText; text: ":"; color: "#5ce1e6"; opacity: (!Style.reduceMotion && !root.colonLit) ? 0.25 : 1.0; font.family: Style.font.family; font.pixelSize: 66; font.bold: true }
          Text { textFormat: Text.PlainText; text: Qt.formatDateTime(root.nowDate, "mm"); color: "#f4f7ff"; font.family: Style.font.family; font.pixelSize: 66; font.bold: true }
        }
      }

      // Pixel slate badge with Finglish Shamsi date
      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: shamsiLabel.implicitWidth + Style.space(20)
        height: shamsiLabel.implicitHeight + Style.space(8)
        radius: 0
        color: "#0a0c1a"
        border.width: 2
        border.color: "#28305c"

        Rectangle {
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: 3
          color: Commons.Color.accent
        }

        Text {
          id: shamsiLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: 1
          text: Jalali.formatFinglish(root.nowDate).toUpperCase()
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          font.letterSpacing: 1.2
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        text: Qt.formatDateTime(root.nowDate, "dd MMM yyyy").toUpperCase()
        color: "#91a0c9"
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.6
      }
    }

    // Hard retro pixel drop shadow behind Orbital Vault card.
    Rectangle {
      x: vaultCard.x + 6
      y: vaultCard.y + 6
      width: vaultCard.width
      height: vaultCard.height
      radius: 0
      color: "#060812"
      opacity: 0.92
    }

    Rectangle {
      id: vaultCard
      width: root.fieldWidth + Style.space(32)
      height: vaultHeader.height + 2 + Style.space(18) + root.fieldHeight + Style.space(20)
      anchors.centerIn: parent
      anchors.verticalCenterOffset: Style.space(18)
      radius: 0
      color: "#0a0c1a"
      border.width: 2
      border.color: root.vaultAccent

      transform: Translate {
        id: shakeTransform

        // A head shaking no: four swings that die down, 250ms in all.
        SequentialAnimation on x {
          id: shakeAnimation
          running: false
          NumberAnimation { to: -14; duration: Style.duration(45); easing.type: Easing.OutQuad }
          NumberAnimation { to: 12; duration: Style.duration(65); easing.type: Easing.InOutSine }
          NumberAnimation { to: -8; duration: Style.duration(55); easing.type: Easing.InOutSine }
          NumberAnimation { to: 4; duration: Style.duration(45); easing.type: Easing.InOutSine }
          NumberAnimation { to: 0; duration: Style.duration(40); easing.type: Easing.OutQuad }
        }
      }

      // A · Space-Bot Guard perched on the top rail of the Orbital Vault card.
      Item {
        id: vaultGuardBot
        width: 28
        height: 22
        x: Style.space(18)
        y: -height + 2
        z: 5

        property real bobY: 0
        property bool blinking: false
        property int scanStep: 0

        SequentialAnimation on bobY {
          running: root.visible && !root.errorState && !Style.reduceMotion
          loops: Animation.Infinite
          NumberAnimation { from: 0; to: -2; duration: 680; easing.type: Easing.InOutSine }
          NumberAnimation { from: -2; to: 0; duration: 680; easing.type: Easing.InOutSine }
        }

        Timer {
          interval: 2600
          repeat: true
          running: root.visible && !root.authenticatingPassword && !root.errorState && !Style.reduceMotion
          onTriggered: {
            vaultGuardBot.blinking = true
            guardBlinkReset.restart()
          }
        }
        Timer {
          id: guardBlinkReset
          interval: 150
          onTriggered: vaultGuardBot.blinking = false
        }

        Timer {
          interval: 160
          repeat: true
          running: root.visible && root.authenticatingPassword && !Style.reduceMotion
          onTriggered: vaultGuardBot.scanStep = (vaultGuardBot.scanStep + 1) % 5
        }

        Item {
          width: 28
          height: 22
          y: Math.round(vaultGuardBot.bobY)

          // Hard outline + golden ears/antennas
          Rectangle { x: 4;  y: 0; width: 4; height: 4; color: root.errorState ? "#e06c75" : Commons.Color.accent }
          Rectangle { x: 20; y: 0; width: 4; height: 4; color: root.errorState ? "#e06c75" : Commons.Color.accent }
          // Body border + fill
          Rectangle { x: 2;  y: 4; width: 24; height: 14; color: "#060812" }
          Rectangle { x: 4;  y: 4; width: 20; height: 12; color: root.errorState ? "#e06c75" : Commons.Color.accent }
          // Dark visor screen
          Rectangle { x: 6;  y: 7; width: 16; height: 6;  color: "#060812" }
          // Idle blinking cyan eyes
          Rectangle {
            visible: !root.errorState && !root.authenticatingPassword && !vaultGuardBot.blinking
            x: 8; y: 9; width: 4; height: 3; color: "#5ce1e6"
          }
          Rectangle {
            visible: !root.errorState && !root.authenticatingPassword && !vaultGuardBot.blinking
            x: 16; y: 9; width: 4; height: 3; color: "#5ce1e6"
          }
          Rectangle {
            visible: !root.errorState && !root.authenticatingPassword && vaultGuardBot.blinking
            x: 8; y: 10; width: 4; height: 1; color: "#5ce1e6"
          }
          Rectangle {
            visible: !root.errorState && !root.authenticatingPassword && vaultGuardBot.blinking
            x: 16; y: 10; width: 4; height: 1; color: "#5ce1e6"
          }
          // Verifying scanner sweep eye
          Rectangle {
            visible: root.authenticatingPassword
            x: 7 + vaultGuardBot.scanStep * 2; y: 9; width: 6; height: 3; color: "#91f2f5"
          }
          // Error coral X eyes
          Rectangle { visible: root.errorState; x: 8;  y: 8;  width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 10; y: 10; width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 10; y: 8;  width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 8;  y: 10; width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 16; y: 8;  width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 18; y: 10; width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 18; y: 8;  width: 2; height: 2; color: "#e06c75" }
          Rectangle { visible: root.errorState; x: 16; y: 10; width: 2; height: 2; color: "#e06c75" }
          // Rust-orange feet sitting flush on vault rail
          Rectangle { x: 6;  y: 18; width: 4; height: 4; color: "#e08456" }
          Rectangle { x: 18; y: 18; width: 4; height: 4; color: "#e08456" }
        }
      }

      // Vault header strip.
      Item {
        id: vaultHeader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(12)
        anchors.bottomMargin: 0
        height: Style.space(22)

        Text {
          textFormat: Text.PlainText
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "◈ ORBITAL VAULT"
          color: root.vaultAccent
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          font.letterSpacing: 1
        }

        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: vaultStatusLabel.implicitWidth + Style.space(12)
          height: Style.space(18)
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: root.vaultAccent

          Text {
            id: vaultStatusLabel
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: root.errorState
              ? "DENIED"
              : (root.authenticatingPassword ? "VERIFYING" : "LOCKED")
            color: root.vaultAccent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: vaultHeader.bottom
        anchors.topMargin: Style.space(6)
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(12)
        height: 2
        color: root.vaultAccent
      }

    BorderSurface {
      id: inputField
      width: root.fieldWidth
      height: root.fieldHeight
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(14)
      color: "#060812"
      borderSpec: Border.flat(root.vaultAccent, 2)
      radius: 0
      clip: true

      // Pixel key badge pinned on the left side of the password slot.
      Item {
        id: vaultKeyBadge
        anchors.left: parent.left
        anchors.leftMargin: inputField.borderLeft + Style.space(14)
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(22)
        height: Style.space(18)

        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.errorState ? "✕" : (root.authenticatingPassword ? "◈" : "󰌆")
          color: root.vaultAccent
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
        }
      }

      TextInput {
        id: passwordInput
        anchors.fill: parent
        anchors.topMargin: inputField.borderTop
        // Reserve room for key badge on left and fingerprint icon on right.
        anchors.rightMargin: inputField.borderRight + 18 + Math.max(root.fingerprintReserve, Style.space(22))
        anchors.bottomMargin: inputField.borderBottom
        anchors.leftMargin: inputField.borderLeft + Style.space(42)
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: TextInput.AlignHCenter
        activeFocusOnPress: true
        clip: true
        enabled: root.inputEnabled && !root.authenticatingPassword
        readOnly: root.authenticatingPassword
        echoMode: TextInput.Password
        passwordCharacter: "\u25A0"
        passwordMaskDelay: 0
        color: Commons.Color.lock.text
        selectionColor: Commons.Color.lock.selection
        selectedTextColor: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.passwordDotFontSize * root.passwordDotScale)) : root.fieldFontSize
        font.letterSpacing: text.length > 0 ? root.passwordDotLetterSpacing * root.passwordDotScale : 0
        cursorVisible: activeFocus && root.showPasswordCursor && text.length > 0
        cursorDelegate: Rectangle {
          width: 2
          color: Commons.Color.lock.text
          visible: passwordInput.cursorVisible
        }

        onTextChanged: {
          if (!root.syncingPasswordText) root.passwordTextEdited(text)
          if (text.length > 0) {
            root.wakeRequested()
          }
          if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
        }

        onAccepted: {
          var submitted = root.passwordText
          root.passwordTextEdited("")
          if (submitted.length > 0) root.submitPassword(submitted)
        }

        Keys.onPressed: function(event) {
          root.wakeRequested()
          if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
            root.passwordTextEdited("")
            event.accepted = true
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.fill: passwordInput
        text: root.authenticatingPassword ? Commons.I18n.t("lock.checking") : (root.failureMessage.length > 0 ? root.failureMessage : root.placeholderText)
        visible: passwordInput.text.length === 0
        color: root.authenticatingPassword ? Commons.Color.lock.text : (root.failureMessage.length > 0 ? Commons.Color.lock.textError : Commons.Color.lock.placeholder)
        font.family: Style.font.family
        font.pixelSize: root.fieldFontSize
        font.italic: !root.authenticatingPassword && root.failureMessage.length > 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }

      // Fingerprint hint pinned inside the field's right edge when a sensor is
      // enrolled, so the user knows they can touch to unlock instead of typing.
      // Matches hyprlock, which draws its fingerprint icon in the same spot.
      // A reader the shell cannot reach crosses out rather than disappears, so
      // it stops inviting touches that can never unlock.
      Text {
        id: fingerprintIcon
        objectName: "fingerprintIndicator"
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.rightMargin: inputField.borderRight + 18
        anchors.verticalCenter: parent.verticalCenter
        visible: root.fingerprintConfigured
        text: root.fingerprintUnavailable ? "󰺱" : "󰈷"
        color: root.fingerprintUnavailable ? Commons.Color.lock.textError : Commons.Color.lock.placeholder
        font.family: Style.font.family
        font.pixelSize: Math.round(root.fieldFontSize * 1.1)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }
    }

    // Pulsing cyan corner reticle brackets around the password field.
    Item {
      id: fieldReticle
      x: inputField.x - 4
      y: inputField.y - 4
      width: inputField.width + 8
      height: inputField.height + 8
      z: 4
      readonly property color bracketColor: root.errorState ? "#e06c75" : "#5ce1e6"

      SequentialAnimation on opacity {
        running: root.visible && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 1.0; to: 0.45; duration: 760; easing.type: Easing.InOutSine }
        NumberAnimation { from: 0.45; to: 1.0; duration: 760; easing.type: Easing.InOutSine }
      }

      // Top-left
      Rectangle { x: 0; y: 0; width: 10; height: 2; color: fieldReticle.bracketColor }
      Rectangle { x: 0; y: 0; width: 2; height: 10; color: fieldReticle.bracketColor }
      // Top-right
      Rectangle { x: parent.width - 10; y: 0; width: 10; height: 2; color: fieldReticle.bracketColor }
      Rectangle { x: parent.width - 2; y: 0; width: 2; height: 10; color: fieldReticle.bracketColor }
      // Bottom-left
      Rectangle { x: 0; y: parent.height - 2; width: 10; height: 2; color: fieldReticle.bracketColor }
      Rectangle { x: 0; y: parent.height - 10; width: 2; height: 10; color: fieldReticle.bracketColor }
      // Bottom-right
      Rectangle { x: parent.width - 10; y: parent.height - 2; width: 10; height: 2; color: fieldReticle.bracketColor }
      Rectangle { x: parent.width - 2; y: parent.height - 10; width: 2; height: 10; color: fieldReticle.bracketColor }
    }

    }

    // The crossed-out icon has no meaning to a user who has never seen it — it
    // is not intuitive that it signals a broken reader — so the words carry the
    // explanation and the icon only reinforces it.
    Text {
      objectName: "fingerprintUnavailableNotice"
      textFormat: Text.PlainText
      anchors.top: vaultCard.bottom
      anchors.topMargin: 18
      anchors.horizontalCenter: vaultCard.horizontalCenter
      visible: root.fingerprintConfigured && root.fingerprintUnavailable
      text: Commons.I18n.t("lock.fingerprintUnavailable")
      color: Commons.Color.lock.textError
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.italic: true
      horizontalAlignment: Text.AlignHCenter
    }
  }
}

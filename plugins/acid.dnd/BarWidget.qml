import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "acid.dnd"

  property bool dndActive: false
  property bool cardShown: false
  property bool cardSleepMode: true
  property real walkProgress: 0
  property bool botSleeping: false
  property real blanketFrac: 0
  property real drainFrac: 1
  readonly property string quietPath: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/quiet.json"

  function parseQuiet(rawText) {
    try {
      var obj = JSON.parse(String(rawText || "{}"))
      root.dndActive = obj.dnd === true
    } catch (e) {
    }
  }

  function showBedCard(goingToSleep) {
    if (root.bar && typeof root.bar.hideTooltip === "function") root.bar.hideTooltip(btn)
    cardHideTimer.stop()
    sleepSeq.stop()
    wakeAnim.stop()
    drainAnim.stop()

    cardSleepMode = goingToSleep
    drainFrac = 1
    cardShown = true

    if (goingToSleep) {
      botSleeping = false
      walkProgress = 0
      blanketFrac = 0
      drainAnim.duration = 3800
      cardHideTimer.interval = 3800
      if (!Style.reduceMotion) {
        sleepSeq.restart()
      } else {
        walkProgress = 1
        botSleeping = true
        blanketFrac = 1
      }
    } else {
      botSleeping = false
      walkProgress = 1
      blanketFrac = 0
      drainAnim.duration = 2000
      cardHideTimer.interval = 2000
      if (!Style.reduceMotion) wakeAnim.restart()
    }
    drainAnim.restart()
    cardHideTimer.restart()
  }

  function toggleSilent() {
    var next = !root.dndActive
    root.dndActive = next
    root.showBedCard(next)
    toggleProc.running = false
    toggleProc.running = true
  }

  FileView {
    id: quietFile
    path: root.quietPath
    watchChanges: true
    preload: true
    printErrors: false
    onLoaded: root.parseQuiet(text())
    onFileChanged: reload()
  }

  Process {
    id: toggleProc
    command: ["omarchy-shell", "notifications", "toggleDnd"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var out = String(text || "").trim().toLowerCase()
        if (out === "on") root.dndActive = true
        else if (out === "off") root.dndActive = false
      }
    }
  }

  Timer {
    id: cardHideTimer
    interval: 3800
    onTriggered: root.cardShown = false
  }

  NumberAnimation {
    id: drainAnim
    target: root
    property: "drainFrac"
    from: 1
    to: 0
    duration: 3800
  }

  SequentialAnimation {
    id: sleepSeq
    // Phase 1: Space Bot walks across the bedroom stage toward the bed.
    NumberAnimation {
      target: root
      property: "walkProgress"
      from: 0
      to: 1
      duration: 1250
      easing.type: Easing.InOutSine
    }
    // Phase 2: Eyes close & lavender blanket pulls up smoothly.
    ScriptAction { script: root.botSleeping = true }
    NumberAnimation {
      target: root
      property: "blanketFrac"
      from: 0
      to: 1
      duration: 550
      easing.type: Easing.OutCubic
    }
  }

  NumberAnimation {
    id: wakeAnim
    target: root
    property: "walkProgress"
    from: 1
    to: 0.35
    duration: 650
    easing.type: Easing.OutCubic
  }

  ShellIpc {
    target: "acid.dnd"
    function previewSleep(): void { root.showBedCard(true) }
    function previewWake(): void { root.showBedCard(false) }
    function hideCard(): void { cardHideTimer.stop(); root.cardShown = false }
  }

  implicitWidth: Style.space(28)
  implicitHeight: btn.implicitHeight

  WidgetButton {
    id: btn
    anchors.fill: parent
    bar: root.bar
    fixedWidth: Style.space(28)
    labelVisible: false
    text: ""
    hasVisualContent: true
    keepSpace: true
    tooltipText: root.dndActive ? Commons.I18n.t("bar.allowNotifications") : Commons.I18n.t("bar.silenceNotifications")
    onPressed: root.toggleSilent()
  }

  // E · Space Bot Awake / Sleep pixel sprite (sized to match sibling bar chips).
  Item {
    id: botGlyph
    anchors.centerIn: btn
    z: 10
    width: 18
    height: 16

    Item {
      id: botBody
      anchors.horizontalCenter: parent.horizontalCenter
      width: 14
      height: 13
      y: 2

      SequentialAnimation on y {
        running: !root.dndActive && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { from: 2; to: 1; duration: 1200; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1; to: 2; duration: 1200; easing.type: Easing.InOutSine }
      }

      // Helmet outer shell.
      Rectangle {
        x: 0; y: 0; width: 14; height: 10; radius: 0
        color: root.dndActive ? "#6f7ba8" : "#dfe6fa"
      }
      // Deep space visor.
      Rectangle {
        x: 2; y: 2; width: 10; height: 6; radius: 0
        color: "#060812"
      }

      // Awake bright cyan eyes.
      Item {
        visible: !root.dndActive
        anchors.fill: parent
        Rectangle { x: 3; y: 3; width: 2; height: 4; color: "#5ce1e6" }
        Rectangle { x: 9; y: 3; width: 2; height: 4; color: "#5ce1e6" }
        SequentialAnimation on opacity {
          running: !root.dndActive && !Style.reduceMotion
          loops: Animation.Infinite
          PauseAnimation { duration: 2800 }
          NumberAnimation { to: 0.15; duration: 70 }
          NumberAnimation { to: 1.0; duration: 90 }
        }
      }

      // Sleeping closed lavender eyes.
      Item {
        visible: root.dndActive
        anchors.fill: parent
        Rectangle { x: 3; y: 4; width: 3; height: 2; color: "#b38cd9" }
        Rectangle { x: 8; y: 4; width: 3; height: 2; color: "#b38cd9" }
      }

      // Helmet collar.
      Rectangle {
        x: 2; y: 10; width: 10; height: 2; radius: 0
        color: root.dndActive ? "#485182" : Commons.Color.accent
      }
    }

    // Floating tiny gold "z" while sleeping (DND active).
    Text {
      id: zTxt
      visible: root.dndActive
      textFormat: Text.PlainText
      text: "z"
      color: "#ffd580"
      font.family: Style.font.family
      font.pixelSize: 8
      font.bold: true
      x: 13
      y: -1

      ParallelAnimation {
        running: root.dndActive && !Style.reduceMotion
        loops: Animation.Infinite
        NumberAnimation { target: zTxt; property: "y"; from: 2; to: -3; duration: 1500; easing.type: Easing.OutCubic }
        NumberAnimation { target: zTxt; property: "x"; from: 12; to: 16; duration: 1500; easing.type: Easing.OutCubic }
        SequentialAnimation {
          NumberAnimation { target: zTxt; property: "opacity"; from: 0; to: 1; duration: 400 }
          NumberAnimation { target: zTxt; property: "opacity"; from: 1; to: 0; duration: 1100 }
        }
      }
    }
  }

  // A · Mini Bedtime Card directly under Space Bot (bar icon itself stays untouched).
  PopupWindow {
    id: bedCardWindow
    visible: root.cardShown || bedCard.opacity > 0
    color: "transparent"
    mask: Region {}
    implicitWidth: Style.space(228)
    implicitHeight: Style.space(82)

    anchor {
      window: root.QsWindow.window
      adjustment: PopupAdjustment.Slide
      edges: Edges.Top | Edges.Left
      gravity: Edges.Bottom | Edges.Right
      rect.width: 1
      rect.height: 1
      onAnchoring: {
        var win = root.QsWindow.window
        if (!win) return
        var barPos = root.bar ? root.bar.position : "top"
        var lx = Math.round(root.width / 2 - bedCardWindow.implicitWidth / 2)
        var ly = barPos === "bottom" ? (-bedCardWindow.implicitHeight - Style.space(8)) : (root.height + Style.space(8))
        var pt = win.contentItem.mapFromItem(root, lx, ly)
        var clampedX = Math.max(Style.space(8), Math.min(pt.x, win.width - bedCardWindow.implicitWidth - Style.space(8)))
        bedCardWindow.anchor.rect.x = Math.round(clampedX)
        bedCardWindow.anchor.rect.y = Math.round(pt.y)
      }
    }

    // Hard pixel drop shadow
    Rectangle {
      x: 4; y: 4
      width: bedCard.width; height: bedCard.height
      radius: 0; color: "#060812"
      opacity: bedCard.opacity
    }

    Rectangle {
      id: bedCard
      width: bedCardWindow.implicitWidth - 4
      height: bedCardWindow.implicitHeight - 4
      radius: 0
      color: "#0f1226"
      border.width: 2
      border.color: root.cardSleepMode ? "#b38cd9" : "#5ce1e6"
      opacity: root.cardShown ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

      Column {
        anchors.fill: parent
        anchors.margins: Style.space(7)
        spacing: Style.space(5)

        // Header line
        Item {
          width: parent.width
          height: Style.space(16)

          Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.cardSleepMode
              ? (root.botSleeping ? "☾ Good night..." : "☾ Going to bed...")
              : "☀ Back awake!"
            color: "#f4f7ff"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Rectangle {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: dndBadgeTxt.implicitWidth + 8; height: Style.space(14); radius: 0
            color: "#060812"; border.width: 1
            border.color: root.cardSleepMode ? "#b38cd9" : "#5ce1e6"

            Text {
              id: dndBadgeTxt
              anchors.centerIn: parent; textFormat: Text.PlainText
              text: root.cardSleepMode ? "DND ON" : "DND OFF"
              color: root.cardSleepMode ? "#b38cd9" : "#5ce1e6"
              font.family: Style.font.family; font.pixelSize: 9; font.bold: true
            }
          }
        }

        // Mini pixel bedroom stage where Space Bot walks into the bed!
        Rectangle {
          id: bedStage
          width: parent.width
          height: Style.space(36)
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: "#28305c"
          clip: true

          // Floor line
          Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 3; color: "#141936"
          }

          // Twinkling tiny bedroom stars
          Rectangle { x: 20; y: 7; width: 2; height: 2; color: "#dfe6fa"; opacity: 0.7 }
          Rectangle { x: 74; y: 5; width: 2; height: 2; color: "#5ce1e6"; opacity: 0.8 }
          Rectangle { x: 118; y: 8; width: 2; height: 2; color: "#f0be67"; opacity: 0.75 }

          // Bobbing pixel crescent moon in open upper-center-right sky (sleep mode)
          Item {
            visible: root.cardSleepMode
            x: bedStage.width - 88; y: 5; width: 10; height: 10
            Rectangle { x: 3; y: 0; width: 4; height: 1; color: "#f0be67" }
            Rectangle { x: 1; y: 1; width: 3; height: 2; color: "#f0be67" }
            Rectangle { x: 0; y: 3; width: 2; height: 4; color: "#f0be67" }
            Rectangle { x: 1; y: 7; width: 3; height: 2; color: "#f0be67" }
            Rectangle { x: 3; y: 9; width: 4; height: 1; color: "#f0be67" }
            Rectangle { x: 5; y: 8; width: 2; height: 1; color: "#f0be67" }
            SequentialAnimation on y {
              running: root.cardShown && root.cardSleepMode && !Style.reduceMotion
              loops: Animation.Infinite
              NumberAnimation { from: 4; to: 6; duration: 1000; easing.type: Easing.InOutSine }
              NumberAnimation { from: 6; to: 4; duration: 1000; easing.type: Easing.InOutSine }
            }
          }

          // Pixel bed on the right side of the stage
          Item {
            id: bedObj
            x: bedStage.width - 54
            y: bedStage.height - 21
            width: 40; height: 18

            // Bed wooden/steel frame + legs + headboard
            Rectangle { x: 36; y: 0; width: 4; height: 18; color: "#485182" }
            Rectangle { x: 0; y: 6; width: 4; height: 12; color: "#485182" }
            Rectangle { x: 0; y: 10; width: 40; height: 5; color: "#28305c" }
            // White mattress & pillow
            Rectangle { x: 3; y: 7; width: 33; height: 5; color: "#91a0c9" }
            Rectangle { x: 26; y: 4; width: 9; height: 4; color: "#f4f7ff" }
          }

          // Walking Space Bot (walks cleanly from left side into bed!)
          Item {
            id: cardBot
            width: 16; height: 18
            x: Math.round(12 + (bedStage.width - 50 - 12) * root.walkProgress)
            y: root.cardSleepMode && root.walkProgress > 0.92
              ? bedStage.height - 24
              : bedStage.height - 21 - (root.walkProgress > 0 && root.walkProgress < 0.98 ? Math.abs(Math.sin(root.walkProgress * Math.PI * 6)) * 3 : 0)

            // Helmet shell
            Rectangle { x: 1; y: 0; width: 14; height: 10; color: "#dfe6fa" }
            // Visor
            Rectangle { x: 3; y: 2; width: 10; height: 6; color: "#060812" }
            // Awake cyan eyes
            Rectangle { visible: !root.botSleeping; x: 4; y: 3; width: 2; height: 4; color: "#5ce1e6" }
            Rectangle { visible: !root.botSleeping; x: 10; y: 3; width: 2; height: 4; color: "#5ce1e6" }
            // Sleeping lavender closed eyes
            Rectangle { visible: root.botSleeping; x: 4; y: 4; width: 3; height: 2; color: "#b38cd9" }
            Rectangle { visible: root.botSleeping; x: 9; y: 4; width: 3; height: 2; color: "#b38cd9" }
            // Gold collar + tiny torso
            Rectangle { x: 3; y: 10; width: 10; height: 2; color: "#f0be67" }
            Rectangle { x: 4; y: 12; width: 8; height: 3; color: "#6cb4f5" }
            // Stepping pixel legs while walking
            Rectangle {
              visible: !(root.cardSleepMode && root.botSleeping)
              x: 4; y: 15; width: 3
              height: (root.walkProgress > 0 && root.walkProgress < 0.95 && Math.sin(root.walkProgress * Math.PI * 6) > 0) ? 2 : 3
              color: "#91a0c9"
            }
            Rectangle {
              visible: !(root.cardSleepMode && root.botSleeping)
              x: 9; y: 15; width: 3
              height: (root.walkProgress > 0 && root.walkProgress < 0.95 && Math.sin(root.walkProgress * Math.PI * 6) <= 0) ? 2 : 3
              color: "#91a0c9"
            }
          }

          // Lavender blanket that pulls over the bot once inside the bed!
          Rectangle {
            visible: root.cardSleepMode && root.blanketFrac > 0.01
            z: 5
            x: bedObj.x + 26 - Math.round(25 * root.blanketFrac)
            y: bedObj.y + 5
            width: Math.round(25 * root.blanketFrac)
            height: 9
            radius: 0
            color: "#b38cd9"
            border.width: 1
            border.color: "#dfe6fa"
            // Cozy top sheet fold strip along the top edge
            Rectangle {
              anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
              height: 2; color: "#f4f7ff"
            }
          }

          // Floating golden z / Z clear above the sleeping bot!
          Text {
            id: cardZ1
            z: 20
            visible: root.cardSleepMode && root.botSleeping
            textFormat: Text.PlainText
            text: "z"; color: "#ffd580"; font.family: Style.font.family; font.pixelSize: 10; font.bold: true
            x: bedObj.x + 4; y: 3
            ParallelAnimation {
              running: root.cardShown && root.cardSleepMode && root.botSleeping && !Style.reduceMotion
              loops: Animation.Infinite
              NumberAnimation { target: cardZ1; property: "y"; from: 10; to: -1; duration: 1100; easing.type: Easing.OutCubic }
              NumberAnimation { target: cardZ1; property: "x"; from: bedObj.x + 2; to: bedObj.x + 12; duration: 1100; easing.type: Easing.OutCubic }
              SequentialAnimation {
                NumberAnimation { target: cardZ1; property: "opacity"; from: 0; to: 1; duration: 220 }
                NumberAnimation { target: cardZ1; property: "opacity"; from: 1; to: 0; duration: 880 }
              }
            }
          }
          Text {
            id: cardZ2
            z: 20
            visible: root.cardSleepMode && root.botSleeping
            textFormat: Text.PlainText
            text: "Z"; color: "#f0be67"; font.family: Style.font.family; font.pixelSize: 12; font.bold: true
            x: bedObj.x + 18; y: 1
            ParallelAnimation {
              running: root.cardShown && root.cardSleepMode && root.botSleeping && !Style.reduceMotion
              loops: Animation.Infinite
              PauseAnimation { duration: 480 }
              NumberAnimation { target: cardZ2; property: "y"; from: 9; to: -2; duration: 1200; easing.type: Easing.OutCubic }
              NumberAnimation { target: cardZ2; property: "x"; from: bedObj.x + 16; to: bedObj.x + 28; duration: 1200; easing.type: Easing.OutCubic }
              SequentialAnimation {
                NumberAnimation { target: cardZ2; property: "opacity"; from: 0; to: 1; duration: 220 }
                NumberAnimation { target: cardZ2; property: "opacity"; from: 1; to: 0; duration: 980 }
              }
            }
          }
        }

        // Draining 3px countdown rail
        Rectangle {
          width: parent.width; height: 3; radius: 0; color: "#1a1f3d"
          Rectangle {
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: Math.max(0, Math.round(parent.width * root.drainFrac))
            color: root.cardSleepMode ? "#b38cd9" : "#5ce1e6"
          }
        }
      }
    }
  }
}

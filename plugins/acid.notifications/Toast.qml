// One notification card. Layout.js decides where it goes and the scene animates
// it there; the card owns only what happens inside its own edges.

import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "Security.js" as Security
import "Delivery.js" as Delivery
import "Store.js" as Store
import "Icons.js" as Icons

Item {
  id: card

  property var row: ({})
  property var place: ({ y: 0, scale: 1, opacity: 1, z: 1, front: true, hidden: false })
  property var scene: null                   // owns the clock; without it the card stands still
  property bool expanded: false
  property bool sole: false                  // the only card on screen
  property bool paused: false
  property bool hovered: false
  property bool showActions: place.front
  property bool selected: false              // the keyboard's card
  property double now: Date.now()
  property real baseWidth: Style.space(380)
  property real minWidth: Style.space(160)
  property real maxWidth: Style.space(560)
  property var actions: []                   // what the sender put on the wire

  // The pointer in the deck's coordinates: the deck owns hover, so cards and
  // their buttons work out what is under it themselves.
  property real hoverX: -1
  property real hoverY: -1
  readonly property real localHoverX: hoverX - x
  readonly property real localHoverY: hoverY - y

  function pointerOver(item) {
    if (!hovered) return false
    var origin = item.mapToItem(card, 0, 0)
    return localHoverX >= origin.x && localHoverX <= origin.x + item.width
        && localHoverY >= origin.y && localHoverY <= origin.y + item.height
  }

  // Nothing while it is fresh, then minutes, then the clock time, then
  // "yesterday", then the day.
  function ago() {
    var t = Number(row.ts || 0) * 1000
    if (!t) return ""
    var s = Math.max(0, (now - t) / 1000)
    if (s < 300) return ""
    if (s < 3600) return I18n.t("notifications.minutesAgo").arg(I18n.formatNumber(Math.round(s / 60)))
    var then = new Date(t)
    var locale = Qt.locale(I18n.formatLocale)
    var sameDay = new Date(now).toDateString() === then.toDateString()
    if (sameDay) return locale.toString(then, "HH:mm")
    var yest = new Date(now - 86400000).toDateString() === then.toDateString()
    if (yest) return I18n.t("notifications.yesterday")
    return locale.toString(then, "ddd")
  }

  // The card's only duration: crossfades inside its own edges.
  readonly property int fade: Style.duration(150)

  signal expired()
  signal activated()
  signal dismissed()
  signal codeCopied(string code)
  signal actionInvoked(string identifier)
  signal execInvoked(int index)
  signal linkOpened()

  readonly property bool critical: row.urgency === 2
  readonly property color dimColor: Qt.darker(Commons.Color.notifications.text, 1.4)
  readonly property color bodyColor: Qt.darker(Commons.Color.notifications.text, 1.15)
  readonly property color accentColor: critical ? Commons.Color.urgent
                                               : (row.urgency === 0 ? dimColor : Commons.Color.notifications.countdown)
  readonly property bool hasBody: String(row.body || "").length > 0
  readonly property bool isScreenshotToast: {
    var a = String(row.app || "").toLowerCase()
    var s = String(row.summary || "").toLowerCase()
    return a === "omasnap" || a === "screenshot" || s.indexOf("screenshot ") === 0
  }
  readonly property bool isTodoToast: {
    return String(row.app || "").toLowerCase() === "acid.todo"
  }
  readonly property var todoParsed: {
    var raw = String(row.body || "").trim()
    var m = raw.match(/^(.*?)\s{2,}\(([^()]+)\)\s*$/)
    if (m) return { task: String(m[1] || "").trim(), when: String(m[2] || "").trim() }
    var m2 = raw.match(/^(.*?)\s+\(([^()]+)\)\s*$/)
    if (m2) return { task: String(m2[1] || "").trim(), when: String(m2[2] || "").trim() }
    return { task: raw, when: "" }
  }
  readonly property string todoTaskText: todoParsed.task
  readonly property string todoTimeChip: todoParsed.when
  readonly property bool todoHasPersian: /[\u0600-\u06FF]/.test(todoTaskText)
  readonly property string todoTitleText: {
    var s = String(row.summary || "").trim()
    s = s.replace(/^󰥔\s*/, "").replace(/^◷\s*/, "").trim()
    return s || "Alo! Yaaadet nareee!"
  }
  readonly property bool screenshotCopied: String(row.summary || "").toLowerCase().indexOf("copied") >= 0
  readonly property string ageText: ago()
  readonly property bool redacted: Store.redacted(row)
  // Omarchy's own toasts and bare notify-send calls name no source worth a
  // letter, and a summary that opens with its own glyph already has its mark.
  readonly property bool anonymous: row.app === "omarchy-action" || row.app === "notify-send"
  readonly property bool glyphLed: Delivery.summaryStartsWithGlyph(row.summary)
  readonly property real contentPaddingY: hasBody ? Style.space(10) : Style.space(7)
  // A card behind the front of a collapsed deck is a shape: the cards are
  // translucent, so its text would read through the one in front. The text
  // fades as the deck moves (opening, closing, a card arriving over it or
  // leaving it the front) and jumps with it when a keypress skips the move.
  // It goes out in half the time it comes in, so a card arriving over this one
  // doesn't show both texts at once.
  property real contentOpacity: expanded || place.front ? 1 : 0
  Behavior on contentOpacity {
    id: contentFade
    enabled: !(card.scene && card.scene.jumping)
    NumberAnimation {
      duration: contentFade.targetValue > 0 ? card.fade : card.fade / 2
      easing.type: Easing.OutCubic
    }
  }

  // The body opens in an open deck, or on hover when nothing else is on
  // screen. Never in a collapsed stack: every card there is drawn at the front
  // one's height, so a tall one would hang out of it.
  readonly property bool bodyOpen: expanded || (hovered && sole)
  readonly property int bodyLines: bodyOpen ? 8 : 2

  // Every code the body carried; two or more have to say which they copy.
  readonly property var foundCodes: {
    var all = String(row.codes || row.code || "").split(" ")
    var out = []
    for (var i = 0; i < all.length; i++) if (all[i]) out.push(all[i])
    return out
  }

  // Buttons an Omarchy sender asked for (--action), as commands the shell runs.
  readonly property var execActions: Security.parseExecActions(row.execActions) || []

  // Every button, in Delivery.deeds' order, with the code labels translated.
  // Screenshots open directly when clicking the notification card itself (no Open/Edit bar).
  readonly property var allDeeds: {
    if (isScreenshotToast || isTodoToast) return []
    var out = Delivery.deeds(row, actions)
    for (var i = 0; i < out.length; i++)
      if (out[i].kind === "code")
        out[i].label = foundCodes.length > 1 ? I18n.t("notifications.copyThisCode").arg(out[i].value)
                                             : I18n.t("notifications.copyCode")
    return out
  }

  // Marks on the headline. Buttons say for themselves that a card can be
  // acted on; a verification code is marked even where they are hidden.
  readonly property var marks: {
    var out = []
    if (String(row.code || "")) out.push("\u{f0306}")
    return out
  }

  function doDeed(deed) {
    var kind = String(deed.kind || "")
    if (kind === "action") { actionInvoked(String(deed.value)); return }
    if (kind === "exec") { execInvoked(Number(deed.value)); return }
    codeCopied(String(deed.value))
    copiedCode = String(deed.value)
    tick.restart()
  }

  // The code last copied, ticked for a moment: copying is silent.
  property string copiedCode: ""
  Timer { id: tick; interval: 1400; onTriggered: card.copiedCode = "" }

  // Pausing holds the remaining time rather than restarting it.
  // An update (replaces_id) rewrites the row in place with a new arrival
  // time, and gets a fresh display period of its own duration. Its picture
  // may be new at the same path, so the image is read again too.
  // Screenshots stay crisp and snappy (3.5s total) instead of lingering for 10s.
  readonly property real effectiveDuration: isScreenshotToast
      ? Math.min(Number(row.duration || 0) > 0 ? Number(row.duration) : 3500, 3500)
      : Number(row.duration || 0)
  property real remaining: effectiveDuration
  readonly property bool ticking: effectiveDuration > 0 && !paused
  readonly property string arrival: String(row.ts) + ":" + String(row.duration)
  property bool reloading: false
  onArrivalChanged: {
    remaining = effectiveDuration
    thumb.failed = 0
    reloading = true
    Qt.callLater(function() { card.reloading = false })
  }

  // Coarse: nothing draws the time left, only the expiry needs it.
  Timer {
    interval: 500
    repeat: true
    running: card.ticking && card.remaining > 0
    onTriggered: {
      card.remaining -= interval
      if (card.remaining <= 0) card.expired()
    }
  }

  // Single-line toasts without action buttons hug their text (within
  // [minWidth, maxWidth]); body and button cards keep the standard column.
  // At rest, single-line toasts omit the right-side stamp/close slot so left
  // and right padding stay even, expanding smoothly on hover for the close mark.
  readonly property bool dynamicWidth: !isScreenshotToast && !isTodoToast && !hasBody && allDeeds.length === 0
  readonly property bool rightSideReserved: !dynamicWidth || hovered || ageText.length > 0
  readonly property real naturalWidth: Math.ceil(
    plate.contentLeftInset + plate.contentRightInset
    + Style.space(12) * 2
    + (thumb.visible ? thumb.width + layout.spacing : 0)
    + titleProbe.implicitWidth + 1
    + (titleMarks.visible ? titleMarks.width + Style.space(7) : 0)
    + (rightSideReserved ? rightSide.width + Style.space(8) : 0)
  )
  readonly property real targetWidth: dynamicWidth
      ? Math.min(maxWidth, Math.max(minWidth, naturalWidth))
      : baseWidth
  property real drawnWidth: targetWidth

  width: drawnWidth > 0 ? drawnWidth : targetWidth
  height: body.height

  LayoutMirroring.enabled: Commons.I18n.rightToLeft
  LayoutMirroring.childrenInherit: true

  // ---------------------------------------------------- what the scene reads
  //
  // Summed explicitly rather than taken from the laid-out height minus the
  // action area: that area's height derives from the card's, so subtracting it
  // back out is a binding loop. hasBody, not bodyBox.visible: Item.visible
  // includes ancestors, and an inactive output must not shrink the measurement.
  readonly property real textBlock:
      headline.height + (hasBody ? column.spacing + bodyBox.height : 0)

  // The same block at its two-line height: the icon is centred on this so a
  // body opening on hover does not walk it down the card.
  readonly property real restingBlock:
      headline.height + (hasBody ? column.spacing + bodyBox.restHeight : 0)

  // A block shorter than the mark is centred against it, measured at rest.
  readonly property real textOffset: Math.max(0, (thumb.height - restingBlock) / 2)

  readonly property real catStageHeight: 46
  readonly property real catMetaHeight: 34
  readonly property real catGap: Style.space(5)
  readonly property real fixedHeight: isScreenshotToast
      ? (plate.borderTop + plate.borderBottom + Style.space(7) * 2 + catStageHeight + catGap + catMetaHeight)
      : (isTodoToast
          ? 78
          : (plate.borderTop + plate.borderBottom + contentPaddingY * 2 + Math.max(thumb.height, textOffset + textBlock)))

  // The height this card's *state* implies, a step function the deck lays out
  // from. Feeding a mid-animation height back into the layout stalls the stack.
  readonly property real targetHeight: fixedHeight + deedArea.wanted

  // The height the scene says it is right now, on the way there.
  property real drawnHeight: targetHeight


  y: scene ? scene.at(row.key, "y") : 0
  z: place.z
  scale: scene ? scene.at(row.key, "scale") : 1
  opacity: place.hidden ? 0 : (scene ? scene.at(row.key, "opacity") : 1)
  transformOrigin: Item.Top

  // `visible` is deliberately unbound: anything derived from layout output
  // (opacity, place.hidden) closes a binding loop through `heights`. A hidden
  // card is at opacity 0 and costs no drawing; `enabled` refuses the pointer.
  enabled: !place.hidden && !place.leaving

  // Alert Cartridge plate: crisp 0px border colored by urgency, left accent strip, and hard shadow inside slot bounds.
  readonly property color cartridgeBorderColor: card.critical
    ? "#e06c75"
    : (card.isTodoToast ? "#f0be67" : (card.isScreenshotToast ? "#5ce1e6" : (card.row.urgency === 0 ? "#5ce1e6" : Commons.Color.accent)))
  readonly property real totalDuration: Math.max(1, card.effectiveDuration || 1)
  readonly property real remainingFraction: card.effectiveDuration > 0
    ? Math.max(0, Math.min(1, card.remaining / totalDuration))
    : 0

  BorderSurface {
    id: plate
    width: body.width
    height: body.height
    radius: 0
    color: "#0f1226"
    borderSpec: Border.flat(card.cartridgeBorderColor, 2)
  }

  // Left pixel urgency stripe inside the cartridge.
  Rectangle {
    x: plate.borderLeft
    y: plate.borderTop
    width: 3
    height: Math.max(0, body.height - plate.borderTop - plate.borderBottom)
    radius: 0
    color: card.isTodoToast ? "#5ce1e6" : (card.isScreenshotToast ? "#f0be67" : card.cartridgeBorderColor)
    opacity: card.contentOpacity
  }

  // Bottom cyan/coral countdown rail (kept cleanly flush under the action bar).
  Rectangle {
    z: 10
    visible: Number(card.row.duration || 0) > 0
    x: plate.borderLeft
    y: body.height - plate.borderBottom - 2
    width: Math.max(0, body.width - plate.borderLeft - plate.borderRight)
    height: 2
    radius: 0
    color: "#1a1f3d"

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * card.remainingFraction
      radius: 0
      color: card.critical ? "#e06c75" : "#5ce1e6"

      Behavior on width {
        enabled: card.ticking
        NumberAnimation { duration: 480; easing.type: Easing.Linear }
      }
    }
  }

  // The keyboard's card is tinted with the theme's hover fill, buttons and all.
  Rectangle {
    anchors.fill: plate
    anchors { leftMargin: plate.borderLeft; rightMargin: plate.borderRight
              topMargin: plate.borderTop; bottomMargin: plate.borderBottom }
    visible: card.selected
    color: Style.hoverFillFor(Commons.Color.notifications.text, Commons.Color.accent)
  }

  // ---- Cat Courier -> Folder animation state (compact & snappy!) ----
  QtObject {
    id: catAnim
    property real catX: 16
    property real hopY: 0
    property real photoX: 16
    property real photoY: 3
    property real photoScale: 1
    property real photoOpacity: 1
    property real folderPop: 0
    property real checkScale: 0
    property int stepTick: 0
    property bool delivered: false
    property bool blinking: false

    function replay() {
      catSeq.stop()
      if (!card.isScreenshotToast) return
      if (Style.reduceMotion) {
        catX = 132
        hopY = 0
        photoX = 286
        photoY = 14
        photoScale = 0.78
        photoOpacity = 0.9
        folderPop = 0
        checkScale = 1
        delivered = true
        return
      }
      catX = 16
      hopY = 0
      photoX = 16
      photoY = 3
      photoScale = 1
      photoOpacity = 1
      folderPop = 0
      checkScale = 0
      delivered = false
      catSeq.restart()
    }
  }

  Connections {
    target: card
    function onArrivalChanged() { catAnim.replay() }
    function onIsScreenshotToastChanged() { if (card.isScreenshotToast) catAnim.replay() }
  }
  Component.onCompleted: if (card.isScreenshotToast) catAnim.replay()

  Timer {
    interval: 140
    repeat: true
    running: card.isScreenshotToast && !Style.reduceMotion
    onTriggered: {
      catAnim.stepTick = (catAnim.stepTick + 1) % 2
      catAnim.blinking = (Math.floor(Date.now() / 320) % 10 === 0)
    }
  }

  SequentialAnimation {
    id: catSeq
    // Phase 1: Snappy trot carrying real screenshot overhead (520ms)
    ParallelAnimation {
      NumberAnimation { target: catAnim; property: "catX"; from: 16; to: 132; duration: 520; easing.type: Easing.InOutQuad }
      NumberAnimation { target: catAnim; property: "photoX"; from: 16; to: 132; duration: 520; easing.type: Easing.InOutQuad }
      SequentialAnimation {
        NumberAnimation { target: catAnim; property: "hopY"; to: 3; duration: 130; easing.type: Easing.OutQuad }
        NumberAnimation { target: catAnim; property: "hopY"; to: 0; duration: 130; easing.type: Easing.InQuad }
        NumberAnimation { target: catAnim; property: "hopY"; to: 3; duration: 130; easing.type: Easing.OutQuad }
        NumberAnimation { target: catAnim; property: "hopY"; to: 0; duration: 130; easing.type: Easing.InQuad }
      }
    }
    // Phase 2: Quick toss hop + photo arcs into ~/Pictures folder (300ms)
    ParallelAnimation {
      SequentialAnimation {
        NumberAnimation { target: catAnim; property: "hopY"; to: 7; duration: 120; easing.type: Easing.OutQuad }
        NumberAnimation { target: catAnim; property: "hopY"; to: 0; duration: 150; easing.type: Easing.InQuad }
      }
      NumberAnimation { target: catAnim; property: "photoX"; to: 288; duration: 300; easing.type: Easing.OutCubic }
      SequentialAnimation {
        NumberAnimation { target: catAnim; property: "photoY"; to: 0; duration: 120; easing.type: Easing.OutQuad }
        NumberAnimation { target: catAnim; property: "photoY"; to: 15; duration: 180; easing.type: Easing.InQuad }
      }
      NumberAnimation { target: catAnim; property: "photoScale"; to: 0.72; duration: 300; easing.type: Easing.InOutQuad }
    }
    // Phase 3: Folder snaps + mint check pops (180ms)
    ScriptAction { script: catAnim.delivered = true }
    ParallelAnimation {
      SequentialAnimation {
        NumberAnimation { target: catAnim; property: "folderPop"; to: 2; duration: 75; easing.type: Easing.OutQuad }
        NumberAnimation { target: catAnim; property: "folderPop"; to: 0; duration: 95; easing.type: Easing.InQuad }
      }
      NumberAnimation { target: catAnim; property: "checkScale"; from: 0; to: 1; duration: 160; easing.type: Easing.OutBack }
      SequentialAnimation {
        NumberAnimation { target: catAnim; property: "hopY"; to: 4; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: catAnim; property: "hopY"; to: 0; duration: 100; easing.type: Easing.InQuad }
      }
    }
  }

  // ---- A · Cat Pager Hop animation state (acid.todo reminders) ----
  QtObject {
    id: pagerAnim
    property int phase: 0
    property real catHopY: 0
    property real pagerShakeX: 0
    property bool wave1: false
    property bool wave2: false
    property bool blinking: false
    property color screenColor: "#5ce1e6"
    property bool alertOn: true

    function step() {
      if (Style.reduceMotion) {
        catHopY = 0
        pagerShakeX = 0
        wave1 = true
        wave2 = false
        blinking = false
        screenColor = "#5ce1e6"
        alertOn = true
        return
      }
      phase = (phase + 1) % 6
      if (phase === 0) {
        // 1. Idle
        catHopY = 0; pagerShakeX = 0; wave1 = false; wave2 = false; screenColor = "#5ce1e6"; alertOn = true
      } else if (phase === 1) {
        // 2. Hop!
        catHopY = 6; pagerShakeX = 2; wave1 = true; wave2 = false; screenColor = "#ffd580"; alertOn = true
      } else if (phase === 2) {
        // 3. Buzz!
        catHopY = 2; pagerShakeX = -2; wave1 = true; wave2 = true; screenColor = "#e06c75"; alertOn = true
      } else if (phase === 3) {
        // 3b. Buzz right
        catHopY = 4; pagerShakeX = 2; wave1 = true; wave2 = true; screenColor = "#ffd580"; alertOn = false
      } else if (phase === 4) {
        // 4. Land (squash)
        catHopY = -2; pagerShakeX = 0; wave1 = false; wave2 = true; screenColor = "#6fd6a7"; alertOn = true
      } else {
        // Rest beat
        catHopY = 0; pagerShakeX = 0; wave1 = false; wave2 = false; screenColor = "#5ce1e6"; alertOn = true
      }
      blinking = (phase === 5)
    }
  }

  Timer {
    interval: 200
    repeat: true
    running: card.isTodoToast && !Style.reduceMotion
    onTriggered: pagerAnim.step()
  }

  Item {
    id: body
    width: parent.width
    height: card.drawnHeight
    clip: true

    // ---- A · Cat Pager Hop layout (acid.todo reminder notification) ----
    Row {
      id: todoPagerLayout
      visible: card.isTodoToast
      opacity: card.contentOpacity
      anchors {
        left: parent.left
        right: parent.right
        verticalCenter: parent.verticalCenter
        leftMargin: plate.contentLeftInset + Style.space(11)
        rightMargin: plate.contentRightInset + Style.space(11)
      }
      spacing: Style.space(11)

      // 58x54 deep-space pixel stage
      Rectangle {
        id: pagerStage
        width: 58
        height: 54
        radius: 0
        color: "#060812"
        border.width: 2
        border.color: "#28305c"
        anchors.verticalCenter: parent.verticalCenter
        clip: true

        // Tiny stars
        Rectangle { x: 8;  y: 7;  width: 2; height: 2; color: "#6f7ba8" }
        Rectangle { x: 28; y: 5;  width: 2; height: 2; color: "#5ce1e6"; opacity: pagerAnim.wave1 ? 1 : 0.45 }
        Rectangle { x: 46; y: 8;  width: 2; height: 2; color: "#ffd580"; opacity: pagerAnim.wave2 ? 1 : 0.35 }

        // Ground line
        Rectangle { x: 4; y: 45; width: 50; height: 2; color: "#28305c" }

        // Cat ground shadow
        Rectangle {
          x: 10
          y: 43
          width: pagerAnim.catHopY > 2 ? 14 : 18
          height: 2
          color: "#1a1f3d"
          Behavior on width { NumberAnimation { duration: Style.duration(120) } }
        }

        // Golden Dock Cat (pixel sprite, 2x scale)
        Item {
          id: pagerCat
          x: 8
          y: Math.round(20 - pagerAnim.catHopY)
          width: 20
          height: 22
          Behavior on y {
            enabled: !Style.reduceMotion
            NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
          }

          // Tail
          Rectangle { x: -4; y: 10 + (pagerAnim.catHopY > 1 ? -2 : 0); width: 4; height: 4; color: "#f0be67" }
          Rectangle { x: -6; y: 6 + (pagerAnim.catHopY > 1 ? -2 : 0);  width: 2; height: 4; color: "#ffe4a3" }

          // Ears
          Rectangle { x: 2;  y: 0; width: 4; height: 4; color: "#f0be67" }
          Rectangle { x: 2;  y: 0; width: 4; height: 1; color: "#ffe4a3" }
          Rectangle { x: 14; y: 0; width: 4; height: 4; color: "#f0be67" }
          Rectangle { x: 14; y: 0; width: 4; height: 1; color: "#ffe4a3" }

          // Head/body
          Rectangle { x: 2; y: 4; width: 16; height: 14; color: "#f0be67" }
          Rectangle { x: 2; y: 4; width: 16; height: 2;  color: "#ffe4a3" }

          // Dark visor + blinking cyan eyes
          Rectangle { x: 4;  y: 8; width: 12; height: 6; color: "#060812" }
          Rectangle { x: 6;  y: pagerAnim.blinking ? 11 : 9; width: 2; height: pagerAnim.blinking ? 1 : 4; color: "#5ce1e6" }
          Rectangle { x: 12; y: pagerAnim.blinking ? 11 : 9; width: 2; height: pagerAnim.blinking ? 1 : 4; color: "#5ce1e6" }

          // Tiny pink mouth/nose
          Rectangle { x: 9; y: 15; width: 2; height: 2; color: "#e06c75" }

          // Feet
          Rectangle { x: 4;  y: 18; width: 4; height: 4; color: "#ffd580" }
          Rectangle { x: 12; y: 18; width: 4; height: 4; color: "#ffd580" }
        }

        // Buzzing Pixel Pager
        Item {
          id: pixelPager
          x: Math.round(33 + pagerAnim.pagerShakeX)
          y: 26
          width: 12
          height: 16
          Behavior on x {
            enabled: !Style.reduceMotion
            NumberAnimation { duration: Style.duration(80); easing.type: Easing.Linear }
          }

          // Alert beacon above pager
          Rectangle { visible: pagerAnim.alertOn; x: 5; y: -6; width: 2; height: 4; color: "#e06c75" }
          Rectangle { visible: pagerAnim.wave2;   x: 1; y: -9; width: 2; height: 2; color: "#ffd580" }

          // Pager casing
          Rectangle { x: 0; y: 0; width: 12; height: 16; color: "#28305c" }
          Rectangle { x: 0; y: 0; width: 12; height: 2;  color: "#6f7ba8" }
          // Glowing screen
          Rectangle {
            x: 2; y: 3; width: 8; height: 5
            color: pagerAnim.screenColor
            Behavior on color { ColorAnimation { duration: Style.duration(90) } }
          }
          // Buttons
          Rectangle { x: 2; y: 10; width: 3; height: 3; color: "#f0be67" }
          Rectangle { x: 7; y: 10; width: 3; height: 3; color: "#6fd6a7" }
        }

        // Animated cyan sound waves
        Rectangle {
          visible: pagerAnim.wave1
          x: 47; y: 18; width: 2; height: 10; color: "#5ce1e6"
        }
        Rectangle {
          visible: pagerAnim.wave2
          x: 51; y: 14; width: 2; height: 18; color: "#5ce1e6"; opacity: 0.72
        }
      }

      // Right content column
      Column {
        width: parent.width - pagerStage.width - parent.spacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        // Title + cyan time chip + hover close button
        Item {
          width: parent.width
          height: 18

          Row {
            anchors.left: parent.left
            anchors.right: todoTimeBadge.visible ? todoTimeBadge.left : (card.hovered ? todoClose.left : parent.right)
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            Text {
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              text: "󰥔"
              color: "#5ce1e6"
              font.family: Style.font.family
              font.pixelSize: 13
              font.bold: true
            }

            Text {
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(1, parent.width - 19)
              elide: Text.ElideRight
              text: card.todoTitleText
              color: "#eef3ff"
              font.family: Style.font.family
              font.pixelSize: 13
              font.bold: true
            }
          }

          Rectangle {
            id: todoTimeBadge
            visible: card.todoTimeChip.length > 0
            anchors.right: card.hovered ? todoClose.left : parent.right
            anchors.rightMargin: card.hovered ? 6 : 0
            anchors.verticalCenter: parent.verticalCenter
            width: todoTimeTxt.implicitWidth + 10
            height: 16
            radius: 0
            color: "#060812"
            border.width: 1
            border.color: "#5ce1e6"

            Text {
              id: todoTimeTxt
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: card.todoTimeChip
              color: "#5ce1e6"
              font.family: Style.font.family
              font.pixelSize: 10
              font.bold: true
            }
          }

          Item {
            id: todoClose
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 14; height: 14
            visible: card.hovered
            enabled: card.hovered
            readonly property bool hot: card.pointerOver(todoClose)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "✕"
              color: todoClose.hot ? "#e06c75" : "#91a0c9"
              font.family: Style.font.family
              font.pixelSize: 11
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              anchors.margins: -3
              cursorShape: Qt.PointingHandCursor
              onClicked: card.dismissed()
            }
          }
        }

        // Task body (supports Persian RTL & English seamlessly)
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: card.todoTaskText
          color: "#dfe6fa"
          elide: Text.ElideRight
          maximumLineCount: 1
          horizontalAlignment: card.todoHasPersian ? Text.AlignRight : Text.AlignLeft
          font.family: card.todoHasPersian ? "Vazirmatn NL" : Style.font.family
          font.pixelSize: card.todoHasPersian ? 12 : 12
          font.bold: !card.todoHasPersian
          font.weight: card.todoHasPersian ? Font.DemiBold : Font.Bold
        }

        // Action pills: real working DONE & +10M snooze
        Row {
          spacing: 6

          Rectangle {
            id: todoDoneBtn
            width: todoDoneTxt.implicitWidth + 10
            height: 16
            radius: 0
            color: card.pointerOver(todoDoneBtn) ? "#19382e" : "#141933"
            border.width: 1
            border.color: "#6fd6a7"

            Text {
              id: todoDoneTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "✓ DONE"
              color: "#6fd6a7"
              font.family: Style.font.family
              font.pixelSize: 9
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              anchors.margins: -2
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                Util.execArgv(["omarchy-shell", "acid.todo", "doneByText", card.todoTaskText])
                card.dismissed()
              }
            }
          }

          Rectangle {
            id: todoSnoozeBtn
            width: todoSnoozeTxt.implicitWidth + 10
            height: 16
            radius: 0
            color: card.pointerOver(todoSnoozeBtn) ? "#332917" : "#141933"
            border.width: 1
            border.color: "#f0be67"

            Text {
              id: todoSnoozeTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "+10M"
              color: "#ffd580"
              font.family: Style.font.family
              font.pixelSize: 9
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              anchors.margins: -2
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                Util.execArgv(["omarchy-shell", "acid.todo", "snoozeByText", card.todoTaskText, "10"])
                card.dismissed()
              }
            }
          }

          Rectangle {
            width: todoSrcTxt.implicitWidth + 10
            height: 16
            radius: 0
            color: "#060812"
            border.width: 1
            border.color: "#28305c"

            Text {
              id: todoSrcTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "ACID.TODO"
              color: "#91a0c9"
              font.family: Style.font.family
              font.pixelSize: 9
              font.bold: true
            }
          }
        }
      }
    }

    // ---- A · Cat Courier -> Folder layout (compact screenshot notification) ----
    Column {
      id: catShotLayout
      visible: card.isScreenshotToast
      opacity: card.contentOpacity
      anchors {
        left: parent.left
        top: parent.top
        leftMargin: plate.contentLeftInset + Style.space(11)
        topMargin: plate.contentTopInset + Style.space(7)
      }
      width: Math.max(1, card.targetWidth - plate.contentLeftInset - plate.contentRightInset - Style.space(11) * 2)
      spacing: card.catGap

      // Compact 46px deep-space pixel stage
      Rectangle {
        id: catStage
        width: parent.width
        height: card.catStageHeight
        radius: 0
        color: "#060812"
        border.width: 1
        border.color: "#28305c"
        clip: true

        // Distant stars
        Rectangle { x: 24;  y: 8;  width: 2; height: 2; color: "#6f7ba8" }
        Rectangle { x: 102; y: 11; width: 2; height: 2; color: "#5ce1e6" }
        Rectangle { x: 204; y: 7;  width: 2; height: 2; color: "#b38cd9" }
        Rectangle { x: 246; y: 14; width: 2; height: 2; color: "#6f7ba8" }

        // Dotted cyan/mint runway
        Rectangle { x: 10; y: 39; width: parent.width - 20; height: 2; color: "#28305c" }
        Repeater {
          model: 7
          Rectangle {
            required property int index
            x: 18 + index * 44
            y: 39
            width: 12
            height: 2
            color: index >= 5 ? "#6fd6a7" : "#5ce1e6"
          }
        }

        // Dotted throw arc
        Rectangle { visible: catAnim.photoX > 142; x: 178; y: 9;  width: 4; height: 2; color: "#5ce1e6"; opacity: catAnim.delivered ? 0.5 : 1 }
        Rectangle { visible: catAnim.photoX > 162; x: 198; y: 6;  width: 4; height: 2; color: "#5ce1e6"; opacity: catAnim.delivered ? 0.5 : 1 }
        Rectangle { visible: catAnim.photoX > 184; x: 218; y: 7;  width: 4; height: 2; color: "#6fd6a7"; opacity: catAnim.delivered ? 0.5 : 1 }
        Rectangle { visible: catAnim.photoX > 208; x: 238; y: 11; width: 4; height: 2; color: "#6fd6a7"; opacity: catAnim.delivered ? 0.5 : 1 }
        Rectangle { visible: catAnim.photoX > 232; x: 258; y: 16; width: 4; height: 2; color: "#f0be67"; opacity: catAnim.delivered ? 0.5 : 1 }

        // Motion dash trail
        Item {
          visible: !catAnim.delivered && catAnim.catX > 22 && catAnim.catX < 130
          x: Math.round(catAnim.catX - 20)
          y: 26
          Rectangle { x: 0; y: 3; width: 10; height: 2; color: "#28305c" }
          Rectangle { x: 8; y: 0; width: 7;  height: 2; color: "#5ce1e6"; opacity: 0.7 }
          Rectangle { x: 4; y: 7; width: 9;  height: 2; color: "#f0be67"; opacity: 0.55 }
        }

        // Compact ~/Pictures folder (back layer)
        Item {
          x: catStage.width - 66
          y: 12 + Math.round(catAnim.folderPop)
          width: 48
          height: 28

          Rectangle { x: 0; y: 1; width: 19; height: 5; color: "#f0be67" }
          Rectangle { x: 0; y: 6; width: 46; height: 22; color: "#b88a3a" }
        }

        // Real captured screenshot card (centered directly over cat -> arcs into folder)
        Rectangle {
          id: flyingShot
          x: Math.round(catAnim.photoX)
          y: Math.round(catAnim.photoY - (catAnim.delivered ? 0 : catAnim.hopY * 0.5))
          width: 30
          height: 20
          color: "#dfe6fa"
          scale: catAnim.photoScale
          opacity: catAnim.photoOpacity

          Rectangle {
            anchors.fill: parent
            anchors.margins: 1.5
            color: "#0f1226"
            clip: true

            Image {
              id: catShotImg
              anchors.fill: parent
              source: card.reloading ? "" : thumb.sent
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              visible: status === Image.Ready && thumb.sent !== ""
            }

            Item {
              anchors.fill: parent
              visible: catShotImg.status !== Image.Ready || thumb.sent === ""
              Rectangle { x: 3;  y: 3; width: 9; height: 9; color: "#5ce1e6" }
              Rectangle { x: 14; y: 5; width: 9; height: 2; color: "#f0be67" }
              Rectangle { x: 14; y: 9; width: 6; height: 2; color: "#6fd6a7" }
            }
          }
        }

        // Compact ~/Pictures folder (front flap over photo)
        Item {
          x: catStage.width - 66
          y: 12 + Math.round(catAnim.folderPop)
          width: 52
          height: 28

          Rectangle { x: 2; y: 13; width: 46; height: 15; color: "#f0be67" }
          Rectangle { x: 2; y: 13; width: 46; height: 2;  color: "#ffe4a3" }

          // Popping mint checkmark badge
          Rectangle {
            x: 38; y: -2; width: 12; height: 12
            color: "#060812"
            border.width: 2
            border.color: "#6fd6a7"
            scale: catAnim.checkScale
            visible: catAnim.checkScale > 0.05

            Rectangle { x: 2; y: 5; width: 2; height: 2; color: "#6fd6a7" }
            Rectangle { x: 4; y: 7; width: 2; height: 2; color: "#6fd6a7" }
            Rectangle { x: 6; y: 5; width: 2; height: 2; color: "#6fd6a7" }
            Rectangle { x: 8; y: 3; width: 2; height: 2; color: "#6fd6a7" }
          }
        }

        // Compact golden dock cat sprite (30x20)
        Item {
          id: catSprite
          x: Math.round(catAnim.catX)
          y: Math.round(21 - catAnim.hopY)
          width: 30
          height: 19

          // Tail
          Rectangle { x: -7; y: 9 + catAnim.stepTick; width: 6; height: 3; color: "#f0be67" }
          Rectangle { x: -9; y: 6 + catAnim.stepTick; width: 3; height: 4; color: "#ffe4a3" }
          // Paws
          Rectangle { visible: !catAnim.delivered; x: 2;  y: -1; width: 3; height: 5; color: "#f0be67" }
          Rectangle { visible: !catAnim.delivered; x: 25; y: -1; width: 3; height: 5; color: "#f0be67" }
          Rectangle { visible: catAnim.delivered;  x: 29; y: 3 - catAnim.stepTick * 2; width: 4; height: 7; color: "#f0be67" }
          // Ears
          Rectangle { x: 1;  y: 0; width: 5; height: 4; color: "#f0be67" }
          Rectangle { x: 1;  y: 0; width: 5; height: 1; color: "#ffe4a3" }
          Rectangle { x: 24; y: 0; width: 5; height: 4; color: "#f0be67" }
          Rectangle { x: 24; y: 0; width: 5; height: 1; color: "#ffe4a3" }
          // Head/body
          Rectangle { x: 0; y: 4; width: 30; height: 15; color: "#f0be67" }
          Rectangle { x: 0; y: 4; width: 30; height: 1;  color: "#ffe4a3" }
          // Dark visor
          Rectangle { x: 4; y: 7; width: 22; height: 8; color: "#060812" }
          // Glowing cyan eyes
          Rectangle { x: 12; y: catAnim.blinking ? 11 : 9; width: 4; height: catAnim.blinking ? 1 : 4; color: "#5ce1e6" }
          Rectangle { x: 20; y: catAnim.blinking ? 11 : 9; width: 4; height: catAnim.blinking ? 1 : 4; color: "#5ce1e6" }
        }
      }

      // Clean compact meta row
      Column {
        width: parent.width
        spacing: 2

        Item {
          width: parent.width
          height: Style.space(17)

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: shotBadge.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: "SCREENSHOT SAVED"
            color: "#dfe6fa"
            font.family: Style.font.family
            font.pixelSize: Math.max(14, Style.font.body)
            font.bold: true
          }

          Rectangle {
            id: shotBadge
            anchors.right: card.hovered ? shotClose.left : parent.right
            anchors.rightMargin: card.hovered ? 6 : 0
            anchors.verticalCenter: parent.verticalCenter
            width: shotBadgeTxt.implicitWidth + 10
            height: Style.space(16)
            color: "#060812"
            border.width: 1
            border.color: card.screenshotCopied ? "#5ce1e6" : "#6fd6a7"

            Text {
              id: shotBadgeTxt
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: card.screenshotCopied ? "COPIED" : "SAVED"
              color: card.screenshotCopied ? "#5ce1e6" : "#6fd6a7"
              font.family: Style.font.family
              font.pixelSize: Math.max(10, Style.font.caption)
              font.bold: true
            }
          }

          Item {
            id: shotClose
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 14; height: 14
            visible: card.hovered
            enabled: card.hovered
            readonly property bool hot: card.pointerOver(shotClose)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "✕"
              color: shotClose.hot ? "#e06c75" : "#91a0c9"
              font.family: Style.font.family
              font.pixelSize: 11
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              anchors.margins: -3
              cursorShape: Qt.PointingHandCursor
              onClicked: card.dismissed()
            }
          }
        }

        Item {
          width: parent.width
          height: Style.space(14)

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: shotDir.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: String(card.row.body || "1080p capture")
            color: "#c5d2f2"
            font.family: Style.font.family
            font.pixelSize: Math.max(11, Style.font.caption)
            font.bold: true
          }

          Text {
            id: shotDir
            textFormat: Text.PlainText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: card.hovered ? "OPEN ↗" : "~/Pictures"
            color: card.hovered ? "#5ce1e6" : "#ffd580"
            font.family: Style.font.family
            font.pixelSize: Math.max(11, Style.font.caption)
            font.bold: true
          }
        }
      }
    }

    Row {
      id: layout
      visible: !card.isScreenshotToast && !card.isTodoToast
      // Top-anchored: centred content would slide up as the card grows.
      // Always measure at targetWidth so cards collapsed behind a wider or
      // narrower front card keep a stable wrapped height across deck motion.
      anchors { left: parent.left; top: parent.top
                leftMargin: plate.contentLeftInset + Style.space(12)
                topMargin: plate.contentTopInset + card.contentPaddingY }
      width: Math.max(1, card.targetWidth
             - plate.contentLeftInset - plate.contentRightInset - Style.space(12) * 2)
      spacing: thumb.compact ? Style.space(8) : Style.space(12)

      // The sender's image, else the icon resolved for its source, else the
      // glyph an Omarchy sender asked for, else the first letter of the source.
      Item {
        id: thumb
        readonly property bool pictured: picture.status === Image.Ready && best !== ""
        readonly property bool glyphed: !pictured && String(card.row.glyph || "").length > 0
        readonly property bool lettered: !pictured && !glyphed && !card.anonymous && !card.glyphLed
        // A one-line toast keeps its glyph at text size beside the line.
        readonly property bool compact: glyphed && !card.hasBody
        readonly property real slot: Style.space(40)
        width: pictured || lettered ? slot : glyphed ? (compact ? glyphText.implicitWidth : slot) : 0
        height: width > 0 ? (compact ? glyphText.implicitHeight : slot) : 0
        visible: width > 0
        y: Math.max(0, (card.restingBlock - height) / 2)
        opacity: card.contentOpacity

        function entryIcon(icon) {
          var value = String(icon || "")
          if (value.charAt(0) === "/") return Util.fileUrl(value)
          if (!value) return ""
          // Always prefer Orbital Drift's crisp pixel icon set when available.
          if (card.scene && typeof card.scene.pixelIconUrl === "function") {
            var pixelUrl = card.scene.pixelIconUrl(value)
            if (pixelUrl) return pixelUrl
          }
          var library = card.scene && card.scene.shell ? card.scene.shell.appLibrary : null
          var indexed = library && library.iconIndex && Object.prototype.hasOwnProperty.call(library.iconIndex, value)
            ? library.iconIndex[value] : ""
          // User icon sets (Papercraft/Arcade) override Qt's cached themed lookup
          // and carry ?theme= so they redraw live on theme switches.
          if (indexed && library.userIconsPath && indexed.indexOf(library.userIconsPath) === 0)
            return library.iconSource(value)
          var themed = Quickshell.iconPath(value, true)
          if (themed) return themed
          // Qt can keep missing an installed icon; the app library's index
          // refreshes on app changes and keeps these icons available live.
          return indexed ? library.iconSource(value) : ""
        }

        // Only what the sender handed over and what is installed for its source:
        // Quickshell.iconPath answers "" for a missing icon when asked to check,
        // where a bare image://icon/ URL would draw a checkerboard.
        readonly property string sent: /^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(String(card.row.image || ""))
                                       ? String(card.row.image) : Security.localImageUrl(card.row.image)

        // Best first: the sender's picture, then the icon theme, then a
        // desktop entry's icon (Icons.candidates has the names). A file that will not load gives way to the next.
        function firstOf(names, look) {
          for (var i = 0; i < names.length; i++) {
            var found = look(names[i])
            if (found) return found
          }
          return ""
        }
        readonly property var sources: {
          var appsRevision = DesktopEntries.applications.values.length
          var pixelRevision = card.scene ? (card.scene.pixelIconRevision || 0) : 0
          var want = Icons.candidates(card.row)
          var hasPixel = card.scene && typeof card.scene.pixelIconUrl === "function"
          var pixelFromThemed = hasPixel ? firstOf(want.themed, function(name) { return card.scene.pixelIconUrl(name) }) : ""
          var pixelFromEntry = hasPixel ? firstOf(want.entries, function(name) {
            var entry = DesktopEntries.heuristicLookup(name)
            return entry ? card.scene.pixelIconUrl(entry.icon) : ""
          }) : ""
          var found = [sent,
            pixelFromThemed,
            pixelFromEntry,
            firstOf(want.themed, function(name) { return thumb.entryIcon(name) }),
            firstOf(want.entries, function(name) {
              var entry = DesktopEntries.heuristicLookup(name)
              return entry ? thumb.entryIcon(entry.icon) : ""
            })]
          return found.filter(function(url, i) { return url && found.indexOf(url) === i })
        }
        readonly property string sourcesKey: sources.join("\n")
        property int failed: 0
        onSourcesKeyChanged: failed = 0
        readonly property string best: sources[failed] || ""
        readonly property bool photo: best !== "" && best === sent
        readonly property bool mono: !photo && Icons.isSymbolic(best)

        Rectangle {
          anchors.fill: parent
          visible: thumb.lettered
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: card.cartridgeBorderColor

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: String(card.row.source || card.row.app || "?").substring(0, 1).toUpperCase()
            color: card.cartridgeBorderColor
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }
        }

        Text {
          id: glyphText
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: thumb.glyphed
          text: String(card.row.glyph || "")
          color: Commons.Color.notifications.text
          font.family: Delivery.omarchyGlyph(card.row.glyph) ? "omarchy" : Style.font.family
          font.pixelSize: (thumb.compact ? Style.font.icon : Style.font.displayLarge)
        }

        // Crisp slate frame around real photo/screenshot thumbnails so dark captures stay distinct.
        Rectangle {
          anchors.fill: parent
          anchors.margins: -1
          visible: thumb.pictured && thumb.photo
          radius: 0
          color: "#060812"
          border.width: 1
          border.color: "#28305c"
        }

        Image {
          id: picture
          anchors.fill: parent
          visible: thumb.pictured
          source: card.reloading ? "" : thumb.best
          onStatusChanged: if (status === Image.Error && thumb.failed < thumb.sources.length) thumb.failed += 1
          // A photo fills its square; an app icon keeps its own shape.
          fillMode: thumb.photo ? Image.PreserveAspectCrop : Image.PreserveAspectFit
          // Constant, so the slot resizing never reloads the image.
          sourceSize.width: Math.round(thumb.slot * Screen.devicePixelRatio)
          sourceSize.height: Math.round(thumb.slot * Screen.devicePixelRatio)
          smooth: thumb.photo
          mipmap: thumb.photo
          asynchronous: true
          // Always disable cache for swapped file:// icon packs and photos so switching
          // Appearance -> Icons updates notification artwork immediately without restart.
          cache: !(thumb.best.indexOf("file:") === 0)
          // A one-colour icon is brightened to a silhouette and tinted with the
          // theme's text colour, keeping its anti-aliased edge. A photo is
          // rounded like the card, only when the theme rounds at all.
          readonly property bool rounded: thumb.photo && Style.cornerRadius > 0
          opacity: thumb.mono ? 0.85 : 1
          layer.enabled: visible && (thumb.mono || rounded)
          layer.effect: MultiEffect {
            maskEnabled: picture.rounded
            maskSource: mask
            brightness: thumb.mono ? 1.0 : 0.0
            colorization: thumb.mono ? 1.0 : 0.0
            colorizationColor: Commons.Color.notifications.text
          }
        }

        Rectangle {
          id: mask
          anchors.fill: parent
          visible: false
          layer.enabled: true
          radius: Style.cornerRadius
          color: "black"
        }
      }

      Column {
        id: column
        y: card.textOffset
        width: layout.width - (thumb.visible ? thumb.width + layout.spacing : 0)
        spacing: Style.space(3)

        // Title, marks, and when it arrived.
        Item {
          id: headline
          width: parent.width
          height: Math.max(title.implicitHeight, rightSide.height)
          opacity: card.contentOpacity

          Text {
            textFormat: Text.PlainText
            id: title
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(1, parent.width
                   - (card.rightSideReserved ? rightSide.width + Style.space(8) : 0)
                   - (titleMarks.visible ? titleMarks.width + Style.space(7) : 0))
            text: card.redacted ? I18n.t("notifications.redactedSummary") : String(card.row.summary || "")
            color: Commons.Color.notifications.text
            font.family: Style.font.family
            font.pixelSize: Math.max(14, Style.font.title)
            font.bold: true
            wrapMode: Text.Wrap
            maximumLineCount: card.bodyOpen ? 8 : 3
            elide: Text.ElideRight
          }

          // Unwrapped measure of the headline so a single-line card can size
          // itself to its words without feeding back into title.width. Text
          // (not TextMetrics) shapes fallback glyphs like Nerd Font arrows at
          // their real advance.
          Text {
            id: titleProbe
            visible: false
            textFormat: Text.PlainText
            text: title.text
            font: title.font
          }

          Row {
            id: titleMarks
            visible: card.marks.length > 0
            anchors.verticalCenter: title.verticalCenter
            // Placed by arithmetic, so it follows a right-to-left card itself.
            readonly property real titleInk: Math.min(title.implicitWidth, title.width)
            x: card.LayoutMirroring.enabled
               ? title.x + title.width - titleInk - Style.space(7) - width
               : title.x + titleInk + Style.space(7)
            spacing: Style.space(5)

            Repeater {
              model: card.marks
              Text {
                textFormat: Text.PlainText
                required property var modelData
                text: modelData
                color: Commons.Color.notifications.text
                opacity: 0.9
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }
          }

          Row {
            id: rightSide
            anchors.right: parent.right
            anchors.verticalCenter: title.verticalCenter
            spacing: Style.space(5)

            // The time and the hover close mark share one square and
            // crossfade, so nothing in the headline moves.
            Item {
              width: Math.max(stamp.implicitWidth, shut.implicitWidth)
              height: Math.max(stamp.implicitHeight, shut.implicitHeight)
              anchors.verticalCenter: parent.verticalCenter

              Text {
                textFormat: Text.PlainText
                id: stamp
                anchors.centerIn: parent
                text: card.ageText
                color: card.dimColor
                opacity: card.hovered ? 0 : 1
                visible: opacity > 0.01
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }
              }

              Item {
                id: shut
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: closeMark.implicitWidth + Style.space(6)
                implicitHeight: closeMark.implicitHeight
                enabled: card.hovered
                opacity: card.hovered ? 1 : 0
                visible: opacity > 0.01
                readonly property bool hot: card.pointerOver(shut)
                Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }

                Text {
                  id: closeMark
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "✕"
                  color: shut.hot ? "#e06c75" : "#91a0c9"
                  font.family: Style.font.family
                  font.pixelSize: Math.max(12, Math.round(Style.font.caption * 1.44))
                  font.bold: true
                }

                MouseArea {
                  anchors.fill: parent
                  anchors.margins: -Style.space(3)
                  cursorShape: Qt.PointingHandCursor
                  onClicked: card.dismissed()
                }
              }
            }
          }
        }

        FontMetrics {
          id: metrics
          font.family: Style.font.family
          font.pixelSize: Math.max(12, Style.font.bodySmall)
        }

        // StyledText, not RichText: it covers the tags Markup lets through,
        // keeps links clickable, and can still end a long body in an ellipsis.
        Text {
          id: bodyBox
          width: parent.width
          // The closed height, read only by the icon so it does not move.
          readonly property real restHeight: Math.ceil(Math.max(1, metrics.height) * Math.min(2, lineCount))
          visible: card.hasBody
          opacity: card.contentOpacity

          textFormat: Text.StyledText
          text: card.redacted ? I18n.t("notifications.redactedBody") : String(card.row.bodyRich || "")
          color: "#c5d2f2"
          linkColor: "#5ce1e6"
          font.family: Style.font.family
          font.pixelSize: Math.max(12, Style.font.bodySmall)
          wrapMode: Text.Wrap
          maximumLineCount: card.bodyLines
          elide: Text.ElideRight
          // Second gate: Markup already drops anchors it will not vouch for.
          onLinkActivated: function(url) { card.linkOpened(); Security.openExternalUrl(url) }
        }
      }
    }

    // The buttons, as a bar along the card's bottom edge: a hairline above,
    // equal segments split by hairlines, three to a line, and a short last line
    // stretched across. Drawn in the card because the surface is clipped. In
    // an open deck only the card under the pointer, or the keyboard, has them;
    // otherwise the front card of each deck does.
    Item {
      id: deedArea
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                leftMargin: plate.borderLeft; rightMargin: plate.borderRight
                bottomMargin: plate.borderBottom }

      readonly property bool shown: !card.isTodoToast && !card.isScreenshotToast && card.allDeeds.length > 0 && card.showActions
      readonly property int columns: Math.max(1, Math.min(3, card.allDeeds.length))
      readonly property int rows: Math.ceil(card.allDeeds.length / columns)
      readonly property real rule: 1
      readonly property color ruleColor: "#28305c"
      readonly property real segmentHeight: card.isScreenshotToast ? Style.space(22) : Style.space(28)
      readonly property real barHeight: rows * (rule + segmentHeight)
      // What the state asks for; the drawn height is whatever slack the
      // scene has given the card so far.
      readonly property real wanted: shown ? barHeight + 2 : 0
      height: Math.max(0, card.drawnHeight - card.fixedHeight)
      visible: height > 0
      clip: true

      Item {
        id: deedRow
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Number(card.row.duration || 0) > 0 ? 2 : 0
        width: parent.width
        height: deedArea.barHeight
        opacity: deedArea.shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }

        Repeater {
          model: card.allDeeds
          DeedButton {
            required property var modelData
            required property int index
            readonly property int line: Math.floor(index / deedArea.columns)
            readonly property int slot: index % deedArea.columns
            readonly property int perLine: line < deedArea.rows - 1 ? deedArea.columns
                                           : card.allDeeds.length - line * deedArea.columns
            // Where the segment starts in reading order; the first action
            // sits on the right in a right-to-left language.
            readonly property real start: Math.round(slot * deedRow.width / perLine)
            deed: modelData
            toast: card
            hint: card.selected && index < 9 ? String(index + 1) : ""
            rule: deedArea.rule
            ruleColor: deedArea.ruleColor
            leftRule: slot > 0
            width: Math.round((slot + 1) * deedRow.width / perLine) - start
            x: card.LayoutMirroring.enabled ? deedRow.width - start - width : start
            y: line * (deedArea.rule + deedArea.segmentHeight)
            height: deedArea.rule + deedArea.segmentHeight
          }
        }
      }
    }

    // Under the content (z: -1) so buttons get their clicks first; anything
    // that does not accept a click falls through to here.
    MouseArea {
      anchors.fill: parent
      z: -1
      // Not hoverEnabled: a card taking hover would starve the deck's region.
      hoverEnabled: false
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor

      onClicked: function(mouse) {
        if (mouse.button === Qt.LeftButton) card.activated()
        else card.dismissed()
      }
    }
  }
}

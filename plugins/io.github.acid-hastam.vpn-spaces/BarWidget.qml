import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.acid-hastam.vpn-spaces"
  implicitWidth: root.vertical ? root.barSize : button.implicitWidth
  implicitHeight: root.vertical ? Math.max(root.barSize, button.implicitHeight) : button.implicitHeight

  property bool popupOpen: false
  property var profiles: []
  property var statuses: ({})
  property int activeCount: 0
  property int unknownCount: 0
  property bool probeTimedOut: false
  property bool probeStreamDone: false
  property bool probeExited: false
  property bool probeExitOk: false
  property string probeOutput: ""

  readonly property int maxProfiles: 16
  readonly property int maxStatusOutputBytes: 65536
  readonly property int perProfileOutputBytes: 4096
  readonly property int perProfileTimeoutSecs: 3
  readonly property int probeDeadlineMs: 6000
  readonly property string profilesPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/vpn-spaces/profiles.json"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() {
    popupOpen = false
  }

  function safeSlug(raw) {
    var s = String(raw || "").trim().toLowerCase()
    return /^[a-z0-9][a-z0-9_-]{0,11}$/.test(s) ? s : ""
  }

  function parseProfiles(rawText) {
    try {
      var parsed = JSON.parse(String(rawText || "[]"))
      if (Array.isArray(parsed)) {
        var clean = []
        for (var i = 0; i < parsed.length && i < root.maxProfiles; i++) {
          var item = parsed[i]
          if (!item || typeof item !== "object") continue
          var slug = safeSlug(item.profile)
          if (!slug) continue
          clean.push({
            profile: slug,
            label: String(item.label || slug).slice(0, 24),
            menuLabel: String(item.menuLabel || item.label || slug).slice(0, 40)
          })
        }
        root.profiles = clean
        root.refreshStatuses()
        return
      }
    } catch (e) {}
    root.profiles = []
    root.statuses = ({})
    root.activeCount = 0
    root.unknownCount = 0
  }

  function markAllUnknown() {
    var nextMap = ({})
    var list = root.profiles || []
    for (var i = 0; i < list.length; i++) {
      nextMap[list[i].profile] = { state: "unknown", up: false, handshake_age_s: -1 }
    }
    root.statuses = nextMap
    root.activeCount = 0
    root.unknownCount = list.length
  }

  function buildProbeScript() {
    return [
      "import json, os, re, selectors, subprocess, sys, time",
      "MAX_BYTES = " + root.perProfileOutputBytes,
      "TIMEOUT_S = " + root.perProfileTimeoutSecs + ".0",
      "MAX_PROFILES = " + root.maxProfiles,
      "LEGACY = {'turkey': 'vpn-tr', 'germany': 'vpn-de'}",
      "SLUG_RE = re.compile(r'^[a-z0-9][a-z0-9_-]{0,11}$')",
      "def emit(profile, state, up=False, hs=-1, ok=False):",
      "    hs_val = hs if isinstance(hs, int) and not isinstance(hs, bool) else -1",
      "    print(json.dumps({'profile': profile, 'state': state, 'up': bool(up), 'handshake_age_s': hs_val, 'probe_ok': bool(ok)}), flush=True)",
      "def kill_wait(proc):",
      "    proc.kill()",
      "    try: proc.wait(timeout=1.0)",
      "    except subprocess.TimeoutExpired: pass",
      "def probe_one(slug):",
      "    if not SLUG_RE.fullmatch(slug): return",
      "    ns = '/var/run/netns/vpn-' + slug",
      "    if not os.path.exists(ns) and slug in LEGACY:",
      "        leg = '/var/run/netns/' + LEGACY[slug]",
      "        if os.path.exists(leg): ns = leg",
      "    if not os.path.exists(ns):",
      "        emit(slug, 'down', False, -1, True); return",
      "    cmd = ['sudo', '-n', '/usr/local/bin/vpn-netns', '--profile', slug, 'status', '--json']",
      "    try: proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)",
      "    except OSError: emit(slug, 'unknown'); return",
      "    sel = selectors.DefaultSelector()",
      "    sel.register(proc.stdout, selectors.EVENT_READ)",
      "    buf = bytearray()",
      "    deadline = time.monotonic() + TIMEOUT_S",
      "    failed = False",
      "    try:",
      "        while True:",
      "            rem = deadline - time.monotonic()",
      "            if rem <= 0: failed = True; break",
      "            if not sel.select(rem): failed = True; break",
      "            chunk = os.read(proc.stdout.fileno(), MAX_BYTES + 1 - len(buf))",
      "            if not chunk: break",
      "            buf.extend(chunk)",
      "            if len(buf) > MAX_BYTES: failed = True; break",
      "    except OSError: failed = True",
      "    finally:",
      "        sel.close()",
      "        proc.stdout.close()",
      "    if failed:",
      "        kill_wait(proc); emit(slug, 'unknown'); return",
      "    rc = proc.poll()",
      "    if rc is None:",
      "        rem = deadline - time.monotonic()",
      "        if rem <= 0:",
      "            kill_wait(proc); emit(slug, 'unknown'); return",
      "        try: rc = proc.wait(timeout=rem)",
      "        except subprocess.TimeoutExpired:",
      "            kill_wait(proc); emit(slug, 'unknown'); return",
      "    try:",
      "        text = buf.decode('utf-8').strip()",
      "        obj = json.loads(text)",
      "    except (UnicodeDecodeError, ValueError):",
      "        emit(slug, 'unknown'); return",
      "    if not isinstance(obj, dict) or obj.get('profile') != slug or not isinstance(obj.get('up'), bool):",
      "        emit(slug, 'unknown'); return",
      "    if rc == 0 and obj['up'] is True:",
      "        emit(slug, 'up', True, obj.get('handshake_age_s', -1), True)",
      "    elif rc == 1 and obj['up'] is False:",
      "        emit(slug, 'no-tunnel', False, -1, True)",
      "    else:",
      "        emit(slug, 'unknown')",
      "for raw in sys.argv[1:MAX_PROFILES + 1]:",
      "    probe_one(raw.strip().lower())"
    ].join("\n")
  }

  function refreshStatuses() {
    if (statusProbe.running) return
    if (!root.profiles || root.profiles.length === 0) {
      root.statuses = ({})
      root.activeCount = 0
      root.unknownCount = 0
      return
    }
    var slugs = []
    for (var i = 0; i < root.profiles.length; i++) slugs.push(root.profiles[i].profile)
    root.probeTimedOut = false
    root.probeStreamDone = false
    root.probeExited = false
    root.probeExitOk = false
    root.probeOutput = ""
    // Run a direct (no-shell) bounded probe per profile that enforces:
    // - monotonic per-profile deadline (kills hung child),
    // - streaming byte limit (rejects oversized/truncated output),
    // - strict exit-code + JSON consistency (rc==0 for up, rc==1 for no-tunnel).
    statusProbe.command = ["python3", "-c", root.buildProbeScript()].concat(slugs)
    probeTimeoutTimer.restart()
    statusProbe.running = true
  }

  function maybeFinalizeProbe() {
    if (!root.probeStreamDone || !root.probeExited) return
    probeTimeoutTimer.stop()
    if (root.probeTimedOut || !root.probeExitOk || root.probeOutput.length > root.maxStatusOutputBytes) {
      root.markAllUnknown()
      return
    }
    root.applyStatusOutput(root.probeOutput)
  }

  function runAction(action, slug) {
    var s = safeSlug(slug)
    if (!s || !root.bar) return
    if (action === "up" || action === "restart" || action === "down") {
      if (action === "restart") {
        root.restartReplaySlug = s
        root.restartReplaySeq++
      }
      root.bar.run("sudo -n /usr/local/bin/vpn-netns --profile " + s + " " + action)
      actionRefreshTimer.restart()
    } else if (action === "ipinfo") {
      root.close()
      root.bar.run("xdg-terminal-exec -e bash -c 'sudo -n /usr/local/bin/vpn-netns --profile " + s + " exec-user \"$HOME/.local/bin/ip-info\"; echo; read -rp \"Press Enter to close...\" _'")
    }
  }

  function statusFor(slug) {
    var m = root.statuses || ({})
    return m[slug] || { state: "unknown", up: false, handshake_age_s: -1 }
  }

  function stateLabel(state) {
    if (state === "up") return strings.t("statusUp")
    if (state === "down") return strings.t("statusDown")
    if (state === "no-tunnel") return strings.t("statusNoTunnel")
    return strings.t("statusUnknown")
  }

  FileView {
    path: root.profilesPath
    watchChanges: true
    preload: true
    printErrors: false
    onLoaded: root.parseProfiles(text())
    onFileChanged: reload()
    onLoadFailed: {
      if (root.profiles.length === 0) {
        root.statuses = ({})
        root.activeCount = 0
        root.unknownCount = 0
      }
    }
  }

  function applyStatusOutput(rawText) {
    var allowed = ({})
    var nextMap = ({})
    var list = root.profiles || []
    for (var p = 0; p < list.length; p++) {
      var pSlug = list[p].profile
      allowed[pSlug] = true
      // Fail closed: any missing, rejected, or unparseable result stays "unknown".
      nextMap[pSlug] = { state: "unknown", up: false, handshake_age_s: -1 }
    }

    var text = String(rawText || "")
    if (text.length <= root.maxStatusOutputBytes) {
      var lines = text.split("\n")
      var limit = Math.min(lines.length, root.maxProfiles * 2)
      for (var i = 0; i < limit; i++) {
        var line = lines[i].trim()
        if (!line || line.charAt(0) !== "{") continue
        try {
          var obj = JSON.parse(line)
          var slug = root.safeSlug(obj.profile)
          if (!slug || !allowed[slug]) continue
          var state = "unknown"
          if (obj.probe_ok === true) {
            if (obj.state === "up" && obj.up === true) state = "up"
            else if (obj.state === "no-tunnel" && obj.up === false) state = "no-tunnel"
            else if (obj.state === "down" && obj.up === false) state = "down"
          }
          nextMap[slug] = {
            state: state,
            up: state === "up",
            handshake_age_s: typeof obj.handshake_age_s === "number" ? obj.handshake_age_s : -1
          }
        } catch (e) {}
      }
    }

    var upCount = 0
    var unkCount = 0
    for (var k = 0; k < list.length; k++) {
      var st = nextMap[list[k].profile]
      if (st.state === "up") upCount++
      else if (st.state === "unknown" || st.state === "no-tunnel") unkCount++
    }
    root.statuses = nextMap
    root.activeCount = upCount
    root.unknownCount = unkCount
  }

  Process {
    id: statusProbe
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.probeOutput = String(text || "").slice(0, root.maxStatusOutputBytes + 1)
        root.probeStreamDone = true
        root.maybeFinalizeProbe()
      }
    }
    onExited: function(exitCode, exitStatus) {
      root.probeExitOk = (exitCode === 0 && exitStatus === 0)
      root.probeExited = true
      root.maybeFinalizeProbe()
    }
  }

  Timer {
    id: probeTimeoutTimer
    interval: root.probeDeadlineMs
    onTriggered: {
      if (statusProbe.running) {
        root.probeTimedOut = true
        statusProbe.running = false
        root.markAllUnknown()
      }
    }
  }

  Timer {
    id: actionRefreshTimer
    interval: 1200
    onTriggered: root.refreshStatuses()
  }

  Timer {
    id: popupPollTimer
    interval: root.popupOpen ? 4000 : 10000
    repeat: true
    running: root.profiles.length > 0
    onTriggered: root.refreshStatuses()
  }

  property int orbitTick: 0
  property int refreshReplaySeq: 0
  property bool refreshFlashing: false
  property string restartReplaySlug: ""
  property int restartReplaySeq: 0

  Timer {
    id: refreshFlashTimer
    interval: 750
    onTriggered: root.refreshFlashing = false
  }
  Timer {
    interval: 340
    repeat: true
    running: root.activeCount > 0 && !root.vertical
    onTriggered: root.orbitTick = (root.orbitTick + 1) % 8
  }

  ShellIpc {
    target: "acid.vpn"
    function open(): void { root.refreshStatuses(); root.popupOpen = true }
    function close(): void { root.popupOpen = false }
    function toggle(): void { root.popupOpen = !root.popupOpen; if (root.popupOpen) root.refreshStatuses() }
    function replay(): void { root.refreshReplaySeq++ }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.activeCount > 0
    labelVisible: root.vertical
    hasVisualContent: true
    fixedWidth: root.vertical ? root.barSize : (vpnRow.implicitWidth + Style.space(18))
    fixedHeight: root.vertical ? -1 : (root.bar ? root.bar.barSize : Style.bar.sizeHorizontal)
    horizontalMargin: root.vertical ? 2 : 0
    verticalPadding: root.vertical ? 4 : 0

    // 2px hard pixel drop shadow
    Rectangle {
      visible: !root.vertical
      z: -2
      x: 2
      y: Math.round((parent.height - Style.space(24)) / 2) + 2
      width: parent.width
      height: Style.space(24)
      radius: 0
      color: "#060812"
    }

    Rectangle {
      visible: !root.vertical
      z: -1
      x: 0
      y: Math.round((parent.height - Style.space(24)) / 2)
      width: parent.width
      height: Style.space(24)
      radius: 0
      color: "#0f1226"
      border.width: 1
      border.color: (root.popupOpen || button.tooltipHovered) ? Commons.Color.accent : "#28305c"

      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 2
        color: root.activeCount > 0 ? "#5ce1e6" : (root.unknownCount > 0 ? "#f0be67" : "#485182")
      }

      Row {
        id: vpnRow
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 1
        spacing: Style.space(6)

        // Tunnel Planet pixel sprite (orbiting gold packet dot when VPN active)
        Item {
          anchors.verticalCenter: parent.verticalCenter
          width: 18
          height: 12

          // Stepped pixel planet globe
          Rectangle { x: 4; y: 1; width: 10; height: 10; color: root.activeCount > 0 ? "#6cb4f5" : "#485182" }
          Rectangle { x: 5; y: 0; width: 8; height: 12; color: root.activeCount > 0 ? "#6cb4f5" : "#485182" }
          // Continent blocks
          Rectangle { x: 6; y: 2; width: 3; height: 3; color: root.activeCount > 0 ? "#6fd6a7" : "#28305c" }
          Rectangle { x: 9; y: 6; width: 3; height: 3; color: root.activeCount > 0 ? "#91cbff" : "#28305c" }
          // Orbital tunnel ring
          Rectangle { x: 0; y: 6; width: 18; height: 1; color: root.activeCount > 0 ? Commons.Color.notifications.countdown : "#6f7ba8" }
          // Orbiting gold packet dot
          Rectangle {
            visible: root.activeCount > 0
            x: root.orbitTick * 2
            y: root.orbitTick < 4 ? 5 : 6
            width: 3
            height: 3
            color: Commons.Color.accent
          }
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          renderType: Text.QtRendering
          text: root.activeCount > 0
            ? ("VPN " + Commons.I18n.formatNumber(root.activeCount))
            : (root.unknownCount > 0 ? "VPN ?" : "VPN")
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: root.activeCount > 0
          color: root.activeCount > 0 ? "#f4f7ff" : "#6f7ba8"
        }
      }
    }
    text: {
      if (root.activeCount > 0) {
        var num = Commons.I18n.formatNumber(root.activeCount)
        return root.vertical ? ("\u{F0582}\n" + num) : ("\u{F0582} " + num)
      }
      if (root.unknownCount > 0) {
        return root.vertical ? "\u{F0582}\n?" : "\u{F0582} ?"
      }
      return "\u{F0582}"
    }
    tooltipText: {
      if (root.activeCount > 0 && root.unknownCount > 0)
        return strings.t("tooltipActiveUnknown")
          .arg(Commons.I18n.formatNumber(root.activeCount))
          .arg(Commons.I18n.formatNumber(root.unknownCount))
      if (root.activeCount > 0)
        return strings.tn("tooltipActive", root.activeCount).arg(Commons.I18n.formatNumber(root.activeCount))
      if (root.unknownCount > 0)
        return strings.tn("tooltipUnknown", root.unknownCount).arg(Commons.I18n.formatNumber(root.unknownCount))
      return strings.t("tooltipIdle")
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refreshStatuses()
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refreshStatuses()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(316))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      // A · Tunnel Switchboard header band
      Rectangle {
        width: parent.width
        height: Style.space(28)
        radius: 0
        color: "#1a1f3d"

        Row {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Rectangle {
            width: 5; height: 12; radius: 0
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Color.notifications.countdown
          }
          Text {
            textFormat: Text.PlainText
            text: "\u25C8 " + strings.t("title").toUpperCase()
            color: Commons.Color.notifications.countdown
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Rectangle {
            height: Style.space(18)
            width: upBadge.implicitWidth + Style.space(10)
            radius: 0
            color: "#060812"
            border.width: 1
            border.color: root.activeCount > 0 ? "#6fd6a7" : "#485182"
            anchors.verticalCenter: parent.verticalCenter
            Text {
              id: upBadge
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(root.activeCount) + " UP"
              color: root.activeCount > 0 ? "#6fd6a7" : "#6f7ba8"
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Rectangle {
            height: Style.space(18)
            width: rLbl.implicitWidth + Style.space(10)
            radius: 0
            color: rArea.containsMouse ? Commons.Color.accent : (root.refreshFlashing ? "#171d3d" : "#060812")
            border.width: 1
            border.color: rArea.containsMouse ? Commons.Color.accent : (root.refreshFlashing ? "#5ce1e6" : "#485182")
            anchors.verticalCenter: parent.verticalCenter
            Text {
              id: rLbl
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u21BB"
              color: rArea.containsMouse ? "#060812" : (root.refreshFlashing ? "#5ce1e6" : "#dfe6fa")
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
            MouseArea {
              id: rArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.refreshFlashing = true
                refreshFlashTimer.restart()
                root.refreshReplaySeq++
                root.refreshStatuses()
              }
            }
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 2
        color: Commons.Color.notifications.countdown
      }

      Text {
        visible: root.profiles.length === 0
        textFormat: Text.PlainText
        text: strings.t("noProfiles")
        color: "#6f7ba8"
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Repeater {
        model: root.profiles
        delegate: Rectangle {
          required property var modelData
          readonly property var st: root.statusFor(modelData.profile)
          readonly property string state: String(st.state || "unknown")
          readonly property bool isUp: state === "up"
          readonly property bool isDown: state === "down"
          readonly property bool isNsPresent: state === "up" || state === "no-tunnel" || state === "unknown"
          readonly property int hsAge: typeof st.handshake_age_s === "number" ? st.handshake_age_s : -1

          width: column.width
          height: rowCol.implicitHeight + Style.space(14)
          radius: 0
          color: isUp ? "#1a1f3d" : "#0a0c1a"
          border.width: 1
          border.color: isUp ? "#6fd6a7" : "#28305c"

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 3
            color: isUp ? "#6fd6a7" : "#28305c"
          }

          Column {
            id: rowCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.space(7)
            anchors.leftMargin: Style.space(10)
            spacing: Style.space(6)

            Item {
              width: parent.width
              height: Style.space(20)

              Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(7)

                // Crisp square LED status pixel
                Rectangle {
                  width: 7; height: 7; radius: 0
                  anchors.verticalCenter: parent.verticalCenter
                  color: isUp ? "#6fd6a7" : (state === "unknown" ? Commons.Color.accent : "#485182")
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: isUp ? "#f4f7ff" : "#dfe6fa"
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              // Status badge ON / OFF
              Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: stLbl.implicitWidth + Style.space(10)
                height: Style.space(18)
                radius: 0
                color: isUp ? "#6fd6a7" : "#060812"
                border.width: 1
                border.color: isUp ? "#6fd6a7" : "#485182"
                Text {
                  id: stLbl
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: isUp ? "ON" : (isDown ? "OFF" : String(root.stateLabel(state)).toUpperCase())
                  color: isUp ? "#060812" : "#6f7ba8"
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }

            // Always reserve constant height so Start/Stop never jumps or resizes the popup.
            Text {
              textFormat: Text.PlainText
              height: Style.space(14)
              verticalAlignment: Text.AlignVCenter
              text: {
                if (state === "unknown") return strings.t("statusUnknownHint")
                if (state === "no-tunnel") return strings.t("statusNoTunnelHint")
                if (isUp) {
                  return hsAge >= 0
                    ? strings.t("handshakeAgo").arg(Commons.I18n.formatNumber(hsAge))
                    : strings.t("handshakeNone")
                }
                return "Idle · ready to connect"
              }
              color: isUp ? "#91a0c9" : "#485182"
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            // V1 + P1/P2 Combo: Pretty Passport Booth + Stamp-Head Squish + Carried Passport!
            Rectangle {
              id: tunnelStrip
              width: parent.width
              height: Style.space(48)
              radius: 0
              color: "#060812"
              border.width: 1
              border.color: isUp ? "#6fd6a7" : "#28305c"
              clip: true

              readonly property bool isTurkey: String(modelData.profile || "").toLowerCase().indexOf("turk") >= 0
              readonly property real midX: Math.max(0, Math.round((tunnelLane.width - 18) / 2))
              readonly property real endX: Math.max(0, tunnelLane.width - 28)

              property int walkTick: 0
              property real catX: isUp ? endX : 0
              property bool facingBack: false
              property bool squished: isUp
              property bool stamped: isUp
              property bool carryingPassport: isUp
              property real stampOffsetY: -24
              property real okOpacity: 0
              property bool sparkVisible: false

              function startPassportRun(fromCurrent) {
                passportSeq.stop()
                returnHomeSeq.stop()
                if (!isUp) {
                  facingBack = true
                  squished = false
                  stamped = false
                  carryingPassport = false
                  sparkVisible = false
                  okOpacity = 0
                  stampOffsetY = -24
                  if (Style.reduceMotion) { catX = 0; facingBack = false }
                  else goOffAnim.restart()
                  return
                }
                if (Style.reduceMotion) {
                  catX = endX
                  facingBack = false
                  squished = true
                  stamped = true
                  carryingPassport = true
                  stampOffsetY = -24
                  okOpacity = 0
                  return
                }
                if (fromCurrent && catX > 10) {
                  returnHomeSeq.restart()
                } else {
                  catX = 0
                  passportSeq.restart()
                }
              }

              NumberAnimation {
                id: goOffAnim
                target: tunnelStrip; property: "catX"; to: 0
                duration: 600; easing.type: Easing.InOutCubic
                onStopped: tunnelStrip.facingBack = false
              }

              // Round-trip when clicking ↻ or Restart: trot back to Iran, unsquish, then get stamped again!
              SequentialAnimation {
                id: returnHomeSeq
                ScriptAction {
                  script: {
                    tunnelStrip.facingBack = true
                    tunnelStrip.squished = false
                    tunnelStrip.stamped = false
                    tunnelStrip.okOpacity = 0
                    tunnelStrip.sparkVisible = false
                    tunnelStrip.stampOffsetY = -18
                  }
                }
                NumberAnimation { target: tunnelStrip; property: "catX"; to: 0; duration: 480; easing.type: Easing.InOutCubic }
                PauseAnimation { duration: 120 }
                ScriptAction { script: passportSeq.restart() }
              }

              // Full comedy sequence: walk to booth -> WHAM stamp onto head -> pancake squish -> waddle to DE/TR!
              SequentialAnimation {
                id: passportSeq
                ScriptAction {
                  script: {
                    tunnelStrip.facingBack = false
                    tunnelStrip.squished = false
                    tunnelStrip.stamped = false
                    tunnelStrip.carryingPassport = true
                    tunnelStrip.sparkVisible = false
                    tunnelStrip.okOpacity = 0
                    tunnelStrip.stampOffsetY = -18
                  }
                }
                // Walk from Iran to booth midpoint
                NumberAnimation {
                  target: tunnelStrip; property: "catX"
                  from: 0; to: tunnelStrip.midX
                  duration: 720; easing.type: Easing.InOutCubic
                }
                PauseAnimation { duration: 110 }
                // WHAM! Rubber stamp slams down onto cat's head
                NumberAnimation {
                  target: tunnelStrip; property: "stampOffsetY"
                  from: -24; to: 14
                  duration: 140; easing.type: Easing.InExpo
                }
                ScriptAction {
                  script: {
                    tunnelStrip.squished = true
                    tunnelStrip.stamped = true
                    tunnelStrip.sparkVisible = true
                    tunnelStrip.okOpacity = 1
                  }
                }
                PauseAnimation { duration: 190 }
                ScriptAction { script: tunnelStrip.sparkVisible = false }
                // Stamp arm lifts back up while cat stays pancake-squished!
                NumberAnimation {
                  target: tunnelStrip; property: "stampOffsetY"
                  from: 14; to: -24
                  duration: 240; easing.type: Easing.OutCubic
                }
                PauseAnimation { duration: 120 }
                // Squished pancake cat proudly waddles to DE / TR carrying stamped passport!
                NumberAnimation {
                  target: tunnelStrip; property: "catX"
                  to: tunnelStrip.endX
                  duration: 880; easing.type: Easing.InOutCubic
                }
                NumberAnimation { target: tunnelStrip; property: "okOpacity"; to: 0; duration: 400 }
              }

              // Track live status transitions cleanly
              property bool lastIsUp: isUp
              onLastIsUpChanged: {
                if (root.popupOpen) startPassportRun(false)
                else {
                  catX = isUp ? endX : 0
                  squished = isUp
                  stamped = isUp
                  carryingPassport = isUp
                  facingBack = false
                  stampOffsetY = -24
                  okOpacity = 0
                }
              }

              Connections {
                target: root
                function onRefreshReplaySeqChanged() {
                  if (isUp) tunnelStrip.startPassportRun(true)
                }
                function onRestartReplaySeqChanged() {
                  if (root.restartReplaySlug === String(modelData.profile || "") && isUp)
                    tunnelStrip.startPassportRun(true)
                }
              }

              Connections {
                target: tunnelLane
                function onWidthChanged() {
                  if (!passportSeq.running && !returnHomeSeq.running && !goOffAnim.running)
                    tunnelStrip.catX = isUp ? tunnelStrip.endX : 0
                }
              }

              Timer {
                interval: 210
                repeat: true
                running: root.popupOpen && !Style.reduceMotion && (isUp || passportSeq.running || returnHomeSeq.running || goOffAnim.running)
                onTriggered: tunnelStrip.walkTick = (tunnelStrip.walkTick + 1) % 2
              }

              // Pretty Pixel Passport Booth (centered behind the lane)
              Item {
                id: booth
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 2
                width: 44
                height: 44
                z: 1

                // Awning striped roof (alternating gold / cyan pixels)
                Rectangle { x: 0;  y: 2; width: 44; height: 2; color: "#0a0c1a" }
                Rectangle { x: 0;  y: 4; width: 7;  height: 5; color: "#f0be67" }
                Rectangle { x: 7;  y: 4; width: 7;  height: 5; color: "#5ce1e6" }
                Rectangle { x: 14; y: 4; width: 8;  height: 5; color: "#f0be67" }
                Rectangle { x: 22; y: 4; width: 8;  height: 5; color: "#5ce1e6" }
                Rectangle { x: 30; y: 4; width: 7;  height: 5; color: "#f0be67" }
                Rectangle { x: 37; y: 4; width: 7;  height: 5; color: "#5ce1e6" }
                Rectangle { x: 0;  y: 9; width: 44; height: 2; color: "#0a0c1a" }

                // Booth walls & dark glass window
                Rectangle { x: 3; y: 11; width: 38; height: 22; color: "#1a2042"; border.width: 1; border.color: "#485182" }
                Rectangle { x: 7; y: 13; width: 30; height: 12; color: "#0a0c1a"; border.width: 1; border.color: "#28305c" }

                // Tiny pixel border officer inside window!
                Item {
                  x: 16; y: 14; width: 12; height: 11
                  // Peaked officer cap
                  Rectangle { x: 1; y: 0; width: 10; height: 3; color: "#28305c" }
                  Rectangle { x: 5; y: 1; width: 2;  height: 1; color: "#f0be67" }
                  Rectangle { x: 0; y: 3; width: 12; height: 1; color: "#060812" }
                  // Face + eyes
                  Rectangle { x: 2; y: 4; width: 8; height: 5; color: "#ffd9b3" }
                  Rectangle { x: 3; y: 6; width: 2; height: 1; color: "#060812" }
                  Rectangle { x: 7; y: 6; width: 2; height: 1; color: "#060812" }
                  // Uniform shoulders
                  Rectangle { x: 1; y: 9; width: 10; height: 2; color: "#2e4075" }
                }

                // Wooden desk counter + glowing status LED
                Rectangle { x: 2;  y: 25; width: 40; height: 3; color: "#b87f47" }
                Rectangle { x: 2;  y: 28; width: 40; height: 1; color: "#f0be67"; opacity: 0.4 }
                Rectangle {
                  x: 35; y: 14; width: 4; height: 4; radius: 0
                  color: tunnelStrip.stamped ? "#6fd6a7" : (passportSeq.running ? "#f0be67" : "#e06c75")
                }

                // Tiny sign badge above awning
                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: -1
                  textFormat: Text.PlainText
                  text: "P"
                  color: "#060812"
                  font.family: Style.font.family
                  font.pixelSize: 8
                  font.bold: true
                  visible: false
                }
              }

              // Floating mint OK stamp badge after squish
              Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 1
                z: 8
                width: okTxt.implicitWidth + 8
                height: 12
                radius: 0
                color: "#060812"
                border.width: 1
                border.color: "#6fd6a7"
                opacity: tunnelStrip.okOpacity
                Text {
                  id: okTxt
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "✓ OK"
                  color: "#6fd6a7"
                  font.family: Style.font.family
                  font.pixelSize: 8
                  font.bold: true
                }
              }

              // Rubber stamp press arm dropping straight onto cat's head!
              Item {
                id: stampArm
                visible: tunnelStrip.stampOffsetY > -23
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.round(tunnelStrip.stampOffsetY)
                width: 20
                height: 22
                z: 6

                // Piston shaft
                Rectangle { x: 8; y: 0;  width: 4; height: 12; color: "#91a0c9" }
                // Handle collar
                Rectangle { x: 5; y: 11; width: 10; height: 4; color: "#f0be67" }
                // Heavy rubber stamp block
                Rectangle { x: 2; y: 15; width: 16; height: 5; color: "#e06c75"; border.width: 1; border.color: "#060812" }
                Rectangle { x: 4; y: 20; width: 12; height: 2; color: "#f4f7ff" }
              }

              // Left: Pixel Iran flag (21x15)
              Item {
                id: irFlag
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(7)
                width: 21
                height: 15
                z: 3
                Rectangle { anchors.fill: parent; anchors.margins: -1; color: "#28305c" }
                Rectangle { x: 0; y: 0;  width: 21; height: 5; color: "#239f40" }
                Rectangle { x: 0; y: 5;  width: 21; height: 5; color: "#f4f7ff" }
                Rectangle { x: 9; y: 6;  width: 3;  height: 3; color: "#da0000" }
                Rectangle { x: 0; y: 10; width: 21; height: 5; color: "#da0000" }
              }

              // Right: Pixel Germany or Turkey flag (21x15)
              Item {
                id: dstFlag
                anchors.right: parent.right
                anchors.rightMargin: Style.space(8)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(7)
                width: 21
                height: 15
                z: 3
                Rectangle { anchors.fill: parent; anchors.margins: -1; color: isUp ? "#6fd6a7" : "#28305c" }

                Item {
                  visible: !tunnelStrip.isTurkey
                  anchors.fill: parent
                  Rectangle { x: 0; y: 0;  width: 21; height: 5; color: "#18181f" }
                  Rectangle { x: 0; y: 5;  width: 21; height: 5; color: "#dd2222" }
                  Rectangle { x: 0; y: 10; width: 21; height: 5; color: "#ffce00" }
                }

                Item {
                  visible: tunnelStrip.isTurkey
                  anchors.fill: parent
                  Rectangle { anchors.fill: parent; color: "#e30a17" }
                  Rectangle { x: 5; y: 3; width: 6; height: 9; color: "#f4f7ff" }
                  Rectangle { x: 7; y: 4; width: 6; height: 7; color: "#e30a17" }
                  Rectangle { x: 13; y: 6; width: 3; height: 3; color: "#f4f7ff" }
                }
              }

              // Dotted tunnel lane + walking/squished Space Cat with passport
              Item {
                id: tunnelLane
                anchors.left: irFlag.right
                anchors.right: dstFlag.left
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(4)
                height: 24
                z: 4

                // Ground road dashes
                Row {
                  anchors.bottom: parent.bottom
                  anchors.bottomMargin: 3
                  anchors.horizontalCenter: parent.horizontalCenter
                  spacing: 6
                  Repeater {
                    model: Math.max(4, Math.floor(tunnelLane.width / 12))
                    Rectangle { width: 6; height: 2; color: isUp ? "#2c5d4c" : "#28305c" }
                  }
                }

                // Glowing trail behind the cat when connected
                Rectangle {
                  visible: isUp || passportSeq.running
                  x: 0
                  y: 19
                  height: 2
                  width: Math.max(0, tunnelStrip.catX + 4)
                  color: "#5ce1e6"
                  opacity: 0.45
                }

                // Impact spark pixels on WHAM squish
                Item {
                  visible: tunnelStrip.sparkVisible
                  x: Math.round(tunnelStrip.midX) - 4
                  y: 8
                  width: 26; height: 12
                  Rectangle { x: 0;  y: 2; width: 4; height: 4; color: "#f0be67" }
                  Rectangle { x: 22; y: 2; width: 4; height: 4; color: "#5ce1e6" }
                  Rectangle { x: 4;  y: 0; width: 3; height: 3; color: "#e06c75" }
                  Rectangle { x: 19; y: 0; width: 3; height: 3; color: "#f0be67" }
                }

                // Golden pixel Space Cat (18x15) carrying pixel passport & getting SQUISHED!
                Item {
                  id: tunnelCat
                  width: 18
                  height: 15
                  x: Math.round(tunnelStrip.catX)
                  y: 7 - ((passportSeq.running || returnHomeSeq.running) && !tunnelStrip.squished && tunnelStrip.walkTick === 1 ? 2 : 0)
                    + (tunnelStrip.squished && (passportSeq.running || returnHomeSeq.running) && tunnelStrip.walkTick === 1 ? 1 : 0)

                  transform: Scale {
                    origin.x: 9
                    origin.y: 15
                    xScale: tunnelStrip.squished ? 1.26 : 1.0
                    yScale: tunnelStrip.squished ? 0.56 : 1.0
                    Behavior on xScale { NumberAnimation { duration: 90; easing.type: Easing.OutBack } }
                    Behavior on yScale { NumberAnimation { duration: 90; easing.type: Easing.OutBack } }
                  }

                  // Ears
                  Rectangle { x: 2;  y: 0; width: 3; height: 3; color: Commons.Color.accent }
                  Rectangle { x: 13; y: 0; width: 3; height: 3; color: Commons.Color.accent }
                  // Tail flips cleanly when returning home to Iran
                  Rectangle { x: tunnelStrip.facingBack ? 17 : -3; y: 7; width: 4; height: 2; color: Commons.Color.accent }
                  // Body + dark visor
                  Rectangle { x: 1;  y: 3; width: 16; height: 9; color: Commons.Color.accent }
                  Rectangle { x: 4;  y: 5; width: 10; height: 4; color: "#060812" }
                  // Cute eyes (cyan -> wide mint when stamped!)
                  Rectangle { x: 5;  y: 6; width: 2; height: 2; color: tunnelStrip.stamped ? "#6fd6a7" : "#5ce1e6" }
                  Rectangle { x: 11; y: 6; width: 2; height: 2; color: tunnelStrip.stamped ? "#6fd6a7" : "#5ce1e6" }
                  // Red stamp mark left right on top of the cat's squished forehead!
                  Rectangle { visible: tunnelStrip.stamped; x: 6; y: 2; width: 6; height: 2; color: "#e06c75" }
                  Rectangle { visible: tunnelStrip.stamped; x: 8; y: 1; width: 2; height: 4; color: "#e06c75" }
                  // Animated stepping rust-orange feet
                  Rectangle { x: tunnelStrip.walkTick === 0 ? 4 : 3; y: 12; width: 3; height: 3; color: "#e08456" }
                  Rectangle { x: tunnelStrip.walkTick === 0 ? 11 : 12; y: 12; width: 3; height: 3; color: "#e08456" }

                  // Tiny blue/gold pixel passport carried in front (with mint stamp dot after check!)
                  Item {
                    visible: tunnelStrip.carryingPassport
                    x: tunnelStrip.facingBack ? -7 : 18
                    y: 4
                    width: 6
                    height: 8
                    Rectangle { anchors.fill: parent; color: "#060812" }
                    Rectangle { x: 1; y: 1; width: 4; height: 6; color: "#2962ff" }
                    Rectangle { x: 2; y: 2; width: 2; height: 2; color: "#f0be67" }
                    Rectangle { visible: tunnelStrip.stamped; x: 3; y: 5; width: 2; height: 2; color: "#6fd6a7" }
                  }
                }
              }
            }

            Row {
              spacing: Style.space(6)

              Rectangle {
                visible: isDown
                width: upBtnTxt.implicitWidth + Style.space(14)
                height: Style.space(22)
                radius: 0
                color: upMA.containsMouse ? "#6fd6a7" : "#060812"
                border.width: 1
                border.color: "#6fd6a7"
                Text { id: upBtnTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("actionUp"); color: upMA.containsMouse ? "#060812" : "#6fd6a7"; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                MouseArea { id: upMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runAction("up", modelData.profile) }
              }

              Rectangle {
                visible: isNsPresent
                width: rstTxt.implicitWidth + Style.space(12)
                height: Style.space(22)
                radius: 0
                color: rstMA.containsMouse ? Commons.Color.accent : "#060812"
                border.width: 1
                border.color: rstMA.containsMouse ? Commons.Color.accent : "#485182"
                Text { id: rstTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("actionRestart"); color: rstMA.containsMouse ? "#060812" : "#dfe6fa"; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                MouseArea { id: rstMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runAction("restart", modelData.profile) }
              }

              Rectangle {
                visible: isNsPresent
                width: dnTxt.implicitWidth + Style.space(12)
                height: Style.space(22)
                radius: 0
                color: dnMA.containsMouse ? "#e06c75" : "#060812"
                border.width: 1
                border.color: "#e06c75"
                Text { id: dnTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("actionDown"); color: dnMA.containsMouse ? "#060812" : "#e06c75"; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                MouseArea { id: dnMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runAction("down", modelData.profile) }
              }

              Rectangle {
                visible: isUp
                width: ipTxt.implicitWidth + Style.space(12)
                height: Style.space(22)
                radius: 0
                color: ipMA.containsMouse ? "#5ce1e6" : "#060812"
                border.width: 1
                border.color: "#5ce1e6"
                Text { id: ipTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("actionIpInfo"); color: ipMA.containsMouse ? "#060812" : "#5ce1e6"; font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: true }
                MouseArea { id: ipMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runAction("ipinfo", modelData.profile) }
              }
            }
          }
        }
      }
    }
  }
}

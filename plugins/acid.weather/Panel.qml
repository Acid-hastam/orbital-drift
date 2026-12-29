import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "omarchy.weather"
  ipcTarget: "omarchy.weather"
  manageIpc: false

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  readonly property string barFontFamily: (root.bar && root.bar.fontFamily) ? root.bar.fontFamily : Style.font.family
  readonly property color barForeground: (root.bar && root.bar.foreground) ? root.bar.foreground : Commons.Color.foreground
  readonly property string cachePath: Quickshell.env("HOME") + "/.local/state/omarchy/acid-weather-cache.json"
  property bool locationLoaded: false

  // Open-Meteo's API answers curl's default User-Agent with 403 Forbidden,
  // which leaves the forecast fetch failing and the bar widget hidden.
  // Identify the caller the way the API asks and the same query answers 200.
  readonly property string openMeteoUserAgent: "omarchy-shell (+https://github.com/omacom/omarchy)"

  function open() {
    openedFromHotkey = false
    root.controller.show()
    locationFile.reload()
    root.refresh()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    locationFile.reload()
    root.refresh()
  }

  function close() {
    if (root.editingLocation) root.cancelEditingLocation()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // Parsed wttr.in j1 response. Kept on failure so stale data stays visible.
  property var report: null
  property string reportQuery: ""
  property string forecastRequestQuery: ""
  property var dailyForecastReport: null

  // Configured location, read from the weather.json state file (owned by
  // omarchy-weather-location). The watch makes hand edits take effect live.
  property var configuredLocationState: ({ name: "", latitude: null, longitude: null, country: "" })
  readonly property string configuredLocation: configuredLocationState.name

  // With nothing configured, where geo.omarchy.org places this network, in the
  // same shape. Kept when a later lookup fails.
  property var detectedLocationState: ({ name: "", latitude: null, longitude: null, country: "" })
  property bool detectingLocation: false
  readonly property bool autoLocation: Model.isAutoLocation(configuredLocationState)
  onAutoLocationChanged: if (autoLocation) detectLocation()

  // The query is the wttr.in path segment (coordinates when known, else the
  // encoded name); empty means wttr.in's own IP auto-detect, used only when
  // geo.omarchy.org could not answer.
  readonly property var locationState: Model.effectiveLocation(configuredLocationState, detectedLocationState)
  readonly property string locationQuery: Model.wttrLocationQuery(locationState.name, locationState.latitude, locationState.longitude)

  // Keep the previous report visible while the new location loads. The
  // editor remains open with a spinner, so stale data is never presented
  // under the newly configured location label.
  onLocationQueryChanged: {
    if (savingLocation) savingLocationQueryStarted = true
    forecastRetries = 0
    dailyForecastRetries = 0
    forecastProc.running = false
    dailyForecastProc.running = false
    Qt.callLater(refresh)
  }

  property FileView locationFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json"
    preload: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var prevQuery = root.locationQuery
      root.configuredLocationState = Model.parseLocationFile(text())
      var firstLoad = !root.locationLoaded
      root.locationLoaded = true
      if (firstLoad) {
        if (root.autoLocation) root.detectLocation()
        else if (root.locationQuery === prevQuery) Qt.callLater(root.refresh)
      }
    }
    onLoadFailed: {
      root.configuredLocationState = Model.parseLocationFile("")
      var firstLoad = !root.locationLoaded
      root.locationLoaded = true
      if (firstLoad) {
        root.detectLocation()
        Qt.callLater(root.refresh)
      }
    }
  }

  function loadCache(raw) {
    try {
      var c = JSON.parse(String(raw || ""))
      if (!c || typeof c !== "object") return
      // Avoid flashing a different city's weather after switching locations.
      var cq = String(c.locationQuery || "")
      if (root.locationQuery && cq && cq !== root.locationQuery) return
      if (c.dailyForecastReport && !root.dailyForecastReport)
        root.dailyForecastReport = c.dailyForecastReport
      if (c.report && !root.report) {
        root.report = c.report
        root.reportQuery = String(c.reportQuery || cq)
      }
      if (c.label && root.label === "")
        root.label = String(c.label)
    } catch (e) {}
  }

  function saveCache() {
    if (!root.label && !root.dailyForecastReport && !root.report) return
    var payload = JSON.stringify({
      locationQuery: root.locationQuery,
      reportQuery: root.reportQuery,
      label: root.label,
      dailyForecastReport: root.dailyForecastReport,
      report: root.report,
      savedAt: Date.now()
    })
    Util.execArgv(["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf "%s" "$2" > "$1"', "sh", root.cachePath, payload])
  }

  FileView {
    id: weatherCacheFile
    path: root.cachePath
    preload: true
    printErrors: false
    onLoaded: root.loadCache(text())
  }

  // The first read can race shell startup (observed sporadically), leaving a
  // stored location unhonored until the next file write. One delayed reload
  // self-corrects; if the first read was fine it's a no-op, since identical
  // state doesn't change locationQuery and so triggers no refetch.
  Timer {
    interval: 1500
    running: true
    onTriggered: locationFile.reload()
  }

  property int forecastRetries: 0
  property int dailyForecastRetries: 0

  // Click-to-edit state for the location label.
  property bool editingLocation: false
  property bool savingLocation: false
  property bool savingLocationQueryStarted: false
  property var locationSuggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  // Shared hero/bar icon state, updated with each successful weather response.
  property string label: ""

  // wttr's current conditions when available; open-meteo's (bundled with the
  // much faster daily forecast fetch) fill the hero while wttr is in flight.
  readonly property bool hasConfiguredCoordinates: !isNaN(parseFloat(String(configuredLocationState.latitude))) && !isNaN(parseFloat(String(configuredLocationState.longitude)))
  readonly property bool hasCoordinates: !isNaN(parseFloat(String(locationState.latitude))) && !isNaN(parseFloat(String(locationState.longitude)))
  readonly property var openMeteoCurrent: Model.openMeteoCurrentCondition(dailyForecastReport)
  readonly property var current: (hasCoordinates && openMeteoCurrent) ? openMeteoCurrent : ((report && report.current_condition && report.current_condition[0]) ? report.current_condition[0] : openMeteoCurrent)
  readonly property var areaInfo: (report && reportQuery === locationQuery && report.nearest_area && report.nearest_area[0]) ? report.nearest_area[0] : null
  readonly property var forecastDays: buildForecastDays()
  readonly property string reportCountry: areaInfo && areaInfo.country && areaInfo.country[0] ? areaInfo.country[0].value : ""

  // The country the units follow: the pinned place's own, which weather.json
  // and geo.omarchy.org both carry, so a wttr.in failure cannot flip a foreign
  // location to US units. wttr.in's report answers next, then the locale.
  readonly property string unitCountry: String(locationState.country || "") || reportCountry
  readonly property string unitLocale: Model.measurementLocale(Quickshell.env("LC_ALL"), Quickshell.env("LC_MEASUREMENT"), Quickshell.env("LANG") || Qt.locale().name)

  readonly property bool useImperial: Model.shouldUseImperial(setting("unit", ""), unitLocale, unitCountry)

  // Auto-refresh interval in minutes; clamped to a sane minimum.
  readonly property int refreshMinutes: Math.max(1, parseInt(setting("refreshMinutes", 15), 10) || 15)

  readonly property string reportLocation:  configuredLocation || (autoLocation ? detectedLocationState.name : "") || (areaInfo && areaInfo.areaName && areaInfo.areaName[0] ? areaInfo.areaName[0].value : "")
  readonly property string reportTempNum:   current ? displayNumber(useImperial ? current.temp_F : current.temp_C) : ""
  readonly property string tempUnit:        "°" + (useImperial ? "F" : "C")
  readonly property string reportFeels:     current ? formatTemp(useImperial ? current.FeelsLikeF : current.FeelsLikeC) : ""
  readonly property string reportWind:      current ? (useImperial ? (displayNumber(current.windspeedMiles) + " mph") : (displayNumber(current.windspeedKmph) + " km/h")) : ""
  readonly property string reportHumidity:  current ? (displayNumber(current.humidity) + "%") : ""

  // The report's numbers arrive as strings ("13"), and blank when missing.
  function displayNumber(value) {
    if (value === undefined || value === null || value === "") return ""
    return Commons.I18n.formatNumber(value)
  }

  function refresh() {
    // Each full refresh cycle gets a fresh retry budget, so an earlier
    // exhausted round (e.g. waking with the network still down) doesn't
    // starve retries for the rest of the session.
    forecastRetries = 0
    dailyForecastRetries = 0
    // Until geo.omarchy.org answers there is nothing to ask for: wait for it
    // rather than have wttr.in look this machine up. Its answer, or its
    // failure, refreshes again.
    if (detectingLocation && locationQuery === "") return
    startForecast()
    // With coordinates this fetches open-meteo right away — no need to wait
    // for the slow wttr response. Without them it's a no-op until wttr
    // reports the area.
    refreshDailyForecast(null)
  }

  function detectLocation() {
    if (locationProc.running) return
    detectingLocation = true
    locationProc.running = true
  }

  function refreshDailyForecast(sourceReport) {
    if (dailyForecastProc.running) return

    var lat = parseFloat(String(root.locationState.latitude))
    var lon = parseFloat(String(root.locationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = sourceReport && sourceReport.nearest_area && sourceReport.nearest_area[0] ? sourceReport.nearest_area[0] : root.areaInfo
      if (!area) return
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return

    var url = "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat))
      + "&longitude=" + encodeURIComponent(String(lon))
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min"
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
      + "&forecast_days=4"
      + "&timezone=auto"
    dailyForecastProc.command = ["curl", "-fsS", "--max-time", "5", "-A", root.openMeteoUserAgent, url]
    dailyForecastProc.running = true
  }

  // ---- Location editing. Clicking the location label swaps it for a search
  //      field; picking a geocoded suggestion persists name + coordinates to
  //      the module's shell.json entry. An empty commit returns to auto.
  // The search field lives in the panel's lazily built content.
  function locationInput() {
    return panel.loadedContent ? panel.loadedContent.locationField : null
  }

  function startEditingLocation() {
    editingLocation = true
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    suggestionIndex = 0
    Qt.callLater(function() {
      var locationField = root.locationInput()
      if (!locationField) return
      locationField.text = root.configuredLocation
      locationField.selectAll()
      locationField.forceActiveFocus()
    })
  }

  function cancelEditingLocation() {
    editingLocation = false
    savingLocation = false
    savingLocationQueryStarted = false
    locationSuggestions = []
    geocodeDebounce.stop()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  function commitLocation() {
    var locationField = root.locationInput()
    if (!locationField) return
    var location = Model.locationCommit(locationField.text, locationSuggestions, suggestionIndex)
    if (location.name === "") {
      clearLocation()
      return
    }
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: location.name,
      latitude: location.latitude,
      longitude: location.longitude,
      country: location.country || ""
    }
    persistLocation(location.name, location.latitude, location.longitude, location.country)
  }

  function clearLocation() {
    persistLocation("", null, null)
    cancelEditingLocation()
  }

  function pickSuggestion(suggestion) {
    if (!suggestion) return
    savingLocation = true
    savingLocationQueryStarted = false
    configuredLocationState = {
      name: suggestion.name,
      latitude: suggestion.latitude,
      longitude: suggestion.longitude,
      country: suggestion.country || ""
    }
    persistLocation(suggestion.name, suggestion.latitude, suggestion.longitude, suggestion.country)
  }

  function finishSavingLocation() {
    if (savingLocation && savingLocationQueryStarted) cancelEditingLocation()
  }

  // The country rides along so the panel can pick units from the place itself
  // rather than whichever provider happens to answer first.
  function persistLocation(name, latitude, longitude, country) {
    var args = ["omarchy-weather-location"]
    if (name && latitude !== null && longitude !== null)
      args = args.concat(["--set", name, latitude + "," + longitude])
    else if (name)
      args = args.concat(["--set", name])
    else
      args.push("--clear")
    if (name && country) args = args.concat(["--country", country])

    locationSaveProc.command = args
    locationSaveProc.running = true
  }

  // Debounced geocoding. Only one curl runs at a time; if the query moved on
  // while a fetch was in flight, the latest query is fetched right after.
  function requestGeocode() {
    var locationField = root.locationInput()
    var query = locationField ? locationField.text.trim() : ""
    if (query.length < 2) {
      locationSuggestions = []
      return
    }
    geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    geocodeActiveQuery = geocodePendingQuery
    geocodeProc.command = ["curl", "-fsS", "--max-time", "5", "-A", root.openMeteoUserAgent,
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(geocodeActiveQuery) + "&count=5&language=en&format=json"]
    geocodeProc.running = true
  }

  function buildForecastDays() {
    return Model.buildForecastDays(report, dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function openMeteoForecastDays() {
    return Model.openMeteoForecastDays(dailyForecastReport, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function wttrNextForecastDays() {
    return Model.wttrNextForecastDays(report, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function isFutureForecastDate(dateString) {
    return Model.isFutureForecastDate(dateString, Qt.formatDate(new Date(), "yyyy-MM-dd"))
  }

  function roundedTemp(value) {
    return Model.roundedTemp(value)
  }

  function celsiusToFahrenheit(value) {
    return Model.celsiusToFahrenheit(value)
  }

  function formatTemp(value) {
    return Model.formatTemp(value, useImperial, Commons.I18n.formatNumber)
  }

  function dayName(dateString) {
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return Model.dayName(dateString, function(date) { return locale.standaloneDayName(date.getDay(), Locale.LongFormat) })
  }

  // Bare degree value (no unit letter), used in the forecast row.
  function bareTempForDay(day, kind) {
    return Model.bareTempForDay(day, kind, useImperial, Commons.I18n.formatNumber)
  }

  // Representative icon for a forecast day: the hourly entry nearest noon.
  function dayIcon(day) {
    return Model.dayIcon(day)
  }

  function iconForOpenMeteoCode(code) {
    return Model.iconForOpenMeteoCode(code)
  }

  // Mirrors omarchy-weather-icon's wttr.in code → nerd-font glyph mapping.
  function iconForCode(code, night) {
    return Model.iconForCode(code, night)
  }

  function startForecast() {
    if (forecastProc.running) return
    forecastRequestQuery = locationQuery
    forecastProc.running = true
  }

  Process {
    id: forecastProc
    command: ["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.forecastRequestQuery + "?format=j1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.forecastRequestQuery !== root.locationQuery) {
          Qt.callLater(root.startForecast)
          return
        }
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          root.report = parsed
          root.reportQuery = root.forecastRequestQuery
          if (!root.hasConfiguredCoordinates)
            root.label = Model.provisionalCurrentIcon(parsed.current_condition && parsed.current_condition[0], root.label)
          root.forecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "wttr"))
            root.finishSavingLocation()
          // Known coordinates already drove the fast open-meteo fetch from
          // refresh(); only a name, or wttr's own IP lookup, needs the area
          // wttr reported.
          if (!root.hasCoordinates)
            root.refreshDailyForecast(parsed)
          root.saveCache()
        } catch (e) {
          // Keep last-good report visible, but try again shortly.
          root.scheduleForecastRetry()
        }
      }
    }
  }

  // wttr.in can be slow or flaky, especially for a location it hasn't
  // cached yet. Retry a few times before leaving it to the refresh timer.
  function scheduleForecastRetry() {
    if (forecastRetries >= 3) return
    forecastRetries++
    forecastRetryTimer.restart()
  }

  Timer {
    id: forecastRetryTimer
    interval: 2500
    onTriggered: root.startForecast()
  }

  // With configured coordinates this fetch is the only thing that updates the
  // bar icon, so a dropped response (e.g. waking before the network is back)
  // must retry rather than wait out the refresh timer with a stale icon.
  function scheduleDailyForecastRetry() {
    if (dailyForecastRetries >= 3) return
    dailyForecastRetries++
    dailyForecastRetryTimer.restart()
  }

  Timer {
    id: dailyForecastRetryTimer
    interval: 2500
    onTriggered: root.refreshDailyForecast(null)
  }

  Process {
    id: dailyForecastProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (!raw) {
          root.scheduleDailyForecastRetry()
          return
        }
        try {
          var parsed = JSON.parse(raw)
          var parsedCurrent = Model.openMeteoCurrentCondition(parsed)
          root.dailyForecastReport = parsed
          root.label = Model.currentIcon(parsedCurrent, root.label)
          root.dailyForecastRetries = 0
          if (Model.weatherResponseCompletesSave(root.hasConfiguredCoordinates, "open-meteo"))
            root.finishSavingLocation()
          root.saveCache()
        } catch (e) {
          // Keep last-good daily forecast visible, but try again shortly.
          root.scheduleDailyForecastRetry()
        }
      }
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.locationSuggestions = root.editingLocation ? Model.parseGeocodingResults(text) : []
        root.suggestionIndex = 0
        if (root.geocodePendingQuery !== root.geocodeActiveQuery) Qt.callLater(root.startGeocode)
      }
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 300
    onTriggered: root.requestGeocode()
  }

  Process {
    id: locationSaveProc
    onExited: function(exitCode) {
      if (exitCode !== 0 || !root.savingLocation) return

      // FileView handles changed locations. Explicitly refresh here too so
      // saving the already-active location cannot strand the spinner.
      locationFile.reload()
      if (!root.savingLocationQueryStarted) {
        root.savingLocationQueryStarted = true
        root.forecastRetries = 0
        root.dailyForecastRetries = 0
        forecastProc.running = false
        dailyForecastProc.running = false
        Qt.callLater(root.refresh)
      }
    }
  }

  // Omarchy's own lookup: city and coordinates from Cloudflare's view of
  // this network, in weather.json's shape.
  Process {
    id: locationProc
    command: ["curl", "-fsS", "--max-time", "4", "https://geo.omarchy.org/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.detectingLocation = false
        var detected = Model.parseLocationFile(text)
        var query = Model.wttrLocationQuery(detected.name, detected.latitude, detected.longitude)
        // A new place changes locationQuery, which refreshes. An unchanged
        // one was already fetched; a failure keeps the last place, or with
        // none falls back to wttr.in's own lookup.
        if (query !== "" && query !== root.locationQuery)
          root.detectedLocationState = detected
        else if (root.locationQuery === "")
          root.refresh()
      }
    }
  }

  // Refetch the moment NetworkManager reports full internet connectivity, so a
  // slow Wi-Fi join at boot or wake doesn't leave the bar empty until the next
  // scheduled refresh. Restarting the timer fetches at once (triggeredOnStart)
  // and counts the next scheduled refresh from there.
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online && root.locationLoaded) {
    if (root.autoLocation) root.detectLocation()
    root.refresh()
    refreshTimer.restart()
  }

  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: false
    onTriggered: {
      if (!root.locationLoaded) { locationFile.reload(); return }
      if (root.autoLocation) root.detectLocation()
      root.refresh()
    }
  }

  ShellIpc {
    target: root.ipcTarget

    function open(): void { root.openFromHotkey() }
    function close(): void { root.close() }
    function show(): void { root.openFromHotkey() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function edit(): void { root.openFromHotkey(); root.startEditingLocation() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    // Anchor under the widget rather than the middle of the bar, so the
    // popup follows wherever the widget is placed.
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(396))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias locationField: locationField
      implicitHeight: weatherColumn.implicitHeight
      anchors.fill: parent
      blocked: root.editingLocation
      onReturnRequested: root.startEditingLocation()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: weatherScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: weatherColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: weatherColumn
          width: weatherScroll.width
          spacing: Style.space(12)

          // ---- Pixel Sky Forecast header strip.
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
                text: "◈ FORECAST"
                color: Commons.Color.accent
                font.family: root.barFontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                font.letterSpacing: 1
              }

              Rectangle {
                visible: root.reportLocation !== ""
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: locBadgeText.implicitWidth + Style.space(12)
                height: Style.space(20)
                radius: 0
                color: "#060812"
                border.width: 1
                border.color: locBadgeMouse.containsMouse ? Commons.Color.accent : "#5ce1e6"

                Text {
                  id: locBadgeText
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: (root.reportLocation || "").toUpperCase()
                  color: locBadgeMouse.containsMouse ? Commons.Color.accent : "#5ce1e6"
                  font.family: root.barFontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                MouseArea {
                  id: locBadgeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.startEditingLocation()
                }
              }
            }

            Rectangle {
              width: parent.width
              height: 2
              color: Commons.Color.accent
            }
          }

      // ---- Hybrid: A (Floating Sky Island animation) + D (compact 2-column layout).
      Row {
        id: hybridWeatherRow
        width: parent.width
        spacing: Style.space(8)

        // Left: animated Floating Sky Island diorama + temp + compact stat strip.
        Column {
          width: Style.space(226)
          spacing: Style.space(6)

          Rectangle {
            id: skyDiorama
            width: parent.width
            height: Style.space(98)
            radius: 0
            border.width: 1
            border.color: "#28305c"
            clip: true
            gradient: Gradient {
              GradientStop { position: 0.0; color: "#060812" }
              GradientStop { position: 1.0; color: "#1c2148" }
            }

            readonly property bool isRainyNow: {
              var cond = root.current && root.current.weatherDesc ? String(root.current.weatherDesc[0] && root.current.weatherDesc[0].value || "").toLowerCase() : ""
              var hasForecastRain = false
              if (root.forecastDays && root.forecastDays.length > 0) {
                var ic = String(root.dayIcon(root.forecastDays[0]) || "")
                if (ic === "\uf0595" || ic === "\ue318" || cond.indexOf("rain") >= 0 || cond.indexOf("drizzle") >= 0 || cond.indexOf("shower") >= 0)
                  hasForecastRain = true
              }
              return cond.indexOf("rain") >= 0 || cond.indexOf("drizzle") >= 0 || cond.indexOf("shower") >= 0 || hasForecastRain
            }

            // Twinkling stars.
            Rectangle {
              x: 16; y: 12; width: 3; height: 3; color: "#dfe6fa"
              SequentialAnimation on opacity {
                running: root.opened && !Style.reduceMotion
                loops: Animation.Infinite
                NumberAnimation { from: 0.2; to: 1; duration: 1100 }
                NumberAnimation { from: 1; to: 0.2; duration: 1100 }
              }
            }
            Rectangle {
              x: 84; y: 18; width: 2; height: 2; color: "#5ce1e6"
              SequentialAnimation on opacity {
                running: root.opened && !Style.reduceMotion
                loops: Animation.Infinite
                NumberAnimation { from: 0.9; to: 0.2; duration: 1500 }
                NumberAnimation { from: 0.2; to: 0.9; duration: 1500 }
              }
            }
            Rectangle {
              x: 132; y: 10; width: 2; height: 2; color: "#f0be67"
              SequentialAnimation on opacity {
                running: root.opened && !Style.reduceMotion
                loops: Animation.Infinite
                NumberAnimation { from: 0.25; to: 1; duration: 1300 }
                NumberAnimation { from: 1; to: 0.25; duration: 1300 }
              }
            }

            // Occasional shooting pixel meteor.
            Rectangle {
              id: wxMeteor
              width: 18; height: 2; rotation: -18
              color: "#5ce1e6"
              opacity: 0
              x: 180; y: 14
              ParallelAnimation {
                running: root.opened && !Style.reduceMotion
                loops: Animation.Infinite
                SequentialAnimation {
                  PauseAnimation { duration: 1800 }
                  NumberAnimation { target: wxMeteor; property: "opacity"; from: 0; to: 0.9; duration: 180 }
                  NumberAnimation { target: wxMeteor; property: "opacity"; from: 0.9; to: 0; duration: 520 }
                  PauseAnimation { duration: 2400 }
                }
                SequentialAnimation {
                  PauseAnimation { duration: 1800 }
                  NumberAnimation { target: wxMeteor; property: "x"; from: 190; to: 110; duration: 700 }
                  PauseAnimation { duration: 2400 }
                }
                SequentialAnimation {
                  PauseAnimation { duration: 1800 }
                  NumberAnimation { target: wxMeteor; property: "y"; from: 10; to: 36; duration: 700 }
                  PauseAnimation { duration: 2400 }
                }
              }
            }

            // Gentle falling cyan pixel rain drops when rainy.
            Repeater {
              model: 4
              Rectangle {
                required property int index
                visible: skyDiorama.isRainyNow
                x: 18 + index * 24
                width: 2; height: 7; radius: 0
                color: index % 2 === 0 ? "#5ce1e6" : "#6cb4f5"
                opacity: 0.7
                NumberAnimation on y {
                  running: root.opened && skyDiorama.isRainyNow && !Style.reduceMotion
                  loops: Animation.Infinite
                  from: -8; to: skyDiorama.height + 8
                  duration: 850 + index * 190
                }
              }
            }

            // Floating Pixel Sky Island + moon/sun glyph.
            Item {
              id: islandPod
              x: 16
              y: 34
              width: 68
              height: 54

              SequentialAnimation on y {
                running: root.opened && !Style.reduceMotion
                loops: Animation.Infinite
                NumberAnimation { from: 36; to: 28; duration: 1600; easing.type: Easing.InOutSine }
                NumberAnimation { from: 28; to: 36; duration: 1600; easing.type: Easing.InOutSine }
              }

              // Floating moon / sun condition glyph above the island.
              Text {
                id: heroIcon
                textFormat: Text.PlainText
                anchors.horizontalCenter: parent.horizontalCenter
                y: -20
                text: root.label || "—"
                color: Commons.Color.accent
                font.family: root.barFontFamily
                font.pixelSize: 28
              }

              // Pixel island grass & floating cosmic rock.
              Rectangle { x: 8; y: 20; width: 52; height: 8; color: "#6fd6a7" }
              Rectangle { x: 14; y: 28; width: 40; height: 8; color: "#8a5a3c" }
              Rectangle { x: 22; y: 36; width: 24; height: 6; color: "#485182" }
              Rectangle { x: 30; y: 42; width: 8; height: 5; color: "#28305c" }
              // Tiny gold crystal shrub on island.
              Rectangle { x: 14; y: 12; width: 6; height: 8; color: "#5ce1e6" }
              Rectangle { x: 46; y: 14; width: 6; height: 6; color: "#f0be67" }
            }

            // Hero temp & city label tucked on right side of diorama.
            Column {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: 2

              Row {
                anchors.right: parent.right
                spacing: 2
                LayoutMirroring.enabled: false

                Text {
                  id: tempBig
                  textFormat: Text.PlainText
                  text: root.reportTempNum || "—"
                  color: "#f4f7ff"
                  font.family: root.barFontFamily
                  font.pixelSize: 42
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: root.current ? root.tempUnit : ""
                  color: Commons.Color.accent
                  font.family: root.barFontFamily
                  font.pixelSize: Style.font.heading
                  font.bold: true
                  anchors.top: tempBig.top
                  anchors.topMargin: Style.space(5)
                }
              }

              Row {
                anchors.right: parent.right
                visible: !root.editingLocation && root.reportLocation !== ""
                spacing: 4
                TapHandler { onTapped: root.startEditingLocation() }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                Text { text: ""; color: "#5ce1e6"; font.family: root.barFontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                Text { textFormat: Text.PlainText; text: (root.reportLocation || "").toUpperCase(); color: "#91a0c9"; font.family: root.barFontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
              }
            }
          }

          // Compact inline location editor when clicking location badge.
          TextField {
            id: locationField
            visible: root.editingLocation
            width: parent.width
            trailingPadding: locationEditActions.width + Style.space(8)
            enabled: !root.savingLocation
            placeholderText: Commons.I18n.t("weather.searchCity")
            foreground: root.barForeground
            font.family: root.barFontFamily
            onTextChanged: if (root.editingLocation && !root.savingLocation) geocodeDebounce.restart()
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) { root.cancelEditingLocation(); event.accepted = true }
              else if (event.key === Qt.Key_Down) { if (root.suggestionIndex < root.locationSuggestions.length - 1) root.suggestionIndex++; event.accepted = true }
              else if (event.key === Qt.Key_Up) { if (root.suggestionIndex > 0) root.suggestionIndex--; event.accepted = true }
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.commitLocation(); event.accepted = true }
            }
            Row {
              id: locationEditActions
              visible: !root.savingLocation
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              PanelActionButton { visible: root.configuredLocation !== ""; iconText: "󰆤"; tooltipText: Commons.I18n.t("weather.useAutoLocation"); foreground: root.barForeground; fontFamily: root.barFontFamily; onClicked: root.clearLocation() }
              PanelActionButton { iconText: "✕"; fontSize: Style.font.bodySmall; tooltipText: Commons.I18n.t("common.cancel"); foreground: root.barForeground; fontFamily: root.barFontFamily; onClicked: root.cancelEditingLocation() }
            }
            Text {
              visible: root.savingLocation
              textFormat: Text.PlainText
              anchors.centerIn: locationEditActions
              text: "󰦖"
              font.family: root.barFontFamily
              color: Qt.darker(root.barForeground, 1.4)
              font.pixelSize: Style.font.bodySmall
              RotationAnimator on rotation { running: root.savingLocation && !Style.reduceMotion; from: 0; to: 360; duration: Style.duration(800); loops: Animation.Infinite }
            }
          }

          // Compact 3-chip stats strip directly under diorama.
          Row {
            id: weatherStats
            visible: !!root.current
            width: parent.width
            spacing: Style.space(4)

            Rectangle {
              width: (weatherStats.width - 8) / 3
              height: Style.space(32)
              radius: 0; color: "#060812"; border.width: 1; border.color: "#28305c"
              Column {
                anchors.centerIn: parent; spacing: 1
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: Commons.I18n.t("weather.feels"); color: "#6f7ba8"; font.family: root.barFontFamily; font.pixelSize: 9 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: root.reportFeels; color: "#f4f7ff"; font.family: root.barFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              }
            }
            Rectangle {
              width: (weatherStats.width - 8) / 3
              height: Style.space(32)
              radius: 0; color: "#060812"; border.width: 1; border.color: "#28305c"
              Column {
                anchors.centerIn: parent; spacing: 1
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: Commons.I18n.t("weather.wind"); color: "#6f7ba8"; font.family: root.barFontFamily; font.pixelSize: 9 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: root.reportWind; color: "#5ce1e6"; font.family: root.barFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              }
            }
            Rectangle {
              width: (weatherStats.width - 8) / 3
              height: Style.space(32)
              radius: 0; color: "#060812"; border.width: 1; border.color: "#28305c"
              Column {
                anchors.centerIn: parent; spacing: 1
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: Commons.I18n.t("weather.humid"); color: "#6f7ba8"; font.family: root.barFontFamily; font.pixelSize: 9 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: root.reportHumidity; color: "#6fd6a7"; font.family: root.barFontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              }
            }
          }
        }

        // Right: D-style ultra-compact stacked forecast day rows!
        Column {
          visible: root.forecastDays.length > 0
          width: parent.width - Style.space(226) - Style.space(8)
          spacing: Style.space(5)

          Repeater {
            model: root.forecastDays

            Rectangle {
              id: dayCard
              required property var modelData
              required property int index
              readonly property bool isToday: index === 0
              width: parent.width
              height: Style.space(42)
              radius: 0
              color: isToday ? "#1a1f3d" : "#0a0c1a"
              border.width: isToday ? 2 : 1
              border.color: isToday ? Commons.Color.accent : "#28305c"

              Text {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.dayName(dayCard.modelData.date).toUpperCase().slice(0, 3)
                color: dayCard.isToday ? Commons.Color.accent : "#91a0c9"
                font.family: root.barFontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Text {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -Style.space(4)
                textFormat: Text.PlainText
                text: root.dayIcon(dayCard.modelData)
                color: dayCard.isToday ? "#ffd580" : "#5ce1e6"
                font.family: root.barFontFamily
                font.pixelSize: Style.font.title
              }

              Row {
                anchors.right: parent.right
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Text {
                  textFormat: Text.PlainText
                  text: root.bareTempForDay(dayCard.modelData, "max")
                  color: "#f4f7ff"
                  font.family: root.barFontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: root.bareTempForDay(dayCard.modelData, "min")
                  color: "#6f7ba8"
                  font.family: root.barFontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }
        }
      }

      // ---- Geocoding suggestions while the location is being edited.
      Column {
        visible: root.editingLocation && !root.savingLocation && root.locationSuggestions.length > 0
        width: parent.width
        spacing: 0

        Repeater {
          model: root.locationSuggestions

          Rectangle {
            required property var modelData
            required property int index
            width: parent.width
            height: suggestionRow.implicitHeight + Style.space(12)
            radius: 0
            color: index === root.suggestionIndex ? "#1a1f3d" : "#0a0c1a"
            border.width: 1
            border.color: index === root.suggestionIndex ? Commons.Color.accent : "#28305c"

            Row {
              id: suggestionRow
              anchors.left: parent.left
              anchors.leftMargin: Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: modelData.name
                color: index === root.suggestionIndex ? Style.hoverStateColor(root.barForeground, Commons.Color.accent) : root.barForeground
                font.family: root.barFontFamily
                font.pixelSize: Style.font.body
              }
              Text {
                textFormat: Text.PlainText
                visible: text !== ""
                text: modelData.description
                color: Qt.darker(root.barForeground, 1.5)
                font.family: root.barFontFamily
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: root.suggestionIndex = index
              onClicked: root.pickSuggestion(modelData)
            }
          }
        }
      }

      Text {
        visible: !root.current
        text: Commons.I18n.t("weather.fetching")
        textFormat: Text.PlainText
        color: Qt.darker(root.barForeground, 1.5)
        font.family: root.barFontFamily
        font.pixelSize: Style.font.bodySmall
        font.italic: true
      }

      // ---- Divider hidden in compact hybrid layout (days sit alongside diorama).
      Rectangle {
        visible: false
        width: parent.width
        height: 0
      }

      // ---- Forecast row hidden (replaced by compact vertical rows inside hybridWeatherRow).
      Item {
        visible: false
        width: parent.width
        height: 0
      }
    }
  }
  }
  }

}

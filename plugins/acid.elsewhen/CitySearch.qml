import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A button that opens into a city search: a field, then the matching cities
// with their zone and offset - the zone catalogue first, then the places the
// geocoder knows. Arrows move the selection, Return picks it, Escape backs
// out. Inline rather than a dropdown so the results grow the panel instead of
// running off the bottom of the screen.
Column {
  id: search

  // [{ label, value }] from Model.zoneOptions.
  property var options: []
  property int limit: 6
  // Room under the offline matches for the geocoder's places.
  property int placeLimit: 4
  // Query -> the geocoder's places for it, [] until they land; read inside a
  // binding, so its dependencies track.
  property var placesFor: function(text) { return [] }
  property var placesPending: function(text) { return false }
  // Rows already on the list, which the places leave out.
  property var existing: []
  // False when the search is opened by something other than its own button.
  property bool showButton: true
  // Zone id -> offset text; read inside a binding, so its dependencies track.
  property var offsetLabel: function(zoneId) { return "" }
  property bool loading: false
  property string buttonText: Commons.I18n.t("elsewhen.addCity")
  property string placeholderText: Commons.I18n.t("elsewhen.searchCities")
  property string loadingText: Commons.I18n.t("elsewhen.loadingZones")
  property real fontSize: Style.font.bodySmall
  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property color fainter: Qt.darker(foreground, 2.1)
  property string fontFamily: Style.font.family

  // False when the host shows CityMatches elsewhere.
  property bool inlineResults: true
  // The host's keyboard cursor is on the button.
  property bool hasCursor: false

  property bool active: false
  readonly property string query: field.text
  readonly property var matches: {
    if (!active) return []
    var offline = Model.searchZones(options, query, limit)
    return Model.mergePlaces(offline, placesFor(query), existing, limit + placeLimit)
  }
  readonly property bool searching: active && placesPending(query)
  // An index, not the match itself: the list is rebuilt on every keystroke.
  property int selectedIndex: 0

  // `place` carries the coordinates and region of a geocoded city, when there are any.
  signal picked(string label, string id, var place)
  signal dismissed()

  onQueryChanged: selectedIndex = 0
  onMatchesChanged: if (selectedIndex >= matches.length) selectedIndex = 0

  function start() {
    selectedIndex = 0
    active = true
    Qt.callLater(function() { field.text = ""; field.forceActiveFocus() })
  }

  // The hidden field would keep the keyboard, so the host takes it back on dismissed.
  function stop() {
    active = false
    field.text = ""
    dismissed()
  }

  function pick(match) {
    picked(match.label, match.value, match.lat === undefined ? null
      : { lat: match.lat, lon: match.lon, region: match.region || "" })
    stop()
  }

  function pickSelected() {
    if (matches.length > 0) pick(matches[Util.clamp(selectedIndex, 0, matches.length - 1)])
  }

  spacing: Style.spacing.md

  // Sharp pixel "+ ADD CITY" cartridge button.
  Rectangle {
    id: addCityBtn
    width: parent.width
    height: Math.max(Style.space(28), field.implicitHeight)
    visible: !search.active && search.showButton
    radius: 0
    color: (addCityMouse.containsMouse || search.hasCursor) ? "#1a1f3d" : "#060812"
    border.width: 1
    border.color: (addCityMouse.containsMouse || search.hasCursor) ? Commons.Color.accent : "#28305c"

    Rectangle {
      anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
      height: 2
      color: (addCityMouse.containsMouse || search.hasCursor) ? "#b8862d" : "#141936"
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "+ ADD CITY"
      color: (addCityMouse.containsMouse || search.hasCursor) ? Commons.Color.accent : "#91a0c9"
      font.family: search.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: 1
    }

    MouseArea {
      id: addCityMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: search.start()
    }
  }

  TextField {
    id: field
    visible: search.active
    width: parent.width
    trailingPadding: closeButton.width + Style.space(8)
    placeholderText: search.placeholderText
    foreground: search.foreground
    Keys.onEscapePressed: search.stop()
    Keys.onReturnPressed: search.pickSelected()
    Keys.onEnterPressed: search.pickSelected()
    Keys.onUpPressed: search.selectedIndex = Model.moveSelection(search.selectedIndex, -1, search.matches.length)
    Keys.onDownPressed: search.selectedIndex = Model.moveSelection(search.selectedIndex, 1, search.matches.length)

    PanelActionButton {
      id: closeButton
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      iconText: "✕"
      fontSize: Style.font.bodySmall
      tooltipText: Commons.I18n.t("common.cancel")
      foreground: search.dim
      hoverColor: search.foreground
      fontFamily: search.fontFamily
      onClicked: search.stop()
    }
  }

  CityMatches {
    width: parent.width
    visible: search.active && search.inlineResults
    citySearch: search
  }
}

import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ExposeModel.js" as Model

// Exposé / Mission Control: a fullscreen overlay with every open window as a
// live thumbnail. Summoned with `omarchy-shell shell toggle mdespeuilles.expose`
// (bar icon or a Hyprland binding). Payload: {"scope": "workspace"} opens it
// filtered to the focused workspace.
Item {
  id: root

  property var shell: null
  property var manifest: null
  readonly property string pluginId: (manifest && manifest.id) || "mdespeuilles.expose"

  // The Exposé view and the settings modal; the shell reads `opened`.
  property bool exposeShown: false
  readonly property bool opened: exposeShown || settings.shown
  property var allWindows: []
  property var workspaces: []
  property var visibleWindows: []
  property int workspaceFilter: 0      // 0 = every workspace
  property string filterText: ""
  property int selectedIndex: -1
  property string selectedAddress: ""
  // The wallpaper drawn behind the thumbnails. Videos are left to the scrim:
  // the shell draws stills only.
  property string backgroundPath: ""
  readonly property bool hasWallpaper: backgroundPath !== "" && !Util.isVideoPath(backgroundPath)

  readonly property color foreground: Commons.Color.menu.text
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: Style.font.menuFamily
  readonly property int margin: Style.space(48)
  readonly property int gap: Style.space(36)
  readonly property int labelHeight: Style.font.heading + Style.space(22)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- shell API -----------------------------------------------------------

  function open(payloadJson) {
    var payload = {}
    try { payload = payloadJson ? JSON.parse(payloadJson) : {} } catch (e) { payload = {} }
    var scope = payload && typeof payload.scope === "string" ? payload.scope : "all"
    if (payload && payload.view === "settings") { root.openSettings(); return }
    settings.close()

    root.filterText = ""
    root.selectedAddress = Hyprland.activeToplevel ? Model.normalizeAddress(Hyprland.activeToplevel.address) : ""
    root.workspaceFilter = (scope === "workspace" && Hyprland.focusedWorkspace) ? Hyprland.focusedWorkspace.id : 0
    root.rebuild()
    root.exposeShown = true
    if (!backgroundProc.running) backgroundProc.running = true
    Hyprland.refreshToplevels()
    refreshTimer.restart()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function openSettings() {
    root.exposeShown = false
    root.allWindows = []
    root.visibleWindows = []
    settings.open()
  }

  function close() {
    settings.close()
    root.exposeShown = false
    root.allWindows = []
    root.visibleWindows = []
    root.workspaces = []
  }

  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  // Diagnostics: omarchy-shell shell call mdespeuilles.expose debugWindows ""
  function debugWindows() {
    var tops = Hyprland.toplevels ? Hyprland.toplevels.values : []
    return JSON.stringify(tops.slice(0, 3).map(function(t) {
      return { address: String(t.address), title: String(t.title),
               ws: t.workspace ? { id: t.workspace.id, name: t.workspace.name } : null,
               ipcKeys: t.lastIpcObject ? Object.keys(t.lastIpcObject).slice(0, 8) : null,
               wayland: !!t.wayland }
    })) + " total=" + tops.length + " rows=" + Model.buildWindows(tops, "").length
  }

  // ---- model ---------------------------------------------------------------

  function rebuild() {
    var tops = Hyprland.toplevels ? Hyprland.toplevels.values : []
    var active = Hyprland.activeToplevel ? Hyprland.activeToplevel.address : ""
    root.allWindows = Model.buildWindows(tops, active)
    root.workspaces = Model.workspacesOf(root.allWindows)
    if (root.workspaceFilter) {
      var present = root.workspaces.some(function(w) { return w.id === root.workspaceFilter })
      if (!present && root.allWindows.length > 0 && !root.filterText) root.workspaceFilter = 0
    }
    root.applyFilter()
  }

  function applyFilter() {
    pointerGate.reset()
    var list = Model.filterWindows(root.allWindows, root.workspaceFilter, root.filterText)
    root.visibleWindows = list
    var idx = -1
    for (var i = 0; i < list.length; i++) {
      if (list[i].address === root.selectedAddress) { idx = i; break }
    }
    if (idx < 0 && list.length > 0) idx = 0
    root.selectedIndex = idx
    root.selectedAddress = idx >= 0 ? list[idx].address : ""
  }

  function setFilter(text) {
    root.filterText = text
    root.applyFilter()
  }

  function setWorkspaceFilter(id) {
    root.workspaceFilter = id
    root.applyFilter()
  }

  function cycleWorkspace(delta) {
    var ids = [0].concat(root.workspaces.map(function(w) { return w.id }))
    var at = ids.indexOf(root.workspaceFilter)
    if (at < 0) at = 0
    root.setWorkspaceFilter(ids[(at + delta + ids.length) % ids.length])
  }

  function select(index) {
    if (index < 0 || index >= root.visibleWindows.length) return
    root.selectedIndex = index
    root.selectedAddress = root.visibleWindows[index].address
  }

  function move(dx, dy) {
    pointerGate.reset()
    root.select(Model.step(root.selectedIndex, root.visibleWindows.length, Math.max(1, grid.layout.columns), dx, dy))
  }

  function dispatch(lua, legacy) {
    Hyprland.dispatch(Hyprland.usingLua ? lua : legacy)
  }

  function activate(index) {
    if (index < 0 || index >= root.visibleWindows.length) return
    var address = root.visibleWindows[index].address
    root.dismiss()
    // The address is validated hex (ExposeModel.normalizeAddress), safe to splice in.
    root.dispatch('hl.dsp.focus({ window = "address:' + address + '" })', "focuswindow address:" + address)
  }

  function closeWindow(index) {
    if (index < 0 || index >= root.visibleWindows.length) return
    var address = root.visibleWindows[index].address
    root.dispatch('hl.dsp.window.close({ window = "address:' + address + '" })', "closewindow address:" + address)
  }

  // Hyprland fills lastIpcObject (class, size, position) after a refresh;
  // read again once it has answered so sizes and icons are right.
  Timer {
    id: refreshTimer
    interval: 120
    onTriggered: if (root.exposeShown) root.rebuild()
  }

  Timer {
    id: changeTimer
    interval: 60
    onTriggered: if (root.exposeShown) { Hyprland.refreshToplevels(); refreshTimer.restart() }
  }

  Connections {
    target: Hyprland.toplevels
    ignoreUnknownSignals: true
    function onValuesChanged() { if (root.exposeShown) changeTimer.restart() }
  }

  // Resolve the current wallpaper on every open: a theme or background switch
  // re-points the link, and caching by the resolved path picks up the new file.
  Process {
    id: backgroundProc
    command: ["readlink", "-f", Quickshell.env("HOME") + "/.local/state/omarchy/current/background"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var resolved = String(text || "").trim()
        root.backgroundPath = resolved.length > 0 && resolved.length < 4096 ? resolved : ""
      }
    }
  }

  SettingsDialog {
    id: settings
    strings: strings
    onCloseRequested: root.dismiss()
  }

  PointerMoveGate {
    id: pointerGate
    referenceItem: grid
  }

  // ---- view ----------------------------------------------------------------

  OverlayWindow {
    id: panel
    shown: root.exposeShown
    WlrLayershell.namespace: "omarchy-expose"

    // Solid backdrop, seen when there is no still wallpaper or while it decodes.
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.background
    }

    BackgroundMedia {
      id: wallpaper
      anchors.fill: parent
      path: root.hasWallpaper ? root.backgroundPath : ""
      constrainDecode: true
      decodeSize: Qt.size(Math.round(panel.width * panel.devicePixelRatio), Math.round(panel.height * panel.devicePixelRatio))
      visible: ready
    }

    // A light veil over the wallpaper so the windows stand out from it.
    Rectangle {
      anchors.fill: parent
      visible: wallpaper.ready
      color: Util.alpha("black", 0.28)
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        var key = Util.readingKey(event)
        if (event.key === Qt.Key_Escape) {
          if (root.filterText) root.setFilter("")
          else root.dismiss()
        } else if (event.key === Qt.Key_Tab) {
          root.cycleWorkspace(event.modifiers & Qt.ShiftModifier ? -1 : 1)
        } else if (event.key === Qt.Key_Backtab) {
          root.cycleWorkspace(-1)
        } else if (key === Qt.Key_Left) {
          root.move(-1, 0)
        } else if (key === Qt.Key_Right) {
          root.move(1, 0)
        } else if (event.key === Qt.Key_Up) {
          root.move(0, -1)
        } else if (event.key === Qt.Key_Down) {
          root.move(0, 1)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          root.activate(root.selectedIndex)
        } else if (event.key === Qt.Key_Delete) {
          root.closeWindow(root.selectedIndex)
        } else if (Util.editsFilter(event, root.filterText)) {
          root.setFilter(Util.editedFilter(event, root.filterText))
        } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127
                   && !(event.modifiers & (Qt.ControlModifier | Qt.MetaModifier | Qt.AltModifier))) {
          root.setFilter((root.filterText + event.text).slice(0, 100))
        } else {
          return
        }
        event.accepted = true
      }
    }

    // Header: workspace chips, then the search line.
    Column {
      id: header
      anchors.top: parent.top
      anchors.topMargin: Style.space(28)
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(14)
      width: parent.width - root.margin * 2

      Row {
        id: chips
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(8)

        Repeater {
          model: [{ id: 0, name: "", count: root.allWindows.length }].concat(root.workspaces)

          delegate: Rectangle {
            required property var modelData
            readonly property bool current: root.workspaceFilter === modelData.id

            height: chipLabel.implicitHeight + Style.space(12)
            width: chipLabel.implicitWidth + Style.space(24)
            radius: height / 2
            color: current ? Util.mix(Commons.Color.menu.background, root.accent, 0.25)
                           : (chipMouse.containsMouse ? Util.mix(Commons.Color.menu.background, root.foreground, 0.1)
                                                      : Util.alpha(Commons.Color.menu.background, 0.85))
            border.width: 1
            border.color: current ? root.accent : Util.alpha(root.foreground, 0.16)

            Text {
              id: chipLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: (parent.modelData.id === 0 ? strings.t("filter.all") : strings.t("filter.workspace").arg(parent.modelData.name))
                    + "  " + Commons.I18n.formatNumber(parent.modelData.count)
              color: parent.current ? root.accent : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: parent.current
            }

            MouseArea {
              id: chipMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.setWorkspaceFilter(parent.modelData.id)
            }
          }
        }
      }

      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(searchText.implicitWidth + Style.space(28), parent.width)
        height: searchText.implicitHeight + Style.space(12)
        radius: height / 2
        color: Util.alpha(Commons.Color.menu.background, 0.85)

        Text {
          id: searchText
          anchors.centerIn: parent
          width: Math.min(implicitWidth, parent.width - Style.space(28))
          textFormat: Text.PlainText
          text: root.filterText ? "\u{F0349}  " + root.filterText : strings.t("search.placeholder")
          color: Util.alpha(root.foreground, root.filterText ? 1 : 0.55)
          font.family: root.fontFamily
          font.pixelSize: Style.font.heading
          elide: Text.ElideRight
        }
      }
    }

    // Window grid
    Item {
      id: grid
      anchors.top: header.bottom
      anchors.topMargin: Style.space(28)
      anchors.bottom: footer.top
      anchors.bottomMargin: Style.space(20)
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: root.margin
      anchors.rightMargin: root.margin

      readonly property real screenAspect: panel.width > 0 && panel.height > 0 ? panel.width / panel.height : 16 / 10
      readonly property var layout: Model.layout(root.visibleWindows.length, width, height,
                                                 root.gap, root.labelHeight, screenAspect, width * 0.42)

      Repeater {
        model: root.visibleWindows

        delegate: WindowCard {
          required property var modelData
          required property int index
          readonly property var pos: grid.layout.positions[index] || ({ x: 0, y: 0 })

          x: pos.x
          y: pos.y
          width: grid.layout.cellWidth
          height: grid.layout.cellHeight
          win: modelData
          labelHeight: root.labelHeight
          selected: index === root.selectedIndex
          capturing: root.exposeShown && panel.contentRevealed
          fontFamily: root.fontFamily
          textColor: root.foreground
          accentColor: root.accent
          closeLabel: strings.t("close")

          onHovered: function(area, event) {
            if (pointerGate.moved(area, event)) root.select(index)
          }
          onActivated: root.activate(index)
          onCloseRequested: root.closeWindow(index)
        }
      }

      Rectangle {
        anchors.centerIn: parent
        width: emptyColumn.implicitWidth + Style.space(48)
        height: emptyColumn.implicitHeight + Style.space(32)
        radius: Style.cornerRadius + Style.space(8)
        color: Util.alpha(Commons.Color.menu.background, 0.85)
        visible: root.visibleWindows.length === 0
      }

      Column {
        id: emptyColumn
        anchors.centerIn: parent
        spacing: Style.space(8)
        visible: root.visibleWindows.length === 0

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: "\u{F1489}"
          color: root.foreground
          opacity: 0.5
          font.family: root.fontFamily
          font.pixelSize: Style.font.displayLarge
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.filterText ? strings.t("noMatches").arg(root.filterText) : strings.t("empty")
          color: root.foreground
          opacity: 0.7
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }
      }
    }

    // Settings
    Rectangle {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Style.space(24)
      anchors.rightMargin: Style.space(24)
      width: gearText.implicitHeight + Style.space(16)
      height: width
      radius: width / 2
      color: gearMouse.containsMouse ? Commons.Color.menu.background : Util.alpha(Commons.Color.menu.background, 0.8)
      border.width: 1
      border.color: Util.alpha(root.foreground, gearMouse.containsMouse ? 0.4 : 0.16)

      Text {
        id: gearText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\u{F0493}"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.iconLarge
      }

      MouseArea {
        id: gearMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openSettings()
      }
    }

    Rectangle {
      id: footer
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(16)
      anchors.horizontalCenter: parent.horizontalCenter
      width: footerText.implicitWidth + Style.space(24)
      height: footerText.implicitHeight + Style.space(10)
      radius: height / 2
      color: Util.alpha(Commons.Color.menu.background, 0.8)

      Text {
        id: footerText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: strings.t("hint")
        color: Util.alpha(root.foreground, 0.7)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}

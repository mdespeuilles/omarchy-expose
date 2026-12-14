import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Shortcut.js" as Shortcut

// The Exposé settings modal: shows the shortcut that opens the Exposé and
// records a new one. While recording, Hyprland's own shortcuts are inhibited
// so a combination already in use reaches us instead of firing.
Item {
  id: dialog

  property bool shown: false
  property var strings: null
  readonly property string ownDescription: "Exposé"
  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("shortcut.sh")).replace(/^file:\/\//, ""))

  // Current binding, from bindings.lua
  property string combo: ""
  property string comboLabel: ""
  property bool loaded: false
  readonly property var current: combo ? Shortcut.parseCombo(combo, comboLabel) : null
  property bool active: false          // Hyprland has loaded it

  // Recording
  property bool recording: false
  property var heldLabels: []
  property var binds: []

  // Status line under the shortcut: { kind: "info" | "error", text }
  property string statusText: ""
  property bool statusError: false
  property string pendingSaved: ""     // combo just written, to confirm once Hyprland loads it

  signal closeRequested()

  function t(key) { return dialog.strings ? dialog.strings.t(key) : key }

  function open() {
    dialog.recording = false
    dialog.heldLabels = []
    dialog.statusText = ""
    dialog.statusError = false
    dialog.pendingSaved = ""
    dialog.shown = true
    dialog.refresh()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    dialog.recording = false
    dialog.shown = false
  }

  function refresh() {
    if (!getProc.running) getProc.running = true
    if (!bindsProc.running) bindsProc.running = true
  }

  function setStatus(text, isError) {
    dialog.statusText = text
    dialog.statusError = !!isError
  }

  function startRecording() {
    dialog.setStatus("", false)
    dialog.heldLabels = []
    dialog.recording = true
    if (!bindsProc.running) bindsProc.running = true
    keyCatcher.forceActiveFocus()
  }

  function stopRecording() {
    dialog.recording = false
    dialog.heldLabels = []
  }

  function handleKey(event) {
    var r = Shortcut.fromEvent(event.key, event.modifiers, event.nativeScanCode, event.text)
    if (r.status === "held") { dialog.heldLabels = r.labels; return }
    if (r.status === "cancel") { dialog.stopRecording(); return }
    if (r.status === "needsModifier") { dialog.heldLabels = []; dialog.setStatus(dialog.t("settings.needsModifier"), true); return }
    if (r.status === "unsupported") { dialog.heldLabels = []; dialog.setStatus(dialog.t("settings.unsupported"), true); return }

    var clash = Shortcut.findConflict(dialog.binds, r, dialog.ownDescription)
    if (clash) {
      dialog.heldLabels = []
      dialog.setStatus(dialog.t("settings.conflict").arg(clash), true)
      return
    }
    dialog.stopRecording()
    dialog.save(r.combo, r.labels.join(" + "))
  }

  function save(newCombo, label) {
    dialog.combo = newCombo
    dialog.comboLabel = label
    dialog.pendingSaved = newCombo
    dialog.setStatus("", false)
    writeProc.command = ["bash", dialog.scriptPath, "set", newCombo, label]
    writeProc.running = true
  }

  function remove() {
    dialog.combo = ""
    dialog.comboLabel = ""
    dialog.pendingSaved = ""
    writeProc.command = ["bash", dialog.scriptPath, "clear"]
    writeProc.running = true
  }

  Process {
    id: getProc
    command: ["bash", dialog.scriptPath, "get"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var line = String(text || "").split("\n")[0]
        var parts = line.split("\t")
        dialog.combo = (parts[0] || "").slice(0, 120)
        dialog.comboLabel = (parts[1] || "").slice(0, 120)
        dialog.loaded = true
      }
    }
  }

  Process {
    id: bindsProc
    command: ["hyprctl", "binds", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "")
        var list = []
        if (raw.length < 4 * 1024 * 1024) {
          try { list = JSON.parse(raw) } catch (e) { list = [] }
        }
        dialog.binds = Array.isArray(list) ? list : []
        dialog.active = Shortcut.isActive(dialog.binds, dialog.current, dialog.ownDescription)
        if (dialog.pendingSaved && dialog.pendingSaved === dialog.combo) {
          if (dialog.active) {
            dialog.setStatus(dialog.t("settings.saved").arg(dialog.current.labels.join(" + ")), false)
            dialog.pendingSaved = ""
          } else if (verifyTimer.attempts >= 4) {
            dialog.setStatus(dialog.t("settings.notActive"), true)
            dialog.pendingSaved = ""
          } else {
            verifyTimer.restart()
          }
        }
      }
    }
  }

  Process {
    id: writeProc
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        dialog.setStatus(dialog.t("settings.failed"), true)
        dialog.pendingSaved = ""
        dialog.refresh()
        return
      }
      if (!dialog.combo) dialog.setStatus(dialog.t("settings.removed"), false)
      // Hyprland reloads bindings.lua on its own; check it has taken the change.
      verifyTimer.attempts = 0
      verifyTimer.restart()
    }
  }

  Timer {
    id: verifyTimer
    property int attempts: 0
    interval: 400
    onTriggered: {
      attempts++
      if (!bindsProc.running) bindsProc.running = true
    }
  }

  // ---- view ----------------------------------------------------------------

  component KeyCap: Rectangle {
    property string label: ""
    property bool dim: false
    height: capText.implicitHeight + Style.space(10)
    width: Math.max(height, capText.implicitWidth + Style.space(18))
    radius: Style.cornerRadius + Style.space(4)
    color: Util.alpha(Commons.Color.menu.text, dim ? 0.04 : 0.08)
    border.width: 1
    border.color: Util.alpha(Commons.Color.menu.text, dim ? 0.15 : 0.3)

    Text {
      id: capText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: parent.label
      color: Commons.Color.menu.text
      opacity: parent.dim ? 0.6 : 1
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.title
      font.bold: true
    }
  }

  OverlayWindow {
    id: panel
    shown: dialog.shown
    WlrLayershell.namespace: "omarchy-expose-settings"

    ShortcutInhibitor {
      window: panel
      enabled: dialog.recording
    }

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: if (!dialog.recording) dialog.closeRequested()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(480), parent.width - Style.gapsOut * 2)
      height: content.implicitHeight + card.contentTopInset + card.contentBottomInset
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
      padding: Style.spacing.panelPadding

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (dialog.recording) {
            dialog.handleKey(event)
          } else if (event.key === Qt.Key_Escape) {
            dialog.closeRequested()
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            dialog.startRecording()
          } else {
            return
          }
          event.accepted = true
        }
        Keys.onReleased: function(event) {
          if (!dialog.recording) return
          dialog.heldLabels = Shortcut.heldLabels(event.modifiers, event.key)
          event.accepted = true
        }
      }

      Column {
        id: content
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        spacing: Style.space(14)

        Text {
          textFormat: Text.PlainText
          text: dialog.t("settings.title")
          color: Commons.Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.heading
          font.bold: true
        }

        Column {
          width: parent.width
          spacing: Style.space(4)

          Text {
            textFormat: Text.PlainText
            text: dialog.t("settings.shortcut")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.title
          }
          Text {
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: dialog.t("settings.shortcutHelp")
            color: Commons.Color.menu.text
            opacity: 0.6
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        // The shortcut, or the recorder
        Rectangle {
          width: parent.width
          height: Math.max(Style.space(56), keys.implicitHeight + Style.space(20))
          radius: Style.cornerRadius + Style.space(6)
          color: dialog.recording ? Util.alpha(Commons.Color.accent, 0.08) : Util.alpha(Commons.Color.menu.text, 0.03)
          border.width: dialog.recording ? Style.space(2) : 1
          border.color: dialog.recording ? Commons.Color.accent : Util.alpha(Commons.Color.menu.text, 0.15)

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: dialog.recording ? dialog.stopRecording() : dialog.startRecording()
          }

          Row {
            id: keys
            anchors.centerIn: parent
            spacing: Style.space(6)

            readonly property var shownLabels: dialog.recording ? dialog.heldLabels
                                              : (dialog.current ? dialog.current.labels : [])

            Repeater {
              model: keys.shownLabels
              delegate: Row {
                required property var modelData
                required property int index
                spacing: Style.space(6)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: parent.index > 0
                  textFormat: Text.PlainText
                  text: "+"
                  color: Commons.Color.menu.text
                  opacity: 0.5
                  font.family: Style.font.menuFamily
                  font.pixelSize: Style.font.title
                }
                KeyCap { label: parent.modelData; dim: dialog.recording }
              }
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: keys.shownLabels.length === 0
              textFormat: Text.PlainText
              text: dialog.recording ? dialog.t("settings.press")
                                     : (dialog.loaded ? dialog.t("settings.none") : "…")
              color: dialog.recording ? Commons.Color.accent : Commons.Color.menu.text
              opacity: dialog.recording ? 1 : 0.6
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
            }
          }
        }

        Text {
          width: parent.width
          visible: text !== ""
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: dialog.recording && !dialog.statusError ? dialog.t("settings.pressHint") : dialog.statusText
          color: dialog.statusError ? Commons.Color.urgent : Commons.Color.menu.text
          opacity: dialog.statusError ? 1 : 0.75
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.bodySmall
        }

        Item {
          width: parent.width
          height: buttons.implicitHeight

          Text {
            anchors.left: parent.left
            anchors.right: buttons.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: dialog.t("settings.file")
            color: Commons.Color.menu.text
            opacity: 0.45
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }

          Row {
            id: buttons
            anchors.right: parent.right
            spacing: Style.space(8)

            Button {
              visible: !dialog.recording && dialog.combo !== ""
              text: dialog.t("settings.remove")
              bordered: true
              onClicked: dialog.remove()
            }
            Button {
              text: dialog.recording ? dialog.t("settings.cancel") : dialog.t("settings.change")
              bordered: true
              onClicked: dialog.recording ? dialog.stopRecording() : dialog.startRecording()
            }
            Button {
              visible: !dialog.recording
              text: dialog.t("settings.close")
              bordered: true
              onClicked: dialog.closeRequested()
            }
          }
        }
      }
    }
  }
}

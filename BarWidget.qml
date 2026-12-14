import QtQuick
import qs.Ui
import qs.Commons as Commons

// Bar icon: left click shows every window, right click opens the settings.
BarWidget {
  id: root
  moduleName: "mdespeuilles.expose"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function toggleExpose(payload) {
    if (!root.bar) return
    var json = JSON.stringify(payload)
    var shell = root.bar.shell
    if (shell && typeof shell.toggle === "function" && shell.toggle(root.moduleName, json)) return
    root.bar.run("omarchy-shell shell toggle " + root.moduleName + " '" + json + "'")
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F1489}"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      root.toggleExpose(mouseButton === Qt.RightButton ? { view: "settings" } : { scope: "all" })
    }
  }
}

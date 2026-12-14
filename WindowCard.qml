import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// One window in the Exposé grid: a live thumbnail sized to the window's own
// shape, with the app icon and title underneath.
Item {
  id: card

  property var win: null            // a row from ExposeModel.buildWindows
  property bool selected: false
  property bool capturing: false    // live capture only while the overlay shows
  property real labelHeight: 0
  property string fontFamily: Style.font.family
  property color textColor: Commons.Color.menu.text
  property color accentColor: Commons.Color.accent
  property string closeLabel: ""

  signal activated()
  signal hovered(Item area, var event)
  signal closeRequested()

  readonly property real frameWidth: width
  readonly property real frameHeight: Math.max(1, height - labelHeight)
  readonly property real winAspect: win ? win.aspect : 16 / 10
  readonly property real thumbWidth: Math.min(frameWidth, frameHeight * winAspect)
  readonly property real thumbHeight: thumbWidth / winAspect

  readonly property var desktopEntry: win && win.appClass ? DesktopEntries.heuristicLookup(win.appClass) : null
  readonly property string iconSource: {
    var name = desktopEntry && desktopEntry.icon ? desktopEntry.icon : ""
    return name ? Quickshell.iconPath(name, true) : ""
  }

  property bool pointerInside: mouse.containsMouse

  // Thumbnail frame
  Item {
    id: frame
    width: card.thumbWidth
    height: card.thumbHeight
    x: (card.width - width) / 2
    y: (card.frameHeight - height) / 2
    scale: mouse.pressed ? 0.98 : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }

    // Selection ring, drawn outside the thumbnail so it never covers content.
    Rectangle {
      anchors.fill: parent
      anchors.margins: -Style.space(4)
      radius: Style.cornerRadius + Style.space(4)
      color: "transparent"
      border.width: Style.space(3)
      border.color: card.accentColor
      visible: card.selected
    }

    Rectangle {
      id: placeholder
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.foreground, 0.06)
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, card.selected || card.pointerInside ? 0.35 : 0.14)

      Image {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.35
        height: width
        sourceSize: Qt.size(width, height)
        source: card.iconSource
        visible: !thumb.hasContent && card.iconSource !== ""
        asynchronous: true
        smooth: true
      }
    }

    ScreencopyView {
      id: thumb
      anchors.fill: parent
      captureSource: card.capturing && card.win && card.win.toplevel ? card.win.toplevel.wayland : null
      live: card.capturing
      paintCursor: false
      visible: hasContent
      constraintSize: Qt.size(Math.max(1, Math.round(parent.width)), Math.max(1, Math.round(parent.height)))

      // A failed export stops the capture; retry a few times, then fall back to the icon.
      property int retries: 0
      onCaptureSourceChanged: retries = 0
      onStopped: {
        if (!card.capturing || retries >= 3) return
        retries++
        var src = captureSource
        captureSource = null
        Qt.callLater(function() { if (card.capturing) thumb.captureSource = src })
      }
    }

    // Close button, shown while the pointer is over the card.
    Rectangle {
      id: closeButton
      width: Style.space(22)
      height: width
      radius: width / 2
      x: -width / 3
      y: -height / 3
      visible: card.pointerInside || closeMouse.containsMouse
      color: closeMouse.containsMouse ? Commons.Color.urgent : Commons.Color.menu.background
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, 0.3)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\u{F0156}"
        color: closeMouse.containsMouse ? Commons.Color.background : card.textColor
        font.family: card.fontFamily
        font.pixelSize: Style.font.body
      }

      MouseArea {
        id: closeMouse
        anchors.fill: parent
        anchors.margins: -Style.space(3)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.closeRequested()
      }
    }
  }

  // Label: app icon + title, on a pill so it reads over any wallpaper.
  Rectangle {
    x: label.x - Style.space(10)
    y: label.y - Style.space(4)
    width: label.width + Style.space(20)
    height: label.height + Style.space(8)
    radius: height / 2
    color: card.selected ? Util.mix(Commons.Color.menu.background, card.accentColor, 0.18)
                         : Util.alpha(Commons.Color.menu.background, 0.85)
  }

  Row {
    id: label
    anchors.horizontalCenter: parent.horizontalCenter
    y: frame.y + frame.height + Style.space(10)
    spacing: Style.space(6)
    width: Math.min(implicitWidth, card.width)

    Image {
      id: smallIcon
      width: Style.font.heading
      height: width
      anchors.verticalCenter: parent.verticalCenter
      sourceSize: Qt.size(width * 2, height * 2)
      source: card.iconSource
      visible: card.iconSource !== ""
      asynchronous: true
    }

    Text {
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, card.width - (smallIcon.visible ? smallIcon.width + label.spacing : 0))
      text: card.win ? (card.win.title || card.win.appClass) : ""
      color: card.selected ? card.accentColor : card.textColor
      font.family: card.fontFamily
      font.pixelSize: Style.font.body
      font.bold: card.selected
      elide: Text.ElideRight
    }
  }

  MouseArea {
    id: mouse
    x: frame.x
    y: frame.y
    width: frame.width
    height: label.y + label.height - frame.y
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    z: -1
    onPositionChanged: function(event) { card.hovered(mouse, event) }
    onClicked: function(event) {
      if (event.button === Qt.MiddleButton) card.closeRequested()
      else card.activated()
    }
  }
}

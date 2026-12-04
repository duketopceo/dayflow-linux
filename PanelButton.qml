import QtQuick
import qs.Commons

// Shared bordered button with instant hover and tactile spring press-in.
// `frame` picks the border treatment:
//   "accent"   - accent border always (action chips)
//   "selected" - accent border only when selected (tab bar delegates)
//   "quiet"    - subtle hairline until hovered or selected
Rectangle {
  id: btn

  required property var pal
  property string text: ""
  property string icon: ""
  property bool selected: false
  property bool enabled: true
  property string frame: "accent"
  property bool compact: false
  signal clicked()

  implicitHeight: compact ? Style.space(26) : Style.space(28)
  implicitWidth: contentRow.implicitWidth + Style.space(16)
  radius: Style.cornerRadius
  scale: ma.pressed && enabled ? 0.96 : 1.0
  Behavior on scale {
    SpringAnimation { spring: 16; damping: 0.72; epsilon: 0.005 }
  }

  // Instant hover (polish-bar rule 5) - no sluggish hover fade.
  color: selected
    ? (pal ? pal.accentFill(0.16) : "transparent")
    : (ma.containsMouse && enabled
        ? (pal ? pal.accentFill(frame === "selected" ? 0.08 : 0.14) : "transparent")
        : (frame === "quiet" ? "transparent" : (pal ? pal.fgFill(0.03) : "transparent")))
  border.color: frame === "accent"
    ? (pal ? pal.accentFill(ma.containsMouse && enabled ? 0.72 : 0.48) : "transparent")
    : (selected
        ? (pal ? pal.accentFill(frame === "selected" ? 0.5 : 0.55) : "transparent")
        : (frame === "selected"
            ? (ma.containsMouse && enabled && pal ? pal.fgFill(0.12) : "transparent")
            : (pal ? pal.fgFill(ma.containsMouse && enabled ? 0.22 : 0.12) : "transparent")))
  opacity: enabled ? 1 : 0.45

  Row {
    id: contentRow
    anchors.centerIn: parent
    spacing: Style.space(5)

    Text {
      visible: btn.icon !== ""
      anchors.verticalCenter: parent.verticalCenter
      text: btn.icon
      textFormat: Text.PlainText
      color: label.color
      font.family: btn.pal ? btn.pal.fontFamily : ""
      font.pixelSize: Style.font.caption
    }

    Text {
      id: label
      visible: btn.text !== ""
      anchors.verticalCenter: parent.verticalCenter
      text: btn.text
      textFormat: Text.PlainText
      color: btn.selected
        ? (btn.pal ? btn.pal.foreground : "white")
        : (btn.frame === "selected" || !btn.enabled
            ? (btn.pal ? btn.pal.dim : "gray")
            : (btn.pal ? btn.pal.foreground : "white"))
      font.bold: btn.selected
      font.family: btn.pal ? btn.pal.fontFamily : ""
      font.pixelSize: Style.font.caption
    }
  }

  MouseArea {
    id: ma
    anchors.fill: parent
    hoverEnabled: true
    enabled: btn.enabled
    cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: btn.clicked()
  }
}

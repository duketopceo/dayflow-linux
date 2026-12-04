import QtQuick
import qs.Commons

// Shared surface card - elevated fill + subtle border, plus deeper `well`
// variant for inputs and inset surfaces.
Rectangle {
  id: card

  required property var pal
  // well = input/inner surface - slightly stronger border.
  property bool well: false
  // interactive = optional hover highlight when the card itself is clickable.
  property bool hovered: false

  radius: Style.cornerRadius
  color: pal ? pal.fgFill(hovered ? 0.07 : 0.04) : "transparent"
  border.color: pal ? pal.fgFill(hovered ? 0.18 : (well ? 0.14 : 0.09)) : "transparent"
}

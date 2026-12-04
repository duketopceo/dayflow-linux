import QtQuick
import qs.Commons

// One loading bar for the whole app and popup. Two modes:
//   progress >= 0  -> determinate fill (engine streams real events on stderr)
//   progress <  0  -> elapsed estimate - fills asymptotically toward 95% over
//                     `estimate` seconds, so a slow call still reads as work
//                     and never pins at 100% pretending it's done.
// `label` is the phase text ("reading session 7 of 23", "summarizing 3/8").
Column {
  id: bar

  required property var pal
  property bool active: false
  property real progress: -1   // 0..1 determinate; <0 = estimate mode
  property real estimate: 5    // expected seconds in estimate mode
  property string label: ""

  // visible:false removes the column from layout - no explicit height needed.
  visible: active
  spacing: Style.space(4)
  clip: true

  onActiveChanged: if (active) { elapsedBase = Date.now(); elapsedSec = 0 }
  property real elapsedBase: 0
  property real elapsedSec: 0

  Timer {
    interval: 100
    running: bar.active
    repeat: true
    onTriggered: bar.elapsedSec = (Date.now() - bar.elapsedBase) / 1000
  }

  Item {
    width: bar.width
    height: Style.space(5)
    clip: true

    Rectangle {  // track
      anchors.fill: parent
      radius: height / 2
      color: bar.pal ? bar.pal.fgFill(0.10) : "transparent"
    }

    Rectangle {  // fill
      id: fill
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      height: parent.height
      radius: height / 2
      clip: true
      color: bar.pal ? bar.pal.accentFill(0.92) : "transparent"
      width: Math.max(
        height * 2,
        bar.progress >= 0
          ? parent.width * Math.min(1, bar.progress)
          : parent.width * Math.min(0.95, 1 - Math.exp(-bar.elapsedSec / Math.max(0.5, bar.estimate)))
      )
      Behavior on width {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
      }

      // Subtle traveling shimmer sweep so slow operations read as alive.
      Rectangle {
        id: shimmer
        width: Math.max(Style.space(28), fill.width * 0.35)
        height: parent.height
        radius: height / 2
        color: bar.pal ? bar.pal.fgFill(0.35) : "transparent"
        x: -width
        SequentialAnimation on x {
          running: bar.active && bar.visible
          loops: Animation.Infinite
          NumberAnimation {
            from: -shimmer.width
            to: Math.max(bar.width, fill.width)
            duration: 1250
            easing.type: Easing.InOutSine
          }
          PauseAnimation { duration: 200 }
        }
      }
    }
  }

  Row {
    width: bar.width
    spacing: Style.space(6)
    visible: phaseText.text !== "" || timeText.text !== ""

    Text {
      id: phaseText
      width: parent.width - timeText.implicitWidth - (timeText.visible ? parent.spacing : 0)
      text: bar.label
      textFormat: Text.PlainText
      color: bar.pal ? bar.pal.dim : "gray"
      font.family: bar.pal ? bar.pal.fontFamily : ""
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }

    Text {
      id: timeText
      visible: text !== ""
      text: bar.progress >= 0
        ? Math.round(Math.min(1, bar.progress) * 100) + "%"
        : (bar.elapsedSec >= 2 ? Math.round(bar.elapsedSec) + "s" : "")
      textFormat: Text.PlainText
      color: bar.pal ? bar.pal.dim : "gray"
      font.family: bar.pal ? bar.pal.fontFamily : ""
      font.pixelSize: Style.font.caption
    }
  }
}

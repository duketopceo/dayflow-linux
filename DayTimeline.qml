import QtQuick
import qs.Commons

// Day view, macOS-Dayflow style: every span is a readable activity card
// pinned to a shared time gutter — never a colored sliver. Cards sit at
// their start-time offset and cascade downward when they'd overlap, so
// the title + time range is always visible. Hour ticks + a rail line run
// down the left gutter; a now-line marks the current time on today's
// view. Click selects; the caller renders the detail card.
Item {
  id: tl

  required property var pal
  property var spans: []
  property int selectedIndex: -1
  property bool showNow: false
  // "all" | "core" (productive) | "distract" | "idle"
  property string filter: "all"
  signal spanClicked(int index)

  // Minute-of-day + midnight-crossing rules live in SpanTime — shared
  // with WeekCalendar so both surfaces interpret spans identically.
  SpanTime { id: spanTime }

  function keep(s) {
    if (tl.filter === "core") return s.productive === true
    if (tl.filter === "distract") return s.productive === false && s.category !== "idle"
    if (tl.filter === "idle") return s.category === "idle"
    return true
  }

  // Layout: card height is duration-proportional with a readable floor;
  // y is the start-time offset unless it would overlap the previous
  // card, in which case it cascades. Recomputed when spans/filter/size
  // changes — implicitHeight tracks the last card's bottom.
  readonly property real pxPerMin: 1.0
  property var layout: []
  readonly property int cardMinH: Style.space(44)
  readonly property int gutterW: Style.space(46)

  // The gutter starts at the first recording of the day (floored to the
  // hour), not 00:00 — dead pre-dawn hours aren't mapped space.
  readonly property int viewStart: {
    var m = 1440
    var list = spans || []
    for (var i = 0; i < list.length; i++) {
      var s = spanTime.toMin(list[i], "start")
      if (s < m) m = s
    }
    return m >= 1440 ? 0 : Math.floor(m / 60) * 60
  }

  function relayout() {
    var out = []
    var anchors = []
    var bottom = -6
    var list = spans || []
    // Cascade must run oldest-first: `bottom` only clears cards that start
    // earlier. `spans` arrives newest-first — with that order the newest
    // card claims its late-time y and every earlier card is pushed below
    // it, leaving the whole top of the axis empty.
    // Filter before sorting and memoize start minutes — sorting on
    // spanTime.toMin() calls directly would allocate ~2 Date objects per compare.
    var order = []
    var sm = []
    for (var i = 0; i < list.length; i++) {
      if (!keep(list[i])) continue
      sm[i] = spanTime.toMin(list[i], "start")
      order.push(i)
    }
    order.sort(function(a, b) { return sm[a] - sm[b] })
    for (var k = 0; k < order.length; k++) {
      var i = order[k]
      var s = list[i]
      var startM = sm[i]
      var endM = Math.max(startM + 1, spanTime.endMin(s, startM))
      var h = Math.min(Math.max(cardMinH, (endM - startM) * pxPerMin), 24 * 60 * pxPerMin)
      var y = Math.max(topPad + (startM - viewStart) * pxPerMin, bottom + 6)
      out.push({ i: i, y: y, h: h })
      bottom = y + h
      // Anchors for the gutter's time→y map: the axis follows the cards,
      // so an hour label sits where that time actually lands after the
      // min-height inflation and cascade. Kept strictly increasing in
      // minutes (overlapping spans skip the anchor that would go back).
      if (!anchors.length || startM > anchors[anchors.length - 1].m)
        anchors.push({ m: startM, y: y })
      if (endM > anchors[anchors.length - 1].m)
        anchors.push({ m: endM, y: y + h })
    }
    timeAnchors = anchors
    layout = out
    // Hour labels, latest first so a compressed gap keeps the hour nearest
    // the card after it; any label closer than labelGap to a kept one is
    // dropped (the old fixed every-other-hour rule assumed a linear axis).
    var ticks = []
    if (out.length) {
      var lastM = anchors[anchors.length - 1].m
      var prevY = Infinity
      for (var hm = Math.floor(lastM / 60) * 60; hm >= viewStart; hm -= 60) {
        var ty = yAt(hm)
        if (prevY - ty < labelGap) continue
        ticks.push({ m: hm, y: ty })
        prevY = ty
      }
    }
    hourTicks = ticks
  }

  property var timeAnchors: []
  property var hourTicks: []
  readonly property int labelGap: Style.space(26)

  // Minute-of-day → y on the card layout: linear between anchors, plain
  // pxPerMin before the first card and after the last.
  function yAt(m) {
    var a = timeAnchors
    if (!a.length) return topPad + (m - viewStart) * pxPerMin
    if (m <= a[0].m) return a[0].y - (a[0].m - m) * pxPerMin
    for (var k = 1; k < a.length; k++) {
      if (m <= a[k].m) {
        var p = a[k - 1], q = a[k]
        return p.y + (q.y - p.y) * (m - p.m) / (q.m - p.m)
      }
    }
    var z = a[a.length - 1]
    return z.y + (m - z.m) * pxPerMin
  }

  readonly property int topPad: Style.space(8)

  onSpansChanged: relayout()
  onFilterChanged: relayout()
  Component.onCompleted: relayout()

  implicitWidth: 100
  implicitHeight: layout.length ? (layout[layout.length - 1].y + layout[layout.length - 1].h + Style.space(8))
                                : Style.space(40)
  clip: true

  function hhmm(m) {
    var h = Math.floor(m / 60), mm = m % 60
    return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm
  }

  // The rail — a continuous line the cards' start-dots sit on.
  Rectangle {
    x: tl.gutterW - Style.space(8)
    y: 0
    width: 1
    height: tl.height
    color: tl.pal ? tl.pal.fgFill(0.10) : Qt.rgba(1, 1, 1, 0.10)
  }

  // Hour labels + ticks in the gutter, placed through yAt() so they line
  // up with the cards rather than with a linear clock.
  Repeater {
    model: tl.hourTicks
    delegate: Item {
      required property var modelData
      width: tl.width
      height: 1
      y: modelData.y
      visible: y >= 0 && y < tl.height

      Rectangle {
        anchors.left: parent.left
        anchors.leftMargin: tl.gutterW - Style.space(8)
        width: Style.space(5)
        height: 1
        color: tl.pal ? tl.pal.fgFill(0.22) : Qt.rgba(1, 1, 1, 0.22)
      }
      Text {
        x: 0
        width: tl.gutterW - Style.space(11)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -0.5
        horizontalAlignment: Text.AlignRight
        text: tl.hhmm(modelData.m)
        textFormat: Text.PlainText
        color: tl.pal ? tl.pal.dim : "gray"
        font.family: tl.pal ? tl.pal.fontFamily : ""
        font.pixelSize: Style.font.caption
      }
    }
  }

  // Activity cards.
  Repeater {
    model: tl.layout
    delegate: Rectangle {
      id: card
      required property var modelData
      property var span: tl.spans[modelData.i]
      property bool sel: modelData.i === tl.selectedIndex
      property bool tallH: modelData.h >= Style.space(58)

      x: tl.gutterW
      y: modelData.y
      width: tl.width - tl.gutterW - Style.space(2)
      height: modelData.h
      radius: Style.cornerRadius
      color: tl.pal ? tl.pal.payloadFill(span.color, span.category, sel ? 0.30 : 0.14)
                    : Qt.rgba(1, 1, 1, 0.1)
      border.color: tl.pal
        ? (sel ? tl.pal.accentFill(0.9) : tl.pal.fgFill(0.10))
        : "transparent"
      border.width: sel ? 2 : 1
      clip: true

      // Category accent edge — the color identity, like macOS Dayflow's
      // icon chip.
      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Style.space(4)
        width: Style.space(4)
        radius: Style.space(2)
        color: tl.pal ? tl.pal.payloadColor(span.color, span.category) : "white"
      }

      // Start dot on the rail.
      Rectangle {
        x: -Style.space(5)
        y: Style.space(5)
        width: Style.space(5)
        height: width
        radius: width / 2
        color: tl.pal ? tl.pal.payloadColor(span.color, span.category) : "white"
      }

      Column {
        x: Style.space(14)
        y: Style.space(5)
        width: parent.width - Style.space(18)
        spacing: 0

        Text {
          width: parent.width
          text: span.title || ""
          textFormat: Text.PlainText
          color: tl.pal ? tl.pal.foreground : "white"
          font.family: tl.pal ? tl.pal.fontFamily : ""
          font.pixelSize: Style.font.caption
          font.bold: true
          elide: Text.ElideRight
          maximumLineCount: card.tallH ? 2 : 1
          wrapMode: card.tallH ? Text.WordWrap : Text.NoWrap
        }
        Text {
          width: parent.width
          text: span.start + " – " + span.end +
                (span.appName ? "  ·  " + span.appName : "") +
                (span.minutes ? "  ·  " + (tl.pal ? tl.pal.fmtDur(span.minutes) : span.minutes + "m") : "")
          textFormat: Text.PlainText
          color: tl.pal ? tl.pal.dim : "gray"
          font.family: tl.pal ? tl.pal.fontFamily : ""
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tl.spanClicked(modelData.i)
      }
    }
  }

  // Current-time line when viewing today.
  Rectangle {
    id: nowLine
    visible: tl.showNow
    // Assignable — the timer re-stamps it. Emitting nowMinChanged() on a
    // bound property only refreshes listeners with the stale value.
    property int nowMin: 0
    anchors.left: parent.left
    anchors.leftMargin: tl.gutterW - Style.space(10)
    anchors.right: parent.right
    // timeAnchors in the expression so the line re-maps on relayout.
    readonly property real mappedY: tl.timeAnchors, tl.yAt(nowMin)
    y: Math.min(tl.height - 1, Math.max(0, mappedY))
    height: 2
    color: tl.pal ? tl.pal.accentFill(0.95) : "white"
    opacity: nowMin >= tl.viewStart && mappedY <= tl.height ? 1 : 0
    Component.onCompleted: {
      var d = new Date()
      nowMin = d.getHours() * 60 + d.getMinutes()
    }
    Timer {
      interval: 30000
      running: tl.showNow
      repeat: true
      onTriggered: {
        var d = new Date()
        nowLine.nowMin = d.getHours() * 60 + d.getMinutes()
      }
    }
  }
}

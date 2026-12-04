import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Glyphs.js" as Glyphs

// Full-view body - the section rail, header and pane host shared by the
// plugin's FullView window and the desktop app shell. Each feature pane
// registers itself in `sections`. State stays on the panel root (`dayflow`),
// passed in by the owner.
Item {
  id: root

  property var dayflow: null
  // App-only preferences (AppPrefs); null in the plugin's Full view.
  property var appPrefs: null
  property string section: "today"
  property bool showSearchTrigger: false
  signal searchRequested()

  function sectionIcon(key) {
    if (key === "today") return Glyphs.today
    if (key === "week") return Glyphs.week
    if (key === "standup") return Glyphs.standup
    if (key === "ask") return Glyphs.ask
    if (key === "agents") return Glyphs.agentSession
    if (key === "timelapse") return Glyphs.timelapse
    if (key === "context") return Glyphs.context
    if (key === "settings") return Glyphs.settings
    return ""
  }

  // Rail model - later feature units append their pane entries here.
  // An entry with `tab` hosts a popup tab component (EmbeddedTab.qml) and
  // switches the panel to `panelTab` so it fetches its own data.
  property var sections: [
    { key: "today",     label: "Today" },
    { key: "week",      label: "Week" },
    { key: "timelapse", label: "Timelapse" },
    { key: "context",   label: "Context" },
    { key: "agents",    label: "Agents" }
  ]

  // Which popup tab component the pane host currently shows ("" for panes).
  readonly property string paneTab: paneLoader.item && paneLoader.item.tabSource !== undefined
    ? paneLoader.item.tabSource : ""

  function sectionEntry(key) {
    for (var i = 0; i < root.sections.length; i++)
      if (root.sections[i].key === key) return root.sections[i]
    return null
  }

  // Switches the visible section and runs its lazy first load. Used by the
  // rail and by the app shell's keyboard navigation.
  function selectSection(key) {
    if (!root.sectionEntry(key)) return
    if (root.dayflow) root.dayflow.uilog("fullview section " + key)
    root.section = key
    if (key === "timelapse" && root.tlFrames.length === 0 && !root.tlLoading)
      root.tlLoad()
    if (key === "agents" && root.agentBriefing === null && !root.agentsLoading)
      root.agentsLoad(false)
    // Lazy like the other sections: only WeekPane's tomorrow strip
    // consumes the forecast. Expire cached forecast when the local date changes.
    if (key === "week")
      root.ensureForecastFresh()
  }

  // ---- forecast ----
  property var forecast: null
  property string forecastDate: ""

  function localDateKey() {
    var d = new Date()
    var y = d.getFullYear()
    var m = ("0" + (d.getMonth() + 1)).slice(-2)
    var day = ("0" + d.getDate()).slice(-2)
    return y + "-" + m + "-" + day
  }

  function ensureForecastFresh() {
    var today = root.localDateKey()
    if (root.forecast !== null && root.forecastDate === today) return
    if (forecastProc.running) return
    forecastProc.requestedDate = today
    forecastProc.running = true
  }

  Process {
    id: forecastProc
    property string requestedDate: ""
    command: ["dayflow", "forecast", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          root.forecast = JSON.parse(text)
          root.forecastDate = forecastProc.requestedDate
        } catch (e) {
          root.forecast = null
          root.forecastDate = ""
        }
      }
    }
  }

  // Refresh the cached "Tomorrow" forecast across midnight while Week stays open.
  Timer {
    interval: 60000
    repeat: true
    running: root.section === "week"
    onTriggered: root.ensureForecastFresh()
  }

  // ---- agents pane state ----
  // The day's briefing payload from `dayflow briefing --json`:
  // {day, mode, recaps_enabled, workstreams[], sources[]} - null until the
  // first load so the pane can distinguish "not loaded" from "empty day".
  property var agentBriefing: null
  // Per-source scan status ({source, sessions, status, note?, drift?}) -
  // surfaced so an unavailable or drifted store doesn't read as a quiet day.
  property var agentSources: []
  // recaps_enabled from briefing --json. Defaults true so a pre-field binary
  // doesn't flash the opt-in hint; false only when the engine says so.
  property bool agentRecapsEnabled: true
  property bool agentsLoading: false
  property string agentsError: ""
  // Determinate progress + phase label - same contract the compact
  // panel's AgentBriefingLoader exposes (AgentsPane reads these).
  property real agentsProgress: -1
  property string agentsPhase: ""
  // Elapsed heartbeat + refresh ack - same semantics as the compact
  // panel's AgentBriefingLoader (AgentsPane reads these off the host).
  property int agentsElapsed: 0
  property bool agentsRefreshing: false

  function agentsLoad(refresh) {
    if (!root.dayflow) return
    root.dayflow.uilog("agents load " + root.dayflow.viewDateStr() + (refresh ? " (refresh)" : ""))
    root.agentsRun = root.agentsRun + 1
    root.agentsTimedOut = false
    root.agentsElapsed = 0
    root.agentsProgress = -1
    root.agentsPhase = ""
    if (refresh) root.agentsRefreshing = true
    var cmd = ["dayflow", "briefing", root.dayflow.viewDateStr(), "--json"]
    if (refresh) cmd.push("--refresh")
    agentsProc.command = cmd
    root.agentsLoading = true
    if (agentsProc.running) {
      if (refresh === true || root.agentsPending !== "refresh")
        root.agentsPending = refresh === true ? "refresh" : "load"
    } else {
      // Stamp the run on the process only at actual start - callbacks from a
      // still-terminating previous run then fail the runId check.
      agentsProc.runId = root.agentsRun
      agentsProc.running = true
    }
  }

  // Runs the pending reload/refresh recorded by agentsLoad when a process
  // was mid-flight. A queued refresh outranks a queued load.
  function agentsDrainPending() {
    var pending = root.agentsPending
    root.agentsPending = ""
    if (pending !== "") root.agentsLoad(pending === "refresh")
  }

  Process {
    id: agentsProc
    property int runId: 0
    command: ["dayflow", "briefing", "--json"]
    // Progress events stream on stderr - same parser as
    // AgentBriefingLoader.handleProgress (scan/decode/polish + tick creep).
    stderr: SplitParser {
      onRead: function(line) {
        if (agentsProc.runId !== root.agentsRun || root.agentsTimedOut) return
        var ev
        try {
          ev = JSON.parse(line)
        } catch (e) {
          return
        }
        if (!ev || typeof ev.phase !== "string") return
        var n = ev.n || 0
        var i = ev.i || 0
        if (ev.phase === "scan") {
          root.agentsPhase = "scanning " + (ev.source || "stores")
          var scanEnd = n > 0 ? 0.05 + 0.10 * ((i + 1) / n) : 0.05
          root.agentsProgress = ev.tick
            ? Math.min(Math.max(root.agentsProgress, 0.05) + 0.003, scanEnd)
            : (n > 0 ? 0.05 + 0.10 * (i / n) : 0.05)
        } else if (ev.phase === "decode") {
          root.agentsPhase = "reading session " + i + " of " + n
          var decEnd = n > 0 ? 0.15 + 0.60 * (i / n) : 0.15
          root.agentsProgress = ev.tick
            ? Math.min(Math.max(root.agentsProgress, 0.15) + 0.006, decEnd)
            : decEnd
        } else if (ev.phase === "polish") {
          root.agentsPhase = "writing briefing"
          root.agentsProgress = ev.tick
            ? Math.min(Math.max(root.agentsProgress, 0.8) + 0.005, 0.97)
            : Math.max(root.agentsProgress, 0.8)
        }
      }
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // Stale callbacks from a previous process (or a watchdog-killed run)
        // carry old results - ignore them so a fresh run's state and the
        // timeout message survive. (streamFinished can fire on exit.)
        if (agentsProc.runId !== root.agentsRun || root.agentsTimedOut) return
        root.agentsLoading = false
        // Any current-run settle resolves the press - same wedge fix as
        // the popup loader (a drained plain load must clear the ack).
        if (root.agentsPending !== "refresh") root.agentsRefreshing = false
        try {
          var d = JSON.parse(text)
          // Day changed mid-run - this payload is for the old day; the
          // queued reload (drained on exit) owns state now.
          if (root.dayflow && d.day !== root.dayflow.viewDateStr()) return
          root.agentBriefing = d
          root.agentSources = d.sources || []
          root.agentRecapsEnabled = d.recaps_enabled !== false
          root.agentsError = ""
        } catch (e) {
          root.agentBriefing = null
          root.agentSources = []
          root.agentsError = "could not load agent briefing"
        }
      }
    }
    onExited: function(exitCode) {
      if (agentsProc.runId !== root.agentsRun) {
        // A previous process's exit - never touch the new run's state, but
        // still service the queued reload it was waiting on.
        Qt.callLater(root.agentsDrainPending)
        return
      }
      root.agentsLoading = false
      if (root.agentsPending !== "refresh") root.agentsRefreshing = false
      if (exitCode !== 0 && !root.agentsTimedOut) {
        root.agentBriefing = null
        root.agentSources = []
        root.agentsError = "agent briefing failed"
      }
      // Defer the drain until every callback for this dead run has fired -
      // restarting here would restamp runId and let the old run's remaining
      // callbacks (exited/runningChanged/streamFinished) misattribute to it.
      Qt.callLater(root.agentsDrainPending)
    }
    // FailedToStart emits neither exited nor streamFinished - clear the
    // flag and drain the queue so the bar never sticks.
    onRunningChanged: {
      if (!agentsProc.running) root.agentsSettleStopped()
    }
  }

  function agentsSettleStopped() {
    if (agentsProc.runId !== root.agentsRun) {
      Qt.callLater(root.agentsDrainPending)
      return
    }
    root.agentsLoading = false
    if (root.agentsPending !== "refresh") root.agentsRefreshing = false
    // If neither exited nor streamFinished ran (FailedToStart - e.g.
    // dayflow missing from PATH), no callback sets an error: check
    // after they settle so the pane reports failure, not blank.
    Qt.callLater(function() {
      if (agentsProc.runId === root.agentsRun && !agentsProc.running
          && root.agentBriefing === null && root.agentsError === ""
          && root.agentsPending === "")
        root.agentsError = "agent briefing failed"
    })
    Qt.callLater(root.agentsDrainPending)
  }

  // In the standalone Qt6 host, Process emits failedToStart when QProcess fails
  // before entering Running (where runningChanged does not fire). Ignore unknown
  // signal when hosted under Quickshell.Io.Process.
  Connections {
    target: agentsProc
    ignoreUnknownSignals: true
    function onFailedToStart() { root.agentsSettleStopped() }
  }

  // Watchdog: the engine bounds recap generation internally (~45s), but a
  // wedged provider or hung scan could still outlive it - kill the process
  // and surface the metadata-only state rather than spinning forever.
  // agentsPending is cleared BEFORE stopping so onRunningChanged doesn't
  // see a queued reload and restart the proc it just killed; agentsTimedOut
  // makes onExited keep the timeout message instead of overwriting it.
  Timer {
    id: agentsWatchdog
    interval: 300000
    running: agentsProc.running
    repeat: false
    onTriggered: {
      if (root.dayflow) root.dayflow.uilog("agents watchdog: killing hung agentsProc")
      root.agentsPending = ""
      root.agentsTimedOut = true
      agentsProc.running = false
      root.agentsLoading = false
      // agentsPending was just cleared - unconditional ack clear.
      root.agentsRefreshing = false
      root.agentBriefing = null
      root.agentSources = []
      root.agentsError = "agent briefing timed out"
    }
  }

  // Elapsed heartbeat - ticks only while a run is live so a minutes-long
  // decode shows "Ns elapsed" instead of a parked bar.
  Timer {
    interval: 1000
    repeat: true
    running: root.agentsLoading
    onTriggered: root.agentsElapsed += 1
  }

  // ---- context-shift graph ----
  // Bipartite flow: same categories on both columns, links sized by minutes.
  function ctxNodes() {
    if (!root.dayflow) return { names: [], mins: {}, total: 0 }
    var links = root.dayflow.weeklyPayload.context_shifts || []
    var agg = {}
    var order = []
    for (var i = 0; i < links.length; i++) {
      var l = links[i]
      for (var s = 0; s < 2; s++) {
        var name = s === 0 ? l.source : l.target
        if (name === "" || name === undefined) continue
        if (agg[name] === undefined) { agg[name] = 0; order.push(name) }
        agg[name] += Number(l.minutes) || 0
      }
    }
    order.sort(function(a, b) { return agg[b] - agg[a] })
    var total = 0
    for (var n = 0; n < order.length; n++) total += agg[order[n]]
    return { names: order, mins: agg, total: total }
  }

  // ---- timelapse state ----
  property var tlFrames: []
  property int tlIndex: 0
  property bool tlPlaying: false
  property bool tlLoading: false
  property string tlError: ""

  property bool tlPending: false
  property int tlRun: 0
  property string agentsPending: ""
  property bool agentsTimedOut: false
  property int agentsRun: 0

  function tlLoad() {
    if (!root.dayflow) return
    root.dayflow.uilog("timelapse load " + root.dayflow.viewDateStr())
    root.tlRun = root.tlRun + 1
    root.tlLoading = true
    root.tlPlaying = false
    // command changes on a running Process only affect the next start -
    // queue a rerun so the requested day isn't dropped mid-flight.
    if (framesProc.running) {
      root.tlPending = true
    } else {
      framesProc.runId = root.tlRun
      framesProc.command = ["dayflow", "frames", root.dayflow.viewDateStr(), "--json"]
      framesProc.running = true
    }
  }

  function tlSeek(i) {
    if (root.tlFrames.length === 0) return
    root.tlIndex = Math.max(0, Math.min(root.tlFrames.length - 1, i))
  }

  Process {
    id: framesProc
    property int runId: 0
    command: ["dayflow", "frames", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (framesProc.runId !== root.tlRun) return
        root.tlLoading = false
        try {
          var d = JSON.parse(text)
          var list = (d.frames || []).filter(function(f) { return f.exists })
          root.tlFrames = list
          root.tlIndex = 0
          root.tlError = ""
        } catch (e) {
          root.tlFrames = []
          root.tlError = "could not load frames"
        }
      }
    }
    onExited: function(exitCode) {
      if (framesProc.runId === root.tlRun) {
        root.tlLoading = false
        if (exitCode !== 0) {
          root.tlFrames = []
          root.tlError = "frames listing failed"
        }
      }
      if (root.tlPending) {
        root.tlPending = false
        root.tlLoad()
      }
    }
    onRunningChanged: {
      if (!framesProc.running) {
        if (framesProc.runId === root.tlRun) root.tlLoading = false
        if (root.tlPending) {
          root.tlPending = false
          root.tlLoad()
        }
      }
    }
  }

  Process {
    id: playbackProc
    property string pendingArg: "status"
    command: ["dayflow", "playback", pendingArg]
    onExited: function(exitCode) {
      if (root.dayflow) {
        root.dayflow.notice = exitCode === 0
          ? "playback " + playbackProc.pendingArg
          : "playback toggle failed"
      }
      if (exitCode === 0) {
        playbackStatusProc.running = true
        root.tlLoad()
      }
    }
  }

  // Called by TimelapsePane's enable button.
  function enablePlayback() {
    if (root.dayflow) root.dayflow.uilog("playback enable")
    playbackProc.pendingArg = "on"
    playbackProc.running = true
  }

  Timer {
    interval: 250
    repeat: true
    running: root.tlPlaying && root.section === "timelapse" && root.tlFrames.length > 1
    onTriggered: {
      if (root.tlIndex >= root.tlFrames.length - 1) {
        root.tlPlaying = false
      } else {
        root.tlIndex++
      }
    }
  }

  implicitWidth: 1100
  implicitHeight: 720
  readonly property bool compactLayout: width < Style.space(980) || height < Style.space(640)
  readonly property int railWidth: Style.space(compactLayout ? 136 : 170)
  readonly property int headerHeight: Style.space(compactLayout ? 46 : 52)

  // dayflow is assigned by the panel's Loader.onLoaded AFTER this component's
  // onCompleted - trigger the initial loads on assignment instead.
  onDayflowChanged: {
    if (root.dayflow) {
      root.dayflow.loadTimeline()
      root.dayflow.refreshForTab("today")
    }
  }

  Component.onCompleted: {
    playbackStatusProc.running = true
  }

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: root.dayflow ? root.dayflow.fgFill(0.03) : "transparent"
    border.color: root.dayflow ? root.dayflow.fgFill(0.10) : "transparent"
    clip: true

    Row {
      anchors.fill: parent

      // ---- section rail ----
      Rectangle {
        width: root.railWidth
        height: parent.height
        color: root.dayflow ? root.dayflow.fgFill(0.04) : "transparent"
        border.color: root.dayflow ? root.dayflow.fgFill(0.08) : "transparent"

        Column {
          anchors.fill: parent
          anchors.margins: Style.space(compactLayout ? 10 : 12)
          spacing: Style.space(4)

          Row {
            width: parent.width
            spacing: Style.space(6)
            bottomPadding: Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: Glyphs.recording
              textFormat: Text.PlainText
              color: root.dayflow
                ? (root.dayflow.paused ? root.dayflow.dim : Commons.Color.accent)
                : "white"
              font.family: root.dayflow ? root.dayflow.fontFamily : ""
              font.pixelSize: Style.font.subtitle
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "Dayflow"
              textFormat: Text.PlainText
              color: root.dayflow ? root.dayflow.foreground : "white"
              font.family: root.dayflow ? root.dayflow.fontFamily : ""
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
          }

          // Quick search trigger pill (desktop app wires Ctrl+K here).
          Rectangle {
            visible: root.showSearchTrigger
            width: parent.width
            height: Style.space(30)
            radius: Style.cornerRadius
            color: searchBtnMa.containsMouse
              ? (root.dayflow ? root.dayflow.fgFill(0.09) : "transparent")
              : (root.dayflow ? root.dayflow.fgFill(0.04) : "transparent")
            border.color: searchBtnMa.containsMouse
              ? (root.dayflow ? root.dayflow.accentFill(0.45) : "transparent")
              : (root.dayflow ? root.dayflow.fgFill(0.11) : "transparent")
            scale: searchBtnMa.pressed ? 0.97 : 1.0
            Behavior on scale { SpringAnimation { spring: 16; damping: 0.72; epsilon: 0.005 } }

            Row {
              anchors.fill: parent
              anchors.leftMargin: Style.space(9)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Glyphs.magnify
                textFormat: Text.PlainText
                color: root.dayflow ? root.dayflow.dim : "gray"
                font.family: root.dayflow ? root.dayflow.fontFamily : ""
                font.pixelSize: Style.font.caption
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(48)
                text: "Search"
                textFormat: Text.PlainText
                color: root.dayflow ? root.dayflow.dim : "gray"
                font.family: root.dayflow ? root.dayflow.fontFamily : ""
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "^K"
                textFormat: Text.PlainText
                color: root.dayflow ? root.dayflow.dim : "gray"
                opacity: 0.75
                font.family: root.dayflow ? root.dayflow.fontFamily : ""
                font.pixelSize: Style.font.caption
              }
            }

            MouseArea {
              id: searchBtnMa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.searchRequested()
            }
          }

          Item { visible: root.showSearchTrigger; width: 1; height: Style.space(4) }

          Repeater {
            model: root.sections

            delegate: Rectangle {
              required property var modelData
              required property int index
              readonly property bool active: root.section === modelData.key
              width: parent.width
              height: Style.space(32)
              radius: Style.cornerRadius
              color: active
                ? (root.dayflow ? root.dayflow.accentFill(0.15) : "transparent")
                : (railMouse.containsMouse
                    ? (root.dayflow ? root.dayflow.fgFill(0.07) : "transparent")
                    : "transparent")
              border.color: active
                ? (root.dayflow ? root.dayflow.accentFill(0.38) : "transparent")
                : "transparent"
              scale: railMouse.pressed ? 0.97 : 1.0
              Behavior on scale { SpringAnimation { spring: 16; damping: 0.72; epsilon: 0.005 } }

              // Active accent indicator bar.
              Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(3)
                width: Style.space(3)
                height: active ? Style.space(16) : 0
                radius: width / 2
                color: Commons.Color.accent
                opacity: active ? 1 : 0
                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
              }

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(11)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(8)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.sectionIcon(modelData.key)
                  textFormat: Text.PlainText
                  color: active
                    ? Commons.Color.accent
                    : (railMouse.containsMouse
                        ? (root.dayflow ? root.dayflow.foreground : "white")
                        : (root.dayflow ? root.dayflow.dim : "gray"))
                  font.family: root.dayflow ? root.dayflow.fontFamily : ""
                  font.pixelSize: Style.font.body
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - Style.space(34)
                  text: modelData.label
                  textFormat: Text.PlainText
                  color: active || railMouse.containsMouse
                    ? (root.dayflow ? root.dayflow.foreground : "white")
                    : (root.dayflow ? root.dayflow.dim : "gray")
                  font.bold: active
                  font.family: root.dayflow ? root.dayflow.fontFamily : ""
                  font.pixelSize: Style.font.body
                  elide: Text.ElideRight
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: active || railMouse.containsMouse
                  text: String(index + 1)
                  textFormat: Text.PlainText
                  color: root.dayflow ? root.dayflow.dim : "gray"
                  opacity: 0.65
                  font.family: root.dayflow ? root.dayflow.fontFamily : ""
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                id: railMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.selectSection(modelData.key)
              }
            }
          }

          Item { width: 1; height: Style.space(8) }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            visible: root.dayflow !== null
            text: root.dayflow
              ? root.dayflow.framesToday + " frames today · " +
                root.dayflow.blocksPending + " pending"
              : ""
            color: root.dayflow ? root.dayflow.dim : "gray"
            font.family: root.dayflow ? root.dayflow.fontFamily : ""
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }

      // ---- main area ----
      Column {
        width: parent.width - root.railWidth
        height: parent.height

        // header
        Item {
          width: parent.width
          height: root.headerHeight

          Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(16)
            text: {
              for (var i = 0; i < root.sections.length; i++)
                if (root.sections[i].key === root.section) return root.sections[i].label
              return ""
            }
            color: root.dayflow ? root.dayflow.foreground : "white"
            font.family: root.dayflow ? root.dayflow.fontFamily : ""
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Style.space(16)
            visible: root.dayflow !== null && root.dayflow.dateLabel !== ""
            text: root.dayflow ? root.dayflow.dateLabel : ""
            color: root.dayflow ? root.dayflow.dim : "gray"
            font.family: root.dayflow ? root.dayflow.fontFamily : ""
            font.pixelSize: Style.font.caption
          }
        }

        // Panes live in their own files and only exist while dayflow is set,
        // so a pane can rely on host.dayflow being non-null.
        Loader {
          width: parent.width
          height: parent.height - root.headerHeight
          active: root.dayflow !== null
          id: paneLoader
          readonly property var entry: root.sectionEntry(root.section)
          source: entry && entry.tab ? "EmbeddedTab.qml"
            : root.section === "week" ? "WeekPane.qml"
            : root.section === "timelapse" ? "TimelapsePane.qml"
            : root.section === "context" ? "ContextPane.qml"
            : root.section === "agents" ? "AgentsPane.qml"
            : "TodayPane.qml"
          onLoaded: {
            item.host = root
            paneFade.restart()
          }
        }

        NumberAnimation {
          id: paneFade
          target: paneLoader
          property: "opacity"
          from: 0.72
          to: 1.0
          duration: 140
          easing.type: Easing.OutCubic
        }

        // Standup, Ask and Settings all load EmbeddedTab.qml, so the Loader's
        // source does not change between them: keep the tab and panel tab
        // bound to the current entry instead of setting them once on load.
        Binding {
          target: paneLoader.item
          property: "tabSource"
          value: paneLoader.entry && paneLoader.entry.tab ? paneLoader.entry.tab : ""
          when: paneLoader.item !== null && paneLoader.item.tabSource !== undefined
        }
        Binding {
          target: paneLoader.item
          property: "panelTab"
          value: paneLoader.entry && paneLoader.entry.panelTab ? paneLoader.entry.panelTab : ""
          when: paneLoader.item !== null && paneLoader.item.panelTab !== undefined
        }
      }
    }
  }

  // Day changes invalidate loaded day-scoped data and reload visible panes.
  Connections {
    target: root.dayflow
    function onDayOffsetChanged() {
      root.tlRun = root.tlRun + 1
      root.tlFrames = []
      root.tlIndex = 0
      root.tlPlaying = false
      root.agentBriefing = null
      root.agentSources = []
      root.agentsError = ""
      // Invalidate any in-flight briefing run - its payload is for the old
      // day. Queue a reload so fresh data is ready whichever section the
      // user lands on; the run's exit drains this.
      if (root.agentsLoading) {
        root.agentsRun = root.agentsRun + 1
        if (root.agentsPending !== "refresh") {
          root.agentsPending = "load"
          root.agentsRefreshing = false
        }
      }
      if (root.section === "timelapse") root.tlLoad()
      if (root.section === "agents") root.agentsLoad(false)
    }
  }

  // playback on/off state for the pane gate
  property bool tlPlaybackOn: false

  Process {
    id: playbackStatusProc
    command: ["dayflow", "playback", "status", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.tlPlaybackOn = d.enabled === true
        } catch (e) {}
      }
    }
  }
}

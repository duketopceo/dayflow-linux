import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui
import "Glyphs.js" as Glyphs

BarWidget {
  id: root
  moduleName: "io.github.duketopceo.dayflow"

  property bool paused: false
  property string captureState: ""
  property int blocksDone: 0
  property int framesToday: 0
  property bool available: false
  readonly property bool stalled: available && !paused && captureState === "down"

  readonly property bool opened: panelLoader.item
    ? panelLoader.item.opened === true
    : false
  readonly property bool popoutSwitchClosing: panelLoader.item
    ? panelLoader.item.popoutSwitchClosing === true
    : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
    panelLoader.item.df = tokens
    panelLoader.item.appInstalled = Qt.binding(function() { return appLauncher.installed })
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function applyStatus(raw) {
    try {
      var s = JSON.parse(raw)
      root.paused = s.paused === true
      root.captureState = String(s.capture_state || (root.paused ? "paused" : "recording"))
      root.blocksDone = Number(s.blocks_done || 0)
      root.framesToday = Number(s.frames_today || 0)
      root.available = true
    } catch (e) {
      root.available = false
      root.captureState = ""
    }
  }

  // Always render — a missing engine is exactly when the panel's install
  // surface needs to be reachable. Unavailable state shows a dimmed icon.
  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The desktop app is the main surface; the bar assists. With the app
  // installed, left-click opens it and the popup stays one middle-click away.
  AppLauncher { id: appLauncher }

  // Single Tokens instance for the whole plugin (KTD3) — panes reach it
  // as dayflow.df after injectPanel hands it down.
  Tokens { id: tokens }

  onBarChanged: injectPanel()

  Process {
    id: statusProc
    property bool didStart: false
    command: ["dayflow", "status", "--json"]
    onStarted: statusProc.didStart = true
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.available = false
    }
    // FailedToStart (binary absent) emits neither exited nor
    // streamFinished — the widget must still render so the panel's
    // install surface is reachable.
    onRunningChanged: {
      if (!statusProc.running && !statusProc.didStart) root.available = false
      if (!statusProc.running) statusProc.didStart = false
    }
  }

  Timer {
    interval: 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  // The floating full view lives here, not inside the popup PanelWindow —
  // a window created inside the popup is transient-parented to it and gets
  // unmapped the moment the popup auto-dismisses.
  Loader {
    id: fullViewLoader
    active: panelLoader.item && panelLoader.item.fullViewOpen === true && !appLauncher.installed
    source: Qt.resolvedUrl("FullView.qml")
    onLoaded: item.dayflow = panelLoader.item
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: !root.available
      ? Glyphs.missing
      : (root.stalled
          ? Glyphs.stalled
          : (root.paused ? Glyphs.paused : Glyphs.recording))
    opacity: !root.available ? 0.45 : (root.paused ? 0.65 : 1)
    tooltipText: !root.available
      ? "Dayflow engine not installed - click to set it up"
      : (root.stalled
          ? "Dayflow capture stalled (" + root.blocksDone + " blocks today) - click to inspect"
          : (appLauncher.installed
            ? (root.paused
              ? "Dayflow paused · " + root.blocksDone + " blocks today · click for quick panel, right-click to open app"
              : "Dayflow recording · " + root.blocksDone + " blocks · " + root.framesToday + " frames · click for quick panel, right-click to open app")
            : (root.paused
              ? "Dayflow paused · " + root.blocksDone + " blocks today · click for timeline, right-click to resume"
              : "Dayflow recording · " + root.blocksDone + " blocks · " + root.framesToday + " frames · click for timeline, right-click to pause")))
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) {
        // Touchpad-friendly: left-click always toggles the quick panel (with
        // one-click Open app and Pause inside); right-click opens the app.
        root.toggle()
      } else if (buttonCode === Qt.RightButton) {
        if (appLauncher.installed && root.available) {
          appLauncher.launch()
        } else if (root.available && !toggleProc.running) {
          toggleProc.command = ["dayflow", root.paused ? "resume" : "pause"]
          toggleProc.running = true
        }
      } else if (buttonCode === Qt.MiddleButton) {
        if (root.available && !toggleProc.running) {
          toggleProc.command = ["dayflow", root.paused ? "resume" : "pause"]
          toggleProc.running = true
        }
      }
    }
  }

  Process {
    id: toggleProc
    command: ["dayflow", "pause"]
    onExited: Qt.callLater(root.refresh)
  }

  Connections {
    target: panelLoader.item
    ignoreUnknownSignals: true
    function onStatusChanged() { root.refresh() }
    // "Full view" in the popup means "open the app" when it is installed.
    function onFullViewOpenChanged() {
      if (panelLoader.item.fullViewOpen === true && appLauncher.installed) {
        appLauncher.launch()
        panelLoader.item.fullViewOpen = false
      }
    }
  }
}

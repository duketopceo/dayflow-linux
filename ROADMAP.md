# Dayflow for Linux — Roadmap

A private, automatic work journal for Linux (Omarchy/Hyprland, wlroots, and
GNOME/KDE via portal/PipeWire). Port of [Dayflow](https://www.dayflow.so/)
(macOS). Current release: **v1.6.0** (tagged; `master` is ahead with the
standalone desktop app + bar-assist stack).

Last updated: 2026-12-04.

## Shipped — Since v1.6.0 (on `master`)

- **Service + desktop app + bar assist (#80, #82 incl. #81, #83, #84, #85, #86):**
  Dayflow is now three parts: the headless Go engine + systemd user units, the
  standalone Qt6/QML desktop app (`dayflow-ui`), and the Omarchy bar plugin as
  an assistant (status, quick actions, launch/raise the app when installed).
  Includes the section rail (Today, Week, Standup, Ask, Agents, Replay, Context,
  Settings), live day keyboard navigation, service status strip and
  [service contract](docs/service-contract.md), first-run onboarding overlay +
  autostart preference, Ctrl+K search overlay, desktop launcher/icon, and
  `scripts/install-app.sh`.
- **Capture portability seams (#66, #69):** capture backend seam + PipeWire
  portal capture helper for non-wlroots Wayland sessions.
- **Ribbon Log UI foundations (#71, #72, #75, #76):** deterministic fixture day
  (`dayflow dev seed-day`), offscreen preview harness + lint gate (U1), token
  layer + Nerd Font glyph set + OKLCH/WCAG contrast theme math + engine
  `color_role` contract (U2).
- **Omarchy 4.5 / Qt 6.12 compatibility & CI (#78, #79, #87):** `Commons.Color`
  singleton fixes, `PlainText` on bound `Text` elements, and reusable Omarchy
  marketplace manifest validation workflow.

## Shipped — v1.6.0 (tagged)

- 10s capture → dedupe → 15-min vision-model summaries (OpenRouter, ~$0.09/M tokens), local-first storage.
- Jev classification for category + productive flag; opt-in agent-session recaps (Claude Code, Codex, OpenCode, Devin, Cursor).
- Multi-provider routing: OpenRouter / custom / local / MCP / CLI providers (`kind: "cli"` shells out to subscription-auth agent CLIs).
- OpenRouter app attribution (`HTTP-Referer` + `X-Title`) on every call, including model listing (#46).
- macOS-parity v1.3; v1.4 facelift; completion program (focus capture, notifications, FTS5 search, usage stats, drift-watch) merged.
- Omarchy marketplace listing (`io.github.duketopceo.dayflow`) with automated install: `scripts/install.sh` pins the engine binary to the plugin's manifest version, verifies SHA256SUMS before placing it in `~/.local/bin`, and enables the systemd user units; the widget surfaces a one-click install when the binary is missing.
- Agents pane (FullView) with per-source drift/unavailable status (#42).
- Agents briefing watchdog raised 75s→300s (#43).
- Complete local agent-chat indexing: FTS5 over all five harnesses, bounded retrieval feeding `ask`/chat; runaway safeguards.
- Keyring-outage hardening: pre-flight key check + auto-heal (#41).
- Opt-in knowledge-brain sync (`dayflow sync`, #45, #48) with `http`/`ssh` transport and content-hash dedup.
- Batch agent recaps (`agent_recap_batch`) + per-call-site model routing (#50).

## Next

Program plan: [Dayflow for Linux Program Roadmap](docs/plans/2026-10-05-1200-feat-dayflow-program-roadmap-plan.md) sequences cross-workstream units (U1–U24). Child UI plan: [Ribbon Log UI Plan](docs/plans/2026-10-02-2315-feat-ribbon-log-ui-redesign-plan.md). Standalone packaging plan: [Standalone Desktop App Plan](docs/plans/2026-10-06-001-feat-standalone-desktop-app-plan.md).

1. **Standalone packaging & release (v1.7.0):** Ubuntu snap/`.deb` and Fedora `.rpm` packaging + fleet verification from the standalone plan; cut the next release tag once packaging is verified.
2. **Ribbon Log UI completion (P0 U3–U6 + remaining P1/P2):** purge remaining literal colors, bar stall/paused states, app mark, notifications, and TUI ribbon. (Desktop app shell, Ctrl+K search, onboarding overlay, and bar-assist landed via #80–#86.)
3. **Engine, Privacy & CI hardening (Program U4–U10, U15–U18):**
   - `PRIVACY.md` copy parity for the agent completions journal (U8) and MCP/TUI parity for `completions` (U9).
   - Zero-egress automated test for fully local configs (U7) and `scripts/perf.sh` RAM/CPU budget check (U17/U18).
   - CI coverage for `tests/ui/` and contributor PR template (U5/U15/U21).
4. **Local vision evaluation (#88):** benchmark Xiaomi-Lens-0 (4B vision) for local summarization.
5. **Later / open issues:** per-agent-conversation playback ranges (U22), #2 morning/evening reflections UI, #3 summary quality ratings, #4 streaming chat. Windows capture adapter research remains parked until asked.

Resolved dead-ends: Flow parity (upstream Flow is a hosted waitlist product, nothing local to port); Fable integration (declined); Pulse dashboard (#58 reverted in #60, #59 closed as superseded).

## Principles

Local-first by default; everything that leaves the machine is opt-in and
configurable. No silent transcript egress. No personal infrastructure in
source — endpoints, hosts, and secret references are user config. Port, not
clone: upstream (Jerry, dayflow.so) owns the brand and the product direction;
this repo is the Linux distribution lane.

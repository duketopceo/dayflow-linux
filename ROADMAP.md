# Dayflow for Linux — Roadmap

A private, automatic work journal for Linux (Omarchy/Hyprland, wlroots, and
GNOME/KDE via portal/PipeWire). Port of [Dayflow](https://www.dayflow.so/)
(macOS). Current release: **v1.6.0** (tagged; `master` is ahead with the
standalone desktop app + bar-assist stack).

Last updated: 2026-12-19.

## Shipped — Since v1.6.0 (on `master`)

- [x] **Service + desktop app + bar assist (#80, #82 incl. #81, #83, #84, #85, #86):** Dayflow is now three parts: the headless Go engine + systemd user units, the standalone Qt6/QML desktop app (`dayflow-ui`), and the Omarchy bar plugin as an assistant (status, quick actions, launch/raise the app when installed). Includes the section rail (Today, Week, Standup, Ask, Agents, Replay, Context, Settings), live day keyboard navigation, service status strip and [service contract](docs/service-contract.md), first-run onboarding overlay + autostart preference, Ctrl+K search overlay, desktop launcher/icon, and `scripts/install-app.sh`.
- [x] **Modern UI/UX polish (#90):** live theming, icons, tactile motion, and loading shimmer.
- [x] **Capture portability seams (#66, #69):** capture backend seam + X11 fallback for standalone sessions and PipeWire portal capture helper for non-wlroots Wayland sessions.
- [x] **Devin session scan index fix (#70):** devin session scan rides `session_id` index instead of a full table scan.
- [x] **Legacy OpenRouter key fallback (#67):** fall back to legacy `openrouter_api_key` in `resolveProviderKey`.
- [x] **Ribbon Log UI foundations (#71, #72, #73, #74, #75, #76):** deterministic fixture day (`dayflow dev seed-day`), offscreen preview harness + lint gate (U1), token layer + Nerd Font glyph set + OKLCH/WCAG contrast theme math + engine `color_role` contract (U2), `dayflow-ui` Qt6 host + Quickshell shims + tray, theme-token Context labels and install error, Today/Week surface consolidation, and round-2 review fixes (refresh wedge, midnight spans, scoped pending jump).
- [x] **Omarchy 4.5 / Qt 6.12 compatibility & CI (#78, #79, #87):** `Commons.Color` singleton fixes, `PlainText` on bound `Text` elements, and reusable Omarchy marketplace manifest validation workflow.
- [x] **Roadmap refresh & keyring test isolation (#89):** refreshed `ROADMAP.md` and isolated `prefs.sh` from host keyring.

## Shipped — v1.6.0 (tagged)

- [x] 10s capture -> dedupe -> 15-min vision-model summaries (OpenRouter, ~$0.09/M tokens), local-first storage.
- [x] Jev classification for category + productive flag; opt-in agent-session recaps (Claude Code, Codex, OpenCode, Devin, Cursor).
- [x] Multi-provider routing: OpenRouter / custom / local / MCP / CLI providers (`kind: "cli"` shells out to subscription-auth agent CLIs).
- [x] OpenRouter app attribution (`HTTP-Referer` + `X-Title`) on every call, including model listing (#46).
- [x] macOS-parity v1.3; v1.4 facelift; completion program (focus capture, notifications, FTS5 search, usage stats, drift-watch) merged.
- [x] Omarchy marketplace listing (`io.github.duketopceo.dayflow`) with automated install: `scripts/install.sh` pins the engine binary to the plugin's manifest version, verifies SHA256SUMS before placing it in `~/.local/bin`, and enables the systemd user units; the widget surfaces a one-click install when the binary is missing.
- [x] Agents pane (FullView) with per-source drift/unavailable status (#42).
- [x] Agents briefing watchdog raised 75s -> 300s (#43).
- [x] Complete local agent-chat indexing: FTS5 over all five harnesses, bounded retrieval feeding `ask`/chat; runaway safeguards.
- [x] Keyring-outage hardening: pre-flight key check + auto-heal (#41).
- [x] Opt-in knowledge-brain sync (`dayflow sync`, #45, #48) with `http`/`ssh` transport and content-hash dedup.
- [x] Batch agent recaps (`agent_recap_batch`) + per-call-site model routing (#50).
- [x] Program roadmap plan documented (#62) and classic `91ee9fe` QML baseline restored for v1.6.0 (#63, #65).

## Next

Program plan: [Dayflow for Linux Program Roadmap](docs/plans/2026-10-05-1200-feat-dayflow-program-roadmap-plan.md) sequences cross-workstream units (U1-U24). Child UI plan: [Ribbon Log UI Plan](docs/plans/2026-10-02-2315-feat-ribbon-log-ui-redesign-plan.md). Standalone packaging plan: [Standalone Desktop App Plan](docs/plans/2026-10-06-001-feat-standalone-desktop-app-plan.md).

- [ ] **Standalone packaging & release (v1.7.0):** Ubuntu snap/`.deb` and Fedora `.rpm` packaging + fleet verification from the standalone plan; cut the next release tag once packaging is verified.
- [ ] **Ribbon Log UI completion (P0 U3-U6 + remaining P1/P2):** purge remaining literal colors, bar stall/paused states, app mark, notifications, and TUI ribbon. (Desktop app shell, Ctrl+K search, onboarding overlay, and bar-assist landed via #80-#86.)
- [ ] **No-key CLI providers (PR #91):** Claude Code and Codex CLIs as no-key providers (open PR).
- [ ] **Readable week grid and day timeline on busy days (PR #93):** legibility fixes for busy days (open PR).
- [ ] **Engine, Privacy & CI hardening (Program U4-U10, U15-U18) — `PRIVACY.md` & MCP/TUI parity (U8/U9):** `PRIVACY.md` copy parity for the agent completions journal (U8) and MCP/TUI parity for `completions` (U9).
- [ ] **Engine, Privacy & CI hardening — Zero-egress & perf budget (U7/U17/U18):** zero-egress automated test for fully local configs (U7) and `scripts/perf.sh` RAM/CPU budget check (U17/U18).
- [ ] **Engine, Privacy & CI hardening — CI & contributor template (U5/U15/U21):** CI coverage for `tests/ui/` and contributor PR template.
- [ ] **Local vision evaluation (#88):** benchmark Xiaomi-Lens-0 (4B vision) for local summarization.
- [ ] **Per-agent-conversation playback ranges (U22):** upstream `AgentPlaybackView` parity.
- [ ] **Morning/evening reflections UI (#2):** journal beta reflections UI.
- [ ] **Summary quality ratings (#3):** user rating feedback on generated summaries.
- [ ] **Streaming chat in panel (#4):** streaming responses in the panel chat.
- [ ] **Windows capture adapter research (U24):** parked until asked.

## Resolved Dead-Ends

| Item | Status | Notes |
| --- | --- | --- |
| Flow parity | Superseded | Upstream Flow is a hosted waitlist product; nothing local to port. |
| Fable integration | Declined | Not pursued. |
| Pulse dashboard | Reverted | PR #58 reverted in #60; PR #59 closed as superseded. |

## Principles

Local-first by default; everything that leaves the machine is opt-in and
configurable. No silent transcript egress. No personal infrastructure in
source — endpoints, hosts, and secret references are user config. Port, not
clone: upstream (Jerry, dayflow.so) owns the brand and the product direction;
this repo is the Linux distribution lane.

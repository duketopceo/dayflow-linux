package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
)

const activeWindowOutput = "active-window"

type swayWindowBackend struct{ cfg Config }

func newSwayWindowBackend(cfg Config) (captureBackend, error) {
	if cfg.CaptureCommand != "" {
		return nil, fmt.Errorf("output %q cannot be combined with capture_command", activeWindowOutput)
	}
	if os.Getenv("WAYLAND_DISPLAY") == "" || !desktopHasToken(os.Getenv("XDG_CURRENT_DESKTOP"), map[string]bool{"sway": true}) {
		return nil, fmt.Errorf("output %q requires a Sway Wayland session", activeWindowOutput)
	}
	for _, bin := range []string{"swaymsg", "grim"} {
		if _, err := exec.LookPath(bin); err != nil {
			return nil, fmt.Errorf("output %q requires %s: %w", activeWindowOutput, bin, err)
		}
	}
	return &swayWindowBackend{cfg: cfg}, nil
}

func (b *swayWindowBackend) Name() string             { return "grim (Sway active window)" }
func (b *swayWindowBackend) NeedsWaylandSocket() bool { return true }
func (b *swayWindowBackend) Close() error             { return nil }
func (b *swayWindowBackend) Grab(db *sql.DB) ([]byte, error) {
	raw, _, err := b.grabWindow(db)
	return raw, err
}

func (b *swayWindowBackend) grabWindow(db *sql.DB) ([]byte, string, error) {
	id, app, err := swayFocusedWindow()
	if err != nil {
		return nil, "", err
	}
	if id == "" {
		return nil, "", errSkipCapture
	}
	if isIgnored(b.cfg, app) || (app == "" && len(b.cfg.IgnoreApps) > 0) {
		logEvent(db, "capture_ignored", app)
		return nil, "", errSkipCapture
	}

	raw, err := grabFrame([]string{"grim", "-t", "jpeg", "-q", fmt.Sprint(b.cfg.JPEGQuality), "-T", id, "-"})
	if err != nil {
		return nil, "", fmt.Errorf("grim window capture failed (requires Sway 1.12+ and grim with -T): %w", err)
	}
	currentID, currentApp, err := swayFocusedWindow()
	if err != nil {
		return nil, "", err
	}
	if currentID != id || currentApp != app {
		return nil, "", errSkipCapture
	}
	return raw, app, nil
}

type swayNode struct {
	Focused    bool       `json:"focused"`
	Identifier string     `json:"foreign_toplevel_identifier"`
	AppID      string     `json:"app_id"`
	Nodes      []swayNode `json:"nodes"`
	Floating   []swayNode `json:"floating_nodes"`
	Window     struct {
		Class string `json:"class"`
	} `json:"window_properties"`
}

func (n swayNode) focusedWindow() (id, app string) {
	if n.Focused && n.Identifier != "" {
		if n.AppID != "" {
			return n.Identifier, n.AppID
		}
		return n.Identifier, n.Window.Class
	}
	for _, children := range [][]swayNode{n.Nodes, n.Floating} {
		for _, child := range children {
			if id, app := child.focusedWindow(); id != "" {
				return id, app
			}
		}
	}
	return "", ""
}

func swayFocusedWindow() (id, app string, err error) {
	ctx, cancel := context.WithTimeout(context.Background(), tickExecTimeout)
	defer cancel()
	out, err := exec.CommandContext(ctx, "swaymsg", "-r", "-t", "get_tree").Output()
	if err != nil {
		return "", "", fmt.Errorf("query Sway focus: %w", err)
	}
	var tree swayNode
	if err := json.Unmarshal(out, &tree); err != nil {
		return "", "", fmt.Errorf("decode Sway tree: %w", err)
	}
	id, app = tree.focusedWindow()
	return id, app, nil
}

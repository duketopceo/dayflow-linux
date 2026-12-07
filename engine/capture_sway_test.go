package main

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestSwayWindowCapture(t *testing.T) {
	cfg := testEnv(t)
	cfg.Output = activeWindowOutput
	cfg.JPEGQuality = 70
	bin := t.TempDir()
	t.Setenv("PATH", bin)
	t.Setenv("WAYLAND_DISPLAY", "wayland-test")
	t.Setenv("XDG_CURRENT_DESKTOP", "sway:wlroots")
	writeBin(t, bin, "swaymsg", `echo '{
	  "nodes":[{"nodes":[{"focused":false,"foreign_toplevel_identifier":"other"}]}],
	  "floating_nodes":[{"focused":true,"foreign_toplevel_identifier":"focused-id",
	    "window_properties":{"class":"editor"}}]
	}'`)
	argvLog := fakeGrim(t, bin, frameFixture(t), false)
	backend, err := resolveCaptureBackend(cfg)
	if err != nil {
		t.Fatal(err)
	}
	db, err := openDB()
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if _, attempted, err := captureOnce(db, cfg, backend, nil); !attempted || err != nil {
		t.Fatalf("capture: attempted=%v err=%v", attempted, err)
	}
	if got, want := argvLines(t, argvLog), []string{"-t jpeg -q 70 -T focused-id -"}; !slices.Equal(got, want) {
		t.Fatalf("grim args = %q, want %q", got, want)
	}
	var app string
	if err := db.QueryRow("SELECT app FROM frames").Scan(&app); err != nil || app != "editor" {
		t.Fatalf("stored app = %q, err=%v", app, err)
	}
}

func TestSwayWindowCaptureFailsClosed(t *testing.T) {
	const focused = `echo '{"focused":true,"foreign_toplevel_identifier":"window","app_id":"editor"}'`
	for _, tt := range []struct {
		name        string
		focus       string
		grim        string
		ignore      []string
		wantAttempt bool
		wantErr     bool
		wantGrabs   int
	}{
		{name: "no focused window", focus: `echo '{"focused":true,"foreign_toplevel_identifier":null}'`},
		{name: "ignored app", focus: focused, ignore: []string{"editor"}},
		{name: "focus query failed", focus: "exit 1", wantAttempt: true, wantErr: true},
		{name: "grim failed", focus: focused, grim: "exit 1", wantAttempt: true, wantErr: true, wantGrabs: 1},
		{name: "focus changed", focus: focused, grim: `printf '%s\n' '#!/bin/sh' 'echo "{\"focused\":true,\"foreign_toplevel_identifier\":\"new\"}"' > "$TEST_SWAYMSG"` + "\necho not-stored", wantGrabs: 1},
	} {
		t.Run(tt.name, func(t *testing.T) {
			cfg := testEnv(t)
			cfg.Output, cfg.IgnoreApps = activeWindowOutput, tt.ignore
			bin := t.TempDir()
			t.Setenv("PATH", bin)
			t.Setenv("TEST_SWAYMSG", filepath.Join(bin, "swaymsg"))
			writeBin(t, bin, "swaymsg", tt.focus)
			log := filepath.Join(bin, "grim-argv.log")
			writeBin(t, bin, "grim", `echo "$@" >> "`+log+"\"\n"+tt.grim)
			_, attempted, err := captureOnce(nil, cfg, &swayWindowBackend{cfg: cfg}, nil)
			if attempted != tt.wantAttempt || (err != nil) != tt.wantErr {
				t.Fatalf("attempted=%v err=%v", attempted, err)
			}
			if tt.wantGrabs == 0 {
				if _, err := os.Stat(log); !errors.Is(err, os.ErrNotExist) {
					t.Fatalf("unexpected grim invocation, stat error = %v", err)
				}
			} else if lines := argvLines(t, log); len(lines) != tt.wantGrabs {
				t.Fatalf("expected %d window grab(s), got %q", tt.wantGrabs, lines)
			}
		})
	}
}

func TestSwayWindowModeRejectsOtherBackends(t *testing.T) {
	cfg := testEnv(t)
	cfg.Output = activeWindowOutput
	t.Setenv("WAYLAND_DISPLAY", "wayland-test")
	t.Setenv("XDG_CURRENT_DESKTOP", "GNOME")
	if _, err := resolveCaptureBackend(cfg); err == nil {
		t.Fatal("resolved window capture on an unsupported compositor")
	}
	cfg.CaptureCommand = "other-screenshot-tool"
	t.Setenv("XDG_CURRENT_DESKTOP", "sway")
	if _, err := resolveCaptureBackend(cfg); err == nil {
		t.Fatal("resolved window capture with a custom capture command")
	}
	cfg.CaptureCommand = ""
	if _, attempted, err := captureOnce(nil, cfg, &grimBackend{}, nil); !attempted || err == nil {
		t.Fatalf("stale display backend was not rejected: attempted=%v err=%v", attempted, err)
	}
}

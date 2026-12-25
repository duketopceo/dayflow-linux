package main

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// The claude and codex presets must pass the same config-write validation a
// hand-written args template does — no deny-listed flag, no inline prompt.
func TestAgentCLIPresetArgsValidate(t *testing.T) {
	for _, name := range []string{"claude", "codex", "/opt/bin/claude", "/x/codex"} {
		args := cliPresetArgs(name)
		if len(args) == 0 {
			t.Fatalf("%s: no preset args", name)
		}
		if err := validateCLIArgs(args); err != nil {
			t.Fatalf("%s preset rejected: %v", name, err)
		}
		if promptInArgv(args) {
			t.Fatalf("%s preset must deliver the prompt on stdin", name)
		}
	}
}

// codex attaches each staged frame with its own --image=<path>; a text call
// (no frames) gets no --image at all.
func TestCodexPresetExpandsImages(t *testing.T) {
	tpl := cliPresetArgs("codex")
	argv, data, err := expandCLIArgs(tpl, "prompt", []string{"/s/frame-0.jpg", "/s/frame-1.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if err := checkCLIArgv(argv, data); err != nil {
		t.Fatal(err)
	}
	var images []string
	for _, a := range argv {
		if strings.HasPrefix(a, "--image=") {
			images = append(images, strings.TrimPrefix(a, "--image="))
		}
	}
	if len(images) != 2 || images[0] != "/s/frame-0.jpg" || images[1] != "/s/frame-1.jpg" {
		t.Fatalf("images=%v argv=%v", images, argv)
	}
	argv, _, _ = expandCLIArgs(tpl, "prompt", nil)
	for _, a := range argv {
		if strings.HasPrefix(a, "--image") {
			t.Fatalf("text call carries an image flag: %v", argv)
		}
	}
	if argv[0] != "exec" {
		t.Fatalf("argv=%v", argv)
	}
}

// claude reads the staged frames with its Read tool and nothing else.
func TestClaudePresetLimitsTools(t *testing.T) {
	args := strings.Join(cliPresetArgs("claude"), " ")
	for _, want := range []string{"--print", "--tools Read", "--strict-mcp-config", "--no-session-persistence"} {
		if !strings.Contains(args, want) {
			t.Fatalf("claude preset %q lacks %q", args, want)
		}
	}
}

func TestApplyAgentCLIPreset(t *testing.T) {
	fake := writeFakeCLI(t, "#!/bin/sh\necho ok\n")
	look := func(name string) (string, error) {
		if name == "claude" {
			return fake, nil
		}
		return "", errors.New("not found")
	}

	cfg := defaultConfig()
	p, err := applyAgentCLIPreset(&cfg, "claude", look)
	if err != nil {
		t.Fatal(err)
	}
	if p.ID != "claude-cli" || p.Kind != "cli" || p.Command != fake || !p.AllowHotPath || !p.Vision || !p.Chat || !p.Enabled {
		t.Fatalf("provider=%+v", p)
	}
	if cfg.Routing.Primary != "claude-cli" {
		t.Fatalf("primary=%q", cfg.Routing.Primary)
	}
	// The vision route now resolves to the CLI and counts as configured
	// without any API key.
	vp, ok := configuredVisionProvider(cfg)
	if !ok || vp.ID != "claude-cli" {
		t.Fatalf("vision route=%+v configured=%v", vp, ok)
	}

	// Re-applying refreshes command/args but keeps user tuning, and does
	// not duplicate the provider.
	for i := range cfg.Providers {
		if cfg.Providers[i].ID == "claude-cli" {
			cfg.Providers[i].CLITimeoutSec = 600
			cfg.Providers[i].Args = []string{"--print"}
		}
	}
	if _, err := applyAgentCLIPreset(&cfg, "claude", look); err != nil {
		t.Fatal(err)
	}
	n := 0
	for _, q := range cfg.Providers {
		if q.ID == "claude-cli" {
			n++
			if q.CLITimeoutSec != 600 || len(q.Args) != len(cliPresetArgs("claude")) {
				t.Fatalf("refreshed provider=%+v", q)
			}
		}
	}
	if n != 1 {
		t.Fatalf("claude-cli providers=%d, want 1", n)
	}

	if _, err := applyAgentCLIPreset(&cfg, "codex", look); err == nil || !strings.Contains(err.Error(), "not found on PATH") {
		t.Fatalf("missing codex err=%v", err)
	}
	if _, err := applyAgentCLIPreset(&cfg, "cursor-agent", look); err == nil {
		t.Fatal("unknown preset accepted")
	}
}

// `dayflow provider use-cli codex` end to end: the binary is found on PATH,
// stored as an absolute path, routed as primary, and `provider test` execs
// it with the preset argv and the prompt on stdin.
func TestProviderUseCLICommand(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("DAYFLOW_CONFIG", filepath.Join(dir, "config.json"))
	t.Setenv("DAYFLOW_DATA_DIR", dir)
	t.Setenv("OPENROUTER_API_KEY", "")
	bin := t.TempDir()
	script := "#!/bin/sh\n[ \"$1\" = exec ] || { echo \"bad argv: $*\" >&2; exit 2; }\ncat >/dev/null\necho ok\n"
	if err := os.WriteFile(filepath.Join(bin, "codex"), []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))

	if err := runProvider(defaultConfig(), []string{"use-cli", "codex"}, false); err != nil {
		t.Fatal(err)
	}
	loaded, err := loadConfig()
	if err != nil {
		t.Fatal(err)
	}
	p := findProvider(loaded, "codex-cli")
	if p == nil || p.Command != filepath.Join(bin, "codex") || loaded.Routing.Primary != "codex-cli" {
		t.Fatalf("provider=%+v primary=%q", p, loaded.Routing.Primary)
	}
	if err := runProvider(loaded, []string{"test", "vision"}, false); err != nil {
		t.Fatalf("routed vision test failed: %v", err)
	}
	if err := runProvider(loaded, []string{"use-cli", "gemini"}, false); err == nil {
		t.Fatal("unknown cli accepted")
	}
}

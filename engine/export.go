package main

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

func blocksBetween(db *sql.DB, start, end time.Time) ([]Block, error) {
	rows, err := db.Query(`SELECT start_ts,end_ts,title,summary,category,frame_count,app,activities,productive,category_confidence,quality_confidence,same_as_prev,status,COALESCE(error,'') FROM blocks
	  WHERE start_ts >= ? AND start_ts < ? AND status IN ('done','dead','failed') ORDER BY start_ts`,
		start.Unix(), end.Unix())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Block
	for rows.Next() {
		var b Block
		var s, e int64
		var acts string
		var prod sql.NullBool
		var conf, qual sql.NullFloat64
		var same sql.NullInt64
		if err := rows.Scan(&s, &e, &b.Title, &b.Summary, &b.Category, &b.FrameCount, &b.App, &acts, &prod, &conf, &qual, &same, &b.Status, &b.Error); err != nil {
			return nil, err
		}
		if prod.Valid {
			b.Productive = &prod.Bool
		}
		if conf.Valid {
			v := conf.Float64
			b.CategoryConfidence = &v
		}
		if qual.Valid {
			v := qual.Float64
			b.QualityConfidence = &v
		}
		if same.Valid {
			v := same.Int64 == 1
			b.SameAsPrev = &v
		}
		if acts != "" {
			json.Unmarshal([]byte(acts), &b.Activities)
		}
		flagFailedBlock(&b)
		b.LowConfidence = blockLowConfidence(b)
		b.Start = time.Unix(s, 0).Local()
		b.End = time.Unix(e, 0).Local()
		b.StartTs = s
		b.EndTs = e
		b.StartStr = b.Start.Format("3:04 PM")
		b.EndStr = b.End.Format("3:04 PM")
		b.AppName = appDisplayName(b.App)
		out = append(out, b)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return applyBlockEdits(db, out, start.Unix(), end.Unix())
}

func dayBounds(t time.Time) (time.Time, time.Time) {
	t = t.Local()
	s := time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, t.Location())
	return s, s.AddDate(0, 0, 1)
}

func weekBounds(t time.Time) (time.Time, time.Time) {
	t = t.Local()
	s, _ := dayBounds(t)
	// week starts Monday
	for s.Weekday() != time.Monday {
		s = s.AddDate(0, 0, -1)
	}
	return s, s.AddDate(0, 0, 7)
}

func monthBounds(t time.Time) (time.Time, time.Time) {
	t = t.Local()
	s := time.Date(t.Year(), t.Month(), 1, 0, 0, 0, 0, t.Location())
	return s, s.AddDate(0, 1, 0)
}

// Card is a merged activity card: consecutive blocks about the same thing
// (same title, or same dominant app + category) folded into one span.
type Card struct {
	Start         time.Time `json:"-"`
	End           time.Time `json:"-"`
	StartTs       int64     `json:"start_ts"`
	EndTs         int64     `json:"end_ts"`
	StartStr      string    `json:"start"`
	EndStr        string    `json:"end"`
	App           string    `json:"app"`
	AppName       string    `json:"app_name"`
	Title         string    `json:"title"`
	Summary       string    `json:"summary"`
	Category      string    `json:"category"`
	Productive    bool      `json:"productive"`
	Blocks        int       `json:"blocks"`
	Minutes       int       `json:"minutes"`
	LowConfidence bool      `json:"low_confidence,omitempty"`
	Color         string    `json:"color"`
	// color_role is the theme hue key (blue/green/…) the UI resolves —
	// empty when a user-configured custom color overrides it.
	ColorRole string  `json:"color_role"`
	Children  []Block `json:"children"`
}

// maxCardGap is the largest hole in time a card may bridge. Blocks are
// adjacent in sorted order even when hours apart (overnight, lunch), and a
// card renders as one span from its first start to its last end — merging
// across a long gap would draw hours of activity that never happened. One
// missing block (a lock or a skipped capture) still folds.
const maxCardGap = 15 * time.Minute

// mergeCards folds adjacent blocks into one span when Jev judged continuity
// (same_as_prev) or the title/app+category heuristic matches, and the gap
// since the previous card's end is at most maxCardGap. A Jev "no"
// never vetoes the heuristic — the judgment informs, it doesn't hide data.
// The latest block's title/summary win since they describe where the span
// ended up; children keep the raw blocks.
func mergeCards(blocks []Block) []Card {
	sorted := make([]Block, len(blocks))
	copy(sorted, blocks)
	sort.Slice(sorted, func(i, j int) bool { return sorted[i].Start.Before(sorted[j].Start) })
	var out []Card
	for _, b := range sorted {
		mins := int(b.End.Sub(b.Start).Minutes())
		// same_as_prev judged continuity vs the previous *done* block — only
		// merge into the previous card when its last child is that block,
		// not a failed/dead "Recording failed" card sitting between them.
		lastDone := false
		if n := len(out); n > 0 {
			kids := out[n-1].Children
			lastDone = len(kids) > 0 && kids[len(kids)-1].Status == "done"
		}
		if n := len(out); n > 0 && b.Start.Sub(out[n-1].End) <= maxCardGap &&
			((b.SameAsPrev != nil && *b.SameAsPrev && lastDone) ||
				b.Title == out[n-1].Title ||
				(b.App != "" && out[n-1].App == b.App && b.Category == out[n-1].Category)) {
			out[n-1].End = b.End
			out[n-1].EndTs = b.EndTs
			out[n-1].EndStr = b.EndStr
			out[n-1].Blocks++
			out[n-1].Minutes += mins
			out[n-1].Productive = out[n-1].Productive || b.IsProductive()
			out[n-1].Title = b.Title
			out[n-1].Summary = b.Summary
			out[n-1].Children = append(out[n-1].Children, b)
			out[n-1].LowConfidence = out[n-1].LowConfidence || blockLowConfidence(b)
			continue
		}
		out = append(out, Card{
			Start: b.Start, End: b.End, StartTs: b.StartTs, EndTs: b.EndTs,
			StartStr: b.StartStr, EndStr: b.EndStr,
			App: b.App, AppName: b.AppName, Title: b.Title, Summary: b.Summary,
			Category: b.Category, Productive: b.IsProductive(), Blocks: 1, Minutes: mins,
			LowConfidence: blockLowConfidence(b), Children: []Block{b},
		})
	}
	return out
}

// timelineJSON is the shared {"blocks","cards"} payload emitted by the
// timeline surfaces — `today`/`day`/`timeline`/`week`/`month --json` and MCP
// `get_timeline`. Callers add their own range keys (date or start/end).
// Keeping the pair in one place means no JSON surface can forget the merged
// cards array the QML panel renders from.
// categoryRole maps a category to the theme hue key from DESIGN.md §6.2.
// The UI resolves the key against the active theme's colors.toml; a
// user-configured hex suppresses the role (empty) so custom wins.
func categoryRole(name string, cfg Config) string {
	for _, c := range cfg.Categories {
		if strings.EqualFold(c.Name, name) && c.Color != "" {
			return ""
		}
	}
	roles := map[string]string{
		"coding": "blue", "writing": "green", "communication": "orange",
		"meetings": "yellow", "browsing": "magenta", "design": "bright_magenta",
		"media": "red", "personal": "brown", "system": "cyan",
		"other": "muted", "idle": "fgFaint",
	}
	return roles[strings.ToLower(name)]
}

func timelineJSON(blocks []Block, cfg Config) map[string]any {
	cards := mergeCards(blocks)
	for i := range cards {
		cards[i].Color = categoryColorHex(cards[i].Category, cfg)
		cards[i].ColorRole = categoryRole(cards[i].Category, cfg)
	}
	return map[string]any{"blocks": blocks, "cards": cards}
}

// weekGridJSON builds the per-day grid the merged Today view renders:
// each Mon–Sun day carries its card-derived spans (children filtered to
// that day, mirroring the UI's weekDaySpans — a card spanning midnight
// contributes a span to every day it touches), the day's raw blocks, and
// the week-wide first_activity_min the calendar uses as its axis origin.
func weekGridJSON(blocks []Block, weekStart time.Time) map[string]any {
	cards := mergeCards(blocks)
	todayS, todayE := dayBounds(time.Now())
	firstMin := -1
	minuteOfDay := func(ts int64) int {
		t := time.Unix(ts, 0).Local()
		return t.Hour()*60 + t.Minute()
	}
	var days []map[string]any
	for i := 0; i < 7; i++ {
		ds := weekStart.AddDate(0, 0, i)
		de := ds.AddDate(0, 0, 1)
		var dayBlocks []Block
		var spans []map[string]any
		for _, b := range blocks {
			if b.StartTs >= ds.Unix() && b.StartTs < de.Unix() {
				dayBlocks = append(dayBlocks, b)
				if m := minuteOfDay(b.StartTs); firstMin < 0 || m < firstMin {
					firstMin = m
				}
			}
		}
		for _, c := range cards {
			var kids []Block
			dayMins := 0
			for _, k := range c.Children {
				if k.StartTs >= ds.Unix() && k.StartTs < de.Unix() {
					kids = append(kids, k)
					dayMins += int((k.EndTs - k.StartTs) / 60)
				}
			}
			if len(kids) == 0 {
				continue
			}
			last := kids[len(kids)-1]
			spans = append(spans, map[string]any{
				"start_ts": kids[0].StartTs, "end_ts": last.EndTs,
				"start": kids[0].StartStr, "end": last.EndStr,
				"app": c.App, "app_name": c.AppName,
				"title": c.Title, "summary": c.Summary,
				"category": c.Category, "productive": c.Productive,
				"blocks": len(kids), "minutes": dayMins,
				"children": kids,
			})
		}
		days = append(days, map[string]any{
			"index": i, "date": ds.Format("2006-01-02"),
			"weekday": ds.Format("Monday"),
			"today":   !ds.Before(todayS) && ds.Before(todayE),
			"blocks":  dayBlocks, "spans": spans,
		})
	}
	return map[string]any{
		"start": weekStart.Format("2006-01-02"),
		"end":   weekStart.AddDate(0, 0, 7).Format("2006-01-02"),
		"days":  days, "first_activity_min": firstMin,
	}
}

// blockLowConfidence reports whether Jev scored any of the block's judgments
// below the low-confidence threshold — the UI's flag signal.
func blockLowConfidence(b Block) bool {
	return (b.CategoryConfidence != nil && *b.CategoryConfidence < lowConfidenceThreshold) ||
		(b.QualityConfidence != nil && *b.QualityConfidence < lowConfidenceThreshold)
}

// writeExportFile writes markdown to path atomically (tmp + rename), creating
// parent dirs at 0700 and the file at 0600 — the export carries journal text.
func writeExportFile(path string, data []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, filepath.Base(path)+".tmp-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	if err := tmp.Chmod(0o600); err != nil {
		tmp.Close()
		os.Remove(tmpName)
		return err
	}
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		os.Remove(tmpName)
		return err
	}
	if err := tmp.Close(); err != nil {
		os.Remove(tmpName)
		return err
	}
	if err := os.Rename(tmpName, path); err != nil {
		os.Remove(tmpName)
		return err
	}
	return nil
}

// markdownTimeline renders merged activity cards grouped by day as markdown.
// Consecutive blocks about the same thing collapse into one span like
// "2:30 PM–4:00 PM — Title [coding] (1h 30m, 6 blocks)" with the per-block
// titles kept as sub-bullets.
func markdownTimeline(blocks []Block, title string) string {
	var b strings.Builder
	fmt.Fprintf(&b, "# %s\n\n", title)
	day := ""
	for _, c := range mergeCards(blocks) {
		d := c.Start.Format("Monday, 2 January 2006")
		if d != day {
			day = d
			fmt.Fprintf(&b, "## %s\n\n", d)
		}
		app := ""
		if c.AppName != "" {
			app = " · " + c.AppName
		}
		focus := ""
		if c.Productive {
			focus = " ⚡"
		}
		if c.Blocks > 1 {
			fmt.Fprintf(&b, "- **%s–%s — %s** `[%s]`%s%s _(%s, %d blocks)_\n  %s\n",
				c.StartStr, c.EndStr, c.Title, catDisplay(c.Category), app, focus, fmtDur(c.Minutes), c.Blocks, c.Summary)
			for _, ch := range c.Children {
				fmt.Fprintf(&b, "  - %s — %s\n", ch.StartStr, ch.Title)
			}
		} else {
			fmt.Fprintf(&b, "- **%s–%s — %s** `[%s]`%s%s\n  %s\n",
				c.StartStr, c.EndStr, c.Title, catDisplay(c.Category), app, focus, c.Summary)
		}
	}
	if len(blocks) == 0 {
		fmt.Fprintln(&b, "_No summarized blocks in this range._")
	}
	return b.String()
}

// markdownBrief renders one compact line per merged card — work type, a few
// words, time spent — for pasting into agents where the full journal is noise.
func markdownBrief(blocks []Block, title string) string {
	var b strings.Builder
	fmt.Fprintf(&b, "# %s\n\n", title)
	day := ""
	for _, c := range mergeCards(blocks) {
		d := c.Start.Format("Mon 2 Jan")
		if d != day {
			day = d
			fmt.Fprintf(&b, "## %s\n", d)
		}
		fmt.Fprintf(&b, "- **%s** %s · %s\n", catDisplay(c.Category), c.Title, fmtDur(c.Minutes))
	}
	if len(blocks) == 0 {
		fmt.Fprintln(&b, "_No summarized blocks in this range._")
	}
	return b.String()
}

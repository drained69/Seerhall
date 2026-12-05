package hall

import (
	"strconv"
	"strings"
	"testing"

	"gno.land/p/nt/uassert/v0"
	"gno.land/p/nt/urequire/v0"
)

func has(t *testing.T, page, want string) {
	t.Helper()
	if !strings.Contains(page, want) {
		t.Errorf("page is missing %q:\n%s", want, page)
	}
}

func hasNot(t *testing.T, page, bad string) {
	t.Helper()
	if strings.Contains(page, bad) {
		t.Errorf("page must not contain %q:\n%s", bad, page)
	}
}

func TestRenderLifecycle(cur realm, t *testing.T) {
	setup(cur)
	id := newQuestion(cur)
	sid := "q/" + itoa(id)
	forecast(cur, alice, id, 80)
	forecast(cur, bob, id, 40)

	home := Render("")
	has(t, home, "# Seerhall")
	has(t, home, "<gno-columns>")
	has(t, home, "](/r/seerhall/hall:"+sid+")")
	has(t, home, "| 60% | 2 |")

	page := Render(sid)
	has(t, page, "The crowd says 60% YES")
	has(t, page, "data:image/svg+xml;base64,")
	has(t, page, `<gno-form exec="Forecast">`)
	has(t, page, `name="id" type="number" value="`+itoa(id)+`" readonly="true"`)
	has(t, page, "| 80% | - |")

	wait(240)
	page = Render(sid)
	has(t, page, "## Report the outcome")
	has(t, page, "-func Report -args "+itoa(id)+" -args <yes|no|invalid> -send 1000000ugnot")
	hasNot(t, page, `exec="Forecast"`)

	report(cur, rep, id, "yes", bond)
	page = Render(sid)
	has(t, page, "## Disagree? Challenge it")
	has(t, page, "-func Challenge")

	challenge(cur, chal, id, "no", bond)
	page = Render(sid)
	has(t, page, `<gno-form exec="Vote">`)
	has(t, page, `type="radio" value="invalid"`)
	vote(cur, elder1, id, "yes")
	has(t, Render(sid), "YES 1 · NO 0 · INVALID 0")

	wait(600)
	has(t, Render(sid), `<gno-form exec="Finalize">`)
	finalize(cur, id)
	page = Render(sid)
	has(t, page, "final outcome | **YES**")
	has(t, page, "| 80% | +2100 |")
	hasNot(t, page, "<gno-form")

	prof := Render("p/" + alice.String())
	has(t, prof, "data:image/svg+xml;base64,")
	has(t, prof, "### Level ")
	has(t, prof, "](/r/seerhall/hall:"+sid+") | 80% | YES | +2100 |")

	board := Render("board")
	has(t, board, "| rank | seer | level | rating | honor |")
	has(t, Render("rules"), "points = 2500 − B")
	has(t, Render("questions"), "final: **YES**")

	urequire.True(t, strings.HasPrefix(Info(id), itoa(id)+"|final|"))
	uassert.Equal(t, 80, ForecastOf(id, alice))
	uassert.Equal(t, 0, ForecastOf(id, carol))
	uassert.True(t, strings.HasPrefix(PlayerInfo(nobody), "0|1|Apprentice|"))
}

func TestRenderNotFound(t *testing.T) {
	for _, p := range []string{"q/99999", "q/x", "p/notanaddress", "nope"} {
		has(t, Render(p), "# Not found")
	}
}

// Hosts are curated, but question text is still escaped so it cannot
// inject links, forms or layout into the page.
func TestRenderEscapesQuestionText(cur realm, t *testing.T) {
	setup(cur)
	testing.SetRealm(testing.NewUserRealm(host))
	send(0)
	id := Ask(cross(cur), "Evil](javascript:alert(1)) | x", "<gno-form exec=\"TransferAdmin\">\n<gno-input name=\"to\" />\n</gno-form>\n[click](javascript:alert(1))", in(120), in(240))
	page := Render("q/" + itoa(id))
	hasNot(t, page, "](javascript:alert(1))")
	hasNot(t, page, "\n<gno-form exec=\"TransferAdmin\">")
	home := Render("")
	hasNot(t, home, "Evil](javascript:")
	hasNot(t, page, "](javascript:")
	uassert.Equal(t, 1, strings.Count(page, "\n<gno-form"), "only the realm's own Forecast form")
}

func itoa(n int) string { return strconv.Itoa(n) }

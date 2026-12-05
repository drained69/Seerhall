package hall

import (
	"strconv"
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/p/nt/urequire/v0"
	"gno.land/p/seerhall/score"
)

func TestAsk(cur realm, t *testing.T) {
	setup(cur)
	uassert.AbortsWithMessage(t, cur, "only hosts can ask questions", func() {
		ask(cur, nobody, "Will it rain tomorrow?", in(120), in(240))
	})
	uassert.AbortsWithMessage(t, cur, "admin only", func() { addHost(cur, nobody, nobody) })

	for _, c := range []struct{ title, close, resolve, want string }{
		{"short", in(120), in(240), "title must be"},
		{"Two\nlines here", in(120), in(240), "title must be one line"},
		{"Will it rain tomorrow?", in(10), in(240), "at least a minute"},
		{"Will it rain tomorrow?", in(240), in(120), "must not be before"},
		{"Will it rain tomorrow?", "next tuesday", in(240), "invalid time"},
	} {
		uassert.AbortsContains(t, cur, c.want, func() { ask(cur, host, c.title, c.close, c.resolve) })
	}

	id := ask(cur, host, "Will it rain tomorrow?", in(120), "2099-01-01")
	q := getQuestion(id)
	uassert.Equal(t, host, q.Host)
	uassert.Equal(t, "open", q.status(now()))
	uassert.Equal(t, int64(bond), q.Bond)
	urequire.True(t, q.ResolveAt > q.CloseAt)
}

func TestForecast(cur realm, t *testing.T) {
	setup(cur)
	id := newQuestion(cur)
	forecast(cur, alice, id, 80)
	forecast(cur, bob, id, 30)
	q := getQuestion(id)
	avg, n := q.crowd()
	uassert.Equal(t, 55, avg)
	uassert.Equal(t, 2, n)

	forecast(cur, alice, id, 60) // replaces, does not add
	avg, n = q.crowd()
	uassert.Equal(t, 45, avg)
	uassert.Equal(t, 2, n)
	uassert.Equal(t, 1, getPlayer(alice).Forecasts)

	for _, p := range []int{0, 100, -1} {
		uassert.AbortsWithMessage(t, cur, "probability must be between 1 and 99", func() { forecast(cur, alice, id, p) })
	}
	uassert.AbortsWithMessage(t, cur, "hosts cannot forecast on their own questions", func() { forecast(cur, host, id, 50) })
	uassert.AbortsWithMessage(t, cur, "this function does not accept coins", func() { forecastPaying(cur, alice, id, 50) })
	uassert.AbortsContains(t, cur, "no question #999", func() { forecast(cur, alice, 999, 50) })

	wait(120)
	uassert.AbortsContains(t, cur, "forecasting is closed", func() { forecast(cur, carol, id, 50) })
	uassert.Equal(t, "closed", q.status(now()))
}

func TestReportUnchallenged(cur realm, t *testing.T) {
	setup(cur)
	id := newQuestion(cur)
	forecast(cur, alice, id, 90)
	forecast(cur, bob, id, 20)
	ra, rb := rating(alice), rating(bob)

	uassert.AbortsContains(t, cur, "too early", func() { report(cur, rep, id, "yes", bond) })
	wait(240)
	uassert.Equal(t, "awaiting report", getQuestion(id).status(now()))
	uassert.AbortsContains(t, cur, "send exactly 1000000ugnot", func() { report(cur, rep, id, "yes", bond-1) })
	uassert.AbortsContains(t, cur, "send exactly 1000000ugnot", func() { report(cur, rep, id, "yes", 0) })
	uassert.AbortsWithMessage(t, cur, "deposits must be sent directly from a wallet", func() { reportFromRealm(cur, id) })
	uassert.AbortsWithMessage(t, cur, "outcome must be yes, no or invalid", func() { report(cur, rep, id, "maybe", bond) })

	before, hrep := ugnot(rep), honorOf(rep)
	report(cur, rep, id, "yes", bond)
	q := getQuestion(id)
	uassert.Equal(t, "reported", q.status(now()))

	uassert.AbortsContains(t, cur, "already reported", func() { report(cur, rep, id, "no", bond) })
	uassert.AbortsWithMessage(t, cur, "you cannot challenge your own report", func() { challenge(cur, rep, id, "no", bond) })
	uassert.AbortsWithMessage(t, cur, "a challenge must propose a different outcome", func() { challenge(cur, chal, id, "yes", bond) })
	uassert.AbortsContains(t, cur, "can still be challenged", func() { finalize(cur, id) })

	wait(600)
	uassert.AbortsContains(t, cur, "challenge window", func() { challenge(cur, chal, id, "no", bond) })
	finalize(cur, id)

	uassert.Equal(t, Yes.String(), q.Final.String())
	uassert.Equal(t, "final", q.status(now()))
	uassert.Equal(t, before+bond, ugnot(rep), "deposit refunded")
	uassert.Equal(t, hrep+1, honorOf(rep))
	uassert.Equal(t, ra+score.Points(90, true), rating(alice))
	uassert.Equal(t, rb+score.Points(20, true), rating(bob))
	h := getPlayer(alice).History
	uassert.Equal(t, id, h[len(h)-1].QID)
	uassert.Equal(t, int64(2400), h[len(h)-1].Points)
	uassert.AbortsContains(t, cur, "already settled", func() { finalize(cur, id) })
	uassert.AbortsContains(t, cur, "already settled", func() { report(cur, rep, id, "no", bond) })
}

func TestDisputeChallengerWins(cur realm, t *testing.T) {
	setup(cur)
	id := newQuestion(cur)
	forecast(cur, alice, id, 10)
	ra := rating(alice)
	wait(240)
	report(cur, rep, id, "yes", bond) // a false report
	uassert.AbortsContains(t, cur, "is not disputed", func() { vote(cur, elder1, id, "no") })
	challenge(cur, chal, id, "no", bond)
	uassert.AbortsContains(t, cur, "already disputed", func() { challenge(cur, nobody, id, "invalid", bond) })
	uassert.Equal(t, "disputed", getQuestion(id).status(now()))

	for _, c := range []struct {
		who  address
		want string
	}{
		{alice, "forecasters cannot judge"},
		{host, "the host cannot judge"},
		{rep, "parties to the dispute"},
		{chal, "parties to the dispute"},
		{nobody, "jurors need level 3"},
	} {
		uassert.AbortsContains(t, cur, c.want, func() { vote(cur, c.who, id, "no") })
	}

	repBefore, chalBefore := ugnot(rep), ugnot(chal)
	e1, e2, e3 := ugnot(elder1), ugnot(elder2), ugnot(elder3)
	hrep, hchal, he1, he3 := honorOf(rep), honorOf(chal), honorOf(elder1), honorOf(elder3)
	vote(cur, elder1, id, "no")
	uassert.AbortsContains(t, cur, "already voted", func() { vote(cur, elder1, id, "yes") })
	vote(cur, elder2, id, "no")
	vote(cur, elder3, id, "yes")
	uassert.AbortsContains(t, cur, "still voting", func() { finalize(cur, id) })

	wait(600)
	uassert.AbortsContains(t, cur, "voting on", func() { vote(cur, nobody, id, "no") })
	finalize(cur, id)

	q := getQuestion(id)
	uassert.Equal(t, No.String(), q.Final.String())
	uassert.True(t, strings.Contains(q.Note, "2 of 3 votes"), q.Note)
	// The challenger gets their deposit back plus half the reporter's; the
	// majority jurors split the other half; the reporter loses theirs.
	uassert.Equal(t, chalBefore+bond+bond/2, ugnot(chal))
	uassert.Equal(t, repBefore, ugnot(rep))
	uassert.Equal(t, e1+bond/4, ugnot(elder1))
	uassert.Equal(t, e2+bond/4, ugnot(elder2))
	uassert.Equal(t, e3, ugnot(elder3))
	uassert.Equal(t, hrep-1, honorOf(rep))
	uassert.Equal(t, hchal+1, honorOf(chal))
	uassert.Equal(t, he1+1, honorOf(elder1))
	uassert.Equal(t, he3-1, honorOf(elder3))
	uassert.Equal(t, ra+score.Points(10, false), rating(alice))

	// An elder with negative honor can no longer judge.
	id2 := disputed(cur)
	uassert.AbortsContains(t, cur, "negative honor", func() { vote(cur, elder3, id2, "no") })
}

func TestDisputeNoVotesOrTieAnnuls(cur realm, t *testing.T) {
	setup(cur)
	for _, votes := range [][]string{nil, {"yes", "no"}} {
		id := newQuestion(cur)
		forecast(cur, alice, id, 70)
		ra := rating(alice)
		wait(240)
		report(cur, rep, id, "yes", bond)
		challenge(cur, chal, id, "no", bond)
		jurors := []address{elder1, elder2}
		for i, v := range votes {
			vote(cur, jurors[i], id, v)
		}
		repBefore, chalBefore := ugnot(rep), ugnot(chal)
		wait(600)
		finalize(cur, id)
		q := getQuestion(id)
		uassert.Equal(t, Invalid.String(), q.Final.String())
		uassert.Equal(t, "annulled", q.status(now()))
		uassert.Equal(t, repBefore+bond, ugnot(rep), "refunded")
		uassert.Equal(t, chalBefore+bond, ugnot(chal), "refunded")
		uassert.Equal(t, ra, rating(alice), "annulled questions are not scored")
	}
}

func TestJuryPicksThirdOutcome(cur realm, t *testing.T) {
	setup(cur)
	id := disputed(cur)
	e1, e2 := ugnot(elder1), ugnot(elder2)
	vote(cur, elder1, id, "invalid")
	vote(cur, elder2, id, "invalid")
	wait(600)
	finalize(cur, id)
	uassert.Equal(t, Invalid.String(), getQuestion(id).Final.String())
	uassert.Equal(t, e1+bond, ugnot(elder1), "both deposits go to the jury")
	uassert.Equal(t, e2+bond, ugnot(elder2))
}

// A player earns jury rights by forecasting well; RequireName adds a
// sybil cost on top.
func TestJuryByLevel(cur realm, t *testing.T) {
	setup(cur)
	seer := testutils.TestAddress("seer")
	for i := 0; i < 5; i++ { // 5 x 2499 points reaches level 3
		id := newQuestion(cur)
		forecast(cur, seer, id, 99)
		wait(240)
		report(cur, rep, id, "yes", bond)
		wait(600)
		finalize(cur, id)
	}
	uassert.Equal(t, 3, score.Level(rating(seer)))

	id := disputed(cur)
	setParams(cur, admin, bond, 600, 600, 3600, 3, true)
	ok, why := CanJudge(seer, id)
	uassert.False(t, ok)
	uassert.Equal(t, "jurors need a registered username", why)
	setParams(cur, admin, bond, 600, 600, 3600, 3, false)
	vote(cur, seer, id, "no")
}

func TestStaleQuestionIsAnnulled(cur realm, t *testing.T) {
	setup(cur)
	id := newQuestion(cur)
	// Shortening the stale window later does not affect this question.
	setParams(cur, admin, bond, 600, 600, 60, 3, false)
	defer setParams(cur, admin, bond, 600, 600, 3600, 3, false)
	wait(240 + 120)
	uassert.AbortsContains(t, cur, "waiting for a report", func() { finalize(cur, id) })
	wait(3600)
	finalize(cur, id)
	q := getQuestion(id)
	uassert.Equal(t, Invalid.String(), q.Final.String())
	uassert.Equal(t, "nobody reported it in time", q.Note)
}

func TestAdmin(cur realm, t *testing.T) {
	setup(cur)
	uassert.AbortsContains(t, cur, "windows must be", func() { setParams(cur, admin, bond, 10, 600, 600, 3, false) })
	uassert.AbortsContains(t, cur, "juryMinLevel", func() { setParams(cur, admin, bond, 600, 600, 600, 0, false) })
	uassert.AbortsContains(t, cur, "bond must not be negative", func() { setParams(cur, admin, -1, 600, 600, 600, 3, false) })

	// Params are copied into a question when it is asked.
	setParams(cur, admin, 0, 600, 600, 3600, 3, false)
	id := newQuestion(cur)
	setParams(cur, admin, bond, 600, 600, 3600, 3, false)
	uassert.Equal(t, int64(0), getQuestion(id).Bond)
	wait(240)
	uassert.AbortsWithMessage(t, cur, "no deposit is required", func() { report(cur, rep, id, "no", 1) })
	report(cur, rep, id, "no", 0)

	old := admin
	transferAdmin(cur, old, alice)
	uassert.AbortsWithMessage(t, cur, "admin only", func() { removeHost(cur, old, host) })
	removeHost(cur, alice, host)
	uassert.AbortsWithMessage(t, cur, "only hosts can ask questions", func() { newQuestion(cur) })
	transferAdmin(cur, alice, old)
	addHost(cur, old, host)
}

func TestLeaderboardOrder(t *testing.T) {
	uassert.True(t, ratingKey(-5) < ratingKey(0))
	uassert.True(t, ratingKey(0) < ratingKey(7))
	uassert.True(t, ratingKey(-7301) < ratingKey(-2))
	uassert.True(t, ratingKey(2499) < ratingKey(1<<40))
}

// The leaderboard holds each scored player once, and nobody unscored.
func TestBoardHoldsScoredPlayersOnce(cur realm, t *testing.T) {
	setup(cur)
	lurker := testutils.TestAddress("lurker")
	a := newQuestion(cur)
	b := newQuestion(cur)
	open := newQuestion(cur)
	forecast(cur, alice, a, 80)
	forecast(cur, alice, b, 30)
	forecast(cur, lurker, open, 50)
	wait(240)
	report(cur, rep, a, "yes", bond)
	report(cur, rep, b, "no", bond)
	wait(600)
	finalize(cur, a)
	finalize(cur, b)

	entries := map[address]int{}
	board.Iterate("", "", func(_ string, v any) bool {
		entries[v.(address)]++
		return false
	})
	uassert.Equal(t, 1, entries[alice])
	uassert.Equal(t, 0, entries[lurker])
	uassert.Equal(t, 0, entries[rep]) // honor alone does not put you on the board
	uassert.True(t, board.Has(ratingKey(rating(alice))+alice.String()))
}

// Settlement pays out at once; scoring a big question takes several calls.
func TestScoringInBatches(cur realm, t *testing.T) {
	setup(cur)
	id := newQuestion(cur)
	n := ScoreBatch*2 + 5
	for i := 0; i < n; i++ {
		forecast(cur, testutils.TestAddress("crowd"+strconv.Itoa(i)), id, 70)
	}
	wait(240)
	report(cur, rep, id, "yes", bond)
	wait(600)
	before := ugnot(rep)
	finalize(cur, id)
	uassert.Equal(t, int64(bond), ugnot(rep)-before) // the deposit is paid with the first batch
	q := getQuestion(id)
	uassert.Equal(t, ScoreBatch, q.scored)
	uassert.Equal(t, strconv.Itoa(id), NeedsScoring())
	uassert.True(t, strings.Contains(Render("q/"+strconv.Itoa(id)), `<gno-form exec="Score">`))

	scoreNext(cur, nobody, id)
	scoreNext(cur, nobody, id)
	uassert.Equal(t, n, q.scored)
	uassert.Equal(t, "", NeedsScoring())
	uassert.AbortsContains(t, cur, "nothing left to score", func() { scoreNext(cur, nobody, id) })
	// every forecaster was scored exactly once: 70% on YES is +1600
	for i := 0; i < n; i++ {
		p := getPlayer(testutils.TestAddress("crowd" + strconv.Itoa(i)))
		uassert.Equal(t, 1, p.Scored)
		uassert.Equal(t, int64(1600), p.Rating)
	}
	uassert.False(t, strings.Contains(Render("q/"+strconv.Itoa(id)), `<gno-form exec="Score">`))
}

func TestRealmAddress(t *testing.T) {
	uassert.Equal(t, hallAddr.String(), RealmAddress())
}

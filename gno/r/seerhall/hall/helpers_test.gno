package hall

import (
	"chain"
	"chain/banker"
	"testing"
	"time"

	"gno.land/p/nt/testutils/v0"
)

// testing.SetRealm applies to the frame that calls it, so every helper
// below sets the signer and makes the realm call in the same function.

const bond = 1_000_000

var (
	hallAddr = chain.PackageAddress("gno.land/r/seerhall/hall")

	theAdmin = testutils.TestAddress("admin")
	host     = testutils.TestAddress("host")
	alice    = testutils.TestAddress("alice")
	bob      = testutils.TestAddress("bob")
	carol    = testutils.TestAddress("carol")
	rep      = testutils.TestAddress("reporter")
	chal     = testutils.TestAddress("challenger")
	elder1   = testutils.TestAddress("elder1")
	elder2   = testutils.TestAddress("elder2")
	elder3   = testutils.TestAddress("elder3")
	nobody   = testutils.TestAddress("nobody")
)

// send sets the coins attached to the next call (context-wide, unlike
// SetRealm, so it can live in a helper).
func send(deposit int64) {
	if deposit == 0 {
		testing.SetOriginSend(chain.Coins{})
		return
	}
	coins := chain.Coins{chain.NewCoin("ugnot", deposit)}
	testing.SetOriginSend(coins)
	// The test context does not move coins: credit the hall as the bank would.
	testing.IssueCoins(hallAddr, coins)
}

func ask(cur realm, who address, title, closeAt, resolveAt string) int {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	return Ask(cross(cur), title, "Resolves per the official announcement.", closeAt, resolveAt)
}

func forecast(cur realm, who address, id, prob int) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	Forecast(cross(cur), id, prob)
}

func forecastPaying(cur realm, who address, id, prob int) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(5)
	Forecast(cross(cur), id, prob)
}

func report(cur realm, who address, id int, o string, deposit int64) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(deposit)
	Report(cross(cur), id, o)
}

func reportFromRealm(cur realm, id int) {
	testing.SetRealm(testing.NewCodeRealm("gno.land/r/evil/proxy"))
	testing.SetOriginSend(chain.Coins{chain.NewCoin("ugnot", bond)})
	Report(cross(cur), id, "yes")
}

func challenge(cur realm, who address, id int, o string, deposit int64) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(deposit)
	Challenge(cross(cur), id, o)
}

func vote(cur realm, who address, id int, o string) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	Vote(cross(cur), id, o)
}

func finalize(cur realm, id int) {
	testing.SetRealm(testing.NewUserRealm(nobody))
	send(0)
	Finalize(cross(cur), id)
}

func scoreNext(cur realm, who address, id int) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	Score(cross(cur), id)
}

func addHost(cur realm, who, h address) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	AddHost(cross(cur), h)
}

func removeHost(cur realm, who, h address) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	RemoveHost(cross(cur), h)
}

func addElder(cur realm, who, e address) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	AddElder(cross(cur), e)
}

func setParams(cur realm, who address, b, challengeSecs, voteSecs, staleSecs int64, lvl int, name bool) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	SetParams(cross(cur), b, challengeSecs, voteSecs, staleSecs, lvl, name)
}

func transferAdmin(cur realm, who, to address) {
	testing.SetRealm(testing.NewUserRealm(who))
	send(0)
	TransferAdmin(cross(cur), to)
}

func wait(secs int64) { testing.SkipHeights(secs/5 + 1) }

func in(secs int64) string {
	return time.Now().Add(time.Duration(secs) * time.Second).UTC().Format(time.RFC3339)
}

func ugnot(a address) int64 { return banker.NewReadonlyBanker().GetCoins(a).AmountOf("ugnot") }

func rating(a address) int64 {
	if p := getPlayer(a); p != nil {
		return p.Rating
	}
	return 0
}

func honorOf(a address) int64 {
	if p := getPlayer(a); p != nil {
		return p.Honor
	}
	return 0
}

// setup makes host a host, seeds three elders and uses 10-minute windows.
// (No signer exists during a test's init, so the test picks the admin; on
// chain it is the deployer.)
func setup(cur realm) {
	if admin == "" {
		admin = theAdmin
	}
	addHost(cur, admin, host)
	addElder(cur, admin, elder1)
	addElder(cur, admin, elder2)
	addElder(cur, admin, elder3)
	setParams(cur, admin, bond, 600, 600, 3600, 3, false)
}

// newQuestion closes in 2 minutes and can be reported in 4.
func newQuestion(cur realm) int {
	return ask(cur, host, "Will the bridge reopen by March?", in(120), in(240))
}

// disputed returns a question reported YES by rep and challenged NO by chal.
func disputed(cur realm) int {
	id := newQuestion(cur)
	wait(240)
	report(cur, rep, id, "yes", bond)
	challenge(cur, chal, id, "no", bond)
	return id
}

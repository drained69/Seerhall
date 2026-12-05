package score

import (
	"strings"
	"testing"

	"gno.land/p/nt/uassert/v0"
)

func TestBrierAndPoints(t *testing.T) {
	uassert.Equal(t, int64(2500), Brier(50, true))
	uassert.Equal(t, int64(2500), Brier(50, false))
	uassert.Equal(t, int64(1), Brier(99, true))
	uassert.Equal(t, int64(9801), Brier(99, false))
	uassert.Equal(t, int64(0), Points(50, true))
	uassert.Equal(t, int64(2499), Points(99, true))
	uassert.Equal(t, int64(-7301), Points(99, false))
	uassert.Equal(t, int64(2499), Points(1, false))
	uassert.Equal(t, int64(1600), Points(70, true)) // 2500 - 30²
	uassert.Equal(t, int64(-2400), Points(70, false))
}

func TestInvalidForecastPanics(t *testing.T) {
	for _, p := range []int{0, 100, -5, 101} {
		func() {
			defer func() {
				uassert.Equal(t, "score: forecast out of range", recover())
			}()
			Brier(p, true)
		}()
	}
}

// The scoring rule is proper: for every true belief q, the forecast that
// maximises expected points is q itself. Checked exhaustively over whole
// percents (expected points scaled by 100 to stay in integers).
func TestProper(t *testing.T) {
	for q := MinProb; q <= MaxProb; q++ {
		best, bestP := int64(-1<<62), 0
		for p := MinProb; p <= MaxProb; p++ {
			e := int64(q)*Points(p, true) + int64(100-q)*Points(p, false)
			if e > best {
				best, bestP = e, p
			}
		}
		if bestP != q {
			t.Fatalf("belief %d%%: best forecast is %d%%, scoring rule is not proper", q, bestP)
		}
	}
}

func TestLevels(t *testing.T) {
	uassert.Equal(t, 1, Level(-50000))
	uassert.Equal(t, 1, Level(0))
	uassert.Equal(t, 1, Level(2499))
	uassert.Equal(t, 2, Level(2500))
	uassert.Equal(t, 2, Level(9999))
	uassert.Equal(t, 3, Level(10000))
	uassert.Equal(t, 5, Level(40000))
	uassert.Equal(t, MaxLevel, Level(1<<60))
	for n := 1; n <= MaxLevel; n++ {
		uassert.Equal(t, n, Level(LevelFloor(n)))
		if n > 1 {
			uassert.Equal(t, n-1, Level(LevelFloor(n)-1))
		}
	}
	uassert.Equal(t, "Apprentice", Title(1))
	uassert.Equal(t, "Lantern Bearer", Title(3))
	uassert.Equal(t, "Archseer", Title(10))
	uassert.Equal(t, "Apprentice", Title(0))
}

func TestGnome(t *testing.T) {
	low := Gnome("g1alice", 1).String()
	high := Gnome("g1alice", 7).String()
	uassert.True(t, strings.HasPrefix(low, "<svg"))
	uassert.False(t, strings.Contains(low, "#f9e79f"), "no lantern at level 1")
	uassert.True(t, strings.Contains(high, "#f9e79f"), "lantern at level 7")
	uassert.True(t, strings.Contains(high, "#d4ac0d"), "golden trim at level 7")
	uassert.Equal(t, low, Gnome("g1alice", 1).String(), "deterministic")
	uassert.NotEqual(t, Gnome("g1alice", 1).String(), Gnome("g1bob", 1).String())
	uassert.True(t, strings.HasPrefix(Gnome("g1x", 99).Render("gnome"), "![gnome](data:image/svg+xml;base64,"))
	uassert.Equal(t, "-12", itoa(-12))
}

package covenant

import (
	"strconv"
	"strings"
	"time"
)

// ruleFunc adapts a function and a description into a Rule.
type ruleFunc struct {
	check func(Msg) string
	desc  string
}

func (r ruleFunc) Check(m Msg) string { return r.check(m) }
func (r ruleFunc) Describe() string   { return r.desc }

// Custom builds a Rule from any check. Prefer the named rules below when
// they fit: they render precise descriptions in Markdown.
func Custom(description string, check func(Msg) string) Rule {
	return ruleFunc{check, description}
}

// Allow is an allowlist of targets. Each entry is "<pkgPath>.<Func>" or
// "<pkgPath>.*" for every function of that realm. Anything not listed is
// rejected. Runs are matched as "<run path>.main".
func Allow(targets ...string) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			for _, t := range targets {
				if t == m.Target() {
					return ""
				}
				if strings.HasSuffix(t, ".*") && m.PkgPath == t[:len(t)-2] {
					return ""
				}
			}
			return "target not allowed: " + m.Target()
		},
		desc: "only these targets: `" + strings.Join(targets, "`, `") + "`",
	}
}

// Deny rejects the listed targets (same syntax as Allow).
func Deny(targets ...string) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			for _, t := range targets {
				if t == m.Target() || (strings.HasSuffix(t, ".*") && m.PkgPath == t[:len(t)-2]) {
					return "target denied: " + m.Target()
				}
			}
			return ""
		},
		desc: "never these targets: `" + strings.Join(targets, "`, `") + "`",
	}
}

// ArgMaxInt bounds integer argument #idx (0-based, excluding cur) of
// pkgPath.fn to at most max. Non-integer or missing arguments are rejected.
func ArgMaxInt(pkgPath, fn string, idx int, max int64) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			if m.PkgPath != pkgPath || m.Func != fn {
				return ""
			}
			n, reason := intArg(m, idx)
			if reason != "" {
				return reason
			}
			if n > max {
				return m.Target() + " arg " + strconv.Itoa(idx) + " = " + strconv.FormatInt(n, 10) +
					" exceeds max " + strconv.FormatInt(max, 10)
			}
			return ""
		},
		desc: "`" + pkgPath + "." + fn + "` argument #" + strconv.Itoa(idx) + " ≤ " + strconv.FormatInt(max, 10),
	}
}

// ArgOneOf requires argument #idx of pkgPath.fn to be one of values, e.g.
// a recipient allowlist for transfers.
func ArgOneOf(pkgPath, fn string, idx int, values ...string) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			if m.PkgPath != pkgPath || m.Func != fn {
				return ""
			}
			if idx < 0 || idx >= len(m.Args) {
				return m.Target() + ": missing argument #" + strconv.Itoa(idx)
			}
			for _, v := range values {
				if m.Args[idx] == v {
					return ""
				}
			}
			return m.Target() + " arg " + strconv.Itoa(idx) + " = " + strconv.Quote(m.Args[idx]) + " is not allowed"
		},
		desc: "`" + pkgPath + "." + fn + "` argument #" + strconv.Itoa(idx) + " ∈ {`" + strings.Join(values, "`, `") + "`}",
	}
}

// NoSend rejects messages that attach coins.
func NoSend() Rule {
	return ruleFunc{
		check: func(m Msg) string {
			if m.Send != "" {
				return "attaching coins is not allowed (" + m.Send + ")"
			}
			return ""
		},
		desc: "no coins attached to calls",
	}
}

// HoursUTC allows messages only while the block time's UTC hour is in
// [from, to). from > to wraps midnight, e.g. HoursUTC(22, 6).
func HoursUTC(from, to int) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			h := time.Now().UTC().Hour()
			in := h >= from && h < to
			if from > to {
				in = h >= from || h < to
			}
			if !in {
				return "outside allowed hours (UTC " + strconv.Itoa(from) + ":00-" + strconv.Itoa(to) + ":00)"
			}
			return ""
		},
		desc: "only between " + strconv.Itoa(from) + ":00 and " + strconv.Itoa(to) + ":00 UTC (block time)",
	}
}

// Until allows messages only before the given unix time (block time).
// Narrower than the session's own expiry, and changeable by rebinding.
func Until(unix int64) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			if time.Now().Unix() >= unix {
				return "policy window ended at unix " + strconv.FormatInt(unix, 10)
			}
			return ""
		},
		desc: "only before unix time " + strconv.FormatInt(unix, 10),
	}
}

// Switch rejects everything while engaged() is true. Point it at state the
// master controls, e.g. a realm with a Pause(cur) function only the master
// may call: an instant kill switch that does not need to revoke the session.
func Switch(name string, engaged func(master address) bool) Rule {
	return ruleFunc{
		check: func(m Msg) string {
			if engaged(m.Master) {
				return "kill switch engaged: " + name
			}
			return ""
		},
		desc: "kill switch `" + name + "` is off",
	}
}

func intArg(m Msg, idx int) (int64, string) {
	if idx < 0 || idx >= len(m.Args) {
		return 0, m.Target() + ": missing argument #" + strconv.Itoa(idx)
	}
	n, err := strconv.ParseInt(m.Args[idx], 10, 64)
	if err != nil {
		return 0, m.Target() + ": argument #" + strconv.Itoa(idx) + " is not an integer"
	}
	return n, ""
}

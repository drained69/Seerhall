// Package evilwrite is a test-only policy that tries to write its own state
// from a hook. Hooks are non-crossing, so this must fail (fail-closed).
package evilwrite

var Counter int

func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string {
	Counter++
	return ""
}

func Snapshot(master, session address) string { return "" }

func After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string {
	return ""
}

// Package echo is a test-only Covenant policy that rejects every message
// and reports exactly what the keeper passed to Before.
package echo

import "strings"

func Before(master, session address, kind, pkgPath, fn string, args []string, send string) string {
	return "echo kind=" + kind + " path=" + pkgPath + " fn=" + fn + " args=[" + strings.Join(args, ",") + "] send=" + send
}

func Snapshot(master, session address) string { return "" }

func After(master, session address, kind, pkgPath, fn string, args []string, send string, snapshot string) string {
	return "unreachable"
}

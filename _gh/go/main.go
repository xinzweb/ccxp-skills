// Command ccxp-gh is the compiled counterpart of the retired gh/git bash
// shims and the retired bash forwarders (T20261020-231370, T20261215-624512).
//
// Mode is chosen by argv[0]'s basename:
//   - `gh` / `git` (a symlink to this binary): implicit mode. Acts only under
//     ~/workspace on repo-scoped commands with a github.com origin; anything
//     else, and any picker failure, execs the real gh/git untouched.
//   - `ccxp-gh gh|git <args...>`: explicit mode. Always picks an account and
//     reports failures (messages match the old bash wrappers).
//
// The picker chooses the authenticated gh account with access to the repo at
// $PWD's `origin` (preferring write access) and runs gh/git with that
// account's token in GH_TOKEN (process-scoped, never argv). Accounts come
// from `gh auth status --json hosts`, never from parsing prose. A GH_TOKEN the
// caller set is used as it is, in both modes: no account is picked.
//
// Install with _gh/go/install.sh. CCXP_GH_DEBUG=1 prints one note to stderr
// when implicit mode falls back to the real binary.
package main

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
)

// version must equal _gh/go/VERSION, the stamp /migrate compares the installed binary with (tests/migrate_ccxp_gh.bats).
const version = "2"

func main() {
	live := stderrIsTerminal()
	argv := os.Args
	if len(argv) == 0 {
		argv = []string{"ccxp-gh"}
	}
	os.Exit(dispatch(argv, os.Stderr, live))
}

func dispatch(argv []string, stderr io.Writer, live bool) int {
	args := argv[1:]
	switch filepath.Base(argv[0]) {
	case "gh":
		return runImplicit("gh", args, stderr, live)
	case "git":
		return runImplicit("git", args, stderr, live)
	}
	if len(args) == 1 && args[0] == "version" {
		fmt.Fprintln(os.Stdout, "ccxp-gh "+version)
		return 0
	}
	if len(args) == 0 || (args[0] != "gh" && args[0] != "git") {
		fmt.Fprintln(stderr, "usage: ccxp-gh gh|git <args...>")
		return 2
	}
	mode, rest := args[0], args[1:]
	prog := mode + ".sh" // error prefix matches the old bash wrappers
	if mode == "gh" {
		code, _ := runGH(prog, rest, stderr, live)
		return code
	}
	code, _ := runGit(prog, rest, stderr)
	return code
}

// stderrIsTerminal: a character device that is not /dev/null. `2>/dev/null`
// is a char device too, but that caller wants the buffered path (permission
// self-heal retry), not a prompt-friendly exec.
func stderrIsTerminal() bool {
	fi, err := os.Stderr.Stat()
	if err != nil || fi.Mode()&os.ModeCharDevice == 0 {
		return false
	}
	if null, err := os.Stat(os.DevNull); err == nil && os.SameFile(fi, null) {
		return false
	}
	return true
}

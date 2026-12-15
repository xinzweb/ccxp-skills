package main

import (
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
	"syscall"
)

// Implicit mode (argv[0]=gh|git) reproduces the retired ~/workspace/.bin
// bash shims: act only under ~/workspace on repo-scoped commands with a
// github.com origin; everything else execs the real binary. Unlike explicit
// mode, any picker failure also execs the real binary, so a plain `gh`/`git`
// gains no new failure mode.

func underWorkspace() bool {
	home := os.Getenv("HOME")
	cwd, err := os.Getwd()
	if home == "" || err != nil {
		return false
	}
	ws := home + "/workspace"
	return cwd == ws || strings.HasPrefix(cwd, ws+"/")
}

var ghSkip = map[string]bool{
	"auth": true, "config": true, "extension": true, "alias": true,
	"completion": true, "version": true, "help": true, "": true,
}

var gitRouted = map[string]bool{"push": true, "pull": true, "fetch": true, "ls-remote": true}

// routed decides whether implicit mode should try the picker at all: gh acts
// on any repo-scoped command inside a work tree whose origin is GitHub (direct
// or an SSH host alias); git only on push|pull|fetch|ls-remote, reading the
// origin through the leading repo-selecting global options.
func routed(mode string, args []string) bool {
	var pre []string
	if mode == "gh" {
		first := ""
		if len(args) > 0 {
			first = args[0]
		}
		if ghSkip[first] {
			return false
		}
		cmd, err := realCmd("git", "rev-parse", "--is-inside-work-tree")
		if err != nil || cmd.Run() != nil {
			return false
		}
	} else {
		var sub string
		pre, sub = parseGlobalOpts(args)
		if !gitRouted[sub] {
			return false
		}
	}
	url, err := originURL(pre)
	return err == nil && isGitHubOrigin(url)
}

func debugNote(stderr io.Writer, format string, a ...any) {
	if os.Getenv("CCXP_GH_DEBUG") == "1" {
		fmt.Fprintf(stderr, "ccxp-gh: "+format+"\n", a...)
	}
}

// execDepthEnv counts execReal hops. A copy (not a link) of the binary named
// gh/git on PATH is not recognised by isSelf; the counter turns the resulting
// exec loop into an error instead of a spin.
const execDepthEnv = "CCXP_GH_EXEC_DEPTH"

func execReal(name string, args []string, stderr io.Writer) int {
	depth, _ := strconv.Atoi(os.Getenv(execDepthEnv))
	if depth >= 16 {
		fmt.Fprintf(stderr, "ccxp-gh: exec loop: the real %s on PATH leads back to ccxp-gh (a copied binary?)\n", name)
		return 126
	}
	path, err := realBin(name)
	if err != nil {
		fmt.Fprintf(stderr, "ccxp-gh: %v\n", err)
		return 127
	}
	env := setEnv(baseEnv(), execDepthEnv, strconv.Itoa(depth+1))
	err = syscall.Exec(path, append([]string{name}, args...), env)
	fmt.Fprintf(stderr, "ccxp-gh: exec %s: %v\n", path, err)
	return 126
}

func runImplicit(mode string, args []string, stderr io.Writer, live bool) int {
	if os.Getenv(sentinelEnv) != "" || !underWorkspace() || !routed(mode, args) {
		return execReal(mode, args, stderr)
	}
	// Picker failures are captured, not shown: fall back to the real binary.
	var note strings.Builder
	var code int
	var ok bool
	if mode == "gh" {
		code, ok = runGH(mode, args, &note, live)
	} else {
		code, ok = runGit(mode, args, &note)
	}
	if ok {
		stderr.Write([]byte(note.String()))
		return code
	}
	debugNote(stderr, "picker failed (%s); using the real %s", strings.TrimSpace(note.String()), mode)
	return execReal(mode, args, stderr)
}

package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"syscall"
)

// resolve picks the account for the repo a command targets: target when the
// caller already knows it (gh -R / GH_REPO), else the origin seen through pre.
// The error text is the bash wrapper's message (without the program prefix).
func resolve(target string, pre []string) (slug, user string, err error) {
	slug = target
	if slug == "" {
		var serr error
		slug, serr = repoSlug(pre)
		if serr != nil {
			cwd, _ := os.Getwd()
			return "", "", errors.New("no github 'origin' remote in " + cwd)
		}
	}
	if !strings.Contains(slug, "/") {
		return "", "", errors.New("could not parse owner/repo from origin URL")
	}
	user, err = pickAccount(slug)
	if err != nil {
		if errors.Is(err, errNoAccount) {
			return "", "", errors.New("no authenticated gh account has access to " + slug + " (try: gh auth login)")
		}
		return "", "", err
	}
	return slug, user, nil
}

// exitCode follows bash: 128+N when the child died on signal N.
func exitCode(err error) int {
	if err == nil {
		return 0
	}
	var ee *exec.ExitError
	if errors.As(err, &ee) {
		if ws, ok := ee.Sys().(syscall.WaitStatus); ok && ws.Signaled() {
			return 128 + int(ws.Signal())
		}
		return ee.ExitCode()
	}
	return 127
}

// callerToken: a GH_TOKEN the caller set is used as it is, and no account is
// picked. The picker's own children carry the sentinel, so theirs is not one.
func callerToken() bool { return os.Getenv("GH_TOKEN") != "" && os.Getenv(sentinelEnv) == "" }

// runGH / runGit return (exit code, ok). ok=false means the pick or exec
// setup failed before the command ran (implicit mode then falls back to the
// real binary); when ok, the code is the command's.

func runGH(prog string, args []string, stderr io.Writer, live bool) (int, bool) {
	fail := func(msg string) (int, bool) {
		fmt.Fprintf(stderr, "%s: %s\n", prog, msg)
		return 1, false
	}
	if callerToken() {
		return execReal("gh", args, stderr), true
	}
	target, _ := targetSlug(args)
	slug, user, err := resolve(target, nil)
	if err != nil {
		return fail(err.Error())
	}
	tok, err := tokenFor(user)
	if err != nil {
		return fail("could not read token for account " + user)
	}
	ghPath, err := realBin("gh")
	if err != nil {
		return fail(err.Error())
	}
	if live {
		// A terminal wants prompts and progress live: exec, no retry.
		err = syscall.Exec(ghPath, append([]string{"gh"}, args...), envWithToken(tok))
		return fail("exec gh: " + err.Error())
	}
	// stdout streams through; stderr is buffered and relayed after the
	// command (like the bash wrapper) so a permission failure can be retried.
	attempt := func(tok string) (int, []byte) {
		var eb bytes.Buffer
		cmd := exec.Command(ghPath, args...)
		cmd.Env = envWithToken(tok)
		cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, &eb
		return exitCode(cmd.Run()), eb.Bytes()
	}
	status, eb := attempt(tok)
	if status != 0 && permissionError(string(eb)) {
		cacheInvalidate(slug, user)
		if ru, err := pickAccount(slug); err == nil && ru != user {
			if rt, err := tokenFor(ru); err == nil {
				status, eb = attempt(rt)
			}
		}
	}
	stderr.Write(eb)
	return status, true
}

func runGit(prog string, args []string, stderr io.Writer) (int, bool) {
	fail := func(msg string) (int, bool) {
		fmt.Fprintf(stderr, "%s: %s\n", prog, msg)
		return 1, false
	}
	pre, _ := parseGlobalOpts(args)
	// An SSH host alias origin (git@github-<alias>:o/r) keeps ssh: plain git,
	// no token, no remote rewrite, no credential wiring (T20261211-329948).
	if url, uerr := originURL(pre); uerr == nil && isAliasHost(url) {
		return execReal("git", args, stderr), true
	}
	if callerToken() {
		// git asks gh for the password, and gh answers with that token
		if url, uerr := originURL(pre); uerr == nil && isGitHubOrigin(url) {
			wireCredentials(pre)
		}
		return execReal("git", args, stderr), true
	}
	_, user, err := resolve("", pre)
	if err != nil {
		return fail(err.Error())
	}
	wireCredentials(pre) // after a successful pick, before the token read (as in git.sh)
	tok, err := tokenFor(user)
	if err != nil {
		return fail("could not read token for account " + user)
	}
	path, err := realBin("git")
	if err != nil {
		return fail(err.Error())
	}
	// exec: token reaches git via environment only, never argv.
	err = syscall.Exec(path, append([]string{"git"}, args...), envWithToken(tok))
	return fail("exec git: " + err.Error())
}

// Repo-local config only; errors swallowed, like _git_wire_credentials.
func wireCredentials(pre []string) {
	for _, a := range [][]string{
		{"--unset-all", "credential.helper"},
		{"--add", "credential.helper", ""},
		{"--add", "credential.helper", "!gh auth git-credential"},
		{"--unset-all", "url.https://github.com/.insteadOf"},
		{"--add", "url.https://github.com/.insteadOf", "git@github.com:"},
		{"--add", "url.https://github.com/.insteadOf", "ssh://git@github.com/"},
	} {
		if cmd, err := realCmd("git", append(append(append([]string{}, pre...), "config", "--local"), a...)...); err == nil {
			cmd.Run()
		}
	}
}

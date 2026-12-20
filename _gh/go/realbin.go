package main

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
)

// sentinelEnv marks every child/exec'd real binary. When it is already set,
// implicit mode (argv[0]=gh|git) execs the real binary directly and never
// re-picks: this stops gh-to-git and git-to-credential-helper chains from
// recursing into the picker. Known trade-off: a hook or `git rebase -x` that
// runs gh/git inside such a child also skips the picker (plain real binary).
// Explicit mode (`ccxp-gh gh ...`) ignores it.
const sentinelEnv = "CCXP_GH_ACTIVE"

var fallbackDirs = []string{"/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"}

// isSelf reports whether the file at path is this very binary (same file via
// symlink or hard link).
func isSelf(path string) bool {
	exe, err := os.Executable()
	if err != nil {
		return false
	}
	if a, err := filepath.EvalSymlinks(path); err == nil {
		if b, err := filepath.EvalSymlinks(exe); err == nil && a == b {
			return true
		}
	}
	fa, err1 := os.Stat(path)
	fb, err2 := os.Stat(exe)
	return err1 == nil && err2 == nil && os.SameFile(fa, fb)
}

// isOldShim reports whether path is one of the retired bash PATH shims
// (the retired bash shim templates). While such a shim is still on PATH it would re-enter the
// picker for our own probes and override their GH_TOKEN, so it is skipped.
func isOldShim(path string) bool {
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()
	head := make([]byte, 400)
	n, _ := f.Read(head)
	return strings.HasPrefix(string(head[:n]), "#!") && strings.Contains(string(head[:n]), "PATH shim for")
}

func usable(path string) bool {
	fi, err := os.Stat(path) // follows symlinks; a dangling link fails here
	return err == nil && fi.Mode().IsRegular() && fi.Mode()&0o111 != 0
}

// realBin finds the real `gh` or `git`, never ourselves. EVERY exec in this
// program goes through it: a bare PATH lookup would find our own symlink
// first and fork-bomb. CCXP_REAL_GH / CCXP_REAL_GIT override (tests).
func realBin(name string) (string, error) {
	if v := os.Getenv("CCXP_REAL_" + strings.ToUpper(name)); v != "" {
		return v, nil
	}
	dirs := filepath.SplitList(os.Getenv("PATH"))
	dirs = append(dirs, fallbackDirs...)
	for _, d := range dirs {
		if d == "" {
			continue
		}
		// ccw wrapper dirs may point back at our link as their "real git".
		if strings.HasPrefix(filepath.Base(d), "ccw-git-") {
			continue
		}
		c := filepath.Join(d, name)
		if usable(c) && !isSelf(c) && !isOldShim(c) {
			return c, nil
		}
	}
	return "", errors.New("real " + name + " not found")
}

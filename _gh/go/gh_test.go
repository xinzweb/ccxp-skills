package main

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestParseSlug(t *testing.T) {
	for in, want := range map[string]string{
		"git@github-personal:someuser/somerepo.git": "someuser/somerepo",
		"git@github-work:acme/widgets":              "acme/widgets",
		"git@github.com:owner/repo.git":             "owner/repo",
		"https://github.com/owner/repo.git":         "owner/repo",
		"https://github.com/owner/repo":             "owner/repo",
		"https://user@github.com/owner/repo.git":    "owner/repo",
		"ssh://git@github.com/owner/repo.git":       "owner/repo",
		"git://github.com/owner/repo.git":           "owner/repo",
	} {
		if got := parseSlug(in); got != want {
			t.Errorf("parseSlug(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestParseAccounts(t *testing.T) {
	doc := `{"hosts":{"github.com":[
	 {"state":"success","active":true,"login":"alice"},
	 {"state":"error","active":false,"login":"dead"},
	 {"state":"success","active":false,"login":"bob"}],
	 "ghe.example.com":[{"state":"success","login":"other"}]}}`
	got, err := parseAccounts([]byte(doc))
	if err != nil || strings.Join(got, ",") != "alice,bob" {
		t.Fatalf("got %v, %v; want alice,bob (state success, github.com only, order kept)", got, err)
	}
	if got, _ := parseAccounts([]byte(`{"hosts":{}}`)); len(got) != 0 {
		t.Errorf("missing host should yield no accounts, got %v", got)
	}
	if _, err := parseAccounts([]byte("Logged in to github.com account x")); err == nil {
		t.Error("prose must not parse as JSON")
	}
}

func TestPermissionError(t *testing.T) {
	for _, s := range []string{"GraphQL: must be a collaborator (x)", "Resource not accessible by integration", "HTTP 403", "requires push access", "must have write access"} {
		if !permissionError(s) {
			t.Errorf("%q should be permission-shaped", s)
		}
	}
	for _, s := range []string{"HTTP 500: boom", "HTTP 404 Not Found", ""} {
		if permissionError(s) {
			t.Errorf("%q should not be permission-shaped", s)
		}
	}
}

func fakeEnv(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	src, err := os.ReadFile("../../tests/fixtures/gh/fake-gh.sh")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "gh"), src, 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("TMPDIR", dir)
	t.Setenv("USER", "gotest")
	return dir
}

func TestCacheRoundTrip(t *testing.T) {
	fakeEnv(t)
	if cacheFile() == "" || !strings.HasSuffix(cacheFile(), "/.gh-account-cache-gotest") {
		t.Fatalf("cache path %q", cacheFile())
	}
	cacheAppend("o/r", "alice")
	cacheAppend("o/r", "bob")
	cacheAppend("o/x", "carol")
	if got := cacheLookup("o/r"); got != "alice" {
		t.Errorf("first match wins, got %q", got)
	}
	cacheInvalidate("o/r", "alice")
	if got := cacheLookup("o/r"); got != "bob" {
		t.Errorf("after invalidate got %q, want bob", got)
	}
	if got := cacheLookup("o/x"); got != "carol" {
		t.Errorf("unrelated entry lost, got %q", got)
	}
}

func TestPickPrefersWrite(t *testing.T) {
	fakeEnv(t)
	t.Setenv("FAKE_GH_ACCOUNTS", "alice bob")
	t.Setenv("FAKE_GH_PERM", "alice-token:false bob-token:true")
	u, err := pickAccount("o/r")
	if err != nil || u != "bob" {
		t.Fatalf("got %q, %v; want bob (write beats earlier read-only)", u, err)
	}
	if cacheLookup("o/r") != "bob" {
		t.Error("pick not cached")
	}
}

func TestPickReadFallbackAndNone(t *testing.T) {
	fakeEnv(t)
	t.Setenv("FAKE_GH_ACCOUNTS", "alice")
	t.Setenv("FAKE_GH_PERM", "alice-token:false")
	if u, err := pickAccount("o/r"); err != nil || u != "alice" {
		t.Fatalf("read-only fallback: got %q, %v", u, err)
	}
	t.Setenv("FAKE_GH_PERM", "")
	if _, err := pickAccount("o/none"); err != errNoAccount {
		t.Fatalf("want errNoAccount, got %v", err)
	}
}

func TestInvalidAccountSkipped(t *testing.T) {
	fakeEnv(t)
	t.Setenv("FAKE_GH_ACCOUNTS", "dead alice")
	t.Setenv("FAKE_GH_INVALID", "dead")
	t.Setenv("FAKE_GH_PERM", "dead-token:true alice-token:true")
	if u, err := pickAccount("o/r"); err != nil || u != "alice" {
		t.Fatalf("got %q, %v; want alice (non-success state skipped, stdout parsed despite exit 1)", u, err)
	}
}

func TestJSONUnsupported(t *testing.T) {
	fakeEnv(t)
	t.Setenv("FAKE_GH_NO_JSON", "1")
	if _, err := pickAccount("o/r"); err != errJSONUnsupported {
		t.Fatalf("want errJSONUnsupported, got %v", err)
	}
}

func TestEnvWithTokenReplaces(t *testing.T) {
	t.Setenv("GH_TOKEN", "old")
	n := 0
	for _, kv := range envWithToken("new") {
		if strings.HasPrefix(kv, "GH_TOKEN=") {
			n++
			if kv != "GH_TOKEN=new" {
				t.Errorf("got %q", kv)
			}
		}
	}
	if n != 1 {
		t.Errorf("GH_TOKEN appears %d times", n)
	}
}

func TestDispatchUsageAndVersion(t *testing.T) {
	var b bytes.Buffer
	if dispatch([]string{"ccxp-gh"}, &b, false) != 2 || !strings.Contains(b.String(), "usage") {
		t.Error("expected usage error")
	}
	if dispatch([]string{"ccxp-gh", "nope"}, &b, false) != 2 {
		t.Error("bad mode must be a usage error")
	}
	if dispatch([]string{"ccxp-gh", "version"}, &b, false) != 0 {
		t.Error("version must exit 0")
	}
}

// --- real-binary lookup (review finding: bare lookups fork-bomb) -------------

func chdir(t *testing.T, dir string) {
	t.Helper()
	old, _ := os.Getwd()
	if err := os.Chdir(dir); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { os.Chdir(old) })
}

func writeExe(t *testing.T, path, body string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(body), 0o755); err != nil {
		t.Fatal(err)
	}
}

func TestRealBinSkipsOwnSymlink(t *testing.T) {
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	first, second := t.TempDir(), t.TempDir()
	if err := os.Symlink(exe, filepath.Join(first, "gh")); err != nil {
		t.Fatal(err)
	}
	writeExe(t, filepath.Join(second, "gh"), "#!/bin/sh\n")
	t.Setenv("PATH", first+string(os.PathListSeparator)+second)
	got, err := realBin("gh")
	if err != nil || got != filepath.Join(second, "gh") {
		t.Fatalf("got %q, %v; want %q (own symlink first on PATH must be skipped)", got, err, filepath.Join(second, "gh"))
	}
}

func TestRealBinSkipsDanglingAndNonExecutable(t *testing.T) {
	a, b, c := t.TempDir(), t.TempDir(), t.TempDir()
	os.Symlink(filepath.Join(a, "missing"), filepath.Join(a, "gh"))
	os.WriteFile(filepath.Join(b, "gh"), []byte("x"), 0o644)
	writeExe(t, filepath.Join(c, "gh"), "#!/bin/sh\n")
	t.Setenv("PATH", strings.Join([]string{a, b, c}, string(os.PathListSeparator)))
	if got, err := realBin("gh"); err != nil || got != filepath.Join(c, "gh") {
		t.Fatalf("got %q, %v", got, err)
	}
}

func TestRealBinSkipsCcwWrapperDirsAndOverride(t *testing.T) {
	root := t.TempDir()
	ccw, real := filepath.Join(root, "ccw-git-123"), filepath.Join(root, "real")
	os.Mkdir(ccw, 0o755)
	os.Mkdir(real, 0o755)
	writeExe(t, filepath.Join(ccw, "git"), "#!/bin/sh\n")
	writeExe(t, filepath.Join(real, "git"), "#!/bin/sh\n")
	t.Setenv("PATH", ccw+string(os.PathListSeparator)+real)
	if got, _ := realBin("git"); got != filepath.Join(real, "git") {
		t.Fatalf("ccw wrapper dir not skipped: %q", got)
	}
	t.Setenv("CCXP_REAL_GIT", "/x/override")
	if got, _ := realBin("git"); got != "/x/override" {
		t.Fatalf("override ignored: %q", got)
	}
}

func TestBaseEnvSetsSentinelOnce(t *testing.T) {
	t.Setenv(sentinelEnv, "1")
	n := 0
	for _, kv := range baseEnv() {
		if strings.HasPrefix(kv, sentinelEnv+"=") {
			n++
		}
	}
	if n != 1 {
		t.Errorf("sentinel appears %d times", n)
	}
}

// --- implicit routing parity with the retired bash shims ----------------------

func repoWithOrigin(t *testing.T, home, origin string) string {
	t.Helper()
	dir := filepath.Join(home, "workspace", "r")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	for _, a := range [][]string{{"init", "-q", "."}, {"remote", "add", "origin", origin}} {
		cmd := exec.Command("git", a...)
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", a, err, out)
		}
	}
	chdir(t, dir)
	return dir
}

func TestRouted(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	repoWithOrigin(t, home, "git@github.com:o/r.git")
	for _, c := range []struct {
		mode string
		args []string
		want bool
	}{
		{"gh", []string{}, false},
		{"gh", []string{"-R", "x", "pr", "list"}, true}, // flag first: routed, like the shim
		{"gh", []string{"pr", "list"}, true},
		{"gh", []string{"auth", "status"}, false},
		{"gh", []string{"config", "get", "x"}, false},
		{"gh", []string{"version"}, false},
		{"git", []string{"push"}, true},
		{"git", []string{"pull"}, true},
		{"git", []string{"fetch"}, true},
		{"git", []string{"ls-remote"}, true},
		{"git", []string{"status"}, false},
		{"git", []string{"commit"}, false},
	} {
		if got := routed(c.mode, c.args); got != c.want {
			t.Errorf("routed(%s %v) = %v, want %v", c.mode, c.args, got, c.want)
		}
	}
}

func TestRoutedNonGithubOrigin(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	repoWithOrigin(t, home, "https://gitlab.com/o/r.git")
	if routed("gh", []string{"pr", "list"}) || routed("git", []string{"push"}) {
		t.Error("non-github origin must not be routed")
	}
}

func TestUnderWorkspace(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	os.MkdirAll(filepath.Join(home, "workspace", "a"), 0o755)
	os.MkdirAll(filepath.Join(home, "workspace2"), 0o755)
	chdir(t, filepath.Join(home, "workspace", "a"))
	if !underWorkspace() {
		t.Error("~/workspace/a is under workspace")
	}
	chdir(t, filepath.Join(home, "workspace2"))
	if underWorkspace() {
		t.Error("~/workspace2 must not match the prefix")
	}
	chdir(t, home)
	if underWorkspace() {
		t.Error("$HOME itself is not under workspace")
	}
}

// Implicit mode with a failing picker must hand over to the real binary, with
// the real exit code, instead of dying: run in a subprocess because the
// fall-through is a syscall.Exec.
func TestImplicitFallsThroughWhenNoAccount(t *testing.T) {
	if os.Getenv("CCXP_TEST_IMPLICIT") == "1" {
		os.Exit(dispatch([]string{"gh", "pr", "list"}, os.Stderr, false))
	}
	home := t.TempDir()
	dir := fakeEnv(t)
	t.Setenv("HOME", home)
	repoWithOrigin(t, home, "https://github.com/o/r.git")
	// fake gh: no account has access -> picker fails -> real (fake) gh runs bare.
	t.Setenv("FAKE_GH_ACCOUNTS", "alice")
	t.Setenv("FAKE_GH_PERM", "")
	t.Setenv("FAKE_GH_CALLLOG", filepath.Join(dir, "log"))
	t.Setenv("CCXP_TEST_IMPLICIT", "1")
	out, err := exec.Command(os.Args[0], "-test.run=TestImplicitFallsThroughWhenNoAccount").CombinedOutput()
	if err != nil && !strings.Contains(string(out), "permission") {
		t.Logf("exit: %v", err)
	}
	log, _ := os.ReadFile(filepath.Join(dir, "log"))
	if !strings.Contains(string(log), "pr list | GH_TOKEN=\n") {
		t.Fatalf("real gh was not run bare after a picker failure; out=%q log=%q", out, log)
	}
}

func TestImplicitSentinelSkipsPicker(t *testing.T) {
	if os.Getenv("CCXP_TEST_IMPLICIT2") == "1" {
		os.Exit(dispatch([]string{"gh", "pr", "list"}, os.Stderr, false))
	}
	home := t.TempDir()
	dir := fakeEnv(t)
	t.Setenv("HOME", home)
	repoWithOrigin(t, home, "https://github.com/o/r.git")
	t.Setenv("FAKE_GH_ACCOUNTS", "alice")
	t.Setenv("FAKE_GH_PERM", "alice-token:true")
	t.Setenv("FAKE_GH_WRITE_OK", "alice-token")
	t.Setenv("FAKE_GH_CALLLOG", filepath.Join(dir, "log"))
	t.Setenv(sentinelEnv, "1")
	t.Setenv("CCXP_TEST_IMPLICIT2", "1")
	exec.Command(os.Args[0], "-test.run=TestImplicitSentinelSkipsPicker").Run()
	log, _ := os.ReadFile(filepath.Join(dir, "log"))
	if strings.TrimSpace(string(log)) != "pr list | GH_TOKEN=" {
		t.Fatalf("sentinel set: expected exactly one bare gh call, got %q", log)
	}
}

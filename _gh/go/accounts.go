package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"strings"
)

const ghHost = "github.com"

var errJSONUnsupported = errors.New("this gh does not support `gh auth status --json` (upgrade gh)")

type authEntry struct {
	Login  string `json:"login"`
	State  string `json:"state"`
	Active bool   `json:"active"`
}

// parseAccounts extracts usable logins for github.com from the
// `gh auth status --json hosts` document: state "success" only, in order.
func parseAccounts(doc []byte) ([]string, error) {
	var v struct {
		Hosts map[string][]authEntry `json:"hosts"`
	}
	if err := json.Unmarshal(doc, &v); err != nil {
		return nil, err
	}
	var logins []string
	for _, e := range v.Hosts[ghHost] {
		if e.State == "success" && e.Login != "" {
			logins = append(logins, e.Login)
		}
	}
	return logins, nil
}

// listAccounts parses stdout regardless of exit status: gh exits non-zero
// when any stored token is invalid, yet still prints the document.
func listAccounts() ([]string, error) {
	cmd, err := realCmd("gh", "auth", "status", "--json", "hosts")
	if err != nil {
		return nil, err
	}
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	runErr := cmd.Run()
	if stdout.Len() == 0 {
		if strings.Contains(stderr.String(), "unknown flag") || strings.Contains(stderr.String(), "--json") {
			return nil, errJSONUnsupported
		}
		if runErr != nil {
			return nil, nil // nothing authenticated -> caller reports "no account"
		}
	}
	return parseAccounts(stdout.Bytes())
}

func tokenFor(user string) (string, error) {
	cmd, err := realCmd("gh", "auth", "token", "--user", user)
	if err != nil {
		return "", err
	}
	out, err := cmd.Output()
	if err != nil {
		return "", err
	}
	tok := strings.TrimSpace(string(out))
	if tok == "" {
		return "", errors.New("empty token")
	}
	return tok, nil
}

// baseEnv is the environment for every child: the sentinel set, once.
func baseEnv() []string { return setEnv(os.Environ(), sentinelEnv, "1") }

// setEnv replaces (never duplicates) key in env.
func setEnv(env []string, key, val string) []string {
	var out []string
	for _, kv := range env {
		if !strings.HasPrefix(kv, key+"=") {
			out = append(out, kv)
		}
	}
	return append(out, key+"="+val)
}

// envWithToken returns the child environment with GH_TOKEN replaced.
func envWithToken(tok string) []string { return setEnv(baseEnv(), "GH_TOKEN", tok) }

// realCmd builds a command for the real gh/git (never ourselves) with the
// sentinel in its env.
func realCmd(name string, args ...string) (*exec.Cmd, error) {
	path, err := realBin(name)
	if err != nil {
		return nil, err
	}
	cmd := exec.Command(path, args...)
	cmd.Env = baseEnv()
	return cmd, nil
}

package main

import (
	"regexp"
	"strings"
)

var (
	slugSchemeRe = regexp.MustCompile(`^[a-z]+://([^@/]+@)?[^/]+/`)
	slugScpRe    = regexp.MustCompile(`^[^/:]+@[^:]+:`)
	slugGitRe    = regexp.MustCompile(`\.git$`)
)

// parseSlug mirrors _gh_repo_slug's three sed rules, applied in order.
func parseSlug(url string) string {
	s := slugSchemeRe.ReplaceAllString(url, "")
	s = slugScpRe.ReplaceAllString(s, "")
	return slugGitRe.ReplaceAllString(s, "")
}

func repoSlug() (string, error) {
	url, err := originURL()
	if err != nil {
		return "", err
	}
	return parseSlug(url), nil
}

func originURL() (string, error) {
	cmd, err := realCmd("git", "remote", "get-url", "origin")
	if err != nil {
		return "", err
	}
	out, err := cmd.Output()
	if err != nil {
		return "", err
	}
	return strings.TrimRight(string(out), "\r\n"), nil
}

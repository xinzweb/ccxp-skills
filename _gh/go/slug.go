package main

import (
	"os"
	"path"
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

// repoSlug is the slug of the repo whose origin `git <pre...>` sees.
func repoSlug(pre []string) (string, error) {
	url, err := originURL(pre)
	if err != nil {
		return "", err
	}
	return parseSlug(url), nil
}

// originURL reads `git <pre...> remote get-url origin`; pre holds the leading
// repo-selecting git global options (-C dir, -c k=v, --git-dir, --work-tree).
func originURL(pre []string) (string, error) {
	cmd, err := realCmd("git", append(append([]string{}, pre...), "remote", "get-url", "origin")...)
	if err != nil {
		return "", err
	}
	out, err := cmd.Output()
	if err != nil {
		return "", err
	}
	return strings.TrimRight(string(out), "\r\n"), nil
}

var targetSlugRe = regexp.MustCompile(`^[^/\s]+/[^/\s]+$`)

// targetSlug is the repo a gh command targets by flag or env: `-R X` /
// `--repo X` / `--repo=X` / `-RX` in args (scanning stops at `--`), else
// $GH_REPO (T20261211-106051, mirrors the old _gh_target_slug). HOST/OWNER/REPO
// loses the host. ok=false means neither names an owner/repo-shaped value, so
// the caller falls back to origin.
func targetSlug(args []string) (string, bool) {
	slug := ""
scan:
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--":
			break scan
		case a == "-R" || a == "--repo":
			if i+1 < len(args) {
				slug = args[i+1]
			}
			break scan
		case strings.HasPrefix(a, "--repo="):
			slug = strings.TrimPrefix(a, "--repo=")
			break scan
		case strings.HasPrefix(a, "-R") && len(a) > 2:
			slug = a[2:]
			break scan
		}
	}
	if slug == "" {
		slug = os.Getenv("GH_REPO")
	}
	if slug == "" {
		return "", false
	}
	slug = strings.TrimSuffix(slug, ".git")
	if i := strings.Index(slug, "://"); i >= 0 {
		slug = slug[i+3:]
	}
	if strings.Count(slug, "/") >= 2 {
		slug = slug[strings.Index(slug, "/")+1:]
	}
	if !targetSlugRe.MatchString(slug) {
		return "", false
	}
	return slug, true
}

// parseGlobalOpts returns the leading git global options that pick the repo
// (-C dir, -c k=v, --git-dir, --work-tree) and the first non-option word (the
// subcommand). Other global flags are skipped.
func parseGlobalOpts(args []string) (pre []string, sub string) {
	for i := 0; i < len(args); {
		a := args[i]
		switch {
		case a == "-C" || a == "-c" || a == "--git-dir" || a == "--work-tree" ||
			a == "--namespace" || a == "--config-env" || a == "--super-prefix":
			if i+1 >= len(args) {
				return pre, ""
			}
			if a == "-C" || a == "-c" || a == "--git-dir" || a == "--work-tree" {
				pre = append(pre, a, args[i+1])
			}
			i += 2
		case strings.HasPrefix(a, "--git-dir=") || strings.HasPrefix(a, "--work-tree="):
			pre = append(pre, a)
			i++
		case strings.HasPrefix(a, "-"):
			i++
		default:
			return pre, a
		}
	}
	return pre, ""
}

var (
	hostSchemeRe = regexp.MustCompile(`^[a-z+]+://([^@/]+@)?`)
	hostUserRe   = regexp.MustCompile(`^[^/:@]+@`)
	hostTailRe   = regexp.MustCompile(`[:/].*$`)
)

// originHost is the lower-cased host of a git remote URL (scheme, user and
// port-or-path stripped), as the old shims computed it.
func originHost(url string) string {
	h := strings.ToLower(url)
	h = hostSchemeRe.ReplaceAllString(h, "")
	h = hostUserRe.ReplaceAllString(h, "")
	return hostTailRe.ReplaceAllString(h, "")
}

// isAliasHost: the origin names an SSH host alias, not github.com itself.
func isAliasHost(url string) bool {
	h := originHost(url)
	return h != "" && h != "github.com"
}

// isGitHubOrigin: github.com directly, or an SSH host alias (github-<alias>,
// github.com-<alias>, or a glob from $GIT_SHIM_ALIAS_HOSTS), like the shims.
func isGitHubOrigin(url string) bool {
	if strings.Contains(url, "github.com") {
		return true
	}
	h := originHost(url)
	if h == "github.com" || strings.HasPrefix(h, "github-") || strings.HasPrefix(h, "github.com-") {
		return true
	}
	for _, g := range strings.Fields(os.Getenv("GIT_SHIM_ALIAS_HOSTS")) {
		if ok, _ := path.Match(g, h); ok {
			return true
		}
	}
	return false
}

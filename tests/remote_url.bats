#!/usr/bin/env bats
# reads-task-notes
# _gh/remote-url.sh: the one reader of a git remote URL (T20261230-324379). Offline: ssh is a stub
# (or the real `ssh -G` on a fixture config, which only reads the file).

load test_helper
RU="$REPO_ROOT/_gh/remote-url.sh"

setup() {
  cat > "$BATS_TEST_TMPDIR/ssh" <<'SH'
#!/bin/sh
# ssh -G <host>: two aliases of github.com, every other host is itself
[ "$1" = -G ] || exit 2
case "$2" in github-work|gh.alias) h=github.com ;; alt443) h=ssh.github.com ;; *) h="$2" ;; esac
printf 'user git\nhostname %s\nport 22\n' "$h"
SH
  chmod +x "$BATS_TEST_TMPDIR/ssh"
  export CCXP_SSH="$BATS_TEST_TMPDIR/ssh"
}

ru() { run bash "$RU" "$@"; }

@test "remote-url: every GitHub form gives owner/repo" {
  local u
  for u in https://github.com/acme/widgets https://github.com/acme/widgets.git https://github.com/acme/widgets/ \
      https://github.com/acme/widgets.git/ https://user@github.com/acme/widgets.git http://GitHub.com/acme/widgets \
      ssh://git@github.com/acme/widgets.git ssh://git@github.com:22/acme/widgets ssh://git@ssh.github.com:443/acme/widgets.git \
      git@github.com:acme/widgets git@github.com:acme/widgets.git git@github.com:acme/widgets/ github.com:acme/widgets.git \
      git@github-work:acme/widgets.git gh.alias:acme/widgets ssh://git@github-work/acme/widgets.git git@alt443:acme/widgets; do
    ru github-slug "$u"
    [ "$status" -eq 0 ] || { echo "status $status for $u"; return 1; }
    [ "$output" = acme/widgets ] || { echo "got '$output' for $u"; return 1; }
  done
}

@test "remote-url: a remote that is not GitHub gives no GitHub slug" {
  local u
  for u in https://gitlab.example.com/acme/widgets.git git@gitlab.example.com:acme/widgets.git \
      ssh://git@host.example:22/acme/widgets.git https://github.com.example.org/acme/widgets \
      https://github-work/acme/widgets /srv/git/acme/widgets.git file:///srv/git/github.com/acme/widgets \
      git@github.com:acme/group/widgets https://github.com/acme ../acme/widgets; do
    ru github-slug "$u"
    [ "$status" -eq 1 ] || { echo "status $status for $u: $output"; return 1; }
    [ -z "$output" ] || { echo "got '$output' for $u"; return 1; }
  done
}

@test "remote-url: ssh is never asked about a host that could be read as an option, nor for https" {
  printf '#!/bin/sh\ntouch "%s/asked"\necho "hostname github.com"\n' "$BATS_TEST_TMPDIR" > "$CCXP_SSH"
  ru is-github 'git@-oProxyCommand=x:acme/widgets'; [ "$status" -eq 1 ]
  ru is-github 'git@host name:acme/widgets'; [ "$status" -eq 1 ]
  ru is-github https://somewhere.example/acme/widgets; [ "$status" -eq 1 ]
  [ ! -e "$BATS_TEST_TMPDIR/asked" ]
}

@test "remote-url: an alias is what the real ssh -G says it is, read from a config file" {
  printf 'Host gh-fixture\n  HostName github.com\n  User git\n' > "$BATS_TEST_TMPDIR/config"
  printf '#!/bin/sh\nexec ssh -F "%s/config" "$@"\n' "$BATS_TEST_TMPDIR" > "$CCXP_SSH"
  ru github-slug git@gh-fixture:acme/widgets.git
  [ "$status" -eq 0 ]
  [ "$output" = acme/widgets ]
  ru github-slug git@gh-unknown:acme/widgets.git
  [ "$status" -eq 1 ]
}

@test "remote-url: slug, path and host name the repo on any host" {
  ru slug git@gitlab.example.com:group/sub/widgets.git; [ "$output" = sub/widgets ]
  ru path git@gitlab.example.com:group/sub/widgets.git; [ "$output" = group/sub/widgets ]
  ru path ssh://git@host.example:2222/group/widgets/; [ "$output" = group/widgets ]
  ru host ssh://git@host.example:2222/group/widgets; [ "$output" = host.example ]
  ru host git@github-work:acme/widgets; [ "$output" = github-work ]
  ru slug /srv/git/acme/widgets.git; [ "$output" = acme/widgets ]
  ru host /srv/git/acme/widgets.git; [ -z "$output" ]
  ru path /srv/git/acme/widgets.git; [ -z "$output" ]
  ru slug widgets; [ "$status" -eq 1 ]
  ru bogus x; [ "$status" -eq 2 ]
}

@test "remote-url: no other script strips a remote by its own github.com pattern" {
  run git -C "$REPO_ROOT" grep -nE 'github\\?\.com\[:/\]|marker = "github\.com"' -- '*.sh' '*.py' ':(exclude)tests' ':(exclude)_gh/remote-url.sh' ':(exclude)*test_*.py'
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

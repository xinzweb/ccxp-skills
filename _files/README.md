# _files

A script that writes over a file the user wrote keeps it first (T20261230-172672).

| Command | Result |
|---|---|
| `keep-copy.sh <path>` | copies a file or folder to `<path>.bak-<time>` and prints the copy; nothing when `<path>` is absent |
| `keep-copy.sh --secret <file>` | the same for a file; the copy has mode 600 and is git-ignored (`.git/info/exclude`; the `.gitignore` beside it where a `!` pattern asks for the name) |
| `keep-copy.sh target <path>` | the file a symlink ends at, so that a write keeps the link |

- Exit 1 means no copy was kept: do not write.
- Sourceable: `keep-copy`, `link-target`, and `link-mode <path> <new file>` (the linked target's mode for the file that replaces it).
- `refresh-env.sh` is installed into other repos on its own and has its own copy step.

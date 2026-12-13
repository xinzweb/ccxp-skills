#!/usr/bin/env bash
# session/scripts/anchor.sh [NAME]: print this session's anchor, or rename it (wraps _session/session.sh anchor; exit codes as there).
exec bash "$(dirname "${BASH_SOURCE[0]}")/../../_session/session.sh" anchor "$@"

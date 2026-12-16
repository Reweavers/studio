# Sourced, not run: reading a project's exception lists from git. Read by
# ratchet-verdict.sh and rework-guard.sh, so the two read a list alike.

# list_at REV CHECK: CHECK's exception list at REV, one path per line.
list_at() { { git show "$1:checks/exceptions/$2.txt" 2>/dev/null || true; } | sed '/^[[:space:]]*$/d' | sort -u; }

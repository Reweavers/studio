# Sourced, not run: comparing GitHub logins. Read by implementer-pick.sh,
# explore-pick.sh, rework-gate.sh and sharpen-gate.sh.

# A login, as GraphQL gives an app (`slug`) or REST does (`slug[bot]`), in
# lower case: GitHub logins ignore case.
bare() { tr '[:upper:]' '[:lower:]' <<<"${1%\[bot\]}"; }
# is LOGIN WHO: LOGIN is WHO's login, and WHO's login is set.
is() { [[ -n "$2" && "$(bare "$1")" == "$(bare "$2")" ]]; }

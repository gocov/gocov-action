# shellcheck shell=bash
# Sourced by upload.sh and upload-tests.sh, so the files and test-results
# inputs read their comma-separated globs the same way.

# globstar is a bash >= 4 feature; without it "**" still matches one level
# as "*", so degrade silently rather than erroring on old bash.
shopt -s nullglob
shopt -s globstar 2>/dev/null || true

# expand_globs <what> <comma-separated globs>: every file the globs match,
# in order, into the array `matches`. Each glob is trimmed of surrounding
# whitespace, and one that matches nothing is warned about as "no <what>
# match '<glob>'" and skipped.
expand_globs() {
  local pat
  local -a patterns matched
  matches=()
  IFS=',' read -ra patterns <<<"$2"
  for pat in "${patterns[@]}"; do
    # trim surrounding whitespace
    pat="${pat#"${pat%%[![:space:]]*}"}"
    pat="${pat%"${pat##*[![:space:]]}"}"
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2206 # unquoted on purpose: glob expansion
    matched=($pat)
    if [ ${#matched[@]} -eq 0 ]; then
      echo "::warning title=gocov::no $1 match '$pat'"
      continue
    fi
    matches+=("${matched[@]}")
  done
}

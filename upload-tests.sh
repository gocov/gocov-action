#!/usr/bin/env bash
# Expands the comma-separated globs in $GOCOV_TEST_RESULTS and sends the
# JUnit XML reports they match to gocov with one `gocov upload-tests`, for
# the repo page's list of slowest tests. action.yml runs this after the
# coverage upload, whatever came of that: a failed upload or a failed gate
# does not hold the test results back.
#
# Test results never fail the job. Every problem here — no file matched, a
# CLI without upload-tests, an upload that did not land — is a warning, and
# the step exits 0 whatever fail-on-error says, so the job ends exactly as
# it would without the input. The token, server and part reach the CLI as
# they do for the coverage upload: the token and server through
# $GOCOV_TOKEN and $GOCOV_SERVER (never argv), the part as -part; without a
# token the CLI uploads via OIDC or tokenless by itself, and exits 0 when
# such an upload is refused.
set -o pipefail

if [ "${GOCOV_SKIP_UPLOAD:-}" = "1" ]; then
  echo "skipping the test-results upload: CLI install failed and fail-on-error is false"
  exit 0
fi

# warn_and_stop ends the step green with a warning: test results are never
# worth failing a job over.
warn_and_stop() {
  echo "::warning title=gocov::$1"
  exit 0
}

# upload.sh has masked the token already; mask it again in case this step
# ever runs without that.
[ -z "${GOCOV_TOKEN:-}" ] || echo "::add-mask::$GOCOV_TOKEN"

# The same glob rules as upload.sh's files: globstar where bash has it, and
# a pattern that matches nothing is warned about and skipped.
shopt -s nullglob
shopt -s globstar 2>/dev/null || true

files=()
IFS=',' read -ra patterns <<<"$GOCOV_TEST_RESULTS"
for pat in "${patterns[@]}"; do
  # trim surrounding whitespace
  pat="${pat#"${pat%%[![:space:]]*}"}"
  pat="${pat%"${pat##*[![:space:]]}"}"
  [ -n "$pat" ] || continue
  # shellcheck disable=SC2206 # unquoted on purpose: glob expansion
  matched=($pat)
  if [ ${#matched[@]} -eq 0 ]; then
    echo "::warning title=gocov::no test-results files match '$pat'"
    continue
  fi
  files+=("${matched[@]}")
done
[ ${#files[@]} -gt 0 ] || warn_and_stop "no test results matched: $GOCOV_TEST_RESULTS"

# `upload-tests -h` exits 0 on a CLI that has the command, and 1 with a
# usage error on one from before it (a `version` pinned that far back).
if ! gocov upload-tests -h >/dev/null 2>&1; then
  cli=$(gocov version 2>/dev/null | head -n 1) || true
  warn_and_stop "${cli:-this gocov CLI} has no upload-tests command, so the test results were not uploaded: use a newer gocov CLI (an action release that defaults to one, or set 'version')"
fi

args=()
[ -n "${GOCOV_PART:-}" ] && args+=(-part "$GOCOV_PART")

echo "uploading test results: ${files[*]}"
gocov upload-tests ${args[@]+"${args[@]}"} "${files[@]}" ||
  warn_and_stop "the test-results upload failed (see above); test results never fail the job"

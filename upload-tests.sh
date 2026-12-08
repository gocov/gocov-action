#!/usr/bin/env bash
# Sends the JUnit XML reports the comma-separated globs in
# $GOCOV_TEST_RESULTS match to gocov with one `gocov upload-tests`, for the
# repo page's list of slowest tests. action.yml runs it after the coverage
# upload, whatever came of that, once the CLI is installed.
#
# Test results never fail the job. Every problem here — no file matched, a
# CLI without upload-tests, an upload that did not land — is a warning, and
# the step exits 0 whatever fail-on-error says. The token, server and part
# reach the CLI through $GOCOV_TOKEN, $GOCOV_SERVER and $GOCOV_PART, as for
# the coverage upload (upload.sh has masked the token); without a token the
# CLI uploads via OIDC or tokenless by itself, and exits 0 when such an
# upload is refused.
set -o pipefail

if [ "${GOCOV_SKIP_UPLOAD:-}" = "1" ]; then
  echo "skipping the test-results upload: CLI install failed and fail-on-error is false"
  exit 0
fi

# warn_and_stop ends the step green with a warning.
warn_and_stop() {
  echo "::warning title=gocov::$1"
  exit 0
}

# shellcheck source=globs.sh
source "${GITHUB_ACTION_PATH:-$(dirname "${BASH_SOURCE[0]}")}/globs.sh"
expand_globs "test-results files" "$GOCOV_TEST_RESULTS"
[ ${#matches[@]} -gt 0 ] || warn_and_stop "no test results matched: $GOCOV_TEST_RESULTS"

# `upload-tests -h` exits 0 on a CLI that has the command, and 1 with a
# usage error on one from before it (a `version` pinned that far back).
if ! gocov upload-tests -h >/dev/null 2>&1; then
  cli=$(gocov version 2>/dev/null | head -n 1) || true
  warn_and_stop "${cli:-this gocov CLI} has no upload-tests command, so the test results were not uploaded: use a newer gocov CLI (an action release that defaults to one, or set 'version')"
fi

echo "uploading test results: ${matches[*]}"
gocov upload-tests "${matches[@]}" ||
  warn_and_stop "the test-results upload failed (see above); test results never fail the job"

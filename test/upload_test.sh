#!/usr/bin/env bash
# Unit tests for upload.sh's auth, soft-mode and gate logic, and for
# upload-tests.sh, the test-results step. A stub `gocov` on PATH stands in
# for the CLI, its exit code driven by $FAKE_GOCOV_EXIT and its
# `gocov version` by $FAKE_GOCOV_VERSION, so the cases exercise which
# credential path upload.sh picks, whether several files go in one call or
# one per file, whether a failure fails the build, and that the test results
# never do.
# Run: bash test/upload_test.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
UPLOAD="$PWD/upload.sh"
TESTS="$PWD/upload-tests.sh"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

bin="$scratch/bin"
mkdir -p "$bin"
# `gocov version` prints "gocov $FAKE_GOCOV_VERSION", or fails when that is
# "fail". `gocov upload-tests -h` succeeds, as on a CLI that has the
# command, unless $FAKE_GOCOV_NO_TESTS is 1. Any other call is recorded
# (with the token, server, part and uploader kind it saw in the
# environment) and exits with the code the case asked for:
# $FAKE_GOCOV_EXIT_<last arg> (a.out reads FAKE_GOCOV_EXIT_a_out), else
# $FAKE_GOCOV_EXIT, so per-file cases can fail one upload and not the other.
cat >"$bin/gocov" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = version ]; then
  [ "$FAKE_GOCOV_VERSION" != fail ] || exit 1
  echo "gocov $FAKE_GOCOV_VERSION"
  exit 0
fi
if [ "$1" = upload-tests ] && [ "${2:-}" = -h ]; then
  [ "${FAKE_GOCOV_NO_TESTS:-}" != 1 ] || exit 1
  exit 0
fi
echo "GOCOV_ENV server=${GOCOV_SERVER:-<none>} part=${GOCOV_PART:-<none>} kind=${GOCOV_UPLOADER_KIND:-<none>}"
echo "GOCOV_CALLED token=${GOCOV_TOKEN:-<none>} args=$*"
file="${*: -1}"
var="FAKE_GOCOV_EXIT_${file//[^A-Za-z0-9]/_}"
exit "${!var:-${FAKE_GOCOV_EXIT:-0}}"
FAKE
chmod +x "$bin/gocov"
mkdir -p "$scratch/reports/unit" "$scratch/reports/e2e" "$scratch/my dir"
for f in cov.out a.out b.out; do printf 'mode: atomic\n' >"$scratch/$f"; done
for f in junit.xml a.xml reports/unit/x.xml reports/e2e/y.xml "my dir/c.xml"; do
  printf '<testsuites/>\n' >"$scratch/$f"
done

fails=0
OUT=""

# reset clears every input upload.sh and upload-tests.sh read, then sets the
# ones the action always provides, at their defaults. Each case sets the
# rest before calling run, which runs $SCRIPT, upload.sh unless the case
# sets it; CASE_FILES overrides the files input, which is otherwise cov.out,
# and the test-results input, otherwise junit.xml. The stub CLI is the
# pinned v0.41.0, which takes one file per call, unless a case sets
# FAKE_GOCOV_VERSION.
reset() {
  unset GOCOV_TOKEN GITHUB_EVENT_NAME FAKE_GOCOV_EXIT GOCOV_SKIP_UPLOAD \
    ACTIONS_ID_TOKEN_REQUEST_TOKEN ACTIONS_ID_TOKEN_REQUEST_URL GOCOV_INPUT_IGNORE \
    CASE_FILES FAKE_GOCOV_EXIT_a_out FAKE_GOCOV_EXIT_b_out FAKE_GOCOV_NO_TESTS
  export GOCOV_FAIL_ON_ERROR=true GOCOV_FAIL_ON_GATE=false \
    GOCOV_SERVER=https://gocov.example GOCOV_PART='' FAKE_GOCOV_VERSION=v0.41.0 \
    GOCOV_UPLOADER_KIND=action
  SCRIPT=$UPLOAD
}

run() { # run <expected-exit> <description>
  local want=$1 desc=$2 rc
  OUT=$(cd "$scratch" && PATH="$bin:$PATH" GOCOV_FILES="${CASE_FILES:-cov.out}" \
    GOCOV_TEST_RESULTS="${CASE_FILES:-junit.xml}" bash "$SCRIPT" 2>&1)
  rc=$?
  if [ "$rc" != "$want" ]; then
    echo "FAIL: $desc: exit $rc, want $want"
    printf '%s\n' "$OUT" | sed 's/^/    /'
    fails=$((fails + 1))
  else
    echo "ok: $desc"
  fi
}

has() { grep -qF -- "$1" <<<"$OUT" || { echo "  FAIL: output missing '$1'"; fails=$((fails + 1)); }; }
calls() { # calls <n>: the stub CLI ran exactly n uploads
  local got
  got=$(grep -c '^GOCOV_CALLED' <<<"$OUT")
  [ "$got" = "$1" ] || { echo "  FAIL: $got upload call(s), want $1"; fails=$((fails + 1)); }
}
lacks() { ! grep -qF -- "$1" <<<"$OUT" || { echo "  FAIL: output should not contain '$1'"; fails=$((fails + 1)); }; }

reset
export GOCOV_TOKEN=secret
run 0 "token upload succeeds"
has "GOCOV_CALLED token=secret"
lacks "uploading via OIDC"
lacks "-ignore"

# The ignore input becomes one -ignore flag; the CLI splits the list.
reset
export GOCOV_TOKEN=secret GOCOV_INPUT_IGNORE='cmd/preview/**,*_mock.go'
run 0 "ignore input is passed as -ignore"
has "args=upload -ignore cmd/preview/**,*_mock.go cov.out"

# A job-level GOCOV_IGNORE reaches the CLI on its own; no input, no flag.
reset
export GOCOV_TOKEN=secret GOCOV_IGNORE='gen/**'
run 0 "job-level GOCOV_IGNORE is left to the CLI"
lacks "-ignore"
unset GOCOV_IGNORE

reset
export GOCOV_TOKEN=secret FAKE_GOCOV_EXIT=1
run 1 "token upload failure fails the build"
has "upload(s) failed"

reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push
run 0 "oidc upload succeeds when both id-token vars are present"
has "uploading via OIDC"
has "GOCOV_CALLED token=<none>"

# K2: an OIDC upload honours fail-on-error rather than always swallowing.
reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push FAKE_GOCOV_EXIT=1
run 1 "oidc failure fails the build (fail-on-error=true)"
has "upload(s) failed"

reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push \
  FAKE_GOCOV_EXIT=1 GOCOV_FAIL_ON_ERROR=false
run 0 "oidc failure warns when fail-on-error=false"
has "warning"

# K4: the id-token endpoint needs both vars; half of it is not OIDC.
reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t GITHUB_EVENT_NAME=push
run 1 "half the id-token env is not treated as OIDC"
has "no upload token"
lacks "uploading via OIDC"

# Fork PR stays always-soft: a contributor's build must never break.
reset
export GITHUB_EVENT_NAME=pull_request FAKE_GOCOV_EXIT=1
run 0 "fork tokenless never fails the build"
has "tokenless"
has "did not land"

reset
export GITHUB_EVENT_NAME=push
run 1 "no credential on a push fails"
has "no upload token"

# Precedence: an explicit token wins even when id-token is available.
reset
export GOCOV_TOKEN=secret ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push
run 0 "token takes precedence over OIDC"
has "GOCOV_CALLED token=secret"
lacks "uploading via OIDC"

# fail-on-gate: the input becomes -fail-on-gate, and the CLI's exit 3 (the
# upload landed, the gate failed) fails the job whatever fail-on-error says.
reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true
run 0 "fail-on-gate input is passed as -fail-on-gate"
has "args=upload -fail-on-gate cov.out"

reset
export GOCOV_TOKEN=secret
run 0 "fail-on-gate false, the default, adds no flag"
lacks "-fail-on-gate"

reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=3
run 3 "failed gate fails the job with exit 3"
has "::error title=gocov::coverage gate failed"
lacks "upload(s) failed"

reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=3 GOCOV_FAIL_ON_ERROR=false
run 3 "failed gate still fails when fail-on-error=false"
has "coverage gate failed"

reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true GOCOV_FAIL_ON_ERROR=false FAKE_GOCOV_EXIT=1
run 0 "fail-on-gate leaves a failed upload soft under fail-on-error=false"
has "::warning title=gocov::1 of 1 upload(s) failed"
lacks "coverage gate failed"

reset
export GITHUB_EVENT_NAME=pull_request GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=3
run 3 "failed gate fails a fork tokenless build too"
has "coverage gate failed"
lacks "did not land"

# Several files, CLI older than v0.42.0: one upload per file, as before, so
# the last upload that landed decides: the part it replaced holds the verdict.
reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true CASE_FILES=a.out,b.out \
  FAKE_GOCOV_EXIT_a_out=3 FAKE_GOCOV_EXIT_b_out=0
run 0 "a later passing upload clears an earlier failed gate"
lacks "coverage gate failed"

reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true CASE_FILES=a.out,b.out \
  FAKE_GOCOV_EXIT_a_out=0 FAKE_GOCOV_EXIT_b_out=3
run 3 "a later failed gate overrides an earlier pass"
has "coverage gate failed"

# A failed upload after the gate failed is reported, then the gate decides.
reset
export GOCOV_TOKEN=secret GOCOV_FAIL_ON_GATE=true CASE_FILES=a.out,b.out \
  FAKE_GOCOV_EXIT_a_out=3 FAKE_GOCOV_EXIT_b_out=1
run 3 "failed gate wins over a failed upload, which is warned about"
has "::warning title=gocov::1 of 2 upload(s) failed"
has "coverage gate failed"

# Under -fail-on-gate the CLI exits 4 for a secret-less upload that did not
# land. It is an upload that failed: fail-on-error decides, a fork's
# tokenless build stays soft, and an earlier failed gate is not cleared.
reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push \
  GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=4
run 1 "unchecked gate on an OIDC upload fails the build (fail-on-error=true)"
has "1 of 1 upload(s) failed"
lacks "coverage gate failed"

reset
export GITHUB_EVENT_NAME=pull_request GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=4
run 0 "unchecked gate on a fork tokenless upload never fails the build"
has "did not land"

reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push \
  GOCOV_FAIL_ON_GATE=true CASE_FILES=a.out,b.out FAKE_GOCOV_EXIT_a_out=3 FAKE_GOCOV_EXIT_b_out=4
run 3 "an upload that did not land does not clear an earlier failed gate"
has "coverage gate failed"

# Several files, CLI older than v0.42.0: one call per file, after one
# warning that only the last file counts.
reset
export GOCOV_TOKEN=secret CASE_FILES=a.out,b.out GOCOV_PART=backend
run 0 "old CLI uploads several files one at a time, with a warning"
calls 2
has "GOCOV_CALLED token=secret args=upload -part backend a.out"
has "GOCOV_CALLED token=secret args=upload -part backend b.out"
has "::warning title=gocov::gocov v0.41.0 uploads one file at a time"
has "only the last one counts"
lacks "as one report:"

# A CLI that cannot answer `version` is treated as old: per file works with all.
reset
export GOCOV_TOKEN=secret CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=fail
run 0 "a CLI without a version answer uploads one file at a time"
calls 2
has "::warning title=gocov::this gocov CLI uploads one file at a time"

# Several files, CLI v0.42.0 or newer (or a dev build): one call, flags first,
# every file in its args.
for v in v0.42.0 v1.0.0 dev; do
  reset
  export GOCOV_TOKEN=secret CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=$v \
    GOCOV_PART=backend GOCOV_FAIL_ON_GATE=true GOCOV_INPUT_IGNORE='gen/**'
  run 0 "CLI $v uploads several files in one call"
  calls 1
  has "uploading 2 files as one report: a.out b.out"
  has "GOCOV_CALLED token=secret args=upload -part backend -ignore gen/** -fail-on-gate a.out b.out"
  lacks "one file at a time"
done

reset
export GOCOV_TOKEN=secret CASE_FILES='*.out' FAKE_GOCOV_VERSION=v0.42.0
run 0 "a glob's matches all go in the one call"
calls 1
has "args=upload a.out b.out cov.out"

# One file: the CLI version changes nothing, and there is no warning.
for v in v0.41.0 v0.42.0 dev fail; do
  reset
  export GOCOV_TOKEN=secret FAKE_GOCOV_VERSION=$v
  run 0 "one file with CLI $v is uploaded as before"
  calls 1
  has "uploading cov.out"
  has "args=upload cov.out"
  lacks "as one report"
  lacks "::warning"
done

reset
export GOCOV_TOKEN=secret CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=v0.42.0 \
  GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=3 GOCOV_FAIL_ON_ERROR=false
run 3 "new CLI: a failed gate fails with exit 3 even when fail-on-error=false"
calls 1
has "::error title=gocov::coverage gate failed"

reset
export GOCOV_TOKEN=secret CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=v0.42.0 FAKE_GOCOV_EXIT=1
run 1 "new CLI: a failed upload fails the build (fail-on-error=true)"
calls 1
has "::error title=gocov::upload of 2 files failed"

reset
export GOCOV_TOKEN=secret CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=v0.42.0 FAKE_GOCOV_EXIT=1 \
  GOCOV_FAIL_ON_ERROR=false
run 0 "new CLI: a failed upload warns when fail-on-error=false"
has "::warning title=gocov::upload of 2 files failed"

reset
export ACTIONS_ID_TOKEN_REQUEST_TOKEN=t ACTIONS_ID_TOKEN_REQUEST_URL=u GITHUB_EVENT_NAME=push \
  CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=v0.42.0 GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=4
run 1 "new CLI: unchecked gate on an OIDC upload fails the build (fail-on-error=true)"
has "upload of 2 files failed"
lacks "coverage gate failed"

reset
export GITHUB_EVENT_NAME=pull_request CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=v0.42.0 FAKE_GOCOV_EXIT=1
run 0 "new CLI: fork tokenless failure never fails the build"
calls 1
has "::notice title=gocov::tokenless upload of 2 files did not land"

reset
export GITHUB_EVENT_NAME=pull_request CASE_FILES=a.out,b.out FAKE_GOCOV_VERSION=v0.42.0 \
  GOCOV_FAIL_ON_GATE=true FAKE_GOCOV_EXIT=3
run 3 "new CLI: failed gate fails a fork tokenless build too"
has "coverage gate failed"
lacks "did not land"

# --- upload-tests.sh, the test-results step: it must exit 0 whatever happens.
reset
SCRIPT=$TESTS
export GOCOV_TOKEN=secret GOCOV_PART=backend
run 0 "test results: one call, with the token, server, part and uploader kind"
calls 1
has "uploading test results: junit.xml"
has "GOCOV_ENV server=https://gocov.example part=backend kind=action"
has "GOCOV_CALLED token=secret args=upload-tests junit.xml"
lacks "::warning"

# Without a token the CLI picks OIDC or tokenless by itself, as for the
# coverage upload.
reset
SCRIPT=$TESTS
run 0 "test results without a token: the CLI is run without one"
has "GOCOV_CALLED token=<none> args=upload-tests junit.xml"

reset
SCRIPT=$TESTS
export GOCOV_TOKEN=secret CASE_FILES=' a.xml ,reports/*/*.xml, missing/*.xml,my dir/c.xml'
run 0 "test results: comma-separated globs, trimmed, a space in a path, one call"
calls 1
has "args=upload-tests a.xml reports/e2e/y.xml reports/unit/x.xml my dir/c.xml"
has "::warning title=gocov::no test-results files match 'missing/*.xml'"

reset
SCRIPT=$TESTS
export GOCOV_TOKEN=secret CASE_FILES='nope/*.xml'
run 0 "test results: nothing matched is a warning, and no upload"
calls 0
has "::warning title=gocov::no test results matched: nope/*.xml"

reset
SCRIPT=$TESTS
export GOCOV_TOKEN=secret FAKE_GOCOV_EXIT=1
run 0 "test results: a failed upload only warns"
calls 1
has "::warning title=gocov::the test-results upload failed (see above); test results never fail the job"

reset
SCRIPT=$TESTS
export GOCOV_TOKEN=secret FAKE_GOCOV_NO_TESTS=1 FAKE_GOCOV_VERSION=v0.44.0
run 0 "test results: a CLI without upload-tests is named in a warning, and no upload"
calls 0
has "::warning title=gocov::gocov v0.44.0 has no upload-tests command, so the test results were not uploaded"
has "or set 'version'"

reset
SCRIPT=$TESTS
export GOCOV_TOKEN=secret GOCOV_SKIP_UPLOAD=1
run 0 "test results: an install that failed softly skips them too"
calls 0
has "skipping the test-results upload"
lacks "::warning"

if [ "$fails" -ne 0 ]; then
  echo "$fails assertion(s) failed"
  exit 1
fi
echo "all upload.sh and upload-tests.sh tests passed"

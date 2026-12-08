#!/usr/bin/env bash
# Unit tests for upload-tests.sh, the test-results step. A stub `gocov` on
# PATH stands in for the CLI: `upload-tests -h` succeeds unless
# $FAKE_GOCOV_NO_TESTS is 1 (a CLI from before the command), and an upload
# is recorded with the environment it saw and exits $FAKE_GOCOV_EXIT. The
# cases check which files go up in the one call, with which part and
# credential, and that nothing here ever fails the step.
# Run: bash test/upload_tests_test.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
SCRIPT="$PWD/upload-tests.sh"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

bin="$scratch/bin"
mkdir -p "$bin" "$scratch/reports/unit" "$scratch/reports/e2e" "$scratch/my dir"
cat >"$bin/gocov" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = version ]; then
  echo "gocov ${FAKE_GOCOV_VERSION:-v9.9.9}"
  exit 0
fi
if [ "$1" = upload-tests ] && [ "${2:-}" = -h ]; then
  if [ "${FAKE_GOCOV_NO_TESTS:-}" = 1 ]; then
    echo "gocov: usage: gocov upload [flags] <coverage file>..." >&2
    exit 1
  fi
  echo "usage: gocov upload-tests [flags] <junit.xml>..." >&2
  exit 0
fi
echo "GOCOV_CALLED token=${GOCOV_TOKEN:-<none>} server=${GOCOV_SERVER:-<none>} kind=${GOCOV_UPLOADER_KIND:-<none>} args=$*"
exit "${FAKE_GOCOV_EXIT:-0}"
FAKE
chmod +x "$bin/gocov"
for f in junit.xml a.xml b.xml reports/unit/x.xml reports/e2e/y.xml "my dir/c.xml"; do
  printf '<testsuites/>\n' >"$scratch/$f"
done

fails=0
OUT=""

# reset clears everything the script reads, then sets what action.yml
# always provides, at the defaults. Each case sets the rest before run.
reset() {
  unset GOCOV_TOKEN GOCOV_SKIP_UPLOAD FAKE_GOCOV_EXIT FAKE_GOCOV_NO_TESTS FAKE_GOCOV_VERSION
  export GOCOV_TEST_RESULTS=junit.xml GOCOV_SERVER=https://gocov.example GOCOV_PART='' \
    GOCOV_UPLOADER_KIND=action
}

run() { # run <description>: the step must exit 0, whatever happens
  local desc=$1 rc
  OUT=$(cd "$scratch" && PATH="$bin:$PATH" bash "$SCRIPT" 2>&1)
  rc=$?
  if [ "$rc" != 0 ]; then
    echo "FAIL: $desc: exit $rc, want 0"
    printf '%s\n' "$OUT" | sed 's/^/    /'
    fails=$((fails + 1))
  else
    echo "ok: $desc"
  fi
}

has() { grep -qF -- "$1" <<<"$OUT" || { echo "  FAIL: output missing '$1'"; fails=$((fails + 1)); }; }
lacks() { ! grep -qF -- "$1" <<<"$OUT" || { echo "  FAIL: output should not contain '$1'"; fails=$((fails + 1)); }; }
calls() { # calls <n>: the stub CLI ran exactly n uploads
  local got
  got=$(grep -c '^GOCOV_CALLED' <<<"$OUT")
  [ "$got" = "$1" ] || { echo "  FAIL: $got upload call(s), want $1"; fails=$((fails + 1)); }
}

reset
export GOCOV_TOKEN=secret
run "a token upload sends the report with the token, server and uploader kind"
calls 1
has "uploading test results: junit.xml"
has "GOCOV_CALLED token=secret server=https://gocov.example kind=action args=upload-tests junit.xml"
has "::add-mask::secret"
lacks "::warning"

reset
export GOCOV_TOKEN=secret GOCOV_PART=backend
run "the part is passed as -part"
has "args=upload-tests -part backend junit.xml"

# Without a token the CLI picks OIDC or tokenless by itself, as for the
# coverage upload; nothing is masked.
reset
run "no token: the CLI is run without one"
calls 1
has "GOCOV_CALLED token=<none>"
lacks "::add-mask::"

reset
export GOCOV_TOKEN=secret GOCOV_TEST_RESULTS=' a.xml ,reports/*/*.xml, missing/*.xml,my dir/c.xml'
run "comma-separated globs, trimmed, a space in a path: one call"
calls 1
has "args=upload-tests a.xml reports/e2e/y.xml reports/unit/x.xml my dir/c.xml"
has "::warning title=gocov::no test-results files match 'missing/*.xml'"

reset
export GOCOV_TOKEN=secret GOCOV_TEST_RESULTS='nope/*.xml'
run "no report matched: a warning, no upload"
calls 0
has "::warning title=gocov::no test results matched: nope/*.xml"

reset
export GOCOV_TOKEN=secret FAKE_GOCOV_EXIT=1
run "a failed upload only warns"
calls 1
has "::warning title=gocov::the test-results upload failed (see above); test results never fail the job"

reset
export GOCOV_TOKEN=secret FAKE_GOCOV_NO_TESTS=1 FAKE_GOCOV_VERSION=v0.44.0
run "a CLI without upload-tests: a warning naming it, no upload"
calls 0
has "::warning title=gocov::gocov v0.44.0 has no upload-tests command, so the test results were not uploaded"
has "or set 'version'"

reset
export GOCOV_TOKEN=secret GOCOV_SKIP_UPLOAD=1
run "an install that failed softly skips the test results too"
calls 0
has "skipping the test-results upload"
lacks "::warning"

if [ "$fails" -ne 0 ]; then
  echo "$fails assertion(s) failed"
  exit 1
fi
echo "all upload-tests.sh tests passed"

#!/usr/bin/env bash
# Unit tests for upload.sh's auth, soft-mode and gate logic. A stub `gocov`
# on PATH stands in for the CLI, its exit code driven by $FAKE_GOCOV_EXIT, so
# the cases exercise which credential path upload.sh picks and whether a
# failure fails the build. Run: bash test/upload_test.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
UPLOAD="$PWD/upload.sh"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

bin="$scratch/bin"
mkdir -p "$bin"
# Records the call (with the token it saw in the environment) and exits with
# the code the case asked for: $FAKE_GOCOV_EXIT_<file> for that file (a.out
# reads FAKE_GOCOV_EXIT_a_out), else $FAKE_GOCOV_EXIT, so multi-file cases
# can fail one upload and not the other.
cat >"$bin/gocov" <<'FAKE'
#!/usr/bin/env bash
echo "GOCOV_CALLED token=${GOCOV_TOKEN:-<none>} args=$*"
file="${*: -1}"
var="FAKE_GOCOV_EXIT_${file//[^A-Za-z0-9]/_}"
exit "${!var:-${FAKE_GOCOV_EXIT:-0}}"
FAKE
chmod +x "$bin/gocov"
for f in cov.out a.out b.out; do printf 'mode: atomic\n' >"$scratch/$f"; done

fails=0
OUT=""

# reset clears every input upload.sh reads, then sets the ones the action
# always provides, at their defaults. Each case sets the rest before calling
# run; CASE_FILES overrides the files input, which is otherwise cov.out.
reset() {
  unset GOCOV_TOKEN GITHUB_EVENT_NAME FAKE_GOCOV_EXIT GOCOV_SKIP_UPLOAD \
    ACTIONS_ID_TOKEN_REQUEST_TOKEN ACTIONS_ID_TOKEN_REQUEST_URL GOCOV_INPUT_IGNORE \
    CASE_FILES FAKE_GOCOV_EXIT_a_out FAKE_GOCOV_EXIT_b_out
  export GOCOV_FAIL_ON_ERROR=true GOCOV_FAIL_ON_GATE=false \
    GOCOV_SERVER=https://gocov.example GOCOV_PART=
}

run() { # run <expected-exit> <description>
  local want=$1 desc=$2 rc
  OUT=$(cd "$scratch" && PATH="$bin:$PATH" GOCOV_FILES="${CASE_FILES:-cov.out}" bash "$UPLOAD" 2>&1)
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

# The last upload that landed decides: the part it replaced holds the verdict.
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

if [ "$fails" -ne 0 ]; then
  echo "$fails assertion(s) failed"
  exit 1
fi
echo "all upload.sh tests passed"

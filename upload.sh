#!/usr/bin/env bash
# Expands the comma-separated globs in $GOCOV_FILES and uploads the matches.
# Several files go to `gocov upload` in one call, which the server merges
# into one report; a CLI older than v0.42.0 takes one file per call, so
# with one of those each file is uploaded on its own and, all landing in
# the same part, only the last one counts (upload.sh warns about it). The
# token and server reach the CLI via $GOCOV_TOKEN and $GOCOV_SERVER (never
# argv, so they cannot leak through process listings); repo/commit/branch/
# PR are auto-detected by the CLI from the GitHub Actions environment.
set -eo pipefail

if [ "${GOCOV_SKIP_UPLOAD:-}" = "1" ]; then
  echo "skipping upload: CLI install failed and fail-on-error is false"
  exit 0
fi

fail() {
  if [ "$GOCOV_FAIL_ON_ERROR" = "false" ]; then
    echo "::warning title=gocov::$1"
    exit 0
  fi
  echo "::error title=gocov::$1"
  exit 1
}

# Without a token the CLI acquires the credential itself, in its own
# precedence order:
#   - OIDC: when the workflow granted `id-token: write`, GitHub exposes a
#     mint endpoint to the job as $ACTIONS_ID_TOKEN_REQUEST_URL and
#     $ACTIONS_ID_TOKEN_REQUEST_TOKEN — both, or neither. The CLI mints a
#     signed identity token the server verifies. This is a normal upload: it
#     honours fail-on-error, because the CLI already exits 0 on a clean OIDC
#     refusal, so a non-zero exit here is a real error worth surfacing. Under
#     -fail-on-gate the CLI exits 4 on that refusal instead: the gate went
#     unchecked, which is then an upload that failed like any other.
#   - Tokenless: a fork pull_request has no secret and no id-token, so the
#     CLI sends the workflow run's identity for the server to verify through
#     the repo's gocov GitHub App installation. A fork contributor's build
#     must never break over coverage, so this path alone is always soft.
tokenless=0
if [ -z "$GOCOV_TOKEN" ]; then
  if [ -n "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ] && [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
    echo "no token — uploading via OIDC (id-token permission), verified by the server"
  elif [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ]; then
    tokenless=1
    echo "no token (fork pull request?) — uploading tokenless, verified via the gocov GitHub App"
  else
    fail "no upload token: pass the 'token' input (a GOCOV_TOKEN repository secret), or grant 'permissions: id-token: write' to upload via OIDC — see the README"
  fi
else
  # Secrets are masked by Actions already; mask again in case the token
  # was passed some other way.
  echo "::add-mask::$GOCOV_TOKEN"
fi

# globstar is a bash >= 4 feature; without it "**" still matches one level
# as "*", so degrade silently rather than erroring on old bash.
shopt -s nullglob
shopt -s globstar 2>/dev/null || true

files=()
IFS=',' read -ra patterns <<<"$GOCOV_FILES"
for pat in "${patterns[@]}"; do
  # trim surrounding whitespace
  pat="${pat#"${pat%%[![:space:]]*}"}"
  pat="${pat%"${pat##*[![:space:]]}"}"
  [ -n "$pat" ] || continue
  # shellcheck disable=SC2206 # unquoted on purpose: glob expansion
  matched=($pat)
  if [ ${#matched[@]} -eq 0 ]; then
    echo "::warning title=gocov::no files match '$pat'"
    continue
  fi
  files+=("${matched[@]}")
done
[ ${#files[@]} -gt 0 ] || fail "no coverage files matched: $GOCOV_FILES"

args=()
[ -n "${GOCOV_PART:-}" ] && args+=(-part "$GOCOV_PART")
# One -ignore carries the whole list: the CLI splits on commas and
# newlines, so a multi-line YAML input arrives intact.
[ -n "${GOCOV_INPUT_IGNORE:-}" ] && args+=(-ignore "$GOCOV_INPUT_IGNORE")
# With -fail-on-gate the CLI exits 3, not 1, when the upload landed but the
# commit failed its gate, so the gate can stay hard while plumbing is soft.
[ "${GOCOV_FAIL_ON_GATE:-}" = "true" ] && args+=(-fail-on-gate)

# cli_takes_many_files succeeds when the CLI whose `gocov version` output
# is $1 uploads several files in one call, merged into one report: gocov
# v0.42.0 and newer. An older CLI exits 1 with a usage error when given more
# than one. The output reads "gocov vX.Y.Z"; anything else that does not
# parse that way (a development build prints "gocov dev") counts as new.
# No output at all, a CLI that could not answer, counts as old, since one
# file per call works with every release.
cli_takes_many_files() {
  [ -n "$1" ] || return 1
  if [[ $1 =~ ^gocov\ v([0-9]+)\.([0-9]+)\.([0-9]+) ]]; then
    [ "${BASH_REMATCH[1]}" -gt 0 ] || [ "${BASH_REMATCH[2]}" -ge 42 ]
    return
  fi
  return 0
}

if [ ${#files[@]} -gt 1 ]; then
  cli_version=$(gocov version 2>/dev/null | head -n 1) || true
  if cli_takes_many_files "$cli_version"; then
    echo "uploading ${#files[@]} files as one report: ${files[*]}"
    rc=0
    gocov upload ${args[@]+"${args[@]}"} "${files[@]}" || rc=$?
    case $rc in
      0) exit 0 ;;
      # A failed gate is not coverage plumbing, so it fails the job even on
      # the tokenless fork path, and fail-on-error does not soften it.
      3)
        echo "::error title=gocov::coverage gate failed — see the gate: line above for why"
        exit 3
        ;;
      *)
        if [ "$tokenless" = "1" ]; then
          # As in the loop below: a fork contributor's build never breaks
          # over coverage.
          echo "::notice title=gocov::tokenless upload of ${#files[@]} files did not land — see the log above"
          exit 0
        fi
        fail "upload of ${#files[@]} files failed"
        ;;
    esac
  fi
  echo "::warning title=gocov::${cli_version:-this gocov CLI} uploads one file at a time, so the files of this step replace one another and only the last one counts. To send them as one report, use gocov CLI v0.42.0 or newer (an action release that defaults to it, or set 'version'), or give each file its own step with its own 'part'."
fi

failures=0
# One file, or a CLI older than v0.42.0: one upload per file. Every file of
# one step goes to the same part and re-uploading a part replaces it, so
# the last upload that landed holds the commit's current gate verdict:
# exit 0 clears the flag, exit 3 sets it, and any other exit leaves it
# alone.
gate_failed=0
for f in "${files[@]}"; do
  echo "uploading $f"
  rc=0
  gocov upload ${args[@]+"${args[@]}"} "$f" || rc=$?
  case $rc in
    0) gate_failed=0 ;;
    # A failed gate is not coverage plumbing, so it fails the job even on
    # the tokenless fork path.
    3) gate_failed=1 ;;
    *)
      if [ "$tokenless" = "1" ]; then
        # A fork contributor's build must never break over coverage: a CLI
        # new enough to know tokenless mode already exits 0 on refusal, or
        # 4 under -fail-on-gate, and an older `version` pin exits 1 with
        # "upload token required" — swallow them all.
        echo "::notice title=gocov::tokenless upload of $f did not land — see the log above"
      else
        # Token and OIDC uploads both honour fail-on-error via this accounting.
        failures=$((failures + 1))
      fi
      ;;
  esac
done
if [ "$gate_failed" = "1" ]; then
  # Not through fail(): fail-on-error covers the upload, not the gate.
  [ "$failures" -eq 0 ] || echo "::warning title=gocov::$failures of ${#files[@]} upload(s) failed"
  echo "::error title=gocov::coverage gate failed — see the gate: line above for why"
  exit 3
fi
[ "$failures" -eq 0 ] || fail "$failures of ${#files[@]} upload(s) failed"

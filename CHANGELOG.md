# Changelog

Changes merged since the last release wait under `## Unreleased`; the
next release moves them under its version.

## 1.49.0

- Pin gocov CLI v0.45.1 (was v0.45.0).

## 1.48.0

- Pin gocov CLI v0.45.0 (was v0.44.0).
- New `test-results` input: JUnit XML reports (comma-separated, globs
  allowed) uploaded with `gocov upload-tests` after the coverage, with the
  same token and part, for the slowest tests on the repo page. A
  test-results upload that fails only warns: it never fails the job.

## 1.47.0

- Pin gocov CLI v0.44.0 (was v0.43.0).

## 1.46.0

- Pin gocov CLI v0.43.0 (was v0.42.0).

## 1.45.0

- Pin gocov CLI v0.42.0 (was v0.41.0).
- Several files in one step are now one upload, merged into one report: a
  line any of them covers is covered. Each used to be its own upload,
  replacing the one before, so only the last file counted. The files must
  share a format; reports of different formats are separate steps, each
  with its own part.
- With a `version` older than v0.42.0 the files still go up one at a time,
  and the action warns that only the last one counts.

## 1.44.0

- Pin gocov CLI v0.41.0 (was v0.40.0).

## 1.43.0

- Pin gocov CLI v0.40.0 (was v0.39.0).
- With fail-on-gate on, an OIDC upload the server refuses now counts as an
  upload that failed, where it passed: its gate went unchecked.
  fail-on-error decides whether that fails the job or warns; a fork pull
  request's tokenless upload still never fails it.

## 1.42.0

- Pin gocov CLI v0.39.0 (was v0.38.0).
- Add the fail-on-gate input: fail the job, with exit status 3, when the
  commit fails its coverage gate, whatever fail-on-error says.

## 1.41.0

- Pin gocov CLI v0.38.0 (was v0.37.0).

## 1.40.0

- Pin gocov CLI v0.37.0 (was v0.36.0).

## 1.39.0

- Pin gocov CLI v0.36.0 (was v0.35.0).

## 1.38.0

- Pin gocov CLI v0.35.0 (was v0.34.0).

## 1.37.0

- Pin gocov CLI v0.34.0 (was v0.33.0).

## 1.36.0

- Pin gocov CLI v0.33.0 (was v0.32.0).

## 1.35.0

- Pin gocov CLI v0.32.0 (was v0.31.0).

## 1.34.0

- Pin gocov CLI v0.31.0 (was v0.30.1).

## 1.33.0

- Pin gocov CLI v0.30.1 (was v0.30.0).

## 1.32.0

- Pin gocov CLI v0.30.0 (was v0.29.0).

## 1.31.0

- Pin gocov CLI v0.29.0 (was v0.28.0).

## 1.30.0

- Pin gocov CLI v0.28.0 (was v0.27.5).

## 1.29.0

- Pin gocov CLI v0.27.5 (was v0.27.4).

## 1.28.0

- Pin gocov CLI v0.27.4 (was v0.27.3).

## 1.27.0

- Pin gocov CLI v0.27.3 (was v0.27.2).

## 1.26.0

- Pin gocov CLI v0.27.2 (was v0.27.1).

## 1.25.0

- Pin gocov CLI v0.27.1 (was v0.27.0).

## 1.24.0

- Pin gocov CLI v0.27.0 (was v0.26.4).

## 1.23.0

- Pin gocov CLI v0.26.4 (was v0.26.3).

## 1.22.0

- Pin gocov CLI v0.26.3 (was v0.26.2).

## 1.21.0

- Pin gocov CLI v0.26.2 (was v0.26.1).

## 1.20.0

- Pin gocov CLI v0.26.1 (was v0.26.0).

## 1.19.0

- Pin gocov CLI v0.26.0 (was v0.25.0).
- docs: badge URLs carry the forge (gocov v0.25.0)

## 1.18.0

- Pin gocov CLI v0.25.0 (was v0.24.0).

## 1.17.0

- Pin gocov CLI v0.24.0 (was v0.23.0).

## 1.16.0

- Pin gocov CLI v0.23.0 (was v0.22.0).

## 1.15.0

- Pin gocov CLI v0.22.0 (was v0.21.0).

## 1.14.0

- Pin gocov CLI v0.21.0 (was v0.20.0).
- docs: say the workspace, not the repo, must exist for OIDC uploads (#22)

## 1.13.0

- Pin gocov CLI v0.20.0 (was v0.19.0).

## 1.12.0

- Pin gocov CLI v0.19.0 (was v0.18.0).

## 1.11.0

- Pin gocov CLI v0.18.0 (was v0.17.0).
- Retry CLI downloads on every transport error (#16)
- Move the workflows' actions to their Node 24 releases (#17)
- Bump the actions group with 2 updates (#18)

## 1.10.0

- Pin gocov CLI v0.17.0 (was v0.16.0).
- Add an `ignore` input for files that should not count toward coverage (#14)

## 1.9.0

- Pin gocov CLI v0.16.0 (was v0.15.0).
- docs: link the README coverage badges to their report pages (#11)
- Support tokenless OIDC uploads (#12)

## 1.8.0

- Pin gocov CLI v0.15.0 (was v0.14.0).

## 1.7.0

- Fork PRs upload tokenless through the GitHub App (#8)

## 1.6.0

- Pin gocov CLI v0.14.0 (was v0.13.2).
- The action checks its own version pin (#7)

## 1.5.0

- Pin gocov CLI v0.13.2 (was v0.13.1).

## 1.4.0

- Pin gocov CLI v0.13.1 (was v0.12.0).
- Point the README at docs.gocov.dev (#3)
- Merging a labeled bump PR is the release (#4)

## 1.3.0

- Pin gocov CLI v0.12.0 (was v0.11.0).

## 1.2.0

- Pin gocov CLI v0.11.0 (was v0.9.0).

## 1.1.0

- Pin gocov CLI v0.9.0 (was v0.8.3).
- Add coverage and CI badges to the README

## 1.0.1

- Drop the secrets expression example from the token description
- Strip sha256sum's escaped-format backslash prefix
- Fold the backslash strip into awk to appease shellcheck

## 1.0.0

- First release: install gocov CLI v0.8.3, verify its sha256, upload.
- Gate dogfood upload on the secret via job env, not steps.if
- Run CI steps under bash on all runners

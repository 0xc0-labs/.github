#!/usr/bin/env bash
# Cases for newer-version.sh: `bash .github/actions/newer-version/test.sh`.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=newer-version.sh
. "$here/newer-version.sh"

# Neither the user's git config nor its hooks reach the cases.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git init --quiet -b main .

commit() { git commit --quiet --allow-empty -m "chore: $1"; }

# main: c1 - c2 - c3 - c4 - c5, with tags as the cases need them. s1 and t1
# leave c2 on no branch: t1 carries a version, which main does not contain.
commit c1; git tag c1
commit c2; git tag c2
git switch --quiet --detach c2
commit s1; git tag s1
git switch --quiet --detach c2
commit t1; git tag t1; git tag v0.9.0-rc.1
git switch --quiet main
commit c3; git tag c3
commit c4; git tag c4
commit c5; git tag c5

failed=0

# case_ <description> <commit> <expected tag, or empty when none> [ref]
case_() {
  local desc=$1 commit=$2 want=$3 ref=${4:-main} got status=0
  got=$(newer_version "$commit" "$ref") || status=$?
  if [ "$want" = "" ] && [ "$status" -eq 1 ] && [ -z "$got" ]; then
    echo "ok   none: $desc"
  elif [ -n "$want" ] && [ "$status" -eq 0 ] && [ "$got" = "$want" ]; then
    echo "ok   $want: $desc"
  else
    echo "FAIL $desc: wanted '${want:-none}', got '$got' (status $status)"
    failed=1
  fi
}

case_ "no version on main, one after it on no branch" c2 ""
case_ "no tag anywhere" c3 ""

git tag v1.0.0-rc.1 c3
case_ "this commit tagged" c3 ""
case_ "an ancestor tagged" c4 ""
case_ "a commit with an ancestor tagged, the last one" c5 ""
case_ "a descendant tagged with an rc" c1 v1.0.0-rc.1
case_ "a descendant tagged with an rc, two commits before" c2 v1.0.0-rc.1

git tag v1.0.0 c5
case_ "a descendant tagged with a release" c4 v1.0.0
case_ "the release's own commit" c5 ""

# A run again: the commit has its own tag, though later commits have theirs.
git tag v1.0.0-rc.2 c4
case_ "this commit tagged, a descendant tagged too" c4 ""
case_ "this commit tagged, a release after it" c3 ""
git tag -d v1.0.0 v1.0.0-rc.1 v1.0.0-rc.2 > /dev/null

# Only an rc or a release is a version.
git tag latest c5
git tag v2 c5
git tag v2.0 c5
git tag v2.0.0-beta.1 c5
git tag vfoo c5
case_ "tags that are no version" c1 ""

# Not on the default branch.
case_ "a commit on no merged branch" s1 ""
git tag v3.0.0 c5
case_ "a commit on no merged branch, with a release on main" s1 ""
git tag -d v3.0.0 > /dev/null

# The branch as it is now: a tag on a commit the ref does not have yet is not seen.
git branch behind c3
git tag v4.0.0 c5
case_ "a tag after the ref's head" c2 "" behind
case_ "the same tag, the ref being main" c2 v4.0.0 main

# A revision that does not exist is an error, not "none".
status=0
newer_version nothing main > /dev/null 2>&1 || status=$?
if [ "$status" -eq 2 ]; then echo "ok   error: no such commit"; else echo "FAIL no such commit: status $status"; failed=1; fi
status=0
newer_version c1 nothing > /dev/null 2>&1 || status=$?
if [ "$status" -eq 2 ]; then echo "ok   error: no such ref"; else echo "FAIL no such ref: status $status"; failed=1; fi

exit $failed

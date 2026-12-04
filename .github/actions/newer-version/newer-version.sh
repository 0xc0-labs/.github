#!/usr/bin/env bash
# Whether a version already exists after a commit on the default branch
# (README, Application repos). Sourced by action.yml and by test.sh.

# An rc or a release: the tags the org's workflows cut.
VERSION_TAG='^v[0-9]+\.[0-9]+\.[0-9]+(-rc\.[0-9]+)?$'

# newer_version <commit> <ref>
#
# Prints a version tag on a commit after <commit> that <ref> contains, and
# returns 0, when <commit> carries no version of its own. Returns 1 and prints
# nothing otherwise: a commit that carries its own tag is a run again, which
# finishes what it began; a tag on another branch, or before the commit, is no
# later version. Returns 2 when a revision does not exist.
newer_version() {
  local commit=$1 ref=$2 tag
  commit=$(git rev-parse --verify --quiet "$commit^{commit}") || { echo "No commit $1." >&2; return 2; }
  git rev-parse --verify --quiet "$ref^{commit}" > /dev/null || { echo "No revision $ref." >&2; return 2; }
  while IFS= read -r tag; do
    [[ $tag =~ $VERSION_TAG ]] && return 1
  done < <(git tag --points-at "$commit" --list 'v*')
  while IFS= read -r tag; do
    if [[ $tag =~ $VERSION_TAG ]]; then
      printf '%s\n' "$tag"
      return 0
    fi
  done < <(git tag --merged "$ref" --contains "$commit" --list 'v*' --sort=-v:refname)
  return 1
}

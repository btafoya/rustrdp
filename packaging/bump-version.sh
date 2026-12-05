#!/usr/bin/env bash
# Bump the patch version in the workspace Cargo.toml so builds never share a filename.
# Sourced by the packaging scripts; NO_BUMP=1 rebuilds the current version (e.g. after a failed run).
if [ -z "${NO_BUMP:-}" ]; then
  cur=$(sed -n 's/^version = "\([0-9]*\.[0-9]*\.[0-9]*\)"$/\1/p' Cargo.toml | head -1)
  [ -n "$cur" ] || { echo "no version in Cargo.toml" >&2; exit 1; }
  next="${cur%.*}.$((${cur##*.} + 1))"
  sed -i "0,/^version = \"$cur\"\$/s//version = \"$next\"/" Cargo.toml
  echo "version $cur -> $next"
fi

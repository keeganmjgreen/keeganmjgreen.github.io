#!/usr/bin/env bash
# Initializes the submodules for a local build, mirroring .github/workflows/deploy.yml.
set -euo pipefail
cd "$(dirname "$0")"

git submodule update --init

for book in how-phasors-work how-electricity-markets-work; do
  git -C "$book" fetch --depth=1 origin main
  git -C "$book" checkout --detach FETCH_HEAD
  rm -f "$book/myst.yml" # Each book's own project config; the blog's myst.yml includes the chapters.
done

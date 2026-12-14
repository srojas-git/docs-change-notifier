#!/usr/bin/env bash
# Scans tracked + staged + untracked-not-ignored files for terms listed in .sanitize-terms.txt.
set -u
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "sanitize-check: not a git repo" >&2; exit 2; }
cd "$ROOT"
TERMS=".sanitize-terms.txt"
if [ ! -f "$TERMS" ]; then
  echo "sanitize-check: WARNING: $TERMS not found, skipping check" >&2
  exit 0
fi
FILES=$(git ls-files -co --exclude-standard | grep -vxF "$TERMS" | sort -u)
MATCHES=""
if [ -n "$FILES" ]; then
  MATCHES=$(echo "$FILES" | tr '\n' '\0' | xargs -0 grep -niIF -f "$TERMS" 2>/dev/null || true)
fi
if [ -n "$MATCHES" ]; then
  echo "$MATCHES"
  echo "sanitize-check: FAILED (forbidden terms found)"
  exit 1
fi
echo "sanitize-check: OK"

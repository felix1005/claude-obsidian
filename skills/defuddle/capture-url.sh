#!/usr/bin/env bash
# capture-url.sh — fetch a URL as clean markdown, automatically falling back to
# a headless-chromium render for JS-rendered pages that static defuddle can't read.
#
# This is the preferred entry point for URL capture (wiki-ingest calls it):
#   1. Fast path:  defuddle parse <url> --md          (static HTTP fetch)
#   2. If that returns thin content, render the DOM with chromium and clean that.
# Clean markdown goes to stdout; diagnostics go to stderr.
#
# Exit status (so callers can decide whether to fall back to WebFetch):
#   0    emitted markdown of at least DEFUDDLE_MIN_CHARS chars (usable content)
#   3    best available result was thin/empty — caller should fall back
#   127  defuddle not installed
#
# Usage: capture-url.sh <url>
# Env:
#   DEFUDDLE_MIN_CHARS        min chars before a result is trusted as usable (default 300)
#   PLAYWRIGHT_BROWSERS_PATH  shared browser path (default /ms-playwright)
set -euo pipefail

URL="${1:?usage: capture-url.sh <url>}"
MIN_CHARS="${DEFUDDLE_MIN_CHARS:-300}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-/ms-playwright}"

command -v defuddle >/dev/null 2>&1 || {
  echo "capture-url: defuddle not installed (npm i -g defuddle-cli)" >&2
  exit 127
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Emit content, then exit 0 if it clears the usable bar, else 3 so the caller
# (e.g. wiki-ingest) can fall back to WebFetch instead of filing an empty note.
emit_and_exit() {
  printf '%s\n' "$1"
  if [ "${#1}" -ge "$MIN_CHARS" ]; then
    exit 0
  fi
  echo "capture-url: result thin (${#1} chars < ${MIN_CHARS}); caller should fall back to WebFetch" >&2
  exit 3
}

# 1) Fast path — static fetch + defuddle
static="$(defuddle parse "$URL" --md 2>/dev/null || true)"
if [ "${#static}" -ge "$MIN_CHARS" ]; then
  emit_and_exit "$static"
fi

# 2) Fallback — render the DOM with chromium, then defuddle the rendered HTML
echo "capture-url: static content thin (${#static} chars < ${MIN_CHARS}) — rendering with chromium…" >&2
best="$static"
if ! command -v npm >/dev/null 2>&1; then
  echo "capture-url: npm not found; cannot resolve global playwright for render fallback" >&2
elif node_modules="$(npm root -g 2>/dev/null)" && [ -n "$node_modules" ]; then
  if NODE_PATH="$node_modules" node "$HERE/render.js" "$URL" >"$tmp/page.html" 2>"$tmp/err" && [ -s "$tmp/page.html" ]; then
    rendered="$(defuddle parse "$tmp/page.html" --md 2>/dev/null || true)"
    if [ "${#rendered}" -gt "${#best}" ]; then
      best="$rendered"
    fi
  else
    echo "capture-url: render failed — $(head -1 "$tmp/err" 2>/dev/null)" >&2
  fi
else
  echo "capture-url: could not resolve global node_modules; skipping render fallback" >&2
fi

emit_and_exit "$best"

#!/usr/bin/env bash
# test_capture_url.sh — unit tests for skills/defuddle/capture-url.sh.
#
# Hermetic: no network, no Playwright, no real chromium. Stub `defuddle`, `node`,
# and `npm` on PATH so the threshold + fallback + exit-code logic can be verified
# in isolation. Covers:
#   - static path sufficient -> exit 0, no render attempted
#   - static thin, render succeeds with richer content -> exit 0, render used
#   - static thin, render fails (node non-zero) -> exit 3
#   - static thin, render produces nothing better -> exit 3
#   - defuddle missing on PATH -> exit 127
#
# Usage: bash tests/test_capture_url.sh

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CAPTURE_SH="$ROOT/skills/defuddle/capture-url.sh"

PASS=0
FAIL=0

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "OK   $label"
    PASS=$((PASS + 1))
  else
    echo "FAIL $label: expected '$expected', got '$actual'"
    FAIL=$((FAIL + 1))
  fi
}

assert_contains() {
  local label="$1" needle="$2" haystack="$3"
  case "$haystack" in
    *"$needle"*)
      echo "OK   $label"
      PASS=$((PASS + 1))
      ;;
    *)
      echo "FAIL $label: '$needle' not in output"
      FAIL=$((FAIL + 1))
      ;;
  esac
}

SANDBOX=$(mktemp -d /tmp/capture-url-test-XXXXXX)
trap 'rm -rf "$SANDBOX"' EXIT

# ── Stub executables ─────────────────────────────────────────────────────────
# defuddle: `parse <source> --md`. A *.html source is the rendered file (returns
# $STUB_RENDER_OUT); anything else is the URL static fetch (returns $STUB_STATIC_OUT).
BIN="$SANDBOX/bin"
mkdir -p "$BIN"
cat > "$BIN/defuddle" <<'EOF'
#!/usr/bin/env bash
src="$2"
case "$src" in
  *.html) printf '%s' "${STUB_RENDER_OUT:-}";;
  *)      printf '%s' "${STUB_STATIC_OUT:-}";;
esac
EOF
# node: ignores the render.js path; records that render was attempted, emits
# $STUB_RENDER_HTML to stdout (captured into page.html), exits $STUB_NODE_RC.
cat > "$BIN/node" <<'EOF'
#!/usr/bin/env bash
touch "$RENDER_MARKER"
rc="${STUB_NODE_RC:-0}"
if [ "$rc" != "0" ]; then
  echo "stub render error" >&2
  exit "$rc"
fi
printf '%s' "${STUB_RENDER_HTML:-<html><body>x</body></html>}"
EOF
cat > "$BIN/npm" <<'EOF'
#!/usr/bin/env bash
# only used as `npm root -g`
echo "/fake/node_modules"
EOF
chmod +x "$BIN/defuddle" "$BIN/node" "$BIN/npm"

LONG="$(printf 'A%.0s' $(seq 1 400))"   # 400 chars, clears default MIN_CHARS=300
export DEFUDDLE_MIN_CHARS=300
RENDER_MARKER="$SANDBOX/render-attempted"
export RENDER_MARKER

run_capture() {  # runs capture-url.sh with the stub PATH; sets OUT and RC
  rm -f "$RENDER_MARKER"
  OUT="$(PATH="$BIN:$PATH" bash "$CAPTURE_SH" "https://example.com/article" 2>/dev/null)"
  RC=$?
}

# ── Case 1: static sufficient -> exit 0, no render ──────────────────────────
export STUB_STATIC_OUT="$LONG" STUB_RENDER_OUT="" STUB_NODE_RC=0
run_capture
assert_eq       "static-sufficient exit 0" "0" "$RC"
assert_contains "static-sufficient emits static" "$LONG" "$OUT"
assert_true_no_marker() { [ ! -e "$RENDER_MARKER" ]; }
if assert_true_no_marker; then echo "OK   static-sufficient skipped render"; PASS=$((PASS+1));
else echo "FAIL static-sufficient should not render"; FAIL=$((FAIL+1)); fi

# ── Case 2: static thin, render richer -> exit 0, render used ───────────────
export STUB_STATIC_OUT="" STUB_RENDER_OUT="$LONG" STUB_NODE_RC=0
run_capture
assert_eq       "thin-then-render exit 0" "0" "$RC"
assert_contains "thin-then-render emits rendered" "$LONG" "$OUT"
if [ -e "$RENDER_MARKER" ]; then echo "OK   thin-then-render attempted render"; PASS=$((PASS+1));
else echo "FAIL thin-then-render should render"; FAIL=$((FAIL+1)); fi

# ── Case 3: static thin, render fails -> exit 3 ─────────────────────────────
export STUB_STATIC_OUT="" STUB_RENDER_OUT="$LONG" STUB_NODE_RC=1
run_capture
assert_eq "render-fail exit 3" "3" "$RC"

# ── Case 4: static thin, render no better -> exit 3 ─────────────────────────
export STUB_STATIC_OUT="" STUB_RENDER_OUT="" STUB_NODE_RC=0
run_capture
assert_eq "render-empty exit 3" "3" "$RC"

# ── Case 5: defuddle missing -> exit 127 ────────────────────────────────────
# Minimal PATH with only coreutils dir(s) but no defuddle stub.
OUT="$(PATH="/usr/bin:/bin" bash "$CAPTURE_SH" "https://example.com/article" 2>/dev/null)"; RC=$?
assert_eq "defuddle-missing exit 127" "127" "$RC"

echo
echo "capture-url tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]

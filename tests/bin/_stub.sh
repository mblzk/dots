# Sourced by the stub tools: log the call, optionally fail, require a fake root.
set -euo pipefail
stub_name=$(basename "$0")
if [[ -n ${DOTS_STUB_LOG:-} ]]; then
    { printf '%s' "$stub_name"; printf ' %q' "$@"; printf '\n'; } >>"$DOTS_STUB_LOG"
fi
[[ -n ${DOTS_ROOT:-} && $DOTS_ROOT != / ]] || { echo "$stub_name stub: DOTS_ROOT must be a fake root" >&2; exit 99; }
for f in ${DOTS_STUB_FAIL:-}; do
    [[ $f == "$stub_name" ]] && { echo "$stub_name stub: failing on purpose" >&2; exit 1; }
done
true

#!/usr/bin/env bash
# helpers.sh — Shell utilities for querying live Modal state.
#
# Source this file:  source path/to/helpers.sh
#
# These helpers are for inspecting running/recent apps, containers, and
# volume contents. They are NOT a starting point — read the Modal source
# code first to understand app names, volumes, secrets, and entrypoints.
# Use these when live state becomes contextually relevant (debugging a
# failure, checking outputs, attaching to a running container).
#
# All entity names (app names, volume names) are passed as arguments, not
# configured — the source code is the single source of truth for those.
#
# NOTE: uv and jq paths are resolved at source time to work around Claude
# Code sandbox PATH restrictions on certain function/file patterns.

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

_M_UV="$(command -v uv 2>/dev/null || echo uv)"
_M_JQ="$(command -v jq 2>/dev/null || echo jq)"

_m() { "$_M_UV" run modal "$@"; }
_jq() { "$_M_JQ" "$@"; }

# ---------------------------------------------------------------------------
# Context
# ---------------------------------------------------------------------------

# Active environment name (the one runtime variable source code doesn't tell you).
menv() { _m environment list --json | _jq -r '.[] | select(.active == "True") | .name'; }

# ---------------------------------------------------------------------------
# Apps
# ---------------------------------------------------------------------------

# List apps matching a pattern (required). Filters by Description (app name).
ma() {
  local pattern="${1:?usage: ma PATTERN}"
  _m app list --json | _jq --arg p "$pattern" '[.[] | select(.Description | test($p; "i"))]'
}

# Recent apps only (last 24h), optionally filtered.
ma-recent() {
  local pattern="${1:-}"
  local cutoff
  cutoff=$(date -u -d '24 hours ago' '+%Y-%m-%d %H:%M' 2>/dev/null || date -u -v-24H '+%Y-%m-%d %H:%M')
  if [[ -z "$pattern" ]]; then
    _m app list --json | _jq --arg c "$cutoff" '[.[] | select(.["Created at"] > $c)]'
  else
    _m app list --json | _jq --arg p "$pattern" --arg c "$cutoff" \
      '[.[] | select((.Description | test($p; "i")) and .["Created at"] > $c)]'
  fi
}

ma-running() {
  _m app list --json | _jq '[.[] | select(.State == "running")]'
}

ma-logs() {
  local app="${1:?usage: ma-logs APP_NAME_OR_ID}"
  shift
  _m app logs --timestamps "$app" "$@"
}

# Capture last N lines of app logs (default 100). Prevents context flooding.
ma-tail() {
  local app="${1:?usage: ma-tail APP_NAME_OR_ID [N]}"
  local n="${2:-100}"
  _m app logs "$app" 2>&1 | tail -n "$n"
}

ma-history() {
  local app="${1:?usage: ma-history APP_NAME_OR_ID}"
  _m app history --json "$app"
}

ma-stop() {
  local app="${1:?usage: ma-stop APP_NAME_OR_ID}"
  _m app stop "$app"
}

# ---------------------------------------------------------------------------
# Containers
# ---------------------------------------------------------------------------

# List containers, optionally filtered by pattern across all fields.
mc() {
  local pattern="${1:-}"
  if [[ -z "$pattern" ]]; then
    _m container list --json
  else
    _m container list --json | _jq --arg p "$pattern" '[.[] | select(. | tostring | test($p; "i"))]'
  fi
}

# Extract just container IDs, optionally filtered (the key primitive for piping).
mc-id() {
  local pattern="${1:-}"
  if [[ -z "$pattern" ]]; then
    _m container list --json | _jq -r '.[]."Container ID"'
  else
    _m container list --json | _jq -r --arg p "$pattern" '.[] | select(. | tostring | test($p; "i")) | ."Container ID"'
  fi
}

mc-logs() {
  local id="${1:?usage: mc-logs CONTAINER_ID}"
  shift
  _m container logs --timestamps "$id" "$@"
}

mc-exec() {
  local id="${1:?usage: mc-exec CONTAINER_ID CMD...}"
  shift
  _m container exec "$id" "$@"
}

mc-stop() {
  local id="${1:?usage: mc-stop CONTAINER_ID}"
  _m container stop "$id"
}

# ---------------------------------------------------------------------------
# Volumes
# ---------------------------------------------------------------------------

# List contents of a volume at a path. Volume name is required — you know
# it from reading the project's Modal source code.
mvol-dir() {
  local vol="${1:?usage: mvol-dir VOLUME [PATH]}"
  local path="${2:-/}"
  _m volume ls --json "$vol" "$path"
}

# Recursive volume listing (human-readable tree).
mvol-tree() {
  local vol="${1:?usage: mvol-tree VOLUME [PATH]}"
  local root="${2:-/}"
  _mvol_tree_recurse "$vol" "$root" ""
}

_mvol_tree_recurse() {
  local vol="$1" path="$2" indent="$3"
  local entries
  entries=$(_m volume ls --json "$vol" "$path" 2>/dev/null) || return
  echo "$entries" | _jq -r '.[] | "\(.Type)\t\(.Filename)\t\(.Size)"' | while IFS=$'\t' read -r type name size; do
    if [[ "$type" == "dir" ]]; then
      echo "${indent}${name}/"
      _mvol_tree_recurse "$vol" "${path%/}/${name}" "  ${indent}"
    else
      echo "${indent}${name}  (${size})"
    fi
  done
}

mvol-get() {
  local vol="${1:?usage: mvol-get VOLUME REMOTE_PATH [LOCAL_PATH]}"
  local remote="${2:?usage: mvol-get VOLUME REMOTE_PATH [LOCAL_PATH]}"
  local local_path="${3:-.}"
  _m volume get "$vol" "$remote" "$local_path"
}

# ---------------------------------------------------------------------------
# Compound
# ---------------------------------------------------------------------------

# Quick status: recent apps + running containers.
mstatus() {
  local pattern="${1:-}"
  local apps containers
  apps=$(ma-recent "$pattern" 2>/dev/null)
  containers=$(mc "$pattern" 2>/dev/null)
  _jq -n \
    --argjson apps "${apps:-[]}" \
    --argjson containers "${containers:-[]}" \
    '{"apps": $apps, "containers": $containers}'
}

# Spawn a detached run and immediately tail its logs. All args are passed
# to `modal run -d`. Extracts the app ID from spawn output and streams
# logs until the app finishes.
mrun-tail() {
  local logfile="/tmp/modal_spawn_$$.log"
  _m run -d "$@" 2>&1 | tee "$logfile"
  local app_id
  app_id=$(grep -oP 'ap-\S+' "$logfile" | head -1)
  rm -f "$logfile"
  if [[ -z "$app_id" ]]; then
    echo "mrun-tail: could not extract app ID from spawn output" >&2
    return 1
  fi
  echo "--- tailing $app_id ---"
  _m app logs "$app_id"
}

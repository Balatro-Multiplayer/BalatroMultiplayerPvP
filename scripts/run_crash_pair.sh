#!/usr/bin/env bash
# Crash/rejoin pair run (macOS): two real clients play a PvP match, one is killed
# with SIGKILL at a chosen point (a full game crash: no cleanup, no goodbye to the
# server), relaunched as the same account after a pause, clicks Reconnect, and both
# play on. Everything is kept in a run dir and summarised in report.md.
#
#   bash scripts/run_crash_pair.sh
#   BMP_CRASH_AT=shop BMP_CRASH_ROLE=host bash scripts/run_crash_pair.sh
#
# Env:
#   BMP_CRASH_AT        blind_select | pvp_mid | pvp_scoring | shop   (default pvp_mid)
#   BMP_CRASH_ROLE      host | guest                                   (default guest)
#   BMP_CRASH_DOWNTIME  seconds the crashed game stays dead           (default 5;
#                       the local server holds a seat for 120 s)
#   SCENARIO_TIMEOUT    seconds for the whole run                     (default 900)
#   BALATRO_DIR, BMP_SERVER_DIR, BMP_CRASH_RUNS_DIR
#
# Needs the same setup as run_pair.sh (tests/scenarios/pair.md): Mods/MultiplayerPvP
# and Mods/MultiplayerAPI linking these checkouts, and a local server on :7350.
set -euo pipefail

NAME=pair_crash_rejoin
SELECTOR="MultiplayerPvP:$NAME"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORKSPACE="$(cd "$REPO/.." && pwd -P)"
MODS="$HOME/Library/Application Support/Balatro/Mods"
GAME_DIR="${BALATRO_DIR:-$HOME/Library/Application Support/Steam/steamapps/common/Balatro}"
if [[ -z "${BMP_SERVER_DIR:-}" && -f "$WORKSPACE/BalatroMultiplayerServer/compose.local.yml" ]]; then
  SERVER_DIR="$WORKSPACE/BalatroMultiplayerServer"
else
  SERVER_DIR="${BMP_SERVER_DIR:-$REPO/.context/BalatroMultiplayerServer}"
fi
RUNS_DIR="${BMP_CRASH_RUNS_DIR:-$WORKSPACE/crash_runs}"
HEALTH="http://127.0.0.1:7350/healthcheck"
TIMEOUT="${SCENARIO_TIMEOUT:-900}"
CRASH_AT="${BMP_CRASH_AT:-pvp_mid}"
VICTIM="${BMP_CRASH_ROLE:-guest}"
DOWNTIME="${BMP_CRASH_DOWNTIME:-5}"
ROLES=(host guest)
dev_link=
declare -a pids=()
victim_pid=
rejoin_pid=

die() {
  printf 'crash-pair: %s\n' "$*" >&2
  exit 1
}
say() { printf 'crash-pair: %s\n' "$*"; }

case "$CRASH_AT" in blind_select | pvp_mid | pvp_scoring | shop | timer) ;; *) die "BMP_CRASH_AT must be blind_select, pvp_mid, pvp_scoring, shop or timer" ;; esac
case "$VICTIM" in host | guest) ;; *) die "BMP_CRASH_ROLE must be host or guest" ;; esac
[[ "$DOWNTIME" =~ ^[0-9]+$ ]] || die "BMP_CRASH_DOWNTIME must be whole seconds"
[[ -f "$REPO/tests/scenarios/$NAME.lua" ]] || die "no tests/scenarios/$NAME.lua"

# --- setup checks (nothing is changed here; each failure says how to fix it) ---
[[ -x "$GAME_DIR/Balatro.app/Contents/MacOS/love" ]] || die "no Balatro at $GAME_DIR; set BALATRO_DIR"
[[ -f "$GAME_DIR/run_lovely_macos.sh" || -f "$GAME_DIR/liblovely.dylib" ]] || die "Lovely is not installed in $GAME_DIR"
link_check() {
  local name="$1" want="$2"
  [[ "$(cd "$MODS/$name" 2>/dev/null && pwd -P)" == "$want" ]] && return
  printf 'crash-pair: Mods/%s must link %s. To fix:\n' "$name" "$want" >&2
  printf '  rm "%s/%s" && ln -s "%s" "%s/%s"\n' "$MODS" "$name" "$want" "$MODS" "$name" >&2
  exit 1
}
link_check MultiplayerPvP "$REPO"
link_check MultiplayerAPI "$WORKSPACE/BalatroMultiplayerAPI"
if pgrep -x love >/dev/null; then die "Balatro is already running; quit it first"; fi
curl -fs "$HEALTH" >/dev/null || die "no server on :7350. Start it with: docker compose -f \"$SERVER_DIR/compose.local.yml\" up -d nakama"

# Lovely's macOS launcher, or what it does when the script isn't there.
launch_game() {
  if [[ -f "$GAME_DIR/run_lovely_macos.sh" ]]; then
    exec bash "$GAME_DIR/run_lovely_macos.sh"
  fi
  cd "$GAME_DIR"
  DYLD_INSERT_LIBRARIES=liblovely.dylib exec ./Balatro.app/Contents/MacOS/love
}

mkdir -p "$RUNS_DIR"
RUN_ID="$(date +%Y%m%d-%H%M%S)-$CRASH_AT-$VICTIM"
RUN_DIR="$RUNS_DIR/$RUN_ID"
mkdir -p "$RUN_DIR"
touch "$RUN_DIR/started"
started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TAG="$(LC_ALL=C tr -dc 'a-zA-Z0-9' </dev/urandom | head -c 6 || true)"

meta() { printf '%s=%s\n' "$1" "$2" >>"$RUN_DIR/meta.env"; }
meta crash_at "$CRASH_AT"
meta victim "$VICTIM"
meta downtime "$DOWNTIME"
meta run_id "$RUN_ID"
meta started_epoch "$(date +%s)"

kill_tree() {
  local pid="$1"
  [[ -n "$pid" ]] || return 0
  pkill -KILL -P "$pid" 2>/dev/null || true
  kill -KILL "$pid" 2>/dev/null || true
}

cleanup() {
  local pid
  for pid in ${pids[@]+"${pids[@]}"} "$rejoin_pid"; do kill_tree "$pid"; done
  [[ -z "$dev_link" ]] || rm -f "$dev_link"
  docker logs --since "$started_at" bmp-nakama >"$RUN_DIR/nakama.log" 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# The Dev mod (server dev/client) picks each game's account; linked for this run only.
dev_installed=0
for entry in "$MODS"/*; do [[ -f "$entry/MultiplayerDev.json" ]] && dev_installed=1; done
if [[ "$dev_installed" -eq 0 ]]; then
  [[ -f "$SERVER_DIR/dev/client/MultiplayerDev.json" ]] || die "no Dev mod at $SERVER_DIR/dev/client"
  dev_link="$MODS/MultiplayerDev"
  ln -s "$SERVER_DIR/dev/client" "$dev_link"
fi

# Same name on relaunch = same Device account = the server still holds its seat.
start_role() {
  local role="$1" phase="$2" run="$3"
  BMP_SCENARIO="$SELECTOR" BMP_SCENARIO_QUIT=1 BMP_SCENARIO_RUN_ID="$run" \
    BMP_IMPERSONATE_NAME="crash-$role-$TAG" BMP_ROLE="$role" BMP_ROLES="${ROLES[*]}" BMP_PAIR_DIR="$RUN_DIR" \
    BMP_CRASH_AT="$CRASH_AT" BMP_CRASH_ROLE="$VICTIM" BMP_CRASH_PHASE="$phase" \
    launch_game >"$RUN_DIR/$run.launch.log" 2>&1 &
  LAST_PID=$!
}

say "run dir $RUN_DIR"
say "crash point $CRASH_AT, victim $VICTIM, downtime ${DOWNTIME}s"
for role in "${ROLES[@]}"; do
  start_role "$role" live "$RUN_ID-$role"
  pids+=("$LAST_PID")
  [[ "$role" == "$VICTIM" ]] && victim_pid="$LAST_PID"
  sleep 2 # Lovely names logs by the second; same-second launches share one file.
done

alive() { [[ -n "$1" ]] && kill -0 "$1" 2>/dev/null; }

crashed=0
for ((second = 0; second < TIMEOUT; second++)); do
  if [[ "$crashed" -eq 0 && -f "$RUN_DIR/value.crash_now" ]]; then
    crashed=1
    say "crash point '$(cat "$RUN_DIR/value.crash_now")' reached; killing the $VICTIM's game (SIGKILL)"
    meta crash_epoch "$(date +%s)"
    kill_tree "$victim_pid"
    sleep "$DOWNTIME"
    say "relaunching the $VICTIM as the same account"
    meta relaunch_epoch "$(date +%s)"
    start_role "$VICTIM" rejoin "$RUN_ID-$VICTIM-rejoin"
    rejoin_pid="$LAST_PID"
  fi
  running=0
  for pid in ${pids[@]+"${pids[@]}"} "$rejoin_pid"; do
    if alive "$pid"; then running=1; fi
  done
  [[ "$running" -eq 0 ]] && break
  # A survivor alone, with no crash coming, would wait out its whole timeout.
  if [[ "$crashed" -eq 0 ]] && ! alive "$victim_pid"; then
    say "the $VICTIM's game exited before its crash point; stopping"
    break
  fi
  sleep 1
done
meta ended_epoch "$(date +%s)"
[[ "$running" -eq 0 ]] || say "timed out after ${TIMEOUT}s; collecting what there is"
[[ "$crashed" -eq 1 ]] || say "the crash point was never reached"

# Each game writes its own Lovely log; the START line's run id says whose it is.
# Copied, not linked, so the run dir stays whole when Lovely rotates logs.
collect() {
  local run="$1" start="BMP_SCENARIO START $SELECTOR run=$1" log= candidate
  for candidate in "$MODS/lovely/log/"*; do
    [[ -f "$candidate" && "$candidate" -nt "$RUN_DIR/started" ]] || continue
    # Exact run id: "...-guest" must not match "...-guest-rejoin".
    if grep -Eq "$(printf '%s' "$start" | sed 's/[][\\.^$*+?(){}|/]/\\&/g')[[:space:]]*\$" "$candidate"; then log="$candidate"; fi
  done
  if [[ -z "$log" ]]; then
    say "$run: no Lovely log"
    return
  fi
  cp "$log" "$RUN_DIR/$run.lovely.log"
}
collect "$RUN_ID-host"
collect "$RUN_ID-guest"
collect "$RUN_ID-$VICTIM-rejoin"
cleanup
trap - EXIT

# report.md: every client's PASS/FAIL lines; the scenario's checks are the verdict.
{
  printf '# Crash/rejoin run %s\n\ncrash point %s, victim %s, downtime %ss\n' "$RUN_ID" "$CRASH_AT" "$VICTIM" "$DOWNTIME"
  for log in "$RUN_DIR"/*.lovely.log; do
    printf '\n## %s\n\n' "$(basename "$log" .lovely.log)"
    grep -ao 'BMP_SCENARIO \(PASS\|FAIL\|DONE\).*' "$log" | sed 's/^BMP_SCENARIO /- /' || echo "- no results (killed)"
  done
} >"$RUN_DIR/report.md"
grep -q ' FAIL ' "$RUN_DIR/report.md" && say "some checks failed"
say "report: $RUN_DIR/report.md"

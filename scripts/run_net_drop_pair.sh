#!/usr/bin/env bash
# Network-drop pair run (macOS): two real clients play a PvP match; the victim's game
# talks to the server through a relay (scripts/net_relay.py), and the scenario cuts
# that relay mid-match. The game keeps running and the player keeps playing offline;
# then the network comes back, or the player quits. Kept in a run dir with a report.
#
#   bash scripts/run_net_drop_pair.sh
#   BMP_DROP_AT=blind_lose BMP_DROP_AFTER=quit bash scripts/run_net_drop_pair.sh
#
# Env:
#   BMP_DROP_AT        blind_lose | pvp_lose | shop | timer   (default pvp_lose)
#   BMP_DROP_ROLE      host | guest                           (default guest)
#   BMP_DROP_AFTER     restore | quit                         (default restore)
#   BMP_DROP_HOLD      seconds offline after the offline play (default 5)
#   BMP_RELAY_PORT     the relay's port                       (default 7360)
#   SCENARIO_TIMEOUT   seconds for the whole run              (default 900)
#   BALATRO_DIR, BMP_SERVER_DIR, BMP_CRASH_RUNS_DIR
#
# Same setup as run_crash_pair.sh (tests/scenarios/crash_rejoin.md).
set -euo pipefail

NAME=pair_net_drop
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
DROP_AT="${BMP_DROP_AT:-pvp_lose}"
VICTIM="${BMP_DROP_ROLE:-guest}"
AFTER="${BMP_DROP_AFTER:-restore}"
HOLD="${BMP_DROP_HOLD:-5}"
RELAY_PORT="${BMP_RELAY_PORT:-7360}"
ROLES=(host guest)
dev_link=
declare -a pids=()
victim_pid=
relay_pid=

die() {
  printf 'net-drop: %s\n' "$*" >&2
  exit 1
}
say() { printf 'net-drop: %s\n' "$*"; }

case "$DROP_AT" in blind_lose | pvp_lose | shop | timer) ;; *) die "BMP_DROP_AT must be blind_lose, pvp_lose, shop or timer" ;; esac
case "$VICTIM" in host | guest) ;; *) die "BMP_DROP_ROLE must be host or guest" ;; esac
case "$AFTER" in restore | quit) ;; *) die "BMP_DROP_AFTER must be restore or quit" ;; esac
[[ "$HOLD" =~ ^[0-9]+$ ]] || die "BMP_DROP_HOLD must be whole seconds"
[[ "$RELAY_PORT" =~ ^[0-9]+$ ]] || die "BMP_RELAY_PORT must be a port number"
[[ -f "$REPO/tests/scenarios/$NAME.lua" ]] || die "no tests/scenarios/$NAME.lua"

# --- setup checks (nothing is changed here; each failure says how to fix it) ---
[[ -x "$GAME_DIR/Balatro.app/Contents/MacOS/love" ]] || die "no Balatro at $GAME_DIR; set BALATRO_DIR"
[[ -f "$GAME_DIR/run_lovely_macos.sh" || -f "$GAME_DIR/liblovely.dylib" ]] || die "Lovely is not installed in $GAME_DIR"
link_check() {
  local name="$1" want="$2"
  [[ "$(cd "$MODS/$name" 2>/dev/null && pwd -P)" == "$want" ]] && return
  printf 'net-drop: Mods/%s must link %s. To fix:\n' "$name" "$want" >&2
  printf '  rm "%s/%s" && ln -s "%s" "%s/%s"\n' "$MODS" "$name" "$want" "$MODS" "$name" >&2
  exit 1
}
link_check MultiplayerPvP "$REPO"
link_check MultiplayerAPI "$WORKSPACE/BalatroMultiplayerAPI"
if pgrep -x love >/dev/null; then die "Balatro is already running; quit it first"; fi
if lsof -nP -iTCP:"$RELAY_PORT" -sTCP:LISTEN >/dev/null 2>&1; then die "port $RELAY_PORT is taken; set BMP_RELAY_PORT"; fi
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
RUN_ID="$(date +%Y%m%d-%H%M%S)-net-$DROP_AT-$AFTER-$VICTIM"
RUN_DIR="$RUNS_DIR/$RUN_ID"
mkdir -p "$RUN_DIR"
touch "$RUN_DIR/started"
started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TAG="$(LC_ALL=C tr -dc 'a-zA-Z0-9' </dev/urandom | head -c 6 || true)"

meta() { printf '%s=%s\n' "$1" "$2" >>"$RUN_DIR/meta.env"; }
meta drop_at "$DROP_AT"
meta victim "$VICTIM"
meta after "$AFTER"
meta hold "$HOLD"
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
  for pid in ${pids[@]+"${pids[@]}"} "$relay_pid"; do kill_tree "$pid"; done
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
  local role="$1" run="$2" relay=
  [[ "$role" == "$VICTIM" ]] && relay="$RELAY_PORT"
  BMP_SCENARIO="$SELECTOR" BMP_SCENARIO_QUIT=1 BMP_SCENARIO_RUN_ID="$run" \
    BMP_IMPERSONATE_NAME="net-$role-$TAG" BMP_ROLE="$role" BMP_ROLES="${ROLES[*]}" BMP_PAIR_DIR="$RUN_DIR" \
    BMP_DROP_AT="$DROP_AT" BMP_DROP_ROLE="$VICTIM" BMP_DROP_AFTER="$AFTER" BMP_DROP_HOLD="$HOLD" \
    BMP_RELAY_PORT="$relay" BMP_STRONG_ROLE="${BMP_STRONG_ROLE:-host}" \
    launch_game >"$RUN_DIR/$run.launch.log" 2>&1 &
  LAST_PID=$!
}

# The victim's network: open until the scenario writes "cut" into value.net_mode.
python3 "$REPO/scripts/net_relay.py" "$RELAY_PORT" 7350 "$RUN_DIR/value.net_mode" "$RUN_DIR/relay.log" &
relay_pid=$!
sleep 1
alive_relay() { kill -0 "$relay_pid" 2>/dev/null; }
alive_relay || die "the relay did not start (see $RUN_DIR/relay.log)"

say "run dir $RUN_DIR"
say "drop point $DROP_AT, victim $VICTIM, then $AFTER"
for role in "${ROLES[@]}"; do
  start_role "$role" "$RUN_ID-$role"
  pids+=("$LAST_PID")
  [[ "$role" == "$VICTIM" ]] && victim_pid="$LAST_PID"
  sleep 2 # Lovely names logs by the second; same-second launches share one file.
done

alive() { [[ -n "$1" ]] && kill -0 "$1" 2>/dev/null; }

quit=0
cut_seen=0
for ((second = 0; second < TIMEOUT; second++)); do
  if [[ "$cut_seen" -eq 0 && "$(cat "$RUN_DIR/value.net_mode" 2>/dev/null)" == cut ]]; then
    cut_seen=1
    say "the $VICTIM's network is cut"
    meta cut_epoch "$(date +%s)"
  fi
  if [[ "$quit" -eq 0 && -f "$RUN_DIR/value.quit_now" ]]; then
    quit=1
    say "the $VICTIM quits while offline; closing its game"
    meta quit_epoch "$(date +%s)"
    kill_tree "$victim_pid"
  fi
  running=0
  for pid in ${pids[@]+"${pids[@]}"}; do
    if alive "$pid"; then running=1; fi
  done
  [[ "$running" -eq 0 ]] && break
  sleep 1
done
meta ended_epoch "$(date +%s)"
[[ "$running" -eq 0 ]] || say "timed out after ${TIMEOUT}s; collecting what there is"
[[ "$cut_seen" -eq 1 ]] || say "the network was never cut"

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
cleanup
trap - EXIT

python3 "$REPO/scripts/net_report.py" "$RUN_DIR" || say "report failed; raw logs are in $RUN_DIR"
say "report: $RUN_DIR/report.md"

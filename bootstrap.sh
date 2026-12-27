#!/usr/bin/env bash
# bootstrap.sh — remet toute la chaîne en route après un reboot ou un crash (idempotent, ~1 s si tout va bien) :
#   1) proxy clés 8791 + LiteLLM 4000   (start.sh --check)
#   2) tunnel wstunnel gateway 4001      (tunnel.sh ensure)
#   3) chien de garde supervise.sh
#
#   bash bootstrap.sh          remet en route
#   bash bootstrap.sh --status état complet (sans rien démarrer)
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ETAT="$DIR/.etat"; mkdir -p "$ETAT" "$DIR/logs"

if [ "${1:-}" = "--status" ]; then
  bash "$DIR/start.sh" --status
  bash "$DIR/tunnel.sh" status
  if pgrep -f 'supervise[.]sh' >/dev/null 2>&1; then echo "supervise : OK ($(pgrep -f 'supervise[.]sh' | tr '\n' ' '))"; else echo "supervise : KO"; fi
  exit 0
fi

bash "$DIR/start.sh" --check
bash "$DIR/tunnel.sh" ensure
if ! pgrep -f 'supervise[.]sh' >/dev/null 2>&1; then
  setsid nohup bash "$DIR/supervise.sh" >> "$DIR/supervise.log" 2>&1 < /dev/null &
  sleep 1
fi
bash "$DIR/bootstrap.sh" --status
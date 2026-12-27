#!/usr/bin/env bash
# supervise.sh — chien de garde de la chaîne LiteLLM « équipe » :
#   proxy 8791 + LiteLLM 4000 + tunnel wstunnel (gateway 4001).
# Boucle infinie : toutes les N secondes vérifie la santé ; après 2 échecs consécutifs,
# appelle start.sh --check (qui ne relance que ce qui est mort) ou tunnel.sh ensure.
#
#   setsid nohup bash supervise.sh >> supervise.log 2>&1 < /dev/null &
#   (ou : bash bootstrap.sh)
#   SUPERVISE_INTERVALLE=10 par défaut
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INTERVALLE="${SUPERVISE_INTERVALLE:-10}"
journal() { echo "[$(date -u +%FT%TZ)] $*" >> "$DIR/supervise.log"; }
vivant() { curl -fsS -m "${2:-3}" "$1" >/dev/null 2>&1; }
gateway_http() { curl -s -o /dev/null -m 8 -w '%{http_code}' "https://4001-agq5mchkl7hdgega5ecvfe3dp4.instabox.tech/health/liveliness" 2>/dev/null || echo 000; }

journal "supervise démarré (pid $$, intervalle ${INTERVALLE}s)"
ko_proxy=0; ko_llm=0; ko_tunnel=0; i=0
while true; do
  i=$((i + 1))
  if vivant http://127.0.0.1:8791/health 3; then ko_proxy=0; else ko_proxy=$((ko_proxy + 1)); fi
  if vivant http://127.0.0.1:4000/health/liveliness 5; then ko_llm=0; else ko_llm=$((ko_llm + 1)); fi
  if pgrep -f 'wstunnel client' >/dev/null 2>&1; then ko_tunnel=0; else ko_tunnel=$((ko_tunnel + 1)); fi
  if [ "$ko_proxy" -ge 2 ] || [ "$ko_llm" -ge 2 ]; then
    journal "KO (proxy=$ko_proxy échecs, litellm=$ko_llm échecs) → start.sh --check"
    bash "$DIR/start.sh" --check >> "$DIR/supervise.log" 2>&1
    ko_proxy=0; ko_llm=0
  fi
  if [ "$ko_tunnel" -ge 2 ]; then
    journal "tunnel absent (2 échecs) → tunnel.sh ensure"
    bash "$DIR/tunnel.sh" ensure >> "$DIR/supervise.log" 2>&1
    ko_tunnel=0
  fi
  # toutes les ~60 s : le gateway répond-il ? (process wstunnel vivant mais tunnel zombie → 502)
  if [ $((i % 6)) -eq 0 ]; then
    code="$(gateway_http)"
    case "$code" in
      502|503|504|000|"")
        journal "gateway KO (HTTP $code) → tunnel.sh ensure"
        bash "$DIR/tunnel.sh" ensure >> "$DIR/supervise.log" 2>&1 ;;
    esac
  fi
  sleep "$INTERVALLE"
done
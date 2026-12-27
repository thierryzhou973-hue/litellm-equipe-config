#!/usr/bin/env bash
# supervise.sh — chien de garde de la pile LiteLLM « équipe » (proxy 8791 + LiteLLM 4000).
# Boucle infinie : toutes les N secondes vérifie la santé ; après 2 échecs consécutifs,
# appelle start.sh --check qui ne relance que ce qui est mort.
#
#   setsid nohup bash supervise.sh >> supervise.log 2>&1 < /dev/null &
#   (ou : bash start.sh --watch)
#   SUPERVISE_INTERVALLE=10 par défaut
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INTERVALLE="${SUPERVISE_INTERVALLE:-10}"
journal() { echo "[$(date -u +%FT%TZ)] $*" >> "$DIR/supervise.log"; }
vivant() { curl -fsS -m "${2:-3}" "$1" >/dev/null 2>&1; }

journal "supervise démarré (pid $$, intervalle ${INTERVALLE}s)"
ko_proxy=0; ko_llm=0
while true; do
  if vivant http://127.0.0.1:8791/health 3; then ko_proxy=0; else ko_proxy=$((ko_proxy + 1)); fi
  if vivant http://127.0.0.1:4000/health/liveliness 5; then ko_llm=0; else ko_llm=$((ko_llm + 1)); fi
  if [ "$ko_proxy" -ge 2 ] || [ "$ko_llm" -ge 2 ]; then
    journal "KO (proxy=$ko_proxy échecs, litellm=$ko_llm échecs) → start.sh --check"
    bash "$DIR/start.sh" --check >> "$DIR/supervise.log" 2>&1
    ko_proxy=0; ko_llm=0
  fi
  sleep "$INTERVALLE"
done
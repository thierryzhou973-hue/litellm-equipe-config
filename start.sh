#!/usr/bin/env bash
# start.sh — démarrage idempotent de la chaîne LiteLLM « équipe » :
#   proxy clés 8791 (litellm/proxy.py + coffre 0600)  →  LiteLLM 4000 (config.yaml : fort / code / volume / secours)
#
#   bash start.sh            démarre ce qui manque, attend que ce soit prêt, rend la main
#   bash start.sh --check    ne (re)démarre que ce qui est mort — utilisé par supervise.sh
#   bash start.sh --watch    démarre puis lance supervise.sh au premier plan (surveillance continue)
#   bash start.sh --status   affiche l'état des deux ports
#
# Variables : CODEX_GATEWAY (dossier du proxy), LITELLM_BIN, COFFRE (chemin coffre.py)
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ETAT="$DIR/.etat"; mkdir -p "$ETAT" "$DIR/logs"
export NO_PROXY=localhost,127.0.0.1 no_proxy=localhost,127.0.0.1

MODE="${1:-}"
_premier() {  # premier motif qui existe (globs autorisés)
  local m f
  for m in "$@"; do for f in $m; do [ -e "$f" ] && { echo "$f"; return 0; }; done; done
  return 1
}
vivant() { curl -fsS -m "${2:-2}" "$1" >/dev/null 2>&1; }
journal() { echo "[$(date -u +%FT%TZ)] $*"; }
attendre() {  # attendre <url> <secondes> <nom>
  local url="$1" max="$2" nom="$3" i
  for ((i = 0; i < max * 2; i++)); do vivant "$url" 2 && return 0; sleep 0.5; done
  journal "$nom : ÉCHEC (aucune réponse sur $url après ${max}s)"; return 1
}
tuer() {  # tuer <pidfile> <motif pgrep>
  local pidfile="$1" motif="$2" pid
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  if [ -n "${pid:-}" ] && kill -0 "$pid" 2>/dev/null; then kill -9 "$pid" 2>/dev/null || true; fi
  pkill -9 -f "$motif" 2>/dev/null || true
  rm -f "$pidfile"; sleep 0.3
}

PROXY_DIR="${CODEX_GATEWAY:-$(_premier "$DIR/../agno-equipe-complete/litellm" "/home/user/Doubao/chats/*/agno-equipe-complete/litellm" "$HOME/workspace/codex-gateway")}"
COFFRE="${COFFRE:-$(_premier "$DIR/../agno-equipe-complete/coffre.py" "/home/user/Doubao/chats/*/agno-equipe-complete/coffre.py" "$DIR/coffre.py")}"
LITELLM="${LITELLM_BIN:-$(_premier "$DIR/venv/bin/litellm" "/home/user/Doubao/chats/*/bench-frameworks/venv-llm/bin/litellm" "$(command -v litellm 2>/dev/null)")}"

if [ "$MODE" = "--status" ]; then
  vivant http://127.0.0.1:8791/health 2 && echo "proxy 8791 : OK" || echo "proxy 8791 : KO"
  vivant http://127.0.0.1:4000/health/liveliness 3 && echo "LiteLLM 4000 : OK" || echo "LiteLLM 4000 : KO"
  exit 0
fi

# ── 1) proxy clés 8791 (doit tourner AVANT LiteLLM : tous les api_base pointent sur /p/<fournisseur>/v1) ──
if ! vivant http://127.0.0.1:8791/health 2; then
  if [ -z "${PROXY_DIR:-}" ] || [ ! -f "$PROXY_DIR/proxy.py" ]; then
    journal "proxy 8791 : proxy.py introuvable (CODEX_GATEWAY vide)"; exit 1
  fi
  [ -z "$MODE" ] && journal "proxy 8791 : démarrage ($PROXY_DIR)"
  tuer "$ETAT/proxy8791.pid" "proxy.py 8791"
  if [ -n "${COFFRE:-}" ] && [ -f "$COFFRE" ]; then
    # le coffre 0600 charge les clés dans l'environnement (jamais affichées) puis exec le proxy
    setsid bash -c 'echo $$ > "$1"; cd "$2" || exit 1; shift 2; exec "$@"' _ \
      "$ETAT/proxy8791.pid" "$PROXY_DIR" python3 "$COFFRE" --exec -- python3 proxy.py 8791 \
      >> "$DIR/logs/proxy8791.log" 2>&1 < /dev/null &
  else
    setsid bash -c 'echo $$ > "$1"; cd "$2" || exit 1; shift 2; exec "$@"' _ \
      "$ETAT/proxy8791.pid" "$PROXY_DIR" python3 proxy.py 8791 \
      >> "$DIR/logs/proxy8791.log" 2>&1 < /dev/null &
  fi
  attendre http://127.0.0.1:8791/health 20 "proxy 8791" || exit 1
  [ -z "$MODE" ] && journal "proxy 8791 : prêt"
fi

# ── 2) LiteLLM 4000 (config.yaml du dépôt) ──
if ! vivant http://127.0.0.1:4000/health/liveliness 3; then
  if [ -z "${LITELLM:-}" ] || [ ! -x "$LITELLM" ]; then
    journal "LiteLLM : binaire introuvable (définir LITELLM_BIN)"; exit 1
  fi
  [ -z "$MODE" ] && journal "LiteLLM 4000 : démarrage"
  tuer "$ETAT/litellm.pid" "litellm --config"
  if [ -n "${COFFRE:-}" ] && [ -f "$COFFRE" ]; then
    # via le coffre : injecte LITELLM_MASTER_KEY dans l'environnement (master_key: os.environ/LITELLM_MASTER_KEY)
    setsid bash -c 'echo $$ > "$1"; cd "$2" || exit 1; shift 2; exec "$@"' _ \
      "$ETAT/litellm.pid" "$DIR" python3 "$COFFRE" --exec -- "$LITELLM" --config "$DIR/config.yaml" --host 127.0.0.1 --port 4000 \
      >> "$DIR/logs/litellm.log" 2>&1 < /dev/null &
  else
    setsid bash -c 'echo $$ > "$1"; cd "$2" || exit 1; shift 2; exec "$@"' _ \
      "$ETAT/litellm.pid" "$DIR" "$LITELLM" --config "$DIR/config.yaml" --host 127.0.0.1 --port 4000 \
      >> "$DIR/logs/litellm.log" 2>&1 < /dev/null &
  fi
  attendre http://127.0.0.1:4000/health/liveliness 90 "LiteLLM 4000" || exit 1
  [ -z "$MODE" ] && journal "LiteLLM 4000 : prêt"
fi

if [ "$MODE" = "--watch" ]; then exec bash "$DIR/supervise.sh"; fi
exit 0
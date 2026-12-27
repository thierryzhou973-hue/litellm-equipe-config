#!/usr/bin/env bash
# tunnel.sh — gère le tunnel wstunnel qui expose LiteLLM 4000 sur le gateway public 4001.
#   bash tunnel.sh ensure    (re)démarre le tunnel si absent ou zombie (gateway 502/000)
#   bash tunnel.sh status    état : processus, HTTP du gateway
#
# Le préfixe et l'URL du sandbox InstaBox vivent dans .etat/wstunnel_prefix (0600, ignoré par git).
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ETAT="$DIR/.etat"
LOGS="$DIR/logs"
BIN="$ETAT/wstunnel"
PREFIX_FILE="$ETAT/wstunnel_prefix"
URL="wss://8080-agq5mchkl7hdgega5ecvfe3dp4.instabox.tech"
GATEWAY="https://4001-agq5mchkl7hdgega5ecvfe3dp4.instabox.tech"
LOG="$LOGS/wstunnel.log"
VERSION="11.1.0"
TARBALL="https://github.com/erebe/wstunnel/releases/download/v${VERSION}/wstunnel_${VERSION}_linux_amd64.tar.gz"
mkdir -p "$ETAT" "$LOGS"

journal() { echo "[$(date -u +%FT%TZ)] $*"; }

assurer_binaire() {
  [ -x "$BIN" ] && return 0
  local tmp
  tmp="$(mktemp -d)"
  if curl -fsSL -m 120 -o "$tmp/w.tgz" "$TARBALL" && tar -xzf "$tmp/w.tgz" -C "$tmp" wstunnel; then
    cp "$tmp/wstunnel" "$BIN" && chmod +x "$BIN"
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  return 1
}

gateway_http() {  # code HTTP du gateway (sans auth) : 200/401 = joignable ; 502/503/504/000 = tunnel mort
  curl -s -o /dev/null -m 8 -w '%{http_code}' "$GATEWAY/health/liveliness" 2>/dev/null || echo 000
}

gateway_ok() { case "$1" in 502|503|504|000|"") return 1;; *) return 0;; esac; }

lancer() {
  local prefix
  prefix="$(cat "$PREFIX_FILE" 2>/dev/null || true)"
  if [ -z "$prefix" ]; then journal "tunnel : préfixe absent ($PREFIX_FILE)"; return 1; fi
  # lancement totalement détaché (start_new_session) : le script ne reste pas bloqué sur l'enfant
  PREFIX_TUNNEL="$prefix" python3 - "$BIN" "$URL" "$LOG" "$ETAT" <<'PY'
import os, subprocess, sys
bin_, url, log, etat = sys.argv[1:5]
env = {k: v for k, v in os.environ.items() if k.lower() not in ('https_proxy', 'http_proxy', 'all_proxy')}
with open(log, 'ab') as f:
    subprocess.Popen([bin_, 'client', '-P', os.environ['PREFIX_TUNNEL'],
                      '-R', 'tcp://127.0.0.1:4001:127.0.0.1:4000', url],
                     stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT,
                     start_new_session=True, cwd=etat, env=env)
PY
  journal "tunnel : wstunnel lancé"
  sleep 1
}

case "${1:-status}" in
  ensure)
    if pgrep -f 'wstunnel client' >/dev/null 2>&1; then
      code="$(gateway_http)"
      if ! gateway_ok "$code"; then
        journal "tunnel : gateway KO ($code) avec process vivant → kill + relance"
        for p in $(pgrep -f 'wstunnel client'); do kill -9 "$p" 2>/dev/null || true; done
        sleep 0.5
      fi
    fi
    if ! pgrep -f 'wstunnel client' >/dev/null 2>&1; then
      assurer_binaire || { journal "tunnel : échec téléchargement wstunnel"; exit 1; }
      lancer || exit 1
    fi
    code="$(gateway_http)"
    journal "tunnel : gateway HTTP $code"
    gateway_ok "$code"
    ;;
  status)
    if pgrep -f 'wstunnel client' >/dev/null 2>&1; then echo "wstunnel : OK ($(pgrep -f 'wstunnel client' | tr '\n' ' '))"; else echo "wstunnel : KO"; fi
    echo "gateway : HTTP $(gateway_http)"
    ;;
  *)
    echo "usage: bash tunnel.sh [ensure|status]"; exit 2;;
esac
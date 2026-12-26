#!/bin/bash
# LiteLLM (4000) -> proxy équipe 8791 (clés du coffre) -> 56 fournisseurs
# 3 groupes : fort · code · volume   (bascule rapide : voir router_settings dans config.yaml)
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export NO_PROXY=localhost,127.0.0.1 no_proxy=localhost,127.0.0.1

# 1) proxy des clés (8791) — indispensable : tous les api_base pointent sur /p/<fournisseur>/v1
if ! curl -s -m 2 http://127.0.0.1:8791/health >/dev/null 2>&1; then
  (cd "${CODEX_GATEWAY:-$HOME/workspace/codex-gateway}" && \
    nohup python3 proxy.py 8791 > "$DIR/proxy8791.log" 2>&1 &)
  for _ in $(seq 1 20); do
    curl -s -m 2 http://127.0.0.1:8791/health >/dev/null 2>&1 && break
    sleep 0.5
  done
fi

# 2) LiteLLM avec la config du dépôt
cd "$DIR"
exec "${LITELLM_BIN:-$DIR/venv/bin/litellm}" --config "$DIR/config.yaml" --host 127.0.0.1 --port 4000
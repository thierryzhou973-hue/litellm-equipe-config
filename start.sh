#!/bin/bash
# LiteLLM (4000) -> proxy equipe 8791 (cles coffre) -> 35 fournisseurs
export NO_PROXY=localhost,127.0.0.1 no_proxy=localhost,127.0.0.1
curl -s -m 2 http://127.0.0.1:8791/health >/dev/null || (cd ~/workspace/codex-gateway && nohup python3 proxy.py 8791 > ~/workspace/litellm-gateway/proxy8791.log 2>&1 &)
cd ~/workspace/litellm-gateway && exec ~/workspace/litellm-gateway/venv/bin/litellm --config ~/workspace/litellm-gateway/config.yaml --host 127.0.0.1 --port 4000

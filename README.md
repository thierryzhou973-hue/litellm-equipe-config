# litellm-equipe-config

Configuration **LiteLLM** de l'équipe : **56 fournisseurs, 56 déploiements, 3 groupes en paliers exclusifs** — `fort`, `code`, `volume`.
Chaque déploiement passe par le proxy local `http://127.0.0.1:8791/p/<fournisseur>/v1` (qui injecte la clé du coffre ;
ce dépôt ne contient aucun secret : `api_key: REDACTED`).

## Les 3 groupes (1 fournisseur = 1 seul groupe)

| Groupe   | Déploiements | Contenu |
|----------|--------------|---------|
| `fort`   | 10 | les modèles **top** : Claude Opus 5.6 (×2), Claude Fable 5.1-5.2, GPT-6.3-Astra (×4), GPT-6.1-Sol, Kimi Pro |
| `code`   | 27 | les modèles **moins top** : famille DeepSeek v4.1 flash (22 fournisseurs) + `coding-router-preview` (arena) + GPT-6, GPT-5.2, Qwen3.8-Max, DeepSeek v4-pro (rétrogradés de `fort`) |
| `volume` | 19 | les **pires** : flash / mini / petits modèles open / inconnus (Gemini Flash, GLM-5.3-Flash ×3, GPT-OSS-120B ×2, Qwen4-35B ×3, MiniMax-M4 ×2, Nemotron-3-Ultra, Intern-S2, Hy4.1-Flash ×2, Gemma-4-31B, Raon-1-mini, Kado, Flint…) |

L'ancien groupe `tout` (doublon) a été supprimé, et 14 entrées mal placées après `general_settings`
(qui rendaient le YAML invalide) ont été réintégrées.

## Bascule rapide et efficace (`router_settings`)

| Réglage | Valeur | Effet |
|---|---|---|
| `routing_strategy` | `simple-shuffle` | pas de Redis requis, répartition aléatoire → étale les pannes |
| `enable_weighted_failover` | `true` | échec retryable → re-pick immédiat dans le **même** groupe avant tout fallback |
| `num_retries` | 3 | tentatives intra-groupe, sur des déploiements différents à chaque essai |
| `max_fallbacks` | 5 | plafond de bascules (intra + inter-groupes) |
| `timeout` / `stream_timeout` | 60 s / 30 s | un fournisseur muet est coupé au bout de 60 s (30 s avant le 1er chunk en streaming) |
| `retry_after` | 0 | aucun délai d'attente avant de retenter |
| `allowed_fails` / `cooldown_time` | 1 / 30 s | 1 échec → fournisseur écarté 30 s, puis retour dans le pool |
| `allowed_fails_policy` | auth/400/policy = 0, reste = 1 | erreurs d'auth, 400, policy → cooldown immédiat |
| `retry_policy` | 1 (défaut, rate-limit, timeout, 5xx) ; 0 (auth, 400, policy, 404) | fini les `*Retries: 10` qui bloquaient une requête des minutes |
| `fallbacks` | fort → code → volume → fort | chaîne de secours croisée entre les 3 groupes |
| `context_window_fallbacks` | idem | même chaîne si la requête dépasse la fenêtre du modèle |
| `enable_pre_call_checks` | `true` | filtre les déploiements hors fenêtre de contexte / rpm |
| `max_retries: 0` (par déploiement) | — | coupe les retries cachés du SDK OpenAI (défaut 2) qui doublaient le délai avant bascule |

`litellm_settings`: `drop_params: true`, `request_timeout: 60`, cache local 3600 s.
Le callback `usage_logger.handler` (module absent du dépôt → risque d'erreur au démarrage) a été retiré.

## Lancer

```bash
bash start.sh          # démarre le proxy 8791 si besoin, puis LiteLLM sur 127.0.0.1:4000
```

Variables optionnelles : `CODEX_GATEWAY` (dossier du proxy 8791, défaut `~/workspace/codex-gateway`),
`LITELLM_BIN` (binaire litellm, défaut `./venv/bin/litellm`).

## Ajouter un fournisseur

Ajouter 1 bloc dans `model_list`, dans le groupe du palier choisi (`fort` / `code` / `volume` — 1 seul groupe par fournisseur) :

```yaml
  - model_name: volume
    litellm_params:
      model: openai/<modele>
      api_base: http://127.0.0.1:8791/p/<fournisseur>/v1
      api_key: REDACTED
      rpm: 60
      max_retries: 0
    model_info:
      id: volume-<fournisseur>
```

Rien d'autre à changer : les retries, cooldowns, fallbacks et le pré-filtrage s'appliquent automatiquement
au nouveau déploiement (le pool grandit, la bascule reste identique même avec des centaines de fournisseurs).
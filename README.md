# litellm-equipe-config

Configuration **LiteLLM** de l'équipe : **50 fournisseurs, 51 déploiements, 4 groupes** — `fort`, `code`, `volume` (paliers exclusifs) + `secours` (dernier recours local).
Chaque déploiement passe par le proxy local `http://127.0.0.1:8791/p/<fournisseur>/v1` (qui injecte la clé du coffre ;
ce dépôt ne contient aucun secret : `api_key: REDACTED`).

## Les groupes (1 fournisseur = 1 seul groupe)

| Groupe    | Déploiements | Contenu |
|-----------|--------------|---------|
| `fort`    | 8  | les modèles **top** : Claude Opus 5.6, Claude Fable 5.1-5.2, GPT-6.3-Astra (×4), GPT-6.1-Sol, Kimi Pro |
| `code`    | 24 | les modèles **moins top** : famille DeepSeek v4.1 flash (22 fournisseurs) + `coding-router-preview` (arena) + GPT-6, GPT-5.2, Qwen3.8-Max, DeepSeek v4-pro (rétrogradés de `fort`) |
| `volume`  | 18 | les **pires** : flash / mini / petits modèles open / inconnus (Gemini Flash, GLM-5.3-Flash ×3, GPT-OSS-120B ×2, Qwen4-35B ×3, MiniMax-M4 ×2, Nemotron-3-Ultra, Intern-S2, Hy4.1-Flash ×2, Gemma-4-31B, Raon-1-mini, Kado, Flint…) |
| `secours` | 1  | **toujours disponible** : réponse locale instantanée (`mock_response`, aucun réseau) si tout le reste échoue |

L'ancien groupe `tout` (doublon) a été supprimé, et 14 entrées mal placées après `general_settings`
(qui rendaient le YAML invalide) ont été réintégrées. 6 fournisseurs fantômes (absents de la liste `PROV`
du proxy 8791 : `abhibots-opus`, `aethercomputee`, `100milionseek2`, `ateve`, `farlook`, `kumorouter2`) ont été retirés :
ils ne pouvaient jamais répondre et déclenchaient 50 requêtes erronées par essai.

## Ultra stable : 4 étages de protection

1. **Santé en arrière-plan** (`general_settings`, toutes les 120 s, 12 sondes max en parallèle) :
   `background_health_checks: true` + `enable_health_check_routing: true` → les déploiements morts
   (sans clé, en panne) sont **écartés du tirage** (mesuré : requête `fort` 11–25 s → 4 s).
   `health_check_ignore_transient_errors: true` : un 429 ou un timeout ne fait pas passer un fournisseur pour mort.
2. **Bascule rapide** : retries intra-groupe → groupe suivant → `secours` (voir tableau ci-dessous).
3. **Supervision** (`supervise.sh`) : toutes les 10 s vérifie 8791 et 4000 ; après 2 échecs consécutifs,
   `start.sh --check` relance ce qui est mort (mesuré : LiteLLM tué → relancé en 38 s ; proxy tué → 18 s).
4. **`secours`** : groupe `mock_response` local, sans réseau → l'API répond toujours 200,
   même si les 50 fournisseurs sont en panne.

## Réglages du routeur (`router_settings`)

| Réglage | Valeur | Effet |
|---|---|---|
| `routing_strategy` | `simple-shuffle` | pas de Redis requis, répartition aléatoire → étale les pannes |
| `enable_weighted_failover` | `true` | échec retryable → re-pick immédiat dans le **même** groupe avant tout fallback |
| `num_retries` | 3 | tentatives intra-groupe, sur des déploiements différents à chaque essai |
| `max_fallbacks` | 9 | plafond de bascules (laisse jouer le cycle fort → code → volume → secours) |
| `timeout` / `stream_timeout` | 60 s / 30 s | un fournisseur muet est coupé au bout de 60 s (30 s avant le 1er chunk en streaming) |
| `retry_after` | 0 | aucun délai d'attente avant de retenter |
| `allowed_fails` / `cooldown_time` | 1 / 30 s | 1 échec → fournisseur écarté 30 s, puis retour dans le pool |
| `allowed_fails_policy` | auth/400/policy = 0, reste = 1 | erreurs d'auth, 400, policy → cooldown immédiat |
| `retry_policy` | Default 4, rate-limit 4, 5xx 3, timeout 2 ; 0 pour auth/400/policy/404 | 1 retry = un nouveau tirage dans le groupe (les 502 des fournisseurs sans clé sont couverts par `DefaultRetries`) |
| `fallbacks` | fort → code → volume → **secours** ; code → volume → fort → secours ; volume → code → fort → secours | chaîne de secours croisée entre les groupes |
| `context_window_fallbacks` | idem | même chaîne si la requête dépasse la fenêtre du modèle |
| `enable_pre_call_checks` | `true` | filtre les déploiements hors fenêtre de contexte / rpm |
| `max_retries: 0` (par déploiement) | — | coupe les retries cachés du SDK OpenAI (défaut 2) qui doublaient le délai avant bascule |

`litellm_settings`: `drop_params: true`, `request_timeout: 60`, cache local 3600 s.
Le callback `usage_logger.handler` (module absent du dépôt → risque d'erreur au démarrage) a été retiré.

## Lancer / surveiller

```bash
bash start.sh            # démarre (idempotent) proxy 8791 + LiteLLM 4000, attend que ce soit prêt
bash start.sh --status   # état des deux ports
bash start.sh --check    # ne relance que ce qui est mort (utilisé par supervise.sh)
bash start.sh --watch    # démarre puis lance supervise.sh au premier plan

# surveillance en arrière-plan (chien de garde) :
setsid nohup bash supervise.sh >> supervise.log 2>&1 < /dev/null &
```

# TOUT remettre en route d'un coup (après reboot/crash) : pile + tunnel wstunnel + chien de garde :
bash bootstrap.sh            # ~1 s si tout tourne ; sinon relance ce qui manque
bash bootstrap.sh --status   # état complet : 8791, 4000, wstunnel/gateway, supervise

# brique tunnel seule (préfixe + URL dans .etat/wstunnel_prefix, 0600, hors git) :
bash tunnel.sh ensure        # (re)lance wstunnel si absent ou zombie (gateway 502)
bash tunnel.sh status
```

`master_key` de LiteLLM lit `os.environ/LITELLM_MASTER_KEY` (aucune clé dans le dépôt) : `start.sh`
lance LiteLLM via `coffre.py --exec` (coffre 0600 `bench-frameworks/.env`). Cette clé est **le token
que Paperclip envoie** au gateway (capturé sur 4000) — si la connexion Paperclip change de clé,
recapturer et remettre `LITELLM_MASTER_KEY` à la nouvelle valeur (fichier 600, jamais commitée).

`start.sh` trouve tout seul le proxy (`CODEX_GATEWAY` sinon `../agno-equipe-complete/litellm` ou
`/home/user/Doubao/chats/*/agno-equipe-complete/litellm`, sinon `~/workspace/codex-gateway`),
le coffre (`coffre.py`, chargé via `--exec` pour injecter les clés sans les afficher) et le binaire
LiteLLM (`LITELLM_BIN`, sinon `./venv/bin/litellm`, sinon `/home/user/Doubao/chats/*/bench-frameworks/venv-llm/bin/litellm`).
Pidfiles et logs : `.etat/` et `logs/` (ignorés par git). `SUPERVISE_INTERVALLE` (défaut 10 s).

## Ajouter un fournisseur

1. Ajouter 1 bloc dans `model_list`, dans le groupe du palier choisi (`fort` / `code` / `volume` — 1 seul groupe par fournisseur) :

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

2. Le fournisseur doit exister dans la liste `PROV` du proxy 8791 (`litellm/proxy.py`) et sa clé dans le coffre,
   sinon ses requêtes échouent (elles seront juste écartées par le routage santé, sans casser le service).

Rien d'autre à changer : les retries, cooldowns, fallbacks, health checks et le pré-filtrage s'appliquent
automatiquement au nouveau déploiement.
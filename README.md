# Automated Agentic Job Scout

Self-hosted, GDPR-compliant job discovery and rubric-calibrated LLM scoring pipeline built on **PostgreSQL 16** and **n8n (`3.4.5`)**, with Telegram alerts. See [architecture.md](architecture.md) for full design details and [TODO.md](TODO.md) for implementation progress.

> **Status:** **Phase 1 (Milestones 1 & 2)** is live and published — covering PostgreSQL 16 + n8n `3.4.5`, all 4 ATS adapters (Bundesagentur für Arbeit, Greenhouse, Lever EU/Global, Personio XML), L1/L2 deduplication, `KI:connect` `qwen3.8-27b` rubric scoring, Telegram alerts, nightly GDPR 30-day TTL cleanup, and zero-yield/error-rate health alerts. **Phase 2** (first-class n8n Conversational Agent) is tracked in [TODO.md](TODO.md).

## Project Structure

```text
.
├── docker-compose.yml              # Localhost-bound Postgres 16 + n8n 3.4.5 stack
├── .env.example                    # Environment configuration template
├── config/
│   ├── candidate_profile.example.json
│   ├── sources.json                # BA search queries & ATS source slugs
│   └── scoring/
│       ├── prompt_v1.md            # Zero-tool rubric scoring prompt
│       └── schema_v1.json          # Strict JSON Schema for LLM output
├── db/init/
│   ├── 001_schema.sql              # jobs, job_evaluations, company_blocklist, ingestion_dlq, source_runs
│   ├── 002_functions.sql           # Normalization, L1/L2 dedup, upsert, TTL cleanup
│   └── 003_roles.sh                # Least-privilege jobscout_ingest & jobscout_hermes roles
├── n8n/workflows/                  # Exported n8n workflows (<slug>__<id>.json, pinData stripped)
│   ├── main-ingestion__C7KlkGM5tHa0EpX2.json
│   ├── sub-score-job__SOr0qEUUm7yWmSNm.json
│   ├── sub-ba-adapter__sEsWVdx369L8MzMn.json
│   ├── sub-greenhouse-adapter__YRUhQwcK7TG3fONa.json
│   ├── sub-lever-adapter__5RMlauBuQbwymmky.json
│   ├── sub-personio-adapter__gJOntywavwKM1PuN.json
│   ├── nightly-ttl-cleanup__Y4kEUIoFVDYyodJE.json
│   ├── error-handler__g6qa4e5XqLAKtO9R.json
│   ├── tool-get-job-and-evaluation__qNI6JwlCQQ5JknDA.json
│   ├── tool-blacklist-company__CGMoQjQAoBsYLzax.json
│   ├── tool-update-job-status__yH6G3sfEyI3JDcYj.json
│   └── tool-get-candidate-profile__mzMUzMlKN8STJKRO.json
└── scripts/
    ├── db-smoke-test.sh            # Schema, dedup & least-privilege role verification
    └── export-workflows.sh         # Export all n8n workflows without pinData
```

## Published n8n Workflows

| Workflow | ID | Role |
|---|---|---|
| **Job Scout · Main Ingestion** | `C7KlkGM5tHa0EpX2` | Twice-daily schedule (`07:10` / `18:40` `Europe/Berlin`, 0–20 min production jitter), loads config, runs all 4 ATS adapters via `Merge(4)`, pre-filters & L2-dedups in Postgres, enforces `SEED_MODE` and `MAX_LLM_EVALS_PER_RUN`, sends Telegram alerts/digests (`[#id]` + `/analyze <id>`), records per-source `source_runs`, and triggers `[WARN] Source Adapter Degraded` health alerts (3 consecutive 0-yield runs or `>20%` error rate). |
| **Job Scout · Sub · BA Adapter** | `sEsWVdx369L8MzMn` | Polls Bundesagentur `/pc/v6/jobs`, runs L1 + `company_blocklist` filtering before `/pc/v4/jobdetails/{b64}` fetches (2–5s jitter, 3-error circuit breaker, safe 0-new-IDs branch). |
| **Job Scout · Sub · Greenhouse Adapter** | `YRUhQwcK7TG3fONa` | Polls configured Greenhouse Boards API endpoints (`?content=true`), unescapes HTML entities, strips tracking params, enforces 2–5s jitter + 3-error circuit breaker, and runs L1 + blocklist dedup. |
| **Job Scout · Sub · Lever Adapter** | `5RMlauBuQbwymmky` | Polls configured Lever EU (`api.eu.lever.co`) and global (`api.lever.co`) postings APIs (`?mode=json`), maps `lists` + `descriptionPlain`, enforces 2–5s jitter + 3-error circuit breaker, and runs L1 + blocklist dedup. |
| **Job Scout · Sub · Personio Adapter** | `gJOntywavwKM1PuN` | Checks cached `robots.txt` (24h TTL) and `TDM-Reservation` headers before polling `{slug}.jobs.personio.de/xml?language=de`, parses feeds with native n8n `XML` node, enforces 2–5s jitter + 3-error circuit breaker, and runs L1 + blocklist dedup. |
| **Job Scout · Sub · Score Job** | `SOr0qEUUm7yWmSNm` | Converts HTML to Markdown, strips PII & recruiter contact blocks, trims by section priority (~3,000 tokens), wraps postings in `<untrusted_job_posting>`, calls `KI:connect` (`qwen3.8-27b`, 120s timeout), strips `<think>` blocks, validates `schema_v1`, computes `fit_score` & `eligible` deterministically, and persists to Postgres or `ingestion_dlq`. |
| **Job Scout · Nightly TTL Cleanup** | `Y4kEUIoFVDYyodJE` | Runs daily at `03:15` `Europe/Berlin` calling `SELECT jobscout_ttl_cleanup();` to null `sanitized_markdown` on non-matching jobs older than 30 days while preserving dedup hashes and `saved`/`applied`/`blacklisted` archives. |
| **Job Scout · Error Handler** | `g6qa4e5XqLAKtO9R` | Global `errorWorkflow` attached to all pipeline workflows; logs unhandled errors to `ingestion_dlq` and sends a Telegram warning. |

## Prerequisites

- Docker & Docker Compose (`v2+` / `v5+`)
- `openssl`, `curl`, and `python3`

## Setup

1. **Create `.env` from the template:**
   ```bash
   cp .env.example .env
   ```
   Generate unique secrets with `openssl rand -hex 32` for:
   - `POSTGRES_PASSWORD`
   - `JOBSCOUT_INGEST_PASSWORD`
   - `JOBSCOUT_HERMES_PASSWORD`
   - `N8N_ENCRYPTION_KEY`
   - `HERMES_WEBHOOK_SECRET`

   Fill in your external credentials:
   - `LLM_BASE_URL` / `LLM_MODEL_BATCH` / `LLM_API_KEY` (for `KI:connect` NRW, use lowercase `qwen3.8-27b` — matching `/api/v1/models`)
   - `TELEGRAM_BOT_TOKEN` & `TELEGRAM_ALLOWED_USER_ID` (numeric Telegram user ID)

2. **Customize your candidate profile (gitignored):**
   ```bash
   cp config/candidate_profile.example.json config/candidate_profile.json
   ```
   Edit `config/candidate_profile.json` with your skills, projects, degree progress, CEFR language levels, and commute preferences (never include PII such as name, address, phone, or birth date).

3. **Start the stack:**
   ```bash
   docker compose up -d
   ```

4. **Verify database schema & least-privilege roles:**
   ```bash
   bash scripts/db-smoke-test.sh
   ```

## First-Run n8n Setup & Credentials

1. Open `http://127.0.0.1:5678` (via SSH port forwarding if accessing remotely) and create the owner account.
2. Complete the free **Community Edition** registration in **Settings** (enables workflow folders).
3. In **Settings → Instance-level MCP**, enable MCP and connect your client if using MCP tooling.
4. Create three credentials in n8n:
   - **`Postgres account`** (`postgres`): host `postgres`, port `5432`, database `jobscout`, user `jobscout_ingest`, password `JOBSCOUT_INGEST_PASSWORD`.
   - **`KI:connect`** (`httpHeaderAuth`): header name `Authorization`, value `Bearer <LLM_API_KEY>`.
   - **`Telegram account`** (`telegramApi`): access token from `@BotFather`.
5. Version-controlled workflow definitions live in `n8n/workflows/*.json`. After any workflow edit in n8n, export them (with `pinData` stripped) via:
   ```bash
   bash scripts/export-workflows.sh
   ```

## Seeding vs. Production Mode

1. **Initial Seed Run (`SEED_MODE=true`):** Run `Job Scout · Main Ingestion` once with `SEED_MODE=true` to index existing postings as `baseline_indexed` with `0` LLM calls and `0` Telegram alerts.
2. **Production Mode (`SEED_MODE=false`):** Set `SEED_MODE=false`, `MAX_LLM_EVALS_PER_RUN=40`, and `ALERT_MIN_SCORE=75` in `.env`, then recreate `n8n` so it picks up the updated environment:
   ```bash
   docker compose up -d n8n
   ```

## Operations & Monitoring

Inspect recent runs, evaluations, and DLQ errors in PostgreSQL:

```bash
docker compose exec -T postgres psql -U jobscout_admin -d jobscout -c "
SELECT id, source, status, fetched_count, new_count, scored_count, notified_count, http_error_count, finished_at
FROM source_runs ORDER BY id DESC LIMIT 10;

SELECT j.id, j.company_name, j.title, j.status, e.eligible, e.fit_score, e.recommendation
FROM job_evaluations e JOIN jobs j ON j.id = e.job_id
ORDER BY e.evaluated_at DESC LIMIT 10;

SELECT id, source, external_id, stage, error_message, created_at
FROM ingestion_dlq ORDER BY created_at DESC LIMIT 10;
"
```

## Security & Privacy

- **Localhost-only bindings:** PostgreSQL (`127.0.0.1:5432`) and n8n (`127.0.0.1:5678`) are never exposed on public interfaces.
- **Least-privilege DB roles:** Ingestion uses `jobscout_ingest`; Phase 2 conversational tools use `jobscout_hermes`.
- **PII & secret isolation:** `.env` and `config/candidate_profile.json` are gitignored, candidate PII is excluded from LLM prompts, recruiter contact details are deterministically redacted before scoring, and `scripts/export-workflows.sh` strips `pinData` before committing.

---
name: postgres-schema-and-security
description: >-
  Use this skill when writing PostgreSQL 16 migrations in db/init/, implementing
  L2 cross-source deduplication, configuring least-privilege DB roles, writing
  GDPR 30-day TTL cleanup jobs, or hardening Docker/Hermes/Telegram integration.
---

# PostgreSQL Schema, Deduplication & Security Hardening

Follow these invariants when modifying `db/init/` SQL migrations, `docker-compose.yml`, or Phase 2 Hermes Agent / Postgres MCP configurations.

## 1. Core Schema & Lifecycle

Maintain the five core tables in PostgreSQL 16 (never introduce SQLite):
- `jobs`: `id (BIGSERIAL PK)`, `source`, `external_id`, `canonical_url`, `alternate_urls (TEXT[])`, `content_fingerprint` (indexed), `company_name`, `company_norm`, `title`, `city`, `work_mode`, `sanitized_markdown`, `status`, `first_seen_at`, `expires_at`.
- `job_evaluations`: `id`, `job_id (FK)`, `model_id`, `prompt_version`, `eligible (BOOLEAN)`, `hard_gates (JSONB)`, `subscores (JSONB)`, `fit_score (SMALLINT)`, `recommendation`, `matched_skills (TEXT[])`, `missing_skills (TEXT[])`, `evidence_quotes (JSONB)`, `evaluated_at`.
- `company_blocklist`: `company_norm (PK)`, `raw_name`, `reason`, `created_via` (`manual` | `telegram_hermes` | `agency_rule`), `created_at`.
- `ingestion_dlq`: `id`, `source`, `external_id`, `stage` (`fetch` | `parse` | `schema_validation`), `error_message`, `raw_excerpt`, `created_at`.
- `source_runs`: `id`, `source`, `started_at`, `fetched_count`, `new_count`, `scored_count`, `http_error_count`.

Lifecycle transitions:
`discovered -> filtered_out | scored -> dismissed_low_score | notified -> saved | applied | blacklisted`

## 2. L2 Cross-Source Fingerprinting

Compute before LLM scoring over active jobs seen in the last 30 days:
`content_fingerprint = SHA-256(normalize(company) || "|" || normalize(title) || "|" || normalize(primary_city))`
- `normalize()` must lowercase text, trim/collapse whitespace, strip German legal suffixes (`GmbH`, `SE`, `AG`, `Co. KG`, `UG`), and remove gender markers (`(m/w/d)`, `(all genders)`, `(w/m/d)`).
- On match, append the new URL to `jobs.alternate_urls` without re-scoring.

## 3. GDPR 30-Day TTL Cleanup

- Nightly cleanup job must `SET sanitized_markdown = NULL` on rows where `status IN ('filtered_out', 'dismissed_low_score')` and older than 30 days.
- Retain `external_id`, `canonical_url_hash`, and `content_fingerprint` as non-personal deduplication tombstones.
- Never auto-purge rows in `saved`, `applied`, or `blacklisted`.

## 4. Least-Privilege Roles & Network Hardening

- **`jobscout_ingest` (`n8n`):** Read/write on `jobs`, `job_evaluations`, `ingestion_dlq`, `source_runs`; read on `company_blocklist`. No superuser or DDL privileges.
- **`jobscout_hermes` (Phase 2 Postgres MCP):** `SELECT` on `jobs` and `job_evaluations`; `INSERT`/`UPDATE` restricted strictly to `company_blocklist` and user application notes/status. No `DROP`/`DELETE`/`TRUNCATE`.
- **Network & Telegram Split-Brain:**
  - Bind PostgreSQL (`127.0.0.1:5432`), `n8n` (`127.0.0.1:5678`), and Hermes (`127.0.0.1:8644`) to localhost / internal Docker bridge only.
  - `n8n` uses stateless `POST /sendMessage` only; `Hermes Agent` is the sole `getUpdates` / webhook consumer locked to `TELEGRAM_ALLOWED_USER_ID`.
  - Any `n8n -> Hermes` internal webhook must validate `HMAC-SHA256` (`X-Signature`) + `X-Timestamp` (`<= 300s` replay window).

## 5. Verification

Validate migrations and role permissions against the local container:
```bash
docker compose up -d postgres
docker compose exec postgres psql -U "${POSTGRES_USER:-jobscout_admin}" -d "${POSTGRES_DB:-jobscout}" -c "\dt" -c "\du"
```
Confirm `jobscout_hermes` fails with `permission denied` if attempting `DELETE FROM jobs;` or `DROP TABLE jobs;`.

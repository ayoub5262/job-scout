# Automated Agentic Job Scout

Self-hosted, GDPR-compliant job discovery and rubric-calibrated LLM scoring pipeline built on **PostgreSQL 16** and **n8n**, with Telegram alerts. See [architecture.md](architecture.md) for full design details.

## Prerequisites

- Docker & Docker Compose (`v2+` / `v5+`)
- `openssl` and `curl`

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
   - `LLM_API_KEY` (e.g. KI:connect NRW)
   - `TELEGRAM_ALLOWED_USER_ID` (numeric Telegram user ID)

2. **Customize your candidate profile (gitignored):**
   ```bash
   cp config/candidate_profile.example.json config/candidate_profile.json
   ```
   Edit `config/candidate_profile.json` with your real skills, projects, degree progress, CEFR language levels, and commute preferences (no PII such as name, address, phone, or birth date).

3. **Start the stack:**
   ```bash
   docker compose up -d
   ```

4. **Verify database schema & least-privilege roles:**
   ```bash
   bash scripts/db-smoke-test.sh
   ```

## First-Run n8n Setup (Stage B)

1. Open `http://127.0.0.1:5678` (via SSH port forwarding if accessing remotely) and create the owner account.
2. Complete the free **Community Edition** registration in **Settings** (enables workflow folders).
3. In **Settings → Instance-level MCP**, enable MCP and paste the MCP URL into your Antigravity n8n plugin (`N8N_MCP_URL`).
4. Create three credentials in n8n:
   - **Postgres**: host `postgres`, port `5432`, database `jobscout`, user `jobscout_ingest`, password `JOBSCOUT_INGEST_PASSWORD`.
   - **Header Auth** named `KI:connect`: header name `Authorization`, value `Bearer <LLM_API_KEY>`.
   - **Telegram API** named `Telegram Bot`: access token from `@BotFather`.

## Exporting Workflows for Git

After workflows are built or updated in n8n, export them (with `pinData` stripped) into `n8n/workflows/`:

```bash
bash scripts/export-workflows.sh
```

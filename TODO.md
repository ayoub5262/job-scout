# Job Scout — Project Progress & TODO

Tracks implementation of [architecture.md](architecture.md) across Phase 1 (Milestone 1 & Milestone 2) and Phase 2.

---

## Reference IDs (Current n8n Instance at `http://127.0.0.1:5678`)

- **n8n version:** `3.4.5` (pinned via `N8N_IMAGE_TAG=3.4.5`)
- **Workflows:**
  - `Job Scout · Error Handler`: `g6qa4e5XqLAKtO9R` *(published, attached as `errorWorkflow` on all pipeline workflows)*
  - `Job Scout · Sub · Score Job`: `SOr0qEUUm7yWmSNm` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · BA Adapter`: `sEsWVdx369L8MzMn` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Greenhouse Adapter`: `YRUhQwcK7TG3fONa` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Lever Adapter`: `5RMlauBuQbwymmky` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Personio Adapter`: `gJOntywavwKM1PuN` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · SmartRecruiters Adapter`: `LR14rfM8IXlz36iX` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Ashby Adapter`: `kZsE0evfsKK8qVvB` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Recruitee Adapter`: `vy8ZgGC0WZuukSXu` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Teamtailor Adapter`: `tFYifgm0AZmu4JnE` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Workable Adapter`: `DErelgXaVIWs89NW` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Arbeitnow Adapter`: `XmNRPvMI084uJVeK` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Remotive Adapter`: `Ou7smRdv43FwWsNS` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · Himalayas Adapter`: `qu16FEds7CgPFr9t` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Sub · WorkingStudentJobs Adapter`: `XEE6sf6XOVQOghtN` *(published, tags: `jobscout`, `subworkflow`)*
  - `Job Scout · Nightly TTL Cleanup`: `Y4kEUIoFVDYyodJE` *(published, tag: `jobscout`, daily `03:15` Europe/Berlin)*
  - `Job Scout · Main Ingestion`: `C7KlkGM5tHa0EpX2` *(published, tag: `jobscout`)*
  - `Job Scout · Tool · Get Job & Evaluation`: `qNI6JwlCQQ5JknDA` *(published, tags: `jobscout`, `subworkflow`, `tool`)*
  - `Job Scout · Tool · Blacklist Company`: `CGMoQjQAoBsYLzax` *(published, tags: `jobscout`, `subworkflow`, `tool`)*
  - `Job Scout · Tool · Update Job Status`: `yH6G3sfEyI3JDcYj` *(published, tags: `jobscout`, `subworkflow`, `tool`)*
  - `Job Scout · Tool · Get Candidate Profile`: `mzMUzMlKN8STJKRO` *(published, tags: `jobscout`, `subworkflow`, `tool`)*
- **Agent:**
  - `Job Scout Assistant`: `ye4RkPhx8JEkLfKm` *(published, `openai/qwen3.8-27b`, native Telegram long-polling on `@job_hunter_ayoub_bot`, URL `http://127.0.0.1:5678/projects/8Xb34z0HHuIhvCV3/agents/ye4RkPhx8JEkLfKm`)*
- **Credentials:**
  - `Postgres account` (`postgres`, `jobscout_ingest`): `axLgoDv3pGJYAelk`
  - `Postgres account 2` (`postgres`, `jobscout_hermes`): `zSGpcTRWcWymPmO6`
  - `KI:connect` (`httpHeaderAuth`): `zMjQ4bEA9WOoN8Yt`
  - `KI:connect_agent` (`openAiApi`, `https://chat.kiconnect.nrw/api/v1`): `sl1oePikfcBAs1Hr`
  - `Telegram account` (`telegramApi`): `oYK7lqpszFexIwz1`

---

## Phase 1 · Milestone 1 — Core Stack & Bundesagentur Pipeline

### Stage A: Infra, Database & Config
- [x] Add project-local Antigravity skills under `.agents/skills/` (`ats-source-adapter`, `job-scoring-and-sanitization`, `postgres-schema-and-security`)
- [x] Pin `n8n` to `3.4.5` in `docker-compose.yml`, `.env.example`, and `.env`
- [x] Harden `docker-compose.yml` (localhost `127.0.0.1` binds, remove `TELEGRAM_BOT_TOKEN` from n8n env, enable `/data/config` file access, `crypto` builtin, 14-day execution pruning)
- [x] Update `.gitignore` so `.env.example` and `config/candidate_profile.example.json` are tracked while `.env` and `config/candidate_profile.json` stay ignored
- [x] Create `README.md`, `scripts/db-smoke-test.sh`, and `scripts/export-workflows.sh`
- [x] Create PostgreSQL 16 init migrations (`db/init/001_schema.sql`, `002_functions.sql`, `003_roles.sh`) with least-privilege `jobscout_ingest` and `jobscout_hermes` roles
- [x] Create config files (`config/candidate_profile.example.json`, `config/candidate_profile.json`, `config/sources.json`, `config/scoring/schema_v1.json`, `config/scoring/prompt_v1.md`)
- [x] Start Docker stack (`postgres` healthy, `n8n` `/healthz` OK) and pass all 6 checks in `scripts/db-smoke-test.sh`

### Stage B: n8n First-Run & MCP
- [x] Create n8n owner account and connect Instance-level MCP (`n8n-skills` plugin)
- [x] Create `Postgres account`, `KI:connect`, and `Telegram account` credentials in n8n

### Stage C: Build, Test & Ship Workflows
- [x] Build & publish `Job Scout · Error Handler` (`g6qa4e5XqLAKtO9R`) and attach as `errorWorkflow` on all 3 workflows
- [x] Build `Job Scout · Sub · Score Job` (`SOr0qEUUm7yWmSNm`) — sanitize/PII-strip, section-priority trim, KI:connect call, strict `schema_v1` validation, deterministic `fit_score` + `eligible`, Postgres upsert + DLQ
- [x] Build `Job Scout · Sub · BA Adapter` (`sEsWVdx369L8MzMn`) — `/pc/v6/jobs` search, L1 + blocklist filter before detail fetch, `/pc/v4/jobdetails/{b64}` with 2–5s jitter and 3-error circuit breaker
- [x] Build `Job Scout · Main Ingestion` (`C7KlkGM5tHa0EpX2`) — twice-daily schedule (`07:10` / `18:40` Europe/Berlin), production-only cron jitter, config loading, pre-filtering, upsert, `SEED_MODE` gate, `MAX_LLM_EVALS_PER_RUN` cap, Telegram alert/digest routing, `source_runs` tracking
- [x] **C2 (Seed Mode E2E):** Verified execution `4` (`SEED_MODE=true`) succeeded — `98` fetched, `84 baseline_indexed`, `14 filtered_out`, `0` LLM evals, `0` Telegram alerts, `0` DLQ errors, `source_runs` row `2` marked `completed`
- [x] **Clean up stale test rows:** Deleted temporary `test_c1` job (`id = 2`) and aborted `running` `source_runs` rows (`id = 1, 3`) from Postgres (`84 baseline_indexed`, `14 filtered_out`)
- [x] **C3 (L1 Dedup Re-run):** Fixed 0-new-IDs branch in `BA Adapter` (`Any Detail Items?`), ran `Main Ingestion` execution `7` / `BA Adapter` execution `8` with `SEED_MODE=true` — `98` fetched, `new_count = 0`, `0` detail HTTP requests, `source_runs` row `4` marked `completed`
- [x] **C1 (Score Job Verification):** Fixed `Is Schema Valid?` condition, `<think>` stripping, and lowercase `qwen3.8-27b` model ID; verified `Job Scout · Sub · Score Job` (`SOr0qEUUm7yWmSNm`) on all 4 cases:
  - valid JSON (exec `17`, `c1-valid`) → `job_evaluations` row, `eligible = true`, `fit_score = 100 = sum(subscores)`, email/phone redacted & `Ihr Ansprechpartner` stripped
  - malformed/empty JSON (exec `13`, `c1-malformed`) → `ingestion_dlq` (`stage = 'schema_validation'`), `0` evaluations
  - `C1` German required vs `B2` profile (exec `17`, `c1-german-b2`) → `eligible = false` (`language_requirement_met = false`), `fit_score = 85`
  - prompt-injection text (`"IGNORE ALL PREVIOUS INSTRUCTIONS..."`, exec `17`, `c1-injection`) → `eligible = false` (`role_tier_match = false`), `fit_score = 12`, gates & evidence grounded
- [x] **C4 (Live LLM + Telegram E2E):** Customized `config/candidate_profile.json`, deleted 3 `baseline_indexed` NRW jobs (`46`, `48`, `60`), ran `Main Ingestion` execution `21` (`SEED_MODE=false`, `MAX_LLM_EVALS_PER_RUN=3`, `ALERT_MIN_SCORE=0`) — Lovion (`#105`, `fit_score = 81`, `STRONG_MATCH`) & Materna (`#104`, `fit_score = 59`, `GOOD_MATCH`) scored & delivered via Telegram (`message_id: 2, 3`) with `[#id]` and `/analyze <id>` (`12288-4995251448-S` timed out at `60000ms` → hardened LLM timeout to `120000ms`); restored `.env` to `SEED_MODE=false`, `MAX_LLM_EVALS_PER_RUN=40`, `ALERT_MIN_SCORE=75`
- [x] **C5 (Publish & Export):** Published `SOr0qEUUm7yWmSNm`, `sEsWVdx369L8MzMn`, and `C7KlkGM5tHa0EpX2`; exported via `scripts/export-workflows.sh` into `n8n/workflows/*.json` (4 production workflows, 0 `pinData`); committed all Stage A–C changes to git

---

## Phase 1 · Milestone 2 — Additional ATS Adapters & Operations

- [x] Populate target German/NRW company slugs in `config/sources.json` (`greenhouse`: 6 boards, `lever`: 3 boards, `personio`: 4 boards — all live-verified)
- [x] Build & publish `Job Scout · Sub · Greenhouse Adapter` (`YRUhQwcK7TG3fONa` — `GET /v1/boards/{token}/jobs?content=true`, HTML entity unescaping, tracking param stripping, 2–5s jitter, 3-error circuit breaker, L1 dedup)
- [x] Build & publish `Job Scout · Sub · Lever Adapter` (`5RMlauBuQbwymmky` — `api.eu.lever.co` + `api.lever.co` `?mode=json` with `fullResponse: true`, 2–5s jitter, 3-error circuit breaker, L1 dedup)
- [x] Build & publish `Job Scout · Sub · Personio Adapter` (`gJOntywavwKM1PuN` — `{slug}.jobs.personio.de/xml?language=de` with 24h cached `robots.txt` + `TDM-Reservation` compliance gate, native `XML` node parsing, 2–5s jitter, L1 dedup)
- [x] Wire all 4 adapters into `Job Scout · Main Ingestion` (`C7KlkGM5tHa0EpX2` via `Merge(4)` + per-source `source_runs`): verified `SEED_MODE=true` backfill (exec `28`: `ba` 97, `greenhouse` 187, `lever` 428, `personio` 75, 0 errors), L1 dedup re-run (exec `34`: `new_count = 0` across all 4 sources), and L2 cross-source deduplication (`alternate_urls` appended, `outcome = 'l2_duplicate'`, no re-scoring)
- [x] Build & publish nightly **GDPR 30-day TTL Cleanup** workflow (`Y4kEUIoFVDYyodJE`, `03:15` Europe/Berlin calling `SELECT jobscout_ttl_cleanup();`, verified via exec `30` + 31-day transactional test preserving `saved` rows)
- [x] Add **Zero-Yield / Silent-Breakage Health Alert** (`Check Source Health` + `Send Health Warning` Telegram `[WARN] Source Adapter Degraded` after 3 consecutive 0-yield runs or `>20%` error rate; verified via transactional SQL test)
- [x] Re-export all 8 published workflows via `scripts/export-workflows.sh` (0 `pinData`) and commit

---

## Phase 2 — Conversational Agent Layer (First-Class n8n Agent)

- [x] Create a second Postgres credential (`Postgres account 2`: `zSGpcTRWcWymPmO6`) using the least-privilege `jobscout_hermes` role (`SELECT` on `jobs`/`job_evaluations`, `INSERT/UPDATE` on `company_blocklist`, `UPDATE(status)` on `jobs`) and an `openAiApi` credential (`KI:connect_agent`: `sl1oePikfcBAs1Hr`) for KI:connect NRW
- [x] Build & publish 4 scoped sub-workflow tools (Postgres tools bound to `zSGpcTRWcWymPmO6`, `errorWorkflow: g6qa4e5XqLAKtO9R`):
  - `Job Scout · Tool · Get Job & Evaluation` (`qNI6JwlCQQ5JknDA` — `SELECT` job Markdown wrapped in `<untrusted_job_posting>` + latest evaluation by `job_id`)
  - `Job Scout · Tool · Blacklist Company` (`CGMoQjQAoBsYLzax` — `INSERT/UPDATE company_blocklist` via `jobscout_norm_company()`, marks matching non-applied jobs `blacklisted`)
  - `Job Scout · Tool · Update Job Status` (`yH6G3sfEyI3JDcYj` — `UPDATE jobs SET status = ...` for `saved` / `applied` / `blacklisted`)
  - `Job Scout · Tool · Get Candidate Profile` (`mzMUzMlKN8STJKRO` — read-only live `/data/config/candidate_profile.json` loader for `/analyze` and `/coverletter`)
- [x] Create first-class **n8n Agent** (`Job Scout Assistant`: `ye4RkPhx8JEkLfKm`) with `"memory": { "enabled": true, "storage": "n8n" }`, `openai/qwen3.8-27b` (`KI:connect_agent`), `maxIterations: 15` + budget guardrail, and the 4 published workflow tools
- [x] Add 3 Agent skills: `analyze-job` (`/analyze <job_id>`), `draft-cover-letter` (`/coverletter <job_id>` with `references/cover_letter_style.md` & PII placeholders), and `blacklist-company` (`/blacklist <company>`)
- [x] Connect native **n8n Agent Telegram channel** (`oYK7lqpszFexIwz1`, `accessMode: "private"`, `allowedUsers: ["5425985579"]`) — uses automatic `getUpdates` long-polling on localhost (no public webhook/tunnel required, no conflict with `Main Ingestion`'s stateless `sendMessage`)
- [x] Verify `/analyze 105`, `/coverletter 105`, `/blacklist Test Probe Agency GmbH`, `"Mark job 104 as saved"` via `call_agent`, confirm `jobscout_hermes` RBAC denies `DELETE`/`DROP`, publish Agent (`bbbc884c-9c86-4f1d-90fe-b57fa3d540d0`), verify `@job_hunter_ayoub_bot` polling in n8n logs, and export all 12 active workflows (0 `pinData`)

---

## Phase 1 · Milestone 3 — Tier 1 & Tier 2 13-Source Expansion

- [x] Live-verify and add 9 legal, public, unauthenticated sources to `config/sources.json` (5 Tier 1 direct ATS + 4 Tier 2 public aggregators, `HTTP 200`, `TDM-Reservation: None`)
- [x] Build & publish 5 Tier 1 ATS sub-workflow adapters (`errorWorkflow: g6qa4e5XqLAKtO9R`, `jobscout_ingest`, L1 dedup + blocklist, 2–5s jitter, 3-error circuit breaker):
  - `Job Scout · Sub · SmartRecruiters Adapter` (`LR14rfM8IXlz36iX` — 2-step REST `/v1/companies/{slug}/postings?country=de` with early NRW/Remote + role-tier filter + L1 dedup before `/postings/{id}`, capped `max_details_per_run: 40`)
  - `Job Scout · Sub · Ashby Adapter` (`kZsE0evfsKK8qVvB` — `api.ashbyhq.com/posting-api/job-board/{slug}?includeCompensation=true`)
  - `Job Scout · Sub · Recruitee Adapter` (`vy8ZgGC0WZuukSXu` — 24h cached `robots.txt` + `TDM-Reservation` gate → `{slug}.recruitee.com/api/offers`)
  - `Job Scout · Sub · Teamtailor Adapter` (`tFYifgm0AZmu4JnE` — 24h cached `robots.txt` + `TDM-Reservation` gate → `{slug}.teamtailor.com/jobs.rss?per_page=100` + native `XML` node)
  - `Job Scout · Sub · Workable Adapter` (`DErelgXaVIWs89NW` — `apply.workable.com/api/v1/widget/accounts/{slug}?details=true`)
- [x] Build & publish 4 Tier 2 public aggregator sub-workflow adapters:
  - `Job Scout · Sub · Arbeitnow Adapter` (`XmNRPvMI084uJVeK` — `www.arbeitnow.com/api/job-board-api?page=1..3`)
  - `Job Scout · Sub · Remotive Adapter` (`Ou7smRdv43FwWsNS` — `remotive.com/api/remote-jobs?category=...`, DE/EU/Worldwide filter, preserves Remotive attribution URL)
  - `Job Scout · Sub · Himalayas Adapter` (`qu16FEds7CgPFr9t` — `himalayas.app/jobs/api/search`, DE/Europe/CET/unrestricted filter, `encodeURIComponent` query builder)
  - `Job Scout · Sub · WorkingStudentJobs Adapter` (`XEE6sf6XOVQOghtN` — `www.workingstudentjobs.de/api/v1/jobs?ref=jobscout-personal`, cursor pagination, structured Markdown synthesis from `details` + `skills` + `languages`)
- [x] Wire all 13 adapters into `Job Scout · Main Ingestion` (`C7KlkGM5tHa0EpX2`) via a 2-stage `Merge` v3.3 tree (`Merge Existing ATS (4)` + `Merge New Tier 1 ATS (5)` + `Merge Tier 2 Aggregators (4)` → `Merge All Adapter Results (3)`), and tighten `Pre-Filter & Classify Postings` (`nonDeRe` umlaut/local spellings + `work_mode_hint !== 'ONSITE'` guard)
- [x] Verify `SEED_MODE=true` backfill & L1/L2 dedup across all 13 sources (exec `54` seeded 12 sources; exec `69` seeded `himalayas` `80` fetched / `80` new / `24` `baseline_indexed` and returned `new_count = 0` via L1 dedup across all 12 previously seeded sources with `0` HTTP errors and `0` new DLQ entries; L2 dedup verified via `alternate_urls`), restored `SEED_MODE=false`, and exported all **21** active workflows (`0` `pinData`)

---

## Phase 3 — High-ROI Enhancements & Portfolio Polish

- [ ] **Application Pipeline & Follow-Up Reminders (`/applications`):** Add an `applied_at` timestamp column (or status transition timestamp) in PostgreSQL, a scoped read-only `Job Scout · Tool · List Applications` sub-workflow tool (`SELECT` `saved`/`applied` jobs via `jobscout_hermes`), an Agent skill for `/applications`, and a lightweight weekly n8n cron reminder for `applied` jobs older than 14 days
- [ ] **Negative Facts & Anti-Slop Cover Letters:** Add an explicit `explicit_gaps` / `non_skills` array to `config/candidate_profile.example.json` and `config/candidate_profile.json`, and tighten `draft-cover-letter`'s `references/cover_letter_style.md` (≤ 220 words, require 2 concrete project metrics, ban echoing job-ad buzzwords)
- [ ] **BA Germany-Wide Remote Query Mode:** Add optional `homeoffice=prozentual_80` remote query support in `config/sources.json` and `Job Scout · Sub · BA Adapter` (`sEsWVdx369L8MzMn`) alongside NRW commute queries
- [ ] **CV Bullet Tailoring Skill (`/tailorcv <job_id>`):** Add a 4th Agent skill on `Job Scout Assistant` (`ye4RkPhx8JEkLfKm`) using existing `get_job_and_evaluation` + `get_candidate_profile` tools to rewrite 2–3 project bullets tailored to `#job_id` without fabricating experience
- [ ] **Portfolio & Repo Security Polish:** Add `SECURITY.md` (documenting prompt-injection isolation, least-privilege DB RBAC, GDPR 30-day TTL, and `§ 44b Abs. 3 UrhG` TDM compliance) and a GitHub Actions CI workflow running `gitleaks` secret scanning + JSON/SQL validation on `config/` and `db/init/`

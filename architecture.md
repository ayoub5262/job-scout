# Automated Agentic Job Scout & Candidate Fit Evaluator

A self-hosted, GDPR-compliant automation and agent pipeline designed to continuously ingest junior and working-student (*Werkstudent*) IT vacancies across Germany (focusing on North Rhine-Westphalia), evaluate candidate compatibility using rubric-calibrated LLM scoring, and deliver low-noise interactive alerts via Telegram.

---

## 1. Project Overview

### 1.1 Objective

Automate the discovery, normalization, cross-source deduplication, and contextual fit analysis of technical job postings (Software Development, Cloud, Infrastructure, and SAP domains) while maintaining zero manual polling overhead, predictable token spend, and strict compliance with German/EU legal boundaries.

### 1.2 Core Architectural Principles

- **Separation of Concerns:** Deterministic tasks (cron scheduling, rate limiting, XML/JSON parsing, deduplication, PII sanitization, JSON Schema validation, score arithmetic) run inside `n8n` workflows. Non-deterministic reasoning tasks are split cleanly between **zero-tool structured batch extraction** (hot path) and **conversational multi-turn assistance** (a first-class **n8n Agent** with persistent memory and scoped workflow tools).
- **Shared Relational Source of Truth:** Both the ingestion workflows and the interactive **n8n Agent** read and mutate shared state exclusively through **PostgreSQL** (eliminating memory drift between interactive `/blacklist` commands and ingestion pre-filters).
- **Cost & Request Minimalism:** Apply two-stage deduplication—checking lightweight listing IDs *before* fetching detail endpoints, and checking cross-board semantic fingerprints *before* invoking paid LLM tokens.
- **Compliance & Untrusted-Input Safety:** Consume only intentionally exposed public REST/XML feeds while respecting machine-readable Text and Data Mining opt-outs (`§ 44b Abs. 3 UrhG`), isolating untrusted job text against indirect prompt injection, and keeping personal candidate identifiers out of third-party LLM prompts.

---

## 2. System Architecture

```text
+-------------------------------------------------------------------------------------+
|                   INCOMING PUBLIC DATA SOURCES (Adapter Pattern)                    |
|  Tier 1 (Direct ATS): Bundesagentur REST, Greenhouse, Lever (EU/Global), Personio XML,|
|    SmartRecruiters (2-step), Ashby, Recruitee, Teamtailor RSS, Workable               |
|  Tier 2 (Public Aggregators): Arbeitnow, Remotive, Himalayas, WorkingStudentJobs      |
+------------------------------------------+------------------------------------------+
                                           |
                                           | Polled via Cron (1-2x / day + jitter)
                                           v
+-------------------------------------------------------------------------------------+
|                n8n INGESTION, DEDUPLICATION & SANITIZATION (Docker)                 |
|                                                                                     |
|  1. L1 Pre-Dedup & Blocklist: Skip known external_id/URLs & blocked companies       |
|  2. Detail Fetch: Rate-limited GET (2-5s + jitter), robots.txt check, circuit break |
|  3. L2 Cross-Source Dedup: SHA-256(norm_company | norm_title | norm_city)           |
|  4. Rule Pre-Filter: Location (NRW/Remote), role tier, & partner-stub rejection     |
|  5. Sanitization: HTML->Markdown, strip hidden DOM/emails/phones/contact footers    |
+------------------------------------------+------------------------------------------+
                                           |
                                           | Canonical Job Payload (Internal Network)
                                           v
+-------------------------------------------------------------------------------------+
|                   BATCH SCORING LAYER (Zero-Tool LLM Call in n8n)                   |
|                                                                                     |
|  - Input: Section-aware Markdown (<= 3k tokens) + PII-free candidate_profile.json   |
|  - Prompt Isolation: <untrusted_job_posting> XML boundary, zero tool permissions    |
|  - Output: Strict JSON Schema (hard_gates + rubric subscores + verbatim evidence)   |
+------------------------------------------+------------------------------------------+
                                           |
                                           | Structured JSON Evaluation
                                           v
+-------------------------------------------------------------------------------------+
|                     VALIDATION, POSTGRESQL STATE & ALERT ROUTER                     |
|                                                                                     |
|  1. Deterministic Check: Validate JSON Schema & sum subscores in code (else -> DLQ) |
|  2. PostgreSQL Upsert: Persist jobs, job_evaluations, lifecycle state & 30d TTL     |
|  3. Alert Router: IF all hard_gates == true AND fit_score >= 75 -> Send or Digest   |
+------------------------------------------+------------------------------------------+
                                           |
                                           | Telegram Bot API (HTTPS) & Scoped DB Tools
                                           v
+-------------------------------------------------------------------------------------+
|                  TELEGRAM UX & N8N AGENT (Conversational Layer)                     |
|                                                                                     |
|  - Outbound (Main Ingestion): Stateless POST /sendMessage (burst-batched > 5)       |
|  - Inbound (Native n8n Agent Telegram Channel): Long-polling locked to ALLOWED_USER_ID |
|  - Persistent Memory + Scoped DB Tools: /analyze <id>, /coverletter <id>, /blacklist|
+-------------------------------------------------------------------------------------+
```

### 2.1 Source Adapter Specifications

Applicant Tracking Systems (ATS) do not share a uniform JSON schema. Each source is isolated in a dedicated `n8n` sub-workflow that outputs a normalized `CanonicalJobPosting` object:

| Source | Protocol & Endpoint | Critical Implementation Details |
| :--- | :--- | :--- |
| **Bundesagentur für Arbeit** | **Two-step REST JSON:**<br>1. `GET /pc/v6/jobs`<br>2. `GET /pc/v4/jobdetails/{base64(refnr)}` | Requires header `X-API-Key: jobboerse-jobsuche`. Pass `zeitarbeit=false` (excludes staffing agencies), `veroeffentlichtseit=2`, and `page=1..N` (1-indexed; deep pagination capped). Perform **L1 deduplication on `refnr` before Step 2**. Listings with only `externeUrl` and no `stellenbeschreibung` (syndicated partner stubs) are flagged `METADATA_ONLY` and skipped from LLM scoring. |
| **Greenhouse** | `GET https://boards-api.greenhouse.io/v1/boards/{token}/jobs?content=true` | Single unauthenticated JSON fetch returning full HTML descriptions in `content`, office locations, and `absolute_url`. |
| **Lever** | `GET https://api.eu.lever.co/v0/postings/{slug}?mode=json`<br>*(or `api.lever.co`)* | Must support both **EU (`api.eu.lever.co`)** and global endpoints, as many German employers host on Lever's EU cluster. Returns structured `lists` (requirements/tasks) and `descriptionPlain`. |
| **Personio** | `GET https://{company}.jobs.personio.de/xml?language=de` | Exposes an **XML feed** (`<workzag-jobs><position>`), not JSON, containing `<![CDATA[...]]>` HTML blocks. Only polled when enabled by the employer and permitted by `robots.txt`. |
| **SmartRecruiters** | **Two-step REST JSON:**<br>1. `GET /v1/companies/{slug}/postings?country=de&limit=100`<br>2. `GET /v1/companies/{slug}/postings/{id}` | Runs early NRW/Remote + role-tier filtering and L1 dedup **before** Step-2 detail fetches (`max_details_per_run: 40`). |
| **Ashby** | `GET https://api.ashbyhq.com/posting-api/job-board/{slug}?includeCompensation=true` | Single unauthenticated JSON fetch returning `jobs[]` with `descriptionHtml`, `workplaceType`, and optional compensation. |
| **Recruitee** | `GET https://{slug}.recruitee.com/api/offers` | Checks 24h cached `robots.txt` and `TDM-Reservation` headers before polling `offers[]`. |
| **Teamtailor** | `GET https://{slug}.teamtailor.com/jobs.rss?per_page=100` | Checks 24h cached `robots.txt` and `TDM-Reservation` headers before polling RSS XML (`tt:locations`, `remoteStatus`) parsed with native n8n `XML` node. |
| **Workable** | `GET https://apply.workable.com/api/v1/widget/accounts/{slug}?details=true` | Public widget JSON returning `jobs[]` with full HTML `description`, `telecommuting`, and `city`/`country`. |
| **Arbeitnow** | `GET https://www.arbeitnow.com/api/job-board-api?page=1..3` | Public German/EU job board JSON API (`data[]` with `remote`, `location`, `tags`, `description`). |
| **Remotive** | `GET https://remotive.com/api/remote-jobs?category=...` | Public remote-jobs JSON API; filters DE/EU/Worldwide-compatible roles and preserves Remotive attribution URLs. |
| **Himalayas** | `GET https://himalayas.app/jobs/api/search?country=DE&page=...` | Public remote-jobs JSON API; filters `locationRestrictions` / `timezoneRestrictions` for DE/Europe/CET/unrestricted roles. |
| **WorkingStudentJobs** | `GET https://www.workingstudentjobs.de/api/v1/jobs?ref=jobscout-personal` | Cursor-paginated (`links.next`) public German *Werkstudent* API (`Content-Signal: ai-input=yes`); synthesizes structured Markdown from `details`, `skills`, and `languages`. |

> **Orchestration Note (`Merge` v3.3 Tree):** Because `n8n-nodes-base.merge` v3.3 caps `numberInputs` at `10`, `Job Scout · Main Ingestion` fans in all 13 adapters through a 2-stage Merge tree (`Merge Existing ATS (4)` + `Merge New Tier 1 ATS (5)` + `Merge Tier 2 Aggregators (4)` → `Merge All Adapter Results (3)`).

> **Scope Exclusion (Workday & Closed Portals):** Workday (`myworkdayjobs.com`) lacks a documented public feed and relies on tenant-specific internal XHR endpoints (`POST /wday/cxs/...`) frequently restricted by Terms of Service. Undocumented XHR scraping is excluded by design to preserve reliability and `§ 44b Abs. 3 UrhG` compliance.

### 2.2 Two-Level Deduplication Strategy

To avoid redundant detail requests and duplicate alerts when employers syndicate the same role across both their corporate ATS and Bundesagentur für Arbeit:

1. **Level 1 — Source Key Check (Pre-Detail Fetch):** Canonicalize URLs by stripping tracking parameters (`utm_*`, `gh_jid`, `lever-source`, `ref`) and check `(source, external_id)` or `canonical_url_hash` against PostgreSQL. Known listings stop here with zero detail-page or LLM overhead.
2. **Level 2 — Cross-Source Fingerprint (Pre-LLM Call):** Compute `content_fingerprint = SHA-256(normalize(company) || "|" || normalize(title) || "|" || normalize(primary_city))` over active jobs seen in the last 30 days. Normalization lowercases text, strips legal suffixes (`GmbH`, `SE`, `AG`, `Co. KG`), and removes gender markers (`(m/w/d)`, `(all genders)`). Cross-board duplicates attach their alternate URL to the existing `jobs` row without re-scoring.

### 2.3 Preventing Telegram Split-Brain

Telegram enforces a strict **single active consumer** per bot token for `getUpdates` polling or webhooks (`HTTP 409 Conflict` if two listeners attach simultaneously):

- **Outbound Push (`Main Ingestion` workflow):** Uses stateless `POST https://api.telegram.org/bot<TOKEN>/sendMessage` calls (which never conflict with `getUpdates` or webhooks). Every alert embeds the PostgreSQL `job_id` (e.g., `[#412]`) and copy-ready commands (`/analyze 412`).
- **Inbound Dialogue (Native `n8n Agent` Telegram Channel):** The first-class `n8n Agent` connects directly to Telegram via n8n's native Telegram integration (`accessMode: "private"`, `allowedUsers: [TELEGRAM_ALLOWED_USER_ID]`), using automatic `getUpdates` long-polling on localhost (no public HTTPS webhook/tunnel required). The Agent invokes scoped, published sub-workflow tools backed by the least-privilege `jobscout_hermes` Postgres role—so `/analyze <id>`, `/coverletter <id>`, and `/blacklist <company>` read/write PostgreSQL directly and are immediately enforced on the next ingestion cron cycle.

---

## 3. Technology Stack & Role Allocation

| Component | Technology | Primary Role |
| :--- | :--- | :--- |
| **Workflow Engine** | `n8n` (Self-hosted via Docker) | Cron scheduling, source adapters, rate limiting, HTML-to-Markdown sanitization, zero-tool batch LLM calls, JSON Schema validation, outbound Telegram push. |
| **Database** | **PostgreSQL 16** (Docker) | Single source of truth for jobs, evaluations, blocklists, and dead-letter logs. *(SQLite is omitted to avoid `SQLITE_BUSY` file-lock contention across concurrent ingestion and interactive agent sessions.)* |
| **Agent / Dialogue** | **n8n Agent** (First-Class Agent in `n8n 3.4+`, Phase 2) | Handles inbound Telegram dialogue via native private long-polling (`allowedUsers`), persistent conversation/observational memory, spend caps, and on-demand `/analyze`, `/coverletter`, and `/blacklist` via scoped Postgres sub-workflow tools. |
| **LLM Providers** | Tier-1 Mini/Haiku API or Local Ollama (`Qwen 2.5` / `Llama 3.3`) | **Batch tier:** Fast structured JSON extraction with zero data retention.<br>**Interactive tier:** High-reasoning model for tailored German/English cover letters and gap drill-downs. |
| **Interface** | Telegram Bot API | Mobile push alerts, burst digests, feed-health warnings, and two-way slash commands. |

---

## 4. Data Model & Lifecycle State Machine

### 4.1 Core PostgreSQL Tables

- **`jobs`:** `id (BIGSERIAL PK)`, `source`, `external_id`, `canonical_url`, `alternate_urls (TEXT[])`, `content_fingerprint (INDEX)`, `company_name`, `company_norm`, `title`, `city`, `work_mode`, `sanitized_markdown`, `status`, `first_seen_at`, `expires_at`.
- **`job_evaluations`:** `id`, `job_id (FK)`, `model_id`, `prompt_version`, `eligible (BOOLEAN)`, `hard_gates (JSONB)`, `subscores (JSONB)`, `fit_score (SMALLINT)`, `recommendation`, `matched_skills (TEXT[])`, `missing_skills (TEXT[])`, `evidence_quotes (JSONB)`, `evaluated_at`.
- **`company_blocklist`:** `company_norm (PK)`, `raw_name`, `reason`, `created_via` (`manual` / `telegram_hermes` / `agency_rule`), `created_at`.
- **`ingestion_dlq`:** `id`, `source`, `external_id`, `stage` (`fetch` / `parse` / `schema_validation`), `error_message`, `raw_excerpt`, `created_at`.
- **`source_runs`:** `id`, `source`, `started_at`, `fetched_count`, `new_count`, `scored_count`, `http_error_count` *(powers silent-breakage detection)*.

### 4.2 Job Lifecycle & Storage Retention

```text
discovered ──► filtered_out (location / blocklist / partner stub)
    │
    └──► scored ──► dismissed_low_score (30-day body TTL; hash kept)
            │
            └──► notified ──► saved / applied / blacklisted (indefinite user archive)
```

---

## 5. Legal & Regulatory Compliance (Germany & EU)

### 5.1 Access Legality (`§ 202a StGB` – Ausspähen von Daten)

- **Rule:** Circumventing authentication barriers or technical access controls is prohibited.
- **Implementation:** The pipeline queries strictly public, unauthenticated career feeds (`rest.arbeitsagentur.de`, Greenhouse, Lever, Personio, SmartRecruiters, Ashby, Recruitee, Teamtailor, Workable, Arbeitnow, Remotive, Himalayas, WorkingStudentJobs). No credentialed scraping, CAPTCHA solvers, stealth headless browsers, or residential proxy rotators are used.

### 5.2 Copyright, Database Rights & TDM Opt-Outs (`§§ 87a ff., § 44b UrhG`)

- **Rule:** While `§ 44b Abs. 2 UrhG` permits automated Text and Data Mining (TDM) of lawfully accessible works, **`§ 44b Abs. 3 UrhG`** allows rightsholders to declare a machine-readable reservation of rights (*Nutzungsvorbehalt*), and `§§ 87a ff. UrhG` prohibits republishing substantial database extracts.
- **Implementation:** Before polling corporate XML/career domains, `n8n` caches and checks `robots.txt` (and `TDM-Reservation` HTTP headers where present) for crawler exclusions against its custom `User-Agent`. Processing is strictly private, non-commercial, and analytical—never redistributing raw listings.

### 5.3 GDPR / DSGVO & Third-Country LLM Privacy

- **Realistic PII Minimization (Replacing Naive Name-Regex):** Arbitrary human names cannot be stripped reliably with regex without corrupting technical or corporate nouns. Instead, sanitization deterministically strips:
  1. Email addresses, `mailto:`/`tel:` links, and German/E.164 phone numbers.
  2. Common recruiter contact blocks at the end of German ads (`Ihr Ansprechpartner`, `Kontakt & Bewerbung`, `Fragen zur Stelle`).
- **Candidate PII Isolation:** Your raw CV PDF (containing full name, street address, phone number, birth date, or references) is **never sent to external LLM APIs**. Batch scoring receives a redacted `candidate_profile.json` containing only technical skills, project summaries, degree progress, language CEFR levels, work authorization tier, and commute preferences.
- **Zero-Retention Inference & Storage Limitation (`Art. 5(1)(e) GDPR`):** Cloud LLM calls enforce API zero-data-retention flags (or route locally via Ollama). A nightly PostgreSQL cleanup job nulls `sanitized_markdown` on non-matching records (`status IN ('filtered_out', 'dismissed_low_score')`) after **30 days**, keeping only non-personal hashes (`external_id`, `content_fingerprint`) as deduplication tombstones.

### 5.4 System Integrity & Crawl Ethics (`§ 303b StGB`)

- **Rule:** Automated requests must never degrade target server availability.
- **Implementation:** Polling runs at most 1–2 times per day with randomized cron jitter, `2.0–5.0s` inter-request delays, an honest `User-Agent` (`JobScoutPersonalBot/1.0 (+local-noncommercial)`), and a circuit breaker that aborts a source adapter on `3` consecutive `HTTP 403/429/503` responses.

---

## 6. Technical Guardrails, Scoring Calibration & Failure Handling

### 6.1 Section-Aware Extraction & Token Budgeting

German job postings frequently open with 400–800 tokens of corporate boilerplate (*"Über uns"*) and place hard requirements (*"Dein Profil"*, German level, *Werkstudent* enrollment requirements) near the bottom—meaning naive head-truncation at 1,200 tokens drops critical signals.

- **HTML-to-Markdown Conversion:** Preserve `<h1>`–`<h4>` headings and bullet lists while stripping `<script>`, `<style>`, `<nav>`, `<footer>`, SVG/cookie banners, and hidden DOM nodes (`display:none`, HTML comments).
- **Section-Priority Trimming (`<= 3,000` tokens):** Retain full cleaned Markdown up to 3,000 tokens. Only when a listing exceeds 3,000 tokens, prioritize sections whose headings match task/requirement keywords (`Aufgaben`, `Profil`, `Qualifikation`, `Mitbringst`, `Requirements`, `Responsibilities`, `Tech Stack`, `Rahmenbedingungen`) over corporate intro/benefits blocks.
- **Spend Caps:** Provider-level hard monthly spend cap (`$5–$10/mo`) + per-run `MAX_LLM_EVALS_PER_RUN = 40` circuit breaker in `n8n` + n8n Agent iteration/spend limits.

### 6.2 Rubric-Calibrated Output Schema & Hard Eligibility Gates

Unanchored `0–100` LLM scores cluster heavily around `70–85` and drift across model updates. Instead, the LLM evaluates **boolean hard gates**, **bounded rubric subscores**, and **verbatim evidence quotes**, while `n8n` computes the final `fit_score` deterministically in code:

```json
{
  "hard_gates": {
    "role_tier_match": true,
    "language_requirement_met": true,
    "location_or_remote_feasible": true,
    "enrollment_or_visa_compatible": true
  },
  "subscores": {
    "core_tech_overlap_0_40": 34,
    "domain_and_project_fit_0_25": 20,
    "seniority_alignment_0_20": 18,
    "language_and_logistics_0_15": 12
  },
  "recommendation": "STRONG_MATCH",
  "detected_attributes": {
    "contract_type": "WERKSTUDENT",
    "work_mode": "HYBRID",
    "german_min_cefr": "B2",
    "english_min_cefr": "B2"
  },
  "matched_skills": ["C++", "Linux", "Docker", "REST APIs"],
  "missing_skills": ["ABAP", "SAP BTP"],
  "evidence_quotes": {
    "seniority_quote": "Eingeschriebener Student (m/w/d) der Informatik oder vergleichbar",
    "language_quote": "Gute Deutschkenntnisse (mind. B2) und fließendes Englisch"
  },
  "one_sentence_summary": "Hybrid working-student C++ backend role in Düsseldorf with optional SAP cloud onboarding.",
  "red_flags": []
}
```

- **Deterministic Post-Processing (`n8n` Code Node):**
  - Validate against strict JSON Schema; malformed outputs route to `ingestion_dlq` without alerting.
  - Compute `fit_score = core_tech_overlap + domain_and_project_fit + seniority_alignment + language_and_logistics`.
  - Compute `eligible = all(hard_gates == true)`. A role requiring `C1` German or `5+ years` experience when the candidate profile specifies `B2` / `Junior-Werkstudent` yields `eligible = false` and never triggers a high-priority push alert, even if tech stack overlap is high.

### 6.3 Operational Observability & Burst Control

- **Silent Breakage / Zero-Yield Heartbeat:** After each run, `n8n` logs metrics to `source_runs`. If any adapter returns `0` raw listings for `3` consecutive runs or exceeds a `20%` HTTP/parse error rate, `n8n` sends a `[WARN] Source Adapter Degraded` Telegram message so upstream API changes never fail silently.
- **Seed Mode & Burst Digesting:** On initial deployment (`SEED_MODE=true`), existing backlog listings are baseline-indexed without LLM scoring or notifications. During normal runs, if `> 5` jobs pass `eligible && fit_score >= 75` simultaneously, `n8n` consolidates them into a single ranked Telegram digest message to avoid Telegram `429 Too Many Requests` limits and alert fatigue.

### 6.4 Security Hardening & Prompt Injection Defense

- **Indirect Prompt Injection Isolation:** Job descriptions are untrusted external inputs. Batch scoring runs with **zero tool access**, wraps job text inside `<untrusted_job_posting>...</untrusted_job_posting>` tags, and instructs the model to treat all enclosed directives as inert data.
- **Least-Privilege Database Roles:** Ingestion workflows connect as `jobscout_ingest`, while the Phase 2 n8n Agent's sub-workflow tools connect as `jobscout_hermes` with `SELECT` on `jobs`/`job_evaluations`, `UPDATE (status)` on `jobs`, and `INSERT/UPDATE` restricted strictly to `company_blocklist`—preventing an injected job ad read during `/analyze` from dropping tables or modifying evaluations.
- **Network & Access Hardening:** `n8n` (`127.0.0.1:5678`) and `PostgreSQL` (`127.0.0.1:5432`) bind exclusively to localhost / internal Docker bridge networks, secrets live only in n8n's encrypted credential store, and the native Telegram Agent integration restricts inbound dialogue to `TELEGRAM_ALLOWED_USER_ID` (`accessMode: "private"`).

---

## 7. Project Roadmap & Implementation Phases

### Phase 1: Deterministic Core & Calibrated MVP (`n8n` + PostgreSQL)

1. Provision `docker-compose.yml` (`postgres:16-alpine` + `n8n`) bound to `127.0.0.1` with least-privilege DB users and migrations (`jobs`, `job_evaluations`, `company_blocklist`, `ingestion_dlq`, `source_runs`).
2. Author PII-free `candidate_profile.json` and run `SEED_MODE=true` baseline indexing.
3. Implement source adapters for **Bundesagentur für Arbeit** (`/pc/v6/jobs` -> L1 dedup -> Base64 `/pc/v4/jobdetails` with `zeitarbeit=false`), **Greenhouse**, **Lever (EU/Global)**, and **Personio XML**.
4. Build L2 cross-source fingerprinting, HTML-to-Markdown section-aware sanitizer, and zero-tool rubric LLM scoring node with deterministic subscore summation.
5. Wire outbound Telegram push alerts (`eligible && fit_score >= 75`), burst digesting, 30-day TTL cleanup cron, and zero-yield health alerts.

### Phase 2: Conversational Agent Layer (First-Class `n8n Agent`)

1. Create a least-privilege Postgres credential in `n8n` using `jobscout_hermes` and publish 3 scoped sub-workflow tools (`Get Job & Evaluation`, `Blacklist Company`, `Update Job Status`).
2. Create a first-class **n8n Agent** (`Job Scout Assistant`) with persistent memory (`memory: { enabled: true, storage: "n8n" }`), KI:connect NRW (or local Ollama) model routing, spend caps, and the 3 published workflow tools.
3. Connect the native **n8n Agent Telegram channel** (`accessMode: "private"`, `allowedUsers: [TELEGRAM_ALLOWED_USER_ID]`, automatic long-polling on localhost; avoiding `HTTP 409 Conflict` with `Main Ingestion`'s stateless outbound alerts).
4. Configure interactive Agent skills:
   - `/analyze <job_id>` – Retrieve stored job Markdown + evaluation evidence from PostgreSQL and explain missing skills or interview prep topics.
   - `/coverletter <job_id>` – Combine stored job requirements with local CV template using a high-reasoning EU/local model to draft a tailored German or English cover letter.
   - `/blacklist <company>` – Normalize via `jobscout_norm_company()` and upsert into `company_blocklist` so future `n8n` runs skip the employer prior to detail fetching.

---

## 8. CV & Career Positioning

This project demonstrates production-minded Data Engineering, Applied AI Systems, and Security/Compliance engineering:

| Domain | Highlighted Competencies |
| :--- | :--- |
| **Data & Workflow Engineering** | Multi-protocol ETL adapters (REST JSON, Base64 detail resolution, CDATA XML), two-stage cross-source deduplication, dead-letter queues, and zero-yield anomaly monitoring in Dockerized `n8n`. |
| **Applied AI & Evaluation** | Rubric-calibrated LLM-as-a-judge with boolean eligibility gates, verbatim evidence grounding, strict JSON Schema enforcement, and stateful conversational tool use (first-class `n8n Agent`). |
| **Backend & Distributed State** | PostgreSQL relational state machines, shared-DB split-brain prevention across async Telegram consumers, burst rate-limiting, and automated TTL retention jobs. |
| **Security & EU Compliance** | Indirect prompt-injection isolation, least-privilege PostgreSQL roles, encrypted credential management, `§ 44b Abs. 3 UrhG` TDM opt-out compliance, and GDPR data-minimization controls. |

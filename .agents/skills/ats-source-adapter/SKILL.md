---
name: ats-source-adapter
description: >-
  Use this skill when building, modifying, or debugging job board ingestion
  adapters in n8n (Bundesagentur für Arbeit, Greenhouse, Lever, Personio) or
  when troubleshooting feed polling, L1 deduplication, rate limits, or
  German/EU crawl compliance.
---

# ATS Source Adapter Development

Follow this procedure whenever implementing or updating an `n8n` source adapter sub-workflow so every feed emits a compliant `CanonicalJobPosting` without violating legal or rate-limit guardrails.

## 1. Allowed Sources & Protocols

Only consume documented, unauthenticated public feeds (never add Workday internal XHR endpoints, credentialed scraping, CAPTCHA bypasses, or stealth browsers — see `§ 202a StGB` and `§ 44b Abs. 3 UrhG` in `architecture.md`):

- **Bundesagentur für Arbeit (2-step REST JSON):**
  1. `GET /pc/v6/jobs` with header `X-API-Key: jobboerse-jobsuche`, `zeitarbeit=false`, `veroeffentlichtseit=2`, `page=1..N` (1-indexed, cap deep pagination).
  2. Perform **L1 deduplication on `refnr` BEFORE Step 2**.
  3. `GET /pc/v4/jobdetails/{base64(refnr)}`. Flag listings that only have `externeUrl` and no `stellenbeschreibung` as `METADATA_ONLY` and skip LLM scoring.
- **Greenhouse:** `GET https://boards-api.greenhouse.io/v1/boards/{token}/jobs?content=true` (full HTML in `content`, office locations, `absolute_url`).
- **Lever:** Support both EU (`https://api.eu.lever.co/v0/postings/{slug}?mode=json`) and global (`api.lever.co`). Map `lists` and `descriptionPlain`.
- **Personio:** `GET https://{company}.jobs.personio.de/xml?language=de` (`<workzag-jobs><position>` XML with `<![CDATA[...]]>` HTML blocks). Poll only when enabled by the employer and permitted by `robots.txt`.
- **SmartRecruiters (2-step REST JSON):**
  1. `GET https://api.smartrecruiters.com/v1/companies/{slug}/postings?country=de&limit=100`
  2. Apply early NRW/Remote + role-tier filter and **L1 deduplication BEFORE Step-2** `/v1/companies/{slug}/postings/{id}` detail fetches (`max_details_per_run` cap).
- **Ashby:** `GET https://api.ashbyhq.com/posting-api/job-board/{slug}?includeCompensation=true` (single JSON fetch).
- **Recruitee:** `GET https://{slug}.recruitee.com/api/offers` (must pass 24h cached `robots.txt` + `TDM-Reservation` gate).
- **Teamtailor:** `GET https://{slug}.teamtailor.com/jobs.rss?per_page=100` (must pass 24h cached `robots.txt` + `TDM-Reservation` gate; parse RSS XML with native n8n `XML` node).
- **Workable:** `GET https://apply.workable.com/api/v1/widget/accounts/{slug}?details=true` (single JSON fetch).
- **Arbeitnow:** `GET https://www.arbeitnow.com/api/job-board-api?page=1..3` (public German/EU board JSON).
- **Remotive:** `GET https://remotive.com/api/remote-jobs?category=...` (filter DE/EU/Worldwide-compatible roles; preserve Remotive attribution URL).
- **Himalayas:** `GET https://himalayas.app/jobs/api/search?country=DE&page=...` (filter DE/Europe/CET/unrestricted; build query strings with `encodeURIComponent` — `URLSearchParams` is unavailable in n8n's JS task runner).
- **WorkingStudentJobs:** `GET https://www.workingstudentjobs.de/api/v1/jobs?ref=jobscout-personal` (cursor pagination via `links.next`; `Content-Signal: ai-input=yes`; synthesize structured Markdown from `details`, `skills`, and `languages`).

## 2. Mandatory Adapter Pipeline Order

1. **Compliance Gate:** For corporate XML/career domains, check cached `robots.txt` and `TDM-Reservation` HTTP headers against `User-Agent: JobScoutPersonalBot/1.0 (+local-noncommercial)` before polling.
2. **L1 Pre-Dedup & Blocklist (Pre-Detail Fetch):**
   - Canonicalize URLs by stripping tracking params (`utm_*`, `gh_jid`, `lever-source`, `ref`).
   - Query PostgreSQL for existing `(source, external_id)` or `canonical_url_hash`, and check `company_blocklist`. Stop immediately on match.
3. **Polite Detail Fetch:**
   - Enforce `2.0–5.0s` jittered inter-request delay and poll at most 1–2x/day with cron jitter.
   - Implement a **circuit breaker**: abort the adapter run after `3` consecutive `HTTP 403/429/503` responses.
4. **Rule Pre-Filter:** Filter by location (NRW / Remote), role tier (Junior / *Werkstudent*), and partner-stub rejection (`METADATA_ONLY`).
5. **Telemetry & Error Routing:**
   - Route fetch/parse failures to `ingestion_dlq` (`stage = 'fetch'` or `'parse'`).
   - Record run counts (`fetched_count`, `new_count`, `scored_count`, `http_error_count`) in `source_runs`.
   - Trigger `[WARN] Source Adapter Degraded` Telegram alert if `fetched_count == 0` for `3` consecutive runs or HTTP/parse error rate exceeds `20%`.

## 3. Verification Checklist

- Confirm `SEED_MODE=true` indexes baseline listings without invoking LLM scoring or Telegram alerts.
- Test L1 dedup by re-running the adapter on the same page and verifying zero Step-2 detail requests are issued for known `external_id`s.
- Verify failed payloads land in `ingestion_dlq` without halting other adapters.

-- =============================================================================
-- Automated Agentic Job Scout — Core PostgreSQL 16 Schema
-- =============================================================================

CREATE TABLE IF NOT EXISTS jobs (
    id                  BIGSERIAL PRIMARY KEY,
    source              TEXT NOT NULL,
    external_id         TEXT NOT NULL,
    canonical_url       TEXT NOT NULL,
    canonical_url_hash  TEXT NOT NULL,
    alternate_urls      TEXT[] NOT NULL DEFAULT '{}',
    content_fingerprint TEXT NOT NULL,
    company_name        TEXT NOT NULL,
    company_norm        TEXT NOT NULL,
    title               TEXT NOT NULL,
    city                TEXT,
    work_mode           TEXT,
    raw_location        JSONB,
    sanitized_markdown  TEXT,
    status              TEXT NOT NULL DEFAULT 'discovered'
                        CHECK (status IN (
                            'discovered',
                            'baseline_indexed',
                            'filtered_out',
                            'scored',
                            'dismissed_low_score',
                            'notified',
                            'saved',
                            'applied',
                            'blacklisted'
                        )),
    filter_reason       TEXT,
    first_seen_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_seen_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at          TIMESTAMPTZ,
    UNIQUE (source, external_id)
);

CREATE INDEX IF NOT EXISTS idx_jobs_content_fingerprint
    ON jobs (content_fingerprint);

CREATE INDEX IF NOT EXISTS idx_jobs_canonical_url_hash
    ON jobs (canonical_url_hash);

CREATE INDEX IF NOT EXISTS idx_jobs_status_first_seen
    ON jobs (status, first_seen_at);

CREATE INDEX IF NOT EXISTS idx_jobs_company_norm
    ON jobs (company_norm);

-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS job_evaluations (
    id                   BIGSERIAL PRIMARY KEY,
    job_id               BIGINT NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
    model_id             TEXT NOT NULL,
    prompt_version       TEXT NOT NULL,
    eligible             BOOLEAN NOT NULL,
    hard_gates           JSONB NOT NULL,
    subscores            JSONB NOT NULL,
    fit_score            SMALLINT NOT NULL CHECK (fit_score BETWEEN 0 AND 100),
    recommendation       TEXT NOT NULL
                         CHECK (recommendation IN ('STRONG_MATCH', 'GOOD_MATCH', 'WEAK_MATCH', 'NO_MATCH')),
    matched_skills       TEXT[] NOT NULL DEFAULT '{}',
    missing_skills       TEXT[] NOT NULL DEFAULT '{}',
    evidence_quotes      JSONB NOT NULL DEFAULT '{}'::jsonb,
    one_sentence_summary TEXT,
    red_flags            TEXT[] NOT NULL DEFAULT '{}',
    raw_response         JSONB,
    evaluated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (job_id, prompt_version)
);

CREATE INDEX IF NOT EXISTS idx_job_evaluations_job_id
    ON job_evaluations (job_id);

-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS company_blocklist (
    company_norm TEXT PRIMARY KEY,
    raw_name     TEXT NOT NULL,
    reason       TEXT,
    created_via  TEXT NOT NULL CHECK (created_via IN ('manual', 'telegram_hermes', 'agency_rule')),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS ingestion_dlq (
    id            BIGSERIAL PRIMARY KEY,
    source        TEXT NOT NULL,
    external_id   TEXT,
    stage         TEXT NOT NULL CHECK (stage IN ('fetch', 'parse', 'schema_validation', 'llm', 'persist')),
    error_message TEXT NOT NULL,
    raw_excerpt   TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ingestion_dlq_created_at
    ON ingestion_dlq (created_at);

-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS source_runs (
    id               BIGSERIAL PRIMARY KEY,
    source           TEXT NOT NULL,
    started_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at      TIMESTAMPTZ,
    status           TEXT NOT NULL DEFAULT 'running'
                     CHECK (status IN ('running', 'completed', 'degraded', 'failed')),
    fetched_count    INTEGER NOT NULL DEFAULT 0,
    new_count        INTEGER NOT NULL DEFAULT 0,
    filtered_count   INTEGER NOT NULL DEFAULT 0,
    duplicate_count  INTEGER NOT NULL DEFAULT 0,
    scored_count     INTEGER NOT NULL DEFAULT 0,
    notified_count   INTEGER NOT NULL DEFAULT 0,
    http_error_count INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_source_runs_source_started
    ON source_runs (source, started_at DESC);

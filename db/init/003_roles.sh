#!/usr/bin/env bash
set -euo pipefail

: "${JOBSCOUT_INGEST_PASSWORD:?JOBSCOUT_INGEST_PASSWORD is required}"
: "${JOBSCOUT_HERMES_PASSWORD:?JOBSCOUT_HERMES_PASSWORD is required}"

psql -v ON_ERROR_STOP=1 \
     -U "${POSTGRES_USER}" \
     -d "${POSTGRES_DB}" \
     -v ingest_pw="${JOBSCOUT_INGEST_PASSWORD}" \
     -v hermes_pw="${JOBSCOUT_HERMES_PASSWORD}" <<'SQL'
CREATE ROLE jobscout_ingest LOGIN PASSWORD :'ingest_pw';
CREATE ROLE jobscout_hermes LOGIN PASSWORD :'hermes_pw';

REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;

GRANT USAGE ON SCHEMA public TO jobscout_ingest, jobscout_hermes;

-- n8n ingestion role: read/write pipeline tables, read-only blocklist, no DDL, no DELETE on jobs
GRANT SELECT, INSERT, UPDATE ON jobs, job_evaluations, source_runs TO jobscout_ingest;
GRANT SELECT, INSERT ON ingestion_dlq TO jobscout_ingest;
GRANT SELECT ON company_blocklist TO jobscout_ingest;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO jobscout_ingest;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO jobscout_ingest;

-- Hermes Phase 2 role: read jobs/evaluations, update job status, manage blocklist
GRANT SELECT ON jobs, job_evaluations TO jobscout_hermes;
GRANT UPDATE (status) ON jobs TO jobscout_hermes;
GRANT SELECT, INSERT, UPDATE ON company_blocklist TO jobscout_hermes;
GRANT EXECUTE ON FUNCTION
    jobscout_norm(text),
    jobscout_norm_company(text),
    jobscout_fingerprint(text, text, text)
TO jobscout_hermes;
SQL

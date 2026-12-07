#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ ! -f .env ]]; then
    echo "ERROR: .env file not found" >&2
    exit 1
fi

set -a
# shellcheck disable=SC1091
source .env
set +a

ADMIN_USER="${POSTGRES_USER:-jobscout_admin}"
DB_NAME="${POSTGRES_DB:-jobscout}"

run_admin_sql() {
    docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U "$ADMIN_USER" -d "$DB_NAME" -tAc "$1"
}

echo "1. Checking core tables..."
TABLE_COUNT=$(run_admin_sql "SELECT count(*) FROM information_schema.tables WHERE table_schema='public' AND table_name IN ('jobs','job_evaluations','company_blocklist','ingestion_dlq','source_runs');")
if [[ "$TABLE_COUNT" != "5" ]]; then
    echo "FAIL: Expected 5 tables, found $TABLE_COUNT" >&2
    exit 1
fi
echo "   OK: all 5 tables exist"

echo "2. Checking least-privilege roles..."
ROLE_COUNT=$(run_admin_sql "SELECT count(*) FROM pg_roles WHERE rolname IN ('jobscout_ingest','jobscout_hermes');")
if [[ "$ROLE_COUNT" != "2" ]]; then
    echo "FAIL: Expected 2 roles, found $ROLE_COUNT" >&2
    exit 1
fi
echo "   OK: jobscout_ingest and jobscout_hermes exist"

echo "3. Checking normalization & fingerprint functions..."
FP_MATCH=$(run_admin_sql "SELECT jobscout_fingerprint('ACME GmbH', 'Werkstudent IT (m/w/d)', 'Düsseldorf') = jobscout_fingerprint('acme', 'werkstudent it', 'duesseldorf');")
if [[ "$FP_MATCH" != "t" ]]; then
    echo "FAIL: Fingerprint equality check failed" >&2
    exit 1
fi
COMP_NORM=$(run_admin_sql "SELECT jobscout_norm_company('ACME GmbH & Co. KG');")
if [[ "$COMP_NORM" != "acme" ]]; then
    echo "FAIL: Expected company_norm 'acme', got '$COMP_NORM'" >&2
    exit 1
fi
echo "   OK: normalization and fingerprint functions match"

echo "4. Checking L1/L2 dedup & upsert functions..."
UPSERT_OUT=$(run_admin_sql "SELECT outcome FROM jobscout_upsert_job('{\"source\":\"ba\",\"external_id\":\"smoke-1\",\"canonical_url\":\"https://example.com/1\",\"company_name\":\"SmokeTest GmbH\",\"title\":\"Werkstudent Cloud (m/w/d)\",\"city\":\"Köln\",\"status\":\"discovered\"}'::jsonb);")
if [[ "$UPSERT_OUT" != "inserted" ]]; then
    echo "FAIL: Expected outcome 'inserted', got '$UPSERT_OUT'" >&2
    exit 1
fi
L1_OUT=$(run_admin_sql "SELECT count(*) FROM jobscout_l1_new_ids('ba', ARRAY['smoke-1','smoke-2'], ARRAY['SmokeTest GmbH','Other AG']);")
if [[ "$L1_OUT" != "1" ]]; then
    echo "FAIL: Expected 1 new ID from L1 check, got '$L1_OUT'" >&2
    exit 1
fi
L2_OUT=$(run_admin_sql "SELECT outcome FROM jobscout_upsert_job('{\"source\":\"greenhouse\",\"external_id\":\"gh-smoke-1\",\"canonical_url\":\"https://boards.greenhouse.io/smoketest/1\",\"company_name\":\"SmokeTest AG\",\"title\":\"Werkstudent Cloud\",\"city\":\"Koeln\",\"status\":\"discovered\"}'::jsonb);")
if [[ "$L2_OUT" != "l2_duplicate" ]]; then
    echo "FAIL: Expected outcome 'l2_duplicate', got '$L2_OUT'" >&2
    exit 1
fi
run_admin_sql "DELETE FROM jobs WHERE source='ba' AND external_id='smoke-1';" >/dev/null
echo "   OK: L1 & L2 dedup verified and test row cleaned up"

echo "5. Checking negative permissions for jobscout_hermes..."
if docker compose exec -T -e PGPASSWORD="${JOBSCOUT_HERMES_PASSWORD}" postgres \
    psql -v ON_ERROR_STOP=1 -U jobscout_hermes -d "$DB_NAME" -c "DELETE FROM jobs;" >/dev/null 2>&1; then
    echo "FAIL: jobscout_hermes was able to DELETE FROM jobs" >&2
    exit 1
fi
if docker compose exec -T -e PGPASSWORD="${JOBSCOUT_HERMES_PASSWORD}" postgres \
    psql -v ON_ERROR_STOP=1 -U jobscout_hermes -d "$DB_NAME" -c "DROP TABLE jobs;" >/dev/null 2>&1; then
    echo "FAIL: jobscout_hermes was able to DROP TABLE jobs" >&2
    exit 1
fi
echo "   OK: jobscout_hermes cannot DELETE or DROP jobs"

echo "6. Checking negative permissions for jobscout_ingest..."
if docker compose exec -T -e PGPASSWORD="${JOBSCOUT_INGEST_PASSWORD}" postgres \
    psql -v ON_ERROR_STOP=1 -U jobscout_ingest -d "$DB_NAME" -c "INSERT INTO company_blocklist(company_norm, raw_name, created_via) VALUES ('smoke_x', 'Smoke X', 'manual');" >/dev/null 2>&1; then
    echo "FAIL: jobscout_ingest was able to INSERT INTO company_blocklist" >&2
    exit 1
fi
if docker compose exec -T -e PGPASSWORD="${JOBSCOUT_INGEST_PASSWORD}" postgres \
    psql -v ON_ERROR_STOP=1 -U jobscout_ingest -d "$DB_NAME" -c "DELETE FROM jobs;" >/dev/null 2>&1; then
    echo "FAIL: jobscout_ingest was able to DELETE FROM jobs" >&2
    exit 1
fi
echo "   OK: jobscout_ingest cannot write company_blocklist or DELETE jobs"

echo "ALL DB SMOKE TESTS PASSED"

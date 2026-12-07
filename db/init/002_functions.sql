-- =============================================================================
-- Automated Agentic Job Scout — Normalization, Dedup & Retention Functions
-- =============================================================================

CREATE OR REPLACE FUNCTION jobscout_norm(p_text TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT trim(
        regexp_replace(
            regexp_replace(
                regexp_replace(
                    replace(
                        replace(
                            replace(
                                replace(lower(COALESCE(p_text, '')), 'ä', 'ae'),
                                'ö', 'oe'
                            ),
                            'ü', 'ue'
                        ),
                        'ß', 'ss'
                    ),
                    '\(\s*(m/w/d|w/m/d|m/f/d|f/m/d|d/m/w|m/d/w|m/w/x|w/m/x|m/f/x|all\s+genders|gn|divers)\s*\)',
                    ' ',
                    'gi'
                ),
                '[^a-z0-9]+',
                ' ',
                'g'
            ),
            '\s+',
            ' ',
            'g'
        )
    );
$$;

CREATE OR REPLACE FUNCTION jobscout_norm_company(p_name TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT trim(
        regexp_replace(
            jobscout_norm(p_name),
            '(\s+(gmbh\s+co\s+kg|co\s+kg|gmbh|ag|se|kg|ug|mbh|e\s+v|inc|ltd|llc|ohg|gbr|kgaa|haftungsbeschraenkt))+\s*$',
            '',
            'g'
        )
    );
$$;

CREATE OR REPLACE FUNCTION jobscout_fingerprint(p_company TEXT, p_title TEXT, p_city TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT encode(
        sha256(
            convert_to(
                jobscout_norm_company(COALESCE(p_company, '')) || '|' ||
                jobscout_norm(COALESCE(p_title, '')) || '|' ||
                jobscout_norm(COALESCE(p_city, '')),
                'UTF8'
            )
        ),
        'hex'
    );
$$;

CREATE OR REPLACE FUNCTION jobscout_l1_new_ids(
    p_source     TEXT,
    p_ids        TEXT[],
    p_companies  TEXT[],
    p_url_hashes TEXT[] DEFAULT NULL
)
RETURNS TABLE(external_id TEXT)
LANGUAGE sql
STABLE
SECURITY INVOKER
AS $$
    WITH candidates AS (
        SELECT
            u.ext_id,
            jobscout_norm_company(u.comp) AS comp_norm,
            u.url_hash
        FROM unnest(
            COALESCE(p_ids, '{}'::text[]),
            COALESCE(p_companies, '{}'::text[]),
            COALESCE(p_url_hashes, array_fill(NULL::text, ARRAY[COALESCE(array_length(p_ids, 1), 0)]))
        ) AS u(ext_id, comp, url_hash)
        WHERE u.ext_id IS NOT NULL
    )
    SELECT c.ext_id AS external_id
    FROM candidates c
    WHERE NOT EXISTS (
        SELECT 1
        FROM jobs j
        WHERE j.source = p_source
          AND j.external_id = c.ext_id
    )
      AND (
        c.url_hash IS NULL
        OR NOT EXISTS (
            SELECT 1
            FROM jobs j
            WHERE j.canonical_url_hash = c.url_hash
        )
      )
      AND NOT EXISTS (
        SELECT 1
        FROM company_blocklist cb
        WHERE cb.company_norm = c.comp_norm
    );
$$;

CREATE OR REPLACE FUNCTION jobscout_upsert_job(p JSONB)
RETURNS TABLE(job_id BIGINT, outcome TEXT)
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_source        TEXT := p->>'source';
    v_external_id   TEXT := p->>'external_id';
    v_canonical_url TEXT := p->>'canonical_url';
    v_url_hash      TEXT := COALESCE(
                                NULLIF(p->>'canonical_url_hash', ''),
                                encode(sha256(convert_to(COALESCE(v_canonical_url, ''), 'UTF8')), 'hex')
                            );
    v_company_name  TEXT := COALESCE(p->>'company_name', '');
    v_company_norm  TEXT := jobscout_norm_company(v_company_name);
    v_title         TEXT := COALESCE(p->>'title', '');
    v_city          TEXT := p->>'city';
    v_work_mode     TEXT := p->>'work_mode';
    v_raw_location  JSONB := p->'raw_location';
    v_markdown      TEXT := p->>'sanitized_markdown';
    v_status        TEXT := COALESCE(NULLIF(p->>'status', ''), 'discovered');
    v_filter_reason TEXT := p->>'filter_reason';
    v_expires_at    TIMESTAMPTZ := NULLIF(p->>'expires_at', '')::timestamptz;
    v_fingerprint   TEXT := jobscout_fingerprint(v_company_name, v_title, v_city);
    v_existing_id   BIGINT;
BEGIN
    -- 1. Check same-source L1 key
    SELECT j.id INTO v_existing_id
    FROM jobs j
    WHERE j.source = v_source
      AND j.external_id = v_external_id
    LIMIT 1;

    IF v_existing_id IS NOT NULL THEN
        UPDATE jobs
        SET last_seen_at = now()
        WHERE id = v_existing_id;

        RETURN QUERY SELECT v_existing_id, 'seen'::text;
        RETURN;
    END IF;

    -- 2. Check L2 cross-source fingerprint over active jobs in last 30 days
    SELECT j.id INTO v_existing_id
    FROM jobs j
    WHERE j.content_fingerprint = v_fingerprint
      AND j.source <> v_source
      AND j.first_seen_at > now() - interval '30 days'
    ORDER BY j.first_seen_at ASC
    LIMIT 1;

    IF v_existing_id IS NOT NULL THEN
        UPDATE jobs
        SET alternate_urls = CASE
                WHEN v_canonical_url IS NOT NULL
                 AND v_canonical_url <> canonical_url
                 AND NOT (v_canonical_url = ANY(alternate_urls))
                THEN array_append(alternate_urls, v_canonical_url)
                ELSE alternate_urls
            END,
            last_seen_at = now()
        WHERE id = v_existing_id;

        RETURN QUERY SELECT v_existing_id, 'l2_duplicate'::text;
        RETURN;
    END IF;

    -- 3. Insert new job (with race-safe ON CONFLICT)
    INSERT INTO jobs (
        source,
        external_id,
        canonical_url,
        canonical_url_hash,
        content_fingerprint,
        company_name,
        company_norm,
        title,
        city,
        work_mode,
        raw_location,
        sanitized_markdown,
        status,
        filter_reason,
        expires_at
    )
    VALUES (
        v_source,
        v_external_id,
        v_canonical_url,
        v_url_hash,
        v_fingerprint,
        v_company_name,
        v_company_norm,
        v_title,
        v_city,
        v_work_mode,
        v_raw_location,
        v_markdown,
        v_status,
        v_filter_reason,
        v_expires_at
    )
    ON CONFLICT (source, external_id) DO UPDATE
        SET last_seen_at = now()
    RETURNING id INTO v_existing_id;

    RETURN QUERY SELECT v_existing_id, 'inserted'::text;
END;
$$;

CREATE OR REPLACE FUNCTION jobscout_ttl_cleanup()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE jobs
    SET sanitized_markdown = NULL
    WHERE status IN ('filtered_out', 'dismissed_low_score', 'baseline_indexed')
      AND sanitized_markdown IS NOT NULL
      AND first_seen_at < now() - interval '30 days';

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

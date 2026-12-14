-- Register the packaged raw HTML and an illustrative Accident and Health (AH) product.
-- Run on the project database after 01_schema.sql. Re-running reuses the same rows.
BEGIN;
SET LOCAL search_path TO insurance_eda, public;
DO $snapshot$
DECLARE
    raw_asset_key CONSTANT text := 'risk_factors_type2_unstructured-original';
    source_url CONSTANT text := 'https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes';
    archive_path CONSTANT text := 'lake/raw/niddk/risk_factors_type2.html';
    captured_at CONSTANT timestamptz := '2026-11-18T08:59:29+00:00';
    snapshot_label CONSTANT text := 'html-20261118T085929Z';
    file_hash CONSTANT text := '88c563c51c19a676d9845deaf7f3bf86ebc4df8346dfa01a9681dc5aaf6cd6ba';
    file_size CONSTANT bigint := 50988;
    article_id bigint;
    registered_uri text;
    version_id bigint;
    educational_basis CONSTANT text := 'Illustrative product association for diabetes education in the AH portfolio.';
    health_product_id bigint;
BEGIN
    -- Concurrent runs of this example share the same source and product.
    PERFORM pg_advisory_xact_lock(hashtextextended('insurance_eda.niddk_product_example', 0));
    SELECT asset_id, source_uri INTO article_id, registered_uri
    FROM data_asset WHERE manifest_asset_key = raw_asset_key FOR UPDATE;
    IF FOUND AND registered_uri <> source_url THEN
        RAISE EXCEPTION 'Manifest asset % is registered to a different source URI', raw_asset_key;
    END IF;
    IF article_id IS NULL THEN
        -- An older catalog row may predate manifest keys. Adopt only an exact snapshot.
        BEGIN
            SELECT a.asset_id INTO STRICT article_id
            FROM data_asset a JOIN asset_version v USING (asset_id)
            WHERE a.manifest_asset_key IS NULL AND a.source_uri = source_url
              AND v.version_label = snapshot_label AND v.retrieved_at = captured_at
              AND v.storage_uri = archive_path AND v.media_type = 'text/html'
              AND v.sha256 = file_hash AND v.byte_size = file_size
            FOR UPDATE OF a;
            UPDATE data_asset SET manifest_asset_key = raw_asset_key WHERE asset_id = article_id;
        EXCEPTION
            WHEN TOO_MANY_ROWS THEN
                RAISE EXCEPTION 'Multiple unkeyed assets match the complete snapshot for %', raw_asset_key;
            WHEN NO_DATA_FOUND THEN
                INSERT INTO data_asset(manifest_asset_key, title, publisher, source_uri, license_terms,
                                       owner_team, classification, description)
                VALUES (raw_asset_key, 'NIDDK Risk Factors for Type 2 Diabetes',
                        'National Institute of Diabetes and Digestive and Kidney Diseases (NIDDK)', source_url,
                        'NIDDK general site copyright policy: acknowledge NIDDK; third-party graphics may have separate rights; no implied endorsement. https://www.niddk.nih.gov/copyright',
                        'Project data stewardship', 'PUBLIC',
                        'Last reviewed July 2022 as shown by source metadata; page snapshot retrieval time below')
                RETURNING asset_id INTO article_id;
        END;
    END IF;

    INSERT INTO asset_version(asset_id, version_label, retrieved_at, storage_uri, media_type, sha256,
                              byte_size, quality_status)
    VALUES (article_id, snapshot_label, captured_at, archive_path, 'text/html', file_hash, file_size, 'PASSED')
    ON CONFLICT (asset_id, version_label) DO NOTHING;
    -- Reuse only the exact packaged snapshot. A conflicting catalog entry aborts the transaction.
    SELECT asset_version_id INTO version_id FROM asset_version
    WHERE asset_id=article_id AND version_label=snapshot_label AND retrieved_at=captured_at
      AND storage_uri=archive_path AND media_type='text/html' AND sha256=file_hash AND byte_size=file_size;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Catalog version % conflicts with the packaged snapshot for %', snapshot_label, raw_asset_key;
    END IF;

    PERFORM record_asset_capture(raw_asset_key || '/' || snapshot_label, article_id, file_hash,
                                 captured_at, source_url);

    INSERT INTO product(line_of_business, description)
    VALUES ('AH', 'Accident and Health insurance')
    ON CONFLICT (line_of_business) DO NOTHING;
    SELECT product_id INTO STRICT health_product_id
    FROM product WHERE line_of_business = 'AH';
    INSERT INTO asset_business_link(asset_version_id, product_id, link_role, link_basis)
    SELECT version_id, health_product_id, 'EDUCATIONAL_CONTEXT',
           educational_basis
    WHERE NOT EXISTS (
        SELECT FROM asset_business_link
        WHERE asset_version_id=version_id AND product_id=health_product_id AND link_role='EDUCATIONAL_CONTEXT'
          AND link_basis=educational_basis
    );
END
$snapshot$;
COMMIT;

-- Read-only lookup. This SELECT can also be run on its own after registration.
SELECT a.title AS article, v.version_label AS file_version,
       v.retrieved_at AT TIME ZONE 'UTC' AS snapshot_utc,
       v.storage_uri AS archive_path, v.byte_size, v.sha256,
       p.line_of_business AS product_code, p.description AS insurance_product,
       'EDUCATIONAL_CONTEXT'::text AS link_role
FROM insurance_eda.data_asset AS a
JOIN insurance_eda.asset_version AS v USING (asset_id)
JOIN insurance_eda.product AS p ON p.line_of_business = 'AH'
WHERE a.manifest_asset_key = 'risk_factors_type2_unstructured-original'
  AND a.source_uri = 'https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes'
  AND v.version_label = 'html-20261118T085929Z'
  AND v.storage_uri = 'lake/raw/niddk/risk_factors_type2.html'
  AND v.sha256 = '88c563c51c19a676d9845deaf7f3bf86ebc4df8346dfa01a9681dc5aaf6cd6ba'
  AND EXISTS (
      SELECT FROM insurance_eda.asset_business_link AS l
      WHERE l.asset_version_id = v.asset_version_id AND l.product_id = p.product_id
        AND l.link_role = 'EDUCATIONAL_CONTEXT'
  );

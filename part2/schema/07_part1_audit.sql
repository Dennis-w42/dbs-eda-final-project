-- Executable relationship register, transcribed from the submitted Part I report, section 4.
-- Run on PostgreSQL 15 after 01_schema.sql. This transaction leaves all stored records intact.
-- Columns describe each Part I relationship using the physical table and column names.
-- R012/R013 target generated subtype keys. R091 targets the CLAIMANT-only participation key.
-- R132/R133/R134 map LifePolicyDetails, AHPolicyDetails and FlexAgreementDetails to
-- policy_extension rows of type LIFE, AH and FLEX. 04 exercises their exclusive, required detail.
-- R066/R070 minimum child counts are tested at commit in 04 and under concurrent changes in 06.
BEGIN;
SET LOCAL search_path TO insurance_eda, public;
CREATE TEMP TABLE part1_relationship (
    rule text PRIMARY KEY, child_table text, child_fk text, parent_table text, parent_key text,
    parent_optional boolean, at_most_one_child boolean, identifying boolean
) ON COMMIT DROP;
INSERT INTO part1_relationship VALUES
    ('R001', 'account', 'company_id', 'company', 'company_id', false, false, false),
    ('R002', 'account_alias', 'account_id', 'account', 'account_id', false, false, false),
    ('R003', 'account_relation', 'member_account_id', 'account', 'account_id', false, false, false),
    ('R004', 'account_relation', 'master_account_id', 'account', 'account_id', false, false, false),
    ('R005', 'account_billing', 'account_id', 'account', 'account_id', false, false, false),
    ('R006', 'account_billing', 'billing_account_id', 'billing_account', 'billing_account_id', false, false, false),
    ('R007', 'account_billing', 'product_id', 'product', 'product_id', true, false, false),
    ('R008', 'account_service', 'client_account_id', 'account', 'account_id', false, false, false),
    ('R009', 'account_service', 'provider_account_id', 'account', 'account_id', false, false, false),
    ('R010', 'account_admin_assignment', 'account_id', 'account', 'account_id', false, false, false),
    ('R011', 'account_admin_assignment', 'admin_id', 'account_admin', 'admin_id', false, false, false),
    ('R012', 'person', 'party_id', 'party', 'person_subtype_id', false, true, true),
    ('R013', 'organization', 'party_id', 'party', 'organization_subtype_id', false, true, true),
    ('R014', 'customer', 'party_id', 'person', 'party_id', false, true, true),
    ('R015', 'account_member', 'account_id', 'account', 'account_id', false, false, false),
    ('R016', 'account_member', 'person_id', 'person', 'party_id', false, false, false),
    ('R017', 'customer_relation', 'subject_person_id', 'person', 'party_id', false, false, false),
    ('R018', 'customer_relation', 'related_person_id', 'person', 'party_id', false, false, false),
    ('R019', 'customer_address', 'person_id', 'person', 'party_id', false, false, false),
    ('R020', 'customer_alias', 'person_id', 'person', 'party_id', false, false, false),
    ('R021', 'account_eligibility', 'account_id', 'account', 'account_id', false, false, false),
    ('R022', 'billing_eligibility', 'billing_account_id', 'billing_account', 'billing_account_id', false, false, false),
    ('R023', 'account_billing_admin', 'billing_account_id', 'billing_account', 'billing_account_id', false, false, false),
    ('R024', 'account_billing_admin', 'admin_id', 'account_admin', 'admin_id', false, false, false),
    ('R025', 'associate', 'person_id', 'person', 'party_id', false, true, false),
    ('R026', 'writing_number', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R027', 'writing_number', 'company_id', 'company', 'company_id', false, false, false),
    ('R028', 'license', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R029', 'license', 'agency_id', 'government_agency', 'agency_id', false, false, false),
    ('R030', 'license', 'product_id', 'product', 'product_id', false, false, false),
    ('R031', 'license_writing', 'license_id', 'license', 'license_id', false, false, false),
    ('R032', 'license_writing', 'writing_number_id', 'writing_number', 'writing_number_id', false, false, false),
    ('R033', 'manager_contract', 'writing_number_id', 'writing_number', 'writing_number_id', false, false, false),
    ('R034', 'manager_contract', 'parent_manager_contract_id', 'manager_contract', 'manager_contract_id', true, false, false),
    ('R035', 'account_associate', 'account_id', 'account', 'account_id', false, false, false),
    ('R036', 'account_associate', 'manager_contract_id', 'manager_contract', 'manager_contract_id', false, false, false),
    ('R037', 'service_event', 'account_associate_id', 'account_associate', 'account_associate_id', false, false, false),
    ('R038', 'associate_relation', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R039', 'associate_relation', 'related_associate_id', 'associate', 'associate_id', false, false, false),
    ('R040', 'commission_beneficiary', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R041', 'commission_beneficiary', 'party_id', 'party', 'party_id', false, false, false),
    ('R042', 'premium_sale', 'premium_id', 'contract_premium', 'premium_id', false, false, false),
    ('R043', 'premium_sale', 'selling_manager_contract_id', 'manager_contract', 'manager_contract_id', false, false, false),
    ('R044', 'commission_allocation', 'premium_id', 'contract_premium', 'premium_id', false, false, false),
    ('R045', 'commission_allocation', 'manager_contract_id', 'manager_contract', 'manager_contract_id', false, false, false),
    ('R046', 'geo_position', 'parent_position_id', 'geo_position', 'geo_position_id', true, false, false),
    ('R047', 'associate_geo_assignment', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R048', 'associate_geo_assignment', 'geo_position_id', 'geo_position', 'geo_position_id', false, false, false),
    ('R049', 'production_credit', 'source_assignment_id', 'associate_geo_assignment', 'geo_assignment_id', false, false, false),
    ('R050', 'production_credit', 'premium_sale_id', 'premium_sale', 'premium_sale_id', false, false, false),
    ('R051', 'production_credit', 'premium_id', 'contract_premium', 'premium_id', false, false, false),
    ('R052', 'production_credit', 'geo_position_id', 'geo_position', 'geo_position_id', false, false, false),
    ('R053', 'associate_dba', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R054', 'product_series', 'product_id', 'product', 'product_id', false, false, false),
    ('R055', 'series_guideline', 'series_id', 'product_series', 'series_id', false, false, false),
    ('R056', 'product_plan', 'series_id', 'product_series', 'series_id', false, false, false),
    ('R057', 'product_rider', 'plan_id', 'product_plan', 'plan_id', false, false, false),
    ('R058', 'plan_guideline', 'plan_id', 'product_plan', 'plan_id', false, false, false),
    ('R059', 'plan_guideline', 'rider_id', 'product_rider', 'rider_id', true, false, false),
    ('R060', 'account_product', 'account_id', 'account', 'account_id', false, false, false),
    ('R061', 'account_product', 'product_id', 'product', 'product_id', false, false, false),
    ('R062', 'contract', 'plan_id', 'product_plan', 'plan_id', false, false, false),
    ('R063', 'contract', 'account_id', 'account', 'account_id', true, false, false),
    ('R064', 'contract_party_role', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R065', 'contract_party_role', 'party_id', 'party', 'party_id', false, false, false),
    ('R066', 'contract_benefit', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R067', 'contract_benefit', 'rider_id', 'product_rider', 'rider_id', true, false, false),
    ('R068', 'benefit_person', 'benefit_id', 'contract_benefit', 'benefit_id', false, false, false),
    ('R069', 'benefit_person', 'person_id', 'person', 'party_id', false, false, false),
    ('R070', 'contract_premium', 'benefit_id', 'contract_benefit', 'benefit_id', false, false, false),
    ('R071', 'underwriting', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R072', 'underwriting_document', 'underwriting_id', 'underwriting', 'underwriting_id', false, false, false),
    ('R073', 'invoice', 'billing_account_id', 'billing_account', 'billing_account_id', false, false, false),
    ('R074', 'invoice_detail', 'invoice_id', 'invoice', 'invoice_id', false, false, false),
    ('R075', 'invoice_detail', 'premium_id', 'contract_premium', 'premium_id', true, false, false),
    ('R076', 'invoice_detail', 'account_billing_id', 'account_billing', 'account_billing_id', true, false, false),
    ('R077', 'remittance', 'institution_id', 'financial_institution', 'institution_id', false, false, false),
    ('R078', 'remittance', 'payer_party_id', 'party', 'party_id', true, false, false),
    ('R079', 'remittance_account', 'remittance_id', 'remittance', 'remittance_id', false, false, false),
    ('R080', 'remittance_account', 'billing_account_id', 'billing_account', 'billing_account_id', false, false, false),
    ('R081', 'remittance_contract', 'remittance_id', 'remittance', 'remittance_id', false, false, false),
    ('R082', 'remittance_contract', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R083', 'remittance_application', 'remittance_id', 'remittance', 'remittance_id', false, false, false),
    ('R084', 'remittance_application', 'invoice_detail_id', 'invoice_detail', 'invoice_detail_id', false, false, false),
    ('R085', 'claim', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R086', 'claim_benefit', 'claim_id', 'claim', 'claim_id', false, false, false),
    ('R087', 'claim_benefit', 'benefit_id', 'contract_benefit', 'benefit_id', false, false, false),
    ('R088', 'claim_participant', 'claim_id', 'claim', 'claim_id', false, false, false),
    ('R089', 'claim_participant', 'person_id', 'person', 'party_id', false, false, false),
    ('R090', 'claimant_participant', 'claim_id', 'claim', 'claim_id', false, false, false),
    ('R091', 'claimant_participant', 'claimant_id', 'claim_participant', 'claimant_endpoint_id', false, false, false),
    ('R092', 'claimant_participant', 'participant_id', 'claim_participant', 'participant_id', false, false, false),
    ('R093', 'claim_event', 'claim_id', 'claim', 'claim_id', false, false, false),
    ('R094', 'claim_document', 'claim_id', 'claim', 'claim_id', false, false, false),
    ('R095', 'claim_note', 'claim_id', 'claim', 'claim_id', false, false, false),
    ('R096', 'coordinator_assignment', 'geo_position_id', 'geo_position', 'geo_position_id', false, false, false),
    ('R097', 'coordinator_assignment', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R098', 'contest_criteria', 'contest_id', 'contest', 'contest_id', false, false, false),
    ('R099', 'contest_entry', 'contest_id', 'contest', 'contest_id', false, false, false),
    ('R100', 'contest_entry', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R101', 'contest_geography', 'contest_id', 'contest', 'contest_id', false, false, false),
    ('R102', 'contest_geography', 'geo_position_id', 'geo_position', 'geo_position_id', false, false, false),
    ('R103', 'prospect', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R104', 'prospect', 'account_id', 'account', 'account_id', true, false, false),
    ('R105', 'prospect_item', 'prospect_id', 'prospect', 'prospect_id', false, false, false),
    ('R106', 'pay_advance', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R107', 'contract_advance', 'advance_id', 'pay_advance', 'advance_id', false, false, false),
    ('R108', 'contract_advance', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R109', 'plan_agency', 'agency_id', 'government_agency', 'agency_id', false, false, true),
    ('R110', 'plan_agency', 'plan_id', 'product_plan', 'plan_id', false, false, true),
    ('R111', 'customer_document', 'person_id', 'person', 'party_id', false, false, false),
    ('R112', 'legacy_policy_account', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R113', 'legacy_policy_account', 'account_id', 'account', 'account_id', false, false, false),
    ('R114', 'associate_material', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R115', 'rate_tier', 'series_id', 'product_series', 'series_id', false, false, false),
    ('R116', 'renewal_qualifier', 'series_id', 'product_series', 'series_id', false, false, false),
    ('R117', 'benefit_financial', 'benefit_id', 'contract_benefit', 'benefit_id', false, false, false),
    ('R118', 'policy_event', 'contract_id', 'contract', 'contract_id', false, false, false),
    ('R119', 'invoice_activity', 'invoice_detail_id', 'invoice_detail', 'invoice_detail_id', false, false, false),
    ('R120', 'county', 'state_code', 'state', 'state_code', false, false, false),
    ('R121', 'postal_area', 'county_id', 'county', 'county_id', false, false, false),
    ('R122', 'geo_position_postal_area', 'postal_area_id', 'postal_area', 'postal_area_id', false, false, false),
    ('R123', 'geo_position_postal_area', 'geo_position_id', 'geo_position', 'geo_position_id', false, false, false),
    ('R124', 'billing_geography', 'postal_area_id', 'postal_area', 'postal_area_id', false, false, false),
    ('R125', 'billing_geography', 'billing_account_id', 'billing_account', 'billing_account_id', false, false, false),
    ('R126', 'employee', 'person_id', 'person', 'party_id', false, true, false),
    ('R127', 'employee_position', 'employee_id', 'employee', 'employee_id', false, false, false),
    ('R128', 'employee_position', 'geo_position_id', 'geo_position', 'geo_position_id', false, false, false),
    ('R129', 'coordinator_assistant', 'coordinator_id', 'coordinator_assignment', 'coordinator_id', false, false, false),
    ('R130', 'commission_beneficiary_payment', 'beneficiary_id', 'commission_beneficiary', 'beneficiary_id', false, false, false),
    ('R131', 'commission_beneficiary_payment', 'commission_allocation_id', 'commission_allocation', 'commission_allocation_id', false, false, false),
    ('R132', 'policy_extension', 'contract_id', 'contract', 'contract_id', false, true, true),
    ('R133', 'policy_extension', 'contract_id', 'contract', 'contract_id', false, true, true),
    ('R134', 'policy_extension', 'contract_id', 'contract', 'contract_id', false, true, true),
    ('R135', 'associate_phone', 'associate_id', 'associate', 'associate_id', false, false, false),
    ('R136', 'associate_phone', 'phone_type', 'phone_type', 'phone_type', false, false, false),
    ('R137', 'associate_material', 'material_id', 'material', 'material_id', false, false, false),
    ('R138', 'agency_definition', 'agency_id', 'government_agency', 'agency_id', false, false, false),
    ('R139', 'manager_contract', 'level_code', 'reporting_level', 'level_code', false, false, false),
    ('R140', 'employee_position', 'level_code', 'reporting_level', 'level_code', false, false, false),
    ('R141', 'coordinator_assignment', 'level_code', 'reporting_level', 'level_code', false, false, false),
    ('R142', 'writing_number', 'dba_id', 'associate_dba', 'dba_id', true, false, false),
    ('R143', 'coordinator_assistant', 'assistant_person_id', 'person', 'party_id', false, false, false),
    ('R144', 'invoice', 'recipient_person_id', 'person', 'party_id', true, false, false),
    ('R145', 'contract', 'individual_company_id', 'company', 'company_id', true, false, false),
    ('R146', 'geo_position', 'state_code', 'state', 'state_code', true, false, false),
    ('R147', 'billing_geography', 'geo_position_id', 'geo_position', 'geo_position_id', true, false, false);

DO $relationships$
DECLARE
    rule_row record;
    child_rel regclass;
    fk_num smallint;
    pk_num smallint;
    mandatory boolean;
BEGIN
    IF (SELECT count(*) FROM part1_relationship) <> 147 OR EXISTS (
        SELECT 'R'||lpad(n::text,3,'0') FROM generate_series(1,147) AS n
        EXCEPT SELECT rule FROM part1_relationship
    ) THEN
        RAISE EXCEPTION 'The Part I register contains 147 relationships';
    END IF;
    FOR rule_row IN SELECT * FROM part1_relationship ORDER BY rule LOOP
        child_rel := to_regclass(format('insurance_eda.%I', rule_row.child_table));
        SELECT attnum, attnotnull INTO fk_num, mandatory FROM pg_attribute
        WHERE attrelid=child_rel AND attname=rule_row.child_fk AND NOT attisdropped;
        SELECT attnum INTO pk_num FROM pg_attribute
        WHERE attrelid=to_regclass(format('insurance_eda.%I',rule_row.parent_table))
          AND attname=rule_row.parent_key AND NOT attisdropped;
        IF mandatory IS DISTINCT FROM (NOT rule_row.parent_optional) OR NOT EXISTS (
            SELECT FROM pg_constraint k CROSS JOIN LATERAL unnest(k.conkey,k.confkey) AS pair(fk,pk)
            WHERE k.contype='f' AND k.convalidated AND k.conrelid=child_rel
              AND k.confrelid=to_regclass(format('insurance_eda.%I',rule_row.parent_table))
              AND pair.fk=fk_num AND pair.pk=pk_num
        ) THEN RAISE EXCEPTION '%: invalid FK or nullability for %.% -> %.%', rule_row.rule,
            rule_row.child_table,rule_row.child_fk,rule_row.parent_table,rule_row.parent_key; END IF;
        IF rule_row.at_most_one_child AND NOT EXISTS (
            SELECT FROM pg_index i WHERE i.indrelid=child_rel AND i.indisunique AND i.indisvalid
              AND i.indnkeyatts=1 AND i.indkey[0]=fk_num AND i.indpred IS NULL
        ) THEN RAISE EXCEPTION '%: child foreign key must be unique',rule_row.rule; END IF;
        IF rule_row.identifying AND NOT EXISTS (
            SELECT FROM pg_constraint k WHERE k.conrelid=child_rel AND k.contype='p'
              AND fk_num=ANY(k.conkey)
        ) THEN RAISE EXCEPTION '%: identifying FK must participate in child PK',rule_row.rule; END IF;
    END LOOP;
    RAISE NOTICE 'PASS: all 147 Part I relationships have the expected endpoints, FK nullability and identifying/one-child keys';
END $relationships$;

-- Isolate each stored PostgreSQL date CHECK from unrelated business prerequisites.
-- The probe copies the two source column definitions and actual CHECK expressions.
-- 04 also attempts writes against real business rows, with their FKs and triggers active.
CREATE TEMP TABLE part1_period (
    tbl text PRIMARY KEY, first_col text, last_col text, start_optional boolean, end_optional boolean
) ON COMMIT DROP;
INSERT INTO part1_period VALUES
    ('account_relation','start_date','end_date',false,true),
    ('account_billing','start_date','end_date',false,true),
    ('account_service','start_date','end_date',false,true),
    ('account_admin_assignment','start_date','end_date',false,true),
    ('customer','start_date','end_date',true,true),
    ('account_member','start_date','end_date',false,true),
    ('customer_relation','start_date','end_date',false,true),
    ('customer_address','start_date','end_date',false,true),
    ('account_eligibility','start_date','end_date',false,true),
    ('billing_eligibility','start_date','end_date',false,true),
    ('account_billing_admin','start_date','end_date',false,true),
    ('license','start_date','end_date',false,true),
    ('license_writing','start_date','end_date',false,true),
    ('manager_contract','effective_start','effective_end',false,true),
    ('account_associate','start_date','end_date',false,true),
    ('associate_relation','start_date','end_date',false,true),
    ('commission_beneficiary','start_date','end_date',false,true),
    ('premium_sale','start_date','end_date',false,true),
    ('geo_position','start_date','end_date',false,true),
    ('associate_geo_assignment','start_date','end_date',false,true),
    ('associate_dba','start_date','end_date',false,true),
    ('account_product','start_date','end_date',false,true),
    ('contract','start_date','end_date',false,true),
    ('contract_party_role','start_date','end_date',false,true),
    ('contract_benefit','start_date','end_date',false,true),
    ('benefit_person','start_date','end_date',false,true),
    ('coordinator_assignment','start_date','end_date',false,true),
    ('contest','start_date','end_date',false,true),
    ('rate_tier','start_date','end_date',false,true),
    ('renewal_qualifier','start_date','end_date',false,true),
    ('billing_geography','start_date','end_date',false,true),
    ('geo_position_postal_area','start_date','end_date',false,true),
    ('employee_position','start_date','end_date',false,true),
    ('coordinator_assistant','start_date','end_date',false,true),
    ('commission_allocation','period_start','period_end',false,false),
    ('production_credit','period_start','period_end',false,false);

DO $periods$
DECLARE
    p record;
    rule_def record;
    candidate record;
    tab regclass;
    a record;
    b record;
    accepted boolean;
BEGIN
    IF (SELECT count(*) FROM part1_period) <> 36 OR EXISTS (
        SELECT t.relname, lhs.attname, rhs.attname
        FROM pg_class t JOIN pg_attribute lhs ON lhs.attrelid=t.oid
        JOIN pg_attribute rhs ON rhs.attrelid=t.oid
        WHERE t.relnamespace='insurance_eda'::regnamespace AND t.relkind='r'
          AND (lhs.attname,rhs.attname) IN (('start_date','end_date'),('effective_start','effective_end'),
                                          ('period_start','period_end'))
          AND t.relname <> 'population_observation'
        EXCEPT SELECT tbl,first_col,last_col FROM part1_period
    ) THEN RAISE EXCEPTION 'Business interval inventory differs from the Part I audit list'; END IF;
    FOR p IN SELECT * FROM part1_period ORDER BY tbl LOOP
        tab := to_regclass(format('insurance_eda.%I',p.tbl));
        SELECT attnum,attnotnull,atttypid INTO a FROM pg_attribute WHERE attrelid=tab AND attname=p.first_col;
        SELECT attnum,attnotnull,atttypid INTO b FROM pg_attribute WHERE attrelid=tab AND attname=p.last_col;
        IF a.atttypid IS DISTINCT FROM 'date'::regtype OR b.atttypid IS DISTINCT FROM 'date'::regtype
           OR a.attnotnull IS DISTINCT FROM (NOT p.start_optional)
           OR b.attnotnull IS DISTINCT FROM (NOT p.end_optional) THEN
            RAISE EXCEPTION 'Unexpected date fields for %',p.tbl;
        END IF;
        EXECUTE format('CREATE TEMP TABLE interval_probe (%I date %s, %I date %s) ON COMMIT DROP',
            p.first_col, CASE WHEN a.attnotnull THEN 'NOT NULL' ELSE '' END,
            p.last_col, CASE WHEN b.attnotnull THEN 'NOT NULL' ELSE '' END);
        FOR rule_def IN
            SELECT pg_get_constraintdef(oid) AS ddl FROM pg_constraint
            WHERE conrelid=tab AND contype='c' AND convalidated AND conkey <@ ARRAY[a.attnum,b.attnum]
        LOOP
            EXECUTE 'ALTER TABLE pg_temp.interval_probe ADD ' || rule_def.ddl;
        END LOOP;
        FOR candidate IN SELECT * FROM (VALUES
            (DATE '2026-01-01', DATE '2026-01-02', true),
            (DATE '2026-01-01', DATE '2026-01-01', false),
            (DATE '2026-01-02', DATE '2026-01-01', false),
            (DATE '2026-01-01', NULL::date, p.end_optional),
            (NULL::date, DATE '2026-01-02', false),
            (NULL::date, NULL::date, p.start_optional AND p.end_optional)
        ) AS cases(lo,hi,allowed) LOOP
            accepted := true;
            BEGIN
                EXECUTE 'INSERT INTO pg_temp.interval_probe VALUES ($1,$2)' USING candidate.lo,candidate.hi;
            EXCEPTION WHEN check_violation OR not_null_violation THEN accepted := false;
            END;
            IF accepted <> candidate.allowed THEN
                RAISE EXCEPTION 'Unexpected date result on % for [%, %)',p.tbl,candidate.lo,candidate.hi;
            END IF;
        END LOOP;
        DROP TABLE pg_temp.interval_probe;
    END LOOP;
    RAISE NOTICE 'PASS: six date boundary cases on each of % Part I business intervals', (SELECT count(*) FROM part1_period);
END $periods$;
ROLLBACK;

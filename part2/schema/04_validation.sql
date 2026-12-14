-- PostgreSQL 15 functional and negative tests. No external or real person data.
-- Run after 01_schema.sql. All test records are rolled back.
BEGIN;
SET search_path TO insurance_eda, public;
INSERT INTO company(company_id,name,company_code,legacy_code) VALUES (90001,'Demo Company','CO1','DEMO');
INSERT INTO party(party_id,party_type) VALUES (90001,'PERSON'),(90002,'ORGANIZATION');
INSERT INTO person(party_id,name) VALUES (90001,'Illustrative Person');
INSERT INTO organization(party_id,legal_name) VALUES (90002,'Illustrative Trust');
INSERT INTO account(account_id,company_id,account_name) VALUES (90001,90001,'Example Account'),(90002,90001,'Other Account');
INSERT INTO account_member(membership_id,account_id,person_id,start_date,end_date) VALUES
 (90001,90001,90001,'2022-01-01','2023-01-01'),
 (90002,90002,90001,'2022-07-01',NULL),
 (90003,90001,90001,'2024-01-01',NULL);
INSERT INTO product(product_id,line_of_business) VALUES (90001,'Example Health');
INSERT INTO product_series(series_id,product_id,series_name) VALUES (90001,90001,'Example Series');
INSERT INTO product_plan(plan_id,series_id,plan_name,plan_code) VALUES
 (90001,90001,'Plan A','A'),(90002,90001,'Plan B','B');
INSERT INTO product_rider(rider_id,plan_id,rider_name) VALUES (90001,90001,'Rider A');
INSERT INTO contract(start_date, contract_id,contract_number,plan_id,account_id) VALUES
 ('2016-01-01',90001,'EXAMPLE-1',90001,90001),('2016-01-01',90002,'EXAMPLE-2',90002,NULL);
INSERT INTO policy_extension(contract_id,policy_type) VALUES (90001,'AH'),(90002,'LIFE');
INSERT INTO contract_party_role(contract_party_role_id,contract_id,party_id,role,start_date) VALUES
 (90001,90001,90001,'OWNER','2022-01-01'),(90002,90001,90002,'PAYER','2022-01-01');
INSERT INTO contract_benefit(start_date, benefit_id,contract_id,plan_id,rider_id,benefit_type) VALUES
 ('2016-01-01',90001,90001,90001,90001,'RIDER'),('2016-01-01',90002,90002,90002,NULL,'BASE');
INSERT INTO contract_premium(premium_id,benefit_id,amount) VALUES (90001,90001,80),(90002,90002,45);
INSERT INTO benefit_person(benefit_person_id,benefit_id,person_id,role,start_date) VALUES (90001,90001,90001,'COVERED','2022-01-01');
INSERT INTO claim(claim_id,contract_id,claim_number) VALUES (90001,90001,'EXAMPLE-CLAIM');
INSERT INTO claim_benefit(claim_benefit_id,claim_id,benefit_id,contract_id) VALUES (90001,90001,90001,90001);
INSERT INTO data_asset(asset_id,title,publisher,source_uri,owner_team,classification) VALUES
 (90001,'Example survey aggregate','Example agency','https://example.org/survey','Demo Data Office','PUBLIC');
INSERT INTO asset_version(asset_version_id,asset_id,version_label,retrieved_at,storage_uri,media_type,sha256,quality_status) VALUES
 (90001,90001,'v1','2026-01-01T00:00:00Z','lake://demo/public/v1.csv','text/csv',repeat('a',64),'PASSED');
INSERT INTO asset_business_link(link_id,asset_version_id,product_id,link_role,link_basis) VALUES (90001,90001,90001,'CONTEXT','Reviewed aggregate evidence');
INSERT INTO measure_definition(measure_id,measure_name,unit,definition,definition_version) VALUES (90001,'Example prevalence','percent','Population-level sample measure','v1');
INSERT INTO population_observation(observation_id,asset_version_id,measure_id,geo_level,geo_code,period_start,period_end,value,stratum_key)
 VALUES (90001,90001,90001,'NATIONAL','US','2023-01-01','2023-12-31',5.5,'ALL');
DO $$
DECLARE failed_as_expected boolean;
BEGIN
  IF (SELECT count(*) FROM account_member WHERE person_id=90001) <> 3 THEN RAISE EXCEPTION 'history or concurrent membership failed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM contract_party_role r JOIN organization o ON o.party_id=r.party_id WHERE r.contract_id=90001 AND r.role='PAYER') THEN RAISE EXCEPTION 'organization payer failed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM population_observation o JOIN asset_version v USING(asset_version_id) JOIN data_asset a USING(asset_id) WHERE o.observation_id=90001 AND a.classification='PUBLIC') THEN RAISE EXCEPTION 'aggregate provenance failed'; END IF;
  failed_as_expected := false;
  BEGIN
    INSERT INTO contract_benefit(start_date, benefit_id,contract_id,plan_id,rider_id,benefit_type) VALUES ('2016-01-01',90003,90002,90002,90001,'BAD RIDER');
  EXCEPTION WHEN foreign_key_violation THEN failed_as_expected := true; END;
  IF NOT failed_as_expected THEN RAISE EXCEPTION 'wrong-plan rider accepted'; END IF;
  failed_as_expected := false;
  BEGIN
    INSERT INTO claim_benefit(claim_benefit_id,claim_id,benefit_id,contract_id) VALUES (90002,90001,90002,90001);
  EXCEPTION WHEN foreign_key_violation THEN failed_as_expected := true; END;
  IF NOT failed_as_expected THEN RAISE EXCEPTION 'benefit from a different contract accepted'; END IF;
  failed_as_expected := false;
  BEGIN
    INSERT INTO account_member(account_id,person_id,start_date,end_date) VALUES (90001,90001,'2024-12-01','2024-01-01');
  EXCEPTION WHEN check_violation THEN failed_as_expected := true; END;
  IF NOT failed_as_expected THEN RAISE EXCEPTION 'invalid date order accepted'; END IF;
  failed_as_expected := false;
  BEGIN
    INSERT INTO asset_business_link(asset_version_id,link_role,link_basis) VALUES (90001,'BAD','no reference');
  EXCEPTION WHEN check_violation THEN failed_as_expected := true; END;
  IF NOT failed_as_expected THEN RAISE EXCEPTION 'unbound asset link accepted'; END IF;
  failed_as_expected := false;
  BEGIN
    INSERT INTO population_observation(asset_version_id,measure_id,geo_level,geo_code,period_start,period_end,value,stratum_key)
      VALUES (90001,90001,'NATIONAL','US','2023-01-01','2023-12-31',9.9,'ALL');
  EXCEPTION WHEN unique_violation THEN failed_as_expected := true; END;
  IF NOT failed_as_expected THEN RAISE EXCEPTION 'duplicate observation grain accepted'; END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='insurance_eda' AND table_name IN ('asset_business_link','population_observation') AND column_name IN ('person_id','party_id','contract_id','claim_id','account_id','seqn')) THEN RAISE EXCEPTION 'prohibited direct individual link'; END IF;
  RAISE NOTICE 'PASS: valid relationships, provenance, and five negative checks';
END $$;

-- Expect the precise SQLSTATE and, for core business rules, the named constraint.
CREATE FUNCTION pg_temp.expect_failure(label text, statement text, wanted_state text,
                                       wanted_constraint text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    actual_constraint text;
BEGIN
    BEGIN
        EXECUTE statement;
        SET CONSTRAINTS ALL IMMEDIATE;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_constraint = CONSTRAINT_NAME;
        IF SQLSTATE <> wanted_state OR
           (wanted_constraint IS NOT NULL AND actual_constraint IS DISTINCT FROM wanted_constraint) THEN
            RAISE EXCEPTION '%: expected % (%), received % (%) – %',
                label, wanted_state, wanted_constraint, SQLSTATE, actual_constraint, SQLERRM;
        END IF;
        RETURN;
    END;
    RAISE EXCEPTION '%: invalid operation unexpectedly succeeded', label;
END $$;

-- A2: three products, two employee groups, and three shared billing destinations.
INSERT INTO product(line_of_business) VALUES ('FSA'),('LIFE'),('AH')
ON CONFLICT (line_of_business) DO NOTHING;
CREATE FUNCTION pg_temp.fixture_product(code text) RETURNS bigint
LANGUAGE sql STABLE AS $$ SELECT product_id FROM product WHERE line_of_business=code $$;
INSERT INTO billing_account(billing_account_id,billing_name,billing_address) VALUES
 (91201,'FSA billing','PO Box 101'),(91202,'Life billing','PO Box 102'),(91203,'AH billing','PO Box 103');
INSERT INTO account_billing(account_id,billing_account_id,product_id,employee_group,start_date)
SELECT 90001, dest, p.product_id, emp, DATE '2017-01-01'
FROM (VALUES ('FSA',91201),('LIFE',91202),('AH',91203)) AS routes(code,dest)
JOIN product p ON p.line_of_business=routes.code
CROSS JOIN (VALUES ('SALARIED'),('HOURLY')) AS groups(emp);
INSERT INTO account_billing(account_id,billing_account_id,product_id,employee_group,start_date)
VALUES (90002,91201,NULL,'ALL','2017-01-01');
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM (
            SELECT p.line_of_business AS product, count(*) AS routes,
                   count(DISTINCT a.employee_group) AS groups, min(b.billing_address) AS address,
                   count(DISTINCT b.billing_account_id) AS destinations
            FROM account_billing a JOIN product p USING (product_id)
            JOIN billing_account b USING (billing_account_id)
            WHERE a.account_id = 90001 GROUP BY p.line_of_business
        ) AS actual FULL JOIN (VALUES ('FSA','PO Box 101'),('LIFE','PO Box 102'),('AH','PO Box 103'))
          AS expected(product,address) USING (product)
        WHERE actual.routes IS DISTINCT FROM 2 OR actual.groups IS DISTINCT FROM 2
           OR actual.destinations IS DISTINCT FROM 1 OR actual.address IS DISTINCT FROM expected.address
    ) THEN RAISE EXCEPTION 'A2 routing matrix does not match Part I'; END IF;
END $$;
SELECT pg_temp.expect_failure('A2 unknown product',
    $$UPDATE account_billing SET product_id=-7 WHERE account_id=90002$$,'23503');
SELECT pg_temp.expect_failure('A2 duplicate generic configuration',
    $$INSERT INTO account_billing(account_id,billing_account_id,employee_group,start_date)
      VALUES (90002,91201,'ALL','2017-01-01')$$,'23505');

-- A14: company scopes the normalized name and full-location key.
INSERT INTO company(company_id,name,company_code,legacy_code) VALUES (91302,'Second company','CO2','DEMO');
INSERT INTO account(account_id,company_id,account_name,account_name2,location_address1,
                    location_address2,location_city,location_state,location_zip) VALUES
 (91301,90001,'XYZ',NULL,'123 Main St',NULL,'Albany','NY','01234'),
 (91302,91302,'XYZ',NULL,'123 Main St',NULL,'Albany','NY','01234'),
 (91303,90001,'XYZ',NULL,'123 Main St','Suite 2','Albany','NY','01234'),
 (91304,90001,'XYZ','Benefits','123 Main St',NULL,'Albany','NY','01234'),
 (91305,90001,'XYZ',NULL,'123 Main St',NULL,'Albany','NY','1234');
SELECT pg_temp.expect_failure('A14 case, boundary whitespace and optional lines',
    $$INSERT INTO account(company_id,account_name,account_name2,location_address1,location_address2,
                          location_city,location_state,location_zip)
      VALUES (90001,E'\txyz  ','  ',' 123 MAIN ST ','',E'ALBANY\t',' ny ','01234')$$,
    '23505','account_company_identity');
SELECT pg_temp.expect_failure('A14 update into existing identity',
    $$UPDATE account SET location_address2='' WHERE account_id=91303$$,'23505','account_company_identity');

-- Memberships: open ends, adjacency and returning to an employer are permitted.
INSERT INTO account_member(account_id,person_id,start_date,end_date)
VALUES (90001,90001,'2023-01-01','2024-01-01');
SELECT pg_temp.expect_failure('Membership requires a start',
    $$INSERT INTO account_member(account_id,person_id) VALUES (90001,90001)$$,'23502');
SELECT pg_temp.expect_failure('Membership rejects an empty interval',
    $$INSERT INTO account_member(account_id,person_id,start_date,end_date)
      VALUES (90001,90001,'2023-02-01','2023-02-01')$$,'23514');
SELECT pg_temp.expect_failure('Same employer overlapping closed interval',
    $$INSERT INTO account_member(account_id,person_id,start_date,end_date)
      VALUES (90001,90001,'2022-12-10','2023-01-12')$$,'23P01','membership_no_overlap');
SELECT pg_temp.expect_failure('Same employer overlapping open interval',
    $$INSERT INTO account_member(account_id,person_id,start_date)
      VALUES (90001,90001,'2025-01-01')$$,'23P01','membership_no_overlap');
SELECT pg_temp.expect_failure('Changing an old interval creates an overlap',
    $$UPDATE account_member SET end_date='2023-02-01' WHERE membership_id=90001$$,
    '23P01','membership_no_overlap');

INSERT INTO account_member(membership_id,account_id,person_id,start_date,end_date)
VALUES (91401,91301,90001,(CURRENT_DATE - INTERVAL '15 months')::date,CURRENT_DATE-1),
       (91402,91302,90001,DATE '2000-01-01',DATE '2001-01-01');
SELECT pg_temp.expect_failure('Recent closed history cannot be purged',
    $$DELETE FROM account_member WHERE membership_id=91401$$,'23514','membership_retention');
SELECT pg_temp.expect_failure('Recent history cannot be backdated to evade retention',
    $$UPDATE account_member SET end_date=(CURRENT_DATE-INTERVAL '14 months')::date
      WHERE membership_id=91401$$,'23514','membership_retention');
SELECT pg_temp.expect_failure('Active employment cannot be purged',
    $$DELETE FROM account_member WHERE membership_id=90003$$,'23514','membership_retention');
SELECT pg_temp.expect_failure('TRUNCATE preserves protected episodes',
    $$TRUNCATE account_member$$,'23514','membership_retention');
DELETE FROM account_member WHERE membership_id=91402;
-- Test both sides of the calendar-month boundary, including shorter months.
DO $$
DECLARE
    last_purgeable date;
BEGIN
    SELECT max(d::date) INTO last_purgeable
    FROM generate_series((CURRENT_DATE - INTERVAL '13 months')::date - 4,
                         (CURRENT_DATE - INTERVAL '13 months')::date + 4, INTERVAL '1 day') AS days(d)
    WHERE d::date + INTERVAL '13 months' <= CURRENT_DATE;
    INSERT INTO account_member(membership_id,account_id,person_id,start_date,end_date)
    VALUES (91403,91302,90001,last_purgeable-10,last_purgeable),
           (91404,91304,90001,last_purgeable-10,last_purgeable+1);
    DELETE FROM account_member WHERE membership_id=91403;
    IF NOT FOUND THEN RAISE EXCEPTION 'Expired history should permit deletion'; END IF;
    PERFORM pg_temp.expect_failure('First date still under retention',
        'DELETE FROM account_member WHERE membership_id=91404','23514','membership_retention');
END $$;
SELECT pg_temp.expect_failure('Open episode cannot be transferred to a different employer',
    $$UPDATE account_member SET account_id=91304 WHERE membership_id=90003$$,'23514','membership_retention');
INSERT INTO account_member(membership_id,account_id,person_id,start_date)
VALUES (91405,91305,90001,CURRENT_DATE-10);
UPDATE account_member SET end_date=CURRENT_DATE WHERE membership_id=91405;
INSERT INTO account_member(account_id,person_id,start_date) VALUES (91305,90001,CURRENT_DATE);

-- S6: the seller's contractual upline and geographic assignments are independent.
INSERT INTO party(party_id,party_type) VALUES (92002,'PERSON'),(92003,'PERSON');
INSERT INTO person(party_id,name) VALUES (92002,'Upline manager'),(92003,'Other seller');
INSERT INTO associate(associate_id,person_id) VALUES (92001,90001),(92002,92002),(92003,92003);
INSERT INTO writing_number(writing_number_id,associate_id,company_id,number)
VALUES (92001,92001,90001,'WR-1'),(92002,92002,90001,'WR-2'),(92003,92003,90001,'WR-3');
INSERT INTO reporting_level(level_code,level_name,level_abbreviation) VALUES ('FIELD','Field reporting','FLD');
INSERT INTO manager_contract(level_code, manager_contract_id,writing_number_id,sit_code,parent_manager_contract_id,effective_start)
VALUES ('FIELD',92002,92002,'0',NULL,'2016-01-01'),('FIELD',92001,92001,'A',92002,'2016-01-01'),
       ('FIELD',92003,92003,'0',NULL,'2016-01-01');
INSERT INTO government_agency(agency_id,name,jurisdiction) VALUES (98000,'Fixture regulator','GA');
INSERT INTO license(license_id,associate_id,agency_id,product_id,issuing_state,license_no,start_date,end_date)
VALUES (98001,92001,98000,90001,'GA','SALE-1','2016-01-01','2021-01-01'),
       (98003,92003,98000,90001,'GA','SALE-3','2016-01-01','2021-01-01');
INSERT INTO license_writing(license_writing_id,license_id,writing_number_id,start_date,end_date)
VALUES (98101,98001,92001,'2017-01-01','2020-01-01'),(98103,98003,92003,'2017-01-01','2020-01-01');
INSERT INTO contract_premium(premium_id,benefit_id,amount) VALUES (92101,90001,100),(92102,90001,150);
INSERT INTO premium_sale(premium_sale_id,premium_id,selling_manager_contract_id,license_writing_id,sale_state,start_date,end_date)
VALUES (92201,92101,92001,98101,'GA','2017-01-01','2018-01-01'),(92202,92102,92003,98103,'GA','2017-01-01',NULL);
INSERT INTO commission_allocation(premium_id,manager_contract_id,amount,rate,period_start,period_end)
VALUES (92101,92001,20,.20,'2017-01-01','2017-02-01'),(92101,92002,10,.10,'2017-01-01','2017-02-01');
INSERT INTO geo_position(geo_position_id,position_type,parent_position_id,name,start_date) VALUES
 (92301,'STATE',NULL,'Georgia','2016-01-01'),(92302,'REGION',92301,'Metro','2016-01-01'),
 (92303,'DISTRICT',92302,'North','2016-01-01'),(92304,'DISTRICT',92302,'South','2016-01-01'),
 (92305,'STATE',NULL,'Alabama','2016-01-01');
INSERT INTO associate_geo_assignment(geo_assignment_id,associate_id,geo_position_id,start_date,end_date) VALUES
 (92401,92001,92303,'2016-01-01','2018-01-01'),(92402,92001,92304,'2016-01-01',NULL),
 (92403,92003,92303,'2016-01-01',NULL);
INSERT INTO production_credit(production_credit_id,premium_id,premium_sale_id,source_assignment_id,
                              geo_position_id,percentage,period_start,period_end) VALUES
 (92501,92101,92201,92401,92303,60,'2017-01-01','2017-02-01'),
 (92502,92101,92201,92402,92304,40,'2017-01-01','2017-02-01'),
 (92503,92101,92201,92401,92302,100,'2017-01-01','2017-02-01'),
 (92504,92101,92201,92401,92301,100,'2017-01-01','2017-02-01');
SET CONSTRAINTS ALL IMMEDIATE;
DO $$
BEGIN
    IF (SELECT sum(amount) FROM commission_allocation WHERE premium_id=92101) <> 30 OR
       (SELECT count(DISTINCT g.position_type) FROM production_credit c JOIN geo_position g USING(geo_position_id)
        WHERE c.premium_id=92101) <> 3 THEN RAISE EXCEPTION 'S6 independent attribution failed'; END IF;
END $$;

SELECT pg_temp.expect_failure('R050 sale belongs to another premium',
    $$UPDATE production_credit SET premium_sale_id=92202 WHERE production_credit_id=92501$$,'23503');
SELECT pg_temp.expect_failure('R049 requires a real geographic assignment',
    $$UPDATE production_credit SET source_assignment_id=-7 WHERE production_credit_id=92501$$,'23503');
SELECT pg_temp.expect_failure('Wrong seller for the assignment',
    $$UPDATE production_credit SET source_assignment_id=92403 WHERE production_credit_id=92501$$,
    '23514','production_seller_period');
SELECT pg_temp.expect_failure('Credited state is on another branch',
    $$UPDATE production_credit SET geo_position_id=92305 WHERE production_credit_id=92504$$,
    '23514','production_eligible_geography');
SELECT pg_temp.expect_failure('Expired assignment after parent edit',
    $$UPDATE associate_geo_assignment SET end_date='2017-01-15' WHERE geo_assignment_id=92401$$,
    '23514','production_seller_period');
SELECT pg_temp.expect_failure('Later revision of managerial writing-number ownership',
    $$UPDATE writing_number SET associate_id=92003 WHERE writing_number_id=92002$$,
    '23503','manager_version_writer_fk');
SELECT pg_temp.expect_failure('Cycle in geographic hierarchy',
    $$UPDATE geo_position SET parent_position_id=92303 WHERE geo_position_id=92301$$,
    '23514','production_geo_acyclic');
SELECT pg_temp.expect_failure('Reparenting invalidates a previously credited ancestor',
    $$UPDATE geo_position SET parent_position_id=92305 WHERE geo_position_id=92302$$,
    '23514','production_eligible_geography');
SELECT pg_temp.expect_failure('Commission outside the contractual upline',
    $$UPDATE commission_allocation SET manager_contract_id=92003 WHERE manager_contract_id=92002$$,
    '23514','commission_contractual_upline');
SELECT pg_temp.expect_failure('Changing the contractual upline invalidates existing commission',
    $$UPDATE manager_contract SET parent_manager_contract_id=NULL WHERE manager_contract_id=92001$$,
    '23514','manager_version_history');
SELECT pg_temp.expect_failure('Over-allocation within one level',
    $$UPDATE production_credit SET percentage=61 WHERE production_credit_id=92501$$,
    '23514','production_level_total');
SELECT pg_temp.expect_failure('Removing one side of a district split',
    $$DELETE FROM production_credit WHERE production_credit_id=92502$$,
    '23514','production_level_total');

-- A single transaction may rebalance a complete split across multiple statements.
SET CONSTRAINTS production_allocations_valid DEFERRED;
UPDATE production_credit SET percentage=55 WHERE production_credit_id=92501;
UPDATE production_credit SET percentage=45 WHERE production_credit_id=92502;
SET CONSTRAINTS ALL IMMEDIATE;
DO $$ BEGIN RAISE NOTICE 'PASS: A2 routing, A14 identity, membership dates and retention, S6 provenance and split totals'; END $$;

-- R029/R030. The same printed license number can cover multiple products or terms.
INSERT INTO government_agency(agency_id,name,jurisdiction)
VALUES (93001,'Example state insurance department','NY'),(93002,'Example second authority','NY');
INSERT INTO license(license_id,associate_id,agency_id,product_id,issuing_state,license_no,start_date,end_date)
VALUES (93101,92001,93001,pg_temp.fixture_product('AH'),'NY','EX-100','2024-01-01','2025-01-01'),
       (93102,92001,93001,pg_temp.fixture_product('LIFE'),'NY','EX-100','2024-01-01',NULL),
       (93103,92001,93001,pg_temp.fixture_product('AH'),'NY','EX-100','2025-01-01',NULL),
       (93104,92001,93002,pg_temp.fixture_product('AH'),'NY','EX-100','2024-01-01',NULL);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM license l JOIN government_agency g USING (agency_id) JOIN product p USING (product_id)
        WHERE l.license_id=93101 AND g.name='Example state insurance department' AND p.line_of_business='AH'
    ) THEN RAISE EXCEPTION 'License does not resolve to its issuing agency and authorized product'; END IF;
END $$;
SELECT pg_temp.expect_failure('R029 requires an issuing agency',
    $$UPDATE license SET agency_id=NULL WHERE license_id=93101$$,'23502');
SELECT pg_temp.expect_failure('R029 unknown issuing agency',
    $$UPDATE license SET agency_id=-1 WHERE license_id=93101$$,'23503','license_agency_fk');
SELECT pg_temp.expect_failure('R030 requires an authorized product',
    $$UPDATE license SET product_id=NULL WHERE license_id=93101$$,'23502');
SELECT pg_temp.expect_failure('R030 unknown authorized product',
    $$UPDATE license SET product_id=-1 WHERE license_id=93101$$,'23503','license_product_fk');
SELECT pg_temp.expect_failure('Duplicate Part I license business key',
    $$UPDATE license SET start_date='2024-01-01' WHERE license_id=93103$$,'23505','license_business_key');

-- R076. A general line needs only its invoice. A configured line must use the header's destination.
INSERT INTO account_billing(account_billing_id,account_id,billing_account_id,product_id,employee_group,start_date)
VALUES (93201,90001,91201,pg_temp.fixture_product('FSA'),'R076-FIXTURE','2024-01-01'),
       (93202,90001,91202,pg_temp.fixture_product('LIFE'),'R076-FIXTURE','2024-01-01');
INSERT INTO invoice(invoice_id,billing_account_id,number)
VALUES (93301,91201,'EX-R076-1'),(93302,91202,'EX-R076-2');
INSERT INTO invoice_detail(invoice_detail_id,invoice_id,account_billing_id,line_no,subtotal)
VALUES (93401,93301,93201,1,100),(93402,93301,NULL,2,20);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM invoice_detail d JOIN invoice i USING (invoice_id)
        JOIN account_billing b USING (account_billing_id)
        WHERE d.invoice_detail_id=93401 AND d.configuration_destination_id=i.billing_account_id
          AND i.billing_account_id=b.billing_account_id AND b.product_id=pg_temp.fixture_product('FSA')
    ) OR NOT EXISTS (
        SELECT FROM invoice_detail WHERE invoice_detail_id=93402 AND configuration_destination_id IS NULL
    ) THEN RAISE EXCEPTION 'R076 configured or general line failed'; END IF;
END $$;
SELECT pg_temp.expect_failure('R076 unknown configuration',
    $$UPDATE invoice_detail SET account_billing_id=-1 WHERE invoice_detail_id=93402$$,
    '23503','invoice_detail_configuration_fk');
SELECT pg_temp.expect_failure('R076 configuration belongs to another billing destination',
    $$INSERT INTO invoice_detail(invoice_id,account_billing_id,line_no,subtotal) VALUES (93301,93202,3,10)$$,
    '23503','invoice_detail_destination_fk');
SELECT pg_temp.expect_failure('R076 moving a configured line to another destination',
    $$UPDATE invoice_detail SET invoice_id=93302 WHERE invoice_detail_id=93401$$,
    '23503','invoice_detail_destination_fk');
SELECT pg_temp.expect_failure('R076 changing the header would invalidate an existing line',
    $$UPDATE invoice SET billing_account_id=91202 WHERE invoice_id=93301$$,'23503','invoice_detail_destination_fk');
SELECT pg_temp.expect_failure('R076 rerouting a referenced configuration would invalidate an existing line',
    $$UPDATE account_billing SET billing_account_id=91202 WHERE account_billing_id=93201$$,
    '23503','invoice_detail_configuration_fk');
-- Detaching the optional configuration clears the copied destination and permits moving the line.
UPDATE invoice_detail SET account_billing_id=NULL, invoice_id=93302 WHERE invoice_detail_id=93401;
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM invoice_detail WHERE invoice_detail_id=93401 AND invoice_id=93302
                   AND account_billing_id IS NULL AND configuration_destination_id IS NULL)
    THEN RAISE EXCEPTION 'General line retained a routing restriction'; END IF;
    RAISE NOTICE 'PASS: R029/R030 license scope, Part I license key, and R076 invoice routing';
END $$;

-- R031/R032: one associate owns both endpoints and the entire authorization fits its license.
INSERT INTO writing_number(writing_number_id,associate_id,company_id,number)
VALUES (94011,92001,90001,'AUTH-W1'),(94012,92002,90001,'AUTH-W2');
INSERT INTO license(license_id,associate_id,agency_id,product_id,issuing_state,license_no,start_date)
VALUES (94021,92002,93001,pg_temp.fixture_product('AH'),'NY','OTHER-OWNER','2024-01-01');
INSERT INTO license_writing(license_writing_id,license_id,writing_number_id,start_date,end_date)
VALUES (94031,93101,94011,'2024-01-01','2024-07-01'),
       (94032,93101,94011,'2024-07-01','2025-01-01'),
       (94033,93102,94011,'2024-03-01',NULL);
SELECT pg_temp.expect_failure('Wrong salesperson at creation',
    $$INSERT INTO license_writing(license_id,writing_number_id,start_date,end_date)
      VALUES (93101,94012,'2024-04-01','2024-05-01')$$, '23503','authorization_writer_fk');
SELECT pg_temp.expect_failure('Switching the license changes the salesperson',
    $$UPDATE license_writing SET license_id=94021 WHERE license_writing_id=94031$$,
    '23503','authorization_writer_fk');
SELECT pg_temp.expect_failure('Changing the writing number to another salesperson',
    $$UPDATE license_writing SET writing_number_id=94012 WHERE license_writing_id=94031$$,
    '23503','authorization_writer_fk');
SELECT pg_temp.expect_failure('An authorization requires a start date',
    $$UPDATE license_writing SET start_date=NULL WHERE license_writing_id=94031$$,'23502');
SELECT pg_temp.expect_failure('Authorization starts before its license',
    $$UPDATE license_writing SET start_date='2023-12-31' WHERE license_writing_id=94031$$,
    '23514','authorization_within_license');
SELECT pg_temp.expect_failure('Authorization ends after its license',
    $$UPDATE license_writing SET end_date='2025-01-02' WHERE license_writing_id=94032$$,
    '23514','authorization_within_license');
SELECT pg_temp.expect_failure('An open authorization cannot use a finite license',
    $$UPDATE license_writing SET end_date=NULL WHERE license_writing_id=94032$$,
    '23514','authorization_within_license');
SELECT pg_temp.expect_failure('An authorization cannot have an empty period',
    $$UPDATE license_writing SET end_date=start_date WHERE license_writing_id=94032$$,
    '23514','authorization_dates');
SELECT pg_temp.expect_failure('Duplicate overlapping authorization',
    $$INSERT INTO license_writing(license_id,writing_number_id,start_date,end_date)
      VALUES (93101,94011,'2024-06-30','2024-07-02')$$,'23P01','authorization_no_overlap');
SELECT pg_temp.expect_failure('Shortening the license invalidates a recorded authorization',
    $$UPDATE license SET end_date='2024-12-01' WHERE license_id=93101$$,
    '23514','authorization_within_license');
SELECT pg_temp.expect_failure('Reassigning the license would separate the two owners',
    $$UPDATE license SET associate_id=92002 WHERE license_id=93101$$,'23503','authorization_writer_fk');
SELECT pg_temp.expect_failure('Reassigning the writing number would separate the two owners',
    $$UPDATE writing_number SET associate_id=92002 WHERE writing_number_id=94011$$,
    '23503','authorization_writer_fk');
-- A safe license extension refreshes both child rows. Their own effective dates stay intact.
UPDATE license SET end_date='2025-02-01' WHERE license_id=93101;
DO $$ BEGIN
    IF (SELECT count(*) FROM license_writing WHERE license_id=93101 AND associate_id=92001
        AND license_period=daterange('2024-01-01','2025-02-01','[)')) <> 2
       OR (SELECT end_date FROM license_writing WHERE license_writing_id=94032)
           IS DISTINCT FROM DATE '2025-01-01'
    THEN RAISE EXCEPTION 'Contained authorizations did not survive a valid parent edit'; END IF;
    RAISE NOTICE 'PASS: license authorization ownership, validity, parent edits and adjacent periods';
END $$;

-- R033/R034: keep both versions of WR-1 / A and preserve the independent official SitCode.
UPDATE manager_contract SET effective_end='2018-01-01' WHERE manager_contract_id=92001;
INSERT INTO manager_contract(level_code, manager_contract_id,writing_number_id,sit_code,parent_manager_contract_id,effective_start)
VALUES ('FIELD',94101,92001,'A',92003,'2018-01-01'), ('FIELD',94102,92001,'0',92002,'2016-01-01');
INSERT INTO manager_contract(level_code, manager_contract_id,writing_number_id,sit_code,parent_manager_contract_id,
                             effective_start,effective_end)
VALUES ('FIELD',94103,92003,'TEAM',92001,'2017-01-01','2018-01-01'),
       ('FIELD',94104,92003,'TEAM',92002,'2018-02-01',NULL);
INSERT INTO contract_premium(premium_id,benefit_id,amount,effective_date)
VALUES (94201,90001,100,'2017-12-31'),(94202,90001,100,'2018-01-01');
INSERT INTO premium_sale(premium_sale_id,premium_id,selling_manager_contract_id,license_writing_id,sale_state,start_date,end_date)
VALUES (94301,94201,92001,98101,'GA','2017-12-31','2018-01-01'),(94302,94202,94101,98101,'GA','2018-01-01','2018-01-02');
INSERT INTO commission_allocation(premium_id,manager_contract_id,amount,period_start,period_end)
VALUES (94201,92002,10,'2017-12-31','2018-01-01'),(94202,92003,10,'2018-01-01','2018-01-02');

CREATE TEMP VIEW dated_test_uplines AS
SELECT p.premium_id, p.effective_date AS transaction_date, seller.sit_code,
       u.depth, u.manager_contract_id, u.associate_id
FROM contract_premium p JOIN premium_sale s USING (premium_id)
JOIN manager_contract seller ON seller.manager_contract_id = s.selling_manager_contract_id
CROSS JOIN LATERAL manager_upline_at(seller.writing_number_id, seller.sit_code, p.effective_date) u
WHERE p.premium_id IN (94201,94202)
  AND daterange(s.start_date, s.end_date, '[)') @> p.effective_date;

DO $$
DECLARE
    actual bigint[];
BEGIN
    SELECT array_agg(manager_contract_id ORDER BY premium_id, depth) INTO actual FROM dated_test_uplines;
    IF actual IS DISTINCT FROM ARRAY[92001,92002,94101,92003]::bigint[] THEN
        RAISE EXCEPTION 'Unexpected historical chains: %', actual;
    END IF;
    IF (SELECT manager_contract_id FROM manager_upline_at(92001,'0','2018-01-01') WHERE depth=1)
        IS DISTINCT FROM 92002::bigint THEN RAISE EXCEPTION 'Independent official SitCode changed'; END IF;
    IF (SELECT manager_contract_id FROM manager_upline_at(92003,'TEAM','2017-06-01') WHERE depth=2)
        IS DISTINCT FROM 92002::bigint THEN RAISE EXCEPTION 'Recursive grandparent lookup failed'; END IF;
    IF EXISTS (SELECT FROM manager_upline_at(92003,'TEAM','2018-01-12')) THEN
        RAISE EXCEPTION 'Lookup returned a version inside an effective-date gap'; END IF;
    IF EXISTS (SELECT FROM manager_upline_at(92001,'A','2015-12-31')) THEN
        RAISE EXCEPTION 'Returned a manager before the first effective version';
    END IF;
    IF EXISTS (SELECT FROM manager_upline_at(92002,'0','2017-12-31') WHERE depth=1) THEN
        RAISE EXCEPTION 'Top manager should have no parent';
    END IF;
END $$;
SELECT premium_id, transaction_date, sit_code, manager_contract_id AS direct_manager_version,
       associate_id AS direct_manager_associate
FROM dated_test_uplines WHERE depth=1 ORDER BY transaction_date;

SELECT pg_temp.expect_failure('Overlapping versions of the same writing number and SitCode',
    $$INSERT INTO manager_contract(level_code, writing_number_id,sit_code,effective_start,effective_end)
      VALUES ('FIELD',92001,'A','2017-12-31','2018-01-02')$$,'23P01','manager_version_no_overlap');
SELECT pg_temp.expect_failure('Empty manager effective period',
    $$INSERT INTO manager_contract(level_code, writing_number_id,sit_code,effective_start,effective_end)
      VALUES ('FIELD',92001,'EMPTY','2018-01-01','2018-01-01')$$,'23514','manager_version_dates');
SELECT pg_temp.expect_failure('Parent contract does not cover the child period',
    $$INSERT INTO manager_contract(level_code, writing_number_id,sit_code,effective_start,parent_manager_contract_id)
      VALUES ('FIELD',92001,'INVALID','2018-01-01',92001)$$,'23514','manager_parent_period');
SELECT pg_temp.expect_failure('Shortening a parent would orphan a later child date',
    $$UPDATE manager_contract SET effective_end='2017-12-31' WHERE manager_contract_id=92002$$,
    '23514','manager_parent_period');
SELECT pg_temp.expect_failure('A sale cannot pin the expired version on the change date',
    $$UPDATE premium_sale SET selling_manager_contract_id=92001 WHERE premium_sale_id=94302$$,
    '23514','sale_manager_period');
SELECT pg_temp.expect_failure('A sale cannot span two versions of the selling contract',
    $$UPDATE premium_sale SET end_date='2018-01-02' WHERE premium_sale_id=94301$$,
    '23514','sale_manager_period');
SELECT pg_temp.expect_failure('New-period commission cannot go to the historical upline',
    $$UPDATE commission_allocation SET manager_contract_id=92002 WHERE premium_id=94202$$,
    '23514','commission_contractual_upline');
SELECT pg_temp.expect_failure('Two newly inserted versions cannot form a cycle',
    $$INSERT INTO manager_contract(level_code, manager_contract_id,writing_number_id,sit_code,effective_start,parent_manager_contract_id)
      VALUES ('FIELD',94401,92001,'CYCLE-A','2017-01-01',94402),('FIELD',94402,92002,'CYCLE-B','2017-01-01',94401)$$,
    '23514','commission_upline_acyclic');
DO $$ BEGIN RAISE NOTICE 'PASS: versioned SitCodes, date-specific uplines, valid sales and historical commissions'; END $$;

-- Party is a total, disjoint specialization. Creation in either order is valid
-- within a transaction. Checking the four FKs here uses the same rules as COMMIT.
SET CONSTRAINTS party_requires_person, party_requires_organization,
                person_typed_party_fk, organization_typed_party_fk DEFERRED;
INSERT INTO party(party_id,party_type) VALUES (95001,'PERSON'),(95003,'PERSON');
INSERT INTO person(party_id,name) VALUES (95001,'Subtype fixture'),(95003,'Fourth claim participant');
INSERT INTO organization(party_id,legal_name) VALUES (95002,'Fixture organization');
INSERT INTO party(party_id,party_type) VALUES (95002,'ORGANIZATION');
SET CONSTRAINTS ALL IMMEDIATE;

SET CONSTRAINTS party_requires_person, party_requires_organization,
                person_typed_party_fk, organization_typed_party_fk DEFERRED;
SELECT pg_temp.expect_failure('PERSON must have a person row',
    $$INSERT INTO party(party_id,party_type) VALUES (95009,'PERSON')$$,
    '23503','party_requires_person');
SELECT pg_temp.expect_failure('ORGANIZATION must have an organization row',
    $$INSERT INTO party(party_id,party_type) VALUES (95009,'ORGANIZATION')$$,
    '23503','party_requires_organization');
SELECT pg_temp.expect_failure('An existing person cannot also be an organization',
    $$INSERT INTO organization(party_id,legal_name) VALUES (95001,'Wrong subtype')$$,
    '23503','organization_typed_party_fk');
SELECT pg_temp.expect_failure('An existing organization cannot also be a person',
    $$INSERT INTO person(party_id,name) VALUES (95002,'Wrong subtype')$$,
    '23503','person_typed_party_fk');
SELECT pg_temp.expect_failure('A person cannot exist without its party',
    $$INSERT INTO person(party_id,name) VALUES (95009,'Orphan')$$,
    '23503','person_typed_party_fk');
SELECT pg_temp.expect_failure('Removing the only subtype leaves an incomplete party',
    $$DELETE FROM person WHERE party_id=95001$$,'23503','party_requires_person');
SELECT pg_temp.expect_failure('Removing a parent alone leaves an orphan organization',
    $$DELETE FROM party WHERE party_id=95002$$,'23503','organization_typed_party_fk');
SELECT pg_temp.expect_failure('Changing the type alone leaves mismatched rows',
    $$UPDATE party SET party_type='ORGANIZATION' WHERE party_id=95001$$,'23503');

-- A complete type correction and removal of an unreferenced entity can be atomic.
UPDATE party SET party_type='ORGANIZATION' WHERE party_id=95001;
DELETE FROM person WHERE party_id=95001;
INSERT INTO organization(party_id,legal_name) VALUES (95001,'Corrected fixture organization');
DELETE FROM party WHERE party_id=95002;
DELETE FROM organization WHERE party_id=95002;
SET CONSTRAINTS ALL IMMEDIATE;
DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM party p JOIN organization o USING(party_id)
                   WHERE p.party_id=95001 AND p.party_type='ORGANIZATION')
       OR EXISTS (SELECT FROM person WHERE party_id=95001)
       OR EXISTS (SELECT FROM party WHERE party_id=95002) THEN
        RAISE EXCEPTION 'Atomic subtype correction or complete deletion failed';
    END IF;
    RAISE NOTICE 'PASS: each party has exactly one subtype matching its declared type';
END $$;

-- R090–R092. Two claimants share one participant. Only the first is paired to the other.
INSERT INTO claim(claim_id,contract_id,claim_number) VALUES (95102,90002,'EX-SECOND-CLAIM');
INSERT INTO claim_participant(participant_id,claim_id,person_id,role) VALUES
    (95111,90001,90001,'CLAIMANT'), (95112,90001,92002,'CLAIMANT'),
    (95113,90001,92003,'PARTICIPANT'), (95114,90001,95003,'WITNESS'),
    (95121,95102,90001,'CLAIMANT'), (95122,95102,92003,'PARTICIPANT');
INSERT INTO claimant_participant(claimant_participant_id,claim_id,claimant_id,participant_id) VALUES
    (95201,90001,95111,95113), (95202,90001,95112,95113), (95203,90001,95111,95114);
DO $$
DECLARE
    shared_claimants bigint[];
    witness_claimants bigint[];
BEGIN
    SELECT array_agg(claimant_id ORDER BY claimant_id) INTO shared_claimants
    FROM claimant_participant WHERE claim_id=90001 AND participant_id=95113;
    SELECT array_agg(claimant_id ORDER BY claimant_id) INTO witness_claimants
    FROM claimant_participant WHERE claim_id=90001 AND participant_id=95114;
    IF shared_claimants IS DISTINCT FROM ARRAY[95111,95112]::bigint[]
       OR witness_claimants IS DISTINCT FROM ARRAY[95111]::bigint[] THEN
        RAISE EXCEPTION 'Claimant/participant links do not match the three expected pairs';
    END IF;
END $$;
SELECT link.claim_id, link.claimant_id, link.participant_id, related.role AS participant_role
FROM claimant_participant AS link
JOIN claim_participant AS related
  ON (related.claim_id, related.participant_id) = (link.claim_id, link.participant_id)
WHERE link.claim_id=90001
ORDER BY link.claimant_id, link.participant_id;
SELECT pg_temp.expect_failure('R090 requires a claim',
    $$INSERT INTO claimant_participant(claimant_id,participant_id) VALUES (95111,95114)$$,'23502');
SELECT pg_temp.expect_failure('R090 rejects an unknown claim',
    $$INSERT INTO claimant_participant(claim_id,claimant_id,participant_id) VALUES (-1,95111,95114)$$,'23503');
SELECT pg_temp.expect_failure('R091 rejects a claimant from a different claim',
    $$UPDATE claimant_participant SET claimant_id=95121 WHERE claimant_participant_id=95201$$,
    '23503','pair_claimant_fk');
SELECT pg_temp.expect_failure('R091 requires the first endpoint to hold the CLAIMANT role',
    $$UPDATE claimant_participant SET claimant_id=95114 WHERE claimant_participant_id=95201$$,
    '23503','pair_claimant_fk');
SELECT pg_temp.expect_failure('R092 rejects a participant from a different claim',
    $$INSERT INTO claimant_participant(claim_id,claimant_id,participant_id) VALUES (90001,95111,95122)$$,
    '23503','pair_participant_fk');
SELECT pg_temp.expect_failure('R092 requires an existing participant',
    $$UPDATE claimant_participant SET participant_id=-1 WHERE claimant_participant_id=95201$$,
    '23503','pair_participant_fk');
SELECT pg_temp.expect_failure('A link connects two distinct participation rows',
    $$UPDATE claimant_participant SET participant_id=claimant_id WHERE claimant_participant_id=95201$$,
    '23514','pair_distinct_endpoints');
SELECT pg_temp.expect_failure('The same directed link cannot be recorded twice',
    $$INSERT INTO claimant_participant(claim_id,claimant_id,participant_id) VALUES (90001,95111,95113)$$,
    '23505','pair_unique');
SELECT pg_temp.expect_failure('Demoting a referenced claimant invalidates existing pairs',
    $$UPDATE claim_participant SET role='WITNESS' WHERE participant_id=95111$$,
    '23503','pair_claimant_fk');
SELECT pg_temp.expect_failure('Moving the referenced participant to another claim invalidates a pair',
    $$UPDATE claim_participant SET claim_id=95102 WHERE participant_id=95114$$,
    '23503','pair_participant_fk');
-- The second endpoint is role-neutral.
UPDATE claim_participant SET role='PARTICIPANT' WHERE participant_id=95114;
DO $$ BEGIN RAISE NOTICE 'PASS: R090–R092 same-claim directed links, claimant role and parent edits'; END $$;

-- R132–R134: one typed detail at commit, with either insertion order.
SET CONSTRAINTS contract_requires_policy_detail, policy_detail_contract_fk DEFERRED;
INSERT INTO contract(start_date, contract_id,contract_number,plan_id) VALUES
    ('2016-01-01',95301,'T-LIFE',90001),('2016-01-01',95302,'T-AH',90001);
INSERT INTO policy_extension(contract_id,policy_type) VALUES (95301,'LIFE'),(95302,'AH'),(95303,'FLEX');
INSERT INTO contract(start_date, contract_id,contract_number,plan_id) VALUES ('2016-01-01',95303,'T-FLEX',90001);
SET CONSTRAINTS contract_requires_policy_detail, policy_detail_contract_fk IMMEDIATE;
DO $$ BEGIN
    IF (SELECT array_agg(e.policy_type ORDER BY c.contract_id)
        FROM contract c JOIN policy_extension e USING (contract_id)
        WHERE c.contract_id BETWEEN 95301 AND 95303) IS DISTINCT FROM ARRAY['LIFE','AH','FLEX'] THEN
        RAISE EXCEPTION 'Contract detail lookup failed';
    END IF;
END $$;
SET CONSTRAINTS contract_requires_policy_detail, policy_detail_contract_fk DEFERRED;
SELECT pg_temp.expect_failure('A contract requires its policy detail',
    $$INSERT INTO contract(start_date, contract_id,contract_number,plan_id) VALUES ('2016-01-01',95304,'NO-DETAIL',90001)$$,
    '23503','contract_requires_policy_detail');
SELECT pg_temp.expect_failure('A detail requires its contract',
    $$INSERT INTO policy_extension(contract_id,policy_type) VALUES (95304,'AH')$$,
    '23503','policy_detail_contract_fk');
SELECT pg_temp.expect_failure('A contract cannot have a second type',
    $$INSERT INTO policy_extension(contract_id,policy_type) VALUES (95301,'FLEX')$$,
    '23505','policy_extension_pkey');
SELECT pg_temp.expect_failure('Unknown policy type on creation',
    $$INSERT INTO policy_extension(contract_id,policy_type) VALUES (95304,'OTHER')$$,
    '23514','policy_type_domain');
SELECT pg_temp.expect_failure('A valid type cannot be changed to a lowercase code',
    $$UPDATE policy_extension SET policy_type='life' WHERE contract_id=95301$$,
    '23514','policy_type_domain');
SELECT pg_temp.expect_failure('A detail requires a type',
    $$UPDATE policy_extension SET policy_type=NULL WHERE contract_id=95302$$,'23502');
SELECT pg_temp.expect_failure('Removing the only detail leaves an incomplete contract',
    $$DELETE FROM policy_extension WHERE contract_id=95302$$,'23503','contract_requires_policy_detail');
SELECT pg_temp.expect_failure('Removing a contract alone leaves an orphan detail',
    $$DELETE FROM contract WHERE contract_id=95302$$,'23503','policy_detail_contract_fk');
UPDATE policy_extension SET policy_type='FLEX' WHERE contract_id=95302;
DELETE FROM contract WHERE contract_id=95303;
DELETE FROM policy_extension WHERE contract_id=95303;
SET CONSTRAINTS ALL IMMEDIATE;
DO $$ BEGIN
    IF (SELECT policy_type FROM policy_extension WHERE contract_id=95302) IS DISTINCT FROM 'FLEX'
       OR EXISTS (SELECT FROM contract WHERE contract_id=95303)
       OR EXISTS (SELECT FROM policy_extension WHERE contract_id=95303) THEN
        RAISE EXCEPTION 'Policy reclassification or paired removal failed';
    END IF;
    RAISE NOTICE 'PASS: exactly one typed policy detail per contract at transaction end';
END $$;

-- R077–R084: an unallocated receipt may have zero, one or several known targets.
INSERT INTO financial_institution(institution_id,name) VALUES (95401,'Fixture bank');
INSERT INTO remittance(remittance_id,institution_id,payer_party_id,amount)
VALUES (95401,95401,90002,100),(95402,95401,NULL,25),(95403,95401,NULL,15);
INSERT INTO remittance_account(remittance_id,billing_account_id)
VALUES (95401,91201),(95401,91202),(95402,91201);
INSERT INTO remittance_contract(remittance_id,contract_id)
VALUES (95401,90001),(95401,90002),(95402,90001);
DO $$ BEGIN
    IF (SELECT array_agg(billing_account_id ORDER BY billing_account_id) FROM remittance_account
        WHERE remittance_id=95401) IS DISTINCT FROM ARRAY[91201,91202]::bigint[]
       OR (SELECT array_agg(contract_id ORDER BY contract_id) FROM remittance_contract
           WHERE remittance_id=95401) IS DISTINCT FROM ARRAY[90001,90002]::bigint[]
       OR (SELECT count(*) FROM remittance_account WHERE billing_account_id=91201) <> 2
       OR (SELECT count(*) FROM remittance_contract WHERE contract_id=90001) <> 2
       OR EXISTS (SELECT FROM remittance_application WHERE remittance_id IN (95401,95402,95403))
       OR EXISTS (SELECT FROM remittance_account WHERE remittance_id=95403)
       OR EXISTS (SELECT FROM remittance_contract WHERE remittance_id=95403) THEN
        RAISE EXCEPTION 'Unapplied receipt attribution failed';
    END IF;
END $$;
SELECT pg_temp.expect_failure('Duplicate billing-account link',
    $$INSERT INTO remittance_account(remittance_id,billing_account_id) VALUES (95401,91201)$$,
    '23505','remittance_account_pair');
SELECT pg_temp.expect_failure('Duplicate contract link',
    $$INSERT INTO remittance_contract(remittance_id,contract_id) VALUES (95401,90001)$$,
    '23505','remittance_contract_pair');
SELECT pg_temp.expect_failure('Unknown billing target',
    $$UPDATE remittance_account SET billing_account_id=-1 WHERE remittance_id=95402$$,'23503',
    'remittance_account_billing_account_id_fkey');
SELECT pg_temp.expect_failure('Unknown contract target',
    $$UPDATE remittance_contract SET contract_id=-1 WHERE remittance_id=95402$$,'23503',
    'remittance_contract_contract_id_fkey');
SELECT pg_temp.expect_failure('Account link without a receipt',
    $$INSERT INTO remittance_account(remittance_id,billing_account_id) VALUES (-1,91201)$$,
    '23503','remittance_account_remittance_id_fkey');
SELECT pg_temp.expect_failure('Contract link without a receipt',
    $$INSERT INTO remittance_contract(remittance_id,contract_id) VALUES (-1,90001)$$,
    '23503','remittance_contract_remittance_id_fkey');
SELECT pg_temp.expect_failure('Unknown payer',
    $$UPDATE remittance SET payer_party_id=-1 WHERE remittance_id=95403$$,'23503',
    'remittance_payer_party_id_fkey');
-- Apply only 40 of the 100 received. Target links persist and carry no money.
INSERT INTO remittance_application(remittance_id,invoice_detail_id,applied_amount)
VALUES (95401,93401,40);
DO $$ BEGIN
    IF (SELECT r.amount - coalesce(sum(a.applied_amount),0)
        FROM remittance r LEFT JOIN remittance_application a USING(remittance_id)
        WHERE r.remittance_id=95401 GROUP BY r.remittance_id) IS DISTINCT FROM 60::numeric
       OR (SELECT count(*) FROM remittance_account WHERE remittance_id=95401) <> 2
       OR (SELECT count(*) FROM remittance_contract WHERE remittance_id=95401) <> 2 THEN
        RAISE EXCEPTION 'Partial application changed receipt attribution or residual balance';
    END IF;
    RAISE NOTICE 'PASS: receipt attribution before and after partial invoice application';
END $$;

-- R066 and R070. A draft may have no coverage, but a benefit always needs a premium.
SET CONSTRAINTS coverage_and_payout_valid, contract_requires_policy_detail DEFERRED;
INSERT INTO contract(start_date, contract_id,contract_number,plan_id,status)
VALUES ('2016-01-01',96501,'R066-COMPLETE',90001,'COMPLETED'),('2016-01-01',96502,'R066-DRAFT',90001,'DRAFT'),
       ('2016-01-01',96503,'R066-EMPTY',90001,NULL);
INSERT INTO policy_extension(contract_id,policy_type) VALUES (96501,'AH'),(96502,'AH'),(96503,'AH');
INSERT INTO contract_benefit(start_date, benefit_id,contract_id,plan_id,benefit_type)
VALUES ('2016-01-01',96511,96501,90001,'BASE'),('2016-01-01',96512,96502,90001,'BASE');
INSERT INTO contract_premium(premium_id,benefit_id,amount) VALUES (96521,96511,20),(96522,96512,30);
SET CONSTRAINTS ALL IMMEDIATE;
UPDATE contract SET status='COMPLETED' WHERE contract_id=96502;
SET CONSTRAINTS coverage_and_payout_valid DEFERRED;

SELECT pg_temp.expect_failure('R066 completing an empty draft',
    $$UPDATE contract SET status=' completed ' WHERE contract_id=96503$$,
    '23514','completed_contract_has_benefit');
SELECT pg_temp.expect_failure('R066 moving the last benefit away',
    $$UPDATE contract_benefit SET contract_id=96502 WHERE benefit_id=96511$$,
    '23514','completed_contract_has_benefit');
SELECT pg_temp.expect_failure('R066 removing the last benefit together with its premium',
    $$WITH removed AS (DELETE FROM contract_premium WHERE premium_id=96521 RETURNING benefit_id)
      DELETE FROM contract_benefit b USING removed WHERE b.benefit_id=removed.benefit_id$$,
    '23514','completed_contract_has_benefit');
SELECT pg_temp.expect_failure('R070 even a draft benefit requires a premium',
    $$INSERT INTO contract_benefit(start_date, benefit_id,contract_id,plan_id,benefit_type)
      VALUES ('2016-01-01',96513,96503,90001,'BASE')$$,'23514','benefit_has_premium');
SELECT pg_temp.expect_failure('R070 removing the only premium',
    $$DELETE FROM contract_premium WHERE premium_id=96521$$,'23514','benefit_has_premium');
SELECT pg_temp.expect_failure('R070 moving the only premium to another benefit',
    $$UPDATE contract_premium SET benefit_id=96512 WHERE premium_id=96521$$,'23514','benefit_has_premium');

-- Replace all coverage on a completed contract atomically, with multiple premiums.
DELETE FROM contract_premium WHERE premium_id=96521;
DELETE FROM contract_benefit WHERE benefit_id=96511;
INSERT INTO contract_benefit(start_date, benefit_id,contract_id,plan_id,benefit_type) VALUES ('2016-01-01',96514,96501,90001,'BASE');
INSERT INTO contract_premium(premium_id,benefit_id,amount) VALUES (96523,96514,50),(96524,96514,10);
SET CONSTRAINTS ALL IMMEDIATE;
DO $$ BEGIN
    IF (SELECT count(*) FROM contract_benefit WHERE contract_id=96501) <> 1
       OR (SELECT count(*) FROM contract_premium WHERE benefit_id=96514) <> 2
       OR EXISTS (SELECT FROM contract_benefit WHERE contract_id=96503) THEN
        RAISE EXCEPTION 'R066/R070 replacement or empty draft failed';
    END IF;
    RAISE NOTICE 'PASS: R066 completed contracts and R070 benefits retain their required children';
END $$;

-- R130/R131. Premium 92101 was sold by associate 92001. Its upline associate
-- 92002 earned the first allocation and is the correct source of that entitlement.
INSERT INTO commission_allocation(commission_allocation_id,premium_id,manager_contract_id,amount,period_start,period_end)
VALUES (96601,92101,92002,5,'2017-01-01','2017-02-01'),
       (96602,92101,92001,6,'2017-01-01','2017-02-01');
INSERT INTO commission_beneficiary(beneficiary_id,associate_id,party_id,start_date,end_date)
VALUES (96611,92002,90002,'2017-01-01','2017-02-01'),(96612,92001,90002,'2017-01-05',NULL);
INSERT INTO commission_beneficiary_payment(payment_id,beneficiary_id,commission_allocation_id,amount,payment_date)
VALUES (96621,96611,96601,1,'2017-01-01'),(96622,96611,96601,1,'2017-01-31'),
       (96623,96612,96602,1,'2017-03-01');
SET CONSTRAINTS coverage_and_payout_valid DEFERRED;

SELECT pg_temp.expect_failure('R130/R131 payment against another associate allocation',
    $$INSERT INTO commission_beneficiary_payment(beneficiary_id,commission_allocation_id,amount,payment_date)
      VALUES (96611,96602,1,'2017-01-15')$$,'23514','beneficiary_payment_associate');
SELECT pg_temp.expect_failure('R131 replacing a correct allocation with the seller allocation',
    $$UPDATE commission_beneficiary_payment SET commission_allocation_id=96602 WHERE payment_id=96621$$,
    '23514','beneficiary_payment_associate');
SELECT pg_temp.expect_failure('R130 before the entitlement starts',
    $$UPDATE commission_beneficiary_payment SET payment_date='2016-12-31' WHERE payment_id=96621$$,
    '23514','beneficiary_payment_period');
SELECT pg_temp.expect_failure('R130 the end date is exclusive',
    $$UPDATE commission_beneficiary_payment SET payment_date='2017-02-01' WHERE payment_id=96622$$,
    '23514','beneficiary_payment_period');
SELECT pg_temp.expect_failure('R130 payment requires an actual date',
    $$UPDATE commission_beneficiary_payment SET payment_date=NULL WHERE payment_id=96621$$,'23502');
SELECT pg_temp.expect_failure('R130 entitlement requires a start',
    $$UPDATE commission_beneficiary SET start_date=NULL WHERE beneficiary_id=96611$$,'23502');
SELECT pg_temp.expect_failure('R130 entitlement cannot be empty',
    $$UPDATE commission_beneficiary SET end_date=start_date WHERE beneficiary_id=96611$$,'23514','entitlement_dates');
SELECT pg_temp.expect_failure('R130 shortening a period past an existing payment',
    $$UPDATE commission_beneficiary SET end_date='2017-01-31' WHERE beneficiary_id=96611$$,
    '23514','beneficiary_payment_period');
SELECT pg_temp.expect_failure('R130 changing an entitlement owner behind an existing payment',
    $$UPDATE commission_beneficiary SET associate_id=92001 WHERE beneficiary_id=96611$$,
    '23514','beneficiary_payment_associate');
SELECT pg_temp.expect_failure('R131 changing the recipient of a paid allocation',
    $$UPDATE commission_allocation SET manager_contract_id=92001 WHERE commission_allocation_id=96601$$,
    '23514','beneficiary_payment_associate');

-- Both sides of a correction may be completed together before validation.
UPDATE commission_beneficiary SET start_date='2017-01-02' WHERE beneficiary_id=96611;
UPDATE commission_beneficiary_payment SET payment_date='2017-01-02' WHERE payment_id=96621;
SET CONSTRAINTS ALL IMMEDIATE;
DO $$ BEGIN
    IF (SELECT count(*) FROM commission_beneficiary_payment
        WHERE payment_id IN (96621,96622,96623)) <> 3
       OR (SELECT payment_date FROM commission_beneficiary_payment WHERE payment_id=96621)
          IS DISTINCT FROM DATE '2017-01-02' THEN
        RAISE EXCEPTION 'R130/R131 valid payouts or coordinated correction failed';
    END IF;
    RAISE NOTICE 'PASS: R130/R131 allocation recipient and effective beneficiary on the payment date';
END $$;

-- Part I alternate keys for products and their series.
INSERT INTO product_series(series_id,product_id,series_name)
VALUES (96801,pg_temp.fixture_product('LIFE'),'Example Series'),(96802,90001,'Second Series');
SELECT pg_temp.expect_failure('Duplicate AH business key on insert',
    $$INSERT INTO product(line_of_business) VALUES ('AH')$$,'23505','product_line_of_business_key');
SELECT pg_temp.expect_failure('Duplicate AH business key on update',
    $$UPDATE product SET line_of_business='AH' WHERE product_id=90001$$,'23505','product_line_of_business_key');
SELECT pg_temp.expect_failure('A series name can occur only once within its product',
    $$INSERT INTO product_series(product_id,series_name) VALUES (90001,'Example Series')$$,
    '23505','product_series_name_key');
SELECT pg_temp.expect_failure('Renaming a series cannot duplicate a sibling',
    $$UPDATE product_series SET series_name='Example Series' WHERE series_id=96802$$,
    '23505','product_series_name_key');
SELECT pg_temp.expect_failure('Moving a series cannot duplicate a series at its destination',
    $$UPDATE product_series SET product_id=90001 WHERE series_id=96801$$,
    '23505','product_series_name_key');
DO $$ BEGIN
    IF (SELECT count(DISTINCT product_id) FROM product_series WHERE series_name='Example Series') <> 2
       OR (SELECT count(*) FROM product WHERE line_of_business='AH') <> 1 THEN
        RAISE EXCEPTION 'Product and series keys did not round-trip';
    END IF;
    RAISE NOTICE 'PASS: one product per business line and one series name per product';
END $$;

-- Coverage periods are half-open. Enclosing contract and premium fixtures exist.
UPDATE contract_benefit SET start_date=DATE '2026-01-01',end_date=DATE '2026-01-02' WHERE benefit_id=90001;
UPDATE contract_benefit SET start_date=DATE '2026-01-02',end_date=NULL WHERE benefit_id=90002;
SELECT pg_temp.expect_failure('Zero days of coverage on insertion',
    $$INSERT INTO contract_benefit(contract_id,plan_id,benefit_type,start_date,end_date)
      VALUES (90001,90001,'BASE','2026-01-01','2026-01-01')$$,'23514','contract_benefit_period');
SELECT pg_temp.expect_failure('Zero days of coverage on update',
    $$UPDATE contract_benefit SET end_date=start_date WHERE benefit_id=90001$$,'23514','contract_benefit_period');
SELECT pg_temp.expect_failure('The only benefit of a completed contract cannot cover zero days',
    $$UPDATE contract_benefit SET start_date=DATE '2026-01-01',end_date=DATE '2026-01-01' WHERE benefit_id=96512$$,
    '23514','contract_benefit_period');
SELECT pg_temp.expect_failure('Coverage cannot end before it starts',
    $$UPDATE contract_benefit SET end_date='2025-12-31' WHERE benefit_id=90001$$,'23514','contract_benefit_period');
SELECT pg_temp.expect_failure('A known coverage end needs a start',
    $$UPDATE contract_benefit SET start_date=NULL WHERE benefit_id=90001$$,'23502');
DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM contract_benefit WHERE benefit_id=90001 AND end_date-start_date=1)
       OR NOT EXISTS (SELECT FROM contract_benefit WHERE benefit_id=90002 AND start_date IS NOT NULL AND end_date IS NULL) THEN
        RAISE EXCEPTION 'Valid one-day or open-ended benefit failed';
    END IF;
    RAISE NOTICE 'PASS: contract benefit end follows start, including one-day and open-ended coverage';
END $$;

-- Seed the Part I key tests. Equal values can recur under distinct scopes.
INSERT INTO account_alias(account_id,source_system,source_record_id,original_payload) VALUES (90001,'SYS1','ID1','{"name":"Example Account"}'),(90002,'SYS2','ID1','{"name":"Other Account"}');
INSERT INTO account_relation(member_account_id,master_account_id,relation_type,start_date)
VALUES (90001,90002,'MASTER','2024-01-01'),(90001,90002,'MASTER','2025-01-01');
INSERT INTO billing_account(billing_name,billing_name2,billing_address)
VALUES ('FSA billing','Regional office','PO Box 101');
INSERT INTO account_admin(admin_id,name) VALUES (97001,'Test administrator');
INSERT INTO account_admin_assignment(account_id,admin_id,role,start_date)
VALUES (90001,97001,'ADMIN','2024-01-01'),(90001,97001,'BACKUP','2024-01-01');
INSERT INTO account_billing_admin(billing_account_id,admin_id,role,start_date)
VALUES (91201,97001,'ADMIN','2024-01-01'),(91202,97001,'ADMIN','2024-01-01');
INSERT INTO account_associate(account_id,manager_contract_id,role,start_date)
VALUES (90001,92001,'SELLER','2017-01-01'),(90002,92001,'SELLER','2017-01-01');
INSERT INTO state(state_code,state_name) VALUES ('NY','New York'),('NJ','New Jersey');
INSERT INTO county(county_id,state_code,county_code,name) VALUES (97001,'NY','001','Example county'),(97002,'NJ','001','Second county');
INSERT INTO postal_area(county_id,zip_code) VALUES (97001,'10000'),(97002,'10000');
INSERT INTO employee(person_id,employee_number) VALUES (90001,'E1');
INSERT INTO material(material_id,material_name) VALUES (97001,'Guide');
INSERT INTO associate_material(associate_id,material_id) VALUES (92001,97001),(92002,97001);
INSERT INTO product_plan(series_id,plan_name,plan_code) VALUES (90001,'Another name','A'),(96802,'Plan A','A');
INSERT INTO product_rider(plan_id,rider_name) VALUES (90002,'Rider A');
UPDATE contract SET contract_number='EXAMPLE-1' WHERE contract_id=90002;
UPDATE claim SET claim_number='EXAMPLE-CLAIM' WHERE claim_id=95102;

-- Resolve every key to a valid, unconditional unique index. Each attempted
-- duplicate must raise 23505 and identify the very same index or constraint.
DO $audit$
DECLARE
    k record;
    index_name text;
BEGIN
    FOR k IN SELECT * FROM (VALUES
        ('company', 'company_code', false,
         $q$INSERT INTO company(name,company_code) VALUES ('Other name','CO1')$q$),
        ('account', 'company_id,account_key_part(account_name),account_key_part(account_name2),account_key_part(location_address1),account_key_part(location_address2),account_key_part(location_city),account_key_part(location_state),account_key_part(location_zip)', false,
         $q$INSERT INTO account(company_id,account_name) VALUES (90001,' example account ')$q$),
        ('account_alias', 'source_system,source_record_id', false,
         $q$INSERT INTO account_alias(account_id,source_system,source_record_id,original_payload) VALUES (90002,'SYS1','ID1','{"name":"Duplicate"}')$q$),
        ('account_relation', 'member_account_id,master_account_id,relation_type,start_date', false,
         $q$INSERT INTO account_relation(member_account_id,master_account_id,relation_type,start_date) VALUES (90001,90002,'MASTER','2024-01-01')$q$),
        ('billing_account', 'billing_name,billing_name2,billing_address', true,
         $q$INSERT INTO billing_account(billing_name,billing_address) VALUES ('FSA billing','PO Box 101')$q$),
        ('account_billing', 'account_id,billing_account_id,product_id,employee_group,start_date', true,
         $q$INSERT INTO account_billing(account_id,billing_account_id,employee_group,start_date) VALUES (90002,91201,'ALL','2017-01-01')$q$),
        ('product', 'line_of_business', false,
         $q$INSERT INTO product(line_of_business) VALUES ('AH')$q$),
        ('account_admin_assignment', 'account_id,admin_id,role,start_date', false,
         $q$INSERT INTO account_admin_assignment(account_id,admin_id,role,start_date) VALUES (90001,97001,'ADMIN','2024-01-01')$q$),
        ('account_member', 'person_id,account_id,start_date', false,
         $q$INSERT INTO account_member(account_id,person_id,start_date) VALUES (90001,90001,'2022-01-01')$q$),
        ('account_billing_admin', 'billing_account_id,admin_id,role,start_date', false,
         $q$INSERT INTO account_billing_admin(billing_account_id,admin_id,role,start_date) VALUES (91201,97001,'ADMIN','2024-01-01')$q$),
        ('associate', 'person_id', false,
         $q$INSERT INTO associate(person_id) VALUES (90001)$q$),
        ('writing_number', 'company_id,number', false,
         $q$INSERT INTO writing_number(associate_id,company_id,number) VALUES (92002,90001,'WR-1')$q$),
        ('license', 'agency_id,issuing_state,license_no,product_id,start_date', false,
         $q$UPDATE license SET start_date='2024-01-01' WHERE license_id=93103$q$),
        ('license_writing', 'license_id,writing_number_id,start_date', false,
         $q$INSERT INTO license_writing(license_id,writing_number_id,start_date,end_date) VALUES (93101,94011,'2024-01-01','2024-03-01')$q$),
        ('manager_contract', 'writing_number_id,sit_code,effective_start', false,
         $q$INSERT INTO manager_contract(level_code, writing_number_id,sit_code,effective_start,effective_end) VALUES ('FIELD',92001,'A','2016-01-01','2016-02-01')$q$),
        ('account_associate', 'account_id,manager_contract_id,role,start_date', false,
         $q$INSERT INTO account_associate(account_id,manager_contract_id,role,start_date) VALUES (90001,92001,'SELLER','2017-01-01')$q$),
        ('commission_beneficiary', 'associate_id,party_id,start_date', false,
         $q$INSERT INTO commission_beneficiary(associate_id,party_id,start_date) VALUES (92002,90002,'2017-01-02')$q$),
        ('geo_position', 'position_type,parent_position_id,name,start_date', true,
         $q$INSERT INTO geo_position(position_type,name,start_date) VALUES ('STATE','Georgia','2016-01-01')$q$),
        ('product_series', 'product_id,series_name', false,
         $q$INSERT INTO product_series(product_id,series_name) VALUES (90001,'Example Series')$q$),
        ('product_plan', 'series_id,plan_name', false,
         $q$INSERT INTO product_plan(series_id,plan_name,plan_code) VALUES (90001,'Plan A','OTHER-CODE')$q$),
        ('product_rider', 'plan_id,rider_name', false,
         $q$INSERT INTO product_rider(plan_id,rider_name) VALUES (90001,'Rider A')$q$),
        ('contract', 'contract_number,plan_id', false,
         $q$INSERT INTO contract(start_date, contract_number,plan_id) VALUES ('2016-01-01','EXAMPLE-1',90001)$q$),
        ('contract_party_role', 'contract_id,party_id,role,start_date', false,
         $q$INSERT INTO contract_party_role(contract_id,party_id,role,start_date) VALUES (90001,90001,'OWNER','2022-01-01')$q$),
        ('benefit_person', 'benefit_id,person_id,role,start_date', false,
         $q$INSERT INTO benefit_person(benefit_id,person_id,role,start_date) VALUES (90001,90001,'COVERED','2022-01-01')$q$),
        ('invoice', 'billing_account_id,number', false,
         $q$INSERT INTO invoice(billing_account_id,number) VALUES (91201,'EX-R076-1')$q$),
        ('invoice_detail', 'invoice_id,line_no', false,
         $q$INSERT INTO invoice_detail(invoice_id,line_no,subtotal) VALUES (93302,1,85)$q$),
        ('claim', 'contract_id,claim_number', false,
         $q$INSERT INTO claim(contract_id,claim_number) VALUES (90001,'EXAMPLE-CLAIM')$q$),
        ('county', 'state_code,county_code', false,
         $q$INSERT INTO county(state_code,county_code,name) VALUES ('NY','001','Other name')$q$),
        ('postal_area', 'county_id,zip_code', false,
         $q$INSERT INTO postal_area(county_id,zip_code) VALUES (97001,'10000')$q$),
        ('employee', 'person_id', false,
         $q$INSERT INTO employee(person_id,employee_number) VALUES (90001,'E2')$q$),
        ('employee', 'employee_number', false,
         $q$INSERT INTO employee(person_id,employee_number) VALUES (92002,'E1')$q$),
        ('material', 'material_name', false,
         $q$INSERT INTO material(material_name,description) VALUES ('Guide','Another description')$q$)
    ) AS expected(tbl, key_parts, nulls_equal, duplicate_sql)
    LOOP
        SELECT idx.relname INTO index_name
        FROM pg_index i JOIN pg_class idx ON idx.oid=i.indexrelid
        WHERE i.indrelid=to_regclass(format('insurance_eda.%I', k.tbl))
          AND i.indisunique AND i.indisvalid AND NOT i.indisprimary AND i.indpred IS NULL
          AND i.indnullsnotdistinct=k.nulls_equal
          AND ARRAY(SELECT pg_get_indexdef(i.indexrelid, n, true)
                    FROM generate_series(1,i.indnkeyatts) AS n ORDER BY n) = string_to_array(k.key_parts, ',');
        IF index_name IS NULL THEN RAISE EXCEPTION 'Missing Part I key on %(%)', k.tbl, k.key_parts; END IF;
        PERFORM pg_temp.expect_failure(k.tbl || ' alternate key ' || k.key_parts, k.duplicate_sql, '23505', index_name);
    END LOOP;
    RAISE NOTICE 'PASS: all 32 Part I alternate keys have their specified unique index and reject duplicate writes';
END $audit$;

SELECT pg_temp.expect_failure('Moving a duplicated contract number to the other plan',
    $$UPDATE contract SET plan_id=90001 WHERE contract_id=90002$$,'23505','contract_number_plan_key');
SELECT pg_temp.expect_failure('Moving a duplicated claim number to the other contract',
    $$UPDATE claim SET contract_id=90001 WHERE claim_id=95102$$,'23505','claim_contract_number_key');
SELECT pg_temp.expect_failure('A material assignment must identify an existing material',
    $$INSERT INTO associate_material(associate_id,material_id) VALUES (92001,-1)$$,'23503');
SELECT pg_temp.expect_failure('A company must supply its business code',
    $$INSERT INTO company(name) VALUES ('No code')$$,'23502');
DO $$ BEGIN
    IF (SELECT count(DISTINCT plan_id) FROM contract WHERE contract_number='EXAMPLE-1') <> 2
       OR (SELECT count(DISTINCT contract_id) FROM claim WHERE claim_number='EXAMPLE-CLAIM') <> 2
       OR (SELECT count(DISTINCT associate_id) FROM associate_material WHERE material_id=97001) <> 2 THEN
        RAISE EXCEPTION 'Scoped numbering or shared material assignments failed';
    END IF;
    RAISE NOTICE 'PASS: scoped contract and claim numbers, legal reuse across parents and shared material assignments';
END $$;

-- One day followed by an open interval for the same OWNER role.
UPDATE contract_party_role SET end_date='2022-01-02' WHERE contract_party_role_id=90001;
INSERT INTO contract_party_role(contract_id,party_id,role,start_date,end_date) VALUES (90001,90001,'OWNER','2022-01-02',NULL);
SELECT pg_temp.expect_failure('Zero-day contract_party_role insert',
    $$INSERT INTO contract_party_role(contract_id,party_id,role,start_date,end_date) VALUES (90001,90001,'OWNER','2026-01-01','2026-01-01')$$,'23514','contract_party_role_period');
SELECT pg_temp.expect_failure('Zero-day contract_party_role update',
    $$UPDATE contract_party_role SET end_date=start_date WHERE contract_party_role_id=90001$$,'23514','contract_party_role_period');
SELECT pg_temp.expect_failure('Reversed contract_party_role dates',
    $$UPDATE contract_party_role SET end_date=start_date-1 WHERE contract_party_role_id=90001$$,'23514','contract_party_role_period');
SELECT pg_temp.expect_failure('Missing contract_party_role start',
    $$UPDATE contract_party_role SET start_date=NULL WHERE contract_party_role_id=90001$$,'23502');

-- One day followed by an open interval for the same COVERED role.
UPDATE benefit_person SET end_date='2022-01-02' WHERE benefit_person_id=90001;
INSERT INTO benefit_person(benefit_id,person_id,role,start_date,end_date) VALUES (90001,90001,'COVERED','2022-01-02',NULL);
SELECT pg_temp.expect_failure('Zero-day benefit_person insert',
    $$INSERT INTO benefit_person(benefit_id,person_id,role,start_date,end_date) VALUES (90001,90001,'COVERED','2026-01-01','2026-01-01')$$,'23514','benefit_person_period');
SELECT pg_temp.expect_failure('Zero-day benefit_person update',
    $$UPDATE benefit_person SET end_date=start_date WHERE benefit_person_id=90001$$,'23514','benefit_person_period');
SELECT pg_temp.expect_failure('Reversed benefit_person dates',
    $$UPDATE benefit_person SET end_date=start_date-1 WHERE benefit_person_id=90001$$,'23514','benefit_person_period');
SELECT pg_temp.expect_failure('Missing benefit_person start',
    $$UPDATE benefit_person SET start_date=NULL WHERE benefit_person_id=90001$$,'23502');
DO $$ BEGIN
    IF (SELECT count(*) FROM contract_party_role WHERE contract_id=90001 AND party_id=90001 AND role='OWNER'
        AND (end_date=start_date+1 OR end_date IS NULL)) <> 2
       OR (SELECT count(*) FROM benefit_person WHERE benefit_id=90001 AND person_id=90001 AND role='COVERED'
        AND (end_date=start_date+1 OR end_date IS NULL)) <> 2 THEN
        RAISE EXCEPTION 'One-day and open role periods did not round-trip';
    END IF;
    RAISE NOTICE 'PASS: contract party roles and benefit persons have a required start and strictly positive or open periods';
END $$;

-- Verify the Part I relationships that are easy to lose when merging reference and assignment tables.
-- Create a series guideline before any plan is offered. The plan-specific guidelines remain separate.
INSERT INTO product_series(series_id,product_id,series_name) VALUES (98001,90001,'Series without plans');
INSERT INTO series_guideline(series_guideline_id,series_id,guideline_name,description)
VALUES (98001,98001,'Eligibility','Applies to every plan in the series');

-- A postal area can belong to different reporting positions in successive periods.
INSERT INTO geo_position_postal_area(geo_postal_id,postal_area_id,geo_position_id,start_date,end_date)
SELECT k.id, a.postal_area_id, k.pos, k.lo, k.hi
FROM postal_area a CROSS JOIN (VALUES
    (98001,92301,DATE '2021-01-01',DATE '2024-01-01'),
    (98002,92302,DATE '2024-01-01',NULL::date)
) k(id,pos,lo,hi) WHERE a.county_id=97001 AND a.zip_code='10000';

INSERT INTO phone_type(phone_type,description) VALUES ('OFFICE','Office telephone'),('MOBILE','Mobile telephone');
INSERT INTO associate_phone(phone_id,associate_id,phone_type,phone_number)
VALUES (98001,92001,'OFFICE','555-0100'),(98002,92001,'MOBILE','555-0101');
INSERT INTO agency_definition(definition_id,agency_id,definition) VALUES (98001,93001,'Illustrative agency definition');
INSERT INTO employee_position(employee_position_id,employee_id,geo_position_id,role,level_code,start_date)
SELECT 98001,employee_id,92301,'Coordinator','FIELD','2024-01-01' FROM employee WHERE employee_number='E1';
INSERT INTO coordinator_assignment(coordinator_id,geo_position_id,associate_id,role,level_code,start_date)
VALUES (98001,92301,92001,'Coordinator','FIELD','2024-01-01');
INSERT INTO coordinator_assistant(assistant_id,coordinator_id,assistant_person_id,name,start_date)
VALUES (98001,98001,90001,'Assistant',DATE '2024-01-01');
INSERT INTO associate_dba(dba_id,associate_id,business_name,start_date) VALUES (98001,92001,'Agency trade name','2016-01-01');
UPDATE writing_number SET dba_id=98001 WHERE writing_number_id=92001;
UPDATE invoice SET recipient_person_id=90001 WHERE invoice_id=93301;
UPDATE contract SET individual_company_id=90001 WHERE contract_id=90001;
UPDATE geo_position SET state_code='NY' WHERE geo_position_id=92301;
INSERT INTO billing_geography(billing_geo_id,billing_account_id,postal_area_id,geo_position_id,start_date)
SELECT 98001,91201,postal_area_id,92301,'2024-01-01' FROM postal_area WHERE county_id=97001 AND zip_code='10000';

DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM series_guideline g WHERE g.series_id=98001
                   AND NOT EXISTS (SELECT FROM product_plan p WHERE p.series_id=g.series_id))
       OR (SELECT array_agg(g.geo_position_id ORDER BY d.asof) FROM
           (VALUES (DATE '2023-12-31'),(DATE '2024-01-01')) d(asof)
           JOIN geo_position_postal_area g ON daterange(g.start_date,g.end_date,'[)') @> d.asof
           WHERE g.geo_postal_id IN (98001,98002)) IS DISTINCT FROM ARRAY[92301,92302]::bigint[]
       OR (SELECT count(*) FROM associate_phone p JOIN phone_type t USING(phone_type) WHERE p.associate_id=92001) <> 2
       OR NOT EXISTS (SELECT FROM agency_definition WHERE agency_id=93001 AND definition_id=98001)
       OR NOT EXISTS (SELECT FROM manager_contract m JOIN employee_position e USING(level_code)
                      JOIN coordinator_assignment c USING(level_code)
                      WHERE m.manager_contract_id=92001 AND e.employee_position_id=98001 AND c.coordinator_id=98001)
       OR NOT EXISTS (SELECT FROM coordinator_assistant WHERE assistant_id=98001 AND assistant_person_id=90001)
       OR NOT EXISTS (SELECT FROM writing_number WHERE writing_number_id=92001 AND dba_id=98001)
       OR NOT EXISTS (SELECT FROM invoice WHERE invoice_id=93301 AND recipient_person_id=90001)
       OR NOT EXISTS (SELECT FROM contract WHERE contract_id=90001 AND individual_company_id=90001)
       OR NOT EXISTS (SELECT FROM billing_geography b JOIN geo_position g USING(geo_position_id)
                      WHERE b.billing_geo_id=98001 AND g.state_code='NY') THEN
        RAISE EXCEPTION 'A Part I relationship failed its positive business lookup';
    END IF;
END $$;

SELECT pg_temp.expect_failure('R139 unknown level on a new manager version',
    $$INSERT INTO manager_contract(writing_number_id,sit_code,effective_start,level_code)
      VALUES (92001,'CHECK-LEVEL','2024-01-01','MISSING')$$,'23503','manager_contract_level_code_fkey');
SELECT pg_temp.expect_failure('R139 required level on a new manager version',
    $$INSERT INTO manager_contract(writing_number_id,sit_code,effective_start)
      VALUES (92001,'CHECK-LEVEL','2024-01-01')$$,'23502');
SELECT pg_temp.expect_failure('R055 unknown parent',
    $$UPDATE series_guideline SET series_id=-99999 WHERE series_guideline_id=98001$$,'23503','series_guideline_series_id_fkey');
SELECT pg_temp.expect_failure('R055 required parent',
    $$UPDATE series_guideline SET series_id=NULL WHERE series_guideline_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R122 unknown parent',
    $$UPDATE geo_position_postal_area SET postal_area_id=-99999 WHERE geo_postal_id=98001$$,'23503','geo_position_postal_area_postal_area_id_fkey');
SELECT pg_temp.expect_failure('R122 required parent',
    $$UPDATE geo_position_postal_area SET postal_area_id=NULL WHERE geo_postal_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R123 unknown parent',
    $$UPDATE geo_position_postal_area SET geo_position_id=-99999 WHERE geo_postal_id=98001$$,'23503','geo_position_postal_area_geo_position_id_fkey');
SELECT pg_temp.expect_failure('R123 required parent',
    $$UPDATE geo_position_postal_area SET geo_position_id=NULL WHERE geo_postal_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R135 unknown parent',
    $$UPDATE associate_phone SET associate_id=-99999 WHERE phone_id=98001$$,'23503','associate_phone_associate_id_fkey');
SELECT pg_temp.expect_failure('R135 required parent',
    $$UPDATE associate_phone SET associate_id=NULL WHERE phone_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R136 unknown parent',
    $$UPDATE associate_phone SET phone_type='MISSING' WHERE phone_id=98001$$,'23503','associate_phone_phone_type_fkey');
SELECT pg_temp.expect_failure('R136 required parent',
    $$UPDATE associate_phone SET phone_type=NULL WHERE phone_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R138 unknown parent',
    $$UPDATE agency_definition SET agency_id=-99999 WHERE definition_id=98001$$,'23503','agency_definition_agency_id_fkey');
SELECT pg_temp.expect_failure('R138 required parent',
    $$UPDATE agency_definition SET agency_id=NULL WHERE definition_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R140 unknown parent',
    $$UPDATE employee_position SET level_code='MISSING' WHERE employee_position_id=98001$$,'23503','employee_position_level_code_fkey');
SELECT pg_temp.expect_failure('R140 required parent',
    $$UPDATE employee_position SET level_code=NULL WHERE employee_position_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R141 unknown parent',
    $$UPDATE coordinator_assignment SET level_code='MISSING' WHERE coordinator_id=98001$$,'23503','coordinator_assignment_level_code_fkey');
SELECT pg_temp.expect_failure('R141 required parent',
    $$UPDATE coordinator_assignment SET level_code=NULL WHERE coordinator_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R142 unknown parent',
    $$UPDATE writing_number SET dba_id=-99999 WHERE writing_number_id=92001$$,'23503','writing_number_dba_id_fkey');
UPDATE writing_number SET dba_id=NULL WHERE writing_number_id=92001;
SELECT pg_temp.expect_failure('R143 unknown parent',
    $$UPDATE coordinator_assistant SET assistant_person_id=-99999 WHERE assistant_id=98001$$,'23503','coordinator_assistant_assistant_person_id_fkey');
SELECT pg_temp.expect_failure('R143 required parent',
    $$UPDATE coordinator_assistant SET assistant_person_id=NULL WHERE assistant_id=98001$$,'23502');
SELECT pg_temp.expect_failure('R144 unknown parent',
    $$UPDATE invoice SET recipient_person_id=-99999 WHERE invoice_id=93301$$,'23503','invoice_recipient_person_id_fkey');
UPDATE invoice SET recipient_person_id=NULL WHERE invoice_id=93301;
SELECT pg_temp.expect_failure('R145 unknown parent',
    $$UPDATE contract SET individual_company_id=-99999 WHERE contract_id=90001$$,'23503','contract_individual_company_id_fkey');
UPDATE contract SET individual_company_id=NULL WHERE contract_id=90001;
SELECT pg_temp.expect_failure('R146 unknown parent',
    $$UPDATE geo_position SET state_code='ZZ' WHERE geo_position_id=92301$$,'23503','geo_position_state_code_fkey');
UPDATE geo_position SET state_code=NULL WHERE geo_position_id=92301;
SELECT pg_temp.expect_failure('R147 unknown parent',
    $$UPDATE billing_geography SET geo_position_id=-99999 WHERE billing_geo_id=98001$$,'23503','billing_geography_geo_position_id_fkey');
UPDATE billing_geography SET geo_position_id=NULL WHERE billing_geo_id=98001;
DO $$ BEGIN RAISE NOTICE 'PASS: series guidance, dated postal reporting, agency and staff relationships, and optional endpoints'; END $$;

-- Exercise the previously permissive effective periods on the actual business tables.
UPDATE account_relation SET end_date=start_date+1;
SELECT pg_temp.expect_failure('Reject same-day account_relation episodes',
    $$UPDATE account_relation SET end_date=start_date$$,'23514','account_relation_period');
SELECT pg_temp.expect_failure('Reject reversed account_relation episodes',
    $$UPDATE account_relation SET end_date=start_date-1$$,'23514','account_relation_period');
UPDATE account_relation SET end_date=NULL;
UPDATE account_admin_assignment SET end_date=start_date+1;
SELECT pg_temp.expect_failure('Reject same-day account_admin_assignment episodes',
    $$UPDATE account_admin_assignment SET end_date=start_date$$,'23514','account_admin_assignment_period');
SELECT pg_temp.expect_failure('Reject reversed account_admin_assignment episodes',
    $$UPDATE account_admin_assignment SET end_date=start_date-1$$,'23514','account_admin_assignment_period');
UPDATE account_admin_assignment SET end_date=NULL;
UPDATE account_billing_admin SET end_date=start_date+1;
SELECT pg_temp.expect_failure('Reject same-day account_billing_admin episodes',
    $$UPDATE account_billing_admin SET end_date=start_date$$,'23514','account_billing_admin_period');
SELECT pg_temp.expect_failure('Reject reversed account_billing_admin episodes',
    $$UPDATE account_billing_admin SET end_date=start_date-1$$,'23514','account_billing_admin_period');
UPDATE account_billing_admin SET end_date=NULL;
UPDATE account_associate SET end_date=start_date+1;
SELECT pg_temp.expect_failure('Reject same-day account_associate episodes',
    $$UPDATE account_associate SET end_date=start_date$$,'23514','account_associate_period');
SELECT pg_temp.expect_failure('Reject reversed account_associate episodes',
    $$UPDATE account_associate SET end_date=start_date-1$$,'23514','account_associate_period');
UPDATE account_associate SET end_date=NULL;
UPDATE geo_position_postal_area SET end_date=start_date+1;
SELECT pg_temp.expect_failure('Reject same-day geo_position_postal_area episodes',
    $$UPDATE geo_position_postal_area SET end_date=start_date$$,'23514','geo_position_postal_area_period');
SELECT pg_temp.expect_failure('Reject reversed geo_position_postal_area episodes',
    $$UPDATE geo_position_postal_area SET end_date=start_date-1$$,'23514','geo_position_postal_area_period');
UPDATE geo_position_postal_area SET end_date=NULL;
DO $$ BEGIN RAISE NOTICE 'PASS: one-day, open, empty and reversed dates on real relationship rows'; END $$;

-- Round trip every previously unmapped attribute, including independent display and source names.
UPDATE account SET tax_id='000-018',activity_status='ACTIVE',industry='Textiles',
    plan_year_start='2024-02-29',plan_year_end='2025-02-28',activity_status_date='2024-01-02'
WHERE account_id=90001;
UPDATE billing_account SET tax_id='000-019',billing_phone='+1 212 555 0102 ext 9',
    online_billing_flag=false,activity_status_date='2024-01-03' WHERE billing_account_id=91201;
UPDATE contract SET coverage_type='Group',billing_method='Invoice',activity_status_date='2024-01-04'
WHERE contract_id=90001;
INSERT INTO customer(party_id,withholding_code) VALUES (90001,'W-03')
ON CONFLICT (party_id) DO UPDATE SET withholding_code=EXCLUDED.withholding_code;
UPDATE account_admin SET admin_last_name='de la Vega' WHERE admin_id=97001;
UPDATE product_plan SET ratebook_location_code=12.5 WHERE plan_id=90001;
UPDATE invoice_detail SET detail_id='0007-A' WHERE invoice_detail_id=93401;
UPDATE person SET name='Dr. Chen',first_name='Mei Lin',last_name='Chen-Wu' WHERE party_id=90001;
DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM account WHERE account_id=90001 AND
        (tax_id,activity_status,industry,plan_year_start,plan_year_end,activity_status_date) =
        ('000-018','ACTIVE','Textiles',DATE '2024-02-29',DATE '2025-02-28',DATE '2024-01-02'))
    OR NOT EXISTS (SELECT FROM billing_account WHERE billing_account_id=91201 AND
        (tax_id,billing_phone,online_billing_flag,activity_status_date)=
        ('000-019','+1 212 555 0102 ext 9',false,DATE '2024-01-03'))
    OR NOT EXISTS (SELECT FROM contract WHERE contract_id=90001 AND
        (coverage_type,billing_method,activity_status_date)=('Group','Invoice',DATE '2024-01-04'))
    OR NOT EXISTS (SELECT FROM customer JOIN person USING(party_id) WHERE party_id=90001 AND
        (withholding_code,name,first_name,last_name)=('W-03','Dr. Chen','Mei Lin','Chen-Wu'))
    OR NOT EXISTS (SELECT FROM account_admin WHERE admin_id=97001 AND admin_last_name='de la Vega')
    OR NOT EXISTS (SELECT FROM product_plan WHERE plan_id=90001 AND ratebook_location_code=12.5)
    OR NOT EXISTS (SELECT FROM invoice_detail WHERE invoice_detail_id=93401 AND detail_id='0007-A')
    THEN RAISE EXCEPTION 'Part I attribute round trip failed'; END IF;
END $$;
SELECT pg_temp.expect_failure('Reject reversed plan year',
    $$UPDATE account SET plan_year_end=plan_year_start-1 WHERE account_id=90001$$,'23514','account_plan_year_bounds');
SELECT pg_temp.expect_failure('Invalid billing boolean',
    $$UPDATE billing_account SET online_billing_flag='sometimes' WHERE billing_account_id=91201$$,'22P02');
SELECT pg_temp.expect_failure('Reject blank supplied family name',
    $$UPDATE person SET last_name=' ' WHERE party_id=90001$$,'23514','person_last_name_check');
DO $$ BEGIN RAISE NOTICE 'PASS: 13 report attributes, four atlas attributes and independent given/family names'; END $$;

-- Each of the 16 LIFE keys is accepted at its declared type and rejected at the wrong type.
DO $test$
DECLARE
    life jsonb := '{"investment_code":"002","declared_source_code":"A","interest_type":1,"principal":1250.50,
        "interest_rate":0.035,"accrued_interest":2.01,"billing_code":"B","paid_to_date":"2024-02-29",
        "last_activity_date":"2024-03-01","legal_last_name":"de Vries","legal_first_name":"Anne Marie",
        "legal_middle_initial":"Q","legal_name_change_reason":"Correction","cash_value":1220.78,
        "mortality":"Table A","pmr_d_fields":{"source_1":"001","source_2":2}}';
    k text;
    bad jsonb;
BEGIN
    UPDATE policy_extension SET product_specific_fields=life WHERE contract_id=95301 AND policy_type='LIFE';
    IF NOT FOUND OR (SELECT product_specific_fields FROM policy_extension WHERE contract_id=95301) IS DISTINCT FROM life
    THEN RAISE EXCEPTION 'LIFE detail did not round trip'; END IF;
    FOR k IN SELECT jsonb_object_keys(life) LOOP
        bad := jsonb_build_object(k, CASE WHEN jsonb_typeof(life->k)='number' THEN '"not a number"'::jsonb ELSE 'false'::jsonb END);
        PERFORM pg_temp.expect_failure('LIFE wrong type for '||k,
            format('UPDATE policy_extension SET product_specific_fields=%L WHERE contract_id=95301',bad),'23514','policy_detail_fields');
        PERFORM pg_temp.expect_failure('FLEX cannot use LIFE field '||k,
            format('UPDATE policy_extension SET product_specific_fields=%L WHERE contract_id=95302',jsonb_build_object(k,life->k)),
            '23514','policy_detail_fields');
    END LOOP;
    UPDATE policy_extension SET product_specific_fields='{"transit_one_flag":false}' WHERE contract_id=95302;
    IF NOT EXISTS (SELECT FROM policy_extension WHERE contract_id=95302 AND policy_type='FLEX'
                   AND product_specific_fields->'transit_one_flag'='false'::jsonb)
    THEN RAISE EXCEPTION 'FLEX false flag was lost'; END IF;
    FOR bad IN SELECT value FROM jsonb_array_elements(
        '[{"paid_to_date":"2023-02-29"},{"last_activity_date":"02/29/2024"},{"paid_to_date":null},
          {"unknown_code":"X"},{"transit_one_flag":true},[],null,"LIFE"]') LOOP
        PERFORM pg_temp.expect_failure('Invalid LIFE object '||bad::text,
            format('UPDATE policy_extension SET product_specific_fields=%L WHERE contract_id=95301',bad),'23514','policy_detail_fields');
    END LOOP;
END $test$;
SELECT pg_temp.expect_failure('FLEX needs a JSON boolean',
    $$UPDATE policy_extension SET product_specific_fields='{"transit_one_flag":"false"}' WHERE contract_id=95302$$,
    '23514','policy_detail_fields');
SELECT pg_temp.expect_failure('AH cannot receive an array',
    $$UPDATE policy_extension SET product_specific_fields='["other"]' WHERE contract_id=90001$$,'23514','policy_detail_fields');
SELECT pg_temp.expect_failure('Reclassification must clear incompatible attributes',
    $$UPDATE policy_extension SET policy_type='AH' WHERE contract_id=95301$$,'23514','policy_detail_fields');
UPDATE policy_extension SET policy_type='AH',product_specific_fields='{}' WHERE contract_id=95301;
DO $$ BEGIN RAISE NOTICE 'PASS: LIFE and FLEX field dictionary, type changes, ISO dates and AH detail'; END $$;

-- A12 consolidates three sources; A13 records a fourth flagged duplicate with its original fields.
INSERT INTO account_alias(account_id,source_system,source_record_id,original_payload) VALUES
 (90002,'PAY','01','{"employer":"A Co.","old_code":"0017"}'),
 (90002,'HR','02','{"name":"A Company","headcount":12}'),
 (90001,'LEGACY','03','{"title":"ACo","active":false}');
UPDATE account_alias SET account_id=90001 WHERE source_system IN ('PAY','HR');
INSERT INTO account_alias(account_id,source_system,source_record_id,original_payload)
VALUES (90001,'HR','04','{"name":"A Company","headcount":12}');
DO $test$
DECLARE attempt text;
BEGIN
    IF (SELECT count(*) FROM account_alias WHERE account_id=90001 AND source_system IN ('PAY','HR','LEGACY'))<>4
       OR (SELECT count(*) FROM account_alias WHERE source_system='HR' AND original_payload='{"name":"A Company","headcount":12}')<>2
       OR NOT EXISTS (SELECT FROM account_alias WHERE source_system='PAY' AND original_payload->>'old_code'='0017')
    THEN RAISE EXCEPTION 'Original source identities or payloads changed on consolidation'; END IF;
    FOREACH attempt IN ARRAY ARRAY['NULL', '''null''::jsonb', '''{}''::jsonb','''[]''::jsonb','''{"other":1}''::jsonb'] LOOP
        PERFORM pg_temp.expect_failure('Cannot replace evidence by '||attempt,
            'UPDATE account_alias SET original_payload='||attempt||' WHERE source_system=''PAY''','23514','alias_evidence_retained');
    END LOOP;
    FOREACH attempt IN ARRAY ARRAY['''null''','''{}''','''[]''','''{"name":null}'''] LOOP
        PERFORM pg_temp.expect_failure('Invalid source at insert',
            'INSERT INTO account_alias(account_id,source_system,source_record_id,original_payload) VALUES (90001,''T'',''1'','||attempt||')',
            '23514','alias_payload_present');
    END LOOP;
END $test$;
SELECT pg_temp.expect_failure('Omitting source payload',
    $$INSERT INTO account_alias(account_id,source_system,source_record_id) VALUES (90001,'T','1')$$,'23502');
SELECT pg_temp.expect_failure('Cannot relabel the original source',
    $$UPDATE account_alias SET source_record_id='other' WHERE source_system='PAY'$$,'23514','alias_evidence_retained');
SELECT pg_temp.expect_failure('Cannot delete original evidence',
    $$DELETE FROM account_alias WHERE source_system='PAY'$$,'23514','alias_evidence_retained');
SELECT pg_temp.expect_failure('Cannot truncate original evidence',
    $$TRUNCATE account_alias$$,'23514','alias_evidence_retained');
DO $$ BEGIN RAISE NOTICE 'PASS: A12/A13 preserve original evidence on consolidation, duplicate detection and destructive writes'; END $$;

-- Sale transaction date is the included first day. Its state and product must match the actual license.
INSERT INTO premium_sale(premium_sale_id,premium_id,selling_manager_contract_id,license_writing_id,sale_state,start_date)
VALUES (98200,92101,92003,98103,'GA','2019-12-31');
SET CONSTRAINTS ALL IMMEDIATE;
SELECT pg_temp.expect_failure('Exclusive authorization end',
    $$UPDATE premium_sale SET start_date='2020-01-01' WHERE premium_sale_id=98200$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Sale before first authorized day',
    $$UPDATE premium_sale SET start_date='2016-12-31' WHERE premium_sale_id=98200$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Expired authorization at booking',
    $$INSERT INTO premium_sale(premium_id,selling_manager_contract_id,license_writing_id,sale_state,start_date)
      VALUES (92101,92003,98103,'GA','2026-02-01')$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Another seller authorization',
    $$UPDATE premium_sale SET license_writing_id=98101 WHERE premium_sale_id=98200$$,'23514','sale_booking_authorized');
-- Same owner and license, but a distinct writing number: the actual seller number must match.
INSERT INTO license_writing(license_writing_id,license_id,writing_number_id,start_date,end_date)
VALUES (98104,98001,94011,'2017-01-01','2020-01-01');
SELECT pg_temp.expect_failure('A second number held by the same person cannot authorize this sale',
    $$UPDATE premium_sale SET license_writing_id=98104 WHERE premium_sale_id=94301$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Sale in another state',
    $$UPDATE premium_sale SET sale_state='NY' WHERE premium_sale_id=98200$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Missing sale authorization',
    $$UPDATE premium_sale SET license_writing_id=NULL WHERE premium_sale_id=98200$$,'23502');
SELECT pg_temp.expect_failure('Cannot shorten historical authorization past booking',
    $$UPDATE license_writing SET end_date='2019-12-31' WHERE license_writing_id=98103$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Regulator product change disagrees with booked sale',
    $$UPDATE license SET product_id=pg_temp.fixture_product('LIFE') WHERE license_id=98003$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Regulator state change disagrees with booked sale',
    $$UPDATE license SET issuing_state='FL' WHERE license_id=98003$$,'23514','sale_booking_authorized');
SELECT pg_temp.expect_failure('Plan series product change disagrees with booked sale',
    $$UPDATE product_series SET product_id=pg_temp.fixture_product('LIFE'),series_name='Reassigned test series' WHERE series_id=90001$$,'23514','sale_booking_authorized');
DO $$ BEGIN RAISE NOTICE 'PASS: sale booking uses the seller writing number, product, state and transaction-day authorization'; END $$;

-- Two identical downloads create two observations of one version; an ETL retry reuses its event.
SELECT record_asset_capture('test/fetch/1',90001,repeat('a',64),'2026-01-01 00:00Z','urn:test:survey');
SELECT record_asset_capture('test/fetch/2',90001,repeat('a',64),'2026-01-02 00:00Z','urn:test:survey');
SELECT record_asset_capture('test/fetch/2',90001,repeat('a',64),'2026-01-02 00:00Z','urn:test:survey');
INSERT INTO asset_version(asset_version_id,asset_id,version_label,retrieved_at,storage_uri,media_type,sha256)
VALUES (98201,90001,'v2','2026-01-03 00:00Z','lake://demo/public/v2.csv','text/csv',repeat('b',64));
SELECT record_asset_capture('test/fetch/3',90001,repeat('b',64),'2026-01-03 00:00Z','urn:test:survey');
DO $$ BEGIN
    IF (SELECT array_agg(asset_version_id ORDER BY captured_at) FROM asset_capture WHERE event_key LIKE 'test/fetch/%')
         IS DISTINCT FROM ARRAY[90001,90001,98201]::bigint[]
    THEN RAISE EXCEPTION 'Acquisition history did not preserve repeated bytes and changed content'; END IF;
END $$;
SELECT pg_temp.expect_failure('An event ID cannot be reused for a new time',
    $$SELECT record_asset_capture('test/fetch/2',90001,repeat('a',64),'2026-01-03 00:00Z','urn:test:survey')$$,
    '23514','capture_event_identity');
SELECT pg_temp.expect_failure('An event ID cannot be reused for new bytes',
    $$SELECT record_asset_capture('test/fetch/2',90001,repeat('b',64),'2026-01-02 00:00Z','urn:test:survey')$$,
    '23514','capture_event_identity');
SELECT pg_temp.expect_failure('Unknown observed bytes have no version',
    $$SELECT record_asset_capture('test/fetch/4',90001,repeat('c',64),'2026-01-04 00:00Z','urn:test:survey')$$,
    '23503','capture_version_digest_fk');
SELECT pg_temp.expect_failure('Referenced digest is pinned',
    $$UPDATE asset_version SET sha256=repeat('c',64) WHERE asset_version_id=90001$$,'23503','capture_version_digest_fk');
SELECT pg_temp.expect_failure('Cannot discard a repeated acquisition',
    $$DELETE FROM asset_capture WHERE event_key='test/fetch/2'$$,'23514','capture_history_retained');
DO $$ BEGIN RAISE NOTICE 'PASS: one version per content digest, distinct immutable fetch events and idempotent replay'; END $$;

-- Wholly unapplied receipts associated with contract 90001, as shown in the report.
SELECT r.remittance_id, r.amount
FROM insurance_eda.remittance_contract AS rc
JOIN insurance_eda.remittance AS r USING (remittance_id)
WHERE rc.contract_id = 90001
  AND NOT EXISTS (
      SELECT 1 FROM insurance_eda.remittance_application AS a
      WHERE a.remittance_id = r.remittance_id
  )
ORDER BY r.remittance_id;
ROLLBACK;

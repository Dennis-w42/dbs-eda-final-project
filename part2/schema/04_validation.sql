-- PostgreSQL 15 functional and negative tests. No external or real person data.
-- Run after 01_schema.sql. All test records are rolled back.
BEGIN;
SET search_path TO insurance_eda, public;
INSERT INTO company(company_id,name,legacy_code) VALUES (90001,'Demo Company','DEMO');
INSERT INTO party(party_id,party_type) VALUES (90001,'PERSON'),(90002,'ORGANIZATION');
INSERT INTO person(party_id,name) VALUES (90001,'Illustrative Person');
INSERT INTO organization(party_id,legal_name) VALUES (90002,'Illustrative Trust');
INSERT INTO account(account_id,company_id,name) VALUES (90001,90001,'Example Account'),(90002,90001,'Other Account');
INSERT INTO account_member(membership_id,account_id,person_id,start_date,end_date) VALUES
 (90001,90001,90001,'2022-01-01','2023-01-01'),
 (90002,90002,90001,'2022-07-01',NULL),
 (90003,90001,90001,'2024-01-01',NULL);
INSERT INTO product(product_id,line_of_business) VALUES (90001,'Example Health');
INSERT INTO product_series(series_id,product_id,series_name) VALUES (90001,90001,'Example Series');
INSERT INTO product_plan(plan_id,series_id,plan_name,plan_code) VALUES
 (90001,90001,'Plan A','A'),(90002,90001,'Plan B','B');
INSERT INTO product_rider(rider_id,plan_id,rider_name) VALUES (90001,90001,'Rider A');
INSERT INTO contract(contract_id,contract_number,plan_id,account_id) VALUES
 (90001,'EXAMPLE-1',90001,90001),(90002,'EXAMPLE-2',90002,NULL);
INSERT INTO contract_party_role(contract_party_role_id,contract_id,party_id,role) VALUES
 (90001,90001,90001,'OWNER'),(90002,90001,90002,'PAYER');
INSERT INTO contract_benefit(benefit_id,contract_id,plan_id,rider_id,benefit_type) VALUES
 (90001,90001,90001,90001,'RIDER'),(90002,90002,90002,NULL,'BASE');
INSERT INTO benefit_person(benefit_person_id,benefit_id,person_id,role) VALUES (90001,90001,90001,'COVERED');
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
    INSERT INTO contract_benefit(benefit_id,contract_id,plan_id,rider_id,benefit_type) VALUES (90003,90002,90002,90001,'BAD RIDER');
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
ROLLBACK;

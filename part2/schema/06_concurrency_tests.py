"""Repeat the NIDDK example and exercise five interleavings in an isolated schema."""
import argparse
from datetime import datetime
import json
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path
from time import monotonic, sleep
from uuid import uuid4

import psycopg
from psycopg import sql

HERE = Path(__file__).resolve().parent


def script_in_schema(filename, namespace):
    # Both release scripts name the project schema explicitly, including function search paths.
    return (HERE / filename).read_text(encoding="utf-8").replace("insurance_eda", namespace)


def article_results(conn, namespace):
    cursor = conn.execute(script_in_schema("05_niddk_product_example.sql", namespace))
    rows = []
    while True:
        if cursor.description:
            rows.extend(cursor.fetchall())
        if not cursor.nextset():
            return rows


def check_article(conn, namespace):
    lake = HERE.parent / "lake"
    assets = {a["asset_id"]: a for a in json.loads((lake / "manifest.json").read_text())["assets"]}
    raw = assets["risk_factors_type2_unstructured-original"]
    derived = assets["risk_factors_type2_unstructured-derived"]
    assert raw["source_url"] == derived["source_url"]
    label = "html-20261118T085929Z"
    product_id = conn.execute("""
        INSERT INTO product(line_of_business, description) VALUES ('AH', 'Existing AH product')
        RETURNING product_id
    """).fetchone()[0]
    # The text derivative shares even the version label, product and link role with the HTML.
    derived_id = conn.execute("""
        INSERT INTO data_asset(manifest_asset_key,title,publisher,source_uri,owner_team,classification)
        VALUES (%s,%s,'NIDDK',%s,'Test','PUBLIC') RETURNING asset_id
    """, (derived["asset_id"], derived["title"], derived["source_url"])).fetchone()[0]
    derived_version = conn.execute("""
        INSERT INTO asset_version(asset_id,version_label,retrieved_at,storage_uri,media_type,sha256,byte_size)
        VALUES (%s,%s,%s,%s,'text/plain',%s,%s) RETURNING asset_version_id
    """, (derived_id, label, derived["accessed_at_utc"], "lake/" + derived["relative_path"],
          derived["sha256"], derived["size_bytes"])).fetchone()[0]
    conn.execute("""
        INSERT INTO asset_business_link(asset_version_id,product_id,link_role,link_basis)
        VALUES (%s,%s,'EDUCATIONAL_CONTEXT','Derived text fixture')
    """, (derived_version, product_id))

    catalog_sql = """
        SELECT a.asset_id, v.asset_version_id, l.link_id, l.product_id, v.sha256
        FROM data_asset a JOIN asset_version v USING (asset_id) JOIN asset_business_link l USING (asset_version_id)
        WHERE a.manifest_asset_key=%s
    """
    derivative_before = conn.execute(catalog_sql, (derived["asset_id"],)).fetchall()
    html = (lake / raw["relative_path"]).read_bytes()
    digest = sha256(html).hexdigest()
    assert (digest, len(html)) == (raw["sha256"], raw["size_bytes"])
    expected = (raw["title"], label, datetime.fromisoformat(raw["accessed_at_utc"]).replace(tzinfo=None),
                "lake/" + raw["relative_path"], len(html), digest, "AH", "Existing AH product", "EDUCATIONAL_CONTEXT")

    def check_lookup():
        if article_results(conn, namespace) != [expected]:
            raise AssertionError("The query must return exactly the packaged HTML with its AH link")
        records = conn.execute(catalog_sql, (raw["asset_id"],)).fetchall()
        if len(records) != 1 or records[0][3:] != (product_id, digest):
            raise AssertionError("Incorrect raw version or AH product association")
        return records[0]

    first = check_lookup()
    if first[0] == derived_id or check_lookup() != first:
        raise AssertionError("Repeat registration changed the raw asset, version or link")
    # Simulate a v7 row with the complete snapshot but no manifest key.
    conn.execute("UPDATE data_asset SET manifest_asset_key=NULL WHERE asset_id=%s", (first[0],))
    if check_lookup() != first:
        raise AssertionError("An exact legacy snapshot should retain all its identifiers")

    # Refuse inconsistent or ambiguous legacy data without committing a new asset or link.
    def expect_registration_failure(error_class, message):
        try:
            article_results(conn, namespace)
        except error_class as exc:
            conn.execute("ROLLBACK")
            if message not in str(exc):
                raise AssertionError(f"Unexpected registration failure: {exc}") from exc
        else:
            raise AssertionError("Inconsistent catalog registration unexpectedly succeeded")

    conn.execute("UPDATE data_asset SET source_uri='urn:test:other' WHERE asset_id=%s", (first[0],))
    expect_registration_failure(psycopg.errors.RaiseException, "different source URI")
    conn.execute("UPDATE data_asset SET source_uri=%s WHERE asset_id=%s", (raw["source_url"], first[0]))
    conn.execute("UPDATE asset_version SET byte_size=1 WHERE asset_version_id=%s", (first[1],))
    expect_registration_failure(psycopg.errors.RaiseException, "conflicts with the packaged snapshot")
    conn.execute("UPDATE asset_version SET byte_size=%s WHERE asset_version_id=%s", (len(html), first[1]))

    twin = conn.execute("""
        INSERT INTO data_asset(title,publisher,source_uri,owner_team,classification)
        SELECT title,publisher,source_uri,owner_team,classification FROM data_asset WHERE asset_id=%s
        RETURNING asset_id
    """, (first[0],)).fetchone()[0]
    conn.execute("""
        INSERT INTO asset_version(asset_id,version_label,retrieved_at,storage_uri,media_type,sha256,byte_size)
        SELECT %s,version_label,retrieved_at,storage_uri,media_type,sha256,byte_size
        FROM asset_version WHERE asset_version_id=%s
    """, (twin, first[1]))
    conn.execute("""
        INSERT INTO asset_business_link(asset_version_id,product_id,link_role,link_basis)
        SELECT asset_version_id,%s,'EDUCATIONAL_CONTEXT','Mirror fixture'
        FROM asset_version WHERE asset_id=%s
    """, (product_id, twin))
    # Even a byte-identical mirror with the same product and version label cannot leak into the lookup.
    if check_lookup() != first:
        raise AssertionError("A mirror shadowed the authoritative manifest asset")
    try:
        conn.execute("UPDATE data_asset SET manifest_asset_key=%s WHERE asset_id=%s", (raw["asset_id"], twin))
    except psycopg.errors.UniqueViolation as exc:
        if exc.diag.constraint_name != "data_asset_manifest_asset_key_key":
            raise
    else:
        raise AssertionError("A manifest asset key was assigned twice")
    conn.execute("UPDATE data_asset SET manifest_asset_key=NULL WHERE asset_id=%s", (first[0],))
    expect_registration_failure(psycopg.errors.RaiseException, "Multiple unkeyed assets")
    conn.execute("""DELETE FROM asset_business_link USING asset_version v
                    WHERE asset_business_link.asset_version_id=v.asset_version_id AND v.asset_id=%s""", (twin,))
    conn.execute("DELETE FROM asset_version WHERE asset_id=%s", (twin,))
    conn.execute("DELETE FROM data_asset WHERE asset_id=%s", (twin,))
    if check_lookup() != first or conn.execute(catalog_sql, (derived["asset_id"],)).fetchall() != derivative_before:
        raise AssertionError("The raw or derived record changed during conflict handling")
    # Preserve two real bases and two distinct fetches of the same bytes. Replaying the
    # packaged acquisition still yields exactly one article/product and no third event.
    conn.execute("""
        INSERT INTO asset_business_link(asset_version_id,product_id,link_role,link_basis)
        VALUES (%s,%s,'EDUCATIONAL_CONTEXT','Second independent test basis')
    """, (first[1], product_id))
    conn.execute("SELECT record_asset_capture(%s,%s,%s,%s,%s)",
                 ("synthetic-refetch", first[0], digest, "2026-11-19T08:59:29Z", raw["source_url"]))
    for _ in range(2):
        if article_results(conn, namespace) != [expected]:
            raise AssertionError("Multiple bases or fetches multiplied the NIDDK result")
    if conn.execute("SELECT count(*) FROM asset_capture WHERE asset_version_id=%s", (first[1],)).fetchone() != (2,):
        raise AssertionError("Repeat registration fabricated or lost an acquisition")
    lookup = script_in_schema("05_niddk_product_example.sql", namespace).partition("-- Read-only lookup.")[2]
    lookup = lookup[lookup.index("SELECT a.title"):]
    with conn.transaction(force_rollback=True):
        conn.execute("UPDATE asset_business_link SET link_role='OTHER' WHERE asset_version_id=%s", (first[1],))
        if conn.execute(lookup).fetchall():
            raise AssertionError("A mirror, a derivative or a different role supplied a false product match")
    counts = conn.execute("""
        SELECT (SELECT count(*) FROM data_asset), (SELECT count(*) FROM asset_version),
               (SELECT count(*) FROM asset_business_link), (SELECT count(*) FROM product)
    """).fetchone()
    if counts != (2, 2, 3, 1):
        raise AssertionError(f"Unexpected catalog totals after repeat registrations: {counts}")
    print("PASS: shared-URI NIDDK lookup, repeat registration, legacy adoption conflicts, multiple bases and repeated fetches")


def seed_races(conn):
    # The coverage races and commission races use different premium rows.
    with conn.transaction():
        conn.execute("""
            INSERT INTO product_series(series_id, product_id, series_name)
                SELECT 10, product_id, 'Test series' FROM product WHERE line_of_business='AH';
            INSERT INTO product_plan(plan_id, series_id, plan_name, plan_code) VALUES (10,10,'Test plan','T');
            INSERT INTO contract(start_date, contract_id,contract_number,plan_id,status)
                VALUES ('2016-01-01',1,'T1',10,'COMPLETED'),('2016-01-01',2,'T2',10,'DRAFT'),('2016-01-01',3,'T3',10,'COMPLETED');
            INSERT INTO policy_extension(contract_id,policy_type) VALUES (1,'AH'),(2,'AH'),(3,'AH');
            INSERT INTO contract_benefit(start_date, benefit_id,contract_id,plan_id,benefit_type)
                VALUES ('2016-01-01',11,1,10,'BASE'),('2016-01-01',12,2,10,'BASE'),('2016-01-01',13,3,10,'BASE');
            INSERT INTO contract_premium(premium_id,benefit_id,amount)
                VALUES (101,11,10),(102,11,10),(103,12,20),(104,13,30);

            INSERT INTO company(company_id,name,company_code) VALUES (1,'Test company','TEST');
            INSERT INTO party(party_id,party_type) VALUES (1,'PERSON'),(2,'PERSON');
            INSERT INTO person(party_id,name) VALUES (1,'Seller'),(2,'Manager');
            INSERT INTO associate(associate_id,person_id) VALUES (1,1),(2,2);
            INSERT INTO writing_number(writing_number_id,associate_id,company_id,number)
                VALUES (1,1,1,'S'),(2,2,1,'M');
            INSERT INTO reporting_level(level_code,level_name,level_abbreviation) VALUES ('FIELD','Field reporting','FLD');
            INSERT INTO manager_contract(level_code, manager_contract_id,writing_number_id,sit_code,
                                         effective_start,parent_manager_contract_id)
                VALUES ('FIELD',2,2,'0','2016-01-01',NULL),('FIELD',1,1,'0','2016-01-01',2);
            INSERT INTO government_agency(agency_id,name) VALUES (1,'Fixture regulator');
            INSERT INTO license(license_id,associate_id,agency_id,product_id,issuing_state,license_no,start_date)
                SELECT 1,1,1,product_id,'GA','SEED','2016-01-01' FROM product WHERE line_of_business='AH';
            INSERT INTO license_writing(license_writing_id,license_id,writing_number_id,start_date)
                VALUES (1,1,1,'2016-01-01');
            INSERT INTO premium_sale(premium_id,selling_manager_contract_id,license_writing_id,sale_state,start_date)
                VALUES (104,1,1,'GA','2017-01-01');
            INSERT INTO commission_allocation(commission_allocation_id,premium_id,manager_contract_id,
                                              amount,period_start,period_end)
                VALUES (501,104,2,1,'2017-01-01','2017-02-01'),(502,104,2,1,'2017-01-01','2017-02-01');
            INSERT INTO commission_beneficiary(beneficiary_id,associate_id,party_id,start_date)
                VALUES (601,2,1,'2017-01-01');
        """)


def run_case(first, second, label, winning_sql, conflicting_sql, constraint, final_check):
    def contender():
        statement_finished = False
        try:
            with second.transaction():
                second.execute(conflicting_sql)
                statement_finished = True
        except psycopg.errors.CheckViolation as exc:
            if statement_finished and exc.diag.constraint_name == constraint:
                return
            raise
        raise AssertionError(f"{label}: second transaction committed")

    with ThreadPoolExecutor(max_workers=1) as pool:
        with first.transaction():
            first.execute(winning_sql)
            pending = pool.submit(contender)
            deadline = monotonic() + 10
            while not first.execute(
                "SELECT pg_backend_pid() = ANY(pg_blocking_pids(%s))", (second.info.backend_pid,)
            ).fetchone()[0]:
                if pending.done():
                    pending.result()
                    raise AssertionError(f"{label}: second session finished before the first committed")
                if monotonic() >= deadline:
                    raise TimeoutError(f"{label}: no lock wait observed")
                sleep(0.025)
        # Leaving the transaction commits the first writer before waiting for the second.
        pending.result(timeout=25)
    if first.execute(final_check).fetchone() != (True,):
        raise AssertionError(f"{label}: unexpected final state")
    print(f"PASS: {label} ({constraint})")


def run(dsn):
    namespace = "p2_race_" + uuid4().hex
    name = sql.Identifier(namespace)
    with psycopg.connect(dsn, autocommit=True) as first, psycopg.connect(dsn, autocommit=True) as second:
        first.execute(sql.SQL("CREATE SCHEMA {}").format(name))
        try:
            first.execute(script_in_schema("01_schema.sql", namespace))
            for conn in (first, second):
                conn.execute(sql.SQL("SET search_path TO {}, public").format(name))
                conn.execute("SET default_transaction_isolation TO 'read committed'")
                conn.execute("SET statement_timeout TO '20s'")
            check_article(first, namespace)
            seed_races(first)
            run_case(first, second, "last two premiums",
                     "DELETE FROM contract_premium WHERE premium_id=101",
                     "DELETE FROM contract_premium WHERE premium_id=102", "benefit_has_premium",
                     "SELECT array_agg(premium_id) = ARRAY[102]::bigint[] FROM contract_premium WHERE benefit_id=11")
            run_case(first, second, "completion versus removal of the last benefit",
                     "UPDATE contract SET status='COMPLETED' WHERE contract_id=2",
                     "DELETE FROM contract_premium WHERE premium_id=103; DELETE FROM contract_benefit WHERE benefit_id=12",
                     "completed_contract_has_benefit",
                     """SELECT EXISTS (SELECT FROM contract JOIN contract_benefit USING(contract_id)
                            JOIN contract_premium USING(benefit_id)
                            WHERE contract_id=2 AND status='COMPLETED' AND benefit_id=12 AND premium_id=103)""")
            run_case(first, second, "payment versus entitlement cutoff",
                     """INSERT INTO commission_beneficiary_payment(payment_id,beneficiary_id,commission_allocation_id,amount,payment_date)
                        VALUES (701,601,501,1,'2017-01-20')""",
                     "UPDATE commission_beneficiary SET end_date='2017-01-20' WHERE beneficiary_id=601",
                     "beneficiary_payment_period",
                     """SELECT EXISTS (SELECT FROM commission_beneficiary_payment JOIN commission_beneficiary USING(beneficiary_id)
                                       WHERE payment_id=701 AND end_date IS NULL)""")
            run_case(first, second, "payment versus allocation reassignment",
                     """INSERT INTO commission_beneficiary_payment(payment_id,beneficiary_id,commission_allocation_id,amount,payment_date)
                        VALUES (702,601,502,1,'2017-01-20')""",
                     "UPDATE commission_allocation SET manager_contract_id=1 WHERE commission_allocation_id=502",
                     "beneficiary_payment_associate",
                     """SELECT EXISTS (SELECT FROM commission_beneficiary_payment JOIN commission_allocation USING(commission_allocation_id)
                                       WHERE payment_id=702 AND manager_contract_id=2)""")
            run_case(first, second, "sale booking versus authorization cutoff",
                     """INSERT INTO premium_sale(premium_sale_id,premium_id,selling_manager_contract_id,
                                                license_writing_id,sale_state,start_date)
                        VALUES (801,104,1,1,'GA','2018-01-01')""",
                     "UPDATE license_writing SET end_date='2018-01-01' WHERE license_writing_id=1",
                     "sale_booking_authorized",
                     """SELECT EXISTS (SELECT FROM premium_sale s JOIN license_writing w USING(license_writing_id)
                                       WHERE s.premium_sale_id=801 AND w.end_date IS NULL)""")
        finally:
            first.rollback()
            first.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(name))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default="", help="PostgreSQL connection string (defaults to standard PG environment variables)")
    run(parser.parse_args().dsn)

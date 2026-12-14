# Logical schema design and optimization

## Scope and target

The target is PostgreSQL 15. `01_schema.sql` maps the core insurance entities and relationships from Part I, and adds a governed lake catalog and an aggregate-observation bridge. The companion dictionary lists all tables, fields, keys, nullability and table constraints. The database contains 103 domain and catalog tables plus one internal table that coordinates allocation, coverage and beneficiary-payment checks. The validation uses synthetic business records. The SQL uses PostgreSQL identities, JSONB, partial indexes, check constraints and transactional DDL. It is supplied to make the logical model precise and executable; the instructor does not require production deployment.

## Reproduce the schema checks

From the archive root, set `PGDATABASE` and the login settings for an empty PostgreSQL 15 database. Use a role that can create scratch schemas and install `btree_gist` if the extension is missing.

```sh
psql -X -v ON_ERROR_STOP=1 -f schema/01_schema.sql
psql -X -v ON_ERROR_STOP=1 -f schema/04_validation.sql
psql -X -v ON_ERROR_STOP=1 -f schema/07_part1_audit.sql
psql -X -v ON_ERROR_STOP=1 -f schema/05_niddk_product_example.sql
```

Expect 23 functional PASS notices, two Part I audit PASS notices and one NIDDK article-to-product result. The example commits its catalog records and can be rerun. The functional tests roll back their fixtures. Run `python3 schema/build_schema.py` to regenerate the DDL and data dictionary.

To run the repeatability and concurrency suite with the same login settings, install Psycopg 3 in a Python virtual environment.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install 'psycopg[binary]>=3.1,<4'
.venv/bin/python schema/06_concurrency_tests.py
```

The runner also accepts `--dsn`. Expect six PASS lines, including the NIDDK repeatability case and five two-session cases.

## How the ER model became relations

- Core entities map to tables with stable identifiers. Parties share a superclass key; `person` and `organization` refer to `party`, and `customer` is a role of a person. A trust can therefore be an organization and payer without being falsely represented as a person. Four deferred foreign keys enforce the declared subtype on every committed party.
- Many-to-many and role/period-dependent relationships become independent tables. Examples include `account_member`, `account_billing`, `account_associate`, `contract_party_role`, `benefit_person`, `license_writing`, and `remittance_application`. They avoid repeating arrays or embedding several roles in one record. Interval rows preserve historical episodes rather than overwriting an employer or role. Separate surrogate identifiers on episodes, including `license_writing`, allow repeat authorization periods.
- Policies, benefits, and people are independent: a contract can have multiple benefits and each benefit can have multiple covered people. `contract_benefit` carries `plan_id` as a deliberate duplicate to support composite foreign keys proving that a rider belongs to the contract's plan. `claim_benefit` carries `contract_id` for composite foreign keys that enforce that claim and benefit belong to the same contract. These columns are controlled denormalizations and cannot disagree with their referenced parents. The narrower surrogate key remains the row identifier.
- Commission follows the selling manager contract and its contractual upline. Geographic production follows the seller's effective position and its parents. The two attribution paths meet at the premium. Their units, eligible recipients and totals are independent.

## Relationship and period coverage

The Part I entity and relationship register contains 99 conceptual entities and 147 relationships. The insurance schema has 97 tables. Three mutually exclusive policy-detail entities share one typed table. Six lake catalog tables and one internal validation table bring the database total to 104. The complete executable mapping is in schema/07_part1_audit.sql. Each R-number identifies the physical child column, parent key, optionality and any identifying or one-child restriction. The two typed party keys, the claimant-only endpoint and the three policy-detail types are called out in that file. Minimum benefit and premium counts have transaction and concurrency tests in 04 and 06.

| Part I rules | Business fact stored in the relational model |
|---|---|
| R055 | A named series guideline is attached directly to the series, including before its first plan exists. Plan and rider guidance retain their own scope. |
| R122–R123 | A postal area and a reporting position are joined by a dated assignment. The tests query the position on either side of a reassignment date. |
| R135–R136, R138 | Each associate telephone references its owner and telephone type. Each agency definition references its publishing agency. |
| R139–R141 | Manager-contract versions, employee positions and coordinator assignments reference the same reporting-level dictionary. A manager's reporting level is fixed for that version. |
| R142–R145 | Writing numbers can identify a DBA. A coordinator assistant identifies a person. Invoices can identify a recipient, and contracts can identify an individual company. |
| R146–R147 | A geographic position can reference a state. A billing geography can identify a reporting position as well as its mandatory postal area. |

The audit enumerates 34 effective periods and two allocation or credit reporting periods. For each, it exercises the stored date checks against a one-day interval, equal bounds, reversed bounds, a missing end, a missing start and two missing bounds. The customer role permits two unknown dates. The remaining 33 effective periods require a start and allow an open end. Commission and production reporting require both bounds. Lake population observations use inclusive reporting dates and can represent a single day.

The 13 report attributes and four atlas-only fields have same-name physical columns. schema/field_mapping.md documents their types, independent name components, the 16 LIFE attributes, the FLEX flag, A12/A13 provenance, booking-date license checks and capture-event identity. The same crosswalk appears in the generated dictionary and the main report.

The SQL suite also writes actual business rows. It checks the four dated account relationships and postal assignments, tests valid, missing and unknown parents on the restored links, and verifies that an optional reference can be cleared. The 32 alternate business keys are checked against named unique indexes and duplicate writes in 04_validation.sql.

## Alternate keys from the submitted Part I model

Section 3 of the Part I report lists 32 alternate keys across 31 entities. Employee has two independent keys. The names below are the physical column names in this schema. Each row denotes one unique key. For Account, the company ID is compared directly and the two names and five address components use the A14 normalization rule.

| Part I entity | Alternate key in PostgreSQL |
|---|---|
| Company | company_code |
| Account | company_id, account_name, account_name2, location_address1, location_address2, location_city, location_state, location_zip |
| AccountAlias | source_system, source_record_id |
| AccountRelation | member_account_id, master_account_id, relation_type, start_date |
| BillingAccount | billing_name, billing_name2, billing_address |
| AccountBilling | account_id, billing_account_id, product_id, employee_group, start_date |
| Product | line_of_business |
| AccountAdminAssignment | account_id, admin_id, role, start_date |
| AccountMember | person_id, account_id, start_date |
| AccountBillingAdmin | billing_account_id, admin_id, role, start_date |
| Associate | person_id |
| WritingNumber | company_id, number |
| License | agency_id, issuing_state, license_no, product_id, start_date |
| LicenseWriting | license_id, writing_number_id, start_date |
| ManagerContract | writing_number_id, sit_code, effective_start |
| AccountAssociate | account_id, manager_contract_id, role, start_date |
| CommissionBeneficiary | associate_id, party_id, start_date |
| GeoPosition | position_type, parent_position_id, name, start_date |
| ProductSeries | product_id, series_name |
| ProductPlan | series_id, plan_name |
| ProductRider | plan_id, rider_name |
| Contract | contract_number, plan_id |
| ContractPartyRole | contract_id, party_id, role, start_date |
| BenefitPerson | benefit_id, person_id, role, start_date |
| Invoice | billing_account_id, number |
| InvoiceDetail | invoice_id, line_no |
| Claim | contract_id, claim_number |
| County | state_code, county_code |
| PostalArea | county_id, zip_code |
| Employee | person_id |
| Employee | employee_number |
| Material | material_name |

A printed contract number can be reused on a different plan, and a claim number can be reused on a different contract. For example, the test stores EXAMPLE-1 under plans 90001 and 90002, and EXAMPLE-CLAIM under contracts 90001 and 90002. Inserting either number again under the same parent fails. Moving a row to a parent that already uses its number also fails. Foreign keys continue to identify contracts and claims by their surrogate IDs.

The company code identifies the company. Two companies may share a legacy code. A plan name identifies a plan within its series, and different plans in the series may share a plan code. Each material has one catalog record identified by its name. AssociateMaterial references that record through material_id (R137), so multiple associates can receive the same material.

BillingAccount, AccountBilling and GeoPosition use UNIQUE NULLS NOT DISTINCT for optional components of a key. Two billing identities with the same name and address and no second name collide, as do two otherwise identical general billing configurations or root positions. The date-based keys use a required start. Memberships, license authorizations and manager versions also have interval exclusions that reject overlaps with different starts.

ContractPartyRole and BenefitPerson use an inclusive start and an exclusive end. January 1 to January 2 covers one day. An open end is valid. An end equal to or before the start fails on insertion and update. The role can have a new dated row beginning on January 2.

The validation suite looks up all 32 keys in the PostgreSQL catalog and attempts a duplicate write for each. Each failure must identify the same unique index or constraint and return SQLSTATE 23505. Separate tests admit valid cross-parent reuse, exercise updates into a conflict, and check one-day and open-ended roles.

## Part I business cases implemented in SQL

| Part I case | Relational rule | Example exercised by 04_validation.sql |
|---|---|---|
| A2, product and employee-group billing (R005–R007) | Each configuration references an account and a billing destination. Its optional product references `product.product_id`. A null product represents a general configuration. `UNIQUE NULLS NOT DISTINCT` enforces the Part I key on account, destination, product, employee group and effective start, including the general configuration. | FSA, life, and accident and health each have salaried and hourly rows. Six configurations resolve to three distinct PO boxes. A seventh general configuration is valid for another account. An unknown product and a duplicate general configuration are rejected. |
| A14, company-scoped account identity | A unique expression index compares company, both names, address lines 1–2, city, state and postal code. Each text component is lowercased and trimmed of boundary whitespace. A missing component compares as empty, including an absent second name or address line. Raw display values are retained and ZIP codes remain text. The comparison performs no fuzzy matching. | Two companies can each own XYZ at the same address. A case/spacing variant within one company fails on insert and update. A different suite, second name or leading-zero ZIP yields a different key. Source aliases keep their independent source identifiers. |
| A8–A11/C4, employment history | A membership covers [start, end). Start is required and a null end is open. For finite ends, end must be strictly after start. The GiST exclusion constraint compares employer, person and date-range overlap. It permits rejoining, adjacent episodes and simultaneous jobs with different employers. | Original membership fixtures retain history at two employers. An adjacent episode is accepted. An empty interval, reversed dates, missing start, same-employer overlap or overlapping update fails. |
| S6, contractual and geographic attribution (R042–R052) | Each credit references a premium, its sale, the selling associate's geographic assignment and the credited position. A composite FK proves the sale and credit refer to the same premium. Deferred checks verify seller ownership, eligibility and totals at transaction end. | One premium generates separate commissions of 20 and 10. Two district assignments split geographic credit 60/40. The region receives 100 and the state receives 100. The test then rebalances just the districts to 55/45 in two statements. |
| R029 and R030, license scope | `license.agency_id` and `license.product_id` are mandatory foreign keys. The alternate key combines agency, issuing state, printed number, product and effective start. | The same number can cover different products, agencies or terms. A missing or unknown agency or product, and an exact duplicate of the business key, are rejected. |
| S3, license authorization (R031–R032) | An authorization belongs to the associate who owns both its license and its writing number. Its whole half-open interval fits the license. Episodes for the same pair may touch. | Two adjacent authorizations exactly cover a finite license. An open license supports an open authorization. Wrong owners, out-of-range dates, overlap and incompatible changes to either parent are rejected. |
| S4–S5, SitCode history (R033–R034) | Each version has a stable ID and a non-overlapping effective interval for its writing number and SitCode. The parent points to a version effective throughout the child interval. | Two premiums on adjacent dates resolve to different direct managers under the same SitCode. The official and side-deal SitCodes coexist. A gap yields no rows. A stale seller version or commission recipient is rejected. |
| R076, account-specific invoice line | A configured line references one `account_billing` row whose destination equals the invoice header's billing account. A general line may omit the configuration. | An FSA-specific line and a general line share one invoice. An unknown configuration, a different destination, moving the line to the wrong invoice, or rerouting either referenced parent is rejected. |
| R090–R092, claimant relationships | Each directed link has one claim, one claimant and one other participation row. Two composite foreign keys require the same claim on both sides. Only a participation row with role `CLAIMANT` exposes the key used by the first endpoint. | In one claim, two claimants share a participant and only the first links to a witness. Cross-claim links, non-claimant sources, duplicates, self-links and invalidating edits to the underlying participation are rejected. |
| Party identity (R012–R013) | A party declared `PERSON` must have one matching person row. A party declared `ORGANIZATION` must have one matching organization row. Both sides share the party ID. | Parent-first and child-first inserts succeed in a transaction. Missing, extra, mismatched and orphan subtypes fail. A complete type correction succeeds when the old subtype has no dependent roles. |
| Product and ProductSeries alternate keys | A business-line code identifies one product. A series name identifies one series within that product. | A second AH code, a duplicate sibling name, and edits that would create either duplicate fail. Two products can each have a series called Example Series. |
| ContractBenefit effective dates | Coverage requires a start. Any supplied end must be strictly later. Coverage includes the start date and excludes the end. | Jan 1 to Jan 2 covers one day. The suite also accepts an open end and rejects equal dates, reversed dates and an end without a start. |
| R066 and R070, minimum coverage | A completed contract has at least one benefit. Every benefit has at least one premium at transaction end, including benefits on drafts. | An empty draft passes. Completing it without coverage, deleting or moving the last child, and creating a benefit without a premium fail. Replacing the full benefit and its premiums in one transaction succeeds. |
| R130 and R131, beneficiary payments | The associate on the entitlement must own the manager-contract version credited by the allocation. The payment date must fall inside the entitlement period. | An upline recipient's beneficiary can be paid on the first and last covered dates. The exclusive end, a different associate, and later parent edits that invalidate an existing payment are rejected. |
| R132–R134, contract subtypes | Every contract has exactly one policy_extension with type LIFE, AH or FLEX. Its contract_id is both its primary key and a foreign key. A reverse foreign key makes the detail mandatory at commit. | Both insertion orders succeed. Missing or duplicate details, orphan rows, invalid codes and one-sided deletes fail. A valid reclassification and deletion of a complete pair succeed. |
| R077–R084, payment attribution and application | A remittance identifies its institution and optionally its payer. remittance_account and remittance_contract each record one distinct receipt/target pair. remittance_application records an amount applied to an invoice line. | A receipt for 100 initially has two known billing accounts, two contracts and zero applications. Applying 40 retains all four links and leaves 60 unapplied. Unknown endpoints and duplicate pairs fail. |

**Retention.** Close an open employment episode by setting its end. A change of employer starts a new episode and preserves the original person, employer and start date. A protected closed episode cannot be rewritten or deleted before its end plus 13 calendar months. An open episode cannot be deleted. A bulk truncate runs the same retention check. Deletion becomes eligible on the retention anniversary; the database never purges rows automatically. The transactional tests cover an open episode, recent closed history, an attempted backdate and expired history. Production corrections to protected history require a separately governed process.

**Invoice routing.** A write to an invoice line supplies the invoice ID and, when applicable, the configuration ID. A trigger copies the configuration's billing destination into `configuration_destination_id`. The composite foreign keys align that value with both parents. `MATCH FULL` on the configuration key requires both parts to be present together. Leaving both null preserves general lines. The matching keys on the header and configuration cost an extra index each and allow PostgreSQL to enforce the rule even when a parent is updated later.

**Claimant links.** R090 references the claim. For R091, the database derives `claim_participant.claimant_endpoint_id` from the participation ID only when the role is `CLAIMANT`. The first composite foreign key matches that key and the claim. The R092 key matches the claim and the other participation ID. A change of role or claim on a referenced participation row must preserve all its links. The second endpoint can hold any participation role. The pair key prevents duplicate links, and a row cannot link to itself. Storing each pair separately preserves which claimant is associated with which participant when several claimants share a case.

The validation query below follows the second endpoint to its role. Its fixture returns three rows, (95111, 95113, PARTICIPANT), (95111, 95114, WITNESS) and (95112, 95113, PARTICIPANT), all under claim 90001.

```sql
SELECT link.claim_id, link.claimant_id, link.participant_id, related.role AS participant_role
FROM claimant_participant AS link
JOIN claim_participant AS related
  ON (related.claim_id, related.participant_id) = (link.claim_id, link.participant_id)
WHERE link.claim_id=90001
ORDER BY link.claimant_id, link.participant_id;
```

**Party identity.** The parent derives two nullable subtype keys from its type. Exactly one key equals the party ID. Its foreign key requires the corresponding child. Each child also references the matching typed key on the parent. A child primary key prevents multiple rows of the same subtype. All four foreign keys are initially deferred so a caller can insert the parent and child in one transaction, in either order. Commit, or an explicit immediate constraint check, validates the completed entity. PostgreSQL maintains the unique indexes on the generated keys and enforces referential integrity on updates and deletes. A correction involving a change of subtype must also satisfy any existing references to the old subtype.

Minimum coverage (R066 and R070). The existing status field marks completion with COMPLETED, compared case-insensitively after trimming spaces. Drafts and records with unknown status may precede coverage entry. Once a benefit exists, its premium is mandatory in every contract state. The coverage_and_payout_valid constraint checks the final transaction state. A writer can replace the last benefit or premium within the transaction. Moving a child requires the former parent to remain valid too. The index on contract_benefit(contract_id) and the existing index beginning with contract_premium.benefit_id support the two existence checks.

Beneficiary payments (R130 and R131). For each payment, follow the allocation's manager_contract_id to its associate_id. This credits an upline manager when that manager earned the allocation. The associate on the beneficiary entitlement must match. The entitlement includes its start date and excludes its end date. A null end leaves it open. Actual payments and entitlement starts require finite dates. A January 31 payment is eligible under a January 1 through February 1 entitlement. A February 1 payment is ineligible. Eligibility uses the payment date, which can fall after the commission earning period. A change to a payment, an entitlement's dates or owner, or an allocation's manager rechecks existing payments.

Transaction behavior. Coverage and payment changes update one protected validation row. A deferred trigger checks the final state at commit or when requested with SET CONSTRAINTS coverage_and_payout_valid IMMEDIATE. Relevant writes serialize on this row, including simultaneous deletions of different children. The prototype pays for full checks and may serialize unrelated writes. In a larger deployment, measure contention before partitioning validation by affected parent.

The packaged two-session tests use PostgreSQL READ COMMITTED. Each case starts two independent transactions. The first waits until PostgreSQL reports that it is blocking the second, then commits. The runner checks the named constraint at the second commit and reads the final rows from the database.

| Concurrent changes | Expected committed state |
|---|---|
| Delete different premiums from the same benefit, starting with two | The first deletion succeeds. Rejection of the second leaves one premium. |
| Complete a draft contract while removing its last benefit and premium | The completed contract retains its benefit and premium. |
| Insert a payment while closing the entitlement on the payment date | The payment remains and the entitlement still covers that date. |
| Insert a payment while reassigning its allocation to another associate | The payment remains associated with the original allocation recipient. |
| Book a sale while ending its license authorization on the sale date | The sale commits and the cutoff is rejected. The surviving authorization covers the booked date. |

Run python3 schema/06_concurrency_tests.py using the database connection settings under Reproduce the schema checks. The runner creates synthetic fixtures in a uniquely named schema and removes that schema after the tests. The runner registers the NIDDK HTML alongside its text derivative under the same URL, version label and AH product link. It checks the IDs, product description and digest on rerun, tests a byte-identical mirror, and tests adoption and rejection of unkeyed legacy matches. Two educational bases and a repeated fetch produce a single result; removing the matching educational role produces zero.

One typed detail per contract (R132–R134). Part I names three alternative details: LifePolicyDetails (LIFE), AHPolicyDetails (AH) and FlexAgreementDetails (FLEX). In the logical model one discriminator selects the alternative in policy_extension, keyed by contract_id. A primary key prevents a second detail. The foreign keys contract_requires_policy_detail and policy_detail_contract_fk require both rows to exist at commit. Writers can insert the pair in either order in one transaction. To reclassify a contract, update the code and any applicable product-specific JSONB fields together. To remove an otherwise unreferenced contract, delete both rows in one transaction.

Receipt attribution and application (R077–R084). RemittanceAccount and RemittanceContract map to separate link tables because a receipt can concern several billing accounts and several contracts independently. A receipt can arrive before either target is known. Each link holds two mandatory foreign keys and a unique receipt/target pair. Only remittance_application books an amount against an invoice line. A cash report can sum applications per receipt and subtract that sum from the receipt amount. Joining both sets of target links before summing would multiply monetary rows. The two target indexes support finding receipts by billing account or contract.

To find wholly unapplied receipts associated with a known contract, use:

```sql
SELECT r.remittance_id, r.amount
FROM insurance_eda.remittance_contract AS rc
JOIN insurance_eda.remittance AS r USING (remittance_id)
WHERE rc.contract_id = 90001
  AND NOT EXISTS (
      SELECT 1 FROM insurance_eda.remittance_application AS a
      WHERE a.remittance_id = r.remittance_id
  )
ORDER BY r.remittance_id;
```

After the partial application in the test fixture, this query returns receipt 95402 with amount 25.00. Receipt 95401 still refers to the same contract and has 60.00 remaining after its first application.

**License authorization.** A write supplies license ID, writing-number ID and authorization dates. The database copies the license's associate and generated validity range into the authorization. Composite foreign keys check the owner on both endpoints. A range-containment check includes the first day and excludes the end date. A null end denotes an open interval. A GiST exclusion constraint prevents two episodes for the same license and writing number from overlapping. Adjacent episodes may share a boundary. Updating the license refreshes the copied scope and rechecks existing authorizations atomically. An extension preserves valid authorizations, while a change that leaves an authorization outside the license or attached to a different owner is rejected.

**Manager-contract history.** A version is identified by its writing number, SitCode and effective start, and has a surrogate key for references from sales and commissions. The exclusion constraint allows adjacent versions and prevents ambiguity on any date. A change of manager closes the old version at the change date and inserts a successor with the new parent. The original version's owner, writing number, SitCode, effective start, level and parent are fixed. The parent version must cover the entire child interval, and each sale's attribution interval must fit its selling version. If an open sale or subordinate arrangement crosses a version change, close and split the affected periods in the same transaction. The deferred checks validate the completed transaction. A commission period inherits the applicable chain through its sale.

**Historical lookup.** `manager_upline_at(writing_number_id, sit_code, transaction_date)` returns one row per level, starting at the selling version (depth 0). Depth 1 is the direct manager. A top-level version has no depth-1 row; an uncovered date has no rows. The worked example uses the premium's effective date as the transaction date. Both premiums use writing number 92001 and SitCode A.

| Premium | Effective date | Selling version | Direct manager version | Direct manager associate |
|---|---|---:|---:|---:|
| 94201 | 2017-12-31 | 92001 | 92002 | 92002 |
| 94202 | 2018-01-01 | 94101 | 92003 | 92003 |

In `04_validation.sql`, the query resolves each stored premium's applicable sale and passes its effective date to the lookup. To inspect the direct manager for a known writing number and date during the fixture transaction, run:

```sql
SELECT manager_contract_id, associate_id
FROM insurance_eda.manager_upline_at(92001, 'A', DATE '2018-01-01')
WHERE depth = 1;
```

**S6 eligibility.** The join from the sale to its manager contract and writing number identifies the seller. The assignment belongs to that associate. The credit period lies within both the sale and assignment. Starting at the assigned geographic position, a recursive query follows effective parent positions over the full credit period. Either the assigned position or an eligible ancestor may receive credit. A separate recursive query verifies that each commission recipient belongs to the contractual upline of an effective sale for that premium. Cycles in either hierarchy are rejected. Changes to referenced assignments, sales, ownership or hierarchy links revalidate existing allocations.

**S6 totals and concurrency.** Each represented group of (premium, period start, period end, geographic position type) must total exactly 100 percent. Different levels are independent. The numeric percentage permits exact decimal sums. A deferrable constraint trigger checks the final transaction state, so several rows may be rebalanced together. Writers touching this rule update one internal guard row. This prevents a concurrent change to seller ownership or hierarchy from invalidating a split checked against an older snapshot. The prototype trades write concurrency and full-set checks for a verifiable implementation. At higher throughput, measure contention and validate affected premiums and periods selectively. A serialization failure requires retrying the transaction.

## Identifying the packaged NIDDK article

The catalog copies the manifest asset_id into the optional unique data_asset.manifest_asset_key. The original HTML uses risk_factors_type2_unstructured-original. The extracted text uses risk_factors_type2_unstructured-derived and shares the original URL. The registration reuses the original key, verifies its source and snapshot metadata, and returns the same asset, version, product and link on reruns. An older row without a manifest key is adopted only when exactly one row matches the source URL, version label, capture time, archive path, media type, SHA-256 and byte size. Multiple exact matches or conflicting metadata abort registration.

## Normalization and decisions

1. First normal form: a row represents one fact or effective-dated relationship; multivalued employees, parties, benefits, authorizations, allocations and claim participants live in child tables instead of repeated columns. JSONB is limited to explicitly flexible source/product extension payloads, not substitutes for known joins or keys. In the production target, files and source objects would live in object storage and only metadata and references would live in the catalog. The prototype stores local copies and an uploaded subset in Google Drive.
2. Second and third normal form: descriptive facts for company, person, product, plan and billing identity are stored once with their owner; relationship tables contain their own relationship attributes. For non-key attributes with an identified dependency on another entity, reference that entity rather than copy the description. A surrogate key is not in itself proof of 3NF: domain-specific source fields and business dependencies remain subject to source-owner validation.
3. Natural keys cover product business line, series name within product, company-scoped account identity, the billing-configuration key, source-system records, writing numbers within a company, license scope and effective start, plan names within a series and invoice numbers within a billing account. The account index preserves the individual identity components, and the membership exclusion constraint compares overlaps only within the same person and employer.
4. asset_version stores the version label, capture time, file location and SHA-256. An acquisition event pins its observed digest and preserves the source URI and acquisition time. Other version metadata and archived bytes rely on operational controls. Dataset ownership, source, license, classification and refresh metadata belong to data_asset. `population_observation` stores derived, explicitly version-linked aggregate measurements with measure definition, geography, period, stratum, numerator and denominator. The natural uniqueness constraint states the observation grain. `asset_business_link` relates evidence to product or geographic position without a polymorphic/unverifiable identifier or a person-level join.
5. Candidate B-tree indexes cover membership history, policies by account, benefits by person, premiums by benefit and date, claims by contract/date, and lake observations by geography/period and measure. Partial indexes cover the optional lake-to-product/geography references. These access paths are hypotheses: use production workload statistics, `EXPLAIN (ANALYZE, BUFFERS)`, and observed selectivity before adopting, removing, or adding indexes. Every index increases insert/update and storage cost. No improvement is claimed without workload benchmarks.
6. Version and quality fields enable quarantine, lineage and reproducibility; transformation logs and access control are governed operationally. The `population_observation` value is nullable to preserve suppressed or missing values and must never be silently treated as zero. Geography codes require a governed vocabulary and crosswalk. No national or state statistic represents an individual insured person's risk.

## Data quality, security and remaining rules

PostgreSQL enforces the Part I rules listed above, same-plan rider and same-contract claim relationships, and the table-local constraints in the dictionary. Other Part I rules still require additional controls, including transaction-date authorization for other roles. Account deduplication covers the specified exact normalized identity; uncertain matches require stewardship. Object lifecycle, backup retention and access governance are operational responsibilities.

Public NHANES files are research data: NCHS terms prohibit attempts to identify participants. Never join `SEQN` or other survey participant identifiers to insured persons, claims, policies, accounts or external identifiers, and do not use combinations of demographics to re-identify individuals. Public surveys support only reviewed aggregate comparisons at permissible levels, not determinations about individual members. Restricted enterprise notes/documents (for example `claim_document`, `underwriting_document`, and `customer_document`) retain references in their originating domain; public lake metadata is linked only to product or organization geography and aggregate measures. The optional internal business links do not authorize clinical, eligibility, pricing or underwriting decisions. Separate public and restricted storage zones, least privilege, encryption, access audit, lifecycle rules and privacy review remain required; DDL constraints alone cannot assure anonymity or compliance.

## Part I attribute crosswalk

Each field listed below has its own column under the same name on the indicated table. The report lists the columns as groups to make comparison with Part I §4 and the ER atlas straightforward. A source may omit an unknown descriptive value. The database preserves that distinction from false, zero and a supplied value.

| Part I entity and source | Physical table | Source fields and PostgreSQL domains |
|---|---|---|
| Account, report | account | tax_id, activity_status, industry (text); plan_year_start, plan_year_end, activity_status_date (date) |
| BillingAccount, report | billing_account | tax_id, billing_phone (text); online_billing_flag (boolean); activity_status_date (date) |
| Contract, report | contract | coverage_type, billing_method (text); activity_status_date (date) |
| Customer, atlas view 1 | customer | withholding_code (text) |
| AccountAdmin, atlas view 4 | account_admin | admin_last_name (text), alongside the display name |
| ProductPlan, atlas view 11 | product_plan | ratebook_location_code (numeric, per Part I field dictionary) |
| InvoiceDetail, atlas view 23 | invoice_detail | detail_id (text source identifier), alongside invoice_detail_id (database primary key) |
| Person, report | person | name (required display name), first_name and last_name (separately supplied text) |

BillingAccount.activity_status and Contract.activity_status map to the existing status columns. Tax identifiers and phone numbers retain their original text. The plan-year end may equal or follow the start when both dates are known. Contract.billing_method describes the agreed method. Remittance records describe actual payments. A person may have a display name alone when the source does not supply its components. Components preserve spaces and punctuation and are never inferred by splitting the display name.

### Product detail field dictionary

For R132–R134, policy_extension.product_specific_fields is an optional JSON object. A missing key represents an unreported value. An unknown key, explicit JSON null, invalid date or inappropriate subtype fails the policy_detail_fields check. SQL NULL or an empty object represents a typed detail with no reported attributes. The Part I sample cases can thus identify a policy subtype before the detailed attributes are supplied.

| Part I detail | Keys inside product_specific_fields | Accepted JSON value |
|---|---|---|
| LIFE | investment_code, declared_source_code, billing_code, legal_last_name, legal_first_name, legal_middle_initial, legal_name_change_reason, mortality | string |
| LIFE | interest_type, principal, interest_rate, accrued_interest, cash_value | number, using the Part I decimal domain |
| LIFE | paid_to_date, last_activity_date | string containing a real calendar date in YYYY-MM-DD format |
| LIFE | pmr_d_fields | object retaining the source-named group; the blueprint gives no member schema |
| FLEX | transit_one_flag | boolean |
| AH | no named detail attributes in Part I | empty object or SQL NULL |

### Provenance and transaction rules

A12/A13. account_alias stores a nonempty source object under a unique source-system/record-ID pair. A surviving account can take over several aliases. A duplicate from another source record retains its own alias and payload. Ordinary SQL cannot overwrite the source identity or payload, delete the alias, or truncate the evidence table. JSONB preserves the source fields and values; original file formatting belongs in a raw archive.

S3. premium_sale.start_date is the business transaction date. Each sale supplies its state and references one license_writing row. The check follows the manager version to the writing number and owner, and the premium through its benefit, plan and series to the licensed product. The issuing state must match the sale state. Both license and authorization include the transaction date under half-open intervals. Later commissions may continue after that date. Changes to the sale or its upstream scope recheck committed sales through the shared deferred guard.

Lake. asset_version identifies content by asset and SHA-256. asset_capture records a stable ingest-event key, the observed version/digest, source URI and acquisition timestamp. Each new fetch gets its own event key, including identical bytes and coincident timestamps. When content changes, register the new version first. record_asset_capture resolves the asset and observed digest; replaying identical event metadata is idempotent, while changing the meaning of an existing key fails. Capture rows are append-only and their composite foreign key pins the observed digest. Other version metadata and raw-file retention still depend on stewardship and storage controls. The packaged NIDDK event uses the manifest's UTC build-start timestamp at the precision available for that acquisition.

The lake builder writes one captures/<event_key>.json record per completed download with its manifest asset key, observed digest, actual UTC acquisition time, source URI, local path and byte count. Derived CSV/text generation and offline verification do not create fetch events. To load a journal entry, resolve its manifest_asset_key to data_asset.asset_id and register the observed content if it is new. Replay the same event_key into the SQL function. The original archived files predate this journal; their original acquisition evidence is the packaged manifest.

For example, after registering the archived article, an ingest worker records a later completed fetch with the following parameterized statement. Supply the worker's stable event key, asset ID, digest of the bytes actually received, timestamp and source URI in that order.

    SELECT insurance_eda.record_asset_capture($1, $2, $3, $4, $5);

The NIDDK lookup returns one row per selected HTML version and AH product. It tests for an educational link using EXISTS, so all independently documented bases and all capture events remain available for audit without multiplying the displayed product.

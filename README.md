# AH Learning Center Editorial Desk

This Database Systems project connects an editorial workflow to the insurance operational data store (ODS). An editor finds source passages in a public education article, a reviewer records a publication decision, and a data steward refreshes the versioned article index. PostgreSQL records the source, fitted model, evidence, and decision. The workflow supports educational content for the AH product series.

## Start the local demo

Use Python 3.10 or later and a running Docker engine. Run these commands from the repository root in a Unix-compatible shell. The database initialization is for a new, empty database.

```sh
docker run --name ah-ods \
  -e POSTGRES_USER=dbs -e POSTGRES_PASSWORD=dbs_local -e POSTGRES_DB=dbs \
  -p 127.0.0.1:55432:5432 -d postgres:16
until docker exec ah-ods pg_isready -h 127.0.0.1 -U dbs -d dbs; do sleep 1; done
docker exec -i ah-ods psql -v ON_ERROR_STOP=1 -U dbs -d dbs \
  < part3/database/physical_model.sql

python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt

export DBS_DEMO=1
export DATABASE_URL='postgresql+psycopg://dbs:dbs_local@127.0.0.1:55432/dbs'
flask --app part4.app init-ods
flask --app part4.app run --host 127.0.0.1 --port 5054
```

Open [the editorial desk](http://127.0.0.1:5054/). The local demo password is `preview` for Editor, Reviewer, and Data steward. When reopening the demo, start the existing container with `docker start ah-ods`, reactivate the virtual environment, export the two variables, and run Flask again. `init-ods` also supports reruns and retains the existing active model.

## Run the workflow

1. Sign in as **Editor** and search for `family history of diabetes`. On the Part III baseline, the top match is **Risk factors**, lines 9–10, with cosine similarity of about 0.390. Choose **Request review** on that result.
2. Sign out and sign in as **Reviewer**. Find the request under **Editorial review**, enter a review note, and select **Publish**. The decision and its provenance are recorded in the ODS. Open **Published content** to view the approved excerpt.
3. Sign in as **Data steward**. Under **Article source**, upload [`part4/demo/article_revised.txt`](part4/demo/article_revised.txt) and select **Refresh source**. This simulated source revision omits one sentence about the BMI calculator for children and teens. Compare the new active version to the archived baseline. Upload the same file again to exercise the unchanged-source path. The earlier published decision still points to the original version and evidence.

### Refresh from a staged file

With the virtual environment and database variables set, run a one-time refresh or keep a worker polling a trusted staging path. Deliver each UTF-8 text revision by writing to a temporary file and renaming it over the staged file on the same filesystem. The worker validates the article format, compares the source hash, and updates the active model after fitting. The previously active model stays available after a validation failure.

```sh
flask --app part4.app refresh-source /path/to/staging/article.txt
flask --app part4.app refresh-source /path/to/staging/article.txt --watch 5
```

### Inspect the workflow query

The SQLAlchemy history query projects the displayed fields in one bounded joined query. Composite indexes cover recent history by product series and recent history filtered by series and status. Check the real PostgreSQL execution plan after publishing at least one request.

```sh
flask --app part4.app explain-history --status published
flask --app part4.app explain-history --status published --show-index
```

The second command discourages sequential scans only for its transaction to expose the index path on a small demo database. Use the first command to see the planner's default choice.

## Project files

| Part | Included software and verification |
| --- | --- |
| I | The [ER model](part1/ER_Model.pdf) presents 23 views of the insurance enterprise. The [Part I report](part1/Project_Part_I_Report.docx) documents 99 entities and 147 relationships. |
| II | The [Part II report](part2/Project_Part_II_Report.docx) covers the [104-table logical schema](part2/schema/01_schema.sql), [data dictionary](part2/schema/02_data_dictionary.md), and [data lake](part2/lake/design_and_implementation.md). In a separate empty PostgreSQL database, apply the logical schema, then run the [validation SQL](part2/schema/04_validation.sql) and [Part I relationship audit](part2/schema/07_part1_audit.sql). Run `python3 part2/lake/build_lake.py --verify` to check the archived files against the [manifest](part2/lake/manifest.json). |
| III | The [Part III report](part3/Project_Part_III_Report.docx) describes the [physical PostgreSQL build](part3/database/physical_model.sql), [article retrieval index](part3/models/article_index.json), and [survey model](part3/models/survey_logistic.json). The Part IV initializer loads the article index against the pinned Part II text. |
| IV | The [Flask app and CLI](part4/app.py), [article retrieval and UTF-8 text pipeline](part4/pipeline.py), and [PostgreSQL ORM mapping](part4/store.py) implement the workflow in this guide. |

With demo mode disabled, the app reads `DATABASE_URL`, `DBS_SECRET_KEY`, `DBS_EDITOR_PASSWORD`, `DBS_REVIEWER_PASSWORD`, and `DBS_STEWARD_PASSWORD` from the environment. It requires a secret key of at least 32 characters, distinct role passwords of at least 12 characters, and HTTPS for the secure session cookie. The local demo uses role-level accounts and the built-in server.

## Source attribution and use

The baseline educational text comes from the National Institute of Diabetes and Digestive and Kidney Diseases (NIDDK), part of NIH. The revised text is a simulated source change for the course demo. Publication decisions belong to the prototype's human reviewer. The original HTML serves as an archived data input. [Original NIDDK article](https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes) · [NIDDK copyright and reuse policy](https://www.niddk.nih.gov/copyright)

The NHANES 2021–2023 materials come from the CDC National Center for Health Statistics. They are included for statistical analysis and reporting under the public-use agreement. Use the survey respondent number only for allowed within-cycle statistical joins. The agreement prohibits identifying respondents and linking survey rows to identifiable records. This workflow keeps survey material separate from the editorial requests and from individual insurance decisions. [NHANES release](https://wwwn.cdc.gov/nchs/nhanes/continuousnhanes/default.aspx?Cycle=2021-2023) · [NCHS public-use data agreement](https://www.cdc.gov/nchs/policy/data-user-agreement.html)

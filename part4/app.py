"""Editorial workflow and source-refresh entry points for Part IV."""
import hmac
import json
import os
import secrets
import time
from pathlib import Path

import click
from flask import Flask, abort, flash, redirect, render_template, request, session, url_for

from .pipeline import build_model, search, source_fingerprint
from .store import Store


ROOT = Path(__file__).resolve().parents[1]
BASELINE = ROOT / "part2/lake/curated/niddk/risk_factors_type2.txt"
PART_III_INDEX = ROOT / "part3/models/article_index.json"
DEMO_SOURCE = ROOT / "part4/demo/article_revised.txt"
ROLES = ("editor", "reviewer", "steward")
STATUS_FILTERS = {"all", "pending", "published", "rejected"}
MAX_SOURCE_BYTES = 256 * 1024


def refresh_source(store, data, *, label=None):
    active = store.active_model()
    expected_sha = active["source_sha256"] if active else None
    if source_fingerprint(data) == expected_sha:
        return "unchanged"
    if label is None and data == DEMO_SOURCE.read_bytes():
        label = "Simulated revision (course demo)"
    options = {"source_label": label} if label else {}
    model = build_model(data, BASELINE.read_bytes(), json.loads(PART_III_INDEX.read_text()), **options)
    result = store.activate_model(model, data, expected_active_sha=expected_sha)
    return result["outcome"]


def create_app():
    app = Flask(__name__)
    demo = os.getenv("DBS_DEMO") == "1"
    app.config.update(
        SECRET_KEY="local-demo-only" if demo else os.environ["DBS_SECRET_KEY"],
        MAX_CONTENT_LENGTH=MAX_SOURCE_BYTES + 16 * 1024,
        SESSION_COOKIE_HTTPONLY=True,
        SESSION_COOKIE_SAMESITE="Lax",
        SESSION_COOKIE_SECURE=not demo,
    )
    credentials = {
        role: "preview" if demo else os.environ[f"DBS_{role.upper()}_PASSWORD"]
        for role in ROLES
    }
    if not demo and (
        len(set(credentials.values())) < len(ROLES)
        or any(len(value) < 12 for value in credentials.values())
        or len(app.secret_key) < 32
    ):
        raise RuntimeError("Use a secret key of 32 characters and distinct role passwords of at least 12 characters.")
    store = Store(os.environ["DATABASE_URL"])

    @app.after_request
    def response_headers(response):
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Cache-Control"] = "no-store"
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"
        )
        return response

    @app.context_processor
    def template_session():
        if "csrf" not in session:
            session["csrf"] = secrets.token_hex(32)
        return {"csrf_token": session["csrf"], "role": session.get("role"), "demo": demo}

    @app.before_request
    def check_csrf():
        if request.method == "POST":
            expected = session.get("csrf")
            provided = request.form.get("csrf", "")
            if not expected or not hmac.compare_digest(expected.encode(), provided.encode()):
                abort(400)

    def require_role(*allowed):
        if session.get("role") not in allowed:
            abort(403)

    @app.route("/login", methods=["GET", "POST"])
    def login():
        if request.method == "POST":
            role = request.form.get("role")
            password = request.form.get("password", "")
            if role in credentials and hmac.compare_digest(credentials[role].encode(), password.encode()):
                session.clear()
                session["role"] = role
                return redirect(url_for("desk"))
            flash("The role and password did not match.", "error")
        return render_template("desk.html", view="login")

    @app.post("/logout")
    def logout():
        session.clear()
        return redirect(url_for("login"))

    @app.get("/")
    def desk():
        if not session.get("role"):
            return redirect(url_for("login"))
        query = request.args.get("q", "").strip()
        status = request.args.get("status", "all")
        if status not in STATUS_FILTERS:
            abort(400)
        versions = store.versions()
        model = store.active_model() if query and len(query) <= 160 else None
        if len(query) > 160:
            flash("Use a topic query of 160 characters or fewer.", "error")
        return render_template(
            "desk.html", view="desk", query=query, model=model,
            matches=search(model, query, limit=3) if model else [],
            active=next((version for version in versions if version["active"]), None),
            versions=versions, history=store.history(None if status == "all" else status),
            status=status, filters=("all", "pending", "published", "rejected"),
            submit_nonce=secrets.token_hex(16),
        )

    @app.get("/learning-center")
    def learning_center():
        return render_template("desk.html", view="feed", history=store.history("published"))

    @app.post("/requests")
    def submit_request():
        require_role("editor")
        query = request.form.get("query", "").strip()
        model = store.active_model()
        try:
            if not query or len(query) > 160:
                raise ValueError("Use a topic query of 1 to 160 characters.")
            if not model or model["source_sha256"] != request.form.get("model_sha"):
                raise ValueError("The active source changed. Search again to submit current evidence.")
            selected = int(request.form["result"])
            matches = search(model, query, limit=3)
            if selected not in range(len(matches)):
                raise ValueError("Choose an available search result.")
            request_id = store.submit(
                query, model["source_sha256"], matches[selected], session["role"],
                request_key=request.form.get("request_key"),
            )
            flash(f"Request #{request_id} is waiting for editorial review.", "success")
        except ValueError as error:
            flash(str(error), "error")
        return redirect(url_for("desk", q=query[:160], status="pending", _anchor="review"))

    @app.post("/requests/<int:request_id>/decision")
    def decide(request_id):
        require_role("reviewer")
        try:
            decision = request.form.get("decision", "")
            note = request.form.get("note", "").strip()
            store.decide(request_id, decision, session["role"], note)
            flash(f"Request #{request_id} was {decision}.", "success")
        except ValueError as error:
            flash(str(error), "error")
        return redirect(url_for("desk", _anchor="review"))

    @app.post("/source")
    def update_source():
        require_role("steward")
        try:
            upload = request.files.get("source")
            if not upload or not upload.filename.lower().endswith(".txt"):
                raise ValueError("Choose a curated UTF-8 .txt source file.")
            data = upload.stream.read(MAX_SOURCE_BYTES + 1)
            if len(data) > MAX_SOURCE_BYTES:
                raise ValueError("The source file exceeds 256 KiB.")
            outcome = refresh_source(store, data)
            flash(source_message(outcome), "success")
        except ValueError as error:
            flash(str(error), "error")
        return redirect(url_for("desk", _anchor="source"))

    @app.cli.command("init-ods")
    def init_ods():
        """Apply the workflow mapping and activate the archived Part III model on first use."""
        store.initialize()
        if store.active_model() is None:
            click.echo(source_message(refresh_source(store, BASELINE.read_bytes())))
        else:
            click.echo("ODS is ready. Active model retained.")

    @app.cli.command("refresh-source")
    @click.argument("source", type=click.Path(path_type=Path, dir_okay=False))
    @click.option("--watch", type=click.IntRange(min=1), metavar="SECONDS")
    def refresh_command(source, watch):
        """Ingest a curated text snapshot once, or poll a staged file for changes."""
        last_read = None
        while True:
            try:
                with source.open("rb") as handle:
                    data = handle.read(MAX_SOURCE_BYTES + 1)
                if len(data) > MAX_SOURCE_BYTES:
                    raise ValueError("The source file exceeds 256 KiB.")
                current = source_fingerprint(data)
                if current != last_read:
                    click.echo(source_message(refresh_source(store, data)))
                    last_read = current
            except (OSError, ValueError) as error:
                if watch is None:
                    raise click.ClickException(str(error)) from error
                click.echo(f"Source refresh skipped: {error}", err=True)
            if watch is None:
                return
            time.sleep(watch)

    @app.cli.command("explain-history")
    @click.option("--status", type=click.Choice(["pending", "published", "rejected"]))
    @click.option("--show-index", is_flag=True, help="Expose the index path on a tiny demo database.")
    def explain_history(status, show_index):
        """Print the PostgreSQL execution plan for the bounded editorial history."""
        click.echo("\n".join(store.explain_history(status=status, prefer_index=show_index)))

    return app


def source_message(outcome):
    return {
        "baseline": "Part III baseline activated.",
        "retrained": "Source changed. The retrained model is now active.",
        "reactivated": "An existing model version was reactivated.",
        "unchanged": "The source matches the active version. Training was skipped.",
    }[outcome]

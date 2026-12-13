"""Read and write the editorial workflow in the Parts II–III PostgreSQL ODS."""

from datetime import datetime
from hashlib import sha256

from sqlalchemy import (
    BigInteger, CheckConstraint, DateTime, Float, ForeignKey, Identity, Index,
    Integer, LargeBinary, Text, UniqueConstraint, create_engine, func, select, text,
)
from sqlalchemy.dialects.postgresql import JSONB, insert
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column

from .pipeline import search

SCHEMA = "insurance_eda"
SERIES_NAME = "AH Learning Center"
SOURCE_ASSET = "risk_factors_type2_unstructured-derived"
PART3_ARTICLE_ASSET = "p3_article"
BASELINE_SHA = "94b0f163d114acea7ce24f7c73658dd26110ea4983d8ca2bc65524192f721918"
PART3_ARTICLE_SHA = "24b6a9d08235e4718d686e4ef04f4cb19fa24b4ac7d13f08548f2cbc1beae0ca"
PROVENANCE_URL = "https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes"


class Base(DeclarativeBase):
    pass


# Partial ORM mappings of existing ODS tables. Only the Part IV tables are created below.
class Product(Base):
    __tablename__ = "product"
    __table_args__ = {"schema": SCHEMA}

    product_id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    line_of_business: Mapped[str] = mapped_column(Text)


class ProductSeries(Base):
    __tablename__ = "product_series"
    __table_args__ = {"schema": SCHEMA}

    series_id: Mapped[int] = mapped_column(BigInteger, Identity(), primary_key=True)
    product_id: Mapped[int] = mapped_column(ForeignKey(f"{SCHEMA}.product.product_id"))
    series_name: Mapped[str] = mapped_column(Text)
    description: Mapped[str] = mapped_column(Text)


class DataAsset(Base):
    __tablename__ = "data_asset"
    __table_args__ = {"schema": SCHEMA}

    asset_id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    manifest_asset_key: Mapped[str] = mapped_column(Text)
    source_uri: Mapped[str] = mapped_column(Text)


class AssetVersion(Base):
    __tablename__ = "asset_version"
    __table_args__ = {"schema": SCHEMA}

    asset_version_id: Mapped[int] = mapped_column(BigInteger, Identity(), primary_key=True)
    asset_id: Mapped[int] = mapped_column(ForeignKey(f"{SCHEMA}.data_asset.asset_id"))
    version_label: Mapped[str] = mapped_column(Text)
    retrieved_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    storage_uri: Mapped[str] = mapped_column(Text)
    media_type: Mapped[str] = mapped_column(Text)
    sha256: Mapped[str] = mapped_column(Text)
    byte_size: Mapped[int] = mapped_column(BigInteger)
    quality_status: Mapped[str] = mapped_column(Text)


class EditorialModel(Base):
    __tablename__ = "editorial_model"
    __table_args__ = (
        CheckConstraint("passage_count > 0", name="editorial_model_positive_passages"),
        CheckConstraint("octet_length(source_bytes) > 0", name="editorial_model_source_present"),
        CheckConstraint("fit_origin IN ('part3-artifact', 'retrained')", name="editorial_model_origin"),
        {"schema": SCHEMA},
    )

    model_id: Mapped[int] = mapped_column(BigInteger, Identity(), primary_key=True)
    source_version_id: Mapped[int] = mapped_column(
        ForeignKey(f"{SCHEMA}.asset_version.asset_version_id"), unique=True
    )
    part3_artifact_version_id: Mapped[int] = mapped_column(
        ForeignKey(f"{SCHEMA}.asset_version.asset_version_id")
    )
    source_bytes: Mapped[bytes] = mapped_column(LargeBinary, deferred=True)
    source_label: Mapped[str] = mapped_column(Text)
    algorithm: Mapped[str] = mapped_column(Text)
    fit_origin: Mapped[str] = mapped_column(Text)
    passage_count: Mapped[int] = mapped_column(Integer)
    metrics: Mapped[dict] = mapped_column(JSONB)
    payload: Mapped[dict] = mapped_column(JSONB, deferred=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class EditorialState(Base):
    __tablename__ = "editorial_state"
    __table_args__ = (
        CheckConstraint("singleton = 1", name="editorial_state_one_row"),
        CheckConstraint(
            "(active_model_id IS NULL) = (activated_at IS NULL)",
            name="editorial_state_activation_consistency",
        ),
        {"schema": SCHEMA},
    )

    singleton: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=False)
    active_model_id: Mapped[int | None] = mapped_column(
        ForeignKey(f"{SCHEMA}.editorial_model.model_id")
    )
    activated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class EditorialRequest(Base):
    __tablename__ = "editorial_request"
    __table_args__ = (
        CheckConstraint("status IN ('pending', 'published', 'rejected')", name="editorial_request_status"),
        CheckConstraint("passage_index >= 0 AND line_start > 0 AND line_end >= line_start",
                        name="editorial_request_passage"),
        CheckConstraint("score > 0 AND score <= 1", name="editorial_request_score"),
        CheckConstraint(
            "(status = 'pending' AND reviewer IS NULL AND review_note IS NULL AND reviewed_at IS NULL) OR "
            "(status IN ('published', 'rejected') AND reviewer IS NOT NULL AND review_note IS NOT NULL "
            "AND reviewed_at IS NOT NULL AND reviewed_at >= requested_at AND lower(reviewer) <> lower(requester))",
            name="editorial_request_review_state",
        ),
        UniqueConstraint("series_id", "request_key", name="editorial_request_idempotency"),
        {"schema": SCHEMA},
    )

    request_id: Mapped[int] = mapped_column(BigInteger, Identity(), primary_key=True)
    series_id: Mapped[int] = mapped_column(ForeignKey(f"{SCHEMA}.product_series.series_id"))
    model_id: Mapped[int] = mapped_column(ForeignKey(f"{SCHEMA}.editorial_model.model_id"))
    request_key: Mapped[str | None] = mapped_column(Text)
    query: Mapped[str] = mapped_column(Text)
    requester: Mapped[str] = mapped_column(Text)
    requested_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    passage_index: Mapped[int] = mapped_column(Integer)
    section: Mapped[str] = mapped_column(Text)
    line_start: Mapped[int] = mapped_column(Integer)
    line_end: Mapped[int] = mapped_column(Integer)
    passage_text: Mapped[str] = mapped_column(Text)
    score: Mapped[float] = mapped_column(Float)
    status: Mapped[str] = mapped_column(Text, server_default="pending")
    reviewer: Mapped[str | None] = mapped_column(Text)
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    review_note: Mapped[str | None] = mapped_column(Text)


Index(
    "editorial_request_series_recent",
    EditorialRequest.series_id,
    EditorialRequest.requested_at.desc(),
    EditorialRequest.request_id.desc(),
)
Index(
    "editorial_request_series_status_recent",
    EditorialRequest.series_id,
    EditorialRequest.status,
    EditorialRequest.requested_at.desc(),
    EditorialRequest.request_id.desc(),
)


class Store:
    def __init__(self, database_url: str):
        self.engine = create_engine(database_url, pool_pre_ping=True)
        if self.engine.dialect.name != "postgresql":
            raise ValueError("The editorial ODS requires PostgreSQL.")

    def initialize(self) -> None:
        """Install the workflow tables and seed the educational series after Part III."""
        with self.engine.begin() as connection:
            connection.execute(
                text("SELECT pg_advisory_xact_lock(hashtext(:migration))"),
                {"migration": "insurance_eda.part4_editorial_schema"},
            )
            Base.metadata.create_all(
                connection,
                tables=[EditorialModel.__table__, EditorialState.__table__, EditorialRequest.__table__],
            )
            product_id = connection.scalar(
                select(Product.product_id).where(Product.line_of_business == "AH")
            )
            if product_id is None:
                raise ValueError("Install the Part III physical model before initializing Part IV.")
            connection.execute(
                insert(ProductSeries)
                .values(product_id=product_id, series_name=SERIES_NAME,
                        description="Human-reviewed educational source references for the AH portfolio.")
                .on_conflict_do_nothing(index_elements=[ProductSeries.product_id, ProductSeries.series_name])
            )
            connection.execute(insert(EditorialState).values(singleton=1).on_conflict_do_nothing())

    @staticmethod
    def _series_id(session: Session) -> int:
        return session.scalars(
            select(ProductSeries.series_id)
            .join(Product, Product.product_id == ProductSeries.product_id)
            .where(Product.line_of_business == "AH", ProductSeries.series_name == SERIES_NAME)
        ).one()

    @staticmethod
    def _state(session: Session) -> EditorialState:
        return session.scalars(select(EditorialState).where(EditorialState.singleton == 1)
                               .with_for_update()).one()

    @staticmethod
    def _active_sha(session: Session, state: EditorialState) -> str | None:
        if state.active_model_id is None:
            return None
        return session.scalars(
            select(AssetVersion.sha256)
            .join(EditorialModel, EditorialModel.source_version_id == AssetVersion.asset_version_id)
            .where(EditorialModel.model_id == state.active_model_id)
        ).one()

    def active_model(self) -> dict | None:
        with Session(self.engine) as session:
            return session.scalar(
                select(EditorialModel.payload)
                .join(EditorialState, EditorialState.active_model_id == EditorialModel.model_id)
                .where(EditorialState.singleton == 1)
            )

    def activate_model(
        self, model: dict, source_bytes: bytes, *, expected_active_sha: str | None
    ) -> dict:
        source_sha = sha256(source_bytes).hexdigest()
        if model["source_sha256"] != source_sha or model["source_url"] != PROVENANCE_URL:
            raise ValueError("The model and supplied source have inconsistent provenance.")
        expected_origin = "part3-artifact" if source_sha == BASELINE_SHA else "retrained"
        if model["fit_origin"] != expected_origin:
            raise ValueError("The model fit does not match its source version.")

        with Session(self.engine) as session, session.begin():
            # Serialize pointer changes, submission and decisions in that order.
            state = self._state(session)
            active_sha = self._active_sha(session, state)
            if active_sha == source_sha:
                return {"outcome": "unchanged", "model_id": state.active_model_id,
                        "source_sha256": source_sha}
            if active_sha != expected_active_sha:
                raise ValueError("The active model changed while refreshing. Retry with the current version.")

            source_asset_id = session.scalars(
                select(DataAsset.asset_id).where(DataAsset.manifest_asset_key == SOURCE_ASSET,
                                                 DataAsset.source_uri == PROVENANCE_URL)
            ).one()
            if source_sha != BASELINE_SHA:
                session.execute(
                    insert(AssetVersion)
                    .values(asset_id=source_asset_id, version_label=f"p4-sha256-{source_sha}",
                            retrieved_at=func.now(),
                            storage_uri=f"ods://insurance_eda.editorial_model/source/{source_sha}",
                            media_type="text/plain", sha256=source_sha, byte_size=len(source_bytes),
                            quality_status="PASSED")
                    .on_conflict_do_nothing(index_elements=[AssetVersion.asset_id, AssetVersion.sha256])
                )

            source_version_id = session.scalar(
                select(AssetVersion.asset_version_id)
                .where(AssetVersion.asset_id == source_asset_id, AssetVersion.sha256 == source_sha,
                       AssetVersion.byte_size == len(source_bytes), AssetVersion.media_type == "text/plain",
                       AssetVersion.quality_status == "PASSED")
            )
            if source_version_id is None:
                raise ValueError("The supplied source conflicts with the ODS dataset catalog.")
            registered = session.scalar(
                select(EditorialModel).where(EditorialModel.source_version_id == source_version_id)
            )
            if registered:
                # A replay may carry a different staging label. Retain the first capture's label.
                if registered.payload != {**model, "source_label": registered.source_label}:
                    raise ValueError("This source already has another registered model. Review version lineage.")
                outcome = "reactivated"
            else:
                part3_version = session.scalars(
                    select(AssetVersion.asset_version_id)
                    .join(DataAsset, DataAsset.asset_id == AssetVersion.asset_id)
                    .where(DataAsset.manifest_asset_key == PART3_ARTICLE_ASSET,
                           AssetVersion.sha256 == PART3_ARTICLE_SHA,
                           AssetVersion.quality_status == "PASSED")
                ).one()
                registered = EditorialModel(
                    source_version_id=source_version_id,
                    part3_artifact_version_id=part3_version,
                    source_bytes=source_bytes,
                    source_label=model["source_label"],
                    algorithm=model["algorithm"],
                    fit_origin=model["fit_origin"],
                    passage_count=len(model["passages"]),
                    metrics=model["metrics"],
                    payload=model,
                )
                session.add(registered)
                session.flush()
                outcome = "baseline" if source_sha == BASELINE_SHA else "retrained"
            state.active_model_id = registered.model_id
            state.activated_at = func.clock_timestamp()
            return {"outcome": outcome, "model_id": registered.model_id, "source_sha256": source_sha}

    def submit(
        self, query: str, model_sha: str, evidence: dict, requester: str, *,
        request_key: str | None = None,
    ) -> int:
        query = _required(query, "Search query", 250)
        requester = _required(requester, "Requester", 80)
        if request_key is not None:
            request_key = _required(request_key, "Request key", 80)
        passage_index = evidence.get("passage_index")
        if type(passage_index) is not int or passage_index < 0:
            raise ValueError("Select an evidence passage from the search result.")

        with Session(self.engine) as session, session.begin():
            state = self._state(session)
            series_id = self._series_id(session)
            if request_key is not None:
                existing = session.scalar(
                    select(EditorialRequest).where(EditorialRequest.series_id == series_id,
                                                    EditorialRequest.request_key == request_key)
                )
                if existing:
                    requested_sha = session.scalars(
                        select(AssetVersion.sha256)
                        .join(EditorialModel, EditorialModel.source_version_id == AssetVersion.asset_version_id)
                        .where(EditorialModel.model_id == existing.model_id)
                    ).one()
                    if (existing.query, existing.requester, existing.passage_index, requested_sha) != (
                        query, requester, passage_index, model_sha
                    ):
                        raise ValueError("This request key belongs to a different submission.")
                    return existing.request_id
            if state.active_model_id is None or self._active_sha(session, state) != model_sha:
                raise ValueError("The active source changed. Search again before submitting evidence.")

            model = session.scalars(
                select(EditorialModel.payload).where(EditorialModel.model_id == state.active_model_id)
            ).one()
            verified = next((hit for hit in search(model, query) if hit["passage_index"] == passage_index), None)
            if verified is None:
                raise ValueError("The selected passage was absent from the active model's top search results.")
            request = EditorialRequest(
                series_id=series_id,
                model_id=state.active_model_id,
                request_key=request_key,
                query=query,
                requester=requester,
                passage_index=passage_index,
                section=verified["section"],
                line_start=verified["line_start"],
                line_end=verified["line_end"],
                passage_text=verified["text"],
                score=min(verified["score"], 1.0),
            )
            session.add(request)
            session.flush()
            return request.request_id

    def decide(self, request_id: int, decision: str, reviewer: str, note: str) -> None:
        if decision not in {"published", "rejected"}:
            raise ValueError("Choose published or rejected.")
        reviewer = _required(reviewer, "Reviewer", 80)
        note = _required(note, "Review note", 500)
        with Session(self.engine) as session, session.begin():
            state = self._state(session)
            request = session.scalar(
                select(EditorialRequest)
                .where(EditorialRequest.request_id == request_id,
                       EditorialRequest.series_id == self._series_id(session))
                .with_for_update()
            )
            if request is None:
                raise ValueError("The editorial request does not exist.")
            if request.status != "pending":
                raise ValueError("This request already has a final decision.")
            if request.requester.casefold() == reviewer.casefold():
                raise ValueError("A different person must review the request.")
            if decision == "published" and request.model_id != state.active_model_id:
                raise ValueError("This evidence is stale. Reject it and submit a current search result.")
            request.status = decision
            request.reviewer = reviewer
            request.review_note = note
            request.reviewed_at = func.clock_timestamp()

    @staticmethod
    def _history_query(series_id: int, status: str | None, limit: int):
        if status not in {None, "pending", "published", "rejected"}:
            raise ValueError("Choose pending, published, rejected, or all statuses.")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("History limit must be between 1 and 100.")
        request = EditorialRequest
        statement = (
            select(request.request_id, request.query, request.status, request.requester, request.requested_at,
                   request.reviewer, request.review_note, request.reviewed_at, request.section,
                   request.line_start, request.line_end, request.passage_text, request.score,
                   request.model_id, AssetVersion.sha256.label("source_sha256"),
                   DataAsset.source_uri.label("source_url"), EditorialModel.source_label)
            .select_from(request)
            .join(EditorialModel, EditorialModel.model_id == request.model_id)
            .join(AssetVersion, AssetVersion.asset_version_id == EditorialModel.source_version_id)
            .join(DataAsset, DataAsset.asset_id == AssetVersion.asset_id)
            .where(request.series_id == series_id)
            .order_by(request.requested_at.desc(), request.request_id.desc())
            .limit(limit)
        )
        return statement.where(request.status == status) if status is not None else statement

    def history(self, status: str | None = None, limit: int = 25) -> list[dict]:
        with Session(self.engine) as session:
            statement = self._history_query(self._series_id(session), status, limit)
            return [dict(row) for row in session.execute(statement).mappings()]

    def versions(self) -> list[dict]:
        model = EditorialModel
        active = model.model_id == EditorialState.active_model_id
        statement = (
            select(model.model_id, AssetVersion.sha256.label("source_sha256"),
                   DataAsset.source_uri.label("source_url"), model.source_label, model.algorithm,
                   model.fit_origin, model.passage_count, model.metrics, model.created_at,
                   active.label("active"), EditorialState.activated_at)
            .select_from(model)
            .outerjoin(EditorialState, EditorialState.active_model_id == model.model_id)
            .join(AssetVersion, AssetVersion.asset_version_id == model.source_version_id)
            .join(DataAsset, DataAsset.asset_id == AssetVersion.asset_id)
            .order_by(model.model_id.desc())
        )
        with Session(self.engine) as session:
            versions = [dict(row) for row in session.execute(statement).mappings()]
        for version in versions:
            version["active"] = bool(version["active"])
        return versions

    def explain_history(
        self, status: str | None = None, limit: int = 25, *, prefer_index: bool = False
    ) -> list[str]:
        """Return the measured plan for the same bounded query used by the UI."""
        with Session(self.engine) as session, session.begin():
            if prefer_index:
                session.execute(text("SET LOCAL enable_seqscan = off"))
            statement = self._history_query(self._series_id(session), status, limit)
            compiled = statement.compile(dialect=self.engine.dialect)
            result = session.connection().exec_driver_sql(
                "EXPLAIN (ANALYZE, BUFFERS) " + str(compiled), compiled.params
            )
            return list(result.scalars())


def _required(value: str, label: str, limit: int) -> str:
    if not isinstance(value, str):
        raise ValueError(f"{label} must be text.")
    cleaned = value.strip()
    if not 1 <= len(cleaned) <= limit or "\x00" in cleaned:
        raise ValueError(f"{label} must contain 1 to {limit} valid characters.")
    return cleaned

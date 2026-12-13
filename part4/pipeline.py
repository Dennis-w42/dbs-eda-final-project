"""Fit and query the versioned NIDDK editorial retrieval model."""

from collections import Counter
from hashlib import sha256
import math
import re


BASELINE_SOURCE_SHA = "94b0f163d114acea7ce24f7c73658dd26110ea4983d8ca2bc65524192f721918"
SOURCE_URL = "https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes"
TITLE = "Risk Factors for Type 2 Diabetes"
SECTION_HEADINGS = (
    ("What are the risk factors for type 2 diabetes?", "Risk factors"),
    ("Does your weight put you at risk for type 2 diabetes?", "Weight management"),
    ("Body mass index", "Body mass index"),
    ("Waist circumference", "Waist circumference"),
)
MAX_SOURCE_BYTES = 256 * 1024
MAX_SOURCE_LINES = 500
MAX_LINE_LENGTH = 2000
MAX_VOCABULARY = 4000
CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]")
WORDS = re.compile(r"[a-z]+")
SENTENCE_END = re.compile(r"[.!?](?:[\d,]+)?[\u2019\u201d\"')\]]*$")
PROBES = (
    ("family history of diabetes", "Risk factors"),
    ("losing weight and being more physically active", "Weight management"),
    ("BMI calculator for adults", "Body mass index"),
    ("waist circumference measurement", "Waist circumference"),
    ("qzxvnonword", None),
)


def source_fingerprint(source_bytes: bytes) -> str:
    """Identify the exact staged input, including its line endings."""
    return sha256(source_bytes).hexdigest()


def _normalized_heading(text):
    return " ".join(text.split()).casefold()


def _read_source(source_bytes):
    if not 0 < len(source_bytes) <= MAX_SOURCE_BYTES:
        raise ValueError(f"The source must contain 1 to {MAX_SOURCE_BYTES:,} bytes.")
    try:
        text = source_bytes.decode("utf-8")
    except UnicodeDecodeError as error:
        raise ValueError("The source must be a UTF-8 text snapshot.") from error
    if CONTROL.search(text):
        raise ValueError("The source contains unsupported control characters.")
    lines = text.splitlines()
    if len(lines) > MAX_SOURCE_LINES or any(len(line) > MAX_LINE_LENGTH for line in lines):
        raise ValueError("The source exceeds the supported article line limits.")
    first_nonblank = next((line for line in lines if line.strip()), "")
    if _normalized_heading(first_nonblank) != _normalized_heading(TITLE):
        raise ValueError(f"The first nonempty line must be '{TITLE}'.")
    return lines


def _passage(section, first, last, lines):
    return {
        "section": section,
        "line_start": first + 1,
        "line_end": last + 1,
        "text": " ".join(line.strip() for line in lines[first:last + 1] if line.strip()),
    }


def _body_ranges(lines):
    expected = [heading for heading, _ in SECTION_HEADINGS] + ["References"]
    ranges = []
    normalized_lines = [_normalized_heading(line) for line in lines]
    for heading in expected:
        locations = [i for i, line in enumerate(normalized_lines) if line == _normalized_heading(heading)]
        if len(locations) != 1:
            raise ValueError(f"The source must contain one '{heading}' heading.")
        ranges.append(locations[0])
    if ranges != sorted(ranges):
        raise ValueError("The article sections and References must appear in the expected order.")
    return zip(SECTION_HEADINGS, ranges, ranges[1:])


def _updated_passages(lines, stop_words):
    passages = []
    for (_, section), heading_line, next_heading in _body_ranges(lines):
        body = [i for i in range(heading_line + 1, next_heading) if lines[i].strip()]
        vocabulary = set(_tokens(" ".join(lines[i] for i in body), stop_words))
        if len(vocabulary) < 4:
            raise ValueError(f"The '{section}' section needs substantive body text.")

        groups = []
        for i in body:
            if groups and i == groups[-1][-1] + 1 and not SENTENCE_END.search(lines[groups[-1][-1]].rstrip()):
                groups[-1].append(i)
            else:
                groups.append([i])

        if section == "Risk factors":
            # Keep the introductory block and combine nearby list items for context.
            prefix, remaining = groups[:3], groups[3:]
            grouped = [prefix] + [remaining[i:i + 2] for i in range(0, len(remaining), 2)]
            groups = [[line for group in block for line in group] for block in grouped]
        else:
            groups[0].insert(0, heading_line)
        passages.extend(_passage(section, group[0], group[-1], lines) for group in groups)
    return passages


def _tokens(text, stop_words):
    return [token for token in WORDS.findall(text.lower()) if token not in stop_words]


def _normalized_vector(counts, vocabulary, idf):
    values = [
        (1 + math.log(counts[word])) * weight if counts[word] else 0.0
        for word, weight in zip(vocabulary, idf, strict=True)
    ]
    length = math.sqrt(sum(value * value for value in values))
    return [value / length for value in values] if length else values


def _fit(passages, stop_words):
    counts = [Counter(_tokens(passage["text"], stop_words)) for passage in passages]
    if any(not count for count in counts):
        raise ValueError("Every indexed passage must contain searchable words.")
    document_frequency = Counter(word for count in counts for word in count)
    if len(document_frequency) > MAX_VOCABULARY:
        raise ValueError("The extracted vocabulary exceeds the supported article limit.")
    vocabulary = sorted(document_frequency)
    idf = [1 + math.log((1 + len(passages)) / (1 + document_frequency[word])) for word in vocabulary]
    tfidf = [_normalized_vector(count, vocabulary, idf) for count in counts]
    return vocabulary, idf, tfidf


def _load_baseline(lines, index):
    sections = index["sections"]
    bounds = index["lines"]
    if len(sections) != 13 or len(bounds) != len(sections):
        raise ValueError("The archived Part III index does not have its expected passage count.")
    if any(not 1 <= start <= end <= len(lines) for start, end in bounds):
        raise ValueError("The archived Part III index has invalid source line ranges.")
    passages = [
        _passage(section, start - 1, end - 1, lines)
        for section, (start, end) in zip(sections, bounds, strict=True)
    ]
    if {passage["section"] for passage in passages} != {label for _, label in SECTION_HEADINGS}:
        raise ValueError("The archived Part III index has unexpected section names.")
    vocabulary, idf, vectors = _fit(passages, set(index["stop_words"]))
    rows = [idf, *vectors]
    archived_rows = [index["idf"], *index["tfidf"]]
    if (index["vocabulary"] != vocabulary or len(rows) != len(archived_rows)
            or len({len(row) for row in archived_rows}) != 1
            or len(archived_rows[0]) != len(vocabulary)):
        raise ValueError("The archived Part III index dimensions do not match the pinned source.")
    pairs = zip(rows, archived_rows, strict=True)
    if any(not math.isclose(value, archived, rel_tol=1e-12, abs_tol=1e-12)
           for row, archived_row in pairs
           for value, archived in zip(row, archived_row, strict=True)):
        raise ValueError("The archived Part III weights do not match the pinned source.")
    # Serve the original vectors, including their original floating-point values.
    return passages, index["vocabulary"], index["idf"], index["tfidf"]


def search(model: dict, query: str, limit: int = 5) -> list[dict]:
    """Return passages ranked by cosine similarity, or abstain on no overlap."""
    if limit < 1:
        raise ValueError("The result limit must be positive.")
    counts = Counter(_tokens(query, set(model["stop_words"])))
    vector = _normalized_vector(counts, model["vocabulary"], model["idf"])
    if not any(vector):
        return []

    ranked = []
    for i, row in enumerate(model["tfidf"]):
        score = sum(query_weight * source_weight for query_weight, source_weight in zip(vector, row, strict=True))
        if score > 0:
            ranked.append((score, i))
    ranked.sort(key=lambda item: (-item[0], item[1]))
    return [
        {**model["passages"][i], "passage_index": i, "score": min(score, 1.0)}
        for score, i in ranked[:limit]
    ]


def _metrics(model):
    probes = []
    for query, expected in PROBES:
        hits = search(model, query, limit=1)
        actual = hits[0]["section"] if hits else None
        probes.append({"query": query, "expected_section": expected, "actual_section": actual,
                       "passed": actual == expected})
    return {
        "passage_count": len(model["passages"]),
        "section_count": len({passage["section"] for passage in model["passages"]}),
        "term_count": len(model["vocabulary"]),
        "probe_passed": sum(probe["passed"] for probe in probes),
        "probe_total": len(probes),
        "probes": probes,
    }


def build_model(source_bytes: bytes, baseline_source: bytes, baseline_index: dict,
                *, source_label: str | None = None) -> dict:
    """Reuse the archived Part III fit for canonical bytes, or train a fresh fit."""
    if source_fingerprint(baseline_source) != BASELINE_SOURCE_SHA:
        raise ValueError("The local baseline does not match the pinned Part II source.")

    fingerprint = source_fingerprint(source_bytes)
    lines = _read_source(source_bytes)
    if fingerprint == BASELINE_SOURCE_SHA:
        passages, vocabulary, idf, tfidf = _load_baseline(lines, baseline_index)
        fit_origin = "part3-artifact"
        default_label = "Part II NIDDK snapshot"
    else:
        stop_words = set(baseline_index["stop_words"])
        passages = _updated_passages(lines, stop_words)
        vocabulary, idf, tfidf = _fit(passages, stop_words)
        fit_origin = "retrained"
        default_label = "Staged NIDDK-format source"

    if source_label is not None and (not source_label.strip() or len(source_label) > 80
                                     or source_label.splitlines() != [source_label]):
        raise ValueError("The source label must be one line of 1 to 80 characters.")
    model = {
        "algorithm": "TF-IDF cosine",
        "fit_origin": fit_origin,
        "source_sha256": fingerprint,
        "source_url": SOURCE_URL,
        "source_label": source_label or default_label,
        "passages": passages,
        "stop_words": baseline_index["stop_words"],
        "vocabulary": vocabulary,
        "idf": idf,
        "tfidf": tfidf,
    }
    model["metrics"] = _metrics(model)
    return model

"""Kalibrasi ambang batas dari log pemindaian (scripts.calibrate_threshold)."""

import pytest

from scripts import calibrate_threshold as calibrate


def row(uji: str, skor: str, nama: str = "", sumber: str = "foto") -> dict[str, str]:
    return {"uji": uji, "skor": skor, "nama": nama, "sumber": sumber}


def samples(*rows: dict[str, str]) -> list[calibrate.Sample]:
    return calibrate.samples_from_rows(list(rows))


def test_unlabelled_rows_and_bad_scores_are_skipped():
    assert calibrate.make_sample(row("", "0.9", "Ahmad")) is None
    assert calibrate.make_sample(row("Ahmad", "", "Ahmad")) is None
    assert calibrate.make_sample(row("Ahmad", "bukan-angka", "Ahmad")) is None
    assert calibrate.make_sample(row("Ahmad", "nan", "Ahmad")) is None


def test_genuine_rejected_rows_are_assumed_correct_at_lower_thresholds():
    # Nama kosong = sistem menolak; identitas terbaik tidak tercatat.
    sample = calibrate.make_sample(row("Ahmad", "0.72", ""))
    assert sample == calibrate.Sample(genuine=True, score=0.72, correct_identity=True)


def test_genuine_row_matched_to_another_name_is_a_failure():
    sample = calibrate.make_sample(row("Ahmad", "0.91", "Budi"))
    assert sample == calibrate.Sample(genuine=True, score=0.91, correct_identity=False)


def test_impostor_labels_are_recognised_in_any_case():
    for label in ("impostor", "IMPOSTOR", "palsu", "asing"):
        sample = calibrate.make_sample(row(label, "0.8"))
        assert sample is not None and sample.genuine is False


def test_evaluate_counts_far_and_frr_at_a_threshold():
    data = samples(
        row("Ahmad", "0.90", "Ahmad"),
        row("Siti", "0.80", ""),
        row("impostor", "0.70"),
        row("impostor", "0.60"),
    )

    strict = calibrate.evaluate(data, 0.75)
    assert (strict.tp, strict.tn, strict.fp, strict.fn) == (2, 2, 0, 0)
    assert strict.accuracy == 1.0 and strict.far == 0.0 and strict.frr == 0.0

    loose = calibrate.evaluate(data, 0.65)
    assert (loose.tp, loose.tn, loose.fp, loose.fn) == (2, 1, 1, 0)
    assert loose.far == pytest.approx(0.5) and loose.frr == 0.0


def test_wrong_identity_is_reported_separately_from_impostor_acceptance():
    data = samples(row("Ahmad", "0.95", "Budi"), row("impostor", "0.60"))
    metrics = calibrate.evaluate(data, 0.75)
    assert (metrics.tp, metrics.fn, metrics.fp, metrics.wrong_identity) == (0, 1, 0, 1)
    assert metrics.far == 0.0 and metrics.frr == 1.0


def test_suggest_picks_a_threshold_that_separates_genuine_and_impostor():
    data = samples(
        row("Ahmad", "0.90", "Ahmad"),
        row("Siti", "0.80", "Siti"),
        row("impostor", "0.70"),
        row("impostor", "0.60"),
    )

    suggestion = calibrate.suggest(data)

    assert suggestion is not None
    assert 0.70 < suggestion.threshold <= 0.80
    assert suggestion.metrics.far == 0.0 and suggestion.metrics.frr == 0.0


def test_suggest_returns_none_without_samples():
    assert calibrate.suggest([]) is None

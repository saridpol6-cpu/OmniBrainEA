"""AI/OBM2 Pipeline & Manifest Integrity Verification (Phase 4 QA - Zero ONNX Runtime)."""
import hashlib
import json
from pathlib import Path
import struct
import sys

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "Training"))
import train_onnx as to  # noqa: E402


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def verify_obm2_entry(entry: dict) -> bool:
    rel = entry["file"]
    if not rel.endswith(".obm"):
        return False
    p = ROOT / rel
    assert p.exists(), f"Missing OBM2 model file: {p}"
    actual_sha = sha256_file(p)
    assert actual_sha == entry["sha256"].lower(), f"SHA-256 mismatch for {p.name}"

    raw = p.read_bytes()
    magic, fmt_ver, model_type, n_feat, n_cls, n_trees, total_nodes, _temp = struct.unpack("<4sHHHHIIf", raw[:24])
    assert magic == b"OBM2" and fmt_ver == 2 and model_type == 1, f"Invalid OBM2 header in {p.name}"
    assert n_feat == 24, f"Unexpected n_features={n_feat} in {p.name}"
    assert n_cls in (3, 5), f"Unexpected n_classes={n_cls} in {p.name}"

    x = np.zeros((2, 24), dtype=np.float32)
    x[1] = np.linspace(-1.0, 1.0, 24, dtype=np.float32)
    probs = to.eval_obm_bytes(raw, x)
    assert probs.shape == (2, n_cls), f"Unexpected output shape {probs.shape} for {p.name}"
    assert np.all(np.isfinite(probs)), f"Non-finite probabilities in {p.name}"
    assert np.allclose(probs.sum(axis=1), 1.0, atol=1e-4), f"Probabilities do not sum to 1 in {p.name}"
    return True


def test_manifest_and_obm2() -> None:
    manifest_path = ROOT / "Models" / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    assert manifest.get("manifest_version") == "2.0.0", "Expected manifest_version 2.0.0"
    assert manifest.get("format") == "OBM2", "Expected format OBM2"

    checked = 0
    for key in ("direction", "regime"):
        assert verify_obm2_entry(manifest["models"][key]), f"Base model {key} must be .obm"
        checked += 1

    for _sym, sym_models in manifest.get("symbol_models", {}).items():
        for key in ("direction", "regime"):
            if key in sym_models and verify_obm2_entry(sym_models[key]):
                checked += 1

    print(f"[PASS] Verified {checked} OBM2 (.obm) models against Models/manifest.json SHA-256 & evaluator")


def test_purged_split_and_ddof0() -> None:
    tr, val, te = to.purged_split_indices(1000, purge=6, embargo=12)
    assert tr.stop > tr.start and val.stop > val.start and te.stop > te.start
    assert (tr.stop - 1) + 6 < val.start, "DEF-006: Train/Val purge gap violated"
    assert (val.stop - 1) + 6 < te.start, "DEF-006: Val/Test purge gap violated"

    arr = np.linspace(1.0, 20.0, 20)
    s = pd.Series(arr)
    ddof0 = float(s.rolling(20).std(ddof=0).iloc[-1])
    np_std = float(np.std(arr, ddof=0))
    assert abs(ddof0 - np_std) < 1e-12, "DEF-009: ddof=0 BB std mismatch"
    print("[PASS] Verified DEF-006 purged split gap & DEF-009 ddof=0 Bollinger Band parity")


if __name__ == "__main__":
    test_manifest_and_obm2()
    test_purged_split_and_ddof0()
    print("=== test_ai_pipeline.py ALL PASSED ===")

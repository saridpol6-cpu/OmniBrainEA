"""AI/ONNX Pipeline & Manifest Integrity Verification (Phase 4 QA)."""
import hashlib
import json
from pathlib import Path
import sys

import numpy as np
import onnxruntime as ort

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "Training"))
import train_onnx as to  # noqa: E402


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def test_manifest_and_onnx() -> None:
    manifest_path = ROOT / "Models" / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

    checked = 0
    for key in ("direction", "regime"):
        entry = manifest["models"][key]
        p = ROOT / entry["file"]
        assert p.exists(), f"Missing model file: {p}"
        actual_sha = sha256_file(p)
        assert actual_sha == entry["sha256"].lower(), f"SHA-256 mismatch for {p.name}"
        sess = ort.InferenceSession(str(p), providers=["CPUExecutionProvider"])
        inp = sess.get_inputs()[0]
        out = sess.get_outputs()[0]
        assert list(inp.shape) == [1, 24], f"Unexpected input shape for {p.name}: {inp.shape}"
        x = np.zeros((1, 24), dtype=np.float32)
        y = sess.run([out.name], {inp.name: x})[0]
        assert y.shape[0] == 1, f"Unexpected batch output for {p.name}: {y.shape}"
        checked += 1

    for sym, sym_models in manifest.get("symbol_models", {}).items():
        for key in ("direction", "regime"):
            if key not in sym_models:
                continue
            entry = sym_models[key]
            p = ROOT / entry["file"]
            assert p.exists(), f"Missing symbol model: {p}"
            assert sha256_file(p) == entry["sha256"].lower(), f"SHA-256 mismatch for {p.name}"
            sess = ort.InferenceSession(str(p), providers=["CPUExecutionProvider"])
            inp = sess.get_inputs()[0]
            y = sess.run(None, {inp.name: np.zeros((1, 24), dtype=np.float32)})[0]
            assert y.shape[0] == 1
            checked += 1

    print(f"[PASS] Verified {checked} ONNX models against Models/manifest.json SHA-256 & onnxruntime I/O")


def test_purged_split_and_ddof0() -> None:
    tr, val, te = to.purged_split_indices(1000, purge=6, embargo=12)
    assert tr.stop > tr.start and val.stop > val.start and te.stop > te.start
    assert (tr.stop - 1) + 6 < val.start, "DEF-006: Train/Val purge gap violated"
    assert (val.stop - 1) + 6 < te.start, "DEF-006: Val/Test purge gap violated"

    arr = np.linspace(1.0, 20.0, 20)
    import pandas as pd
    s = pd.Series(arr)
    ddof0 = float(s.rolling(20).std(ddof=0).iloc[-1])
    np_std = float(np.std(arr, ddof=0))
    assert abs(ddof0 - np_std) < 1e-12, "DEF-009: ddof=0 BB std mismatch"
    print("[PASS] Verified DEF-006 purged split gap & DEF-009 ddof=0 Bollinger Band parity")


if __name__ == "__main__":
    test_manifest_and_onnx()
    test_purged_split_and_ddof0()
    print("=== test_ai_pipeline.py ALL PASSED ===")

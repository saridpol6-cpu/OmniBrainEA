"""
OB-MAAT Real ONNX Training Pipeline (Chronological, Leakage-Free)
Matches Models/manifest.json schema v1.0.0 & Include/AI/Features.mqh exactly.
"""
import argparse
import hashlib
import json
import os
import shutil
from pathlib import Path
import numpy as np
import pandas as pd
from sklearn.neural_network import MLPClassifier
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import accuracy_score, classification_report, log_loss
from skl2onnx import convert_sklearn
from skl2onnx.common.data_types import FloatTensorType
import onnxruntime as ort


def sanitize_symbol_token(symbol: str) -> str:
    if not symbol:
        return "UNKNOWN"
    forbidden = set('/\\:*?"<>| ')
    cleaned = "".join("_" if (ch in forbidden or ord(ch) < 32) else ch for ch in symbol.strip())
    return cleaned or "UNKNOWN"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def apply_temperature(probs: np.ndarray, temperature: float) -> np.ndarray:
    """Power/temperature scaling on already-normalized class probabilities."""
    t = max(float(temperature), 1e-3)
    logits = np.log(np.clip(np.asarray(probs, dtype=np.float64), 1e-12, 1.0)) / t
    logits -= logits.max(axis=1, keepdims=True)
    exp = np.exp(logits)
    return exp / exp.sum(axis=1, keepdims=True)


def fit_temperature(probs: np.ndarray, y: np.ndarray, n_classes: int) -> tuple[float, float]:
    """Fit one temperature on the validation split by minimizing log-loss.

    Returns (temperature, validation_log_loss). The EA applies the same power
    scaling locally (Include/AI/Direction.mqh -> Calibrate()).
    """
    labels = list(range(n_classes))
    grid = np.linspace(0.20, 4.00, 191)
    best_t, best_loss = 1.0, float("inf")
    for t in grid:
        loss = float(log_loss(y, apply_temperature(probs, t), labels=labels))
        if loss < best_loss:
            best_loss, best_t = loss, float(t)
    return best_t, best_loss


def brier_score_multiclass(probs: np.ndarray, y: np.ndarray, n_classes: int) -> float:
    onehot = np.zeros_like(probs)
    onehot[np.arange(len(y)), y] = 1.0
    return float(np.mean(np.sum((probs - onehot) ** 2, axis=1)))


def expected_calibration_error(probs: np.ndarray, y: np.ndarray, bins: int = 10) -> float:
    """Top-label ECE: how far confidence is from observed accuracy."""
    conf = probs.max(axis=1)
    pred = probs.argmax(axis=1)
    hit = (pred == y).astype(np.float64)
    edges = np.linspace(0.0, 1.0, bins + 1)
    total = float(len(y))
    ece = 0.0
    for i in range(bins):
        if i == 0:
            mask = (conf >= edges[i]) & (conf <= edges[i + 1])
        else:
            mask = (conf > edges[i]) & (conf <= edges[i + 1])
        if not mask.any():
            continue
        ece += (mask.sum() / total) * abs(hit[mask].mean() - conf[mask].mean())
    return float(ece)


def balanced_sample_weight(y: np.ndarray, n_classes: int) -> np.ndarray:
    counts = np.bincount(y, minlength=n_classes).astype(np.float64)
    per_class = len(y) / (n_classes * np.maximum(counts, 1.0))
    return per_class[y]


def default_common_files_dir() -> Path:
    appdata = os.environ.get("APPDATA", "")
    if appdata:
        return Path(appdata) / "MetaQuotes" / "Terminal" / "Common" / "Files"
    return Path.home() / "AppData" / "Roaming" / "MetaQuotes" / "Terminal" / "Common" / "Files"


def copy_models_to_dir(src_dir: Path, dst_dir: Path, filenames: list[str]) -> list[Path]:
    dst_dir.mkdir(parents=True, exist_ok=True)
    copied: list[Path] = []
    for fname in filenames:
        src = src_dir / fname
        if not src.exists():
            continue
        dst = dst_dir / fname
        if src.resolve() == dst.resolve():
            copied.append(dst)
            continue
        tmp = dst.with_suffix(dst.suffix + ".tmp")
        shutil.copy2(src, tmp)
        os.replace(tmp, dst)
        copied.append(dst)
    return copied


def write_calibration_file(out_dir: Path, symbol: str, temperatures: dict[str, float], metrics: dict[str, dict]) -> Path:
    """Write Models/calibration_<SYMBOL>.json read by the EA at init/hot-reload."""
    sym_token = sanitize_symbol_token(symbol)
    payload = {
        "schema": "1.0.0",
        "system": "OB-MAAT",
        "symbol": symbol,
        "direction_temperature": round(float(temperatures["direction"]), 6),
        "regime_temperature": round(float(temperatures["regime"]), 6),
        "metrics": metrics,
    }
    path = out_dir / f"calibration_{sym_token}.json"
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    os.replace(tmp, path)
    return path


def sync_model_artifacts(
    src_dir: Path,
    filenames: list[str],
    repo_models: Path | None = None,
    common_files: Path | None = None,
    terminal_data_path: Path | None = None,
) -> list[Path]:
    targets: list[Path] = []
    if repo_models is not None:
        targets.append(repo_models)
    if common_files is not None:
        targets.append(common_files / "Models")
    if terminal_data_path is not None:
        targets.append(terminal_data_path / "MQL5" / "Models")
        targets.append(terminal_data_path / "MQL5" / "Files" / "Models")

    copied_paths: list[Path] = []
    for target in targets:
        copied_paths.extend(copy_models_to_dir(src_dir, target, filenames))
    return copied_paths


def load_csv_bars(m5_csv: Path, h1_csv: Path):
    df_m5 = pd.read_csv(m5_csv)
    df_h1 = pd.read_csv(h1_csv)
    if len(df_m5) < 500 or len(df_h1) < 100:
        raise RuntimeError(f"Insufficient CSV history (M5={len(df_m5)}, H1={len(df_h1)})")
    df_m5["time"] = pd.to_datetime(df_m5["time"], unit="s") if pd.api.types.is_numeric_dtype(df_m5["time"]) else pd.to_datetime(df_m5["time"])
    df_h1["time"] = pd.to_datetime(df_h1["time"], unit="s") if pd.api.types.is_numeric_dtype(df_h1["time"]) else pd.to_datetime(df_h1["time"])
    return df_m5, df_h1


def load_mt5_bars(symbol: str, bars_m5: int = 20000):
    import MetaTrader5 as mt5
    if not mt5.initialize():
        raise RuntimeError(f"MT5 initialize failed: {mt5.last_error()}")
    try:
        r_m5 = mt5.copy_rates_from_pos(symbol, mt5.TIMEFRAME_M5, 1, bars_m5)
        r_h1 = mt5.copy_rates_from_pos(symbol, mt5.TIMEFRAME_H1, 1, max(2000, bars_m5 // 10))
        if r_m5 is None or r_h1 is None or len(r_m5) < 500:
            raise RuntimeError(f"Insufficient MT5 history for {symbol}")
        df_m5 = pd.DataFrame(r_m5)
        df_h1 = pd.DataFrame(r_h1)
        df_m5["time"] = pd.to_datetime(df_m5["time"], unit="s")
        df_h1["time"] = pd.to_datetime(df_h1["time"], unit="s")
        return df_m5, df_h1
    finally:
        mt5.shutdown()


def compute_atr(df: pd.DataFrame, period: int = 14) -> pd.Series:
    high_low = df["high"] - df["low"]
    high_close = (df["high"] - df["close"].shift(1)).abs()
    low_close = (df["low"] - df["close"].shift(1)).abs()
    tr = pd.concat([high_low, high_close, low_close], axis=1).max(axis=1)
    return tr.ewm(alpha=1.0 / period, adjust=False).mean()


def compute_rsi(close: pd.Series, period: int = 14) -> pd.Series:
    delta = close.diff()
    gain = delta.clip(lower=0.0).ewm(alpha=1.0 / period, adjust=False).mean()
    loss = (-delta.clip(upper=0.0)).ewm(alpha=1.0 / period, adjust=False).mean()
    rs = gain / loss.replace(0.0, np.nan)
    return 100.0 - (100.0 / (1.0 + rs))


def compute_adx(df: pd.DataFrame, period: int = 14):
    up = df["high"].diff()
    down = -df["low"].diff()
    plus_dm = np.where((up > down) & (up > 0), up, 0.0)
    minus_dm = np.where((down > up) & (down > 0), down, 0.0)
    atr = compute_atr(df, period).replace(0.0, np.nan)
    plus_di = 100.0 * pd.Series(plus_dm, index=df.index).ewm(alpha=1.0 / period, adjust=False).mean() / atr
    minus_di = 100.0 * pd.Series(minus_dm, index=df.index).ewm(alpha=1.0 / period, adjust=False).mean() / atr
    dx = 100.0 * (plus_di - minus_di).abs() / (plus_di + minus_di).replace(0.0, np.nan)
    adx = dx.ewm(alpha=1.0 / period, adjust=False).mean()
    return adx, plus_di, minus_di


def build_market_24_features(df_m5: pd.DataFrame, df_h1: pd.DataFrame, point: float) -> pd.DataFrame:
    df = df_m5.copy()
    c = df["close"]
    atr = compute_atr(df, 14).replace(0.0, np.nan)
    ema20 = c.ewm(span=20, adjust=False).mean()
    ema50 = c.ewm(span=50, adjust=False).mean()
    ema200 = c.ewm(span=200, adjust=False).mean()
    rsi14 = compute_rsi(c, 14)
    adx14, pdi, mdi = compute_adx(df, 14)
    bb_mid = c.rolling(20).mean()
    bb_std = c.rolling(20).std()
    bb_up = bb_mid + 2.0 * bb_std
    bb_lo = bb_mid - 2.0 * bb_std
    bar_range = (df["high"] - df["low"]).clip(lower=point)

    # H1 trend bias merged backward (strictly closed H1 bars -> no look-ahead)
    h1 = df_h1[["time", "close"]].copy()
    h1["h1_atr"] = compute_atr(df_h1, 14).replace(0.0, np.nan)
    h1["h1_ema20"] = h1["close"].ewm(span=20, adjust=False).mean()
    h1["h1_ema50"] = h1["close"].ewm(span=50, adjust=False).mean()
    h1["h1_bias"] = ((h1["h1_ema20"] - h1["h1_ema50"]) / h1["h1_atr"]).shift(1)
    h1["h1_time"] = h1["time"]
    merged = pd.merge_asof(df.sort_values("time"), h1[["h1_time", "h1_bias"]].sort_values("h1_time"),
                           left_on="time", right_on="h1_time", direction="backward")

    feat = pd.DataFrame(index=df.index)
    feat["ret_1"] = (c - c.shift(1)) / atr
    feat["ret_3"] = (c - c.shift(3)) / atr
    feat["ret_10"] = (c - c.shift(10)) / atr
    feat["close_ema20_atr"] = (c - ema20) / atr
    feat["close_ema50_atr"] = (c - ema50) / atr
    feat["close_ema200_atr"] = (c - ema200) / atr
    feat["ema20_ema50_atr"] = (ema20 - ema50) / atr
    feat["ema20_slope_atr"] = (ema20 - ema20.shift(3)) / (3.0 * atr)
    feat["rsi_14_norm"] = (rsi14 - 50.0) / 25.0
    feat["adx_14_norm"] = (adx14 - 25.0) / 15.0
    feat["di_diff_norm"] = (pdi - mdi) / 50.0
    feat["atr_rel_ratio"] = (atr / c) * 100.0
    feat["atr_expansion"] = atr / atr.rolling(20).mean().replace(0.0, np.nan) - 1.0
    feat["bb_width_norm"] = (bb_up - bb_lo) / c * 100.0
    feat["bb_pos"] = (c - bb_mid) / (0.5 * (bb_up - bb_lo)).replace(0.0, np.nan)
    feat["range_compression"] = bar_range / atr - 1.0
    feat["body_ratio"] = (c - df["open"]) / bar_range
    feat["upper_wick_ratio"] = (df["high"] - np.maximum(df["open"], c)) / bar_range
    feat["lower_wick_ratio"] = (np.minimum(df["open"], c) - df["low"]) / bar_range
    feat["spread_atr_ratio"] = (df["spread"] * point) / atr
    feat["tick_vol_ratio"] = df["tick_volume"] / df["tick_volume"].rolling(20).mean().replace(0.0, np.nan) - 1.0
    feat["h1_trend_bias"] = merged["h1_bias"].values
    hours = df["time"].dt.hour.astype(float)
    feat["hour_sin"] = np.sin(2.0 * np.pi * hours / 24.0)
    feat["hour_cos"] = np.cos(2.0 * np.pi * hours / 24.0)

    return feat.clip(-5.0, 5.0), atr


def export_onnx(model, n_features: int, output_name: str, out_path: Path):
    initial_type = [("features", FloatTensorType([1, n_features]))]
    onx = convert_sklearn(
        model,
        initial_types=initial_type,
        options={id(model): {"zipmap": False}},
        target_opset=15,
    )
    # Remove label output (output[0]) and rename probability tensor everywhere
    prob_out = onx.graph.output[1]
    old_name = prob_out.name
    prob_out.name = output_name
    for node in onx.graph.node:
        for idx, inp in enumerate(node.input):
            if inp == old_name:
                node.input[idx] = output_name
        for idx, out in enumerate(node.output):
            if out == old_name:
                node.output[idx] = output_name
    onx.graph.output.remove(onx.graph.output[0])
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = out_path.with_suffix(".onnx.tmp")
    with tmp_path.open("wb") as f:
        f.write(onx.SerializeToString())
    os.replace(tmp_path, out_path)

    sess = ort.InferenceSession(str(out_path))
    dummy = np.zeros((1, n_features), dtype=np.float32)
    res = sess.run([output_name], {"features": dummy})[0]
    assert res.shape[0] == 1 and np.isfinite(res).all(), f"Invalid ONNX output for {out_path}"
    print(f"Verified ONNX export: {out_path.name} -> input (1,{n_features}), output {res.shape}")


def train_and_evaluate(X: np.ndarray, y: np.ndarray, expected_classes: int, name: str, out_name: str, out_path: Path) -> dict:
    n = len(X)
    i_tr = int(n * 0.60)
    i_val = int(n * 0.80)
    X_tr, y_tr = X[:i_tr], y[:i_tr]
    X_val, y_val = X[i_tr:i_val], y[i_tr:i_val]
    X_te, y_te = X[i_val:], y[i_val:]

    labels = list(range(expected_classes))

    clf = Pipeline([
        ("scaler", StandardScaler()),
        ("mlp", MLPClassifier(
            hidden_layer_sizes=(64, 32),
            activation="relu",
            alpha=1e-3,
            max_iter=300,
            early_stopping=False,
            n_iter_no_change=15,
            random_state=42,
        )),
    ])
    # Balanced class weights: HOLD usually dominates, which biases the direction head
    clf.fit(X_tr, y_tr, mlp__sample_weight=balanced_sample_weight(y_tr, expected_classes))
    if len(clf.classes_) != expected_classes:
        found = [int(c) for c in clf.classes_]
        missing = [c for c in range(expected_classes) if c not in found]
        raise RuntimeError(
            f"{name}: expected {expected_classes} classes, got {found} (missing {missing}). "
            "Use more history or fewer label thresholds so every class appears in the training split."
        )

    val_prob = clf.predict_proba(X_val)
    temperature, val_loss_cal = fit_temperature(val_prob, y_val, expected_classes)

    raw_te_prob = clf.predict_proba(X_te)
    te_prob = apply_temperature(raw_te_prob, temperature)
    raw_te_pred = clf.predict(X_te)
    cal_te_pred = te_prob.argmax(axis=1)

    raw_acc = float(accuracy_score(y_te, raw_te_pred))
    cal_acc = float(accuracy_score(y_te, cal_te_pred))
    cal_loss = float(log_loss(y_te, te_prob, labels=labels))
    brier = brier_score_multiclass(te_prob, y_te, expected_classes)
    ece = expected_calibration_error(te_prob, y_te)

    counts = np.bincount(y_te, minlength=expected_classes)
    baseline_acc = float(counts.max() / max(len(y_te), 1))

    print(f"\n=== {name} OOS Test Metrics (n={len(X_te)}) ===")
    print(f"Class balance (test): {counts.tolist()}")
    print(f"Temperature: {temperature:.3f} | Val LogLoss (calibrated): {val_loss_cal:.4f}")
    print(f"Test Acc: {cal_acc:.4f} (raw {raw_acc:.4f}) | Test LogLoss: {cal_loss:.4f}")
    print(f"Test Brier: {brier:.4f} | Top-label ECE: {ece:.4f} | Majority baseline acc: {baseline_acc:.4f}")
    if cal_acc < baseline_acc:
        print(f"WARNING: {name} test accuracy is below the majority-class baseline; treat this model as low quality.")
    print(classification_report(y_te, cal_te_pred, zero_division=0))

    export_onnx(clf, X.shape[1], out_name, out_path)
    return {
        "sha256": sha256_file(out_path),
        "temperature": temperature,
        "test_acc": cal_acc,
        "test_acc_raw": raw_acc,
        "test_log_loss": cal_loss,
        "test_brier": brier,
        "test_ece": ece,
        "val_log_loss": val_loss_cal,
        "majority_baseline_acc": baseline_acc,
        "test_class_counts": [int(c) for c in counts],
    }


def run_training(
    symbol: str = "XAUUSDm",
    point: float = 0.001,
    bars: int = 20000,
    horizon: int = 6,
    from_csv: bool = False,
    m5_csv: Path | None = None,
    h1_csv: Path | None = None,
    out_dir: Path | None = None,
    manifest_path: Path | None = None,
    common_files: Path | None = None,
    terminal_data_path: Path | None = None,
    sync_targets: bool = True,
):
    root = Path(__file__).resolve().parent.parent
    repo_models = root / "Models"
    out_dir = out_dir or repo_models
    manifest_path = manifest_path or (out_dir / "manifest.json")

    if from_csv:
        if m5_csv is None or h1_csv is None:
            raise ValueError("--m5-csv and --h1-csv are required with --from-csv")
        df_m5, df_h1 = load_csv_bars(m5_csv, h1_csv)
    else:
        df_m5, df_h1 = load_mt5_bars(symbol, bars)

    feat_24, atr = build_market_24_features(df_m5, df_h1, point)

    # Strictly forward-looking labels (no leakage into features)
    fwd_ret = (df_m5["close"].shift(-horizon) - df_m5["close"]) / atr
    y_dir = np.where(fwd_ret > 0.75, 0, np.where(fwd_ret < -0.75, 1, 2))  # 0=BUY,1=SELL,2=HOLD

    # Regime labels: 0=SIDEWAY,1=BULL,2=BEAR,3=HIGH_VOL,4=ABNORMAL
    y_reg = np.where((feat_24["atr_expansion"] > 1.5) | (feat_24["spread_atr_ratio"] > 0.25), 4,
            np.where(feat_24["atr_expansion"] > 0.6, 3,
            np.where(feat_24["ema20_ema50_atr"] > 0.5, 1,
            np.where(feat_24["ema20_ema50_atr"] < -0.5, 2, 0))))

    valid = feat_24.notna().all(axis=1) & fwd_ret.notna()
    X24 = feat_24.loc[valid].to_numpy(dtype=np.float32)
    y_dir = y_dir[valid.values]
    y_reg = y_reg[valid.values]

    sym_token = sanitize_symbol_token(symbol)
    dir_filename = f"ob_maat_direction_{sym_token}_v1.onnx"
    reg_filename = f"ob_maat_regime_{sym_token}_v1.onnx"

    dir_res = train_and_evaluate(X24, y_dir, 3, f"Direction ({sym_token})", "probabilities", out_dir / dir_filename)
    reg_res = train_and_evaluate(X24, y_reg, 5, f"Regime ({sym_token})", "regime_probs", out_dir / reg_filename)
    dir_sha, dir_acc = dir_res["sha256"], dir_res["test_acc"]
    reg_sha, reg_acc = reg_res["sha256"], reg_res["test_acc"]
    calibration_path = write_calibration_file(
        out_dir,
        symbol,
        {"direction": dir_res["temperature"], "regime": reg_res["temperature"]},
        {"direction": dir_res, "regime": reg_res},
    )
    print(f"Wrote calibration file {calibration_path.name}")

    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    else:
        manifest = {
            "manifest_version": "1.0.0",
            "system": "OB-MAAT",
            "feature_schema_version": "1.0.0",
            "models_present": True,
            "symbol_models": {},
        }
    manifest["models_present"] = True
    symbol_models = manifest.setdefault("symbol_models", {})
    symbol_models[sym_token] = {
        "symbol": symbol,
        "calibration_file": f"Models/{calibration_path.name}",
        "direction": {
            "file": f"Models/{dir_filename}",
            "version": "1.0.0",
            "sha256": dir_sha,
            "temperature": round(dir_res["temperature"], 6),
            "metrics": {k: v for k, v in dir_res.items() if k not in ("sha256", "temperature")},
        },
        "regime": {
            "file": f"Models/{reg_filename}",
            "version": "1.0.0",
            "sha256": reg_sha,
            "temperature": round(reg_res["temperature"], 6),
            "metrics": {k: v for k, v in reg_res.items() if k not in ("sha256", "temperature")},
        },
    }
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_manifest = manifest_path.with_suffix(".json.tmp")
    tmp_manifest.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    os.replace(tmp_manifest, manifest_path)
    print(f"\nUpdated {manifest_path} with per-symbol ({sym_token}) ONNX SHA-256 checksums.")

    if sync_targets:
        is_repo_out = out_dir.resolve() == repo_models.resolve()
        effective_common = common_files or (default_common_files_dir() if is_repo_out else None)
        copied = sync_model_artifacts(
            src_dir=out_dir,
            filenames=[dir_filename, reg_filename, calibration_path.name, "manifest.json"],
            repo_models=None,
            common_files=effective_common,
            terminal_data_path=terminal_data_path,
        )
        if copied:
            print(f"Synced model artifacts to {len(copied)} destination file(s).")

    return {
        "symbol": symbol,
        "symbol_token": sym_token,
        "dir_file": dir_filename,
        "reg_file": reg_filename,
        "dir_sha256": dir_sha,
        "reg_sha256": reg_sha,
        "dir_acc": dir_acc,
        "reg_acc": reg_acc,
        "dir_temperature": dir_res["temperature"],
        "reg_temperature": reg_res["temperature"],
        "dir_brier": dir_res["test_brier"],
        "dir_ece": dir_res["test_ece"],
        "dir_baseline_acc": dir_res["majority_baseline_acc"],
        "calibration_file": calibration_path.name,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--symbol", default="XAUUSDm")
    parser.add_argument("--point", type=float, default=0.001)
    parser.add_argument("--bars", type=int, default=20000)
    parser.add_argument("--horizon", type=int, default=6, help="Forward M5 bars for direction label")
    parser.add_argument("--from-csv", action="store_true", help="Train from MT5-exported CSVs instead of MetaTrader5 package")
    parser.add_argument("--m5-csv", type=Path, default=None)
    parser.add_argument("--h1-csv", type=Path, default=None)
    parser.add_argument("--out-dir", type=Path, default=None)
    parser.add_argument("--manifest-path", type=Path, default=None)
    parser.add_argument("--common-files", type=Path, default=None)
    parser.add_argument("--terminal-data-path", type=Path, default=None)
    args = parser.parse_args()

    run_training(
        symbol=args.symbol,
        point=args.point,
        bars=args.bars,
        horizon=args.horizon,
        from_csv=args.from_csv,
        m5_csv=args.m5_csv,
        h1_csv=args.h1_csv,
        out_dir=args.out_dir,
        manifest_path=args.manifest_path,
        common_files=args.common_files,
        terminal_data_path=args.terminal_data_path,
    )


if __name__ == "__main__":
    main()

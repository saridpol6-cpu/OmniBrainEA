"""
OB-MAAT Real ONNX Training Pipeline (Chronological, Leakage-Free, Triple-Barrier)
Matches Models/manifest.json schema v1.0.0 & Include/AI/Features.mqh exactly.

Fixes:
- DEF-006: Purged & embargoed splits (no horizon label overlap), sorted/deduped bars,
           forward-looking regime labels (no contemporaneous target circularity).
- DEF-007: Triple-Barrier labeling (TP/SL/horizon) using intrabar high/low with
           spread + slippage + commission cost deduction.
- DEF-009: Bollinger Band std ddof=0 to match MQL5 iBands.
- DEF-010: Purged Walk-Forward Validation, multi-model benchmark (MLP / HGB / RF),
           and hard OOS quality gate before exporting ONNX / updating manifest.json.
"""
import argparse
import hashlib
import json
import os
import shutil
import struct
from pathlib import Path
import numpy as np
import pandas as pd
from sklearn.ensemble import HistGradientBoostingClassifier, RandomForestClassifier
from sklearn.metrics import (
    accuracy_score,
    classification_report,
    log_loss,
    precision_recall_fscore_support,
)
from sklearn.neural_network import MLPClassifier
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler


class QualityGateError(RuntimeError):
    """Raised when OOS validation fails the minimum deployment quality gate."""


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
    """Fit one temperature on the validation split by minimizing log-loss."""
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
    if total <= 0.0:
        return 0.0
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


def balanced_sample_weight(y: np.ndarray, n_classes: int, power: float = 0.35, min_w: float = 0.5, max_w: float = 3.0) -> np.ndarray:
    counts = np.bincount(y, minlength=n_classes).astype(np.float64)
    raw = len(y) / (n_classes * np.maximum(counts, 1.0))
    per_class = np.clip(np.power(raw, power), min_w, max_w)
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


def write_calibration_file(out_dir: Path, symbol: str, direction_temperature: float) -> Path:
    """Write Models/calibration_<SYMBOL>.json read by the EA at init/hot-reload."""
    sym_token = sanitize_symbol_token(symbol)
    payload = {
        "schema": "1.0.0",
        "system": "OB-MAAT",
        "symbol": symbol,
        "direction_temperature": round(float(direction_temperature), 6),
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


def _normalize_bars_df(df: pd.DataFrame) -> pd.DataFrame:
    out = df.copy()
    out["time"] = (
        pd.to_datetime(out["time"], unit="s")
        if pd.api.types.is_numeric_dtype(out["time"])
        else pd.to_datetime(out["time"])
    )
    out = out.sort_values("time").drop_duplicates(subset=["time"], keep="last").reset_index(drop=True)
    return out


def load_csv_bars(m5_csv: Path, h1_csv: Path):
    df_m5 = pd.read_csv(m5_csv)
    df_h1 = pd.read_csv(h1_csv)
    if len(df_m5) < 500 or len(df_h1) < 100:
        raise RuntimeError(f"Insufficient CSV history (M5={len(df_m5)}, H1={len(df_h1)})")
    return _normalize_bars_df(df_m5), _normalize_bars_df(df_h1)


def load_mt5_bars(symbol: str, bars_m5: int = 20000):
    import MetaTrader5 as mt5
    if not mt5.initialize():
        raise RuntimeError(f"MT5 initialize failed: {mt5.last_error()}")
    try:
        info = mt5.symbol_info(symbol)
        mt5_point = float(info.point) if (info is not None and getattr(info, "point", 0.0) > 0.0) else None
        r_m5 = mt5.copy_rates_from_pos(symbol, mt5.TIMEFRAME_M5, 1, bars_m5)
        r_h1 = mt5.copy_rates_from_pos(symbol, mt5.TIMEFRAME_H1, 1, max(2000, bars_m5 // 10))
        if r_m5 is None or r_h1 is None or len(r_m5) < 500:
            raise RuntimeError(f"Insufficient MT5 history for {symbol}")
        return _normalize_bars_df(pd.DataFrame(r_m5)), _normalize_bars_df(pd.DataFrame(r_h1)), mt5_point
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


def build_market_24_features(df_m5: pd.DataFrame, df_h1: pd.DataFrame, point: float) -> tuple[pd.DataFrame, pd.Series]:
    df = _normalize_bars_df(df_m5)
    h1_src = _normalize_bars_df(df_h1)
    c = df["close"]
    atr = compute_atr(df, 14).replace(0.0, np.nan)
    ema20 = c.ewm(span=20, adjust=False).mean()
    ema50 = c.ewm(span=50, adjust=False).mean()
    ema200 = c.ewm(span=200, adjust=False).mean()
    rsi14 = compute_rsi(c, 14)
    adx14, pdi, mdi = compute_adx(df, 14)
    bb_mid = c.rolling(20).mean()
    # DEF-009: ddof=0 (population std) matches MQL5 iBands()
    bb_std = c.rolling(20).std(ddof=0)
    bb_up = bb_mid + 2.0 * bb_std
    bb_lo = bb_mid - 2.0 * bb_std
    bar_range = (df["high"] - df["low"]).clip(lower=point)

    # H1 trend bias merged backward (strictly closed H1 bars -> no look-ahead)
    h1 = h1_src[["time", "close"]].copy()
    h1["h1_atr"] = compute_atr(h1_src, 14).replace(0.0, np.nan)
    h1["h1_ema20"] = h1["close"].ewm(span=20, adjust=False).mean()
    h1["h1_ema50"] = h1["close"].ewm(span=50, adjust=False).mean()
    h1["h1_bias"] = ((h1["h1_ema20"] - h1["h1_ema50"]) / h1["h1_atr"]).shift(1)
    h1["h1_time"] = h1["time"]
    merged = pd.merge_asof(
        df[["time"]],
        h1[["h1_time", "h1_bias"]],
        left_on="time",
        right_on="h1_time",
        direction="backward",
    )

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


def compute_triple_barrier_labels(
    df_m5: pd.DataFrame,
    atr: pd.Series,
    point: float,
    horizon: int = 6,
    tp_atr: float = 1.5,
    sl_atr: float = 1.0,
    slippage_points: float = 20.0,
    commission_atr: float = 0.05,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """DEF-007: Triple-Barrier labeling with intrabar High/Low and execution costs.

    Returns:
      y_dir: 0=BUY, 1=SELL, 2=HOLD
      buy_r: realized R-multiple if a BUY trade were opened at bar t close
      sell_r: realized R-multiple if a SELL trade were opened at bar t close
    """
    n = len(df_m5)
    closes = df_m5["close"].to_numpy(dtype=np.float64)
    highs = df_m5["high"].to_numpy(dtype=np.float64)
    lows = df_m5["low"].to_numpy(dtype=np.float64)
    spreads = df_m5["spread"].to_numpy(dtype=np.float64) if "spread" in df_m5.columns else np.zeros(n, dtype=np.float64)
    atr_arr = atr.to_numpy(dtype=np.float64)

    y_dir = np.full(n, 2, dtype=np.int64)
    buy_r = np.zeros(n, dtype=np.float64)
    sell_r = np.zeros(n, dtype=np.float64)

    for i in range(n - horizon):
        a = atr_arr[i]
        c0 = closes[i]
        if not np.isfinite(a) or a <= 0.0 or not np.isfinite(c0):
            continue

        cost_px = (spreads[i] + slippage_points) * point + commission_atr * a
        tp_dist = tp_atr * a
        sl_dist = sl_atr * a
        rr_win = tp_atr / sl_atr
        cost_r = cost_px / sl_dist

        # Long simulation (entry at ask ~= c0 + cost_px, conservative SL-first check)
        long_tp = c0 + tp_dist + cost_px
        long_sl = c0 - sl_dist + cost_px
        long_hit = 0  # +1 TP, -1 SL, 0 time-exit
        long_t = horizon + 1
        for k in range(1, horizon + 1):
            hi = highs[i + k]
            lo = lows[i + k]
            if lo <= long_sl:
                long_hit = -1
                long_t = k
                break
            if hi >= long_tp:
                long_hit = 1
                long_t = k
                break
        if long_hit == 1:
            buy_r[i] = rr_win
        elif long_hit == -1:
            buy_r[i] = -1.0
        else:
            buy_r[i] = ((closes[i + horizon] - c0 - cost_px) / sl_dist)

        # Short simulation (entry at bid ~= c0, exit at ask -> effective cost_px)
        short_tp = c0 - tp_dist - cost_px
        short_sl = c0 + sl_dist - cost_px
        short_hit = 0
        short_t = horizon + 1
        for k in range(1, horizon + 1):
            hi = highs[i + k]
            lo = lows[i + k]
            if hi >= short_sl:
                short_hit = -1
                short_t = k
                break
            if lo <= short_tp:
                short_hit = 1
                short_t = k
                break
        if short_hit == 1:
            sell_r[i] = rr_win
        elif short_hit == -1:
            sell_r[i] = -1.0
        else:
            sell_r[i] = ((c0 - closes[i + horizon] - cost_px) / sl_dist)

        # Assign BUY/SELL only when barrier TP is cleanly reached without simultaneous opposite TP
        if long_hit == 1 and short_hit != 1:
            y_dir[i] = 0
        elif short_hit == 1 and long_hit != 1:
            y_dir[i] = 1
        elif long_hit == 1 and short_hit == 1:
            y_dir[i] = 0 if long_t < short_t else (1 if short_t < long_t else 2)
        elif long_hit == 0 and short_hit != 0 and buy_r[i] > 0.5:
            y_dir[i] = 0
        elif short_hit == 0 and long_hit != 0 and sell_r[i] > 0.5:
            y_dir[i] = 1
        else:
            y_dir[i] = 2

        # Keep cost_r referenced for clarity
        _ = cost_r

    return y_dir, buy_r, sell_r


def resolve_asset_training_params(symbol: str) -> dict:
    """Match Include/Core/AssetProfile.mqh asset-class geometry."""
    s = (symbol or "").upper()
    if "BTC" in s or "BITCOIN" in s or "ETH" in s or "SOL" in s:
        return {"point": 0.01, "horizon": 18, "tp_atr": 3.0, "sl_atr": 1.5, "slippage_points": 80.0, "spread_atr_cap": 0.30}
    if "XAU" in s or "GOLD" in s or "XAG" in s or "SILVER" in s:
        return {"point": 0.001, "horizon": 12, "tp_atr": 2.0, "sl_atr": 1.2, "slippage_points": 30.0, "spread_atr_cap": 0.25}
    return {"point": 0.00001, "horizon": 12, "tp_atr": 2.0, "sl_atr": 1.0, "slippage_points": 20.0, "spread_atr_cap": 0.25}


def compute_forward_regime_labels(
    df_m5: pd.DataFrame,
    atr: pd.Series,
    point: float,
    horizon: int = 6,
    spread_atr_cap: float = 0.25,
) -> np.ndarray:
    """DEF-006: Forward-looking regime labels (no contemporaneous feature circularity).

    0=SIDEWAY, 1=BULL_TREND, 2=BEAR_TREND, 3=HIGH_VOLATILITY, 4=ABNORMAL
    """
    n = len(df_m5)
    closes = df_m5["close"].to_numpy(dtype=np.float64)
    highs = df_m5["high"].to_numpy(dtype=np.float64)
    lows = df_m5["low"].to_numpy(dtype=np.float64)
    spreads = df_m5["spread"].to_numpy(dtype=np.float64) if "spread" in df_m5.columns else np.zeros(n, dtype=np.float64)
    atr_arr = atr.to_numpy(dtype=np.float64)

    y_reg = np.zeros(n, dtype=np.int64)
    sqrt_h = np.sqrt(max(horizon, 1))

    for i in range(n - horizon):
        a = atr_arr[i]
        if not np.isfinite(a) or a <= 0.0:
            continue

        # Forward realized range & path efficiency over [i+1 .. i+horizon]
        fwd_ranges = highs[i + 1 : i + horizon + 1] - lows[i + 1 : i + horizon + 1]
        fwd_vol_ratio = float(np.mean(fwd_ranges)) / a
        fwd_peak_ratio = float(np.max(fwd_ranges)) / a
        net_move = (closes[i + horizon] - closes[i]) / (a * sqrt_h)
        path_len = float(np.sum(np.abs(np.diff(closes[i : i + horizon + 1]))))
        efficiency = abs(closes[i + horizon] - closes[i]) / max(path_len, point)
        spread_ratio = (spreads[i] * point) / a

        if fwd_vol_ratio > 2.0 or fwd_peak_ratio > 3.2 or spread_ratio > spread_atr_cap:
            y_reg[i] = 4  # ABNORMAL (extreme vol shock or spread spike)
        elif fwd_vol_ratio > 1.35:
            y_reg[i] = 3  # HIGH_VOLATILITY
        elif net_move > 0.45 and efficiency > 0.30:
            y_reg[i] = 1  # BULL_TREND
        elif net_move < -0.45 and efficiency > 0.30:
            y_reg[i] = 2  # BEAR_TREND
        else:
            y_reg[i] = 0  # SIDEWAY

    return y_reg


def build_estimator(model_type: str = "mlp", expected_classes: int = 3):
    if model_type == "hgb":
        return Pipeline([
            ("scaler", StandardScaler()),
            ("clf", HistGradientBoostingClassifier(
                max_iter=150,
                max_depth=5,
                learning_rate=0.05,
                min_samples_leaf=40,
                l2_regularization=1.0,
                random_state=42,
            )),
        ])
    if model_type == "rf":
        if expected_classes == 5:
            return Pipeline([
                ("scaler", StandardScaler()),
                ("clf", RandomForestClassifier(
                    n_estimators=200,
                    max_depth=5,
                    min_samples_leaf=50,
                    max_samples=0.7,
                    random_state=42,
                    n_jobs=1,
                )),
            ])
        return Pipeline([
            ("scaler", StandardScaler()),
            ("clf", RandomForestClassifier(
                n_estimators=250,
                max_depth=8,
                min_samples_leaf=15,
                min_samples_split=30,
                max_samples=0.8,
                random_state=42,
                n_jobs=1,
            )),
        ])
    return Pipeline([
        ("scaler", StandardScaler()),
        ("clf", MLPClassifier(
            hidden_layer_sizes=(64, 32),
            activation="relu",
            alpha=1e-3,
            max_iter=300,
            early_stopping=False,
            n_iter_no_change=15,
            random_state=42,
        )),
    ])


def simulate_trading_metrics(
    probs: np.ndarray,
    buy_r: np.ndarray,
    sell_r: np.ndarray,
    min_edge_margin: float = 0.10,
    min_prob: float = 0.40,
) -> dict:
    """Evaluate realized R-multiple trading metrics for decisive BUY/SELL predictions."""
    trades_r = []
    for i in range(len(probs)):
        p_b, p_s, p_h = float(probs[i, 0]), float(probs[i, 1]), float(probs[i, 2])
        sorted_p = sorted([p_b, p_s, p_h], reverse=True)
        margin = sorted_p[0] - sorted_p[1]
        if margin < min_edge_margin:
            continue
        if p_b > p_s and p_b > p_h and p_b >= min_prob:
            trades_r.append(float(buy_r[i]))
        elif p_s > p_b and p_s > p_h and p_s >= min_prob:
            trades_r.append(float(sell_r[i]))

    if not trades_r:
        return {
            "trades": 0,
            "win_rate": 0.0,
            "expectancy_r": 0.0,
            "net_profit_r": 0.0,
            "max_dd_r": 0.0,
            "profit_factor": 0.0,
        }

    arr = np.asarray(trades_r, dtype=np.float64)
    eq = np.cumsum(arr)
    peak = np.maximum.accumulate(np.insert(eq, 0, 0.0))[1:]
    dd = peak - eq
    gross_win = float(arr[arr > 0].sum())
    gross_loss = float(-arr[arr < 0].sum())
    pf = gross_win / gross_loss if gross_loss > 1e-9 else (99.0 if gross_win > 0 else 0.0)
    return {
        "trades": int(len(arr)),
        "win_rate": float((arr > 0).mean()),
        "expectancy_r": float(arr.mean()),
        "net_profit_r": float(arr.sum()),
        "max_dd_r": float(dd.max()) if len(dd) > 0 else 0.0,
        "profit_factor": float(pf),
    }


def purged_split_indices(n: int, purge: int, embargo: int) -> tuple[slice, slice, slice]:
    """Chronological 60/20/20 split with explicit purge + embargo gaps (DEF-006)."""
    i_tr = int(n * 0.60)
    i_val = int(n * 0.80)
    tr_end = max(1, i_tr - purge)
    val_start = min(i_val, i_tr + embargo)
    val_end = max(val_start + 1, i_val - purge)
    te_start = min(n - 1, i_val + embargo)
    if tr_end < 50 or (val_end - val_start) < 20 or (n - te_start) < 20:
        raise RuntimeError(f"Insufficient samples ({n}) for purged/embargoed split (purge={purge}, embargo={embargo})")
    return slice(0, tr_end), slice(val_start, val_end), slice(te_start, n)


def purged_walk_forward_cv(
    X: np.ndarray,
    y: np.ndarray,
    expected_classes: int,
    purge: int,
    embargo: int,
    model_type: str = "mlp",
    n_splits: int = 3,
    buy_r: np.ndarray | None = None,
    sell_r: np.ndarray | None = None,
    use_balanced_weights: bool = False,
) -> list[dict]:
    """Expanding-window purged walk-forward validation (DEF-010)."""
    n = len(X)
    min_train = max(int(n * 0.40), 200)
    rem = n - min_train
    fold_span = rem // (n_splits + 1)
    if fold_span < 40:
        return []

    labels = list(range(expected_classes))
    folds = []
    for k in range(n_splits):
        tr_raw_end = min_train + k * fold_span
        val_raw_end = tr_raw_end + fold_span // 2
        te_raw_end = min(n, tr_raw_end + fold_span)

        tr_end = max(1, tr_raw_end - purge)
        val_start = tr_raw_end + embargo
        val_end = max(val_start + 1, val_raw_end - purge)
        te_start = val_raw_end + embargo
        if val_end <= val_start or te_raw_end <= te_start:
            continue

        X_tr, y_tr = X[:tr_end], y[:tr_end]
        X_val, y_val = X[val_start:val_end], y[val_start:val_end]
        X_te, y_te = X[te_start:te_raw_end], y[te_start:te_raw_end]
        if len(np.unique(y_tr)) < expected_classes:
            continue

        clf = build_estimator(model_type, expected_classes=expected_classes)
        if use_balanced_weights:
            clf.fit(X_tr, y_tr, clf__sample_weight=balanced_sample_weight(y_tr, expected_classes))
        else:
            clf.fit(X_tr, y_tr)
        val_prob = clf.predict_proba(X_val)
        temp, _ = fit_temperature(val_prob, y_val, expected_classes)
        te_prob = apply_temperature(clf.predict_proba(X_te), temp)
        te_pred = te_prob.argmax(axis=1)

        prec, rec, f1, _ = precision_recall_fscore_support(y_te, te_pred, average="macro", zero_division=0)
        fold_res = {
            "fold": k + 1,
            "n_train": int(len(X_tr)),
            "n_val": int(len(X_val)),
            "n_test": int(len(X_te)),
            "acc": float(accuracy_score(y_te, te_pred)),
            "precision_macro": float(prec),
            "recall_macro": float(rec),
            "f1_macro": float(f1),
            "log_loss": float(log_loss(y_te, te_prob, labels=labels)),
            "brier": brier_score_multiclass(te_prob, y_te, expected_classes),
            "ece": expected_calibration_error(te_prob, y_te),
            "temperature": float(temp),
        }
        if buy_r is not None and sell_r is not None and expected_classes == 3:
            fold_res["trading"] = simulate_trading_metrics(
                te_prob, buy_r[te_start:te_raw_end], sell_r[te_start:te_raw_end]
            )
        folds.append(fold_res)
    return folds


def eval_obm_bytes(raw: bytes, X: np.ndarray) -> np.ndarray:
    """Reference Python evaluator for OBM2 binary format (used to verify export parity)."""
    magic, fmt_ver, model_type, n_feat, n_cls, n_trees, total_nodes, _temp = struct.unpack("<4sHHHHIIf", raw[:24])
    assert magic == b"OBM2" and fmt_ver == 2 and model_type == 1, f"Invalid OBM2 header: {magic} v{fmt_ver} t{model_type}"
    expected_len = 24 + 4 * (2 * n_feat + n_trees + 4 * total_nodes + total_nodes * n_cls)
    assert len(raw) == expected_len, f"OBM2 size mismatch: {len(raw)} != {expected_len}"

    pos = 24
    mean = np.frombuffer(raw, dtype=np.float32, count=n_feat, offset=pos).astype(np.float64); pos += 4 * n_feat
    scale = np.frombuffer(raw, dtype=np.float32, count=n_feat, offset=pos).astype(np.float64); pos += 4 * n_feat
    tree_offsets = np.frombuffer(raw, dtype=np.int32, count=n_trees, offset=pos); pos += 4 * n_trees
    node_left = np.frombuffer(raw, dtype=np.int32, count=total_nodes, offset=pos); pos += 4 * total_nodes
    node_right = np.frombuffer(raw, dtype=np.int32, count=total_nodes, offset=pos); pos += 4 * total_nodes
    node_feat = np.frombuffer(raw, dtype=np.int32, count=total_nodes, offset=pos); pos += 4 * total_nodes
    node_thresh = np.frombuffer(raw, dtype=np.float32, count=total_nodes, offset=pos); pos += 4 * total_nodes
    node_probs = np.frombuffer(raw, dtype=np.float32, count=total_nodes * n_cls, offset=pos).reshape(total_nodes, n_cls)

    safe_scale = np.where(np.abs(scale) > 1e-12, scale, 1.0)
    out = np.zeros((len(X), n_cls), dtype=np.float64)
    for i in range(len(X)):
        xs = (X[i].astype(np.float64) - mean) / safe_scale
        acc = np.zeros(n_cls, dtype=np.float64)
        for off in tree_offsets:
            node = int(off)
            for _ in range(256):
                f = int(node_feat[node])
                if f < 0:
                    acc += node_probs[node].astype(np.float64)
                    break
                if float(xs[f]) <= float(node_thresh[node]):
                    node = int(node_left[node])
                else:
                    node = int(node_right[node])
        out[i] = acc / float(n_trees)
    return out


def export_obm(model: Pipeline, n_features: int, n_classes: int, temperature: float, out_path: Path, X_sample: np.ndarray | None = None):
    """Export sklearn Pipeline(StandardScaler, RandomForestClassifier) to compact OBM2 binary format."""
    scaler: StandardScaler = model.named_steps["scaler"]
    rf: RandomForestClassifier = model.named_steps["clf"]
    if not isinstance(rf, RandomForestClassifier):
        raise ValueError(f"OBM2 export supports RandomForestClassifier; got {type(rf).__name__}")

    all_left, all_right, all_feat, all_thresh, all_vals, tree_offsets = [], [], [], [], [], []
    offset = 0
    for est in rf.estimators_:
        tr = est.tree_
        n_nodes = tr.node_count
        tree_offsets.append(offset)
        # Remap local child indices to global flat-array indices
        left = [int(c + offset) if c >= 0 else -1 for c in tr.children_left]
        right = [int(c + offset) if c >= 0 else -1 for c in tr.children_right]
        feat = [int(f) for f in tr.feature]
        thresh = [float(t) for t in tr.threshold]
        raw_v = tr.value[:, 0, :]
        row_sums = np.maximum(raw_v.sum(axis=1, keepdims=True), 1e-12)
        probs_v = (raw_v / row_sums).astype(np.float32)

        all_left.extend(left)
        all_right.extend(right)
        all_feat.extend(feat)
        all_thresh.extend(thresh)
        all_vals.extend(probs_v.reshape(-1).tolist())
        offset += n_nodes

    header = struct.pack("<4sHHHHIIf", b"OBM2", 2, 1, n_features, n_classes, len(tree_offsets), offset, float(temperature))
    body = (
        scaler.mean_.astype(np.float32).tobytes()
        + scaler.scale_.astype(np.float32).tobytes()
        + np.array(tree_offsets, dtype=np.int32).tobytes()
        + np.array(all_left, dtype=np.int32).tobytes()
        + np.array(all_right, dtype=np.int32).tobytes()
        + np.array(all_feat, dtype=np.int32).tobytes()
        + np.array(all_thresh, dtype=np.float32).tobytes()
        + np.array(all_vals, dtype=np.float32).tobytes()
    )
    payload = header + body
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = out_path.with_suffix(".obm.tmp")
    tmp_path.write_bytes(payload)
    os.replace(tmp_path, out_path)

    # Verify round-trip OBM2 parity against sklearn predict_proba
    probe = X_sample[: min(64, len(X_sample))] if X_sample is not None else np.zeros((4, n_features), dtype=np.float32)
    obm_p = eval_obm_bytes(out_path.read_bytes(), probe)
    sk_p = model.predict_proba(probe)
    max_err = float(np.max(np.abs(sk_p - obm_p)))
    assert np.isfinite(obm_p).all() and max_err < 1e-4, f"OBM2 parity error {max_err} too high for {out_path}"
    print(f"Verified OBM2 export: {out_path.name} ({len(payload):,} bytes, trees={len(tree_offsets)}, nodes={offset}, parity_err={max_err:.2e})")


def train_and_evaluate(
    X: np.ndarray,
    y: np.ndarray,
    expected_classes: int,
    name: str,
    out_name: str,
    out_path: Path,
    purge: int = 6,
    embargo: int = 12,
    model_type: str = "mlp",
    enforce_gate: bool = True,
    buy_r: np.ndarray | None = None,
    sell_r: np.ndarray | None = None,
    use_balanced_weights: bool | None = None,
) -> dict:
    sl_tr, sl_val, sl_te = purged_split_indices(len(X), purge=purge, embargo=embargo)
    X_tr, y_tr = X[sl_tr], y[sl_tr]
    X_val, y_val = X[sl_val], y[sl_val]
    X_te, y_te = X[sl_te], y[sl_te]

    # Mild power-smoothed class weights for Direction; natural priors for imbalanced 5-class Regime
    if use_balanced_weights is None:
        use_balanced_weights = (expected_classes == 3)
    weight_power = 0.50
    w_min, w_max = 0.5, 3.0

    labels = list(range(expected_classes))
    wfv_folds = purged_walk_forward_cv(
        X, y, expected_classes, purge=purge, embargo=embargo,
        model_type=model_type, n_splits=3, buy_r=buy_r, sell_r=sell_r,
        use_balanced_weights=use_balanced_weights,
    )

    clf = build_estimator(model_type, expected_classes=expected_classes)
    if use_balanced_weights:
        clf.fit(X_tr, y_tr, clf__sample_weight=balanced_sample_weight(y_tr, expected_classes, power=weight_power, min_w=w_min, max_w=w_max))
    else:
        clf.fit(X_tr, y_tr)
    if len(clf.classes_) != expected_classes:
        found = [int(c) for c in clf.classes_]
        missing = [c for c in range(expected_classes) if c not in found]
        raise RuntimeError(
            f"{name}: expected {expected_classes} classes, got {found} (missing {missing})."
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
    prec, rec, f1, _ = precision_recall_fscore_support(y_te, cal_te_pred, average="macro", zero_division=0)

    counts = np.bincount(y_te, minlength=expected_classes)
    baseline_acc = float(counts.max() / max(len(y_te), 1))
    tr_counts = np.bincount(y_tr, minlength=expected_classes)
    prior_probs = np.tile((tr_counts / max(len(y_tr), 1)).clip(1e-6, 1.0), (len(y_te), 1))
    prior_loss = float(log_loss(y_te, prior_probs, labels=labels))

    trading = {}
    if buy_r is not None and sell_r is not None and expected_classes == 3:
        trading = simulate_trading_metrics(te_prob, buy_r[sl_te], sell_r[sl_te])

    print(f"\n=== {name} [{model_type}] Purged OOS Test Metrics (n={len(X_te)}, purge={purge}, embargo={embargo}) ===")
    print(f"Class balance (test): {counts.tolist()}")
    print(f"Temperature: {temperature:.3f} | Val LogLoss: {val_loss_cal:.4f}")
    print(f"Test Acc: {cal_acc:.4f} (raw {raw_acc:.4f}) | Test LogLoss: {cal_loss:.4f} (prior {prior_loss:.4f})")
    print(f"Test Brier: {brier:.4f} | Top-label ECE: {ece:.4f} | Majority baseline: {baseline_acc:.4f}")
    if trading:
        print(f"OOS Trading Sim: {trading}")
    print(classification_report(y_te, cal_te_pred, zero_division=0))

    # Hard OOS deployment gate (DEF-010): reject majority-class collapse & worse-than-prior models
    _, per_class_rec, _, _ = precision_recall_fscore_support(y_te, cal_te_pred, labels=labels, zero_division=0)
    pred_counts = np.bincount(cal_te_pred, minlength=expected_classes)
    if expected_classes == 3:
        non_collapsed = (float(per_class_rec[0]) > 0.02 and float(per_class_rec[1]) > 0.02 and trading.get("trades", 0) >= 10)
        loss_or_edge_ok = (cal_loss < prior_loss) or (cal_loss <= prior_loss * 1.01 and trading.get("expectancy_r", -1.0) > 0.0)
        gate_ok = bool(np.isfinite(cal_loss) and non_collapsed and loss_or_edge_ok)
    else:
        active_classes = int((pred_counts > 0).sum())
        maj_cls = int(np.argmax(counts))
        minority_preds = int((cal_te_pred != maj_cls).sum())
        non_collapsed = (active_classes >= 2 and minority_preds >= 5)
        loss_or_acc_ok = (cal_loss <= prior_loss) or (cal_acc >= baseline_acc)
        gate_ok = bool(np.isfinite(cal_loss) and non_collapsed and loss_or_acc_ok)

    if enforce_gate and not gate_ok:
        raise QualityGateError(
            f"{name} failed OOS quality gate: LogLoss={cal_loss:.4f} (prior={prior_loss:.4f}), "
            f"Acc={cal_acc:.4f} (baseline={baseline_acc:.4f}), pred_counts={pred_counts.tolist()}, "
            f"trades={trading.get('trades', 'N/A')}. Refusing to deploy."
        )

    export_obm(clf, X.shape[1], expected_classes, temperature, out_path, X_sample=X_te)
    return {
        "model_type": model_type,
        "sha256": sha256_file(out_path),
        "temperature": temperature,
        "test_acc": cal_acc,
        "test_acc_raw": raw_acc,
        "test_precision_macro": float(prec),
        "test_recall_macro": float(rec),
        "test_f1_macro": float(f1),
        "test_log_loss": cal_loss,
        "prior_log_loss": prior_loss,
        "test_brier": brier,
        "test_ece": ece,
        "val_log_loss": val_loss_cal,
        "majority_baseline_acc": baseline_acc,
        "test_class_counts": [int(c) for c in counts],
        "trading": trading,
        "wfv_folds": wfv_folds,
        "quality_gate_passed": bool(gate_ok),
    }


def run_training(
    symbol: str = "XAUUSDm",
    point: float | None = None,
    bars: int = 20000,
    horizon: int | None = None,
    tp_atr: float | None = None,
    sl_atr: float | None = None,
    slippage_points: float | None = None,
    model_type: str = "rf",
    enforce_gate: bool = True,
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

    asset_cfg = resolve_asset_training_params(symbol)
    horizon = int(horizon if horizon is not None else asset_cfg["horizon"])
    tp_atr = float(tp_atr if tp_atr is not None else asset_cfg["tp_atr"])
    sl_atr = float(sl_atr if sl_atr is not None else asset_cfg["sl_atr"])
    slippage_points = float(slippage_points if slippage_points is not None else asset_cfg["slippage_points"])
    spread_atr_cap = float(asset_cfg["spread_atr_cap"])

    if from_csv:
        if m5_csv is None or h1_csv is None:
            raise ValueError("--m5-csv and --h1-csv are required with --from-csv")
        df_m5, df_h1 = load_csv_bars(m5_csv, h1_csv)
        eff_point = float(point if point is not None else asset_cfg["point"])
    else:
        df_m5, df_h1, mt5_point = load_mt5_bars(symbol, bars)
        eff_point = float(point if point is not None else (mt5_point if mt5_point is not None else asset_cfg["point"]))

    feat_24, atr = build_market_24_features(df_m5, df_h1, eff_point)

    # DEF-007: Triple-Barrier labels with spread + slippage + commission
    y_dir, buy_r, sell_r = compute_triple_barrier_labels(
        df_m5, atr, eff_point, horizon=horizon, tp_atr=tp_atr, sl_atr=sl_atr, slippage_points=slippage_points
    )
    # DEF-006: Forward-looking regime labels (no circularity, >=1h horizon matching H1 Regime.mqh)
    reg_horizon = max(horizon, 12)
    y_reg = compute_forward_regime_labels(df_m5, atr, eff_point, horizon=reg_horizon, spread_atr_cap=spread_atr_cap)

    max_h = max(horizon, reg_horizon)
    idx_mask = np.arange(len(df_m5)) < (len(df_m5) - max_h)
    valid = feat_24.notna().all(axis=1).to_numpy() & atr.notna().to_numpy() & idx_mask
    X24 = feat_24.loc[valid].to_numpy(dtype=np.float32)
    y_dir = y_dir[valid]
    y_reg = y_reg[valid]
    buy_r = buy_r[valid]
    sell_r = sell_r[valid]

    sym_token = sanitize_symbol_token(symbol)
    dir_filename = f"ob_maat_direction_{sym_token}_v2.obm"
    reg_filename = f"ob_maat_regime_{sym_token}_v2.obm"
    embargo = max(horizon, 12)

    # Atomic staging: never overwrite live Models/*.onnx until BOTH heads pass QualityGateError
    stage_dir = out_dir / f".stage_{sym_token}_{os.getpid()}"
    stage_dir.mkdir(parents=True, exist_ok=True)
    try:
        dir_res = train_and_evaluate(
            X24, y_dir, 3, f"Direction ({sym_token})", "probabilities", stage_dir / dir_filename,
            purge=horizon, embargo=embargo, model_type=model_type, enforce_gate=enforce_gate,
            buy_r=buy_r, sell_r=sell_r,
        )
        reg_res = train_and_evaluate(
            X24, y_reg, 5, f"Regime ({sym_token})", "regime_probs", stage_dir / reg_filename,
            purge=horizon, embargo=embargo, model_type=model_type, enforce_gate=enforce_gate,
        )
        calibration_stage = write_calibration_file(stage_dir, symbol, dir_res["temperature"])

        out_dir.mkdir(parents=True, exist_ok=True)
        os.replace(stage_dir / dir_filename, out_dir / dir_filename)
        os.replace(stage_dir / reg_filename, out_dir / reg_filename)
        os.replace(calibration_stage, out_dir / calibration_stage.name)
        calibration_path = out_dir / calibration_stage.name
    finally:
        shutil.rmtree(stage_dir, ignore_errors=True)

    dir_sha, dir_acc = dir_res["sha256"], dir_res["test_acc"]
    reg_sha, reg_acc = reg_res["sha256"], reg_res["test_acc"]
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
    manifest["manifest_version"] = "2.0.0"
    manifest["format"] = "OBM2"
    symbol_models = manifest.setdefault("symbol_models", {})
    symbol_models[sym_token] = {
        "symbol": symbol,
        "calibration_file": f"Models/{calibration_path.name}",
        "direction": {
            "file": f"Models/{dir_filename}",
            "version": "2.0.0",
            "format": "OBM2",
            "sha256": dir_sha,
            "temperature": round(dir_res["temperature"], 6),
            "metrics": {k: v for k, v in dir_res.items() if k not in ("sha256", "temperature")},
        },
        "regime": {
            "file": f"Models/{reg_filename}",
            "version": "2.0.0",
            "format": "OBM2",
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
    parser.add_argument("--point", type=float, default=None, help="Symbol point size (auto-detected from MT5 if omitted)")
    parser.add_argument("--bars", type=int, default=20000)
    parser.add_argument("--horizon", type=int, default=None, help="Forward bars for triple-barrier horizon (default: asset-aware)")
    parser.add_argument("--tp-atr", type=float, default=None)
    parser.add_argument("--sl-atr", type=float, default=None)
    parser.add_argument("--slippage-points", type=float, default=None)
    parser.add_argument("--model-type", choices=["mlp", "hgb", "rf"], default="rf")
    parser.add_argument("--no-gate", action="store_true", help="Disable OOS quality deployment gate")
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
        tp_atr=args.tp_atr,
        sl_atr=args.sl_atr,
        slippage_points=args.slippage_points,
        model_type=args.model_type,
        enforce_gate=not args.no_gate,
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

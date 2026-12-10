"""
OB-MAAT Local Training Watcher
Polls MetaTrader 5 Common/Files/OB_MAAT/train_request.json for requests
triggered by the EA's "TRAIN MODEL" Dashboard button, runs train_onnx.py
from exported CSVs, copies models to Common/Files/Models (and repo Models/),
and writes train_status.json for EA hot-reload.
"""
import argparse
import json
import os
import time
from pathlib import Path

from train_onnx import default_common_files_dir, run_training


def write_status(status_path: Path, payload: dict):
    tmp = status_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    os.replace(tmp, status_path)


def process_request(req_path: Path, common_files: Path, repo_root: Path, cli_terminal_data_path: Path | None = None):
    req = json.loads(req_path.read_text(encoding="utf-8"))
    if req.get("status") != "PENDING":
        return

    req_id = req["request_id"]
    work_dir = req_path.parent
    status_path = work_dir / "train_status.json"

    write_status(status_path, {"request_id": req_id, "status": "TRAINING"})

    try:
        m5_csv = work_dir / req.get("m5_csv", "train_m5.csv")
        h1_csv = work_dir / req.get("h1_csv", "train_h1.csv")
        repo_models = repo_root / "Models"
        raw_tdp = str(req.get("terminal_data_path") or "").strip()
        terminal_data_path = Path(raw_tdp) if raw_tdp else cli_terminal_data_path

        metrics = run_training(
            symbol=req.get("symbol", "XAUUSDm"),
            point=float(req.get("point", 0.001)),
            horizon=int(req.get("horizon", 6)),
            from_csv=True,
            m5_csv=m5_csv,
            h1_csv=h1_csv,
            out_dir=repo_models,
            manifest_path=repo_models / "manifest.json",
            common_files=common_files,
            terminal_data_path=terminal_data_path,
            sync_targets=True,
        )

        req["status"] = "PROCESSED"
        req_path.write_text(json.dumps(req, indent=2), encoding="utf-8")

        write_status(
            status_path,
            {
                "request_id": req_id,
                "status": "DONE",
                "symbol": metrics["symbol"],
                "symbol_token": metrics["symbol_token"],
                "dir_file": f"Models/{metrics['dir_file']}",
                "reg_file": f"Models/{metrics['reg_file']}",
                "dir_sha256": metrics["dir_sha256"],
                "reg_sha256": metrics["reg_sha256"],
                "dir_acc": round(metrics["dir_acc"], 6),
                "reg_acc": round(metrics["reg_acc"], 6),
                "dir_temperature": round(metrics["dir_temperature"], 6),
                "reg_temperature": round(metrics["reg_temperature"], 6),
                "dir_brier": round(metrics["dir_brier"], 6),
                "dir_ece": round(metrics["dir_ece"], 6),
                "dir_baseline_acc": round(metrics["dir_baseline_acc"], 6),
                "calibration_file": f"Models/{metrics['calibration_file']}",
                "error": "",
            },
        )
        print(f"[DONE] req={req_id} dir_acc={metrics['dir_acc']:.4f} reg_acc={metrics['reg_acc']:.4f}")
    except Exception as exc:
        req["status"] = "ERROR"
        req_path.write_text(json.dumps(req, indent=2), encoding="utf-8")
        write_status(
            status_path,
            {
                "request_id": req_id,
                "status": "ERROR",
                "error": str(exc)[:180],
            },
        )
        print(f"[ERROR] req={req_id}: {exc}")


def main():
    parser = argparse.ArgumentParser(description="OB-MAAT ONNX Training Watcher")
    parser.add_argument("--common-files", type=Path, default=default_common_files_dir())
    parser.add_argument("--terminal-data-path", type=Path, default=None)
    parser.add_argument("--poll-sec", type=float, default=1.0)
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    req_path = args.common_files / "OB_MAAT" / "train_request.json"
    print(f"Watching {req_path} (poll={args.poll_sec}s)...")

    while True:
        if req_path.exists():
            try:
                process_request(req_path, args.common_files, repo_root, args.terminal_data_path)
            except Exception as exc:
                print(f"[WATCHER ERROR] {exc}")
        if args.once:
            break
        time.sleep(args.poll_sec)


if __name__ == "__main__":
    main()

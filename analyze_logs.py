#!/usr/bin/env python3
# """
# analyze_logs.py

# Analyze InternetMonitor JSONL logs produced by the PowerShell watcher.
# - Loads all files matching internet_*.jsonl from a given directory
# - Computes: overall uptime, per-day uptime, failures by hour, uptime by hour
# - Collapses consecutive FAIL samples into outage incidents with durations
# - Saves CSV summaries and PNG charts

# Usage:
#     python analyze_logs.py --log-dir "C:\Users\bullh\Documents\Internet Trackers\Logs" --interval-sec 30 --out-dir reports

# Notes:
# - Expects JSON Lines with fields at least: ts_iso (ISO8601), status ("OK"/"FAIL").
# - Timestamps with timezone offsets are supported.
# - Charts are saved as PNGs; this script does not show interactive windows.
# """

import argparse
from pathlib import Path
import sys
import json
import pandas as pd
import matplotlib.pyplot as plt

def load_logs(log_dir: Path) -> pd.DataFrame:
    files = sorted(log_dir.glob("internet_*.jsonl"))
    if not files:
        raise FileNotFoundError(f"No files found matching internet_*.jsonl in {log_dir}")
    frames = []
    for f in files:
        # Load line by line for robustness
        with f.open("r", encoding="utf-8") as fh:
            rows = []
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                try:
                    rows.append(json.loads(line))
                except json.JSONDecodeError:
                    # Skip malformed line
                    continue
        if rows:
            frames.append(pd.DataFrame(rows))
    if not frames:
        raise ValueError("No valid JSON lines parsed from logs.")
    df = pd.concat(frames, ignore_index=True)
    if "ts_iso" not in df.columns or "status" not in df.columns:
        raise KeyError("Logs must contain 'ts_iso' and 'status' fields.")
    # Parse timestamp
    df["ts"] = pd.to_datetime(df["ts_iso"], utc=True, errors="coerce")
    df = df.dropna(subset=["ts"])
    # Normalize status just in case
    df["status"] = df["status"].astype(str).str.upper().str.strip()
    # Derive time helpers
    df["date"] = df["ts"].dt.tz_convert(None).dt.date  # naive date for grouping
    df["hour"] = df["ts"].dt.tz_convert(None).dt.hour
    return df.sort_values("ts").reset_index(drop=True)

def compute_overall(df: pd.DataFrame) -> dict:
    total = len(df)
    ok = int((df["status"] == "OK").sum())
    fail = total - ok
    uptime_pct = (ok / total) * 100 if total else 0.0
    return {"total_samples": total, "ok_samples": ok, "fail_samples": fail, "uptime_pct": uptime_pct}

def per_day_uptime(df: pd.DataFrame) -> pd.DataFrame:
    g = df.groupby("date")["status"].apply(lambda x: (x == "OK").mean() * 100).reset_index(name="uptime_pct")
    return g.sort_values("date")

def failures_by_hour(df: pd.DataFrame) -> pd.DataFrame:
    s = (df[df["status"] == "FAIL"].groupby("hour").size())
    s = s.reindex(range(24), fill_value=0)
    return s.rename("fail_count").reset_index()

def uptime_by_hour(df: pd.DataFrame) -> pd.DataFrame:
    def hr_uptime(group):
        return (group == "OK").mean() * 100
    s = df.groupby("hour")["status"].apply(hr_uptime)
    s = s.reindex(range(24), fill_value=0.0)
    return s.rename("uptime_pct").reset_index()

def collapse_outages(df: pd.DataFrame, interval_sec: int) -> pd.DataFrame:
    """
    Collapse consecutive FAIL samples into outage incidents.
    Duration is samples * interval_sec (converted to minutes).
    """
    rows = df[["ts", "status"]].sort_values("ts").to_numpy()
    incidents = []
    open_start = None
    open_end = None
    samples = 0

    for ts, status in rows:
        if status == "FAIL":
            if open_start is None:
                open_start = ts
                open_end = ts
                samples = 1
            else:
                open_end = ts
                samples += 1
        elif open_start is not None:
            # close incident
            duration_m = round((samples * interval_sec) / 60.0, 2)
            incidents.append((open_start, open_end, samples, duration_m))
            open_start = None
            open_end = None
            samples = 0

    # If ended on FAIL, close last
    if open_start is not None:
        duration_m = round((samples * interval_sec) / 60.0, 2)
        incidents.append((open_start, open_end, samples, duration_m))

    if not incidents:
        return pd.DataFrame(columns=["start_ts", "end_ts", "samples", "duration_minutes"])

    out = pd.DataFrame(incidents, columns=["start_ts", "end_ts", "samples", "duration_minutes"])
    # Make local-naive versions for human-readable columns
    out["start_local"] = out["start_ts"].dt.tz_convert(None)
    out["end_local"] = out["end_ts"].dt.tz_convert(None)
    return out

def save_csv(df: pd.DataFrame, path: Path):
    df.to_csv(path, index=False, encoding="utf-8")

def plot_failures_by_hour(df_hour: pd.DataFrame, out_path: Path):
    plt.figure()
    plt.bar(df_hour["hour"], df_hour["fail_count"])
    plt.xlabel("Hour of Day")
    plt.ylabel("Number of FAIL samples")
    plt.title("Internet Outages by Hour of Day")
    plt.xticks(range(0, 24, 1))
    plt.tight_layout()
    plt.savefig(out_path)
    plt.close()

def plot_uptime_by_hour(df_hour: pd.DataFrame, out_path: Path):
    plt.figure()
    plt.bar(df_hour["hour"], df_hour["uptime_pct"])
    plt.xlabel("Hour of Day")
    plt.ylabel("Uptime (%)")
    plt.title("Uptime by Hour of Day")
    plt.xticks(range(0, 24, 1))
    plt.tight_layout()
    plt.savefig(out_path)
    plt.close()

def plot_heatmap(df: pd.DataFrame, out_path: Path):
    # Build a pivot of FAIL counts by date x hour
    pivot = (
        df[df["status"] == "FAIL"]
        .groupby(["date", "hour"]).size()
        .unstack(fill_value=0)
    )
    if pivot.empty:
        # Create an empty placeholder chart
        plt.figure()
        plt.title("Outages Heatmap (no failures found)")
        plt.tight_layout()
        plt.savefig(out_path)
        plt.close()
        return
    plt.figure()
    plt.imshow(pivot.values, aspect="auto")
    plt.colorbar(label="Number of FAIL samples")
    plt.yticks(range(len(pivot.index)), [str(d) for d in pivot.index])
    plt.xticks(range(24), range(24))
    plt.xlabel("Hour of Day")
    plt.ylabel("Date")
    plt.title("Outages Heatmap (Date vs Hour)")
    plt.tight_layout()
    plt.savefig(out_path)
    plt.close()

def summarize_outages(df, out_dir=None):
    print("\n=== Outage Summary ===")

    # Overall status counts (OK / PARTIAL / FAIL)
    counts = df["status"].value_counts(dropna=False)
    for k, v in counts.items():
        print(f"{k:8}: {v}")

    # Detailed per-target breakdown (only for dual-target rows)
    def classify(row):
        t = row.get("targets", None)
        if not isinstance(t, dict):
            return "N/A"
        g_ok = bool((t.get("g") or {}).get("ok"))
        c_ok = bool((t.get("c") or {}).get("ok"))
        if g_ok and c_ok:
            return "OK"
        if not g_ok and c_ok:
            return "Google-only fail"
        if g_ok and not c_ok:
            return "Cloudflare-only fail"
        return "Both fail"

    df["detail"] = df.apply(classify, axis=1)
    detail_counts = df["detail"].value_counts()

    print("\nDetailed breakdown:")
    for k, v in detail_counts.items():
        print(f"{k:20}: {v}")

    # Optional: also write CSVs for these summaries
    if out_dir is not None:
        import pandas as pd
        pd.Series(counts, name="count").to_csv(out_dir / "summary_status_counts.csv")
        pd.Series(detail_counts, name="count").to_csv(out_dir / "summary_detail_counts.csv")

def main():
    ap = argparse.ArgumentParser(description="Analyze InternetMonitor JSONL logs.")
    ap.add_argument("--log-dir", type=str, required=True, help="Directory with internet_*.jsonl files")
    ap.add_argument("--interval-sec", type=int, default=30, help="Sample interval in seconds (default 30)")
    ap.add_argument("--out-dir", type=str, default="reports", help="Output directory for CSV/PNG")
    args = ap.parse_args()

    log_dir = Path(args.log_dir)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    df = load_logs(log_dir)

    # Normalize status text
    df["status"] = df["status"].astype(str).str.upper().str.strip()

    # If dual-target structure exists, derive stricter status safely
    if "targets" in df.columns:
        # ensure non-dict / NaN turn into None
        df["targets"] = df["targets"].apply(lambda x: x if isinstance(x, dict) else None)

        def derive(row):
            t = row["targets"]
            if not isinstance(t, dict):
                # Single-target (old logs): keep the recorded status
                return row["status"]
            g = (t.get("g") or {})
            c = (t.get("c") or {})
            g_ok = bool(g.get("ok"))
            c_ok = bool(c.get("ok"))
            if g_ok and c_ok:
                return "OK"
            if g_ok or c_ok:
                return "PARTIAL"
            return "FAIL"

        df["status"] = df.apply(derive, axis=1)
        

    # Summaries
    overall = compute_overall(df)
    per_day = per_day_uptime(df)
    fail_hour = failures_by_hour(df)
    up_hour = uptime_by_hour(df)
    incidents = collapse_outages(df, args.interval_sec)

    # Save CSVs
    save_csv(per_day, out_dir / "uptime_by_day.csv")
    save_csv(fail_hour, out_dir / "failures_by_hour.csv")
    save_csv(up_hour, out_dir / "uptime_by_hour.csv")
    save_csv(incidents, out_dir / "outage_incidents.csv")

    # Plots
    plot_failures_by_hour(fail_hour, out_dir / "failures_by_hour.png")
    plot_uptime_by_hour(up_hour, out_dir / "uptime_by_hour.png")
    plot_heatmap(df, out_dir / "outages_heatmap.png")

    # Console summary
    print("=== Overall ===")
    print(f"Total samples: {overall['total_samples']} | OK: {overall['ok_samples']} | FAIL: {overall['fail_samples']}")
    print(f"Uptime: {overall['uptime_pct']:.3f}%")

    summarize_outages(df, out_dir)

    print()
    print("Saved:")
    for p in [
        out_dir / "uptime_by_day.csv",
        out_dir / "failures_by_hour.csv",
        out_dir / "uptime_by_hour.csv",
        out_dir / "outage_incidents.csv",
        out_dir / "failures_by_hour.png",
        out_dir / "uptime_by_hour.png",
        out_dir / "outages_heatmap.png",
    ]:
        print(" -", p)


if __name__ == "__main__":
    sys.exit(main())

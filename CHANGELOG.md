# Changelog

All notable changes to **Internet Monitor Shell** will be documented here.  
This project follows a simple incremental versioning scheme (v0.x until stable).

---

## [v0.5] - 2025-10-06
- Major refactor: separated **probe**, **logging**, and **orchestration** functions.
- Added `status` command to run live probes without writing to log.
- Added `summary` command for today's log, including approximate downtime estimates.
- Improved startup message to show log path and interval (removed Job ID noise).
- Analyzer updated with outage summary + per-target breakdowns.
- Documentation added (`README.md`, `.gitignore`, `CHANGELOG.md`).
- Project paused at v0.5 (ISP appears to have resolved local outage).

## [v0.4] - 2025-09-30
- Integrated Python analyzer (`analyze_logs.py`) with CSV and plots:
  - Uptime by day/hour
  - Failures by hour
  - Outage incidents
  - Heatmap visualization
- Added `analyze` and `reports` commands to REPL.

## [v0.3] - 2025-09-27
- Added REPL shell (`start`, `stop`, `watch`, `status`, `help`, `quit`).
- Background job monitoring with JSONL log output.
- Dual-target probing: Google (8.8.8.8) and Cloudflare (1.1.1.1).
- Logs include RTTs and error messages.

## [v0.2] - 2025-09-26
- Switched from PowerShell-only CSV logs to JSONL format.
- Added Python script for log analysis (early version).
- First experiments with downtime pattern analysis by hour.

## [v0.1] - 2025-09-25
- Initial PowerShell monitor script.
- Logged single-target pings (Google DNS) to text.
- Detected connectivity outages but lacked structured analysis.

---

## Roadmap (future ideas)
- v0.6: REPL polish (`watch` live feed, graceful quit, improved `summary`).
- v0.7: Log rotation / compression.
- v0.8: Analyzer upgrades (per-target charts, outage duration histograms, HTML dashboard).
- v0.9: Repo polish (packaging, docs).
- v0.10+: Possible rewrite in Python for portability and easier packaging.

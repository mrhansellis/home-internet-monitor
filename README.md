# Internet Monitor Shell

**Version:** v0.5  
**Status:** Feature-complete for personal use (project paused – Comcast seems to have fixed the neighborhood outage).  

---

## Overview

Internet Monitor Shell is a PowerShell-based tool I wrote to track intermittent Comcast internet outages. It continuously probes two major public DNS resolvers (Google 8.8.8.8 and Cloudflare 1.1.1.1), logs the results, and provides commands to check status, tail logs, and analyze downtime patterns.

The project was primarily a personal experiment:  
- To confirm whether the outages I was seeing were *my house* vs. *the wider ISP*.  
- To practice logging, job control, JSON processing, and analysis across PowerShell and Python.  
- To explore how features evolve in a script through iterative development.

Comcast seems to have fixed the neighborhood issue, so I’m pausing active development. But the current version is stable and usable if you want to try it out.

---

## Features

- **Continuous monitoring** in a background PowerShell job.
- **Dual-target probing** (Google + Cloudflare) with JSONL logs.
- **Interactive REPL** with commands:
  - `start` – start monitoring  
  - `stop` – stop monitoring  
  - `status` – run an on-the-spot probe (no log write)  
  - `watch` – tail today’s log live  
  - `analyze` – run Python analyzer against logs  
  - `reports` – open analyzer reports folder  
  - `summary` – show today’s outage summary with estimated downtime  
  - `help` – show available commands  
  - `quit` – exit the shell
- **Analyzer integration** (Python script):
  - CSV exports (uptime by day/hour, outage incidents)  
  - Plots (failures by hour, uptime by hour, heatmap)  
  - Console + CSV outage summaries (OK/FAIL/PARTIAL + per-target breakdowns)

---

## Project Roadmap (if revived)

The current code is v0.5 and I consider it “good enough.” If I revisit, possible improvements include:

- v0.6: REPL polish (`watch` live feed, graceful quit, improved `summary`).  
- v0.7: Log rotation and compression.  
- v0.8: Analyzer upgrades (per-target charts, outage duration histograms, optional HTML dashboard).  
- v0.9: GitHub polish (README, CHANGELOG, .gitignore).  
- v0.10+: Rewrite core in Python for packaging and cross-platform use.

---

## Why PowerShell?

I started in PowerShell because it’s convenient for Windows automation and system tasks. As the project grew (jobs, rehydrated functions, analyzer integration), I realized it was stretching beyond PowerShell’s sweet spot. If developed further, I’d likely migrate the monitor loop and REPL into Python.

---

## Lessons Learned

- Iterative scripting works: build, test, add features as needed.  
- Jobs and runspaces in PowerShell require rehydrating functions across boundaries — a quirky but educational hack.  
- Splitting concerns (probe, log, analyze) makes even a personal tool easier to extend.  
- Logs + simple analysis can provide strong evidence when dealing with ISPs.

---

## Current Status

- Comcast appears to have resolved the local outages.  
- Logs now show steady uptime.  
- Project is paused at v0.5.  
- Code remains available as a reference or experiment in PowerShell scripting and Python log analysis.

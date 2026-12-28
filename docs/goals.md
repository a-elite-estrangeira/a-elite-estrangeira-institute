# Goals

A mission has its own home under `workspace/goals/<mission>/`:

- `GOAL.md` - objective and status.
- `files/` - documents the mission produces.
- `hidden_files/` - working state not shown as documents.
- `briefs/`, `crons/`, `references/` - briefings, the
  mission's own declared schedules and its references.

Creation is governed (`POST /api/v1/skeleton/actions`):
title and description validated, secret-like text refused,
the full folder ring created at once, and a daily log entry
records the birth. Mission Control operates the mission;
the goal folder is where its memory accumulates between
runs, so a mission survives closing the panel.

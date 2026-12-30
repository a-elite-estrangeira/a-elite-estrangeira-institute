---
id: filesystem-divergence-watch
enabled: true
mode: task
schedule:
  kind: interval
  timezone: America/Sao_Paulo
  every: 1m
delivery: []
metadata:
  created_by: system
---
Poll the filesystem-divergence watcher. Wake only when the set of divergences changes.

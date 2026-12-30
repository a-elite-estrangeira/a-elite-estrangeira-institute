---
id: database-boot
enabled: true
mode: task
schedule:
  kind: interval
  every: 30s
  timezone: UTC
metadata:
  owner: DatabaseBoot
---
Retry the database boot until ready.

# Verified raw snapshot

| Item | Value |
| --- | --- |
| Snapshot | `fmcg_initial` |
| Source | `xomdata_dataset.fmcg_sales` (read-only) |
| Local database | `fmcg`, schema `raw` |
| Full E4 run ID | `1082010a-5ce2-41a1-b954-c7d59f1a7262` |
| Full E4 status | `SUCCEEDED`, all 7 tables row-count matched |
| Final E5 run ID | `5eb015af-4b51-4f99-9a19-608ae848d8e3` |
| Final E5 result | 171 metrics, 0 mismatches |
| Backup file | `backups/fmcg_raw_verified.bak` |
| Backup created | 2026-11-28 13:52:23 UTC |
| Backup size | 768,737,280 bytes |
| Verification | `RESTORE VERIFYONLY ... WITH CHECKSUM` succeeded; SQL Server reported the backup set is valid |

The backup is local and matches the `.gitignore` rule `*.bak`, so it will not be tracked if this project is used in a Git repository. This workspace currently has no `.git` directory. P1 profiling uses local `raw` tables only; it does not update them.

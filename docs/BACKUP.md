# Backup and restore

Тохиргоо → Нөөцлөлт. One file (`.mkbackup`, deflated JSON, `UserBackup`) holds
the user's words, removed words, shortcuts, learned words and pairs, corrected
swipes, settings and swipe recordings. Not in it: the learned finger offset,
which the keyboard keeps in its own defaults, out of the app's reach.

- **iCloud** (off until switched on): the app writes to the hidden `Backups`
  folder of its iCloud container when it opens, when it is left, and in a
  background refresh when iOS grants one; only if something changed, and on
  opening at most every ten minutes. The keyboard never writes a backup, so what was typed since
  the app last ran is not in it.
- **Never overwritten by a fresh install.** Each install writes files under its
  own ID and prunes only those (one a day, three days). An empty install writes
  nothing. The home screen offers an earlier install's backup until the user
  restores or declines.
- **Restoring merges** and can be repeated: the later edit or the higher count
  stands, recordings merge by sample ID. Settings are replaced.
- **As a file**: Файлд хадгалах / Файлаас сэргээх, the same format.

Simulator builds are unsigned and have no iCloud. UI tests pass
`-uiTestBackupFolder <name>` to use a plain folder; iCloud itself is only
testable on a device.

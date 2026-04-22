# Log Management System

System-wide log file management for macOS and Linux environments. Automatically truncates or rotates log files according to configurable policies.

## Overview

**Configuration:** `~/.local/etc/log-management.conf`  
**Script:** `~/.local/bin/log-manager.sh`  
**Scheduler:** `~/Library/LaunchAgents/com.hastingtx.log-manager.plist` (macOS)  
**Stats/Logs:** `~/.local/var/log-manager/`

The system runs daily at **2:00 AM** and processes all configured log files.

## Configuration Format

Each line in `log-management.conf` specifies a log file and how to manage it:

```
path | strategy | param1 | param2 ...
```

**Comments:** Lines starting with `#` are ignored  
**Empty lines:** Ignored

## Strategies

### `truncate` — Keep Last N Lines

Keeps only the most recent N lines of the log file. Older lines are discarded.

```
/path/to/file.log | truncate | 5000
```

**Parameters:**
- `max_lines`: Number of lines to keep (integer)

**Use case:** Logs that grow continuously but don't need historical records. Good for debug logs, temporary logs, or high-volume logs.

**Behavior:**
- If file has ≤ max_lines: no action
- If file has > max_lines: keep only last N lines, discard the rest

### `rotate` — Compress & Archive Old Versions

Compresses old log files when they reach a certain age, and keeps N most recent archives.

```
/path/to/file.log | rotate | 30 | 10
```

**Parameters:**
- `max_age_days`: Rotate when file is older than N days (integer)
- `keep_versions`: Keep this many compressed archives (integer)

**Use case:** Logs that should be kept for historical reasons (audit logs, transaction logs, production logs).

**Behavior:**
- When file age ≥ max_age_days:
  - Compress file to `.YYYYMMDD-HHMMSS.gz`
  - Truncate original file to 0 bytes (ready for new logs)
  - Delete old archives if more than `keep_versions` exist

### `ignore` — Skip This File

Don't manage this log file.

```
/path/to/file.log | ignore
```

## Glob Patterns

Both strategies support glob patterns:

```
/path/to/*.log | truncate | 5000
/projects/*/logs/error.log | rotate | 30 | 5
```

**Important:** Glob patterns are expanded at runtime. Wildcards don't work in quoted paths — write patterns without quotes.

## Usage

### Run Manually (Dry-Run)

Test what the script would do without making changes:

```bash
log-manager.sh --config ~/.local/etc/log-management.conf --dry-run --verbose
```

**Flags:**
- `--config PATH` — Config file (default: `.local/etc/log-management.conf`)
- `--dry-run` — Show what would happen, don't modify files
- `--verbose` — Print detailed progress (verbose output goes to stats file)

### Run Manually (For Real)

Actually truncate/rotate logs:

```bash
log-manager.sh --config ~/.local/etc/log-management.conf
```

### Check What Happened

View the stats log:

```bash
cat ~/.local/var/log-manager/stats.log
```

Each run appends a timestamped entry showing:
- Files processed
- Files skipped
- Files truncated/rotated
- Errors

## Scheduled Execution

The launchd agent `com.hastingtx.log-manager` runs daily at **2:00 AM**.

**View schedule:**
```bash
launchctl list | grep log-manager
```

**Manually trigger:**
```bash
launchctl start com.hastingtx.log-manager
```

**Disable:**
```bash
launchctl unload ~/Library/LaunchAgents/com.hastingtx.log-manager.plist
```

**Re-enable:**
```bash
launchctl load ~/Library/LaunchAgents/com.hastingtx.log-manager.plist
```

## Current Configuration

### Messenger Logs
- `~/.local/logs/messenger.log` — truncate to 10,000 lines
- `~/Library/Logs/messenger.log` — truncate to 10,000 lines
- `~/Library/Logs/messenger-gemma-large.log` — rotate after 30 days, keep 5 versions

### Agent Mesh Logs
- `~/projects/agent-mesh/logs/*.log` — truncate to 5,000 lines
  - Note: `launchd.log` currently ~690K lines → will be truncated

### Production & Projects Logs
- `~/production/schwab-trading-assistant/logs/*.log` — rotate after 30 days, keep 10 versions
- `~/projects/options/logs/*.log` — rotate after 30 days, keep 10 versions
- `~/projects/system-watchdog/logs/*.log` — truncate to 5,000 lines

### System Logs
- `~/Library/Logs/openbrain-tunnel*.log` — truncate to 5,000 lines
- `~/Library/Logs/warp.log` — truncate to 10,000 lines
- `~/.pgadmin/pgadmin4.log` — rotate after 30 days, keep 5 versions

## Editing the Configuration

1. Edit `~/.local/etc/log-management.conf`
2. Test with dry-run:
   ```bash
   log-manager.sh --config ~/.local/etc/log-management.conf --dry-run
   ```
3. Run for real when satisfied:
   ```bash
   log-manager.sh --config ~/.local/etc/log-management.conf
   ```
4. Check results in `~/.local/var/log-manager/stats.log`

## Adding New Log Files

1. Identify the log file path
2. Decide: truncate or rotate?
   - **Truncate:** High-volume debug logs, temporary logs
   - **Rotate:** Production logs, transaction logs, audit trails
3. Add line to config:
   ```
   /full/path/to/file.log | truncate | 10000
   # or
   /full/path/to/file.log | rotate | 30 | 10
   ```
4. Test with `--dry-run`
5. The next scheduled run (2 AM) or manual run will apply the policy

## Troubleshooting

### Script not running on schedule

Check launchd status:
```bash
launchctl list | grep log-manager
```

If not listed, load it:
```bash
launchctl load ~/Library/LaunchAgents/com.hastingtx.log-manager.plist
```

Check for errors:
```bash
cat ~/.local/var/log-manager/launchd-error.log
```

### Permissions errors

Ensure the script is executable:
```bash
chmod +x ~/.local/bin/log-manager.sh
```

Ensure log directories exist and are writable:
```bash
mkdir -p ~/.local/var/log-manager
```

### Files not being processed

1. Check config syntax (pipe-delimited fields)
2. Verify file paths are absolute (start with `/`)
3. Test with `--verbose` and `--dry-run`
4. Check `~/.local/var/log-manager/stats.log` for errors

## Examples

### Add a new application log

```
/var/log/myapp.log | truncate | 50000
```

### Rotate production logs quarterly, keep 4 versions

```
/var/log/production/app.log | rotate | 90 | 4
```

### Manage all logs in a directory

```
/var/log/my-service/*.log | rotate | 30 | 5
```

### Skip a log file

```
/var/log/noisy-debug.log | ignore
```

## Performance Notes

- **Truncation** is fast (O(n) to keep last N lines, reads from end)
- **Rotation** is fast (gzip compression is the main cost)
- For very large files (>1GB), rotation may take a few seconds
- Script typically completes in under 10 seconds for standard setups

## Platform Support

- **macOS:** Full support (launchd scheduling)
- **Linux:** Manual or cron-based scheduling. Remove the launchd plist, add to crontab:
  ```bash
  0 2 * * * ~/.local/bin/log-manager.sh --config ~/.local/etc/log-management.conf
  ```

## Future Enhancements

Possible improvements:
- Email alerts on rotation (for critical logs)
- Compress archived logs to save space
- Size-based rotation (e.g., rotate when file exceeds 100MB)
- Retention by age (delete archives older than N days)
- Metrics dashboard (total disk space freed, files processed per week)

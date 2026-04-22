# Log Manager

Automatic log file management for macOS and Linux servers. Truncates or rotates log files based on configurable policies.

## Quick Start

```bash
# Clone the repo
git clone https://github.com/richardahasting/log-manager.git
cd log-manager

# Install
mkdir -p ~/.local/bin ~/.local/etc ~/.local/var/log-manager
cp bin/log-manager.sh ~/.local/bin/
chmod +x ~/.local/bin/log-manager.sh

# Configure
cp etc/log-management.conf.example ~/.local/etc/log-management.conf
# Edit ~/.local/etc/log-management.conf to match your system's log files

# Test (dry-run)
~/.local/bin/log-manager.sh --config ~/.local/etc/log-management.conf --dry-run

# Run for real
~/.local/bin/log-manager.sh --config ~/.local/etc/log-management.conf
```

## Features

- **Two strategies:** Truncate (keep last N lines) or Rotate (compress & archive old logs)
- **Flexible config:** Simple pipe-delimited format, supports glob patterns
- **Low overhead:** Efficient truncation, fast gzip compression
- **Cross-platform:** Works on macOS and Linux
- **Scheduled:** Optional launchd (macOS) or cron (Linux) integration

## Configuration

Edit `~/.local/etc/log-management.conf`:

```
# Keep only last 5000 lines of debug logs
/var/log/debug.log | truncate | 5000

# Rotate production logs after 30 days, keep 10 versions
/var/log/app.log | rotate | 30 | 10

# Manage all logs in a directory
/var/log/services/*.log | truncate | 10000
```

For detailed documentation, see [DETAILED-USAGE.md](DETAILED-USAGE.md).

## Scheduling

### macOS

Create `~/Library/LaunchAgents/com.hastingtx.log-manager.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.hastingtx.log-manager</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Users/username/.local/bin/log-manager.sh</string>
        <string>--config</string>
        <string>/Users/username/.local/etc/log-management.conf</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>2</integer>
        <key>Minute</key>
        <integer>0</integer>
    </dict>
</dict>
</plist>
```

Then load it:
```bash
launchctl load ~/Library/LaunchAgents/com.hastingtx.log-manager.plist
```

### Linux

Add to crontab:
```bash
crontab -e
# Add this line to run at 2 AM daily:
0 2 * * * /home/username/.local/bin/log-manager.sh --config /home/username/.local/etc/log-management.conf
```

## Usage

```bash
# Dry-run (see what would happen)
log-manager.sh --config ~/.local/etc/log-management.conf --dry-run --verbose

# Actually process logs
log-manager.sh --config ~/.local/etc/log-management.conf

# Check what happened
cat ~/.local/var/log-manager/stats.log
```

## How It Works

### Truncate Strategy
- Keeps only the last N lines of a log file
- Older lines are discarded
- Fast operation (reads from end of file)
- Best for: high-volume debug logs, temporary logs

### Rotate Strategy
- When log file age ≥ max_age_days:
  - Compresses to `.YYYYMMDD-HHMMSS.gz`
  - Truncates original file to 0 bytes
  - Deletes old archives if more than keep_versions exist
- Best for: audit logs, transaction logs, production logs

## Supported Platforms

- macOS 10.15+
- Linux (Ubuntu 18.04+, CentOS 7+, etc.)
- Requires: bash 4+, standard Unix tools (tail, gzip, find, stat)

## License

MIT License — see [LICENSE](LICENSE)

## Author

Richard Hastings

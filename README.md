# Linux System Monitoring

A production-ready Bash scripting project for monitoring Linux systems with disk alerts and performance reports.

## Project Structure

```
linux-system-monitoring/
├── config/
│   └── threshold.conf       # Configuration settings
├── scripts/
│   ├── logger.sh          # Logging system
│   ├── utils.sh           # Utility functions
│   ├── disk_alert.sh     # Disk usage monitoring
│   ├── system_report.sh  # System performance reports
│   └── monitor.sh        # Main control script
└── README.md              # This file
```

## Features

- **Disk Usage Alerts** - Monitor partitions and send alerts when threshold exceeded
- **System Reports** - CPU, Memory, Disk I/O, Network, Load Average, Top Processes
- **Structured Logging** - Timestamps, log levels (INFO/WARNING/ERROR), colored output
- **Slack/Webhook** - Send alerts to Slack or custom webhooks
- **Dry-Run Mode** - Test scripts without making changes
- **Debug Mode** - Detailed output for troubleshooting

## Requirements

- Linux (Ubuntu 22.04+)
- Bash 4.0+
- sysstat (for sar)
- curl (for webhooks)

## Quick Start

### 1. Install Dependencies

```bash
sudo apt-get update
sudo apt-get install -y sysstat curl
```

### 2. Setup

```bash
cd /path/to/linux-system-monitoring
sudo chmod +x scripts/*.sh

# Create required directories
sudo mkdir -p /var/log/monitoring /var/log/reports /var/run
```

### 3. Configure

Edit `config/threshold.conf`:

```bash
DISK_THRESHOLD=80              # Alert threshold (%)
WEBHOOK_URL=""                 # Slack webhook URL
ENABLE_SLACK_ALERTS=false      # Enable/disable Slack
```

### 4. Run

```bash
# Check system status
sudo ./scripts/monitor.sh status

# Monitor disk usage
sudo ./scripts/disk_alert.sh

# Generate system report
sudo ./scripts/system_report.sh

# Run all monitoring
sudo ./scripts/monitor.sh all
```

## Usage

### Commands

| Command | Description |
|---------|-------------|
| `monitor.sh status` | Show system status |
| `monitor.sh disk` | Check disk usage |
| `monitor.sh report` | Generate report |
| `monitor.sh all` | Run all checks |

### Options

| Option | Description |
|--------|-------------|
| `--dry-run` | Run without making changes |
| `--debug` | Enable debug output |
| `--threshold N` | Set disk threshold (1-100) |
| `--help` | Show help |

### Examples

```bash
# Dry-run disk check
./scripts/disk_alert.sh --dry-run --debug

# Custom threshold
./scripts/disk_alert.sh --threshold 90

# Generate report
./scripts/system_report.sh
```

## Configuration

Edit `config/threshold.conf`:

```bash
# Disk Alert
DISK_THRESHOLD=80
EXCLUDE_FS="tmpfs|devtmpfs|squashfs|overlay"
EXCLUDE_MOUNT="/snap|/run|/dev"

# Report Settings
REPORT_DIR="/var/log/reports"
REPORT_RETENTION_DAYS=30

# Logging
LOG_DIR="/var/log/monitoring"
LOG_LEVEL="INFO"

# Slack
WEBHOOK_URL="https://hooks.slack.com/services/xxx/yyy/zzz"
ENABLE_SLACK_ALERTS=true
```

## Cron Jobs

```bash
# Disk check every 15 minutes
*/15 * * * * /path/to/scripts/disk_alert.sh >> /var/log/monitoring/cron.log 2>&1

# Report every hour
0 * * * * /path/to/scripts/system_report.sh >> /var/log/monitoring/cron.log 2>&1
```

## Log Files

- `/var/log/monitoring/monitoring_YYYYMMDD.log` - Application logs
- `/var/log/monitoring/alerts.log` - Alert history
- `/var/log/reports/system_report_*.txt` - System reports

## License

MIT
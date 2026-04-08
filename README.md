# Linux System Monitoring

A production-ready Bash scripting project for monitoring Linux systems with disk alerts and performance reports.

## Features

- **Disk Usage Alerts** - Monitor partitions and send alerts when threshold exceeded
- **System Reports** - CPU, Memory, Disk I/O, Network, Load Average, Top Processes
- **Structured Logging** - Timestamps, log levels (INFO/WARNING/ERROR), colored output
- **Slack/Webhook** - Send alerts to Slack or custom webhooks
- **Dry-Run Mode** - Test scripts without making changes
- **Debug Mode** - Detailed output for troubleshooting

## Prerequisites

- Linux server (Ubuntu 22.04+) or WSL
- Git
- Bash 4.0+
- sysstat (for sar)
- curl (for webhooks)

## Clone & Run

### 1. Clone the Project

```bash
git clone https://github.com/nguyendodary/linux-system-monitoring.git
cd linux-system-monitoring
```

### 2. Install Dependencies (Linux/WSL)

```bash
sudo apt-get update
sudo apt-get install -y sysstat curl
```

### 3. Setup Permissions & Directories

```bash
chmod +x scripts/*.sh
sudo mkdir -p /var/log/monitoring /var/log/reports /var/run
```

### 4. Configure (Optional)

Edit `config/threshold.conf`:

```bash
DISK_THRESHOLD=80              # Alert threshold (%)
WEBHOOK_URL=""                 # Slack webhook URL
ENABLE_SLACK_ALERTS=false      # Enable/disable Slack
```

### 5. Run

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

## Commands

| Command | Description |
|---------|-------------|
| `monitor.sh status` | Show system status |
| `monitor.sh disk` | Check disk usage |
| `monitor.sh report` | Generate report |
| `monitor.sh all` | Run all checks |

## Options

| Option | Description |
|--------|-------------|
| `--dry-run` | Run without making changes |
| `--debug` | Enable debug output |
| `--threshold N` | Set disk threshold (1-100) |
| `--help` | Show help |

## Examples

```bash
# Dry-run disk check
./scripts/disk_alert.sh --dry-run --debug

# Custom threshold
./scripts/disk_alert.sh --threshold 90

# Generate report
./scripts/system_report.sh
```

## Cron Jobs

```bash
# Disk check every 15 minutes
*/15 * * * * /path/to/linux-system-monitoring/scripts/disk_alert.sh >> /var/log/monitoring/cron.log 2>&1

# Report every hour
0 * * * * /path/to/linux-system-monitoring/scripts/system_report.sh >> /var/log/monitoring/cron.log 2>&1
```

## Windows Users

### Option 1: WSL (Recommended)

```powershell
wsl --install -d Ubuntu
```

Then in Ubuntu terminal:
```bash
cd /mnt/c/Users/.../linux-system-monitoring
chmod +x scripts/*.sh
./scripts/monitor.sh status
```

### Option 2: Docker

```powershell
docker run --rm -v "C:\path\to\project:/project" ubuntu bash -c "chmod +x /project/scripts/*.sh && /project/scripts/monitor.sh all"
```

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

## Log Files

- `/var/log/monitoring/monitoring_YYYYMMDD.log` - Application logs
- `/var/log/monitoring/alerts.log` - Alert history
- `/var/log/reports/system_report_*.txt` - System reports

## License

MIT
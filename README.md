# SSL/TLS Certificate Monitoring System - Complete User Guide

## Table of Contents

1. [Overview](#overview)
2. [Features](#features)
3. [Requirements](#requirements)
4. [Installation](#installation)
5. [Configuration](#configuration)
6. [Quick Start](#quick-start)
7. [Commands Reference](#commands-reference)
8. [Advanced Features](#advanced-features)
9. [Automation](#automation)
10. [Export Formats](#export-formats)
11. [Troubleshooting](#troubleshooting)
12. [Examples](#examples)

---

## Overview

This is a comprehensive bash-based SSL/TLS certificate monitoring system designed to track, monitor, and alert on SSL certificate expiration. It provides detailed certificate analysis, multi-channel notifications, and various export formats for integration with other systems.

![Version](https://img.shields.io/badge/version-1.0.0-blue)
![License](https://img.shields.io/badge/license-Open%20Source-green)
![Platform](https://img.shields.io/badge/platform-Linux-orange)
	
---

## Features

### Core Features

| Feature | Description |
|---------|-------------|
| **Certificate Expiration Monitoring** | Check SSL/TLS certificates and warn before expiration |
| **Full Certificate Details** | Extract subject, issuer, serial, validity dates, SANs, signature algorithm, key size |
| **Certificate Storage** | Store certificates and history in JSON format |
| **Change Detection** | Track certificate renewals and detect changes over time |
| **Health Scoring** | Calculate 0-100% health score based on multiple factors |

### Notification Features

| Feature | Description |
|---------|-------------|
| **Email Alerts** | Send alerts via mailx or sendmail |
| **Slack Integration** | Webhook notifications to Slack |
| **Discord Integration** | Webhook notifications to Discord |
| **Telegram Bot** | Send alerts via Telegram bot |
| **SMS Support** | Twilio and other SMS providers |
| **Desktop Notifications** | System notifications on Linux/macOS |

### Analysis Features

| Feature | Description |
|---------|-------------|
| **Health Scoring** | 0-100% score based on expiry, key size, chain, OCSP |
| **Connection Diagnostics** | Troubleshoot failures with DNS, port, TLS checks |
| **Certificate Chain Verification** | Verify full certificate chain |
| **TLS Version Detection** | Check supported TLS versions |
| **Certificate Comparison** | Diff between certificates |

### Export & Integration

| Feature | Description |
|---------|-------------|
| **Prometheus Metrics** | Export for Grafana dashboards |
| **iCal Calendar** | Export expiry dates to Google Calendar, Outlook |
| **CSV Export** | Spreadsheet-compatible export |
| **HTML Reports** | Web-based status reports |
| **JSON API** | REST API compatible JSON |
| **SQLite Database** | Full SQL querying |
| **Docker Support** | Containerized deployment |

---

## Requirements

### Required Tools

```bash
# Debian/Ubuntu
apt-get install openssl jq mailutils curl

# RHEL/CentOS
yum install openssl jq mailx curl

# Alpine
apk add openssl jq curl bash
```

### Optional Tools

| Tool | Purpose |
|------|---------|
| `openssl` | Certificate operations |
| `jq` | JSON processing |
| `mailx` / `sendmail` | Email notifications |
| `curl` | Webhook calls |
| `sqlite3` | Database support |
| `nc` / `netcat` | Connection diagnostics |
| `traceroute` | Network diagnostics |

---

## Installation

### Step 1: Clone or Download

```bash
git clone <repository-url>
cd certcheck
```

### Step 2: Make Scripts Executable

```bash
chmod +x certcheck.sh
chmod +x scripts/*.sh
```

### Step 3: Install Dependencies

```bash
# Core dependencies
apt-get install -y openssl jq

# Optional for notifications
apt-get install -y mailutils curl sqlite3
```

---

## Configuration

### Websites Configuration

Edit `config/websites.conf`:

```bash
# Format: DOMAIN:PORT | WARNING_DAYS | CRITICAL_DAYS | ALERT_EMAIL
#
# Examples:
example.com:443 | 30 | 7 | admin@example.com
google.com:443 | 30 | 14 | 
github.com:443 | 30 | 7 | security@company.com
api.example.com:8443 | 60 | 30 |
```

**Parameters:**
- `DOMAIN:PORT` - Website to monitor (port defaults to 443)
- `WARNING_DAYS` - Days before expiry to trigger warning (default: 30)
- `CRITICAL_DAYS` - Days before expiry to trigger critical alert (default: 7)
- `ALERT_EMAIL` - Email address for alerts (optional)

### Alarm Configuration

Edit `config/alarm.conf`:

```bash
# Email Settings
EMAIL_ENABLED=true
EMAIL_TO="admin@example.com,security@example.com"

# Slack Settings
SLACK_ENABLED=true
SLACK_WEBHOOK="https://hooks.slack.com/services/YOUR/WEBHOOK"

# Telegram Settings
TELEGRAM_BOT_TOKEN="123456789:ABCdefGHIjklMNOpqrsTUVwxyz"
TELEGRAM_CHAT_ID="123456789"

# SMS Settings (Twilio)
SMS_ENABLED=false
SMS_API_KEY="your-api-key"
SMS_TO="+1234567890"

# Logging
LOG_ALERTS=true
CONSOLE_ALERTS=true
```

---

## Quick Start

### Run First Check

```bash
./certcheck.sh check
```

**Expected Output:**
```
========================================
Certificate Expiration Monitor
========================================

✓ google.com:443 - 55 days (OK)
✓ github.com:443 - 41 days (OK)
✓ example.com:443 - 80 days (OK)

========================================
Summary: OK: 3 Warning: 0 Critical: 0 Failed: 0
========================================
```

### Start Continuous Monitoring

```bash
./certcheck.sh monitor
```

This runs checks every hour (default). Press Ctrl+C to stop.

---

## Commands Reference

### Main Orchestrator (`certcheck.sh`)

| Command | Description | Example |
|---------|-------------|---------|
| `check` | Run single check | `./certcheck.sh check` |
| `monitor` | Continuous monitoring | `./certcheck.sh monitor` |
| `store` | Save to history | `./certcheck.sh store` |
| `list` | List certificates | `./certcheck.sh list` |
| `history <domain>` | Show history | `./certcheck.sh history example.com` |
| `track <domain>` | Track changes | `./certcheck.sh track example.com` |
| `report` | Generate report | `./certcheck.sh report` |
| `test` | Test system | `./certcheck.sh test` |

### Certificate Checking (`scripts/check_certificates.sh`)

```bash
# Basic check
./scripts/check_certificates.sh

# Skip chain verification
./scripts/check_certificates.sh --no-chain

# Enable OCSP checking
CHECK_OCSP=true ./scripts/check_certificates.sh
```

### Certificate Storage (`scripts/cert_storage.sh`)

```bash
# Store certificates
./scripts/cert_storage.sh store

# Show history
./scripts/cert_storage.sh history example.com 443

# Track changes
./scripts/cert_storage.sh track example.com 443

# List all
./scripts/cert_storage.sh list

# Generate report
./scripts/cert_storage.sh report

# Export
./scripts/cert_storage.sh export json my_certs
./scripts/cert_storage.sh export csv my_certs
./scripts/cert_storage.sh export pem my_certs

# Clean old history (days)
./scripts/cert_storage.sh clean 30
```

### Advanced Analysis (`scripts/advanced_check.sh`)

```bash
# Full analysis
./scripts/advanced_check.sh check google.com 443

# Health report
./scripts/advanced_check.sh health

# TLS check
./scripts/advanced_check.sh tls google.com 443

# Chain verification
./scripts/advanced_check.sh chain google.com 443
```

### Alarm System (`scripts/alarm_system.sh`)

```bash
# Check expiring
./scripts/alarm_system.sh check 30 7

# Test alerts
./scripts/alarm_system.sh test

# Show config
./scripts/alarm_system.sh config
```

### Webhook Notifications (`scripts/webhook_notifier.sh`)

```bash
# Test all
./scripts/webhook_notifier.sh test

# Slack
./scripts/webhook_notifier.sh slack "Alert" "Message"

# Discord
./scripts/webhook_notifier.sh discord "Alert" "Message"

# Telegram
./scripts/webhook_notifier.sh telegram "Alert" "Message"

# Broadcast
./scripts/webhook_notifier.sh broadcast "Alert" "Message" critical
```

### Calendar Exporter (`scripts/calendar_exporter.sh`)

```bash
# All exports
./scripts/calendar_exporter.sh all

# iCal
./scripts/calendar_exporter.sh ical

# CSV
./scripts/calendar_exporter.sh csv

# HTML
./scripts/calendar_exporter.sh html

# JSON
./scripts/calendar_exporter.sh json
```

### Metrics Exporter (`scripts/metrics_exporter.sh`)

```bash
# Export Prometheus metrics
./scripts/metrics_exporter.sh export
```

### Cron Helper (`scripts/cron_helper.sh`)

```bash
# Install cron jobs
./scripts/cron_helper.sh install

# Remove cron jobs
./scripts/cron_helper.sh remove

# Check status
./scripts/cron_helper.sh status

# Install systemd timer
./scripts/cron_helper.sh systemd
```

### Certificate Comparison (`scripts/compare_certs.sh`)

```bash
# Compare certs
./scripts/compare_certs.sh compare cert1.pem cert2.pem

# History diff
./scripts/compare_certs.sh diff example.com 443

# Find expiring
./scripts/compare_certs.sh expiring 30

# Find by issuer
./scripts/compare_certs.sh issuer "Let's Encrypt"
```

### SQLite Storage (`scripts/sqlite_storage.sh`)

```bash
# Initialize
./scripts/sqlite_storage.sh init

# Import from JSON
./scripts/sqlite_storage.sh import

# Query
./scripts/sqlite_storage.sh list
./scripts/sqlite_storage.sh expiring 30
./scripts/sqlite_storage.sh stats
./scripts/sqlite_storage.sh search "google"

# Export
./scripts/sqlite_storage.sh export my_certs.csv

# Custom query
./scripts/sqlite_storage.sh query "SELECT * FROM certificates WHERE days_until_expiry < 30"
```

---

## Advanced Features

### Health Scoring

The system calculates a health score (0-100%) based on:

| Factor | Points | Criteria |
|--------|--------|-----------|
| Expiration | 40 | Days until expiry |
| Key Size | 20 | RSA < 2048 = weak |
| Chain | 20 | Invalid chain |
| OCSP | 20 | Revoked = 0 |

**Score Interpretation:**
- 100-70: Healthy (green)
- 69-40: Warning (yellow)
- 39-0: Critical (red)

### Connection Diagnostics

When a connection fails, automatic diagnostics run:

```
✗ steam.com:443 - FAILED TO CONNECT
Connection diagnostic for steam.com:443:
1. DNS Resolution: ✗ FAILED
2. Port Connectivity: ✗ NOT reachable
3. Network Route: (traceroute output)
4. TLS Version: ✗ Not supported
5. Firewall: ✗ Possible issue
```

### Certificate Details Captured

- Domain & Port
- Subject (CN, O, OU)
- Issuer
- Serial Number
- Validity Period (Not Before/After)
- Days Until Expiry
- Signature Algorithm
- Key Size (RSA bits or EC curve)
- Subject Alternative Names (SANs)
- Certificate Chain Status
- OCSP Status
- TLS Version Support

---

## Automation

### Cron Setup

```bash
# Install cron jobs
./scripts/cron_helper.sh install

# Cron entries added:
# - Hourly: Quick check
# - Daily 6 AM: Full check with storage
# - Weekly Sunday 7 AM: Report
```

### Systemd Timer

```bash
# Install systemd service and timer
./scripts/cron_helper.sh systemd

# Start
systemctl start certcheck.timer

# Enable on boot
systemctl enable certcheck.timer

# Check status
systemctl status certcheck.timer
```

### Docker Deployment

```bash
# Build
docker build -t certcheck .

# Run
docker run -d \
  -v $(pwd)/data:/app/data \
  -v $(pwd)/logs:/app/logs \
  -v $(pwd)/config:/app/config \
  --name certcheck \
  certcheck

# Run with custom interval
docker run -d -e CHECK_INTERVAL=7200 certcheck

# Docker Compose
docker-compose up -d
```

---

## Export Formats

### Prometheus Metrics

```bash
./scripts/metrics_exporter.sh export
```

Output:
```
# HELP cert_days_until_expiry Days until certificate expires
# TYPE cert_days_until_expiry gauge
cert_days_until_expiry{domain="google.com",port="443"} 55
cert_health_score{domain="google.com",port="443"} 100
```

### iCal Calendar

```bash
./scripts/calendar_exporter.sh ical
```

Import to Google Calendar, Outlook, Apple Calendar.

### CSV Export

```bash
./scripts/calendar_exporter.sh csv
```

Output: `data/certificates.csv`

### HTML Report

```bash
./scripts/calendar_exporter.sh html
```

Output: `data/certificates.html` - styled web report

### JSON API

```bash
./scripts/calendar_exporter.sh json
```

Output: `data/certificates_api.json`

---

## Troubleshooting

### Common Issues

| Issue | Solution |
|-------|----------|
| `openssl: command not found` | `apt-get install openssl` |
| `jq: command not found` | `apt-get install jq` |
| Email not sending | Check mailx/sendmail configuration |
| Slack webhook failing | Verify webhook URL |
| Connection failed | Run diagnostics automatically |

### Exit Codes

| Code | Meaning | Action |
|------|---------|--------|
| 0 | All OK | No action needed |
| 1 | Warnings | Review warning certificates |
| 2 | Critical | Immediate action required |

### Debug Mode

```bash
# Run with verbose output
./certcheck.sh check 2>&1 | tee debug.log

# Check specific domain
./scripts/check_certificates.sh 2>&1 | grep -A5 "example.com"
```

---

## Examples

### Add New Website

```bash
echo "mysite.com:443 | 30 | 7 | admin@mysite.com" >> config/websites.conf
./certcheck.sh check
```

### Check Single Domain

```bash
./scripts/advanced_check.sh check api.example.com 443
```

### View Certificate History

```bash
./certcheck.sh history google.com 443
```

### Export for Grafana

```bash
./scripts/metrics_exporter.sh export
# Import data/cert_metrics.prom to Prometheus
```

### Weekly Report via Email

```bash
# Configure alarm.conf with EMAIL_ENABLED=true
./scripts/cron_helper.sh install
```

### Compare Two Certificates

```bash
./scripts/compare_certs.sh compare cert1.pem cert2.pem
```

### Find All Expiring Soon

```bash
./scripts/compare_certs.sh expiring 30
```

---

## File Structure

```
certcheck/
├── certcheck.sh              # Main orchestrator
├── Dockerfile              # Docker image
├── README.md              # This file
├── config/
│   ├── websites.conf      # Websites to monitor
│   └── alarm.conf        # Alert configuration
├── scripts/
│   ├── check_certificates.sh
│   ├── cert_storage.sh
│   ├── alarm_system.sh
│   ├── advanced_check.sh
│   ├── webhook_notifier.sh
│   ├── cron_helper.sh
│   ├── metrics_exporter.sh
│   ├── calendar_exporter.sh
│   ├── compare_certs.sh
│   └── sqlite_storage.sh
├── data/
│   ├── *_details.json
│   ├── *.pem
│   ├── history/
│   ├── certificates.csv
│   ├── certificates.ics
│   └── certificates.db
└── logs/
    ├── cert_check_*.log
    ├── alerts.log
    └── certificate_report_*.txt
```

---

## License

MIT License

---

## Support

For issues and questions, please refer to the project repository.


---

## Author

**CertCheck** - https://github.com/kanneci/CertCheck v1.0.0

- **Developer**: Kanneci Kerem <kanneci@gmail.com>
- **GitHub**: https://github.com/kanneci/certcheck
- **License**: MIT License

Security Audit Tool - For authorized security assessments only

---

*Last Updated: 2024-01-15*
	

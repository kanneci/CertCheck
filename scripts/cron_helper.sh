#!/bin/bash

###############################################################################
# Cron Helper - Automated Certificate Monitoring
# Usage: Add to crontab for scheduled checks
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
LOG_DIR="${PROJECT_ROOT}/logs"
LOG_FILE="${LOG_DIR}/cron_check_$(date +%Y%m%d).log"

# Color codes
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

###############################################################################
# Log with timestamp
###############################################################################

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

###############################################################################
# Daily Check - Full check with storage
###############################################################################

daily_check() {
    log "Starting daily certificate check"
    
    cd "$PROJECT_ROOT"
    ./certcheck.sh check >> "$LOG_FILE" 2>&1
    local result=$?
    
    if [[ $result -eq 0 ]]; then
        log "Daily check completed - All OK"
    elif [[ $result -eq 1 ]]; then
        log "Daily check completed - Warnings found"
    elif [[ $result -eq 2 ]]; then
        log "Daily check completed - Critical issues found"
    fi
    
    # Store in history
    ./scripts/cert_storage.sh store >> "$LOG_FILE" 2>&1
    
    return $result
}

###############################################################################
# Hourly Check - Quick check without storage
###############################################################################

hourly_check() {
    log "Starting hourly certificate check"
    
    cd "$PROJECT_ROOT"
    ./scripts/check_certificates.sh >> "$LOG_FILE" 2>&1
    local result=$?
    
    return $result
}

###############################################################################
# Weekly Report
###############################################################################

weekly_report() {
    log "Generating weekly report"
    
    cd "$PROJECT_ROOT"
    ./scripts/cert_storage.sh report >> "$LOG_FILE" 2>&1
    
    # Send report via email if configured
    local alarm_conf="${PROJECT_ROOT}/config/alarm.conf"
    if [[ -f "$alarm_conf" ]]; then
        source "$alarm_conf"
        if [[ "$EMAIL_ENABLED" == "true" && -n "$EMAIL_TO" ]]; then
            local report_file=$(ls -t "${LOG_DIR}"/certificate_report_*.txt | head -1)
            if [[ -n "$report_file" ]]; then
                mailx -s "Weekly Certificate Report" "$EMAIL_TO" < "$report_file"
            fi
        fi
    fi
}

###############################################################################
# Install Cron Jobs
###############################################################################

install_cron() {
    local cron_user="${1:-root}"
    local certcheck_path="$PROJECT_ROOT"
    
    # Remove existing certcheck cron entries
    crontab -l 2>/dev/null | grep -v "certcheck" > /tmp/current_cron
    
    # Add new cron entries
    cat >> /tmp/current_cron <<EOF
# Certificate Monitoring - Hourly quick check
0 * * * * ${cron_user} cd ${certcheck_path} && ./scripts/check_certificates.sh >> ${LOG_DIR}/cron_check_\$(date +\%Y\%m\%d).log 2>&1

# Certificate Monitoring - Daily full check with storage
0 6 * * * ${cron_user} cd ${certcheck_path} && ./certcheck.sh check && ./scripts/cert_storage.sh store >> ${LOG_DIR}/cron_check_\$(date +\%Y\%m\%d).log 2>&1

# Certificate Monitoring - Weekly report
0 7 * * 0 ${cron_user} cd ${certcheck_path} && ./scripts/cert_storage.sh report >> ${LOG_DIR}/cron_weekly.log 2>&1
EOF
    
    crontab /tmp/current_cron
    rm /tmp/current_cron
    
    echo "Cron jobs installed:"
    echo "  - Hourly quick check at :00"
    echo "  - Daily full check at 6:00 AM"
    echo "  - Weekly report at 7:00 AM (Sunday)"
}

###############################################################################
# Remove Cron Jobs
###############################################################################

remove_cron() {
    crontab -l 2>/dev/null | grep -v "certcheck" > /tmp/clean_cron
    crontab /tmp/clean_cron
    rm /tmp/clean_cron
    echo "Certificate monitoring cron jobs removed"
}

###############################################################################
# Show Cron Status
###############################################################################

show_cron() {
    echo -e "${BLUE}Current Cron Jobs:${NC}"
    crontab -l 2>/dev/null | grep "certcheck" || echo "No certcheck cron jobs found"
    echo ""
    echo -e "${BLUE}Recent Logs:${NC}"
    tail -20 "${LOG_FILE}" 2>/dev/null || echo "No logs yet"
}

###############################################################################
# Systemd Service Install
###############################################################################

install_systemd() {
    local service_file="/etc/systemd/system/certcheck.service"
    
    cat > "$service_file" <<EOF
[Unit]
Description=Certificate Monitoring Service
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=${PROJECT_ROOT}
ExecStart=${PROJECT_ROOT}/certcheck.sh monitor 3600
Restart=on-failure
RestartSec=60

[Install]
WantedBy=multi-user.target
EOF

    cat > "/etc/systemd/system/certcheck.timer" <<EOF
[Unit]
Description=Certificate Monitoring Timer

[Timer]
OnCalendar=hourly
Persistent=true

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload
    systemctl enable certcheck.timer
    systemctl start certcheck.timer
    
    echo "Systemd timer installed. Run 'systemctl start certcheck.timer' to activate"
}

###############################################################################
# Main
###############################################################################

main() {
    local cmd="${1:-help}"
    
    mkdir -p "$LOG_DIR"
    
    case "$cmd" in
        daily)
            daily_check
            ;;
        hourly)
            hourly_check
            ;;
        weekly)
            weekly_report
            ;;
        install)
            install_cron "$2"
            ;;
        remove)
            remove_cron
            ;;
        status)
            show_cron
            ;;
        systemd)
            install_systemd
            ;;
        *)
            echo "Cron Helper for Certificate Monitoring"
            echo "======================================"
            echo ""
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  daily        - Run daily check with storage"
            echo "  hourly       - Run hourly quick check"
            echo "  weekly       - Generate and send weekly report"
            echo "  install      - Install cron jobs"
            echo "  remove       - Remove cron jobs"
            echo "  status       - Show cron status and recent logs"
            echo "  systemd      - Install systemd timer"
            echo ""
            echo "Example crontab entries (added by 'install'):"
            echo "  0 * * * *         # Hourly"
            echo "  0 6 * * *         # Daily at 6 AM"
            echo "  0 7 * * 0         # Weekly on Sunday"
            ;;
    esac
}

main "$@"

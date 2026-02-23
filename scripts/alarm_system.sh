#!/bin/bash

###############################################################################
# Alarm and Notification System for Certificate Monitoring
# Purpose: Send alerts when certificates are expiring or changed
###############################################################################

set -o pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
LOG_DIR="${PROJECT_ROOT}/logs"
CONFIG_FILE="${PROJECT_ROOT}/config/alarm.conf"
HISTORY_DIR="${DATA_DIR}/history"

# Color codes
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m'

###############################################################################
# Load alarm configuration
###############################################################################

load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        source "$CONFIG_FILE"
    else
        # Default configuration
        EMAIL_ENABLED="${EMAIL_ENABLED:-false}"
        EMAIL_TO="${EMAIL_TO:-}"
        SLACK_ENABLED="${SLACK_ENABLED:-false}"
        SLACK_WEBHOOK="${SLACK_WEBHOOK:-}"
        SMS_ENABLED="${SMS_ENABLED:-false}"
        SMS_API_KEY="${SMS_API_KEY:-}"
        SMS_TO="${SMS_TO:-}"
        LOG_ALERTS="${LOG_ALERTS:-true}"
        CONSOLE_ALERTS="${CONSOLE_ALERTS:-true}"
    fi
}

###############################################################################
# Log functions
###############################################################################

log_alert() {
    local level="$1"
    local message="$2"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    if [[ "$LOG_ALERTS" == "true" ]]; then
        echo "[${timestamp}] [${level}] ${message}" >> "${LOG_DIR}/alerts.log"
    fi
    
    if [[ "$CONSOLE_ALERTS" == "true" ]]; then
        case "$level" in
            CRITICAL) echo -e "${RED}[CRITICAL]${NC} ${message}" ;;
            WARNING) echo -e "${YELLOW}[WARNING]${NC} ${message}" ;;
            INFO) echo -e "${CYAN}[INFO]${NC} ${message}" ;;
            *) echo "[${level}] ${message}" ;;
        esac
    fi
}

###############################################################################
# Email notification
###############################################################################

send_email_alert() {
    local subject="$1"
    local body="$2"
    
    if [[ "$EMAIL_ENABLED" != "true" ]]; then
        log_alert "INFO" "Email notifications disabled"
        return 0
    fi
    
    if [[ -z "$EMAIL_TO" ]]; then
        log_alert "WARN" "Email recipients not configured"
        return 1
    fi
    
    # Try to send email using available mail tools
    if command -v mailx &> /dev/null; then
        echo "$body" | mailx -s "[CERT MONITOR] $subject" "$EMAIL_TO"
        log_alert "INFO" "Email alert sent to $EMAIL_TO"
    elif command -v sendmail &> /dev/null; then
        echo -e "To: $EMAIL_TO\nSubject: [CERT MONITOR] $subject\n\n$body" | sendmail -t
        log_alert "INFO" "Email alert sent via sendmail to $EMAIL_TO"
    elif command -v ssmtp &> /dev/null; then
        echo -e "To: $EMAIL_TO\nSubject: [CERT MONITOR] $subject\n\n$body" | ssmtp "$EMAIL_TO"
        log_alert "INFO" "Email alert sent via ssmtp to $EMAIL_TO"
    else
        log_alert "WARN" "No email client available (mailx, sendmail, or ssmtp)"
        return 1
    fi
}

###############################################################################
# Slack notification
###############################################################################

send_slack_alert() {
    local message="$1"
    local color="$2"
    
    if [[ "$SLACK_ENABLED" != "true" ]]; then
        log_alert "INFO" "Slack notifications disabled"
        return 0
    fi
    
    if [[ -z "$SLACK_WEBHOOK" ]]; then
        log_alert "WARN" "Slack webhook not configured"
        return 1
    fi
    
    # Send to Slack using curl
    local payload=$(cat <<EOF
{
    "attachments": [
        {
            "color": "$color",
            "title": "Certificate Alert",
            "text": "$message",
            "footer": "CertCheck Monitor",
            "ts": $(date +%s)
        }
    ]
}
EOF
)
    
    if curl -s -X POST -H 'Content-Type: application/json' -d "$payload" "$SLACK_WEBHOOK" > /dev/null 2>&1; then
        log_alert "INFO" "Slack alert sent successfully"
    else
        log_alert "WARN" "Failed to send Slack alert"
        return 1
    fi
}

###############################################################################
# SMS notification
###############################################################################

send_sms_alert() {
    local message="$1"
    
    if [[ "$SMS_ENABLED" != "true" ]]; then
        log_alert "INFO" "SMS notifications disabled"
        return 0
    fi
    
    if [[ -z "$SMS_API_KEY" || -z "$SMS_TO" ]]; then
        log_alert "WARN" "SMS configuration incomplete"
        return 1
    fi
    
    # Example: Twilio API (customize for your provider)
    # This is a template - replace with your SMS provider
    log_alert "INFO" "SMS would be sent to $SMS_TO: $message"
    
    # Uncomment below and configure for actual SMS sending:
    # curl -X POST "https://api.twilio.com/2010-04-01/Accounts/${SMS_ACCOUNT_SID}/Messages.json" \
    #   -u "${SMS_ACCOUNT_SID}:${SMS_API_KEY}" \
    #   --data-urlencode "To=${SMS_TO}" \
    #   --data-urlencode "From=${SMS_FROM}" \
    #   --data-urlencode "Body=${message}"
}

###############################################################################
# System notification (desktop)
###############################################################################

send_desktop_notification() {
    local title="$1"
    local message="$2"
    
    if command -v notify-send &> /dev/null; then
        notify-send "$title" "$message"
    elif command -v osascript &> /dev/null; then
        osascript -e "display notification \"$message\" with title \"$title\""
    fi
}

###############################################################################
# Check for expiring certificates
###############################################################################

check_expiring_certs() {
    local warning_threshold="${1:-30}"
    local critical_threshold="${2:-7}"
    
    log_alert "INFO" "Checking for expiring certificates..."
    
    local alert_count=0
    
    # Check all certificate details files
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain=$(jq -r '.domain' "$details_file")
        local port=$(jq -r '.port' "$details_file")
        local days=$(jq -r '.days_until_expiry' "$details_file")
        local status=$(jq -r '.status' "$details_file")
        local not_after=$(jq -r '.not_after' "$details_file")
        
        if [[ "$days" != "null" && "$days" -le "$critical_threshold" ]]; then
            local message="CRITICAL: Certificate for ${domain}:${port} expires in ${days} days (${not_after})"
            log_alert "CRITICAL" "$message"
            
            send_email_alert "CRITICAL: Certificate Expiring" "$message"
            send_slack_alert "$message" "danger"
            send_sms_alert "$message"
            send_desktop_notification "CERTIFICATE ALERT" "$message"
            
            ((alert_count++))
        elif [[ "$days" != "null" && "$days" -le "$warning_threshold" ]]; then
            local message="WARNING: Certificate for ${domain}:${port} expires in ${days} days (${not_after})"
            log_alert "WARNING" "$message"
            
            send_email_alert "WARNING: Certificate Expiring" "$message"
            send_slack_alert "$message" "warning"
            
            ((alert_count++))
        fi
    done
    
    return $alert_count
}

###############################################################################
# Check for certificate changes/renewals
###############################################################################

check_certificate_changes() {
    log_alert "INFO" "Checking for certificate changes..."
    
    local change_count=0
    
    for history_file in "$HISTORY_DIR"/*.json; do
        [[ -e "$history_file" ]] || continue
        
        local domain=$(jq -r '.domain' "$history_file")
        local port=$(jq -r '.port' "$history_file")
        local entry_count=$(jq '.history | length' "$history_file")
        
        if [[ $entry_count -lt 2 ]]; then
            continue
        fi
        
        # Compare latest and previous certificate
        local latest_subject=$(jq -r '.history[-1].certificate.subject' "$history_file")
        local previous_subject=$(jq -r '.history[-2].certificate.subject' "$history_file")
        
        if [[ "$latest_subject" != "$previous_subject" ]]; then
            local message="CERTIFICATE CHANGED: ${domain}:${port} - New certificate detected"
            log_alert "INFO" "$message"
            
            # Get new certificate details
            local new_issuer=$(jq -r '.history[-1].certificate.issuer' "$history_file")
            local new_expiry=$(jq -r '.history[-1].certificate.not_after' "$history_file")
            
            local details="Domain: ${domain}:${port}
New Subject: $latest_subject
New Issuer: $new_issuer
New Expiry: $new_expiry"
            
            send_email_alert "Certificate Renewed: ${domain}" "$details"
            send_slack_alert "$details" "good"
            
            ((change_count++))
        fi
    done
    
    return $change_count
}

###############################################################################
# Check for failed connections
###############################################################################

check_failed_connections() {
    log_alert "INFO" "Checking for connection failures..."
    
    # Check logs for connection failures
    local failed_domains=$(grep -r "FAILED TO CONNECT" "$LOG_DIR" 2>/dev/null | \
        awk '{print $NF}' | sort -u | head -10)
    
    if [[ -n "$failed_domains" ]]; then
        local message="Connection failures detected for:
$failed_domains"
        log_alert "WARNING" "$message"
        
        send_email_alert "Connection Failures Detected" "$message"
        send_slack_alert "$message" "warning"
    fi
}

###############################################################################
# Send daily summary report
###############################################################################

send_daily_summary() {
    log_alert "INFO" "Generating daily summary..."
    
    local total=0
    local ok=0
    local warning=0
    local critical=0
    local expired=0
    
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        ((total++))
        local status=$(jq -r '.status' "$details_file")
        case "$status" in
            OK) ((ok++)) ;;
            WARNING) ((warning++)) ;;
            CRITICAL) ((critical++)) ;;
            EXPIRED) ((expired++)) ;;
        esac
    done
    
    local summary="Daily Certificate Summary
========================

Total Certificates: $total
OK: $ok
Warning: $warning
Critical: $critical
Expired: $expired

Generated: $(date)"
    
    if [[ $warning -gt 0 || $critical -gt 0 || $expired -gt 0 ]]; then
        send_email_alert "Daily Certificate Summary" "$summary"
        send_slack_alert "$summary" "warning"
    fi
}

###############################################################################
# Continuous monitoring mode
###############################################################################

continuous_monitor() {
    local interval="${1:-3600}"  # Default: 1 hour
    
    log_alert "INFO" "Starting continuous monitoring (interval: ${interval}s)"
    
    while true; do
        # Run checks
        check_expiring_certs
        check_certificate_changes
        check_failed_connections
        
        # Sleep until next check
        sleep "$interval"
    done
}

###############################################################################
# Interactive alarm test
###############################################################################

test_alarms() {
    echo -e "${BLUE}Testing Alarm System${NC}"
    echo "======================="
    echo ""
    
    echo -e "${YELLOW}Testing Console Alert:${NC}"
    log_alert "INFO" "This is a test info message"
    log_alert "WARNING" "This is a test warning message"
    log_alert "CRITICAL" "This is a test critical message"
    echo ""
    
    echo -e "${YELLOW}Testing Email Alert:${NC}"
    send_email_alert "Test Alert" "This is a test email alert from CertCheck"
    echo ""
    
    echo -e "${YELLOW}Testing Slack Alert:${NC}"
    send_slack_alert "This is a test Slack alert" "warning"
    echo ""
    
    echo -e "${YELLOW}Testing Desktop Notification:${NC}"
    send_desktop_notification "CertCheck Test" "This is a test desktop notification"
    echo ""
    
    echo -e "${GREEN}Alarm tests completed!${NC}"
}

###############################################################################
# Main function
###############################################################################

main() {
    load_config
    
    local command="${1:-check}"
    
    case "$command" in
        check)
            check_expiring_certs "${2:-30}" "${3:-7}"
            ;;
        changes)
            check_certificate_changes
            ;;
        connections)
            check_failed_connections
            ;;
        summary)
            send_daily_summary
            ;;
        monitor)
            continuous_monitor "${2:-3600}"
            ;;
        test)
            test_alarms
            ;;
        config)
            cat "$CONFIG_FILE" 2>/dev/null || cat <<EOF
# Alarm Configuration
# Copy this to config/alarm.conf and customize

# Email settings
EMAIL_ENABLED=false
EMAIL_TO="admin@example.com"

# Slack settings
SLACK_ENABLED=false
SLACK_WEBHOOK="https://hooks.slack.com/services/YOUR/WEBHOOK/URL"

# SMS settings (example: Twilio)
SMS_ENABLED=false
SMS_API_KEY="your-api-key"
SMS_TO="+1234567890"

# Logging
LOG_ALERTS=true
CONSOLE_ALERTS=true
EOF
            ;;
        *)
            echo "Alarm and Notification System"
            echo "=============================="
            echo ""
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  check [warning_days] [critical_days] - Check for expiring certs"
            echo "  changes                                 - Check for certificate changes"
            echo "  connections                             - Check for connection failures"
            echo "  summary                                 - Send daily summary report"
            echo "  monitor [interval]                      - Continuous monitoring (seconds)"
            echo "  test                                    - Test alarm notifications"
            echo "  config                                  - Show/edit alarm configuration"
            echo ""
            ;;
    esac
}

main "$@"

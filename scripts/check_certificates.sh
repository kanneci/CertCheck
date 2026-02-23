#!/bin/bash

###############################################################################
# Certificate Checker Script
# Purpose: Check SSL/TLS certificates for expiration and gather details
###############################################################################

set -o pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
CONFIG_FILE="${PROJECT_ROOT}/config/websites.conf"
DATA_DIR="${PROJECT_ROOT}/data"
LOG_DIR="${PROJECT_ROOT}/logs"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_FILE="${LOG_DIR}/cert_check_${TIMESTAMP}.log"

# Color codes for terminal output
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Ensure directories exist
mkdir -p "$DATA_DIR" "$LOG_DIR"

###############################################################################
# Logging functions
###############################################################################

log() {
    local level="$1"
    shift
    local message="$*"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[${timestamp}] [${level}] ${message}" >> "$LOG_FILE"
}

log_info() { log "INFO" "$*"; }
log_warn() { log "WARN" "$*"; }
log_error() { log "ERROR" "$*"; }
log_debug() { log "DEBUG" "$*"; }

###############################################################################
# Get certificate details from a website
###############################################################################

###############################################################################
# Diagnose connection failure
###############################################################################

diagnose_connection() {
    local domain="$1"
    local port="$2"
    
    echo -e "${YELLOW}Connection diagnostic for ${domain}:${port}:${NC}"
    
    # DNS resolution test
    echo -e "${CYAN}1. DNS Resolution:${NC}"
    local dns_result
    dns_result=$(host "$domain" 2>&1 || nslookup "$domain" 2>&1 || echo "Failed")
    if echo "$dns_result" | grep -q "has address\|Address:"; then
        echo -e "   ${GREEN}✓ DNS OK${NC}: $dns_result"
    else
        echo -e "   ${RED}✗ DNS FAILED${NC}: $dns_result"
    fi
    
    # Port connectivity test
    echo -e "${CYAN}2. Port Connectivity:${NC}"
    if timeout 3 bash -c "echo >/dev/tcp/${domain}/${port}" 2>/dev/null; then
        echo -e "   ${GREEN}✓ Port ${port} is reachable${NC}"
    else
        echo -e "   ${RED}✗ Port ${port} is NOT reachable${NC}"
    fi
    
    # Network route test
    echo -e "${CYAN}3. Network Route:${NC}"
    if command -v traceroute &>/dev/null; then
        traceroute -m 3 "$domain" 2>&1 | head -5 || echo "Traceroute failed"
    elif command -v tracepath &>/dev/null; then
        tracepath -m 3 "$domain" 2>&1 | head -5 || echo "Tracepath failed"
    else
        echo "   (traceroute not available)"
    fi
    
    # TLS version test
    echo -e "${CYAN}4. TLS Version Support:${NC}"
    for tls_ver in tls1 tls1_1 tls1_2 tls1_3; do
        if timeout 3 openssl s_client -connect "${domain}:${port}" -$tls_ver </dev/null 2>&1 | grep -q "Protocol.*:$tls_ver\|Connected\|secure"; then
            echo -e "   ${GREEN}✓${NC} $tls_ver supported"
        else
            echo -e "   ${RED}✗${NC} $tls_ver not supported"
        fi
    done
    
    # Firewall test
    echo -e "${CYAN}5. Firewall Check:${NC}"
    if timeout 3 nc -zvw3 "$domain" "$port" 2>&1 | grep -q "succeeded\|connected"; then
        echo -e "   ${GREEN}✓ No firewall blocking${NC}"
    else
        echo -e "   ${RED}✗ Possible firewall issue${NC}"
    fi
    
    echo ""
}

###############################################################################

get_certificate_details() {
    local domain="$1"
    local port="$2"
    local temp_file="${DATA_DIR}/cert_${domain//\./_}_${port}.pem"
    
    log_debug "Fetching certificate from ${domain}:${port}"
    
    # Get certificate details using openssl
    # Timeout of 10 seconds to prevent hanging
    local cert_info
    if ! cert_info=$(echo | timeout 10 openssl s_client -connect "${domain}:${port}" -servername "${domain}" 2>/dev/null | openssl x509 -noout -text 2>/dev/null); then
        log_error "Failed to connect to ${domain}:${port}"
        diagnose_connection "$domain" "$port"
        return 1
    fi
    
    # Extract various certificate fields - using more specific patterns
    local subject=$(echo "$cert_info" | grep -E "^\s+Subject:" | sed 's/^[[:space:]]*Subject:[[:space:]]*//')
    local issuer=$(echo "$cert_info" | grep -E "^\s+Issuer:" | sed 's/^[[:space:]]*Issuer:[[:space:]]*//')
    local serial=$(echo "$cert_info" | grep -E "^\s+Serial Number:" | sed 's/^[[:space:]]*Serial Number:[[:space:]]*//')
    local not_before=$(echo "$cert_info" | grep -E "^\s+Not Before:" | sed 's/^[[:space:]]*Not Before:[[:space:]]*//')
    local not_after=$(echo "$cert_info" | grep -E "^\s+Not After :" | sed 's/^[[:space:]]*Not After :[[:space:]]*//')
    local signature_algorithm=$(echo "$cert_info" | grep -E "^\s+Signature Algorithm:" | sed 's/^[[:space:]]*Signature Algorithm:[[:space:]]*//')
    local public_key=$(echo "$cert_info" | grep -E "^\s+Public Key Algorithm:" | sed 's/^[[:space:]]*Public Key Algorithm:[[:space:]]*//')
    local subject_alt_names=$(echo "$cert_info" | grep -A1 "Subject Alternative Name:" | tail -n1 | sed 's/^[[:space:]]*//')
    
    # Get PEM certificate for storage
    echo | openssl s_client -connect "${domain}:${port}" -servername "${domain}" 2>/dev/null | openssl x509 > "$temp_file" 2>/dev/null
    
    # Calculate days until expiration
    local expiration_date=$(echo "$not_after" | sed 's/Not After ://' | sed 's/[[:space:]]*//')
    local days_until_expiry
    if [[ "$OSTYPE" == "darwin"* ]]; then
        days_until_expiry=$(( ($(date -j -f "%b %d %H:%M:%S %Y" "$expiration_date" +%s) - $(date +%s)) / 86400 ))
    else
        days_until_expiry=$(( ($(date -d "$expiration_date" +%s) - $(date +%s)) / 86400 ))
    fi
    
    # Escape special characters for JSON
    subject=$(echo "$subject" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    issuer=$(echo "$issuer" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    serial=$(echo "$serial" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    not_before=$(echo "$not_before" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    not_after=$(echo "$not_after" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    signature_algorithm=$(echo "$signature_algorithm" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    public_key=$(echo "$public_key" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    subject_alt_names=$(echo "$subject_alt_names" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '[:cntrl:]')
    
    # Output certificate details
    cat > "${DATA_DIR}/${domain//\./_}_${port}_details.json" <<EOF
{
    "domain": "${domain}",
    "port": ${port},
    "check_time": "$(date -Iseconds)",
    "subject": "${subject}",
    "issuer": "${issuer}",
    "serial_number": "${serial}",
    "not_before": "${not_before}",
    "not_after": "${not_after}",
    "days_until_expiry": ${days_until_expiry},
    "signature_algorithm": "${signature_algorithm}",
    "public_key_algorithm": "${public_key}",
    "subject_alternative_names": "${subject_alt_names}",
    "pem_file": "${temp_file}",
    "status": "OK"
}
EOF
    
    echo "$days_until_expiry"
    return 0
}

###############################################################################
# Check certificate and determine status
###############################################################################

check_certificate() {
    local domain="$1"
    local port="$2"
    local warning_days="$3"
    local critical_days="$4"
    local alert_email="$5"
    
    log_info "Checking certificate for ${domain}:${port}"
    
    # Get certificate details
    local days_until_expiry
    days_until_expiry=$(get_certificate_details "$domain" "$port" 2>&1)
    local result=$?
    
    if [[ $result -ne 0 ]] || echo "$days_until_expiry" | grep -q "ERROR"; then
        echo -e "${RED}✗${NC} ${domain}:${port} - FAILED TO CONNECT"
        diagnose_connection "$domain" "$port"
        return 1
    fi
    
    # Load previous details to check for changes
    local details_file="${DATA_DIR}/${domain//\./_}_${port}_details.json"
    if [[ -f "$details_file" ]]; then
        local prev_days=$(jq -r '.days_until_expiry' "$details_file" 2>/dev/null)
        if [[ -n "$prev_days" && "$prev_days" != "null" ]]; then
            local days_change=$((days_until_expiry - prev_days))
            if [[ $days_change -lt 0 ]]; then
                log_info "Certificate renewed! Days until expiry changed by ${days_change}"
            fi
        fi
    fi
    
    # Determine status based on days until expiry
    local status="OK"
    local alert_level="info"
    local color="$GREEN"
    local symbol="✓"
    
    if [[ $days_until_expiry -le 0 ]]; then
        status="EXPIRED"
        alert_level="critical"
        color="$RED"
        symbol="✗"
    elif [[ $days_until_expiry -le $critical_days ]]; then
        status="CRITICAL"
        alert_level="critical"
        color="$RED"
        symbol="✗"
    elif [[ $days_until_expiry -le $warning_days ]]; then
        status="WARNING"
        alert_level="warning"
        color="$YELLOW"
        symbol="⚠"
    fi
    
    # Print status
    echo -e "${color}${symbol}${NC} ${domain}:${port} - ${days_until_expiry} days (${status})"
    
    # Update status in JSON
    if [[ -f "$details_file" ]]; then
        jq --arg status "$status" --arg level "$alert_level" \
           '.status = $status | .alert_level = $level' "$details_file" > "${details_file}.tmp" && \
           mv "${details_file}.tmp" "$details_file"
    fi
    
    # Send alert if needed
    if [[ "$alert_level" != "info" ]]; then
        send_alert "$domain" "$port" "$days_until_expiry" "$status" "$alert_email"
    fi
    
    return 0
}

###############################################################################
# Send alert notifications
###############################################################################

send_alert() {
    local domain="$1"
    local port="$2"
    local days="$3"
    local status="$4"
    local email="$5"
    
    local subject="[CERT ALERT] ${status}: ${domain}:${port} - ${days} days remaining"
    local message="Certificate Alert Details:
    
Domain: ${domain}:${port}
Status: ${status}
Days Until Expiry: ${days}
Check Time: $(date -Iseconds)

Please renew the certificate immediately to avoid service disruption."

    # Log alert
    log_warn "ALERT: ${domain}:${port} - ${status} - ${days} days remaining"
    
    # If email is configured, send email (optional - requires mailx or sendmail)
    if [[ -n "$email" ]]; then
        if command -v mailx &> /dev/null; then
            echo "$message" | mailx -s "$subject" "$email" 2>/dev/null
            log_info "Alert email sent to ${email}"
        else
            log_warn "mailx not available, cannot send email to ${email}"
        fi
    fi
    
    # Also append to alerts log
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] ${status}: ${domain}:${port} - ${days} days" >> "${LOG_DIR}/alerts.log"
}

###############################################################################
# Main execution
###############################################################################

main() {
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}Certificate Expiration Monitor${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    
    log_info "Starting certificate check"
    
    # Check if config file exists
    if [[ ! -f "$CONFIG_FILE" ]]; then
        log_error "Configuration file not found: ${CONFIG_FILE}"
        echo "Please create ${CONFIG_FILE} with website entries"
        exit 1
    fi
    
    # Check for required tools
    if ! command -v openssl &> /dev/null; then
        log_error "openssl is required but not installed"
        exit 1
    fi
    
    if ! command -v jq &> /dev/null; then
        log_error "jq is required but not installed"
        exit 1
    fi
    
    # Check each website in config
    local total=0
    local ok=0
    local warning=0
    local critical=0
    local failed=0
    
    while IFS='|' read -r domain warning_days critical_days alert_email; do
        # Skip empty lines and comments
        [[ -z "$domain" || "$domain" =~ ^# ]] && continue
        
        # Trim whitespace
        domain=$(echo "$domain" | xargs)
        warning_days=$(echo "$warning_days" | xargs)
        critical_days=$(echo "$critical_days" | xargs)
        alert_email=$(echo "$alert_email" | xargs)
        
        # Default values if not specified
        warning_days=${warning_days:-30}
        critical_days=${critical_days:-7}
        
        # Extract domain and port
        if [[ "$domain" =~ ^([a-zA-Z0-9.-]+):([0-9]+)$ ]]; then
            local actual_domain="${BASH_REMATCH[1]}"
            local actual_port="${BASH_REMATCH[2]}"
        else
            local actual_domain="$domain"
            local actual_port="443"
        fi
        
        ((total++))
        
        if check_certificate "$actual_domain" "$actual_port" "$warning_days" "$critical_days" "$alert_email"; then
            # Check status from details file
            local status_file="${DATA_DIR}/${actual_domain//\./_}_${actual_port}_details.json"
            if [[ -f "$status_file" ]]; then
                local cert_status=$(jq -r '.status' "$status_file")
                case "$cert_status" in
                    OK) ((ok++)) ;;
                    WARNING) ((warning++)) ;;
                    CRITICAL|EXPIRED) ((critical++)) ;;
                esac
            else
                ((ok++))
            fi
        else
            ((failed++))
        fi
        
    done < "$CONFIG_FILE"
    
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "Summary: ${GREEN}OK: $ok${NC} ${YELLOW}Warning: $warning${NC} ${RED}Critical: $critical${NC} ${RED}Failed: $failed${NC}"
    echo -e "${BLUE}========================================${NC}"
    
    log_info "Certificate check completed. OK: $ok, Warning: $warning, Critical: $critical, Failed: $failed"
    
    # Return exit code based on critical issues
    if [[ $critical -gt 0 || $failed -gt 0 ]]; then
        exit 2
    elif [[ $warning -gt 0 ]]; then
        exit 1
    fi
    
    exit 0
}

# Run main function
main "$@"

#!/bin/bash

###############################################################################
# Certificate Storage and History Tracking Script
# Purpose: Store certificate history and track changes over time
###############################################################################

set -o pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
LOG_DIR="${PROJECT_ROOT}/logs"
HISTORY_DIR="${DATA_DIR}/history"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

# Color codes
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

###############################################################################
# Initialize storage directories
###############################################################################

init_storage() {
    mkdir -p "$HISTORY_DIR" "$DATA_DIR/certs"
    log_info "Storage initialized"
}

###############################################################################
# Log function
###############################################################################

log_info() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] INFO: $*"
}

log_error() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: $*" >&2
}

###############################################################################
# Store certificate in history
###############################################################################

store_certificate() {
    local domain="$1"
    local port="$2"
    local details_file="${DATA_DIR}/${domain//\./_}_${port}_details.json"
    
    if [[ ! -f "$details_file" ]]; then
        log_error "Details file not found for ${domain}:${port}"
        return 1
    fi
    
    # Create history entry
    local history_file="${HISTORY_DIR}/${domain//\./_}_${port}_history.json"
    local timestamp=$(date -Iseconds)
    
    # Read current details
    local current_details
    current_details=$(cat "$details_file")
    
    # Check if history file exists
    if [[ -f "$history_file" ]]; then
        # Add new entry to history
        local new_entry=$(jq -n \
            --arg ts "$timestamp" \
            --argjson details "$current_details" \
            '{timestamp: $ts, certificate: $details}')
        
        jq --argjson entry "$new_entry" '.history += [$entry]' "$history_file" > "${history_file}.tmp"
        mv "${history_file}.tmp" "$history_file"
    else
        # Create new history file
        local new_entry=$(jq -n \
            --arg ts "$timestamp" \
            --argjson details "$current_details" \
            '{domain: "'$domain'", port: '$port', history: [{timestamp: $ts, certificate: $details}]}')
        
        echo "$new_entry" > "$history_file"
    fi
    
    # Also backup the PEM certificate
    local pem_file="${DATA_DIR}/${domain//\./_}_${port}.pem"
    if [[ -f "$pem_file" ]]; then
        cp "$pem_file" "${DATA_DIR}/certs/${domain//\./_}_${port}_${TIMESTAMP}.pem"
    fi
    
    log_info "Certificate stored for ${domain}:${port}"
}

###############################################################################
# Show certificate history
###############################################################################

show_history() {
    local domain="$1"
    local port="${2:-443}"
    local history_file="${HISTORY_DIR}/${domain//\./_}_${port}_history.json"
    
    if [[ ! -f "$history_file" ]]; then
        echo "No history found for ${domain}:${port}"
        return 1
    fi
    
    echo -e "${BLUE}Certificate History for ${domain}:${port}${NC}"
    echo -e "${BLUE}========================================${NC}"
    
    jq -r '.history[] | "\(.timestamp) - Days until expiry: \(.certificate.days_until_expiry) - Status: \(.certificate.status)"' "$history_file"
}

###############################################################################
# Track certificate changes
###############################################################################

track_changes() {
    local domain="$1"
    local port="${2:-443}"
    local history_file="${HISTORY_DIR}/${domain//\./_}_${port}_history.json"
    
    if [[ ! -f "$history_file" ]]; then
        log_error "No history found for ${domain}:${port}"
        return 1
    fi
    
    local entry_count=$(jq '.history | length' "$history_file")
    
    if [[ $entry_count -lt 2 ]]; then
        echo "Not enough history data to track changes (need at least 2 entries)"
        return 0
    fi
    
    echo -e "${BLUE}Certificate Change Tracking for ${domain}:${port}${NC}"
    echo -e "${BLUE}========================================${NC}"
    
    # Get latest and previous entry
    local latest=$(jq -r '.history[-1].certificate' "$history_file")
    local previous=$(jq -r '.history[-2].certificate' "$history_file")
    
    echo "Latest Check:"
    echo "  Date: $(jq -r '.history[-1].timestamp' "$history_file")"
    echo "  Days until expiry: $(jq -r '.history[-1].certificate.days_until_expiry' "$history_file")"
    echo "  Subject: $(jq -r '.history[-1].certificate.subject' "$history_file")"
    echo ""
    echo "Previous Check:"
    echo "  Date: $(jq -r '.history[-2].timestamp' "$history_file")"
    echo "  Days until expiry: $(jq -r '.history[-2].certificate.days_until_expiry' "$history_file")"
    
    # Compare subjects (certificate renewal detection)
    local latest_subject=$(jq -r '.history[-1].certificate.subject' "$history_file")
    local previous_subject=$(jq -r '.history[-2].certificate.subject' "$history_file")
    
    if [[ "$latest_subject" != "$previous_subject" ]]; then
        echo -e "${GREEN}✓ Certificate has been renewed!${NC}"
        echo "  Old subject: $previous_subject"
        echo "  New subject: $latest_subject"
    fi
}

###############################################################################
# Show all tracked certificates
###############################################################################

list_all_certificates() {
    echo -e "${BLUE}All Tracked Certificates${NC}"
    echo -e "${BLUE}=========================${NC}"
    
    for history_file in "$HISTORY_DIR"/*.json; do
        [[ -e "$history_file" ]] || continue
        
        local domain=$(jq -r '.domain' "$history_file")
        local port=$(jq -r '.port' "$history_file")
        local latest_status=$(jq -r '.history[-1].certificate.status' "$history_file")
        local latest_days=$(jq -r '.history[-1].certificate.days_until_expiry' "$history_file")
        local latest_check=$(jq -r '.history[-1].timestamp' "$history_file")
        
        local color="$GREEN"
        if [[ "$latest_status" == "WARNING" ]]; then
            color="$YELLOW"
        elif [[ "$latest_status" == "CRITICAL" || "$latest_status" == "EXPIRED" ]]; then
            color="$RED"
        fi
        
        echo -e "${color}•${NC} ${domain}:${port}"
        echo "  Status: ${color}${latest_status}${NC}"
        echo "  Days until expiry: $latest_days"
        echo "  Last checked: $latest_check"
        echo ""
    done
}

###############################################################################
# Export certificates
###############################################################################

export_certificates() {
    local output_format="$1"
    local output_file="${2:-certificates_export}"
    
    case "$output_format" in
        json)
            # Export all certificate data as JSON
            jq -n '{certificates: [inputs]}' "$HISTORY_DIR"/*.json > "${output_file}.json"
            echo "Exported to ${output_file}.json"
            ;;
        csv)
            # Export summary as CSV
            echo "Domain,Port,Status,Days Until Expiry,Subject,Issuer,Last Checked" > "${output_file}.csv"
            for history_file in "$HISTORY_DIR"/*.json; do
                [[ -e "$history_file" ]] || continue
                jq -r --arg domain $(jq -r '.domain' "$history_file") \
                     --arg port $(jq -r '.port' "$history_file") \
                     '$domain,$port,(.history[-1].certificate.status),(.history[-1].certificate.days_until_expiry),(.history[-1].certificate.subject),(.history[-1].certificate.issuer),(.history[-1].timestamp)' \
                     "$history_file" >> "${output_file}.csv"
            done
            echo "Exported to ${output_file}.csv"
            ;;
        pem)
            # Export all PEM certificates
            mkdir -p "${output_file}_certs"
            cp "$DATA_DIR"/certs/*.pem "${output_file}_certs/" 2>/dev/null
            echo "Exported PEM certificates to ${output_file}_certs/"
            ;;
        *)
            echo "Unknown export format: $output_format"
            echo "Supported formats: json, csv, pem"
            return 1
            ;;
    esac
}

###############################################################################
# Clean old history
###############################################################################

clean_old_history() {
    local days="${1:-90}"
    
    log_info "Cleaning history entries older than ${days} days"
    
    for history_file in "$HISTORY_DIR"/*.json; do
        [[ -e "$history_file" ]] || continue
        
        # Remove entries older than specified days
        jq --arg days "$days" '
            .history = .history | 
            map(select(.timestamp | 
                (now - (fromisoformat | strftime("%Y-%m-%dT%H:%M:%S"))) < (($days | tonumber) * 86400)
            ))
        ' "$history_file" > "${history_file}.tmp"
        mv "${history_file}.tmp" "$history_file"
    done
    
    # Clean old PEM files (keep last 10)
    for cert_file in "$DATA_DIR"/certs/*.pem; do
        [[ -e "$cert_file" ]] || continue
        ls -t "$DATA_DIR"/certs/ | tail -n +11 | while read -r file; do
            rm -f "$DATA_DIR/certs/$file"
        done
    done
    
    log_info "Old history cleaned"
}

###############################################################################
# Generate certificate report
###############################################################################

generate_report() {
    local report_file="${LOG_DIR}/certificate_report_${TIMESTAMP}.txt"
    
    {
        echo "========================================="
        echo "Certificate Status Report"
        echo "Generated: $(date)"
        echo "========================================="
        echo ""
        
        # Summary
        local total=0
        local ok=0
        local warning=0
        local critical=0
        local expired=0
        
        for history_file in "$HISTORY_DIR"/*.json; do
            [[ -e "$history_file" ]] || continue
            ((total++))
            local status=$(jq -r '.history[-1].certificate.status' "$history_file")
            case "$status" in
                OK) ((ok++)) ;;
                WARNING) ((warning++)) ;;
                CRITICAL) ((critical++)) ;;
                EXPIRED) ((expired++)) ;;
            esac
        done
        
        echo "SUMMARY"
        echo "-------"
        echo "Total certificates tracked: $total"
        echo "OK: $ok"
        echo "Warning: $warning"
        echo "Critical: $critical"
        echo "Expired: $expired"
        echo ""
        
        # Detailed listing
        echo "DETAILED STATUS"
        echo "---------------"
        for history_file in "$HISTORY_DIR"/*.json; do
            [[ -e "$history_file" ]] || continue
            
            local domain=$(jq -r '.domain' "$history_file")
            local port=$(jq -r '.port' "$history_file")
            local status=$(jq -r '.history[-1].certificate.status' "$history_file")
            local days=$(jq -r '.history[-1].certificate.days_until_expiry' "$history_file")
            local subject=$(jq -r '.history[-1].certificate.subject' "$history_file")
            local issuer=$(jq -r '.history[-1].certificate.issuer' "$history_file")
            local expiry=$(jq -r '.history[-1].certificate.not_after' "$history_file")
            
            echo ""
            echo "Domain: ${domain}:${port}"
            echo "  Status: $status"
            echo "  Days until expiry: $days"
            echo "  Expires: $expiry"
            echo "  Subject: $subject"
            echo "  Issuer: $issuer"
        done
        
        echo ""
        echo "========================================="
        echo "End of Report"
        echo "========================================="
        
    } > "$report_file"
    
    echo "Report generated: $report_file"
    cat "$report_file"
}

###############################################################################
# Main function
###############################################################################

main() {
    local command="${1:-status}"
    
    init_storage
    
    case "$command" in
        store)
            # Store current certificates
            if [[ -z "$2" ]]; then
                # Store all certificates from details files
                for details_file in "$DATA_DIR"/*_details.json; do
                    [[ -e "$details_file" ]] || continue
                    local domain=$(jq -r '.domain' "$details_file")
                    local port=$(jq -r '.port' "$details_file")
                    store_certificate "$domain" "$port"
                done
            else
                store_certificate "$2" "${3:-443}"
            fi
            ;;
        history)
            show_history "$2" "${3:-443}"
            ;;
        track)
            track_changes "$2" "${3:-443}"
            ;;
        list)
            list_all_certificates
            ;;
        export)
            export_certificates "$2" "$3"
            ;;
        clean)
            clean_old_history "$2"
            ;;
        report)
            generate_report
            ;;
        *)
            echo "Certificate Storage and Tracking"
            echo "==============================="
            echo ""
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  store [domain] [port]  - Store certificate(s) in history"
            echo "  history <domain> [port] - Show certificate history"
            echo "  track <domain> [port]   - Track certificate changes"
            echo "  list                    - List all tracked certificates"
            echo "  export <format> [file]  - Export certificates (json|csv|pem)"
            echo "  clean [days]            - Clean old history (default: 90 days)"
            echo "  report                  - Generate status report"
            echo ""
            ;;
    esac
}

main "$@"

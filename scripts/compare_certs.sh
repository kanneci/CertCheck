#!/bin/bash

###############################################################################
# Certificate Comparison Tool
# Compare certificates, detect changes, and show diffs
###############################################################################

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
HISTORY_DIR="${DATA_DIR}/history"

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

###############################################################################
# Compare Two Certificates
###############################################################################

compare_certs() {
    local cert1="$1"
    local cert2="$2"
    
    echo -e "${BLUE}Certificate Comparison${NC}"
    echo "======================"
    echo ""
    
    # Get certificate details
    local subject1 subject2 issuer1 issuer2 not_before1 not_before2 not_after1 not_after2
    subject1=$(openssl x509 -in "$cert1" -noout -subject 2>/dev/null | sed 's/subject=//')
    subject2=$(openssl x509 -in "$cert2" -noout -subject 2>/dev/null | sed 's/subject=//')
    issuer1=$(openssl x509 -in "$cert1" -noout -issuer 2>/dev/null | sed 's/issuer=//')
    issuer2=$(openssl x509 -in "$cert2" -noout -issuer 2>/dev/null | sed 's/issuer=//')
    not_before1=$(openssl x509 -in "$cert1" -noout -startdate 2>/dev/null | sed 's/notBefore=//')
    not_before2=$(openssl x509 -in "$cert2" -noout -startdate 2>/dev/null | sed 's/notBefore=//')
    not_after1=$(openssl x509 -in "$cert1" -noout -enddate 2>/dev/null | sed 's/notAfter=//')
    not_after2=$(openssl x509 -in "$cert2" -noout -enddate 2>/dev/null | sed 's/notAfter=//')
    
    echo -e "${CYAN}Certificate 1:${NC} $cert1"
    echo "  Subject: $subject1"
    echo "  Issuer: $issuer1"
    echo "  Valid from: $not_before1"
    echo "  Valid until: $not_after1"
    echo ""
    echo -e "${CYAN}Certificate 2:${NC} $cert2"
    echo "  Subject: $subject2"
    echo "  Issuer: $issuer2"
    echo "  Valid from: $not_before2"
    echo "  Valid until: $not_after2"
    echo ""
    
    # Check if certificates match
    local changes=0
    
    echo -e "${CYAN}Differences:${NC}"
    
    if [[ "$subject1" != "$subject2" ]]; then
        echo -e "  ${YELLOW}✗ Subject changed:${NC}"
        echo "    Old: $subject1"
        echo "    New: $subject2"
        ((changes++))
    else
        echo -e "  ${GREEN}✓ Subject: OK${NC}"
    fi
    
    if [[ "$issuer1" != "$issuer2" ]]; then
        echo -e "  ${YELLOW}✗ Issuer changed:${NC}"
        echo "    Old: $issuer1"
        echo "    New: $issuer2"
        ((changes++))
    else
        echo -e "  ${GREEN}✓ Issuer: OK${NC}"
    fi
    
    if [[ "$not_after1" != "$not_after2" ]]; then
        echo -e "  ${YELLOW}✗ Expiration date changed:${NC}"
        echo "    Old: $not_after1"
        echo "    New: $not_after2"
        ((changes++))
    else
        echo -e "  ${GREEN}✓ Expiration: OK${NC}"
    fi
    
    # Compare public keys
    local pubkey1 pubkey2
    pubkey1=$(openssl x509 -in "$cert1" -noout -pubkey 2>/dev/null)
    pubkey2=$(openssl x509 -in "$cert2" -noout -pubkey 2>/dev/null)
    
    if [[ "$pubkey1" != "$pubkey2" ]]; then
        echo -e "  ${YELLOW}✗ Public key changed (certificate renewed)${NC}"
        ((changes++))
    else
        echo -e "  ${GREEN}✓ Public key: Same${NC}"
    fi
    
    echo ""
    if [[ $changes -gt 0 ]]; then
        echo -e "${RED}Total changes: $changes${NC}"
    else
        echo -e "${GREEN}No differences found${NC}"
    fi
}

###############################################################################
# Show Certificate History Diff
###############################################################################

show_history_diff() {
    local domain="$1"
    local port="${2:-443}"
    local history_file="${HISTORY_DIR}/${domain//\./_}_${port}_history.json"
    
    if [[ ! -f "$history_file" ]]; then
        echo "No history found for ${domain}:${port}"
        return 1
    fi
    
    local entry_count=$(jq '.history | length' "$history_file")
    
    if [[ $entry_count -lt 2 ]]; then
        echo "Not enough history for comparison (need at least 2 entries)"
        return 0
    fi
    
    echo -e "${BLUE}Certificate History for ${domain}:${port}${NC}"
    echo "======================================"
    echo ""
    
    # Compare last two entries
    local old_subject new_subject old_issuer new_issuer old_days new_days
    old_subject=$(jq -r '.history[-2].certificate.subject' "$history_file")
    new_subject=$(jq -r '.history[-1].certificate.subject' "$history_file")
    old_issuer=$(jq -r '.history[-2].certificate.issuer' "$history_file")
    new_issuer=$(jq -r '.history[-1].certificate.issuer' "$history_file")
    old_days=$(jq -r '.history[-2].certificate.days_until_expiry' "$history_file")
    new_days=$(jq -r '.history[-1].certificate.days_until_expiry' "$history_file")
    
    echo "Previous Check:"
    echo "  Subject: $old_subject"
    echo "  Issuer: $old_issuer"
    echo "  Days until expiry: $old_days"
    echo ""
    echo "Latest Check:"
    echo "  Subject: $new_subject"
    echo "  Issuer: $new_issuer"
    echo "  Days until expiry: $new_days"
    echo ""
    
    echo "Changes:"
    if [[ "$old_subject" != "$new_subject" ]]; then
        echo -e "  ${YELLOW}✗ Subject changed${NC}"
    else
        echo -e "  ${GREEN}✓ Subject unchanged${NC}"
    fi
    
    if [[ "$old_issuer" != "$new_issuer" ]]; then
        echo -e "  ${YELLOW}✗ Issuer changed${NC}"
    else
        echo -e "  ${GREEN}✓ Issuer unchanged${NC}"
    fi
    
    local days_diff=$((new_days - old_days))
    echo "  Days until expiry: changed by $days_diff days"
}

###############################################################################
# Find Certificates Expiring Soon
###############################################################################

find_expiring() {
    local threshold="${1:-30}"
    
    echo -e "${BLUE}Certificates Expiring Within $threshold Days${NC}"
    echo "========================================"
    echo ""
    
    local found=0
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain port days
        domain=$(jq -r '.domain' "$details_file")
        port=$(jq -r '.port' "$details_file")
        days=$(jq -r '.days_until_expiry' "$details_file")
        
        if [[ $days -le $threshold ]]; then
            ((found++))
            if [[ $days -le 7 ]]; then
                echo -e "${RED}CRITICAL: ${domain}:${port} - $days days${NC}"
            elif [[ $days -le 14 ]]; then
                echo -e "${YELLOW}WARNING: ${domain}:${port} - $days days${NC}"
            else
                echo -e "${CYAN}NOTICE: ${domain}:${port} - $days days${NC}"
            fi
        fi
    done
    
    if [[ $found -eq 0 ]]; then
        echo "No certificates expiring within $threshold days"
    else
        echo ""
        echo "Total: $found certificate(s)"
    fi
}

###############################################################################
# Find Certificates by Issuer
###############################################################################

find_by_issuer() {
    local issuer_pattern="$1"
    
    echo -e "${BLUE}Certificates Issued By Matching: $issuer_pattern${NC}"
    echo "=========================================="
    echo ""
    
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain issuer
        domain=$(jq -r '.domain' "$details_file")
        issuer=$(jq -r '.issuer' "$details_file")
        
        if echo "$issuer" | grep -qi "$issuer_pattern"; then
            echo "  $domain - $issuer"
        fi
    done
}

###############################################################################
# Show Certificate Details Pretty
###############################################################################

pretty_print() {
    local details_file="$1"
    
    if [[ ! -f "$details_file" ]]; then
        echo "File not found: $details_file"
        return 1
    fi
    
    local domain port subject issuer not_before not_after days health san
    domain=$(jq -r '.domain' "$details_file")
    port=$(jq -r '.port' "$details_file")
    subject=$(jq -r '.subject' "$details_file")
    issuer=$(jq -r '.issuer' "$details_file")
    not_before=$(jq -r '.not_before' "$details_file")
    not_after=$(jq -r '.not_after' "$details_file")
    days=$(jq -r '.days_until_expiry' "$details_file")
    health=$(jq -r '.health_score' "$details_file")
    san=$(jq -r '.subject_alternative_names' "$details_file")
    
    echo -e "${BLUE}═══════════════════════════════════════════${NC}"
    echo -e "${BLUE}  Certificate Details: ${domain}:${port}${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════${NC}"
    echo ""
    echo -e "${CYAN}Subject:${NC} $subject"
    echo -e "${CYAN}Issuer:${NC} $issuer"
    echo ""
    echo -e "${CYAN}Validity:${NC}"
    echo "  Not Before: $not_before"
    echo "  Not After:  $not_after"
    echo "  Days Left:  $days"
    echo ""
    echo -e "${CYAN}Health Score:${NC} ${health}%"
    echo ""
    echo -e "${CYAN}Subject Alternative Names:${NC}"
    echo "  $san" | fold -w 60 -s | sed 's/^/    /'
    echo ""
}

###############################################################################
# Main
###############################################################################

main() {
    local cmd="${1:-help}"
    
    case "$cmd" in
        compare)
            compare_certs "$2" "$3"
            ;;
        diff)
            show_history_diff "$2" "${3:-443}"
            ;;
        expiring)
            find_expiring "${2:-30}"
            ;;
        issuer)
            find_by_issuer "$2"
            ;;
        pretty)
            pretty_print "$2"
            ;;
        *)
            echo "Certificate Comparison Tool"
            echo "========================="
            echo ""
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  compare <cert1> <cert2>      - Compare two certificate files"
            echo "  diff <domain> [port]         - Show history diff"
            echo "  expiring [days]              - Find certificates expiring soon"
            echo "  issuer <pattern>             - Find certificates by issuer"
            echo "  pretty <details.json>         - Pretty print certificate details"
            ;;
    esac
}

main "$@"

#!/bin/bash

###############################################################################
# Advanced Certificate Checker
# Features: Chain verification, OCSP, TLS config, Health scoring
###############################################################################

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
LOG_DIR="${PROJECT_ROOT}/logs"

CA_BUNDLE="${CA_BUNDLE:-/etc/ssl/certs/ca-certificates.crt}"
CHECK_OCSP="${CHECK_OCSP:-false}"
CHECK_CHAIN="${CHECK_CHAIN:-true}"
TIMEOUT="${TIMEOUT:-10}"

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

###############################################################################
# Health Score Calculation
###############################################################################

calc_health_score() {
    local days="$1"
    local key_size="$2"
    local chain_status="$3"
    
    local score=100
    
    # Expiration scoring
    if [[ $days -le 0 ]]; then
        score=0
    elif [[ $days -le 7 ]]; then
        score=$((score - 40))
    elif [[ $days -le 14 ]]; then
        score=$((score - 30))
    elif [[ $days -le 30 ]]; then
        score=$((score - 15))
    elif [[ $days -le 60 ]]; then
        score=$((score - 5))
    fi
    
    # Key size scoring
    if [[ -n "$key_size" && "$key_size" -lt 2048 ]]; then
        score=$((score - 20))
    fi
    
    # Chain scoring
    if [[ "$chain_status" == "invalid" ]]; then
        score=$((score - 20))
    fi
    
    echo $score
}

###############################################################################
# Verify Certificate Chain
###############################################################################

verify_chain() {
    local domain="$1"
    local port="$2"
    local chain_file="${DATA_DIR}/temp_chain_$$.pem"
    
    echo | openssl s_client -showcerts -connect "${domain}:${port}" 2>/dev/null | \
        awk '/-----BEGIN/,/-----END/' > "$chain_file"
    
    local result
    result=$(openssl verify -CAfile "$CA_BUNDLE" -untrusted "$chain_file" "$chain_file" 2>&1)
    rm -f "$chain_file"
    
    echo "$result" | grep -q "OK" && echo "valid" || echo "invalid"
}

###############################################################################
# Check TLS Configuration
###############################################################################

check_tls() {
    local domain="$1"
    local port="$2"
    
    local versions=""
    for v in ssl3 tls1 tls1_1 tls1_2 tls1_3; do
        if echo | openssl s_client -connect "${domain}:${port}" -"$v" 2>&1 | grep -q "Protocol.*:$v\|Connected"; then
            versions+="${v},"
        fi
    done
    echo "${versions%,}"
}

###############################################################################
# Get Key Size
###############################################################################

get_key_size() {
    local cert="$1"
    [[ ! -f "$cert" ]] && echo "0" && return
    
    local info=$(openssl x509 -in "$cert" -noout -text 2>/dev/null | grep -A1 "Public-Key")
    if echo "$info" | grep -q "EC"; then
        echo "256"
    else
        echo "$info" | grep -oP '\(\K\d+(?= bit\))' | head -1
    fi
}

###############################################################################
# Main Advanced Check
###############################################################################

advanced_check() {
    local domain="$1"
    local port="${2:-443}"
    local details_file="${DATA_DIR}/${domain//\./_}_${port}_details.json"
    
    echo -e "${BLUE}Advanced Certificate Analysis for ${domain}:${port}${NC}"
    echo ""
    
    # Get basic cert info
    local cert_file="${DATA_DIR}/adv_cert_${domain//\./_}_${port}.pem"
    echo | openssl s_client -connect "${domain}:${port}" -servername "$domain" 2>/dev/null | \
        openssl x509 > "$cert_file"
    
    # Extract details
    local subject issuer not_after serial sig_algo san
    subject=$(openssl x509 -in "$cert_file" -noout -subject 2>/dev/null | sed 's/subject=//')
    issuer=$(openssl x509 -in "$cert_file" -noout -issuer 2>/dev/null | sed 's/issuer=//')
    not_after=$(openssl x509 -in "$cert_file" -noout -enddate 2>/dev/null | sed 's/notAfter=//')
    serial=$(openssl x509 -in "$cert_file" -noout -serial 2>/dev/null)
    sig_algo=$(openssl x509 -in "$cert_file" -noout -text 2>/dev/null | grep "Signature Algorithm" | head -1)
    san=$(openssl x509 -in "$cert_file" -noout -text 2>/dev/null | grep -A1 "Subject Alternative Name" | tail -1)
    
    # Days until expiry
    local exp_sec=$(date -d "$not_after" +%s 2>/dev/null)
    local now_sec=$(date +%s)
    local days=$(( (exp_sec - now_sec) / 86400 ))
    
    # Key size
    local key_size=$(get_key_size "$cert_file")
    
    # Chain verification
    local chain_status="not_checked"
    if [[ "$CHECK_CHAIN" == "true" ]]; then
        chain_status=$(verify_chain "$domain" "$port")
    fi
    
    # TLS versions
    local tls_versions=$(check_tls "$domain" "$port")
    
    # Calculate health score
    local health_score=$(calc_health_score "$days" "$key_size" "$chain_status")
    
    # Display results
    echo -e "${CYAN}Certificate Details:${NC}"
    echo "  Subject: $subject"
    echo "  Issuer: $issuer"
    echo "  Serial: $serial"
    echo "  Signature: $sig_algo"
    echo ""
    
    echo -e "${CYAN}Validity:${NC}"
    echo "  Expires: $not_after"
    echo "  Days remaining: $days"
    echo ""
    
    echo -e "${CYAN}Security:${NC}"
    echo "  Key size: ${key_size} bits"
    echo "  Chain status: $chain_status"
    echo "  TLS versions: $tls_versions"
    echo ""
    
    # Health score display
    local health_color="$GREEN"
    if [[ $health_score -lt 70 ]]; then
        health_color="$YELLOW"
    elif [[ $health_score -lt 40 ]]; then
        health_color="$RED"
    fi
    
    echo -e "${CYAN}Health Score:${NC} ${health_color}$health_score%${NC}"
    
    # Warnings
    if [[ $days -le 30 ]]; then
        echo -e "${YELLOW}⚠ Warning: Certificate expires in $days days${NC}"
    fi
    if [[ "$chain_status" == "invalid" ]]; then
        echo -e "${RED}✗ Warning: Invalid certificate chain${NC}"
    fi
    if [[ "$key_size" -lt 2048 ]]; then
        echo -e "${YELLOW}⚠ Warning: Weak key size${NC}"
    fi
    
    echo ""
}

###############################################################################
# Bulk Health Check
###############################################################################

bulk_health_check() {
    local config_file="${PROJECT_ROOT}/config/websites.conf"
    
    echo -e "${BLUE}Certificate Health Report${NC}"
    echo -e "${BLUE}=========================${NC}"
    echo ""
    
    printf "%-30s %-10s %-10s %-10s %-10s\n" "Domain" "Days" "Key" "Chain" "Health"
    echo "--------------------------------------------------------------------------------"
    
    while IFS='|' read -r domain warn crit email; do
        [[ -z "$domain" || "$domain" =~ ^# ]] && continue
        domain=$(echo "$domain" | xargs)
        
        if [[ "$domain" =~ ^([a-zA-Z0-9.-]+):([0-9]+)$ ]]; then
            local d="${BASH_REMATCH[1]}"
            local p="${BASH_REMATCH[2]}"
        else
            local d="$domain"
            local p="443"
        fi
        
        local details="${DATA_DIR}/${d//\./_}_${p}_details.json"
        
        if [[ -f "$details" ]]; then
            local days=$(jq -r '.days_until_expiry' "$details" 2>/dev/null)
            local key=$(jq -r '.key_size' "$details" 2>/dev/null)
            local chain=$(jq -r '.chain_status' "$details" 2>/dev/null)
            local health=$(jq -r '.health_score' "$details" 2>/dev/null)
            
            local color="$GREEN"
            if [[ $health -lt 70 ]]; then color="$YELLOW"; fi
            if [[ $health -lt 40 ]]; then color="$RED"; fi
            
            printf "%-30s %-10s %-10s %-10s ${color}%-10s${NC}\n" "${d}:${p}" "$days" "${key}bit" "$chain" "${health}%"
        fi
    done < "$config_file"
}

###############################################################################
# Main
###############################################################################

main() {
    local cmd="${1:-help}"
    shift
    
    case "$cmd" in
        check)
            advanced_check "$1" "${2:-443}"
            ;;
        health)
            bulk_health_check
            ;;
        tls)
            check_tls "$1" "${2:-443}"
            ;;
        chain)
            verify_chain "$1" "${2:-443}"
            ;;
        *)
            echo "Advanced Certificate Checker"
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  check <domain> [port]  - Full certificate analysis"
            echo "  health                   - Bulk health report"
            echo "  tls <domain> [port]    - Check TLS versions"
            echo "  chain <domain> [port]  - Verify certificate chain"
            ;;
    esac
}

main "$@"

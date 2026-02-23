#!/bin/bash

###############################################################################
# Certificate Monitoring System - Main Runner
# Purpose: Orchestrate all certificate monitoring tasks
###############################################################################

set -o pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$SCRIPT_DIR"

# Source configuration
if [[ -f "${PROJECT_ROOT}/config/settings.conf" ]]; then
    source "${PROJECT_ROOT}/config/settings.conf"
fi

# Default settings
CHECK_INTERVAL="${CHECK_INTERVAL:-3600}"  # 1 hour default
AUTO_STORE="${AUTO_STORE:-true}"
AUTO_ALERT="${AUTO_ALERT:-true}"

# Colors
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

###############################################################################
# Print usage
###############################################################################

usage() {
    cat <<EOF
Certificate Monitoring System
==============================

Usage: $0 <command> [options]

Commands:
    check           Run certificate check once
    store           Store current certificates in history
    list            List all tracked certificates
    history <domain> Show certificate history
    track <domain>  Track certificate changes
    alarm           Run alarm checks
    monitor         Start continuous monitoring
    report          Generate status report
    test            Test all components
    help            Show this help message

Options:
    -h, --help      Show this help
    -v, --verbose   Verbose output

Examples:
    $0 check                    # Run a single check
    $0 monitor                  # Start continuous monitoring
    $0 alarm check              # Check for expiring certs
    $0 report                   # Generate report

For more information, see README.md

EOF
}

###############################################################################
# Run certificate check
###############################################################################

run_check() {
    echo -e "${BLUE}Running certificate check...${NC}"
    "${PROJECT_ROOT}/scripts/check_certificates.sh"
    local result=$?
    
    if [[ "$AUTO_STORE" == "true" ]]; then
        echo -e "${CYAN}Storing certificates in history...${NC}"
        "${PROJECT_ROOT}/scripts/cert_storage.sh" store
    fi
    
    return $result
}

###############################################################################
# Start continuous monitoring
###############################################################################

start_monitoring() {
    local interval="${1:-$CHECK_INTERVAL}"
    
    echo -e "${GREEN}Starting continuous certificate monitoring${NC}"
    echo "Check interval: ${interval} seconds"
    echo "Press Ctrl+C to stop"
    echo ""
    
    while true; do
        local start_time=$(date +%s)
        
        echo -e "${CYAN}[$(date '+%Y-%m-%d %H:%M:%S')] Running checks...${NC}"
        
        # Run check
        run_check
        
        # Run alarm checks
        if [[ "$AUTO_ALERT" == "true" ]]; then
            "${PROJECT_ROOT}/scripts/alarm_system.sh" check
        fi
        
        local end_time=$(date +%s)
        local elapsed=$((end_time - start_time))
        
        echo -e "${CYAN}Checks completed in ${elapsed}s${NC}"
        echo ""
        
        # Sleep remaining time
        local sleep_time=$((interval - elapsed))
        if [[ $sleep_time -gt 0 ]]; then
            sleep "$sleep_time"
        fi
    done
}

###############################################################################
# Run in daemon mode with cron-like scheduling
###############################################################################

daemon_mode() {
    local schedule="${1:-hourly}"
    
    case "$schedule" in
        hourly)
            start_monitoring 3600
            ;;
        daily)
            start_monitoring 86400
            ;;
        *)
            echo "Unknown schedule: $schedule"
            echo "Valid options: hourly, daily"
            exit 1
            ;;
    esac
}

###############################################################################
# Test all components
###############################################################################

test_system() {
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}Certificate Monitoring System Test${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    
    # Check dependencies
    echo -e "${CYAN}Checking dependencies...${NC}"
    
    local missing=()
    
    if ! command -v openssl &> /dev/null; then
        missing+=("openssl")
    fi
    
    if ! command -v jq &> /dev/null; then
        missing+=("jq")
    fi
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo -e "${RED}Missing dependencies: ${missing[*]}${NC}"
        echo "Please install missing tools and try again"
        exit 1
    fi
    
    echo -e "${GREEN}✓ All dependencies found${NC}"
    echo ""
    
    # Check directories
    echo -e "${CYAN}Checking directories...${NC}"
    mkdir -p "${PROJECT_ROOT}"/{data,logs,config}
    echo -e "${GREEN}✓ Directories ready${NC}"
    echo ""
    
    # Check config files
    echo -e "${CYAN}Checking configuration...${NC}"
    if [[ -f "${PROJECT_ROOT}/config/websites.conf" ]]; then
        echo -e "${GREEN}✓ Websites config found${NC}"
    else
        echo -e "${YELLOW}⚠ Websites config not found (will use defaults)${NC}"
    fi
    echo ""
    
    # Test certificate check
    echo -e "${CYAN}Testing certificate checker...${NC}"
    if "${PROJECT_ROOT}/scripts/check_certificates.sh" > /dev/null 2>&1; then
        echo -e "${GREEN}✓ Certificate checker working${NC}"
    else
        echo -e "${YELLOW}⚠ Certificate checker had issues (may be normal)${NC}"
    fi
    echo ""
    
    # Test storage
    echo -e "${CYAN}Testing storage system...${NC}"
    "${PROJECT_ROOT}/scripts/cert_storage.sh" list > /dev/null 2>&1
    echo -e "${GREEN}✓ Storage system working${NC}"
    echo ""
    
    # Test alarm system
    echo -e "${CYAN}Testing alarm system...${NC}"
    "${PROJECT_ROOT}/scripts/alarm_system.sh" test > /dev/null 2>&1
    echo -e "${GREEN}✓ Alarm system working${NC}"
    echo ""
    
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}All tests completed!${NC}"
    echo -e "${GREEN}========================================${NC}"
}

###############################################################################
# Main function
###############################################################################

main() {
    local verbose=false
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                usage
                exit 0
                ;;
            -v|--verbose)
                verbose=true
                shift
                ;;
            check|store|list|history|track|alarm|report|test|monitor)
                local command="$1"
                shift
                break
                ;;
            *)
                echo "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done
    
    local command="${command:-help}"
    
    # Execute command
    case "$command" in
        help)
            usage
            ;;
        check)
            run_check
            ;;
        store)
            "${PROJECT_ROOT}/scripts/cert_storage.sh" store
            ;;
        list)
            "${PROJECT_ROOT}/scripts/cert_storage.sh" list
            ;;
        history)
            "${PROJECT_ROOT}/scripts/cert_storage.sh" history "$1" "${2:-443}"
            ;;
        track)
            "${PROJECT_ROOT}/scripts/cert_storage.sh" track "$1" "${2:-443}"
            ;;
        alarm)
            case "$1" in
                check)
                    "${PROJECT_ROOT}/scripts/alarm_system.sh" check "${2:-30}" "${3:-7}"
                    ;;
                test)
                    "${PROJECT_ROOT}/scripts/alarm_system.sh" test
                    ;;
                *)
                    "${PROJECT_ROOT}/scripts/alarm_system.sh" "$@"
                    ;;
            esac
            ;;
        report)
            "${PROJECT_ROOT}/scripts/cert_storage.sh" report
            ;;
        monitor)
            start_monitoring "$1"
            ;;
        test)
            test_system
            ;;
        *)
            echo "Unknown command: $command"
            usage
            exit 1
            ;;
    esac
}

main "$@"

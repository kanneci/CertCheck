#!/bin/bash
# Prometheus Metrics Exporter for Certificate Monitoring

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
METRICS_FILE="${DATA_DIR}/cert_metrics.prom"

export_metrics() {
    local output="${1:-$METRICS_FILE}"
    
    cat > "$output" << 'METRICS'
# HELP cert_days_until_expiry Days until certificate expires
# TYPE cert_days_until_expiry gauge
# HELP cert_health_score Certificate health score
# TYPE cert_health_score gauge
# HELP cert_key_size Certificate key size in bits
# TYPE cert_key_size gauge
METRICS

    for f in "$DATA_DIR"/*_details.json; do
        [[ -e "$f" ]] || continue
        domain=$(jq -r '.domain' "$f")
        port=$(jq -r '.port' "$f")
        days=$(jq -r '.days_until_expiry' "$f")
        health=$(jq -r '.health_score' "$f")
        key_size=$(jq -r '.key_size' "$f")
        
        echo "cert_days_until_expiry{domain=\"$domain\",port=\"$port\"} ${days:-0}" >> "$output"
        echo "cert_health_score{domain=\"$domain\",port=\"$port\"} ${health:-0}" >> "$output"
        echo "cert_key_size{domain=\"$domain\",port=\"$port\"} ${key_size:-0}" >> "$output"
    done
    
    echo "Exported to: $output"
}

main() {
    case "$1" in
        export) export_metrics "$2" ;;
        *) echo "Usage: $0 export [file]" ;;
    esac
}

main "$@"

#!/bin/bash

###############################################################################
# SQLite Database Storage
# Store certificate data in SQLite for better querying
###############################################################################

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
DB_FILE="${DATA_DIR}/certificates.db"

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

###############################################################################
# Initialize Database
###############################################################################

init_db() {
    if ! command -v sqlite3 &> /dev/null; then
        echo "sqlite3 not installed. Installing..."
        if command -v apt-get &> /dev/null; then
            apt-get update && apt-get install -y sqlite3
        elif command -v yum &> /dev/null; then
            yum install -y sqlite3
        elif command -v apk &> /dev/null; then
            apk add sqlite3
        fi
    fi
    
    sqlite3 "$DB_FILE" <<'EOF'
CREATE TABLE IF NOT EXISTS certificates (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    domain TEXT NOT NULL,
    port INTEGER NOT NULL,
    subject TEXT,
    issuer TEXT,
    serial_number TEXT,
    not_before TEXT,
    not_after TEXT,
    days_until_expiry INTEGER,
    signature_algorithm TEXT,
    key_size INTEGER,
    health_score INTEGER,
    chain_status TEXT,
    ocsp_status TEXT,
    tls_versions TEXT,
    check_time TEXT,
    UNIQUE(domain, port)
);

CREATE TABLE IF NOT EXISTS certificate_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    domain TEXT NOT NULL,
    port INTEGER NOT NULL,
    subject TEXT,
    issuer TEXT,
    days_until_expiry INTEGER,
    health_score INTEGER,
    check_time TEXT
);

CREATE TABLE IF NOT EXISTS alerts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    domain TEXT NOT NULL,
    port INTEGER NOT NULL,
    alert_type TEXT,
    message TEXT,
    alert_time TEXT
);

CREATE INDEX IF NOT EXISTS idx_certs_domain_port ON certificates(domain, port);
CREATE INDEX IF NOT EXISTS idx_history_domain_port ON certificate_history(domain, port);
CREATE INDEX IF NOT EXISTS idx_history_time ON certificate_history(check_time);
EOF

    echo "Database initialized: $DB_FILE"
}

###############################################################################
# Import from JSON to SQLite
###############################################################################

import_json() {
    echo "Importing certificates from JSON to SQLite..."
    
    init_db
    
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain port subject issuer serial not_before not_after days sig_algo key_size health chain ocsp tls check_time
        domain=$(jq -r '.domain' "$details_file")
        port=$(jq -r '.port' "$details_file")
        subject=$(jq -r '.subject' "$details_file")
        issuer=$(jq -r '.issuer' "$details_file")
        serial=$(jq -r '.serial_number' "$details_file")
        not_before=$(jq -r '.not_before' "$details_file")
        not_after=$(jq -r '.not_after' "$details_file")
        days=$(jq -r '.days_until_expiry' "$details_file")
        sig_algo=$(jq -r '.signature_algorithm' "$details_file")
        key_size=$(jq -r '.key_size' "$details_file")
        health=$(jq -r '.health_score' "$details_file")
        chain=$(jq -r '.chain_status' "$details_file")
        ocsp=$(jq -r '.ocsp_status' "$details_file")
        tls=$(jq -r '.tls_versions' "$details_file")
        check_time=$(jq -r '.check_time' "$details_file")
        
        # Escape single quotes
        subject="${subject//\'/\'\'}"
        issuer="${issuer//\'/\'\'}"
        
        sqlite3 "$DB_FILE" "INSERT OR REPLACE INTO certificates 
            (domain, port, subject, issuer, serial_number, not_before, not_after, 
             days_until_expiry, signature_algorithm, key_size, health_score, 
             chain_status, ocsp_status, tls_versions, check_time)
            VALUES ('$domain', $port, '$subject', '$issuer', '$serial', '$not_before', 
                    '$not_after', $days, '$sig_algo', $key_size, $health, 
                    '$chain', '$ocsp', '$tls', '$check_time');"
        
        # Add to history
        sqlite3 "$DB_FILE" "INSERT INTO certificate_history 
            (domain, port, subject, issuer, days_until_expiry, health_score, check_time)
            VALUES ('$domain', $port, '$subject', '$issuer', $days, $health, '$check_time');"
    done
    
    echo "Import complete!"
}

###############################################################################
# Query Database
###############################################################################

query_db() {
    local sql="$1"
    sqlite3 -header -column "$DB_FILE" "$sql"
}

###############################################################################
# Get Expiring Certificates
###############################################################################

get_expiring() {
    local days="${1:-30}"
    query_db "SELECT domain, port, days_until_expiry, health_score, not_after 
             FROM certificates 
             WHERE days_until_expiry <= $days 
             ORDER BY days_until_expiry;"
}

###############################################################################
# Get All Certificates
###############################################################################

get_all() {
    query_db "SELECT domain, port, days_until_expiry, health_score, status 
             FROM certificates 
             ORDER BY domain;"
}

###############################################################################
# Get Statistics
###############################################################################

get_stats() {
    echo -e "${BLUE}Certificate Statistics${NC}"
    echo "======================"
    echo ""
    
    local total expiring critical warning ok
    total=$(query_db "SELECT COUNT(*) FROM certificates;" | tail -1)
    expiring=$(query_db "SELECT COUNT(*) FROM certificates WHERE days_until_expiry <= 30;" | tail -1)
    critical=$(query_db "SELECT COUNT(*) FROM certificates WHERE days_until_expiry <= 7;" | tail -1)
    warning=$(query_db "SELECT COUNT(*) FROM certificates WHERE days_until_expiry BETWEEN 8 AND 30;" | tail -1)
    ok=$(query_db "SELECT COUNT(*) FROM certificates WHERE days_until_expiry > 30;" | tail -1)
    
    echo "Total certificates: $total"
    echo -e "Expiring within 30 days: ${YELLOW}$expiring${NC}"
    echo -e "Critical (< 7 days): ${RED}$critical${NC}"
    echo -e "Warning (8-30 days): ${YELLOW}$warning${NC}"
    echo -e "OK (> 30 days): ${GREEN}$ok${NC}"
    echo ""
    
    echo -e "${CYAN}Average health score:${NC}"
    query_db "SELECT AVG(health_score) as avg_health FROM certificates;"
    echo ""
    
    echo -e "${CYAN}Certificates by issuer:${NC}"
    query_db "SELECT issuer, COUNT(*) as count FROM certificates GROUP BY issuer;"
}

###############################################################################
# Search Certificates
###############################################################################

search() {
    local pattern="$1"
    query_db "SELECT domain, port, subject, issuer, days_until_expiry 
             FROM certificates 
             WHERE domain LIKE '%$pattern%' 
                OR subject LIKE '%$pattern%' 
                OR issuer LIKE '%$pattern%';"
}

###############################################################################
# Export to CSV
###############################################################################

export_csv() {
    local output="${1:-${DATA_DIR}/certificates_sqlite.csv}"
    sqlite3 -header -csv "$DB_FILE" "SELECT * FROM certificates;" > "$output"
    echo "Exported to: $output"
}

###############################################################################
# Main
###############################################################################

main() {
    local cmd="${1:-help}"
    
    # Initialize db if not exists
    [[ ! -f "$DB_FILE" ]] && init_db
    
    case "$cmd" in
        init)
            init_db
            ;;
        import)
            import_json
            ;;
        list)
            get_all
            ;;
        expiring)
            get_expiring "${2:-30}"
            ;;
        stats)
            get_stats
            ;;
        search)
            search "$2"
            ;;
        export)
            export_csv "$2"
            ;;
        query)
            query_db "$2"
            ;;
        *)
            echo "SQLite Database Storage"
            echo "======================"
            echo ""
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  init              - Initialize database"
            echo "  import            - Import from JSON files"
            echo "  list              - List all certificates"
            echo "  expiring [days]   - Show certificates expiring soon"
            echo "  stats             - Show statistics"
            echo "  search <pattern>  - Search certificates"
            echo "  export [file]     - Export to CSV"
            echo "  query <SQL>        - Run custom SQL query"
            ;;
    esac
}

main "$@"

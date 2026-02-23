#!/bin/bash

###############################################################################
# Calendar Exporter - iCal Format
# Export certificate expiry dates to calendar apps (Google Calendar, Outlook)
###############################################################################

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"
OUTPUT_DIR="${PROJECT_ROOT}/data"

###############################################################################
# Generate iCal file
###############################################################################

generate_ical() {
    local output_file="${1:-${OUTPUT_DIR}/certificates.ics}"
    local calendar_name="${2:-Certificate Expiry Calendar}"
    
    # Start iCal file
    cat > "$output_file" <<EOF
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//CertCheck//Certificate Monitor//EN
CALSCALE:GREGORIAN
METHOD:PUBLISH
X-WR-CALNAME:$calendar_name
X-WR-TIMEZONE:UTC
X-WR-CALDESC:SSL Certificate Expiry Dates
EOF
    
    # Add certificate expiry events
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain=$(jq -r '.domain' "$details_file")
        local port=$(jq -r '.port' "$details_file")
        local not_after=$(jq -r '.not_after' "$details_file")
        local subject=$(jq -r '.subject' "$details_file")
        
        # Convert date to iCal format
        local expiry_ical
        expiry_ical=$(date -d "$not_after" +"%Y%m%dT090000Z" 2>/dev/null)
        
        # Create event 30 days before expiry
        local reminder_ical
        reminder_ical=$(date -d "$not_after - 30 days" +"%Y%m%dT090000Z" 2>/dev/null)
        
        if [[ -n "$expiry_ical" ]]; then
            # Certificate expiry event
            cat >> "$output_file" <<EOF
BEGIN:VEVENT
UID:cert-${domain}-${port}@certcheck
DTSTAMP:$(date +"%Y%m%dT%H%M%SZ")
DTSTART;VALUE=DATE:$expiry_ical
DTEND;VALUE=DATE:$expiry_ical
SUMMARY:🔒 Certificate Expires: ${domain}:${port}
DESCRIPTION:SSL Certificate for ${domain}:${port} expires.\nSubject: ${subject}
STATUS:CONFIRMED
TRANSP:TRANSPARENT
BEGIN:VALARM
TRIGGER:-P30D
ACTION:DISPLAY
DESCRIPTION:Certificate ${domain}:${port} expires in 30 days!
END:VALARM
END:VEVENT
EOF
        fi
    done
    
    # End iCal file
    echo "END:VCALENDAR" >> "$output_file"
    
    echo "iCal calendar exported to: $output_file"
    echo ""
    echo "To import:"
    echo "  - Google Calendar: Settings > Import & export"
    echo "  - Outlook: File > Open & Export > Import/Export"
    echo "  - Apple Calendar: File > Import"
}

###############################################################################
# Generate CSV Report
###############################################################################

generate_csv() {
    local output_file="${1:-${OUTPUT_DIR}/certificates.csv}"
    
    echo "Domain,Port,Days Until Expiry,Expires,Subject,Issuer,Key Size,Health Score,Status" > "$output_file"
    
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain port days not_after subject issuer key_size health status
        domain=$(jq -r '.domain' "$details_file")
        port=$(jq -r '.port' "$details_file")
        days=$(jq -r '.days_until_expiry' "$details_file")
        not_after=$(jq -r '.not_after' "$details_file")
        subject=$(jq -r '.subject' "$details_file" | tr -d ',')
        issuer=$(jq -r '.issuer' "$details_file" | tr -d ',')
        key_size=$(jq -r '.key_size' "$details_file")
        health=$(jq -r '.health_score' "$details_file")
        status=$(jq -r '.status' "$details_file")
        
        echo "$domain,$port,$days,$not_after,$subject,$issuer,$key_size,$health,$status" >> "$output_file"
    done
    
    echo "CSV report exported to: $output_file"
}

###############################################################################
# Generate HTML Report
###############################################################################

generate_html() {
    local output_file="${1:-${OUTPUT_DIR}/certificates.html}"
    
    cat > "$output_file" <<'EOF'
<!DOCTYPE html>
<html>
<head>
    <title>SSL Certificate Report</title>
    <style>
        body { font-family: Arial, sans-serif; margin: 20px; background: #f5f5f5; }
        h1 { color: #333; }
        table { border-collapse: collapse; width: 100%; background: white; }
        th, td { border: 1px solid #ddd; padding: 12px; text-align: left; }
        th { background: #4CAF50; color: white; }
        tr:nth-child(even) { background: #f9f9f9; }
        .critical { color: red; font-weight: bold; }
        .warning { color: orange; font-weight: bold; }
        .ok { color: green; }
        .btn { background: #4CAF50; color: white; padding: 10px 20px; border: none; cursor: pointer; }
    </style>
</head>
<body>
    <h1>🔒 SSL Certificate Status Report</h1>
    <p>Generated: EOF

    echo "$(date '+%Y-%m-%d %H:%M:%S')" >> "$output_file"
    
    cat >> "$output_file" <<'EOF'</p>
    <table>
        <tr>
            <th>Domain</th>
            <th>Days Left</th>
            <th>Expires</th>
            <th>Subject</th>
            <th>Issuer</th>
            <th>Health</th>
            <th>Status</th>
        </tr>
EOF
    
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        local domain days not_after subject issuer health status
        domain=$(jq -r '.domain' "$details_file")
        days=$(jq -r '.days_until_expiry' "$details_file")
        not_after=$(jq -r '.not_after' "$details_file")
        subject=$(jq -r '.subject' "$details_file")
        issuer=$(jq -r '.issuer' "$details_file")
        health=$(jq -r '.health_score' "$details_file")
        status=$(jq -r '.status' "$details_file")
        
        # Determine CSS class
        local css_class="ok"
        if [[ $days -le 7 ]]; then
            css_class="critical"
        elif [[ $days -le 30 ]]; then
            css_class="warning"
        fi
        
        cat >> "$output_file" <<EOF
        <tr>
            <td><b>${domain}</b></td>
            <td class="$css_class">$days</td>
            <td>$not_after</td>
            <td>$subject</td>
            <td>$issuer</td>
            <td>${health}%</td>
            <td class="$css_class">$status</td>
        </tr>
EOF
    done
    
    cat >> "$output_file" <<'EOF'
    </table>
    <br>
    <button class="btn" onclick="window.print()">Print Report</button>
</body>
</html>
EOF
    
    echo "HTML report exported to: $output_file"
}

###############################################################################
# Generate JSON API
###############################################################################

generate_json_api() {
    local output_file="${1:-${OUTPUT_DIR}/certificates_api.json}"
    
    echo "{" > "$output_file"
    echo '  "generated": "'$(date -Iseconds)'",' >> "$output_file"
    echo '  "certificates": [' >> "$output_file"
    
    local first=true
    for details_file in "$DATA_DIR"/*_details.json; do
        [[ -e "$details_file" ]] || continue
        
        if [[ "$first" == "true" ]]; then
            first=false
        else
            echo "," >> "$output_file"
        fi
        
        jq '.' "$details_file" >> "$output_file"
    done
    
    echo "  ]" >> "$output_file"
    echo "}" >> "$output_file"
    
    echo "JSON API exported to: $output_file"
}

###############################################################################
# Main
###############################################################################

main() {
    local cmd="${1:-all}"
    
    case "$cmd" in
        ical)
            generate_ical "$2"
            ;;
        csv)
            generate_csv "$2"
            ;;
        html)
            generate_html "$2"
            ;;
        json)
            generate_json_api "$2"
            ;;
        all)
            generate_ical
            generate_csv
            generate_html
            generate_json_api
            ;;
        *)
            echo "Certificate Report Exporter"
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  ical [file]   - Export iCal calendar"
            echo "  csv [file]    - Export CSV spreadsheet"
            echo "  html [file]   - Export HTML report"
            echo "  json [file]   - Export JSON API"
            echo "  all           - Export all formats"
            ;;
    esac
}

main "$@"

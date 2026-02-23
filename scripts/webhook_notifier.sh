#!/bin/bash

###############################################################################
# Webhook Notification System
# Supports: Slack, Discord, Telegram, Custom Webhooks
###############################################################################

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${PROJECT_ROOT}/data"

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

###############################################################################
# Load webhook config
###############################################################################

load_webhook_config() {
    local config_file="${PROJECT_ROOT}/config/webhooks.conf"
    
    if [[ -f "$config_file" ]]; then
        source "$config_file"
    else
        # Default disabled
        SLACK_WEBHOOK=""
        DISCORD_WEBHOOK=""
        TELEGRAM_BOT_TOKEN=""
        TELEGRAM_CHAT_ID=""
        CUSTOM_WEBHOOK=""
    fi
}

###############################################################################
# Send Slack Notification
###############################################################################

send_slack() {
    local title="$1"
    local message="$2"
    local color="$3"
    
    if [[ -z "$SLACK_WEBHOOK" ]]; then
        echo "Slack webhook not configured"
        return 1
    fi
    
    local payload=$(cat <<EOF
{
    "attachments": [
        {
            "color": "$color",
            "title": "🔒 Certificate Alert: $title",
            "text": "$message",
            "footer": "CertCheck Monitor",
            "ts": $(date +%s)
        }
    ]
}
EOF
)
    
    curl -s -X POST -H 'Content-Type: application/json' -d "$payload" "$SLACK_WEBHOOK" > /dev/null 2>&1
    echo "Slack notification sent"
}

###############################################################################
# Send Discord Notification
###############################################################################

send_discord() {
    local title="$1"
    local message="$2"
    local color="$3"
    
    if [[ -z "$DISCORD_WEBHOOK" ]]; then
        echo "Discord webhook not configured"
        return 1
    fi
    
    # Convert color to decimal
    local color_dec=65280  # green
    [[ "$color" == "danger" ]] && color_dec=16711680  # red
    [[ "$color" == "warning" ]] && color_dec=16776960  # yellow
    
    local payload=$(cat <<EOF
{
    "embeds": [
        {
            "color": $color_dec,
            "title": "🔒 Certificate Alert: $title",
            "description": "$message",
            "footer": {"text": "CertCheck Monitor"},
            "timestamp": "$(date -Iseconds)"
        }
    ]
}
EOF
)
    
    curl -s -X POST -H 'Content-Type: application/json' -d "$payload" "$DISCORD_WEBHOOK" > /dev/null 2>&1
    echo "Discord notification sent"
}

###############################################################################
# Send Telegram Notification
###############################################################################

send_telegram() {
    local title="$1"
    local message="$2"
    
    if [[ -z "$TELEGRAM_BOT_TOKEN" || -z "$TELEGRAM_CHAT_ID" ]]; then
        echo "Telegram not configured"
        return 1
    fi
    
    local text="🔒 *Certificate Alert*

*$title*

$message"
    
    curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
        -d "chat_id=${TELEGRAM_CHAT_ID}" \
        -d "text=${text}" \
        -d "parse_mode=markdown" > /dev/null 2>&1
    
    echo "Telegram notification sent"
}

###############################################################################
# Send Custom Webhook
###############################################################################

send_custom_webhook() {
    local event_type="$1"
    local data="$2"
    
    if [[ -z "$CUSTOM_WEBHOOK" ]]; then
        echo "Custom webhook not configured"
        return 1
    fi
    
    local payload=$(cat <<EOF
{
    "event": "certificate_alert",
    "type": "$event_type",
    "data": $data,
    "timestamp": "$(date -Iseconds)"
}
EOF
)
    
    curl -s -X POST -H 'Content-Type: application/json' -d "$payload" "$CUSTOM_WEBHOOK" > /dev/null 2>&1
    echo "Custom webhook notification sent"
}

###############################################################################
# Send to all configured channels
###############################################################################

broadcast_alert() {
    local title="$1"
    local message="$2"
    local severity="$3"  # info, warning, critical
    
    load_webhook_config
    
    local color="good"
    [[ "$severity" == "warning" ]] && color="warning"
    [[ "$severity" == "critical" ]] && color="danger"
    
    # Send to all configured channels
    [[ -n "$SLACK_WEBHOOK" ]] && send_slack "$title" "$message" "$color"
    [[ -n "$DISCORD_WEBHOOK" ]] && send_discord "$title" "$message" "$color"
    [[ -n "$TELEGRAM_BOT_TOKEN" ]] && send_telegram "$title" "$message"
}

###############################################################################
# Test all webhooks
###############################################################################

test_webhooks() {
    echo -e "${BLUE}Testing Webhook Notifications${NC}"
    echo "=================================="
    
    load_webhook_config
    
    echo -e "${CYAN}Testing Slack:${NC}"
    send_slack "Test Alert" "This is a test from CertCheck" "good"
    
    echo -e "${CYAN}Testing Discord:${NC}"
    send_discord "Test Alert" "This is a test from CertCheck" "good"
    
    echo -e "${CYAN}Testing Telegram:${NC}"
    send_telegram "Test Alert" "This is a test from CertCheck"
}

###############################################################################
# Main
###############################################################################

main() {
    local cmd="${1:-help}"
    shift
    
    load_webhook_config
    
    case "$cmd" in
        test)
            test_webhooks
            ;;
        slack)
            send_slack "$1" "$2" "${3:-good}"
            ;;
        discord)
            send_discord "$1" "$2" "${3:-good}"
            ;;
        telegram)
            send_telegram "$1" "$2"
            ;;
        broadcast)
            broadcast_alert "$1" "$2" "${3:-info}"
            ;;
        config)
            cat <<EOF
# Webhook Configuration
# Copy to config/webhooks.conf and customize

# Slack webhook URL
SLACK_WEBHOOK="https://hooks.slack.com/services/YOUR/WEBHOOK"

# Discord webhook URL  
DISCORD_WEBHOOK="https://discord.com/api/webhooks/YOUR/WEBHOOK"

# Telegram Bot Token and Chat ID
TELEGRAM_BOT_TOKEN="123456789:ABCdefGHIjklMNOpqrsTUVwxyz"
TELEGRAM_CHAT_ID="123456789"

# Custom webhook URL
CUSTOM_WEBHOOK="https://your-server.com/webhook"
EOF
            ;;
        *)
            echo "Webhook Notification System"
            echo "============================"
            echo ""
            echo "Usage: $0 <command> [options]"
            echo ""
            echo "Commands:"
            echo "  test              - Test all webhooks"
            echo "  slack <title> <msg> [color]  - Send Slack message"
            echo "  discord <title> <msg> [color] - Send Discord message"
            echo "  telegram <title> <msg>       - Send Telegram message"
            echo "  broadcast <title> <msg> <sev> - Send to all channels"
            echo "  config            - Show webhook configuration"
            ;;
    esac
}

main "$@"

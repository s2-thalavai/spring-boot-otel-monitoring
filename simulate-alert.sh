#!/bin/bash

# Alert Simulation Script for Spring Boot OpenTelemetry Monitoring Stack
# Uses the live services and alerting rules to trigger/inspect alerts.

set -euo pipefail

PROM_URL="http://localhost:9090"
ALERTMANAGER_URL="http://localhost:9093"
MAILHOG_URL="http://localhost:8025"
DEPLOY_SCRIPT="./deploy-monitoring.sh"

# service_name|port|pid_file
SERVICES=(
  "service-1|8081|logs/service-1.pid"
  "service-2|8082|logs/service-2.pid"
)

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_status() { echo -e "${BLUE}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
print_error() { echo -e "${RED}[ERROR]${NC} $1"; }

require_stack() {
  if ! curl -sf "${PROM_URL}/-/healthy" >/dev/null 2>&1; then
    print_error "Prometheus is not running. Start the stack with: ${DEPLOY_SCRIPT} start"
    exit 1
  fi
  if ! curl -sf "${ALERTMANAGER_URL}/-/ready" >/dev/null 2>&1; then
    print_error "Alertmanager is not running. Start the stack with: ${DEPLOY_SCRIPT} start"
    exit 1
  fi
}

resolve_service() {
  local name=$1
  for entry in "${SERVICES[@]}"; do
    IFS='|' read -r svc port pid_file <<<"$entry"
    if [[ "$svc" == "$name" ]]; then
      echo "$entry"
      return 0
    fi
  done
  return 1
}

stop_service_process() {
  local name=$1
  local entry
  entry=$(resolve_service "$name") || { print_error "Unknown service: $name"; exit 1; }
  IFS='|' read -r _ port pid_file <<<"$entry"

  if [[ -f "$pid_file" ]]; then
    local pid
    pid=$(cat "$pid_file")
    if kill -0 "$pid" >/dev/null 2>&1; then
      print_status "Stopping ${name} (PID ${pid}) to trigger ServiceDown alert..."
      kill "$pid" || true
      sleep 2
    else
      print_warning "${name} pid file found but process not running. Removing pid file."
    fi
    rm -f "$pid_file"
  else
    print_warning "No pid file for ${name}. If the service is managed differently, stop it manually."
  fi
}

generate_5xx_service1_via_service2_down() {
  # Stop service-2 so that service-1 returns 5xx when calling it.
  stop_service_process "service-2"
  print_status "Generating 5xx responses on service-1 by calling /api/call-service-2 while service-2 is down..."
  for _ in {1..120}; do
    curl -s -o /dev/null -w "%{http_code}\n" "http://localhost:8081/api/call-service-2" >/dev/null 2>&1 || true
    sleep 0.05
  done
}

wait_and_remind() {
  local seconds=$1
  print_status "Waiting ~${seconds}s for alert evaluation windows to elapse..."
  sleep "$seconds"
  print_status "Check alerts at:"
  echo "  - Prometheus:   ${PROM_URL}/alerts"
  echo "  - Alertmanager: ${ALERTMANAGER_URL}"
  echo "  - MailHog:      ${MAILHOG_URL}"
}

simulate_app_down() {
  require_stack
  local target=${1:-service-1}

  if [[ "$target" == "both" ]]; then
    stop_service_process "service-1"
    stop_service_process "service-2"
  else
    stop_service_process "$target"
  fi

  # ServiceDown alert has a 1m 'for' clause.
  wait_and_remind 75

  print_status "Restarting services to clear alerts..."
  ${DEPLOY_SCRIPT} start
  print_success "App-down simulation completed."
}

simulate_high_error_rate() {
  require_stack
  local target=${1:-service-1}

  if [[ "$target" != "service-1" ]]; then
    print_warning "High error-rate simulation currently supports service-1 only (uses downstream failure from service-2)."
    target="service-1"
  fi

  generate_5xx_service1_via_service2_down
  # Error-rate alerts use a 2m window + 2m 'for'.
  wait_and_remind 180

  print_status "Restarting services to restore normal state..."
  ${DEPLOY_SCRIPT} start
  print_success "High error rate simulation completed."
}

show_current_alerts() {
  require_stack
  print_status "Prometheus alerts:"
  if command -v jq >/dev/null 2>&1; then
    curl -s "${PROM_URL}/api/v1/alerts" | jq -r '.data.alerts[] | "\(.labels.alertname) [\(.state)]"'
  else
    curl -s "${PROM_URL}/api/v1/alerts"
  fi

  print_status "Alertmanager alerts:"
  if command -v jq >/dev/null 2>&1; then
    curl -s "${ALERTMANAGER_URL}/api/v2/alerts" | jq -r '.[] | "\(.labels.alertname) [\(.status.state)]"'
  else
    curl -s "${ALERTMANAGER_URL}/api/v2/alerts"
  fi
}

show_recent_emails() {
  print_status "Recent emails in MailHog:"
  if command -v jq >/dev/null 2>&1; then
    curl -s "${MAILHOG_URL}/api/v2/messages" | jq -r '.items[] | "\(.Created): \(.Content.Headers.Subject[0])"'
  else
    curl -s "${MAILHOG_URL}/api/v2/messages"
  fi
}

show_help() {
  cat <<'EOF'
Alert Simulation Script

Usage:
  ./simulate-alert.sh app-down [service-1|service-2|both]
      Stop the selected Java service process to trigger ServiceDown alerts.
      The service will be restarted automatically after alert fires.
      Default: service-1

  ./simulate-alert.sh high-error-rate [service-1]
      Stops service-2, then calls service-1's /api/call-service-2 repeatedly.
      This generates 5xx errors on service-1 to trigger HighErrorRate alerts.
      Both services will be restarted automatically after alert fires.
      Note: Currently only supports service-1 as target.

  ./simulate-alert.sh show-alerts
      Print active alerts from Prometheus and Alertmanager.

  ./simulate-alert.sh show-emails
      List recent alert emails from MailHog (or Gmail if configured).

Notes:
  - Stack must be running (Prometheus + Alertmanager). Start with ./deploy-monitoring.sh start
  - This script ONLY stops Java services (service-1, service-2), NOT monitoring containers
  - ServiceDown alerts fire after ~1 minute of downtime
  - HighErrorRate alerts require ~2-3 minutes of sustained 5xx rate > 5%
  - Emails delivered to MailHog UI (http://localhost:8025) or Gmail (if configured)
  - All simulations automatically restart services to restore normal state
EOF
}

case "${1:-}" in
  app-down)
    simulate_app_down "${2:-service-1}"
    ;;
  high-error-rate)
    simulate_high_error_rate "${2:-service-1}"
    ;;
  show-alerts)
    show_current_alerts
    ;;
  show-emails)
    show_recent_emails
    ;;
  help|--help|-h)
    show_help
    ;;
  *)
    print_error "Unknown command: ${1:-}"
    echo
    show_help
    exit 1
    ;;
esac


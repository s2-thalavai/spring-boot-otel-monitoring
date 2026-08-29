#!/bin/bash

# Spring Boot OpenTelemetry Monitoring Stack Management Script
set -euo pipefail

SCRIPT_NAME=$(basename "$0")
COMPOSE_FILE="monitoring/docker-compose.yml"
PROJECT_NAME="springboot-otel-monitoring"
OTEL_JAVAAGENT_PATH="otel/opentelemetry-javaagent.jar"

# service_name|port|pid_file
SERVICES=(
  "service-1|8081|logs/service-1.pid"
  "service-2|8082|logs/service-2.pid"
)

# CURL endpoints used for synthetic traffic
TRAFFIC_ENDPOINTS=(
  "service-1|http://localhost:8081/api/hello"
  "service-1|http://localhost:8081/api/call-service-2"
  "service-2|http://localhost:8082/api/hello"
)

APP_HEALTH_CHECKS=(
  "service-1|http://localhost:8081/actuator/health|UP"
  "service-2|http://localhost:8082/actuator/health|UP"
)

INFRA_HEALTH_CHECKS=(
  "Prometheus|http://localhost:9090/-/healthy|Prometheus Server is Healthy"
  "Grafana|http://localhost:3000/api/health|ok"
  "Alertmanager|http://localhost:9093/-/ready|OK"
  "MailHog|http://localhost:8025|HTTP"
)

COLOR_BLUE='\033[0;34m'
COLOR_GREEN='\033[0;32m'
COLOR_YELLOW='\033[1;33m'
COLOR_RED='\033[0;31m'
COLOR_RESET='\033[0m'

print_status()  { echo -e "${COLOR_BLUE}[INFO]${COLOR_RESET} $1"; }
print_success() { echo -e "${COLOR_GREEN}[SUCCESS]${COLOR_RESET} $1"; }
print_warning() { echo -e "${COLOR_YELLOW}[WARNING]${COLOR_RESET} $1"; }
print_error()   { echo -e "${COLOR_RED}[ERROR]${COLOR_RESET} $1"; }

check_prerequisites() {
  local prerequisites=(docker mvn)
  for cmd in "${prerequisites[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      print_error "$cmd is not installed. Please install it before continuing."
      exit 1
    fi
  done

  if ! docker info >/dev/null 2>&1; then
    print_error "Docker is not running. Please start Docker and try again."
    exit 1
  fi
}

get_compose_cmd() {
  if command -v docker-compose >/dev/null 2>&1; then
    echo "docker-compose"
  else
    echo "docker compose"
  fi
}

compose() {
  $DOCKER_COMPOSE_CMD -f "$COMPOSE_FILE" -p "$PROJECT_NAME" "$@"
}

build_services() {
  for entry in "${SERVICES[@]}"; do
    IFS='|' read -r service_name _ _ <<<"$entry"
    print_status "Building ${service_name}..."
    (cd "$service_name" && mvn clean package -DskipTests -q)
    print_success "${service_name} built"
  done
}

kill_port_if_listening() {
  local port=$1
  if command -v lsof >/dev/null 2>&1; then
    local pid
    pid=$(lsof -tiTCP:"$port" -sTCP:LISTEN || true)
    if [[ -n "$pid" ]]; then
      print_warning "Port ${port} is busy (PID ${pid}). Terminating process..."
      kill "$pid" || true
      sleep 1
    fi
  elif ss -ltn | awk '{print $4}' | grep -q ":${port}$"; then
    print_warning "Port ${port} appears to be in use. Please free it before continuing."
  fi
}

otel_jvm_args() {
  local service_name=$1
  cat <<EOF
-javaagent:../$OTEL_JAVAAGENT_PATH \
-Dotel.service.name=${service_name} \
-Dotel.resource.attributes=service.name=${service_name},service.version=1.0.0,deployment.environment=development \
-Dotel.exporter.otlp.endpoint=http://localhost:4317 \
-Dotel.exporter.otlp.protocol=grpc \
-Dotel.traces.exporter=otlp \
-Dotel.propagators=tracecontext,baggage \
-Dotel.metrics.exporter=none \
-Dotel.logs.exporter=none
EOF
}

start_java_service() {
  local service_name=$1 port=$2 pid_file=$3
  print_status "Starting ${service_name} on port ${port}..."
  kill_port_if_listening "$port"
  (
    cd "$service_name"
    # Redirect Maven output to /dev/null; app logs go to logs/${service_name}.log via Logback
    nohup mvn -q -DskipTests spring-boot:run \
      -Dspring-boot.run.jvmArguments="$(otel_jvm_args "$service_name")" \
      > /dev/null 2>&1 &
    echo $! > ../"$pid_file"
  )
  print_success "${service_name} started (PID $(cat "$pid_file"))"
}

stop_java_service() {
  local service_name=$1 pid_file=$2
  if [[ -f "$pid_file" ]]; then
    local pid
    pid=$(cat "$pid_file")
    if kill -0 "$pid" >/dev/null 2>&1; then
      print_status "Stopping ${service_name} (PID ${pid})..."
      kill "$pid" || true
      sleep 2
    else
      print_warning "${service_name} is not running, removing stale PID file."
    fi
    rm -f "$pid_file"
    print_success "${service_name} stopped"
  else
    print_warning "No PID file found for ${service_name}"
  fi
}

wait_for_app_health() {
  local max_attempts=30 wait_seconds=2
  for entry in "${APP_HEALTH_CHECKS[@]}"; do
    IFS='|' read -r name url expected <<<"$entry"
    print_status "Waiting for ${name} health endpoint..."
    local attempt
    for ((attempt=1; attempt<=max_attempts; attempt++)); do
      local body
      body=$(curl -s "$url" || true)
      if [[ -n "$body" && "$body" == *"$expected"* ]]; then
        print_success "${name} is healthy"
        break
      fi
      [[ $attempt -eq $max_attempts ]] && print_error "${name} did not become healthy in time" && return 1
      sleep "$wait_seconds"
    done
  done
}

generate_sample_traffic() {
  print_status "Generating sample traffic..."
  for entry in "${TRAFFIC_ENDPOINTS[@]}"; do
    IFS='|' read -r name url <<<"$entry"
    curl -s "$url" >/dev/null 2>&1 || true
  done
}

print_endpoints() {
  cat <<'EOF'
Services available at:
  - Grafana:      http://localhost:3000 (admin/admin123)
  - Prometheus:   http://localhost:9090
  - Alertmanager: http://localhost:9093
  - MailHog:      http://localhost:8025
  - service-1:    http://localhost:8081
  - service-2:    http://localhost:8082
EOF
}

is_java_service_running() {
  local pid_file=$1
  if [[ -f "$pid_file" ]]; then
    local pid
    pid=$(cat "$pid_file")
    kill -0 "$pid" >/dev/null 2>&1 && return 0
  fi
  return 1
}

start_stack() {
  check_prerequisites
  DOCKER_COMPOSE_CMD=$(get_compose_cmd)
  
  # Check if all Java services are already running
  local all_services_running=true
  for entry in "${SERVICES[@]}"; do
    IFS='|' read -r _ _ pid_file <<<"$entry"
    if ! is_java_service_running "$pid_file"; then
      all_services_running=false
      break
    fi
  done
  
  # Build services only if Java services need to start
  if [[ "$all_services_running" == "false" ]]; then
    build_services
  fi

  # Start monitoring containers (idempotent - will show "is up-to-date" if already running)
  print_status "Starting monitoring stack containers..."
  compose up -d
  sleep 10

  # Start Java services if not already running
  for entry in "${SERVICES[@]}"; do
    IFS='|' read -r service_name port pid_file <<<"$entry"
    if is_java_service_running "$pid_file"; then
      print_status "${service_name} is already running, skipping..."
    else
      start_java_service "$service_name" "$port" "$pid_file"
    fi
  done

  wait_for_app_health
  generate_sample_traffic
  print_success "Monitoring stack started successfully!"
  print_endpoints
}

stop_stack() {
  DOCKER_COMPOSE_CMD=$(get_compose_cmd)
  print_status "Stopping Spring services..."
  for entry in "${SERVICES[@]}"; do
    IFS='|' read -r service_name _ pid_file <<<"$entry"
    stop_java_service "$service_name" "$pid_file"
  done

  print_status "Stopping monitoring stack containers..."
  compose down
  print_success "Monitoring stack stopped."
}

delete_stack() {
  DOCKER_COMPOSE_CMD=$(get_compose_cmd)
  print_warning "This will delete all containers, networks, and volumes."
  read -rp "Are you sure you want to continue? (y/N): " answer
  if [[ $answer =~ ^[Yy]$ ]]; then
    print_status "Deleting monitoring stack and all data..."
    compose down -v --remove-orphans
    docker image prune -f >/dev/null || true
    for entry in "${SERVICES[@]}"; do
      IFS='|' read -r service_name _ pid_file <<<"$entry"
      rm -f "$pid_file"
    done
    print_success "Stack and data deleted."
  else
    print_status "Deletion cancelled."
  fi
}

show_status() {
  DOCKER_COMPOSE_CMD=$(get_compose_cmd)
  compose ps
}

show_logs() {
  DOCKER_COMPOSE_CMD=$(get_compose_cmd)
  if [[ $# -gt 1 ]]; then
    compose logs -f "$2"
  else
    compose logs -f
  fi
}

http_check() {
  local name=$1 url=$2 expected=$3
  local response status body
  response=$(curl -s -w "
%{http_code}" "$url" || true)
  status=${response##*$'
'}
  body=${response%$'
'$status}
  if [[ "$body" == "$response" ]]; then
    body=""
  fi

  if [[ "$expected" == "HTTP" ]]; then
    if [[ "$status" == "200" ]]; then
      print_success "${name} health check ✓"
      return 0
    fi
  elif [[ "$body" == *"$expected"* ]]; then
    print_success "${name} health check ✓"
    return 0
  fi

  print_error "${name} health check ✗"
  return 1
}


run_validation_tests() {
  local total=0 passed=0

  set +e
  DOCKER_COMPOSE_CMD=$(get_compose_cmd)

  for entry in "${APP_HEALTH_CHECKS[@]}"; do
    IFS='|' read -r name url expected <<<"$entry"
    ((total++))
    if http_check "$name" "$url" "$expected"; then
      ((passed++))
    fi
  done

  for entry in "${INFRA_HEALTH_CHECKS[@]}"; do
    IFS='|' read -r name url expected <<<"$entry"
    ((total++))
    if http_check "$name" "$url" "$expected"; then
      ((passed++))
    fi
  done

  echo
  echo "=========================================="
  echo "           VALIDATION SUMMARY"
  echo "=========================================="
  echo "Total Tests: ${total}"
  echo -e "Passed: ${COLOR_GREEN}${passed}${COLOR_RESET}"
  echo -e "Failed: ${COLOR_RED}$((total-passed))${COLOR_RESET}"
  echo "=========================================="

  local rc=0
  if [[ $passed -eq $total ]]; then
    echo -e "${COLOR_GREEN}🎉 All tests passed! Monitoring stack is fully operational.${COLOR_RESET}"
    print_endpoints
  else
    echo -e "${COLOR_RED}Some checks failed. Inspect the logs above for details.${COLOR_RESET}"
    rc=1
  fi
  set -e
  return $rc
}

show_help() {
  cat <<EOF
Usage: ./${SCRIPT_NAME} [command]

Commands:
  start     Build and start services (skips if already running)
            Checks running state and only starts what's needed
  stop      Stop Spring apps and containers (preserves data/volumes)
  restart   Stop and start the entire stack (preserves data/volumes)
  delete    Remove containers, network, volumes, and PID files (DESTRUCTIVE)
  status    Show docker compose status
  logs [s]  Stream logs for all services or a specific service
  test      Run validation checks against all components
  help      Show this help message

Notes:
  - 'stop' and 'restart' preserve all data (metrics, logs, traces)
  - 'delete' permanently removes all stored data
  - 'start' is idempotent and safe to run multiple times
EOF
}

main() {
  case "${1:-}" in
    start)   start_stack ;;
    stop)    stop_stack ;;
    restart) stop_stack; sleep 5; start_stack ;;
    delete)  delete_stack ;;
    status)  show_status ;;
    logs)    show_logs "$@" ;;
    test)    run_validation_tests ;;
    help|--help|-h) show_help ;;
    *)
      print_error "Unknown command: ${1:-}"
      echo
      show_help
      exit 1
      ;;
  esac
}

main "$@"
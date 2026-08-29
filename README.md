## Spring Boot Observability Stack (OpenTelemetry · Prometheus · Loki · Tempo · Grafana · Alertmanager)

This repository delivers a production-friendly monitoring stack for two Spring Boot services (`service-1`, `service-2`). It uses the **OpenTelemetry Java agent** for automatic instrumentation, pushes metrics/logs/traces to the Grafana LGTM stack, and provides ready-to-use dashboards and alerting.

## Components Overview

### OpenTelemetry (OTel)
**Universal observability instrumentation framework**
- **What it is**: An open-source, vendor-neutral standard for collecting telemetry data (traces, metrics, logs) from applications
- **How we use it**: The OpenTelemetry Java agent (`opentelemetry-javaagent.jar`) auto-instruments Spring Boot applications **without any code changes**
- **What it does in this project**:
  - **Traces**: Automatically captures HTTP requests, database calls, and cross-service communication. Creates spans showing request flow from `service-1` → `service-2`
  - **Context Propagation**: Injects `traceId` and `spanId` into logs (via MDC) and HTTP headers (W3C Trace Context) so you can correlate logs ↔ traces
  - **Distributed Tracing**: Propagates trace context across services using `tracecontext` and `baggage` propagators
  - **Export**: Sends traces to Tempo via OTLP (OpenTelemetry Protocol) over gRPC on port 4317
- **Why it's important**: OTel is the **glue** that connects your application code to the observability backends (Tempo, Prometheus, Loki). Without it, you'd need to manually instrument every endpoint and service call.
- **Configuration**: See the "OpenTelemetry Java Agent Arguments Explained" section below for details on the 9 JVM arguments we use.

**Key Benefits**:
- ✅ Zero code changes required (auto-instrumentation)
- ✅ Vendor-neutral (works with Tempo, Jaeger, Zipkin, Datadog, etc.)
- ✅ Standardized trace context propagation (W3C Trace Context)
- ✅ Automatic correlation of logs and traces via `traceId`/`spanId` injection

### Prometheus
**Time-series metrics database and alert evaluator**
- Scrapes metrics from services every 15 seconds (via `/actuator/prometheus`)
- Stores metrics in a local time-series database
- Evaluates alert rules defined in `alert_rules.yml` (e.g., service down, error rate > 5%)
- Forwards **firing alerts** to Alertmanager
- Provides PromQL query language for dashboards and alerts

### Alertmanager
**Alert routing, grouping, and notification delivery**
- Receives firing alerts from Prometheus
- Groups similar alerts together (by `alertname`)
- Prevents duplicate notifications (deduplication)
- Routes alerts to receivers (email, Slack, PagerDuty, etc.)
- Manages alert silencing and inhibition rules
- **Why both Prometheus + Alertmanager?** Prometheus *detects* when something is wrong; Alertmanager *handles* how and where to notify. This separation allows complex routing logic (e.g., send critical alerts to PagerDuty, non-critical to email) without cluttering Prometheus.

### Grafana
**Unified visualization and exploration UI**
- Connects to multiple datasources: Prometheus (metrics), Loki (logs), Tempo (traces), Alertmanager (alerts)
- Provides pre-built dashboards (JVM Metrics, HTTP Metrics)
- Explore mode for ad-hoc queries (LogQL for Loki, TraceQL for Tempo, PromQL for Prometheus)
- Correlates logs ↔ traces via `traceId` derived fields
- Single pane of glass for observability

### Loki
**Log aggregation system (like Prometheus, but for logs)**
- Stores logs with indexed labels (`service`, `level`, `traceId`, etc.)
- Does NOT index the full log text (only labels) - keeps storage costs low
- Queried with LogQL (similar to PromQL)
- Receives logs from Promtail via HTTP push

### Promtail
**Log shipper and parser**
- Tails log files on disk (`service-1.log`, `service-2.log`)
- Parses JSON entries and extracts structured fields (timestamp, level, message, `traceId`, `spanId`)
- Attaches labels to each log line
- Pushes processed logs to Loki

### Tempo
**Distributed tracing backend**
- Receives traces from the OpenTelemetry Java agent via OTLP gRPC (port 4317)
- Stores complete span data (service names, durations, tags, errors)
- Queried with TraceQL or by trace ID
- Shows request flow across multiple services (service-1 → service-2)
- Integrated with Grafana for trace visualization

---

## Data Flow Diagram

```
┌─────────────────────────────────────────────────────────────────────────┐
│                          HOST MACHINE                                    │
│                                                                          │
│  ┌──────────────┐                    ┌──────────────┐                  │
│  │  service-1   │                    │  service-2   │                  │
│  │   :8081      │──── HTTP call ────▶│   :8082      │                  │
│  └──────┬───────┘                    └──────┬───────┘                  │
│         │                                    │                           │
│         │ OTel Java Agent                    │ OTel Java Agent          │
│         │ (auto-instrument)                  │ (auto-instrument)        │
│         │                                    │                           │
│         ├─── Traces (OTLP gRPC) ────────────┼────────┐                 │
│         │                                    │        │                  │
│         ├─── Metrics (Actuator) ────────────┼────┐   │                 │
│         │    (scraped by Prometheus)         │    │   │                  │
│         │                                    │    │   │                  │
│         └─── Logs (JSON to files) ──────────┴──┐ │   │                 │
│              service-1.log, service-2.log       │ │   │                  │
│                                                 │ │   │                  │
└─────────────────────────────────────────────────┼─┼───┼──────────────────┘
                                                  │ │   │
                    ┌─────────────────────────────┘ │   │
                    │  Promtail (tails log files)   │   │
                    │  - Parses JSON                 │   │
                    │  - Extracts traceId/spanId     │   │
                    │                                │   │
        ┌───────────▼────────────────────────────────┼───┼───────────────┐
        │          DOCKER: monitoring_net            │   │               │
        │          (custom bridge: 172.19.0.0/16)    │   │               │
        │                                            │   │               │
        │  ┌──────────┐      ┌──────────┐           │   │               │
        │  │   Loki   │◀─────│ Promtail │───────────┘   │               │
        │  │  :3100   │ push │  :9080   │               │               │
        │  └────┬─────┘ logs └──────────┘               │               │
        │       │                                        │               │
        │  ┌────▼─────────────┐    ┌────────────┐       │               │
        │  │   Prometheus     │    │   Tempo    │◀──────┘               │
        │  │     :9090        │    │   :3200    │ OTLP traces           │
        │  └────┬─────────────┘    └─────┬──────┘                       │
        │       │ scrapes metrics         │                              │
        │       │ (via 172.19.0.1)        │                              │
        │       │                         │                              │
        │       │ evaluates rules         │                              │
        │       │ fires alerts            │                              │
        │       │                         │                              │
        │  ┌────▼─────────────┐           │                              │
        │  │  Alertmanager    │           │                              │
        │  │     :9093        │           │                              │
        │  └────┬─────────────┘           │                              │
        │       │ routes                  │                              │
        │       │ notifications           │                              │
        │       │                         │                              │
        │  ┌────▼─────────────┐           │                              │
        │  │  MailHog / SMTP  │           │                              │
        │  │  :1025 (SMTP)    │           │                              │
        │  │  :8025 (Web UI)  │           │                              │
        │  └──────────────────┘           │                              │
        │                                 │                              │
        │  ┌─────────────────────────────▼──────────────────────┐       │
        │  │              Grafana :3000                          │       │
        │  │  ┌──────────────────────────────────────────────┐  │       │
        │  │  │ Datasources: Prometheus, Loki, Tempo, AM    │  │       │
        │  │  │ Dashboards: JVM Metrics, HTTP Metrics        │  │       │
        │  │  │ Explore: Logs (LogQL), Traces (TraceQL)      │  │       │
        │  │  └──────────────────────────────────────────────┘  │       │
        │  └─────────────────────────────────────────────────────┘       │
        │                                                                 │
        └─────────────────────────────────────────────────────────────────┘
                              ▲
                              │
                    User accesses via localhost
                    (published ports: 3000, 9090, 9093, 8025, etc.)
```

**Key Points:**
- **Traces**: OpenTelemetry Java agent auto-instruments Spring Boot → exports via OTLP gRPC to Tempo (:4317) → visualized in Grafana
- **Metrics**: Spring Boot Micrometer exposes metrics at `/actuator/prometheus` → Prometheus scrapes (:8081/:8082 via gateway) → visualized in Grafana
- **Logs**: Logback writes JSON to files with `traceId`/`spanId` (injected by OTel) → Promtail parses and pushes to Loki → visualized in Grafana
- **Alerts**: Prometheus evaluates alert rules → Alertmanager routes notifications → SMTP (MailHog or Gmail)
- **Correlation**: OpenTelemetry injects `traceId`/`spanId` into logs (via MDC) and HTTP headers (via W3C Trace Context), enabling seamless log ↔ trace correlation

---

## Key Characteristics

### Instrumentation
- **OpenTelemetry Java agent** (`v2.11.0+`) auto-instruments Spring Boot 3 applications with zero code changes
- Automatic trace context propagation across services (W3C Trace Context standard)
- `traceId` and `spanId` automatically injected into logs for correlation
- OTLP gRPC export to Tempo on port 4317

### Observability Stack
- Latest compatible images: Prometheus **v3.7.3**, Alertmanager **v0.29.0**, Grafana **v12.0.0**, Loki **v3.0.0**, Promtail **v3.0.0**, Tempo **v2.9.0**
- Single entry-point script `deploy-monitoring.sh` (DRY, idempotent) to build, run, stop, delete, tail logs, and validate the stack
- Simplified configurations: removed unused settings, consolidated log files, reduced port exposure (8 ports instead of 11)

### Data Collection
- **Traces**: OTel Java agent → Tempo (OTLP gRPC)
- **Metrics**: Micrometer (Spring Boot Actuator) → Prometheus (HTTP scraping)
- **Logs**: Logback JSON → Promtail → Loki (with `traceId`/`spanId` extraction)

### Alerting
- Service downtime detection and HTTP 5xx error spikes
- Email notifications via MailHog (local testing) or Gmail SMTP (production)
- Tested alert simulation scripts included

### Documentation
- All configuration files explained in `monitoring/CONFIG_REFERENCE.md`
- Complete data flow diagram with networking details
- Component descriptions and setup instructions

---

**Prerequisites**: Docker, Docker Compose, Java 17+, and Maven installed.

## Quick Start

```bash
./deploy-monitoring.sh start
```

1. Builds both Spring Boot services with Maven (`service-1`, `service-2`).
2. Starts the monitoring stack via Docker Compose.
3. Launches the services on host ports 8081/8082 with the OpenTelemetry Java agent attached.
4. Waits for readiness, then generates sample traffic to seed metrics/logs/traces.

Access points:
- Grafana: http://localhost:3000 (admin / admin123)
- Prometheus: http://localhost:9090
- Alertmanager: http://localhost:9093
- MailHog (SMTP + inbox): http://localhost:8025
- Tempo API: http://localhost:3200
- service-1 / service-2: http://localhost:8081, http://localhost:8082

Helper commands:
```bash
./deploy-monitoring.sh status    # docker compose ps
./deploy-monitoring.sh logs      # follow all container logs
./deploy-monitoring.sh test      # run end-to-end validation
./deploy-monitoring.sh stop      # stop apps + containers
./deploy-monitoring.sh delete    # remove containers, network, volumes
```

> `./deploy-monitoring.sh test` checks both Spring services, Prometheus, Grafana, Alertmanager, and MailHog. All checks must pass before treating the stack as ready.

---

## OpenTelemetry Java Agent Arguments Explained

Every service is started with the following minimal arguments (see `deploy-monitoring.sh`):

| Argument | Purpose | Why Needed |
| --- | --- | --- |
| `-javaagent:../otel/opentelemetry-javaagent.jar` | Enables OpenTelemetry auto-instrumentation | Required to attach OTel agent to the JVM |
| `-Dotel.service.name=${service}` | Tags traces/metrics/logs with logical service name | Identifies which service generated each span in Tempo |
| `-Dotel.resource.attributes=...` | Adds resource metadata (version, environment) | Enables filtering/grouping by version or environment in Grafana |
| `-Dotel.exporter.otlp.endpoint=http://localhost:4317` | Sets the Tempo endpoint for trace export | Directs traces to Tempo's OTLP gRPC receiver |
| `-Dotel.exporter.otlp.protocol=grpc` | Explicitly uses gRPC (not HTTP) | Matches Tempo's enabled receiver (more efficient than HTTP) |
| `-Dotel.traces.exporter=otlp` | Sends traces via OTLP protocol | Required to export traces to Tempo |
| `-Dotel.propagators=tracecontext,baggage` | Enables W3C Trace Context + baggage propagation | Ensures `traceId` flows from service-1 → service-2 in HTTP headers |
| `-Dotel.metrics.exporter=none` | **Disables** OTel's Prometheus exporter | We use Spring Boot Micrometer instead (via `/actuator/prometheus`) |
| `-Dotel.logs.exporter=none` | **Disables** OTLP log export | We use Logback → Promtail → Loki instead |

**Why so minimal?**
- The OpenTelemetry Java agent uses **sensible defaults** for Spring Boot 3 applications
- Trace context propagation, MDC injection, and HTTP instrumentation work **out-of-the-box**
- We only override what's necessary: service name, endpoint, and exporters

**Why disable OTel metrics/logs exporters?**
- **Metrics**: Spring Boot Actuator + Micrometer already exposes excellent JVM and HTTP metrics at `/actuator/prometheus`. OTel's metrics would be redundant and use a different format.
- **Logs**: We want structured JSON logs in files (for easy searching) with `traceId`/`spanId` embedded. Logback → Promtail → Loki gives us more control over log format and parsing.

**What OTel handles for us automatically:**
- ✅ HTTP server instrumentation (Spring MVC controllers)
- ✅ HTTP client instrumentation (RestTemplate, WebClient)
- ✅ `traceId` and `spanId` injection into SLF4J MDC (appears in logs)
- ✅ W3C Trace Context propagation in HTTP headers (`traceparent`, `tracestate`)
- ✅ Span creation for each request with timing, status codes, and errors

**Note**: Prometheus scraping `/actuator/prometheus` will generate traces in Tempo. This is **expected behavior** and indicates the monitoring system is working correctly. Your API traces (e.g., `/api/hello`, `/api/call-service-2`) will also appear alongside them.

---

## Observability Workflow

### Metrics (Grafana + Prometheus)
- Open Grafana → Dashboards:
  - **HTTP Metrics**: per-API call counts (5m increase) for `service-1 /hello`, `service-1 -> service-2`, `service-2 /hello`, `service-2 /process`. These read the Micrometer counters exposed at `/actuator/prometheus`.
  - **JVM Metrics**: heap used (MB), heap usage (%), process CPU (%), GC pause (ms over 5m).
- Prometheus scrapes:
  - Itself (`localhost:9090` inside the container).
  - `service-1` and `service-2` via the bridge gateway `172.19.0.1:8081/8082`.
  - Grafana & Alertmanager for basic health signals.

### Logs (Loki)
1. Grafana → Explore → `Loki` datasource.
2. Query example:
   ```
   {service="service-1"} | json
   ```
3. Filter by labels: `level`, `logger`, `traceId`, `spanId`.
4. Click the derived `TraceID` field to jump directly into Tempo.

Promtail pipeline stages parse JSON Logback entries first, then fall back to a regex for agent-formatted lines. Both formats populate `traceId`/`spanId` labels.
Available labels in Loki (per our Promtail config):
- `filename` (source file), `service` and `service_name` (static per app), `level`, `traceId`, `spanId`.

### Traces (Tempo)
1. Grafana → Explore → `Tempo` datasource.
2. TraceQL by service:
   ```
   { "service.name" = "service-1" }
   ```
3. User API spans appear alongside Prometheus scrape traces (expected). Use `/api/call-service-2?fail=true` to generate failing spans for testing.

### Alerts
- Two alert types in `monitoring/alert_rules.yml`:
  - **Service Down (1m)**: Fires when a service stops responding to health checks.
  - **High Error Rate (>5% for 2m)**: Fires when HTTP 5xx errors exceed 5% of total requests.
- Alertmanager routes notifications to MailHog (local testing) or Gmail (production). View emails at http://localhost:8025 (MailHog) or your Gmail inbox.
- Use `simulate-alert.sh` for manual alert testing (see Testing Alerts section below).

---
## How Data Flows (The Complete Picture)

### 1. Application Instrumentation (OpenTelemetry)
- **OTel Java agent** attaches to service-1 and service-2 JVMs at startup
- Auto-instruments HTTP requests, RestTemplate calls, and Spring MVC controllers
- Creates **spans** for each operation with timing, status codes, and errors
- Injects **`traceId`** and **`spanId`** into:
  - SLF4J MDC → appears in log files
  - HTTP headers (`traceparent`) → propagates to downstream services

### 2. Traces
- OpenTelemetry Java agent → Tempo (OTLP gRPC on `localhost:4317`)
- Tempo stores complete trace data with all spans
- Grafana queries Tempo using TraceQL to visualize request flows

### 3. Metrics
- Spring Boot Micrometer exposes metrics at `/actuator/prometheus`
- Prometheus scrapes metrics every 15s (via gateway `172.19.0.1:8081/8082`)
- Grafana queries Prometheus using PromQL for dashboards
- Prometheus evaluates alert rules and forwards firing alerts to Alertmanager

### 4. Logs
- Logback writes JSON logs to `./logs/service-1.log` and `./logs/service-2.log`
- **`traceId` and `spanId`** are included in each log line (injected by OTel MDC)
- Promtail tails log files, parses JSON, extracts labels (`traceId`, `spanId`, `level`, etc.)
- Promtail pushes logs to Loki via HTTP
- Grafana queries Loki using LogQL and creates **derived fields** to link logs ↔ traces

### 5. Alerts
- Prometheus evaluates rules (`service down`, `error rate > 5%`)
- Firing alerts sent to Alertmanager
- Alertmanager routes notifications to SMTP (MailHog or Gmail)

### 6. Correlation Magic 🪄
- Click a **log line** in Grafana → see its `traceId` → click to jump to the **full trace** in Tempo
- Click a **span** in Tempo → filter Loki logs by `traceId` → see all logs for that request
- This is possible because **OpenTelemetry automatically injects trace context everywhere**

## Logs in Grafana (Loki)
1) Open Grafana → Explore → select `Loki`.
2) Start with:
```logql
{service="service-1"} | json
```
3) Add filters:
- By level: `{service="service-1", level="INFO "} | json`
- By class: `{service="service-1", logger="c.e.s.controller.
Service1Controller"} | json`
- By trace/span: `{service="service-1"} | json | traceId != ""`
  (or click a log line and filter on `traceId`)
  Click the `TraceID` value (derived field) to jump to the
  corresponding Tempo trace.
  Notes:
- Promtail extracts labels: `service`, `level`, `logger`,
  `traceId`, `spanId`.
- JSON and agent-style plain text lines are both parsed;
  timestamps are normalized.
## Traces in Grafana (Tempo)
1) Open Grafana → Explore → select `Tempo`.
2) Query by service:
```
{ "service.name" = "service-1" }
```
3) Or paste a trace ID from a log line. You should see parent spans in `service-1` with downstream spans in `service-2` for `/api/call-service-2`.

If you see no data, generate traffic again:
```bash
curl "http://localhost:8081/api/hello"
curl "http://localhost:8081/api/call-service-2"
```
---
## Dashboards (Provisioned)
- **JVM Metrics**: Heap used (MB), heap usage (%), process CPU (%), GC pause (ms over 5m).
- **HTTP Metrics**: Per-API call counts (5m increase) for:
  - `service1_hello_total`
  - `service1_calls_service2_total`
  - `service2_hello_total`
  - `service2_process_total`

Open Grafana → Dashboards and select `JVM Metrics` or `HTTP Metrics`.
## Alerts
Alert rules are defined in `monitoring/alert_rules.yml`:
- **Service1Down / Service2Down**: Fires when `up{job="service-x"} == 0` for 1 minute. Indicates the service is completely down.
- **HighErrorRateService1/2**: Fires when HTTP 5xx error rate exceeds 5% of total requests over a 2-minute window.

Alert routing is configured in `monitoring/alertmanager.yml`. Firing alerts appear in:
- Prometheus: http://localhost:9090/alerts (alert evaluation status)
- Alertmanager: http://localhost:9093/#/alerts (alert routing & grouping)
- Email inbox (MailHog or Gmail, depending on configuration)

### Email Configuration

#### Option 1: Local Testing with MailHog (Default)
MailHog provides a local SMTP server and web UI to capture alert emails without sending real emails.
- Web UI: http://localhost:8025
- No setup required - works out of the box

#### Option 2: Production with Gmail SMTP
To receive real alert emails via Gmail:

1. **Generate a Gmail App Password** (required for 2FA-enabled accounts):
   - Go to https://myaccount.google.com/apppasswords
   - Sign in to your Google account
   - Select "Mail" and "Other (Custom name)" → enter "Alertmanager"
   - Click "Generate" → copy the 16-character password

2. **Update `monitoring/alertmanager.yml`**:
   - Comment out the MailHog section (lines 2-4)
   - Uncomment the Gmail section (lines 7-11)
   - Replace placeholders:
     ```yaml
     smtp_smarthost: 'smtp.gmail.com:587'
     smtp_from: 'your-email@gmail.com'
     smtp_auth_username: 'your-email@gmail.com'
     smtp_auth_password: 'abcd efgh ijkl mnop'  # 16-char App Password
     smtp_require_tls: true
     ```

3. **Restart the stack**:
   ```bash
   ./deploy-monitoring.sh restart
   ```

4. **Test the configuration**:
   ```bash
   ./simulate-alert.sh app-down service-1
   ```
   Check your Gmail inbox for the alert email (may take 1-2 minutes).

**Note**: Gmail has sending limits (500 emails/day for free accounts). For high-volume production systems, consider using dedicated SMTP services (SendGrid, Amazon SES, etc.).

### Testing Alerts

Use the `simulate-alert.sh` script to trigger alerts without modifying application code:

```bash
# Stop service-1 to trigger Service1Down alert
./simulate-alert.sh app-down service-1
# Waits ~75s for alert to fire, then restarts service automatically

# Stop service-2 to trigger Service2Down alert
./simulate-alert.sh app-down service-2

# Generate 5xx errors on service-1 to trigger HighErrorRate alert
./simulate-alert.sh high-error-rate service-1
# Stops service-2, then calls service-1's /api/call-service-2 repeatedly
# to generate connection errors. Waits ~3m for alert, then restarts both services.

# View active alerts in Prometheus and Alertmanager
./simulate-alert.sh show-alerts

# List alert emails (MailHog or Gmail)
./simulate-alert.sh show-emails
```

**Important**: The simulation script ONLY stops Java services (service-1, service-2), NOT monitoring containers. All services are automatically restarted after alerts fire.

Log files:
- Single log per service: `logs/service-1.log`, `logs/service-2.log`
- Size-based rotation at 10MB, keeps 5 rolled files (`service-1.log`, `service-1.1.log`, ...)


## Configuration Guidance
- `monitoring/CONFIG_REFERENCE.md` documents every YAML file line-by-line, including rationale and what you may safely change.
- All retained directives are required for the integration to work with the updated container versions.
- No redundant compose files, Dockerfiles, or legacy guides remain.

---

## Validation
After any change:
```bash
./deploy-monitoring.sh restart   # rebuild & restart (or ./deploy-monitoring.sh start)
./deploy-monitoring.sh test      # ensure all health checks pass
```
Additionally:
- Grafana Explore → Loki: confirm new logs appear with `traceId` labels.
- Grafana Explore → Tempo: confirm only service traces show up.
- Prometheus → `Targets`: verify `service-1` / `service-2` are `UP`.
- Trigger alerts using `simulate-alert.sh` and confirm email notifications are delivered.

---
---

## Cleanup & Utilities
- `./deploy-monitoring.sh delete` removes the stack (containers, network, volumes) and cleans PID files.
- All monitoring config files live in `monitoring/`; Spring services remain in `service-1/` and `service-2/`.
- For deep-dives into Prometheus / Loki / Tempo / Grafana config, consult the official docs linked from each tool.

Happy monitoring! Feel free to extend the stack by adding more services or exporters—just reuse the patterns established here.
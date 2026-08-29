# Monitoring Configuration Reference

This document explains the purpose of every configuration file in the `monitoring/` directory, why each major section exists, and what to adjust if you need to customise the stack.

---

## docker-compose.yml
* **Images** – uses the latest stable tags: `prom/prometheus:v3.7.3`, `prom/alertmanager:v0.29.0`, `grafana/grafana:12.0.0`, `grafana/loki:3.0.0`, `grafana/promtail:3.0.0`, `grafana/tempo:2.9.0`.
* **Ports** – only essential ports are published (8 total, down from 11):
  * `9090` – Prometheus UI
  * `9093` – Alertmanager UI
  * `3000` – Grafana UI
  * `3100` – Loki API (for Promtail and Grafana)
  * `3200` – Tempo UI/API (for Grafana)
  * `4317` – Tempo OTLP gRPC (for traces from apps)
  * `1025` – MailHog SMTP (for alerts)
  * `8025` – MailHog UI (to view emails)
* **Network** – custom bridge network `monitoring_net` with subnet `172.19.0.0/16` and gateway `172.19.0.1`. Containers use Docker DNS for inter-container communication and reach host services via the gateway.
* **Volumes** – persistent storage for Prometheus, Tempo, Loki, Grafana, and Alertmanager data.

---

## prometheus.yml
* **`global`** – scrape/evaluation interval set to 15s.
* **`rule_files`** – loads alert rules from `alert_rules.yml`.
* **`alerting`** – sends alerts to Alertmanager using Docker DNS: `alertmanager:9093`.
* **`service-1` / `service-2` jobs** – scrape Spring Boot apps via bridge gateway: `172.19.0.1:8081/8082`.
* **Grafana / Alertmanager jobs** – health checks using Docker DNS: `grafana:3000`, `alertmanager:9093`.

---

## alert_rules.yml
* Contains essential alerts: service down (1m) and high error rate (>5% for 2m).
* Each rule includes severity, service labels, and annotations for Grafana/Alertmanager.
* Alerts can be tested using the `simulate-alert.sh` script.

---

## alertmanager.yml
* **`smtp_smarthost`** – 
  * **Default (local testing)**: MailHog using Docker DNS: `mailhog:1025`. No authentication required.
  * **Production option**: Gmail SMTP `smtp.gmail.com:587` with TLS authentication. Requires a Gmail App Password (generated at https://myaccount.google.com/apppasswords).
  * Can be replaced with any SMTP server (SendGrid, Amazon SES, corporate mail server, etc.)
* **`smtp_auth_username` / `smtp_auth_password`** – only needed for production SMTP servers requiring authentication (like Gmail).
* **`smtp_require_tls`** – set to `false` for MailHog, `true` for Gmail and most production SMTP servers.
* **Route/Receiver** – groups alerts by `alertname`, waits 10s before sending the first notification, then repeats every 1h if the alert persists. Sends to `team-email` receiver with resolved alerts included.

---

## promtail-config.yml
* **`clients`** – pushes logs to Loki using Docker DNS: `http://loki:3100/loki/api/v1/push`.
* **`static_configs`** – tails single log file per service: `service-1.log` and `service-2.log` from the `../logs` directory. Each file is tagged with static labels `service` and `service_name`.
* **Pipeline stages** (simplified from 62 to 42 lines):
  * `json` – parses JSON Logback entries
  * Two `timestamp` stages – handle RFC3339 and Logback timestamp formats
  * `labels` – extracts only essential labels: `level`, `service`, `service_name`, `traceId`, and `spanId`
* **Resulting labels visible in Loki** – `filename` (source file), `service`, `service_name`, `level`, `traceId`, `spanId`.

---

## loki-config.yml
* Minimal single-binary configuration with filesystem storage (simplified from 55 to 34 lines).
* Uses `schema: v13` and `store: tsdb` for Loki 3.x compatibility.
* `allow_structured_metadata: true` enables structured metadata support.
* `ruler.alertmanager_url` uses Docker DNS: `http://alertmanager:9093`.

---

## tempo-config.yml
* Receives OTLP traces via gRPC on port 4317 (simplified from 50 to 41 lines).
* Uses local filesystem backend for trace storage.
* Metrics generator enabled, remote-writes span metrics to Prometheus using Docker DNS: `http://prometheus:9090/api/v1/write`.
* Only OTLP gRPC receiver is enabled (removed Jaeger, Zipkin, OpenCensus, and OTLP HTTP).

---

## grafana-provisioning/datasources/datasources.yml
* Pre-provisions four datasources: Prometheus, Loki, Tempo, and Alertmanager (simplified from 73 to 50 lines).
* All datasources use Docker DNS for URLs (e.g., `http://prometheus:9090`, `http://loki:3100`).
* Minimal configuration with only essential settings:
  * **Prometheus** – `httpMethod: POST` for query performance
  * **Loki** – simplified derived field regex to link `traceId` to Tempo traces
  * **Tempo** – `tracesToLogs`, `serviceMap`, and `nodeGraph` for trace exploration
  * **Alertmanager** – `implementation: prometheus` for alert management

---

## grafana-provisioning/dashboards/
* Two dashboards provisioned: `jvm-metrics.json` and `http-trace.json`.
* `dashboards.yml` configures automatic dashboard provisioning.

---

## Port Summary
| Port | Service | Purpose |
|------|---------|---------|
| 9090 | Prometheus | Metrics UI and API |
| 9093 | Alertmanager | Alert management UI |
| 3000 | Grafana | Visualization UI |
| 3100 | Loki | Log ingestion API |
| 3200 | Tempo | Trace UI and API |
| 4317 | Tempo | OTLP gRPC receiver |
| 1025 | MailHog | SMTP server |
| 8025 | MailHog | Email inbox UI |

---

## Networking Model
* **Containers → Containers**: Use Docker DNS (e.g., `prometheus:9090`, `loki:3100`)
* **Containers → Host Services**: Use `172.19.0.1` (custom bridge gateway)
* **Host → Containers**: Use `localhost:<port>` (published ports)

---

If you need to customize the stack, update the relevant configuration file and restart using `./deploy-monitoring.sh restart`.

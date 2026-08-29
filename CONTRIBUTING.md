# Contributing to Spring Boot OpenTelemetry Monitoring

Thank you for your interest in contributing to this project! This document provides guidelines for contributing to the Spring Boot OpenTelemetry Monitoring stack.

## 🚀 Getting Started

### Prerequisites
- Docker and Docker Compose
- Java 8+ (for building the Spring Boot app)
- Maven (for building the application)

### Quick Start
```bash
# Clone the repository
git clone <repository-url>
cd springboot-otel-monitoring

# Start the monitoring stack
./deploy-monitoring.sh start

# Run validation tests
./deploy-monitoring.sh test
```

## 📝 How to Contribute

### 1. Fork and Clone
1. Fork the repository on GitHub
2. Clone your fork locally
3. Create a new branch for your feature/fix

### 2. Make Changes
- Follow the existing code style and patterns
- Update documentation if needed
- Test your changes thoroughly

### 3. Test Your Changes
```bash
# Run the full validation suite
./deploy-monitoring.sh test

# Test alert simulation
./simulate-alert.sh app-down

# Check all services are working
./deploy-monitoring.sh status
```

### 4. Submit a Pull Request
1. Push your changes to your fork
2. Create a pull request with a clear description
3. Reference any related issues

## 🧪 Testing Guidelines

### Required Tests
Before submitting a PR, ensure:
- [ ] All validation tests pass: `./deploy-monitoring.sh test`
- [ ] Alert simulation works: `./simulate-alert.sh app-down`
- [ ] All services start and stop correctly
- [ ] Documentation is updated if needed

### Test Coverage
- **Service Health**: All services must pass health checks
- **Alert System**: Alerts must trigger and resolve correctly
- **Data Flow**: Metrics, logs, and traces must flow properly
- **Configuration**: All YAML configs must be valid

## 📋 Code Style Guidelines

### Shell Scripts
- Use `set -e` for error handling
- Use consistent indentation (2 spaces)
- Add comments for complex logic
- Use descriptive variable names

### YAML Files
- Use consistent indentation (2 spaces)
- Add comments for complex configurations
- Keep configurations minimal and focused

### Documentation
- Update README.md for any new features
- Add examples for new functionality
- Keep documentation clear and concise

## 🐛 Reporting Issues

### Bug Reports
When reporting bugs, please include:
- **Environment**: OS, Docker version, Java version
- **Steps to Reproduce**: Clear, numbered steps
- **Expected Behavior**: What should happen
- **Actual Behavior**: What actually happens
- **Logs**: Relevant log output

### Feature Requests
For feature requests, please include:
- **Use Case**: Why is this feature needed?
- **Proposed Solution**: How should it work?
- **Alternatives**: Other approaches considered

## 🔧 Development Setup

### Local Development
```bash
# Start the stack
./deploy-monitoring.sh start

# View logs
./deploy-monitoring.sh logs

# Stop the stack
./deploy-monitoring.sh stop

# Clean up everything
./deploy-monitoring.sh delete
```

### Debugging
- Check service logs: `./deploy-monitoring.sh logs [service]`
- View application logs: `./deploy-monitoring.sh logs`
- Check service status: `./deploy-monitoring.sh status`

## 📚 Project Structure

```
springboot-otel-monitoring/
├── service-1/                    # Spring Boot service-1
├── service-2/                    # Spring Boot service-2
├── logs/                         # Application logs (tailed by Promtail)
├── monitoring/                   # Monitoring stack configuration
│   ├── docker-compose.yml        # Compose stack (bridge network 172.18.0.0/24)
│   ├── promtail-config.yml       # Promtail pipeline (JSON + regex fallback)
│   ├── CONFIG_REFERENCE.md       # Configuration explainer
│   ├── prometheus.yml            # Prometheus scrape & alert routing
│   ├── alert_rules.yml           # Service / error / CPU alerts
│   ├── alertmanager.yml          # Alert routing (MailHog by default)
│   ├── loki-config.yml           # Loki single-binary config
│   ├── tempo-config.yml          # Tempo OTLP + metrics generator
│   └── grafana-provisioning/     # Grafana dashboards/datasources
├── deploy-monitoring.sh          # Main management script
├── simulate-alert.sh             # Alert simulation helper
└── README.md                     # Project documentation
```

## 🤝 Community Guidelines

### Code of Conduct
- Be respectful and inclusive
- Provide constructive feedback
- Help others learn and grow
- Follow the golden rule

### Communication
- Use clear, descriptive commit messages
- Provide context in pull requests
- Ask questions if something is unclear
- Share knowledge and best practices

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🙏 Acknowledgments

- OpenTelemetry community for excellent instrumentation
- Prometheus, Grafana, Loki, and Tempo teams for great tools
- Spring Boot team for the excellent framework
- All contributors who help improve this project

---

Thank you for contributing! 🎉

# JMeter GitHub Actions Performance Testing Framework

A production-grade, end-to-end performance testing framework using **Apache JMeter** running in **Docker**, orchestrated by **GitHub Actions**. Designed for CI/CD integration with automated quality gates, Slack/email alerting, and rich HTML reporting.

## Architecture

```
GitHub Actions Workflow
    │
    ├── Composite Action (action.yml)
    │       │
    │       ├── Build/cache Docker image
    │       ├── Run JMeter in Docker container
    │       ├── Parse JTL results + enforce quality gates
    │       ├── Generate HTML dashboard
    │       └── Upload artifacts (JTL + HTML report)
    │
    └── Post-run: Slack/email notifications, job summary
```

## Project Structure

```
├── .github/workflows/
│   ├── smoke-test.yml        # On every PR + push to main
│   ├── load-test.yml         # Manual trigger with inputs
│   ├── stress-test.yml       # Manual trigger for stress testing
│   └── scheduled-test.yml    # Nightly cron at 2:00 AM UTC
├── jmeter/
│   ├── tests/
│   │   ├── smoke/smoke-test.jmx     # Quick endpoint validation
│   │   ├── load/load-test.jmx       # Sustained production-like load
│   │   └── stress/stress-test.jmx   # Escalating load to breaking point
│   ├── config/user.properties        # JMeter global configuration
│   └── data/test-data.csv            # Parameterized test data
├── docker/
│   ├── Dockerfile.jmeter             # JMeter Docker image
│   └── entrypoint.sh                 # Container entrypoint
├── scripts/
│   ├── run-tests.sh                  # Docker orchestration
│   ├── parse-results.sh              # JTL parsing + quality gates
│   └── generate-report.sh            # HTML dashboard generation
├── reports/.gitkeep
├── action.yml                        # Reusable composite action
└── README.md
```

## Quick Start

### 1. Fork & Clone

```bash
# Fork this repository on GitHub, then:
git clone https://github.com/<your-org>/jmeter-github-actions-framework.git
cd jmeter-github-actions-framework
```

### 2. Configure Secrets & Variables

Go to **Settings > Secrets and variables > Actions** in your GitHub repository.

#### Secrets (encrypted)

| Secret | Required | Description |
|--------|----------|-------------|
| `SLACK_WEBHOOK_URL` | No | Slack incoming webhook URL for notifications |
| `SMTP_USERNAME` | No | SMTP username for email alerts (scheduled tests) |
| `SMTP_PASSWORD` | No | SMTP password for email alerts |

#### Variables (plaintext)

| Variable | Required | Description |
|----------|----------|-------------|
| `BASE_URL_STAGING` | Yes | Staging environment URL (e.g. `https://staging.api.example.com`) |
| `BASE_URL_PROD` | No | Production environment URL (e.g. `https://api.example.com`) |
| `NOTIFICATION_EMAIL` | No | Email address for scheduled test failure alerts |
| `SLACK_WEBHOOK_URL` | No | Set as variable (not secret) to enable conditional checks |

### 3. Update Target URLs in Test Plans

Edit the `BASE_URL` defaults in each `.jmx` file, or rely entirely on the `BASE_URL` property passed at runtime (recommended).

### 4. Push to Main

```bash
git add .
git commit -m "Initialize performance testing framework"
git push origin main
```

The **smoke test** will automatically run on push.

## Triggering Workflows

### Smoke Test (automatic)

Runs on every **pull request** and **push to main**. No manual action needed.

- Validates all critical endpoints respond correctly
- Fails the PR check if quality gates are not met

### Load Test (manual)

```
Actions tab → Load Test → Run workflow
```

**Inputs:**
| Input | Default | Description |
|-------|---------|-------------|
| `environment` | `staging` | Target environment (`staging` or `production`) |
| `base_url` | *(from vars)* | Override URL (optional) |
| `threads` | `50` | Concurrent virtual users |
| `duration` | `300` | Test duration in seconds |

### Stress Test (manual)

```
Actions tab → Stress Test → Run workflow
```

**Inputs:**
| Input | Default | Description |
|-------|---------|-------------|
| `base_url` | *(from vars)* | Target URL |
| `threads` | `200` | Peak concurrent users |
| `duration` | `600` | Test duration in seconds |
| `ramp_up` | `120` | Gradual ramp-up period |

### Scheduled Test (automatic)

Runs **nightly at 2:00 AM UTC** against staging. Also triggerable manually.

## Quality Gates

Default thresholds enforced by every workflow:

| Metric | Smoke/Load Threshold | Stress Threshold |
|--------|---------------------|-----------------|
| Error Rate | < 1% | < 5% |
| Avg Response Time | < 1000 ms | < 3000 ms |
| P95 Response Time | < 2000 ms | < 5000 ms |
| Throughput | > 50 req/s | > 20 req/s |

### Customizing Thresholds

Thresholds are passed as inputs to the composite action in each workflow file. To change them, edit the relevant workflow YAML:

```yaml
# In .github/workflows/smoke-test.yml
- name: Run smoke test
  uses: ./
  with:
    max-error-rate: '0.5'          # Stricter: 0.5% max errors
    max-avg-response-time: '500'   # Stricter: 500ms avg
    max-p95-response-time: '1500'  # Stricter: 1.5s P95
    min-throughput: '100'          # Stricter: 100 req/s minimum
```

Or set them via environment variables in `parse-results.sh`:

```bash
MAX_ERROR_RATE=0.5
MAX_AVG_RESPONSE_TIME=500
MAX_P95_RESPONSE_TIME=1500
MIN_THROUGHPUT=100
```

## Adding New Test Scenarios

### 1. Create a new JMX file

```bash
mkdir -p jmeter/tests/spike
# Create jmeter/tests/spike/spike-test.jmx (use JMeter GUI or copy an existing plan)
```

### 2. Create a new workflow

```yaml
# .github/workflows/spike-test.yml
name: Spike Test
on:
  workflow_dispatch:
    inputs:
      threads:
        default: '500'
      duration:
        default: '120'

jobs:
  spike-test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: ./
        with:
          test-file: spike/spike-test.jmx
          base-url: ${{ vars.BASE_URL_STAGING }}
          threads: ${{ github.event.inputs.threads }}
          duration: ${{ github.event.inputs.duration }}
          ramp-up: '10'
          max-error-rate: '10.0'
          max-p95-response-time: '10000'
```

### 3. Add test data

Add rows to `jmeter/data/test-data.csv` or create a new CSV and reference it in your `.jmx` file.

## Composite Action Reference

The `action.yml` at the repo root encapsulates the full test pipeline. All four workflows call it.

### Inputs

| Input | Required | Default | Description |
|-------|----------|---------|-------------|
| `test-file` | Yes | — | JMX path relative to `jmeter/tests/` |
| `base-url` | Yes | — | Target URL |
| `threads` | No | `10` | Virtual users |
| `duration` | No | `60` | Seconds |
| `ramp-up` | No | `10` | Ramp-up seconds |
| `results-dir` | No | `results` | Output directory |
| `max-error-rate` | No | `1.0` | Max error % |
| `max-avg-response-time` | No | `1000` | Max avg RT (ms) |
| `max-p95-response-time` | No | `2000` | Max P95 RT (ms) |
| `min-throughput` | No | `50` | Min throughput (req/s) |

### Outputs

| Output | Description |
|--------|-------------|
| `error-rate` | Measured error rate (%) |
| `avg-response-time` | Average response time (ms) |
| `p95` | P95 response time (ms) |
| `throughput` | Throughput (req/s) |
| `report-path` | Path to HTML report |
| `gate-status` | `PASSED` or `FAILED` |

## Artifacts & Reports

Every workflow run produces:

1. **JTL Results** — Raw CSV data with all sample metrics
2. **JMeter Logs** — Execution logs for debugging
3. **HTML Dashboard** — Interactive JMeter report with charts

Download artifacts from the **Actions** tab → select a run → **Artifacts** section.

## Environment Protection Rules

For production load tests, configure **environment protection rules**:

1. Go to **Settings > Environments > production**
2. Add **required reviewers** — load tests against production require approval
3. Optionally add **deployment branches** to restrict which branches can target production

## Notifications

### Slack

1. Create an [Incoming Webhook](https://api.slack.com/messaging/webhooks) in your Slack workspace
2. Add `SLACK_WEBHOOK_URL` as a repository secret
3. Add `SLACK_WEBHOOK_URL` as a repository variable (for conditional checks)

### Email

1. Add `SMTP_USERNAME` and `SMTP_PASSWORD` as repository secrets
2. Set `NOTIFICATION_EMAIL` as a repository variable

## Local Development

### Run tests locally with Docker

```bash
# Build the image
docker build -t jmeter-framework:latest -f docker/Dockerfile.jmeter docker/

# Run a smoke test
docker run --rm \
  -v "$(pwd)/jmeter/tests:/jmeter/tests:ro" \
  -v "$(pwd)/jmeter/config:/jmeter/config:ro" \
  -v "$(pwd)/jmeter/data:/jmeter/data:ro" \
  -v "$(pwd)/results:/results" \
  -e JMETER_TEST_FILE="/jmeter/tests/smoke/smoke-test.jmx" \
  -e BASE_URL="https://your-target.com" \
  -e THREADS=5 \
  -e DURATION=60 \
  -e RAMP_UP=5 \
  jmeter-framework:latest

# Parse results
bash scripts/parse-results.sh results/results_*.jtl
```

## Troubleshooting

| Issue | Resolution |
|-------|-----------|
| Docker build fails | Ensure `docker/Dockerfile.jmeter` and `docker/entrypoint.sh` have Unix line endings (`LF`, not `CRLF`) |
| JTL file empty | Check that `BASE_URL` resolves and the target is reachable from the GitHub Actions runner |
| Quality gates always fail | Review thresholds — the defaults assume a responsive API. Adjust per your SLAs |
| Slack notification not sent | Verify `SLACK_WEBHOOK_URL` is set as both a **secret** and a **variable** |
| Scheduled test not running | GitHub disables cron jobs on repos with no activity for 60 days. Push a commit to re-enable |

## License

MIT

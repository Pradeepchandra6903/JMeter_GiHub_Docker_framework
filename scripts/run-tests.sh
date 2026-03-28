#!/bin/bash
# =============================================================================
# run-tests.sh — Orchestrates JMeter test execution via Docker
# Adapted for GitHub Actions: reads from env vars, writes to $GITHUB_OUTPUT
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Input parameters (from environment or arguments)
# ---------------------------------------------------------------------------
TEST_FILE="${JMETER_TEST_FILE:?ERROR: JMETER_TEST_FILE is required}"
BASE_URL="${BASE_URL:?ERROR: BASE_URL is required}"
THREADS="${THREADS:-10}"
DURATION="${DURATION:-60}"
RAMP_UP="${RAMP_UP:-10}"
RESULTS_DIR="${RESULTS_DIR:-$(pwd)/results}"
DOCKER_IMAGE="${DOCKER_IMAGE:-jmeter-framework:latest}"

echo "============================================================"
echo " Performance Test Runner"
echo "============================================================"
echo " Test File   : ${TEST_FILE}"
echo " Target URL  : ${BASE_URL}"
echo " Threads     : ${THREADS}"
echo " Duration    : ${DURATION}s"
echo " Ramp-Up     : ${RAMP_UP}s"
echo " Results Dir : ${RESULTS_DIR}"
echo " Docker Image: ${DOCKER_IMAGE}"
echo "============================================================"

# ---------------------------------------------------------------------------
# Prepare results directory
# ---------------------------------------------------------------------------
mkdir -p "${RESULTS_DIR}"

# ---------------------------------------------------------------------------
# Run JMeter inside Docker
# ---------------------------------------------------------------------------
echo ""
echo "[$(date)] Starting Docker container..."
echo ""

docker run --rm \
    --name jmeter-test-runner \
    -v "$(pwd)/jmeter/tests:/jmeter/tests:ro" \
    -v "$(pwd)/jmeter/config:/jmeter/config:ro" \
    -v "$(pwd)/jmeter/data:/jmeter/data:ro" \
    -v "${RESULTS_DIR}:/results" \
    -e JMETER_TEST_FILE="/jmeter/tests/${TEST_FILE}" \
    -e BASE_URL="${BASE_URL}" \
    -e THREADS="${THREADS}" \
    -e DURATION="${DURATION}" \
    -e RAMP_UP="${RAMP_UP}" \
    "${DOCKER_IMAGE}"

DOCKER_EXIT_CODE=$?

echo ""
echo "[$(date)] Docker container exited with code: ${DOCKER_EXIT_CODE}"

# ---------------------------------------------------------------------------
# Locate the JTL results file
# ---------------------------------------------------------------------------
JTL_FILE=""
if [ -f "${RESULTS_DIR}/latest-jtl.txt" ]; then
    # The entrypoint writes the path inside the container; remap to host path
    CONTAINER_JTL=$(cat "${RESULTS_DIR}/latest-jtl.txt")
    JTL_FILE="${RESULTS_DIR}/$(basename "${CONTAINER_JTL}")"
fi

if [ ! -f "${JTL_FILE}" ]; then
    # Fallback: find the most recent .jtl
    JTL_FILE=$(find "${RESULTS_DIR}" -name "*.jtl" -type f -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | awk '{print $2}')
fi

if [ -z "${JTL_FILE}" ] || [ ! -f "${JTL_FILE}" ]; then
    echo "ERROR: No JTL results file found in ${RESULTS_DIR}"
    exit 1
fi

echo "JTL results file: ${JTL_FILE}"

# ---------------------------------------------------------------------------
# Write outputs for GitHub Actions
# ---------------------------------------------------------------------------
if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "jtl-file=${JTL_FILE}" >> "${GITHUB_OUTPUT}"
    echo "results-dir=${RESULTS_DIR}" >> "${GITHUB_OUTPUT}"
    echo "report-dir=${RESULTS_DIR}/html-report" >> "${GITHUB_OUTPUT}"
fi

exit ${DOCKER_EXIT_CODE}

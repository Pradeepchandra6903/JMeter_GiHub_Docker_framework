#!/bin/bash
# =============================================================================
# JMeter Docker Entrypoint
# Accepts environment variables and runs the specified test plan
# Outputs results to /results volume mount
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration from environment (with sensible defaults)
# ---------------------------------------------------------------------------
TEST_FILE="${JMETER_TEST_FILE:-/jmeter/tests/test-plan.jmx}"
TARGET_URL="${BASE_URL:-http://localhost}"
THREAD_COUNT="${THREADS:-1}"
TEST_DURATION="${DURATION:-60}"
RAMP_UP_PERIOD="${RAMP_UP:-10}"
RESULTS_DIR="/results"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Derived file paths
JTL_FILE="${RESULTS_DIR}/results_${TIMESTAMP}.jtl"
LOG_FILE="${RESULTS_DIR}/jmeter_${TIMESTAMP}.log"
REPORT_DIR="${RESULTS_DIR}/html-report"

echo "============================================================"
echo " JMeter Performance Test Runner"
echo "============================================================"
echo " Test File   : ${TEST_FILE}"
echo " Target URL  : ${TARGET_URL}"
echo " Threads     : ${THREAD_COUNT}"
echo " Duration    : ${TEST_DURATION}s"
echo " Ramp-Up     : ${RAMP_UP_PERIOD}s"
echo " Results Dir : ${RESULTS_DIR}"
echo "============================================================"

# ---------------------------------------------------------------------------
# Validate test file exists
# ---------------------------------------------------------------------------
if [ ! -f "${TEST_FILE}" ]; then
    echo "ERROR: Test file not found: ${TEST_FILE}"
    echo "Available test files:"
    find /jmeter/tests -name "*.jmx" -type f 2>/dev/null || echo "  (none)"
    exit 1
fi

# ---------------------------------------------------------------------------
# Ensure results directory exists and is clean
# ---------------------------------------------------------------------------
mkdir -p "${RESULTS_DIR}"
rm -rf "${REPORT_DIR}"

# ---------------------------------------------------------------------------
# Run JMeter test
# ---------------------------------------------------------------------------
echo ""
echo "[$(date)] Starting JMeter test execution..."
echo ""

jmeter -n \
    -t "${TEST_FILE}" \
    -l "${JTL_FILE}" \
    -j "${LOG_FILE}" \
    -JBASE_URL="${TARGET_URL}" \
    -JTHREADS="${THREAD_COUNT}" \
    -JDURATION="${TEST_DURATION}" \
    -JRAMP_UP="${RAMP_UP_PERIOD}" \
    -e -o "${REPORT_DIR}" \
    ${JMETER_EXTRA_ARGS:-}

JMETER_EXIT_CODE=$?

echo ""
echo "[$(date)] JMeter finished with exit code: ${JMETER_EXIT_CODE}"

# ---------------------------------------------------------------------------
# List generated artifacts
# ---------------------------------------------------------------------------
echo ""
echo "Generated artifacts:"
echo "  JTL file    : ${JTL_FILE}"
echo "  Log file    : ${LOG_FILE}"
echo "  HTML report : ${REPORT_DIR}/index.html"
echo ""

if [ -f "${JTL_FILE}" ]; then
    SAMPLE_COUNT=$(tail -n +2 "${JTL_FILE}" | wc -l)
    echo "Total samples recorded: ${SAMPLE_COUNT}"
fi

# Write the JTL filename so downstream scripts can find it
echo "${JTL_FILE}" > "${RESULTS_DIR}/latest-jtl.txt"

exit ${JMETER_EXIT_CODE}

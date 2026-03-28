#!/bin/bash
# =============================================================================
# generate-report.sh — Generate JMeter HTML Dashboard from JTL results
# If the Docker entrypoint already created the report (-e -o), this script
# regenerates it or creates it from a standalone JTL.
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Inputs
# ---------------------------------------------------------------------------
JTL_FILE="${1:?Usage: generate-report.sh <jtl-file> [output-dir]}"
OUTPUT_DIR="${2:-$(dirname "${JTL_FILE}")/html-report}"

echo "============================================================"
echo " JMeter HTML Report Generator"
echo "============================================================"
echo " JTL File  : ${JTL_FILE}"
echo " Output Dir: ${OUTPUT_DIR}"
echo "============================================================"

# ---------------------------------------------------------------------------
# Validate JTL exists and has data
# ---------------------------------------------------------------------------
if [ ! -f "${JTL_FILE}" ]; then
    echo "ERROR: JTL file not found: ${JTL_FILE}"
    exit 1
fi

SAMPLE_COUNT=$(tail -n +2 "${JTL_FILE}" | wc -l)
if [ "${SAMPLE_COUNT}" -eq 0 ]; then
    echo "ERROR: JTL file has no samples"
    exit 1
fi

echo "Samples in JTL: ${SAMPLE_COUNT}"

# ---------------------------------------------------------------------------
# Clean previous report (JMeter requires empty output directory)
# ---------------------------------------------------------------------------
if [ -d "${OUTPUT_DIR}" ]; then
    echo "Removing previous report directory..."
    rm -rf "${OUTPUT_DIR}"
fi
mkdir -p "${OUTPUT_DIR}"

# ---------------------------------------------------------------------------
# Generate HTML dashboard via Docker
# ---------------------------------------------------------------------------
echo ""
echo "[$(date)] Generating HTML report..."
echo ""

DOCKER_IMAGE="${DOCKER_IMAGE:-jmeter-framework:latest}"

docker run --rm \
    -v "$(cd "$(dirname "${JTL_FILE}")" && pwd):/jtl:ro" \
    -v "$(cd "$(dirname "${OUTPUT_DIR}")" && pwd)/$(basename "${OUTPUT_DIR}"):/report" \
    --entrypoint jmeter \
    "${DOCKER_IMAGE}" \
    -g "/jtl/$(basename "${JTL_FILE}")" \
    -o "/report"

echo ""
echo "[$(date)] Report generation complete"

# ---------------------------------------------------------------------------
# Verify report was created
# ---------------------------------------------------------------------------
if [ -f "${OUTPUT_DIR}/index.html" ]; then
    echo "HTML report available at: ${OUTPUT_DIR}/index.html"
    FILE_COUNT=$(find "${OUTPUT_DIR}" -type f | wc -l)
    echo "Total report files: ${FILE_COUNT}"
else
    echo "WARNING: index.html not found in ${OUTPUT_DIR}"
    echo "Report generation may have failed. Check JTL file format."
    exit 1
fi

# ---------------------------------------------------------------------------
# Write outputs for GitHub Actions
# ---------------------------------------------------------------------------
if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "report-dir=${OUTPUT_DIR}" >> "${GITHUB_OUTPUT}"
fi

exit 0

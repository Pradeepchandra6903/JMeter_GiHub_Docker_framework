#!/bin/bash
# =============================================================================
# parse-results.sh — Parse JTL results and enforce quality gates
# Writes a Markdown summary table to $GITHUB_STEP_SUMMARY
# Outputs metrics to $GITHUB_OUTPUT for downstream steps
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Inputs
# ---------------------------------------------------------------------------
JTL_FILE="${1:?Usage: parse-results.sh <jtl-file>}"
RESULTS_DIR="$(dirname "${JTL_FILE}")"

# Quality gate thresholds (configurable via env vars)
MAX_ERROR_RATE="${MAX_ERROR_RATE:-1.0}"          # percent
MAX_AVG_RESPONSE_TIME="${MAX_AVG_RESPONSE_TIME:-1000}"  # ms
MAX_P95_RESPONSE_TIME="${MAX_P95_RESPONSE_TIME:-2000}"  # ms
MIN_THROUGHPUT="${MIN_THROUGHPUT:-50}"            # requests/sec

echo "============================================================"
echo " Parsing JMeter Results"
echo "============================================================"
echo " JTL File: ${JTL_FILE}"
echo ""

# ---------------------------------------------------------------------------
# Validate JTL file
# ---------------------------------------------------------------------------
if [ ! -f "${JTL_FILE}" ]; then
    echo "ERROR: JTL file not found: ${JTL_FILE}"
    exit 1
fi

TOTAL_LINES=$(tail -n +2 "${JTL_FILE}" | wc -l)
if [ "${TOTAL_LINES}" -eq 0 ]; then
    echo "ERROR: JTL file is empty (no samples recorded)"
    exit 1
fi

echo "Total samples: ${TOTAL_LINES}"
echo ""

# ---------------------------------------------------------------------------
# Parse metrics from JTL CSV
# JTL CSV columns: timeStamp,elapsed,label,responseCode,responseMessage,
#   threadName,dataType,success,failureMessage,bytes,sentBytes,grpThreads,
#   allThreads,URL,Latency,IdleTime,Connect
# ---------------------------------------------------------------------------

# Average response time (elapsed = column 2)
AVG_RESPONSE_TIME=$(awk -F',' 'NR>1 {sum+=$2; count++} END {if(count>0) printf "%.0f", sum/count; else print 0}' "${JTL_FILE}")

# P95 response time
P95_RESPONSE_TIME=$(awk -F',' 'NR>1 {times[NR-1]=$2} END {
    n=asort(times);
    idx=int(n*0.95);
    if(idx<1) idx=1;
    printf "%.0f", times[idx]
}' "${JTL_FILE}")

# P99 response time
P99_RESPONSE_TIME=$(awk -F',' 'NR>1 {times[NR-1]=$2} END {
    n=asort(times);
    idx=int(n*0.99);
    if(idx<1) idx=1;
    printf "%.0f", times[idx]
}' "${JTL_FILE}")

# Min / Max response time
MIN_RESPONSE_TIME=$(awk -F',' 'NR>1 {if(NR==2 || $2<min) min=$2} END {printf "%.0f", min}' "${JTL_FILE}")
MAX_RESPONSE_TIME=$(awk -F',' 'NR>1 {if(NR==2 || $2>max) max=$2} END {printf "%.0f", max}' "${JTL_FILE}")

# Error count and rate (success = column 8)
ERROR_COUNT=$(awk -F',' 'NR>1 && tolower($8)=="false" {count++} END {print count+0}' "${JTL_FILE}")
ERROR_RATE=$(awk -F',' 'NR>1 {total++; if(tolower($8)=="false") errors++} END {
    if(total>0) printf "%.2f", (errors/total)*100;
    else print 0
}' "${JTL_FILE}")

# Throughput (requests per second)
THROUGHPUT=$(awk -F',' 'NR>1 {
    if(NR==2) {start=$1; end=$1}
    if($1<start) start=$1;
    if($1>end) end=$1;
    count++
} END {
    duration_sec=(end-start)/1000;
    if(duration_sec>0) printf "%.2f", count/duration_sec;
    else print 0
}' "${JTL_FILE}")

# Average latency (column 15)
AVG_LATENCY=$(awk -F',' 'NR>1 && NF>=15 {sum+=$15; count++} END {if(count>0) printf "%.0f", sum/count; else print 0}' "${JTL_FILE}")

# Average connect time (column 17)
AVG_CONNECT=$(awk -F',' 'NR>1 && NF>=17 {sum+=$17; count++} END {if(count>0) printf "%.0f", sum/count; else print 0}' "${JTL_FILE}")

# Bytes received
TOTAL_BYTES=$(awk -F',' 'NR>1 && NF>=10 {sum+=$10} END {printf "%.0f", sum}' "${JTL_FILE}")
TOTAL_BYTES_MB=$(awk "BEGIN {printf \"%.2f\", ${TOTAL_BYTES}/1048576}")

echo "------------------------------------------------------------"
echo " Performance Metrics"
echo "------------------------------------------------------------"
echo " Total Samples     : ${TOTAL_LINES}"
echo " Error Count       : ${ERROR_COUNT}"
echo " Error Rate        : ${ERROR_RATE}%"
echo " Avg Response Time : ${AVG_RESPONSE_TIME} ms"
echo " P95 Response Time : ${P95_RESPONSE_TIME} ms"
echo " P99 Response Time : ${P99_RESPONSE_TIME} ms"
echo " Min Response Time : ${MIN_RESPONSE_TIME} ms"
echo " Max Response Time : ${MAX_RESPONSE_TIME} ms"
echo " Throughput        : ${THROUGHPUT} req/s"
echo " Avg Latency       : ${AVG_LATENCY} ms"
echo " Avg Connect Time  : ${AVG_CONNECT} ms"
echo " Data Transferred  : ${TOTAL_BYTES_MB} MB"
echo "------------------------------------------------------------"

# ---------------------------------------------------------------------------
# Quality Gate Evaluation
# ---------------------------------------------------------------------------
GATE_PASSED=true
GATE_FAILURES=""

# Error rate check
if awk "BEGIN {exit !(${ERROR_RATE} > ${MAX_ERROR_RATE})}"; then
    GATE_PASSED=false
    GATE_FAILURES="${GATE_FAILURES}\n- Error rate ${ERROR_RATE}% exceeds threshold ${MAX_ERROR_RATE}%"
fi

# Average response time check
if [ "${AVG_RESPONSE_TIME}" -gt "${MAX_AVG_RESPONSE_TIME}" ]; then
    GATE_PASSED=false
    GATE_FAILURES="${GATE_FAILURES}\n- Avg response time ${AVG_RESPONSE_TIME}ms exceeds threshold ${MAX_AVG_RESPONSE_TIME}ms"
fi

# P95 response time check
if [ "${P95_RESPONSE_TIME}" -gt "${MAX_P95_RESPONSE_TIME}" ]; then
    GATE_PASSED=false
    GATE_FAILURES="${GATE_FAILURES}\n- P95 response time ${P95_RESPONSE_TIME}ms exceeds threshold ${MAX_P95_RESPONSE_TIME}ms"
fi

# Throughput check
if awk "BEGIN {exit !(${THROUGHPUT} < ${MIN_THROUGHPUT})}"; then
    GATE_PASSED=false
    GATE_FAILURES="${GATE_FAILURES}\n- Throughput ${THROUGHPUT} req/s below threshold ${MIN_THROUGHPUT} req/s"
fi

echo ""
if [ "${GATE_PASSED}" = true ]; then
    echo "QUALITY GATES: ALL PASSED"
    GATE_STATUS="PASSED"
else
    echo "QUALITY GATES: FAILED"
    echo -e "${GATE_FAILURES}"
    GATE_STATUS="FAILED"
fi
echo ""

# ---------------------------------------------------------------------------
# Write GitHub Actions outputs
# ---------------------------------------------------------------------------
if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
        echo "error-rate=${ERROR_RATE}"
        echo "avg-response-time=${AVG_RESPONSE_TIME}"
        echo "p95-response-time=${P95_RESPONSE_TIME}"
        echo "p99-response-time=${P99_RESPONSE_TIME}"
        echo "throughput=${THROUGHPUT}"
        echo "total-samples=${TOTAL_LINES}"
        echo "error-count=${ERROR_COUNT}"
        echo "gate-status=${GATE_STATUS}"
    } >> "${GITHUB_OUTPUT}"
fi

# ---------------------------------------------------------------------------
# Write Markdown summary to $GITHUB_STEP_SUMMARY
# ---------------------------------------------------------------------------
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
        echo "## Performance Test Results"
        echo ""
        echo "| Metric | Value | Threshold | Status |"
        echo "|--------|-------|-----------|--------|"

        # Error rate row
        if awk "BEGIN {exit !(${ERROR_RATE} > ${MAX_ERROR_RATE})}"; then
            echo "| Error Rate | ${ERROR_RATE}% | < ${MAX_ERROR_RATE}% | :x: FAIL |"
        else
            echo "| Error Rate | ${ERROR_RATE}% | < ${MAX_ERROR_RATE}% | :white_check_mark: PASS |"
        fi

        # Avg response time row
        if [ "${AVG_RESPONSE_TIME}" -gt "${MAX_AVG_RESPONSE_TIME}" ]; then
            echo "| Avg Response Time | ${AVG_RESPONSE_TIME} ms | < ${MAX_AVG_RESPONSE_TIME} ms | :x: FAIL |"
        else
            echo "| Avg Response Time | ${AVG_RESPONSE_TIME} ms | < ${MAX_AVG_RESPONSE_TIME} ms | :white_check_mark: PASS |"
        fi

        # P95 row
        if [ "${P95_RESPONSE_TIME}" -gt "${MAX_P95_RESPONSE_TIME}" ]; then
            echo "| P95 Response Time | ${P95_RESPONSE_TIME} ms | < ${MAX_P95_RESPONSE_TIME} ms | :x: FAIL |"
        else
            echo "| P95 Response Time | ${P95_RESPONSE_TIME} ms | < ${MAX_P95_RESPONSE_TIME} ms | :white_check_mark: PASS |"
        fi

        # Throughput row
        if awk "BEGIN {exit !(${THROUGHPUT} < ${MIN_THROUGHPUT})}"; then
            echo "| Throughput | ${THROUGHPUT} req/s | > ${MIN_THROUGHPUT} req/s | :x: FAIL |"
        else
            echo "| Throughput | ${THROUGHPUT} req/s | > ${MIN_THROUGHPUT} req/s | :white_check_mark: PASS |"
        fi

        echo ""
        echo "### Additional Metrics"
        echo ""
        echo "| Metric | Value |"
        echo "|--------|-------|"
        echo "| Total Samples | ${TOTAL_LINES} |"
        echo "| Error Count | ${ERROR_COUNT} |"
        echo "| P99 Response Time | ${P99_RESPONSE_TIME} ms |"
        echo "| Min Response Time | ${MIN_RESPONSE_TIME} ms |"
        echo "| Max Response Time | ${MAX_RESPONSE_TIME} ms |"
        echo "| Avg Latency | ${AVG_LATENCY} ms |"
        echo "| Avg Connect Time | ${AVG_CONNECT} ms |"
        echo "| Data Transferred | ${TOTAL_BYTES_MB} MB |"

        echo ""
        if [ "${GATE_PASSED}" = true ]; then
            echo "> **Result: :white_check_mark: All quality gates passed**"
        else
            echo "> **Result: :x: Quality gates failed**"
            echo ">"
            echo -e "> ${GATE_FAILURES}" | sed 's/^/> /'
        fi

        echo ""
        echo "---"
        echo "*Generated by JMeter GitHub Actions Framework*"
    } >> "${GITHUB_STEP_SUMMARY}"

    echo "Summary written to \$GITHUB_STEP_SUMMARY"
fi

# ---------------------------------------------------------------------------
# Exit with failure if quality gates breached
# ---------------------------------------------------------------------------
if [ "${GATE_PASSED}" = false ]; then
    echo ""
    echo "Exiting with error: quality gates not met"
    exit 1
fi

exit 0

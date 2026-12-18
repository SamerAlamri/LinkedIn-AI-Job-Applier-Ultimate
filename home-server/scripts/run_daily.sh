#!/bin/bash
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
DIR="$HOME/agents/LinkedIn-AI-Job-Applier-Ultimate"
LOG="$DIR/logs/daily_cron.log"
RUN_LOG="/tmp/linkedin_last_run.log"
LOCK="/tmp/linkedin_applier.lock"
COUNT_FILE="$DIR/logs/daily_applied_count.txt"

cd "$DIR" || exit 1
mkdir -p "$DIR/logs"

# Load .env (secrets live here, never in this script)
if [ -f "$DIR/.env" ]; then
    set -a
    # shellcheck disable=SC1091
    source "$DIR/.env"
    set +a
fi

send_telegram() {
    local msg="$1"
    if [ -n "$TELEGRAM_BOT_TOKEN" ] && [ -n "$TELEGRAM_CHAT_ID" ]; then
        curl -sS --max-time 15 -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
            -d "chat_id=${TELEGRAM_CHAT_ID}" \
            --data-urlencode "text=${msg}" >/dev/null 2>&1
    fi
}

# Rotate the log at 5MB
if [ -f "$LOG" ] && [ "$(stat -c%s "$LOG" 2>/dev/null || echo 0)" -gt 5242880 ]; then
    mv "$LOG" "${LOG}.1"
fi

START_TS=$(date +%s)
START_TIME=$(date '+%Y-%m-%d %H:%M:%S')
TODAY=$(date '+%Y-%m-%d')
echo "===== ${START_TIME} =====" >> "$LOG"

# Server timezone check
CURRENT_TZ=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || date +%Z)
if [ "$CURRENT_TZ" != "Asia/Riyadh" ]; then
    echo "WARNING: Server timezone is '${CURRENT_TZ}', expected 'Asia/Riyadh'." >> "$LOG"
fi

# Daily application limit check
MAX_DAY=$(grep -oE "^MAX_APPLICATIONS_PER_DAY\s*=\s*[0-9]+" "$DIR/config/app_config.py" | grep -oE "[0-9]+" || echo 6)
TODAY_APPLIED=0
if [ -f "$COUNT_FILE" ]; then
    FILE_DATE=$(awk '{print $1}' "$COUNT_FILE")
    FILE_COUNT=$(awk '{print $2}' "$COUNT_FILE")
    if [ "$FILE_DATE" = "$TODAY" ]; then
        TODAY_APPLIED=${FILE_COUNT:-0}
    fi
fi

if [ "$TODAY_APPLIED" -ge "$MAX_DAY" ] && [ "${DRY_RUN:-0}" != "1" ]; then
    echo "Daily limit reached (${TODAY_APPLIED}/${MAX_DAY}). Skipping run." >> "$LOG"
    send_telegram "ℹ️ LinkedIn Bot: Daily limit reached (${TODAY_APPLIED}/${MAX_DAY}). Skipped run at ${START_TIME}."
    exit 0
fi

# Log memory at start
echo "--- Memory (Start) ---" >> "$LOG"
free -m >> "$LOG"

# Random start delay of 0-20 minutes
if [ "${SKIP_DELAY:-0}" != "1" ]; then
    DELAY=$((RANDOM % 1201))
    echo "Sleeping random delay: ${DELAY}s..." >> "$LOG"
    sleep "$DELAY"
fi

# Internet connectivity check
if ! ping -c 1 -W 5 8.8.8.8 >/dev/null 2>&1; then
    echo "ERROR: No internet connection. Skipping run." >> "$LOG"
    exit 0
fi

# Run (DRY_RUN=1 supported for testing)
if [ "${DRY_RUN:-0}" = "1" ]; then
    echo "DRY_RUN=1: Skipping main.py execution." | tee "$RUN_LOG" >> "$LOG"
    EXIT_CODE=0
else
    flock -n "$LOCK" timeout -k 30s 90m uv run python -u main.py > "$RUN_LOG" 2>&1
    EXIT_CODE=$?
    cat "$RUN_LOG" >> "$LOG"
fi

if [ "$EXIT_CODE" -eq 124 ]; then
    echo "ERROR: Process timed out after 90 minutes (exit code 124)." >> "$LOG"
elif [ "$EXIT_CODE" -eq 1 ] && [ ! -s "$RUN_LOG" ]; then
    echo "WARNING: Another instance is already running (lock busy)." >> "$LOG"
fi

echo "--- Memory (End) ---" >> "$LOG"
free -m >> "$LOG"

END_TS=$(date +%s)
DURATION=$((END_TS - START_TS))
DUR_MIN=$((DURATION / 60))
DUR_SEC=$((DURATION % 60))
echo "Finished with exit code: ${EXIT_CODE} (Duration: ${DUR_MIN}m ${DUR_SEC}s)" >> "$LOG"

# Extract stats and update the daily counter
FOUND=$(grep -oE "Successfully parsed [0-9]+ job vacancies" "$RUN_LOG" 2>/dev/null | awk '{s+=$3} END {print s+0}')
APPLIED=$(grep -oE "Applications sent: [0-9]+" "$RUN_LOG" 2>/dev/null | tail -n1 | awk '{print $3+0}')
SKIPPED=$(grep -c "Skipping " "$RUN_LOG" 2>/dev/null); SKIPPED=${SKIPPED:-0}
ERRORS=$(grep -ciE "\| ERROR |Traceback|Exception" "$RUN_LOG" 2>/dev/null); ERRORS=${ERRORS:-0}

if [ "${DRY_RUN:-0}" != "1" ]; then
    NEW_TOTAL=$((TODAY_APPLIED + ${APPLIED:-0}))
    echo "${TODAY} ${NEW_TOTAL}" > "$COUNT_FILE"
fi

SUMMARY="🤖 LinkedIn Bot Summary
🕒 Start: ${START_TIME}
⏱ Duration: ${DUR_MIN}m ${DUR_SEC}s
🔎 Found: ${FOUND:-0}
✅ Applied: ${APPLIED:-0} (Today: $((TODAY_APPLIED + ${APPLIED:-0}))/${MAX_DAY})
⏭ Skipped: ${SKIPPED:-0}
⚠️ Errors: ${ERRORS:-0}
📌 Exit Code: ${EXIT_CODE}"

send_telegram "$SUMMARY"

if [ "$EXIT_CODE" -eq 124 ]; then
    send_telegram "🚨 ALERT: LinkedIn Bot TIMED OUT after 90m (exit code 124)."
elif [ "$EXIT_CODE" -ne 0 ]; then
    send_telegram "🚨 ALERT: LinkedIn Bot FAILED with exit code ${EXIT_CODE}. Check daily_cron.log."
fi

exit "$EXIT_CODE"

#!/usr/bin/env bash

# Global failure counter incremented by each validation phase
failures=0

# Phase 1: Project Structure Validation
check_structure() {
    echo "=== Phase 1: Project Structure Validation ==="
    local required_dirs=("batches" "scripts" "tests/sample_batches")
    local required_file="tests/expected_output.txt"
    local dir

    for dir in "${required_dirs[@]}"; do
        if [[ -d "$dir" ]]; then
            echo "[PASS] Directory exists: $dir"
        else
            echo "[FAIL] Missing required directory: $dir" >&2
            failures=$((failures + 1))
        fi
    done

    if [[ -f "$required_file" ]]; then
        echo "[PASS] File exists: $required_file"
    else
        echo "[FAIL] Missing required file: $required_file" >&2
        failures=$((failures + 1))
    fi
}

# Phase 2: Script Hygiene and Bash Syntax Validation
check_scripts() {
    echo "=== Phase 2: Script Hygiene & Syntax Validation ==="
    local scripts_found=0
    local script
    local first_line

    shopt -s nullglob
    for script in scripts/*.sh; do
        scripts_found=1
        IFS= read -r first_line < "$script"

        # Verify valid bash shebang on line 1
        if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
            echo "[PASS] Valid shebang in $script"
        else
            echo "[FAIL] Invalid or missing bash shebang in $script" >&2
            failures=$((failures + 1))
        fi

        # Verify executable permission bit
        if [[ -x "$script" ]]; then
            echo "[PASS] Executable permission set on $script"
        else
            echo "[FAIL] Script is not executable: $script" >&2
            failures=$((failures + 1))
        fi

        # Verify bash syntax without executing
        if bash -n "$script"; then
            echo "[PASS] Bash syntax OK: $script"
        else
            echo "[FAIL] Bash syntax error in $script" >&2
            failures=$((failures + 1))
        fi
    done
    shopt -u nullglob

    if (( scripts_found == 0 )); then
        echo "[FAIL] No shell scripts found in scripts/" >&2
        failures=$((failures + 1))
    fi
}

# Phase 3: Secret Scanning
check_secrets() {
    echo "=== Phase 3: Secret Scanning ==="
    local matches
    local status

    matches=$(grep -rnE --exclude="check_ledger.sh" "CARD_NUMBER=|CVV=|SECRET_KEY=" batches scripts 2>&1)
    status=$?

    if (( status == 0 )); then
        echo "[FAIL] Potential hardcoded secret detected:" >&2
        echo "$matches" >&2
        failures=$((failures + 1))
    elif (( status == 1 )); then
        echo "[PASS] No hardcoded secrets found in batches/ or scripts/"
    else
        echo "[FAIL] Secret scan command failed: $matches" >&2
        failures=$((failures + 1))
    fi
}

# Phase 4: CSV Schema Validation
check_batches() {
    echo "=== Phase 4: CSV Schema Validation ==="
    local csv_found=0
    local csv_file
    local line_num
    local row_errors=0
    local tx_id category status amount extra

    shopt -s nullglob
    for csv_file in batches/*.csv; do
        csv_found=1

        if [[ ! -s "$csv_file" ]]; then
            echo "[FAIL] CSV file is empty or missing: $csv_file" >&2
            failures=$((failures + 1))
            continue
        fi

        line_num=0
        while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id$category$status$amount$extra" ]]; do
            line_num=$((line_num + 1))

            # Verify exactly 4 columns with non-empty tx_id and category
            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                echo "[FAIL] $csv_file:$line_num - Expected exactly 4 comma-separated columns" >&2
                row_errors=$((row_errors + 1))
                continue
            fi

            # Verify valid transaction status
            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] $csv_file:$line_num - Invalid status '$status'" >&2
                row_errors=$((row_errors + 1))
            fi

            # Verify positive integer amount
            if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
                echo "[FAIL] $csv_file:$line_num - Invalid amount '$amount'" >&2
                row_errors=$((row_errors + 1))
            fi
        done < "$csv_file"
    done
    shopt -u nullglob

    if (( csv_found == 0 )); then
        echo "[FAIL] No CSV files found in batches/" >&2
        failures=$((failures + 1))
    elif (( row_errors > 0 )); then
        failures=$((failures + row_errors))
    else
        echo "[PASS] All batch CSV files passed schema validation"
    fi
}

# Phase 5: Automated Functional Testing with diff -u
check_functional_test() {
    echo "=== Phase 5: Functional Testing (diff -u) ==="

    if [[ ! -x "scripts/generate_ledger.sh" ]]; then
        echo "[FAIL] Cannot run functional test: scripts/generate_ledger.sh is not executable" >&2
        failures=$((failures + 1))
        return
    fi

    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "[PASS] Functional test output matches tests/expected_output.txt"
    else
        echo "[FAIL] Functional test output differs from tests/expected_output.txt" >&2
        failures=$((failures + 1))
    fi
}

# Run all 5 CI Quality Gate phases
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo "========================================"
if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi

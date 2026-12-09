#!/usr/bin/env bash

# Target directory containing CSV batch files (defaults to "batches")
target_dir="${1:-batches}"

# Student-specific configuration (ID: 241008650, last digit: 0 -> limit: 500)
maintainer_id="241008650"
high_value_limit=500
CARD_NUMBER=4111-2222-3333-4444

# Validate that the target directory exists
if [[ ! -d "$target_dir" ]]; then
    echo "Error: Directory '$target_dir' does not exist." >&2
    exit 1
fi

# Collect all CSV files in the target directory
shopt -s nullglob
csv_files=("$target_dir"/*.csv)
shopt -u nullglob

if (( ${#csv_files[@]} == 0 )); then
    echo "Error: No CSV files found in '$target_dir'." >&2
    exit 1
fi

# Overall summary counters
total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0

# Per-category summary associative arrays
declare -A cat_tx
declare -A cat_approved
declare -A cat_issues

# Process every CSV file line by line
for filepath in "${csv_files[@]}"; do
    while IFS=, read -r tx_id category status amount || [[ -n "$tx_id" ]]; do
        # Skip empty lines if any exist
        [[ -z "$tx_id" ]] && continue

        # Increment total and per-category transaction counts
        total_tx=$((total_tx + 1))
        cat_tx["$category"]=$(( ${cat_tx["$category"]:-0} + 1 ))

        # Track approved dollar volume and flagged/declined issues
        if [[ "$status" == "APPROVED" ]]; then
            approved_volume=$((approved_volume + amount))
            cat_approved["$category"]=$(( ${cat_approved["$category"]:-0} + amount ))
        elif [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
            total_issues=$((total_issues + 1))
            cat_issues["$category"]=$(( ${cat_issues["$category"]:-0} + 1 ))
        fi

        # Count high-value transactions strictly greater than the limit
        if (( amount > high_value_limit )); then
            high_value_tx=$((high_value_tx + 1))
        fi
    done < "$filepath"
done

# Print Markdown audit report header
echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: $maintainer_id"
echo "-Total Transactions: $total_tx"
echo "-Approved Volume: \$$approved_volume"
echo "-Flagged or Declined: $total_issues"
echo "-High-Value Transactions (>$high_value_limit): $high_value_tx"
echo ""
echo "## Breakdown by Category"

# Print per-category breakdown sorted alphabetically for deterministic output
for category in "${!cat_tx[@]}"; do
    tx_count="${cat_tx["$category"]:-0}"
    app_vol="${cat_approved["$category"]:-0}"
    issue_count="${cat_issues["$category"]:-0}"

    if (( issue_count > 0 )); then
        badge="[REVIEW]"
    else
        badge="[CLEAR]"
    fi

    echo "-${category}: ${tx_count} transactions (\$${app_vol} approved, ${issue_count} issues) ${badge}"
done | sort

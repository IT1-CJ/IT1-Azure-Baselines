#!/bin/bash
# ============================================================
# Discovery: Historical Spend + Growth Trend
# ============================================================
# Read-only. Run before deploying budgets to size them properly.
#
# Output per subscription:
#   - 90-day total actual spend
#   - Average monthly spend (90d / 3)
#   - Month-over-month growth rate (last month vs month before)
#   - Suggested budget (avg × 1.25, rounded to nearest $100)
#
# Note: az consumption usage list can return $0 even with real
# spend — this is a Microsoft.Consumption permissions issue.
# If you see zeros, check Cost Management in the portal and
# enter the numbers manually into 02-deploy-budgets.sh.
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"

TARGET_SUBSCRIPTION_ID=""
# ============================

echo "=================================================="
echo " Historical Spend Discovery"
echo " Client: $CLIENT_NAME ($CLIENT_PREFIX)"
echo "=================================================="
echo ""

# Date ranges — works on both Linux (Cloud Shell) and macOS
now=$(date -u +%Y-%m-%d)
d90=$(date -u -d '90 days ago' +%Y-%m-%d 2>/dev/null || date -u -v-90d +%Y-%m-%d)
d60=$(date -u -d '60 days ago' +%Y-%m-%d 2>/dev/null || date -u -v-60d +%Y-%m-%d)
d30=$(date -u -d '30 days ago' +%Y-%m-%d 2>/dev/null || date -u -v-30d +%Y-%m-%d)

echo "Date ranges:"
echo "  90-day window: $d90 → $now"
echo "  Month 1 (oldest): $d90 → $d60"
echo "  Month 2 (middle): $d60 → $d30"
echo "  Month 3 (recent): $d30 → $now"
echo ""

if [ -n "$TARGET_SUBSCRIPTION_ID" ]; then
  SUBS="$TARGET_SUBSCRIPTION_ID"
else
  SUBS=$(az account list --query "[?state=='Enabled'].id" -o tsv)
fi

printf "%-38s %12s %12s %12s %10s %16s\n" \
  "Subscription" "Total 90d" "Avg/Mo" "Recent Mo" "Growth%" "Suggested Budget"
printf "%-38s %12s %12s %12s %10s %16s\n" \
  "-----------------------------------" "-----------" "-----------" "-----------" "---------" "---------------"

for sub in $SUBS; do
  az account set --subscription "$sub" 2>/dev/null
  subname=$(az account show --query name -o tsv)
  # Truncate long names for display
  subname_short=$(echo "$subname" | cut -c1-37)

  # Pull spend for each period
  total90=$(az consumption usage list \
    --start-date "${d90}T00:00:00Z" \
    --end-date "${now}T00:00:00Z" \
    --query "[].pretaxCost" -o tsv 2>/dev/null \
    | awk '{sum+=$1} END {printf "%.2f", sum+0}')

  month1=$(az consumption usage list \
    --start-date "${d90}T00:00:00Z" \
    --end-date "${d60}T00:00:00Z" \
    --query "[].pretaxCost" -o tsv 2>/dev/null \
    | awk '{sum+=$1} END {printf "%.2f", sum+0}')

  month3=$(az consumption usage list \
    --start-date "${d30}T00:00:00Z" \
    --end-date "${now}T00:00:00Z" \
    --query "[].pretaxCost" -o tsv 2>/dev/null \
    | awk '{sum+=$1} END {printf "%.2f", sum+0}')

  total90=${total90:-0}
  month1=${month1:-0}
  month3=${month3:-0}

  avg=$(awk "BEGIN {printf \"%.2f\", $total90 / 3}")

  # Growth rate: (recent month - oldest month) / oldest month * 100
  growth=$(awk "BEGIN {
    if ($month1 > 0)
      printf \"%.1f\", (($month3 - $month1) / $month1) * 100
    else
      print \"N/A\"
  }")

  # Suggested budget: avg * 1.25 rounded up to nearest $100, floor $500
  suggested=$(awk "BEGIN {
    raw = $avg * 1.25
    rounded = int((raw + 99.99) / 100) * 100
    if (rounded < 500) rounded = 500
    print rounded
  }")

  printf "%-38s \$%11s \$%11s \$%11s %9s%% \$%15s\n" \
    "$subname_short" "$total90" "$avg" "$month3" "$growth" "$suggested"
done

echo ""
echo "════════════════════════════════════════════════════════════════════════════════"
echo ""
echo "Suggested budget = (90-day avg monthly) × 1.25, rounded up to nearest \$100"
echo "Floor: \$500 minimum for any subscription."
echo ""
echo "Growth% = (most recent month - oldest month) / oldest month"
echo "  Positive = spend is trending up — consider a higher buffer"
echo "  Negative = spend is trending down or one-time cost in oldest month"
echo ""
echo "If all subs show \$0 but there's known spend, check:"
echo "  Cost Management → Cost analysis → Last 3 months"
echo "  Then enter amounts manually in 02-deploy-budgets.sh"
echo ""
echo "Copy these values into the BUDGETS array in 02-deploy-budgets.sh:"
echo ""

for sub in $SUBS; do
  az account set --subscription "$sub" 2>/dev/null
  subname=$(az account show --query name -o tsv)

  total90=$(az consumption usage list \
    --start-date "${d90}T00:00:00Z" \
    --end-date "${now}T00:00:00Z" \
    --query "[].pretaxCost" -o tsv 2>/dev/null \
    | awk '{sum+=$1} END {printf "%.2f", sum+0}')

  total90=${total90:-0}
  avg=$(awk "BEGIN {printf \"%.2f\", $total90 / 3}")
  suggested=$(awk "BEGIN {
    raw = $avg * 1.25
    rounded = int((raw + 99.99) / 100) * 100
    if (rounded < 500) rounded = 500
    print rounded
  }")

  echo "  BUDGETS[\"$subname\"]=$suggested"
done

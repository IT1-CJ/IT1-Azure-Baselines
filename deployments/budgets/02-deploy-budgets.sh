#!/bin/bash
# ============================================================
# Deploy: Monthly Budgets with Actual + Forecast Alerts
# ============================================================
# Creates one budget per subscription with three thresholds:
#   - 80% actual   → notify when approaching limit
#   - 100% actual  → notify when exceeded
#   - 100% forecast → notify when projected to exceed by month-end
#
# Sizing: run 01-discover-historical-spend.sh first and copy
# the suggested BUDGETS values from its output.
#
# Idempotent: uses REST PUT — re-running updates the budget
# in place rather than creating a duplicate.
#
# Forecast alerts require ~30 days of spend history to function.
# They deploy successfully but won't fire on brand-new subs.
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"
ALERT_EMAIL="alerts@example.com"

TARGET_SUBSCRIPTION_ID=""

# Per-subscription monthly budgets in USD.
# Keys must match the exact subscription display name.
# Run 01-discover-historical-spend.sh to size these.
declare -A BUDGETS
BUDGETS["XXX-Prod"]=${BUDGETS["XXX-Prod"]:-5000}
BUDGETS["XXX-Platform-Identity"]=500
BUDGETS["XXX-Platform-Mgmt"]=500
BUDGETS["XXX-Platform-Security"]=500
# Add more subs as needed:
# BUDGETS["Another-Sub-Name"]=2000
# ============================

BUDGET_NAME="${CLIENT_PREFIX}-Budget-Monthly"

# Time period: first of current month → 5 years out (Azure maximum)
START_DATE=$(date -u +%Y-%m-01)
END_DATE=$(date -u -d "$START_DATE +5 years" +%Y-%m-01 2>/dev/null \
           || date -u -v+5y -j -f "%Y-%m-%d" "$START_DATE" +%Y-%m-01)

echo "=================================================="
echo " Budget Deployment"
echo " Client:     $CLIENT_NAME ($CLIENT_PREFIX)"
echo " Budget:     $BUDGET_NAME"
echo " Email:      $ALERT_EMAIL"
echo " Period:     $START_DATE → $END_DATE"
echo " Thresholds: 80% actual, 100% actual, 100% forecast"
echo "=================================================="
echo ""

if [ -n "$TARGET_SUBSCRIPTION_ID" ]; then
  SUBS="$TARGET_SUBSCRIPTION_ID"
  echo "Mode: single subscription ($TARGET_SUBSCRIPTION_ID)"
else
  SUBS=$(az account list --query "[?state=='Enabled'].id" -o tsv)
  echo "Mode: all enabled subscriptions"
fi
echo ""

for sub in $SUBS; do
  az account set --subscription "$sub" 2>/dev/null
  subname=$(az account show --query name -o tsv)

  echo "──────────────────────────────────────────────────"
  echo "Subscription: $subname"

  amount=${BUDGETS[$subname]}
  if [ -z "$amount" ]; then
    echo "⚠ Skipping — no budget amount defined for '$subname'"
    echo "  Add this to the BUDGETS array:"
    echo "    BUDGETS[\"$subname\"]=AMOUNT"
    echo ""
    continue
  fi

  echo "Amount:       \$$amount/month"
  echo "Deploying..."

  cat > /tmp/it1-budget-body.json <<EOF
{
  "properties": {
    "category": "Cost",
    "amount": $amount,
    "timeGrain": "Monthly",
    "timePeriod": {
      "startDate": "${START_DATE}T00:00:00Z",
      "endDate": "${END_DATE}T00:00:00Z"
    },
    "notifications": {
      "Actual_GreaterThan_80_Percent": {
        "enabled": true,
        "operator": "GreaterThan",
        "threshold": 80,
        "thresholdType": "Actual",
        "contactEmails": ["$ALERT_EMAIL"],
        "locale": "en-us"
      },
      "Actual_GreaterThan_100_Percent": {
        "enabled": true,
        "operator": "GreaterThan",
        "threshold": 100,
        "thresholdType": "Actual",
        "contactEmails": ["$ALERT_EMAIL"],
        "locale": "en-us"
      },
      "Forecast_GreaterThan_100_Percent": {
        "enabled": true,
        "operator": "GreaterThan",
        "threshold": 100,
        "thresholdType": "Forecasted",
        "contactEmails": ["$ALERT_EMAIL"],
        "locale": "en-us"
      }
    }
  }
}
EOF

  result=$(az rest \
    --method PUT \
    --uri "https://management.azure.com/subscriptions/${sub}/providers/Microsoft.Consumption/budgets/${BUDGET_NAME}?api-version=2023-05-01" \
    --body @/tmp/it1-budget-body.json 2>&1)

  if echo "$result" | grep -q '"name"'; then
    current_spend=$(echo "$result" | \
      python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('properties',{}).get('currentSpend',{}).get('amount','N/A'))" 2>/dev/null || echo "N/A")
    echo "✓ Deployed — current spend: \$$current_spend"
  else
    echo "✗ Failed:"
    echo "$result" | head -10
  fi
  echo ""
done

rm -f /tmp/it1-budget-body.json

echo "══════════════════════════════════════════════════"
echo " Budget deployment complete"
echo "══════════════════════════════════════════════════"
echo ""
echo "Verify:"
echo "  for sub in \$(az account list --query \"[?state=='Enabled'].id\" -o tsv); do"
echo "    az account set --subscription \"\$sub\""
echo "    az rest --method GET \\"
echo "      --uri \"https://management.azure.com/subscriptions/\${sub}/providers/Microsoft.Consumption/budgets?api-version=2023-05-01\" \\"
echo "      | python3 -c \"import sys,json; [print(b['name'], b['properties']['amount'], b.get('properties',{}).get('currentSpend',{}).get('amount','?')) for b in json.load(sys.stdin).get('value',[])]\" 2>/dev/null"
echo "  done"

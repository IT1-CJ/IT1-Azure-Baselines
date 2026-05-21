# Budgets Baseline

Two scripts: discover what subscriptions are currently spending, then deploy monthly budgets with alert thresholds.

---

## Scripts

### `01-discover-historical-spend.sh`
Read-only. Pulls 90-day actual spend per subscription and outputs:
- Total 90-day cost
- Average monthly cost
- Simple growth rate (month-over-month trend)
- Suggested budget (avg × 1.25, rounded to nearest $100)

Use this output to fill in the `BUDGETS` associative array in `02-deploy-budgets.sh`.

### `02-deploy-budgets.sh`
Deploys a monthly budget per subscription with three alert thresholds:
- **80% actual** — approaching limit, investigate spend
- **100% actual** — budget exceeded
- **100% forecast** — projected to exceed by month-end (requires ~30 days of spend data)

Uses REST API directly (not `az consumption budget`) — the CLI commands have inconsistent behavior across CLI versions.

---

## Variables

```bash
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"
ALERT_EMAIL="alerts@client.com"
TARGET_SUBSCRIPTION_ID=""

# Per-subscription budget amounts (USD/month)
declare -A BUDGETS
BUDGETS["Sub-Name-From-Portal"]=5000
BUDGETS["Another-Sub"]=500
```

The `BUDGETS` array keys must match the **exact subscription display name** from `az account show --query name`.

---

## Sizing guidance

- Use `01-discover-historical-spend.sh` output as your baseline
- Suggested formula: (90-day avg monthly) × 1.25, round to nearest $100
- Use a **$500 floor** for low-spend or new subs — a $20 budget produces constant noise from normal Azure overhead
- After 60–90 days of data you can tighten the forecast threshold

---

## Verify after deployment

```bash
for sub in $(az account list --query "[?state=='Enabled'].id" -o tsv); do
  az account set --subscription "$sub"
  az rest --method GET \
    --uri "https://management.azure.com/subscriptions/${sub}/providers/Microsoft.Consumption/budgets?api-version=2023-05-01" \
    | jq '.value[] | {name: .name, amount: .properties.amount, current: .properties.currentSpend}'
done
```

---

## Idempotency

`02-deploy-budgets.sh` uses REST PUT — safe to re-run, updates the existing budget in place rather than creating a duplicate.

---

## Forecast alerts caveat

The `Forecasted` threshold type requires enough historical data for Azure to build a model. On brand-new subscriptions or subs with < 30 days of spend, the forecast alert deploys but won't fire until enough data accumulates. This is normal Azure behavior, not a script bug.

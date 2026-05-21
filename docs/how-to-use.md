# How to Use

## Prerequisites

- **Azure Cloud Shell (bash)** — recommended. All scripts are designed for bash and use `az` CLI.
- `jq` — required for the firewall script. Cloud Shell has it. On macOS: `brew install jq`.
- Client authorization in writing before running anything in `deployments/`.

---

## Quickstart

1. Open the script you want to run
2. Edit the variables at the top (`CLIENT_PREFIX`, `CLIENT_NAME`, `ALERT_EMAIL`, etc.)
3. Copy the entire script into Azure Cloud Shell
4. Run

---

## Standard variables (all scripts)

```bash
CLIENT_PREFIX="XXX"                    # 3–5 letter code — used in resource names
CLIENT_NAME="Client Full Name"         # Full name — used in descriptions only
ALERT_EMAIL="alerts@client.com"        # All alert and budget emails go here

# Target scope:
# - Empty string → loops ALL enabled subscriptions in the current tenant
# - Subscription ID → targets only that subscription
TARGET_SUBSCRIPTION_ID=""
```

### Single subscription example

```bash
TARGET_SUBSCRIPTION_ID="a1b2c3d4-0000-0000-0000-000000000000"
```

Find subscription IDs:
```bash
az account list --query "[].{Name:name, ID:id}" -o table
```

---

## Firewall-specific variables

```bash
POLICY_NAME="fwp-hub-westus3"          # firewall policy name
POLICY_RG="rg-hub-westus3"             # policy resource group
POLICY_SUB_ID="00000000-..."           # subscription containing the policy

SOURCES="10.150.0.0/22 10.151.0.0/16" # space-separated VNet CIDRs
```

Find VNet ranges:
```bash
az network vnet list --query "[].{VNet:name, CIDR:join(',', addressSpace.addressPrefixes)}" -o table
```

---

## Budget variables

```bash
declare -A BUDGETS
BUDGETS["Exact-Sub-Display-Name"]=5000   # must match portal display name exactly
BUDGETS["Another-Sub"]=500
```

Find exact subscription display names:
```bash
az account list --query "[].name" -o tsv
```

---

## Deployment order (full baseline on a new engagement)

```
Step 1 — Alerts
  alerts/01-deploy-action-groups.sh
  alerts/02-deploy-activity-log-alerts.sh
  alerts/03-deploy-metric-alerts.sh

Step 2 — Budgets
  budgets/01-discover-historical-spend.sh   ← read-only, review output
  budgets/02-deploy-budgets.sh              ← update BUDGETS array first

Step 3 — Firewall (only if firewall exists and is Premium SKU)
  firewall/01-enable-premium-features.sh
  firewall/02-deploy-baseline-rules.sh
```

---

## Before deploying: checklist

**1. Confirm tenant context**
```bash
az account list --query "[].{Name:name, ID:id, State:state}" -o table
```
Previous client subscriptions showing up = wrong tenant. Run `az logout` then `az login`.

**2. Check for Terraform management**
```bash
az resource list \
  --query "[?tags.deployed_by == 'terraform'].{Name:name, Type:type}" -o table
```
Terraform-managed environments may overwrite CLI-deployed resources on next `terraform apply`. Get written acknowledgement or skip and produce recommendation docs.

**3. Confirm client authorization**
Get written sign-off before deploying. Keep a record of who authorized and when.

---

## Cloud Shell paste tip

For large scripts, paste via heredoc to avoid terminal mangling:
```bash
cat > /tmp/script.sh <<'EOF'
[paste script content here — single quotes around EOF prevent variable expansion]
EOF
bash /tmp/script.sh
```

---

## Re-running a script (idempotency)

| Script | Re-run behavior |
|---|---|
| Action groups | Existing groups skipped |
| Activity log alerts | Existing alerts skipped with `⚠` |
| Metric alerts | Existing alerts skipped with `⚠` |
| Budgets | PUT — updates in place |
| Firewall Premium features | Update — safe |
| Firewall rules | Exits unless `ALLOW_OVERWRITE="true"` |

---

## Partial baseline (alerts only)

If the client doesn't have a firewall or you're time-limited:
```
alerts/01-deploy-action-groups.sh
alerts/02-deploy-activity-log-alerts.sh
```
Done in ~3 minutes. Activity log alerts are free.

---

## Troubleshooting

**"No subscriptions enabled"**
Run `az login`. Check `az account list`.

**Metric alerts say "already exists" for a new client**
The alert might be leftover from a previous deployment with the same `CLIENT_PREFIX`. Either use a different prefix or delete the old alerts first.

**Firewall rule group fails partway through (old scripts)**
The new `02-deploy-baseline-rules.sh` uses a single REST PUT and is atomic — it either fully succeeds or fully fails. If it fails, check the error output and check that the policy exists and is Premium SKU.

**Budget deployment returns empty result**
Check that you have `Microsoft.Consumption/budgets/write` on the subscription. This permission is sometimes missing on sub-level service principals.

**Metric alert says "target resource region required"**
This shouldn't happen with the current scripts — they auto-discover regions. If you see it, it usually means the resource type discovery query returned empty. Check that you have read access on the subscription.

**All spend shows $0 on discovery script**
Check `Microsoft.Consumption` permissions. If those are fine, pull numbers from the portal (Cost Management → Cost analysis) and enter them manually in `02-deploy-budgets.sh`.

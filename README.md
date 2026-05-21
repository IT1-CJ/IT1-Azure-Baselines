# IT1 Azure Baselines

Bash scripts for deploying Azure baseline controls on client engagements. Each section is self-contained and ready to paste into Azure Cloud Shell.

**These scripts deploy real resources — confirm client authorization before running anything in `deployments/`.**

---

## Sections

| Folder | What it deploys | Run time |
|---|---|---|
| [`deployments/alerts/`](deployments/alerts/README.md) | Action groups + activity log alerts (governance, security, delete tracking) + metric alerts (High/Critical for VMs, SQL, gateways) | 5–10 min |
| [`deployments/budgets/`](deployments/budgets/README.md) | Monthly cost budgets with 80% actual + 100% actual + 100% forecast alerts | 3–5 min |
| [`deployments/firewall/`](deployments/firewall/README.md) | Azure Firewall Premium features + baseline rule collection group (network + app rules, explicit deny-all) | 2–4 min |

---

## Standard variables

Every script uses these at the top:

```bash
CLIENT_PREFIX="XXX"                    # 3–5 letter code used in resource names (e.g. "PTR", "ACME")
CLIENT_NAME="Client Full Name"         # Full name used in descriptions and tags
ALERT_EMAIL="alerts@client.com"        # All alert and budget notifications go here

# Leave empty to loop ALL enabled subscriptions in the tenant.
# Set to a specific subscription ID to target only that one.
TARGET_SUBSCRIPTION_ID=""
```

With `CLIENT_PREFIX="ACME"` resource names become:
- `ACME-AlertGroup-Email`
- `ACME-Alert-VMDeleted`, `ACME-Alert-ServiceHealth`, etc.
- `ACME-Budget-Monthly`
- `ACME-Baseline` (firewall rule collection group)

---

## Deployment order (full baseline)

```
alerts/01-deploy-action-groups.sh           ← deploy first, others depend on it
alerts/02-deploy-activity-log-alerts.sh
alerts/03-deploy-metric-alerts.sh

budgets/01-discover-historical-spend.sh     ← review output, then fill in BUDGETS array
budgets/02-deploy-budgets.sh

firewall/01-enable-premium-features.sh      ← skip if no firewall or Basic SKU
firewall/02-deploy-baseline-rules.sh
```

---

## Before running anything

**Confirm tenant context:**
```bash
az account list --query "[].{Name:name, ID:id, State:state}" -o table
```
If you see a previous client's subscriptions, run `az logout` then `az login`.

**Check for Terraform-managed resources:**
```bash
az resource list --query "[?tags.deployed_by != null].{Name:name, Tag:tags.deployed_by}" -o table
```
Resources tagged `deployed_by: terraform` may be overwritten on the next `terraform apply`. See the Terraform note in each section's README.

---

## Idempotency

| Section | Behavior on re-run |
|---|---|
| Action groups | Existing groups skipped |
| Activity log alerts | Existing alerts skipped with warning |
| Metric alerts | Existing alerts skipped with warning |
| Budgets | PUT semantics — re-run updates in place |
| Firewall premium features | Safe to re-run (update call) |
| Firewall rule collection group | Existence-checked; prompts before overwriting |

---

## What's NOT in this repo

- **Export / audit scripts** — read-only data collection lives in a separate repo
- **Conditional Access / Entra ID policies** — require Global Admin, done via Entra admin center
- **Terraform modules** — these scripts are CLI-only
- **Defender for Cloud plan enablement** — client-specific; handled per engagement
- **TLS inspection** — requires Key Vault + cert chain; separate workflow

---

## License

MIT

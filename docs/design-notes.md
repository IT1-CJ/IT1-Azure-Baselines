# Design Notes

Context for why these scripts are shaped the way they are. Useful when extending them or deciding whether they fit a given client.

---

## Activity log alerts

### Why activity log and not metric or log search alerts?

Activity log alerts are **free**. Metric alerts cost ~$0.10/rule/month. Log search alerts cost more and require pre-configured queries.

For governance, change-tracking, and deletion events, activity log alerts cover the requirement at zero recurring cost. This makes the baseline easy to defend in audit deliverables.

### Why these 18 alerts and not more?

The set balances coverage against noise:

- **Governance (4):** Role/policy creates and deletes catch the "who changed what" events auditors care most about
- **Network change tracking (3):** NSG and route table changes are high blast-radius and often happen outside change windows
- **Critical deletions (11):** Resources whose deletion constitutes an incident. VM deletion is **not** included — VM churn is normal and would generate constant noise

VM *metric* alerts (CPU, memory) live in `03-deploy-metric-alerts.sh` instead.

### Why a dedicated helper function for alert deployment?

The `deploy_alert()` function reduces repetition and makes the alert list scannable. Each alert is one `deploy_alert` call with a name, description, and condition. Adding new alerts is a one-liner.

---

## Metric alerts

### Why are metric alerts separate from activity log alerts?

Different cost model (metric alerts cost money), different failure mode (metric alerts have a small data delay), and different configuration surface (region scoping). Keeping them separate lets you deploy only activity log alerts on cost-sensitive engagements.

### Why per-region alert rules?

Azure subscription-scoped metric alerts require a target region. The scripts discover which regions have each resource type and create one alert per region. This is more accurate than hard-coding regions and avoids creating unnecessary rules.

### Severity mapping

| Severity | Label | Meaning |
|---|---|---|
| 0 | Critical | Immediate action required (service down, security breach) |
| 1 | High | Investigate soon (performance degradation, risk of incident) |
| 2 | Warning | Awareness only (trending toward a problem) |

---

## Budgets

### Why REST API instead of `az consumption budget create`?

The CLI budget commands have been inconsistent across CLI versions — some versions don't support `Forecasted` threshold types, others serialize the body incorrectly. REST PUT is what Microsoft's own documentation uses and is consistently reliable.

### Why a $500 floor?

A $20 budget on a Platform sub will alert constantly on normal Azure overhead (Defender, storage transactions, network egress). $500 is a "something has gone seriously wrong" signal, not natural variance.

### Why 5-year end date?

Azure budgets require an end date; maximum is 5 years. Shorter dates risk the budget silently expiring mid-engagement. After 5 years, re-run the script.

### Why 80%/100% actual + 100% forecast as defaults?

80/100 actual thresholds are conservative. Most clients don't have clear variance expectations early in an engagement, so 50% would fire constantly. After 60–90 days, tighten to 50/80/100.

100% forecast is useful because it fires before actual overrun — it gives time to investigate and course-correct. It won't work on new subs (needs 30 days of data) but deploys cleanly and activates automatically once data accumulates.

---

## Firewall — why a single REST PUT?

### The problem with sequential CLI calls

The original approach called `az network firewall policy rule-collection-group collection add-filter-collection` once per rule collection — 10+ calls total. Problems:

1. Each call takes 10–30 seconds; the full deploy takes 3–5 minutes
2. If any call fails (timeout, transient API error, wrong priority), the group is left in a partial state
3. Recovering from partial state requires manual inspection and cleanup
4. The full rule structure is spread across 10+ CLI calls, making it hard to read

### The fix

A single `az rest --method PUT` with the full JSON body deploys the entire group atomically. One call, one success/failure. The full rule structure is visible in one JSON block.

### Why the existence check with ALLOW_OVERWRITE?

The REST PUT replaces the entire rule collection group. If a client has manually added rules after the initial deploy, re-running without checking would silently destroy those additions. The existence check + `ALLOW_OVERWRITE` flag makes that decision explicit.

### Why explicit deny-all at priority 65000?

Azure Firewall's implicit deny is not logged. An explicit deny-all at priority 65000 creates a log entry for every blocked connection — critical for incident response and compliance reporting. The slight extra cost in rule evaluation is worth it.

### Why FQDN application rules instead of service tag allows?

Service tags (e.g., `AzureCloud:443`) allow all Azure traffic on port 443. That's extremely broad. Premium SKU FQDN rules allow specific FQDNs — `management.azure.com` instead of all of `AzureCloud`. This is a real security improvement and also provides a cleaner audit trail in firewall logs.

### Why no DNAT rules?

DNAT publishes inbound services through the firewall's public IP. Most ALZ baselines don't need inbound publishing. Modern practice uses Application Gateway or Front Door for L7 publishing, with DNAT reserved for break-glass cases (RDP/SSH). DNAT belongs in a separate, narrow rule collection group, not the baseline.

---

## Naming conventions

| Variable | Example | Used for |
|---|---|---|
| `CLIENT_PREFIX` | `ACME` | Resource names (must be short, no spaces) |
| `CLIENT_NAME` | `Acme Corporation` | Descriptions and tags only |

Resource names follow `{PREFIX}-{Type}-{Qualifier}`:
- `ACME-AlertGroup-Email`
- `ACME-Alert-VMDeleted`
- `ACME-MetricAlert-VM-CriticalCPU-westus3`
- `ACME-Budget-Monthly`
- `ACME-Baseline` (firewall group)

This makes resources trivially filterable and bulk-deletable by prefix.

---

## What's not included and why

**Conditional Access policies** — require Entra ID Global Admin, live in Entra admin center, not ARM.

**Defender for Cloud plan enablement** — client-specific cost decision. Some clients want Defender for Servers Plan 2 everywhere; others only want it on specific subs. Handle per engagement.

**Diagnostic settings** — the full set of resource types needing diagnostic settings is large and varies by environment. A general script would either be too broad or miss key resources.

**Policy initiative assignments** — depends on compliance regime (CIS, NIST, ISO, PCI). Generic assignments tend to be misaligned. Recommend via portal or Terraform.

**TLS inspection** — requires Key Vault + managed identity + CA cert. Separate per-client workflow.

**Export/audit scripts** — read-only data collection lives in a separate repo.

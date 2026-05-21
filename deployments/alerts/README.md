# Alerts Baseline

Three scripts that together give full alert coverage: a shared action group, activity log alerts for governance and resource deletion, and metric-based High/Critical alerts for running workloads.

---

## Scripts

### `01-deploy-action-groups.sh`
Creates one action group per subscription pointing to the alert email. All other alert scripts route through this group. **Run this first.**

### `02-deploy-activity-log-alerts.sh`
Deploys activity log alert rules. These are **free** — no per-rule cost.

**Governance (4 alerts)**
- Service Health incidents
- Role assignment created (privilege escalation)
- Policy assignment created
- Policy assignment deleted (governance bypass)

**Network change tracking (3 alerts)**
- NSG rule created/modified
- NSG rule deleted
- Route table modified

**Critical resource deletions (11 alerts)**
| Resource | Alert name |
|---|---|
| Virtual Machine | `{PREFIX}-Alert-VMDeleted` |
| SQL Server | `{PREFIX}-Alert-SQLServerDeleted` |
| SQL Database | `{PREFIX}-Alert-SQLDatabaseDeleted` |
| Key Vault | `{PREFIX}-Alert-KeyVaultDeleted` |
| Storage Account | `{PREFIX}-Alert-StorageAccountDeleted` |
| Azure Firewall | `{PREFIX}-Alert-FirewallDeleted` |
| Virtual Network | `{PREFIX}-Alert-VNetDeleted` |
| NSG | `{PREFIX}-Alert-NSGDeleted` |
| Public IP | `{PREFIX}-Alert-PublicIPDeleted` |
| VNet Gateway | `{PREFIX}-Alert-VNetGatewayDeleted` |
| Application Gateway | `{PREFIX}-Alert-AppGatewayDeleted` |

### `03-deploy-metric-alerts.sh`
Deploys metric-based alerts for running resource health. These have a small cost (~$0.10/rule/month).

The script auto-discovers which regions have each resource type and creates one alert per region (subscription-scoped metric alerts require a region).

**Virtual Machines**
| Metric | Threshold | Severity |
|---|---|---|
| CPU % | > 90% for 5 min | 0 — Critical |
| CPU % | > 80% for 15 min | 1 — High |
| Available Memory | < 1 GB for 5 min | 0 — Critical |
| OS Disk IOPS Consumed % | > 95% for 5 min | 1 — High |

**SQL Database (PaaS)**
| Metric | Threshold | Severity |
|---|---|---|
| DTU consumption % | > 90% for 5 min | 0 — Critical |
| DTU consumption % | > 80% for 15 min | 1 — High |
| Storage % | > 85% for 15 min | 1 — High |
| Failed connections | > 5 per 5 min | 2 — Warning |
| Deadlocks | ≥ 1 per 5 min | 2 — Warning |

**Application Gateway**
| Metric | Threshold | Severity |
|---|---|---|
| Unhealthy host count | > 0 for 5 min | 0 — Critical |
| Failed requests | > 10 per 5 min | 1 — High |
| Response status 5xx | > 5 per 5 min | 1 — High |

**VPN Gateway**
| Metric | Threshold | Severity |
|---|---|---|
| BGP peer availability | < 100% for 5 min | 0 — Critical |
| Tunnel bandwidth | < 1 Mbps for 15 min | 1 — High |

**Azure Firewall**
| Metric | Threshold | Severity |
|---|---|---|
| Firewall health state | < 90% for 5 min | 0 — Critical |
| SNAT port utilization | > 80% for 15 min | 1 — High |

---

## Variables

```bash
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Full Name"
ALERT_EMAIL="alerts@client.com"

# Leave empty to loop all enabled subscriptions; set to target one
TARGET_SUBSCRIPTION_ID=""
```

---

## Deployment order

```
01-deploy-action-groups.sh        ← must be first
02-deploy-activity-log-alerts.sh
03-deploy-metric-alerts.sh
```

---

## Verify after deployment

```bash
# Action groups
az monitor action-group list \
  --query "[?starts_with(name, 'XXX-')].{Name:name, Email:emailReceivers[0].emailAddress}" \
  -o table

# Activity log alerts
az monitor activity-log alert list \
  --query "[?starts_with(name, 'XXX-Alert-')].{Name:name, Enabled:enabled}" \
  -o table

# Metric alerts
az monitor metrics alert list \
  --query "[?starts_with(name, 'XXX-MetricAlert-')].{Name:name, Severity:severity, Enabled:enabled}" \
  -o table
```

---

## Bulk delete (cleanup)

```bash
PREFIX="XXX"
ALERT_RG="rg-monitoring-westus3"

az monitor activity-log alert list \
  --query "[?starts_with(name, '${PREFIX}-Alert-')].name" -o tsv \
  | xargs -I{} az monitor activity-log alert delete \
      --name {} --resource-group "$ALERT_RG"

az monitor metrics alert list \
  --query "[?starts_with(name, '${PREFIX}-MetricAlert-')].name" -o tsv \
  | xargs -I{} az monitor metrics alert delete \
      --name {} --resource-group "$ALERT_RG"
```

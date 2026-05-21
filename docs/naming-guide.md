# Naming Guide

How resource names are constructed and how to adapt them for different clients and naming schemes.

---

## Standard pattern

```
{CLIENT_PREFIX}-{ResourceType}-{Qualifier}
```

| Variable | Purpose | Example |
|---|---|---|
| `CLIENT_PREFIX` | Short code in resource names (3–5 chars, no spaces) | `ACME`, `PTR`, `IT1` |
| `CLIENT_NAME` | Full name in descriptions/tags (no resource name impact) | `Acme Corporation` |

---

## Resource names by type

| Resource | Pattern | Example |
|---|---|---|
| Action group | `{PREFIX}-AlertGroup-Email` | `ACME-AlertGroup-Email` |
| Activity log alerts | `{PREFIX}-Alert-{Event}` | `ACME-Alert-VMDeleted` |
| Metric alerts | `{PREFIX}-MetricAlert-{Type}-{Severity}-{Region}` | `ACME-MetricAlert-VM-CriticalCPU-westus3` |
| Budget | `{PREFIX}-Budget-Monthly` | `ACME-Budget-Monthly` |
| Firewall rule group | `{PREFIX}-Baseline` | `ACME-Baseline` |

---

## Adapting for clients with existing naming conventions

Some clients have their own naming standards. Common cases:

### Client uses full name instead of prefix

Change `CLIENT_PREFIX` to the full abbreviated name:
```bash
CLIENT_PREFIX="Contoso"    # → Contoso-Alert-VMDeleted
```

### Client uses subscription-scoped naming (prefix includes sub tier)

Use a longer prefix that includes the sub:
```bash
CLIENT_PREFIX="ACME-Prod"   # → ACME-Prod-Alert-VMDeleted
CLIENT_PREFIX="ACME-Corp"   # → ACME-Corp-Budget-Monthly
```

Note: Action group short name is limited to 12 characters. If `CLIENT_PREFIX` is long, adjust `AG_SHORT_NAME` in `01-deploy-action-groups.sh`:
```bash
AG_SHORT_NAME="ACMEAlerts"   # hard-code if prefix-based truncation is wrong
```

### Client uses Azure naming conventions (camelCase, lowercase, hyphens)

You can change the separator in the resource name. The `CLIENT_PREFIX` variable only controls the prefix — rename resource name strings in each script:
```bash
# Original:
"${CLIENT_PREFIX}-Alert-VMDeleted"

# Adjusted for client convention:
"${CLIENT_PREFIX,,}-alert-vm-deleted"   # ${VAR,,} lowercases in bash
```

---

## Alert name reference

Full list of alert names using `CLIENT_PREFIX="XXX"`:

**Activity log alerts**
```
XXX-Alert-ServiceHealth
XXX-Alert-RoleAssignmentCreated
XXX-Alert-PolicyAssignmentCreated
XXX-Alert-PolicyAssignmentDeleted
XXX-Alert-NSGRuleChange
XXX-Alert-NSGRuleDeleted
XXX-Alert-RouteTableModified
XXX-Alert-VMDeleted
XXX-Alert-SQLServerDeleted
XXX-Alert-SQLDatabaseDeleted
XXX-Alert-KeyVaultDeleted
XXX-Alert-StorageAccountDeleted
XXX-Alert-FirewallDeleted
XXX-Alert-VNetDeleted
XXX-Alert-NSGDeleted
XXX-Alert-PublicIPDeleted
XXX-Alert-VNetGatewayDeleted
XXX-Alert-AppGatewayDeleted
```

**Metric alerts** (one per region; `{region}` is the Azure region name)
```
XXX-MetricAlert-VM-CriticalCPU-{region}
XXX-MetricAlert-VM-HighCPU-{region}
XXX-MetricAlert-VM-LowMemory-{region}
XXX-MetricAlert-VM-HighDiskIOPS-{region}
XXX-MetricAlert-SQL-CriticalDTU-{region}
XXX-MetricAlert-SQL-HighDTU-{region}
XXX-MetricAlert-SQL-HighStorage-{region}
XXX-MetricAlert-SQL-FailedConnections-{region}
XXX-MetricAlert-SQL-Deadlocks-{region}
XXX-MetricAlert-AppGW-UnhealthyHost-{region}
XXX-MetricAlert-AppGW-FailedRequests-{region}
XXX-MetricAlert-AppGW-5xx-{region}
XXX-MetricAlert-VPNGW-BGP-{region}
XXX-MetricAlert-VPNGW-Bandwidth-{region}
XXX-MetricAlert-FW-Health-{region}
XXX-MetricAlert-FW-SNATPort-{region}
```

**Budgets**
```
XXX-Budget-Monthly
```

**Firewall rule collection group**
```
XXX-Baseline
```

---

## Filtering all baseline resources in the portal

All baseline resources are tagged:
```
client={CLIENT_PREFIX}
deployed_by=it1-baseline
```

Filter by tag in the portal: **All resources → Filter → Tag: deployed_by = it1-baseline**

Or via CLI:
```bash
az resource list \
  --tag "deployed_by=it1-baseline" \
  --query "[].{Name:name, Type:type, RG:resourceGroup}" \
  -o table
```

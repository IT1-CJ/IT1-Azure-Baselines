# Firewall Baseline

Two scripts: enable Premium security features on an existing firewall policy, then deploy a full baseline rule collection group in a single API call.

---

## Why a single REST call?

The Azure CLI's `az network firewall policy rule-collection-group collection add-filter-collection` approach requires one CLI call per rule collection. Each call takes 10–30 seconds, they sometimes fail mid-sequence leaving the group in a partial state, and there's no easy way to recover.

`02-deploy-baseline-rules.sh` uses a single `az rest --method PUT` with the full rule collection group as a JSON body. This:
- Deploys the entire rule group atomically in ~20 seconds
- Fails cleanly or succeeds completely — no partial states
- Makes the full rule structure readable in one place
- Is easy to customize (edit the JSON, re-run)

---

## Scripts

### `01-enable-premium-features.sh`
Enables three Premium features on an existing firewall policy:
- **DNS proxy** — required for FQDN-based application rules to resolve correctly
- **Threat Intelligence** in Deny mode — actively blocks known malicious IPs/domains
- **IDPS** (Intrusion Detection & Prevention) in Deny mode — blocks malicious traffic patterns

Targets a **specific policy** (not subscription-wide). Set `POLICY_NAME`, `POLICY_RG`, and `POLICY_SUB_ID` at the top.

### `02-deploy-baseline-rules.sh`
Deploys the `{CLIENT_PREFIX}-Baseline` rule collection group containing:

**Network rules (priority 100–140)**
| Rule | Protocol | Destination |
|---|---|---|
| NTP-Azure | UDP/123 | AzurePlatformLKM service tag |
| DNS-to-Azure | UDP+TCP/53 | 168.63.129.16 (Azure DNS) |
| AzureMonitor-AMA | TCP/443 | AzureMonitor service tag |
| EntraID | TCP/443 | AzureActiveDirectory service tag |
| Windows-KMS | TCP/1688 | KMS server IPs |

**Application rules / FQDN filtering (priority 200–230)**
| Rule | Destination |
|---|---|
| WindowsUpdate | FQDN tags: WindowsUpdate, WindowsDiagnostics, MAPS |
| Azure-Management | management.azure.com, login.microsoftonline.com, *.azure.com |
| CRL-OCSP | *.digicert.com, crl.microsoft.com, ctldl.windowsupdate.com |
| M365 | *.office.com, *.office365.com, *.outlook.com, *.teams.microsoft.com |

**Deny-all catchall (priority 65000)**
- Explicit deny on all traffic — logged for audit trail

---

## Variables

```bash
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"

# Firewall policy location
POLICY_NAME="fwp-hub-westus3"
POLICY_RG="rg-hub-westus3"
POLICY_SUB_ID="00000000-0000-0000-0000-000000000000"

# Space-separated VNet CIDRs that route through this firewall
# Scope to actual VNet ranges, not broad RFC1918
SOURCES="10.150.0.0/22 10.151.0.0/16"

# Set to true to overwrite an existing rule collection group with the same name
ALLOW_OVERWRITE="false"
```

---

## Prerequisites

1. Azure Firewall **Premium SKU** must already exist (Standard SKU does not support FQDN application rules or IDPS)
2. A firewall **policy** must be attached to the firewall
3. `01-enable-premium-features.sh` should run first — DNS proxy must be enabled for FQDN rules to work

To check firewall SKU:
```bash
az network firewall show --name <fw-name> --resource-group <rg> \
  --query "{Name:name, SKU:sku.tier}" -o table
```

---

## Firewall rules do NOT loop subscriptions

These firewall scripts target a **specific policy** by name — they are not multi-subscription loops. The `POLICY_SUB_ID` variable sets which subscription to use. If the client has multiple firewalls, run each script once per firewall policy.

---

## Customizing rules

To add or remove rules, edit the JSON in `02-deploy-baseline-rules.sh` and re-run with `ALLOW_OVERWRITE="true"`. The entire rule collection group will be replaced atomically.

To add a new rule collection, append a new block in the `ruleCollections` array. Keep priorities sequential (100, 110, 120... for network; 200, 210... for application).

To remove M365 rules (non-Microsoft tenants), delete the `App-Allow-M365` collection block from the JSON.

---

## Verify after deployment

```bash
az network firewall policy rule-collection-group show \
  --name "${CLIENT_PREFIX}-Baseline" \
  --policy-name "$POLICY_NAME" \
  --resource-group "$POLICY_RG" \
  --query "properties.ruleCollections[].{Name:name, Priority:priority, Action:action.type, Rules:length(rules)}" \
  -o table
```

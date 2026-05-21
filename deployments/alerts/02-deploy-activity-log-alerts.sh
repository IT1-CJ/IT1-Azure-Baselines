#!/bin/bash
# ============================================================
# Deploy: Activity Log Alert Baseline
# ============================================================
# Deploys 18 activity log alerts per subscription. Zero cost.
#
# Governance (4):
#   ServiceHealth, RoleAssignmentCreated, PolicyAssignmentCreated,
#   PolicyAssignmentDeleted
#
# Network change tracking (3):
#   NSGRuleChange, NSGRuleDeleted, RouteTableModified
#
# Critical resource deletions (11):
#   VM, SQL Server, SQL Database, Key Vault, Storage Account,
#   Azure Firewall, VNet, NSG, Public IP, VNet Gateway,
#   Application Gateway
#
# Prerequisite: 01-deploy-action-groups.sh must run first.
# Idempotent: existing alerts are skipped with a warning.
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"
ALERT_EMAIL="alerts@example.com"

TARGET_SUBSCRIPTION_ID=""
# ============================

AG_NAME="${CLIENT_PREFIX}-AlertGroup-Email"

echo "=================================================="
echo " Activity Log Alert Deployment"
echo " Client: $CLIENT_NAME ($CLIENT_PREFIX)"
echo " Action group: $AG_NAME"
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

# ── Helper: deploy one alert ──────────────────────────────
deploy_alert() {
  local name="$1"
  local desc="$2"
  local condition="$3"

  az monitor activity-log alert create \
    --name "$name" \
    --resource-group "$ALERT_RG" \
    --scope "/subscriptions/$sub" \
    --condition $condition \
    --action-group "$AG_ID" \
    --description "$desc" \
    --tags "client=${CLIENT_PREFIX}" "deployed_by=it1-baseline" \
    -o none 2>/dev/null \
  && echo "  ✓ $name" \
  || echo "  ⚠ $name — already exists or failed"
}

for sub in $SUBS; do
  az account set --subscription "$sub" 2>/dev/null
  subname=$(az account show --query name -o tsv)

  echo "══════════════════════════════════════════════════"
  echo "Subscription: $subname"
  echo "══════════════════════════════════════════════════"

  AG_ID=$(az monitor action-group list \
    --query "[?name=='$AG_NAME'].id | [0]" -o tsv 2>/dev/null)

  if [ -z "$AG_ID" ]; then
    echo "✗ Action group '$AG_NAME' not found — run 01-deploy-action-groups.sh first"
    echo ""
    continue
  fi

  ALERT_RG=$(echo "$AG_ID" | awk -F'/' '{print $5}')
  echo "Action group: $AG_ID"
  echo "Alert RG:     $ALERT_RG"
  echo ""

  # ── GOVERNANCE ─────────────────────────────────────────
  echo "--- Governance ---"
  deploy_alert \
    "${CLIENT_PREFIX}-Alert-ServiceHealth" \
    "Azure Service Health incidents affecting this subscription" \
    "category=ServiceHealth"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-RoleAssignmentCreated" \
    "New RBAC role assignment created — potential privilege escalation" \
    "category=Administrative and operationName=Microsoft.Authorization/roleAssignments/write"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-PolicyAssignmentCreated" \
    "New Azure Policy assignment created" \
    "category=Administrative and operationName=Microsoft.Authorization/policyAssignments/write"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-PolicyAssignmentDeleted" \
    "Azure Policy assignment deleted — possible governance bypass" \
    "category=Administrative and operationName=Microsoft.Authorization/policyAssignments/delete"

  # ── NETWORK CHANGE TRACKING ────────────────────────────
  echo ""
  echo "--- Network change tracking ---"
  deploy_alert \
    "${CLIENT_PREFIX}-Alert-NSGRuleChange" \
    "NSG security rule created or modified" \
    "category=Administrative and operationName=Microsoft.Network/networkSecurityGroups/securityRules/write"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-NSGRuleDeleted" \
    "NSG security rule deleted" \
    "category=Administrative and operationName=Microsoft.Network/networkSecurityGroups/securityRules/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-RouteTableModified" \
    "Route table or route modified — network path change" \
    "category=Administrative and operationName=Microsoft.Network/routeTables/write"

  # ── CRITICAL RESOURCE DELETIONS ───────────────────────
  echo ""
  echo "--- Critical resource deletions ---"
  deploy_alert \
    "${CLIENT_PREFIX}-Alert-VMDeleted" \
    "Virtual machine deleted" \
    "category=Administrative and operationName=Microsoft.Compute/virtualMachines/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-SQLServerDeleted" \
    "SQL Server deleted — all databases on this server are also deleted" \
    "category=Administrative and operationName=Microsoft.Sql/servers/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-SQLDatabaseDeleted" \
    "SQL Database deleted" \
    "category=Administrative and operationName=Microsoft.Sql/servers/databases/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-KeyVaultDeleted" \
    "Key Vault deleted — secrets and certificates may be lost" \
    "category=Administrative and operationName=Microsoft.KeyVault/vaults/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-StorageAccountDeleted" \
    "Storage account deleted" \
    "category=Administrative and operationName=Microsoft.Storage/storageAccounts/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-FirewallDeleted" \
    "Azure Firewall deleted — perimeter security control removed" \
    "category=Administrative and operationName=Microsoft.Network/azureFirewalls/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-VNetDeleted" \
    "Virtual network deleted" \
    "category=Administrative and operationName=Microsoft.Network/virtualNetworks/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-NSGDeleted" \
    "NSG deleted — network security control removed" \
    "category=Administrative and operationName=Microsoft.Network/networkSecurityGroups/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-PublicIPDeleted" \
    "Public IP address deleted" \
    "category=Administrative and operationName=Microsoft.Network/publicIPAddresses/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-VNetGatewayDeleted" \
    "Virtual network gateway (VPN/ExpressRoute) deleted" \
    "category=Administrative and operationName=Microsoft.Network/virtualNetworkGateways/delete"

  deploy_alert \
    "${CLIENT_PREFIX}-Alert-AppGatewayDeleted" \
    "Application Gateway deleted" \
    "category=Administrative and operationName=Microsoft.Network/applicationGateways/delete"

  echo ""
done

echo "══════════════════════════════════════════════════"
echo " Activity log alerts deployment complete"
echo "══════════════════════════════════════════════════"
echo ""
echo "Verify:"
echo "  az monitor activity-log alert list \\"
echo "    --query \"[?starts_with(name, '${CLIENT_PREFIX}-Alert-')].{Name:name, Enabled:enabled}\" \\"
echo "    -o table"

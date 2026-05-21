#!/bin/bash
# ============================================================
# Deploy: Metric Alert Baseline (High & Critical)
# ============================================================
# Deploys performance and health alerts for running workloads.
# Cost: ~$0.10/rule/month per Azure Monitor pricing.
#
# Coverage:
#   Virtual Machines  — CPU (Critical/High), Available Memory
#   SQL Database      — DTU (Critical/High), Storage, Connections
#   Application Gateway — Unhealthy hosts, Failed requests, 5xx
#   VPN Gateway       — BGP availability, Tunnel bandwidth
#   Azure Firewall    — Health state, SNAT port utilization
#
# Multi-region: subscription-scoped metric alerts require a target
# region. This script auto-discovers which regions have each
# resource type and creates one alert rule per region.
# If a region has no resources of that type, no rule is created.
#
# Prerequisite: 01-deploy-action-groups.sh must run first.
# Idempotent: existing rules are skipped with a warning.
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"
ALERT_EMAIL="alerts@example.com"

TARGET_SUBSCRIPTION_ID=""
# ============================

AG_NAME="${CLIENT_PREFIX}-AlertGroup-Email"

# Azure Monitor severity levels
# 0=Critical, 1=Error/High, 2=Warning, 3=Informational, 4=Verbose
SEV_CRITICAL=0
SEV_HIGH=1
SEV_WARN=2

echo "=================================================="
echo " Metric Alert Deployment"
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

# ── Helper: deploy one metric alert ──────────────────────
# Usage: metric_alert <name> <desc> <rg> <scope> <res_type> <region> <condition> <window> <freq> <sev>
metric_alert() {
  local name="$1" desc="$2" rg="$3" scope="$4"
  local res_type="$5" region="$6" condition="$7"
  local window="${8:-PT5M}" freq="${9:-PT1M}" sev="${10:-2}"

  az monitor metrics alert create \
    --name "$name" \
    --resource-group "$rg" \
    --scopes "$scope" \
    --target-resource-type "$res_type" \
    --target-resource-region "$region" \
    --condition "$condition" \
    --window-size "$window" \
    --evaluation-frequency "$freq" \
    --severity "$sev" \
    --action "$AG_ID" \
    --description "$desc" \
    --tags "client=${CLIENT_PREFIX}" "deployed_by=it1-baseline" \
    -o none 2>/dev/null \
  && echo "  ✓ $name ($region)" \
  || echo "  ⚠ $name ($region) — already exists or failed"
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
  SUB_SCOPE="/subscriptions/$sub"

  echo "Action group: $AG_ID"
  echo "Alert RG:     $ALERT_RG"
  echo ""

  # ── VIRTUAL MACHINES ────────────────────────────────────
  echo "--- Virtual Machines ---"
  VM_REGIONS=$(az vm list --subscription "$sub" \
    --query "[].location" -o tsv 2>/dev/null | sort -u)

  if [ -z "$VM_REGIONS" ]; then
    echo "  (no VMs found in this subscription — skipping VM alerts)"
  else
    for region in $VM_REGIONS; do
      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-VM-CriticalCPU-${region}" \
        "VM CPU > 90% for 5 min (Critical) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Compute/virtualMachines" "$region" \
        "avg Percentage CPU > 90" \
        "PT5M" "PT1M" "$SEV_CRITICAL"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-VM-HighCPU-${region}" \
        "VM CPU > 80% for 15 min (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Compute/virtualMachines" "$region" \
        "avg Percentage CPU > 80" \
        "PT15M" "PT5M" "$SEV_HIGH"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-VM-LowMemory-${region}" \
        "VM available memory < 1 GB (Critical) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Compute/virtualMachines" "$region" \
        "avg Available Memory Bytes < 1073741824" \
        "PT5M" "PT1M" "$SEV_CRITICAL"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-VM-HighDiskIOPS-${region}" \
        "VM OS disk IOPS > 95% (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Compute/virtualMachines" "$region" \
        "avg OS Disk IOPS Consumed Percentage > 95" \
        "PT5M" "PT1M" "$SEV_HIGH"
    done
  fi

  # ── SQL DATABASE ─────────────────────────────────────────
  echo ""
  echo "--- SQL Database ---"
  SQL_REGIONS=$(az sql db list-editions \
    --location "$(az account show --query 'environmentName' -o tsv 2>/dev/null)" \
    --output none 2>/dev/null; \
    az sql server list --subscription "$sub" \
    --query "[].location" -o tsv 2>/dev/null | sort -u)

  SQL_REGIONS=$(az sql server list --subscription "$sub" \
    --query "[].location" -o tsv 2>/dev/null | sort -u)

  if [ -z "$SQL_REGIONS" ]; then
    echo "  (no SQL servers found in this subscription — skipping SQL alerts)"
  else
    for region in $SQL_REGIONS; do
      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-SQL-CriticalDTU-${region}" \
        "SQL DTU consumption > 90% for 5 min (Critical) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Sql/servers/databases" "$region" \
        "avg dtu_consumption_percent > 90" \
        "PT5M" "PT1M" "$SEV_CRITICAL"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-SQL-HighDTU-${region}" \
        "SQL DTU consumption > 80% for 15 min (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Sql/servers/databases" "$region" \
        "avg dtu_consumption_percent > 80" \
        "PT15M" "PT5M" "$SEV_HIGH"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-SQL-HighStorage-${region}" \
        "SQL storage used > 85% for 15 min (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Sql/servers/databases" "$region" \
        "avg storage_percent > 85" \
        "PT15M" "PT5M" "$SEV_HIGH"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-SQL-FailedConnections-${region}" \
        "SQL failed connections > 5 in 5 min (Warning) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Sql/servers/databases" "$region" \
        "total connection_failed > 5" \
        "PT5M" "PT1M" "$SEV_WARN"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-SQL-Deadlocks-${region}" \
        "SQL deadlocks >= 1 in 5 min (Warning) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Sql/servers/databases" "$region" \
        "total deadlock >= 1" \
        "PT5M" "PT1M" "$SEV_WARN"
    done
  fi

  # ── APPLICATION GATEWAY ──────────────────────────────────
  echo ""
  echo "--- Application Gateway ---"
  APPGW_REGIONS=$(az network application-gateway list --subscription "$sub" \
    --query "[].location" -o tsv 2>/dev/null | sort -u)

  if [ -z "$APPGW_REGIONS" ]; then
    echo "  (no Application Gateways found — skipping)"
  else
    for region in $APPGW_REGIONS; do
      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-AppGW-UnhealthyHost-${region}" \
        "App Gateway unhealthy backend host count > 0 (Critical) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/applicationGateways" "$region" \
        "avg UnhealthyHostCount > 0" \
        "PT5M" "PT1M" "$SEV_CRITICAL"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-AppGW-FailedRequests-${region}" \
        "App Gateway failed requests > 10 in 5 min (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/applicationGateways" "$region" \
        "total FailedRequests > 10" \
        "PT5M" "PT1M" "$SEV_HIGH"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-AppGW-5xx-${region}" \
        "App Gateway 5xx response count > 5 in 5 min (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/applicationGateways" "$region" \
        "total ResponseStatus > 5 where HttpStatusGroup includes '5xx'" \
        "PT5M" "PT1M" "$SEV_HIGH"
    done
  fi

  # ── VPN GATEWAY ──────────────────────────────────────────
  echo ""
  echo "--- VPN Gateway ---"
  VPNGW_REGIONS=$(az network vnet-gateway list --subscription "$sub" \
    --query "[].location" -o tsv 2>/dev/null | sort -u)

  if [ -z "$VPNGW_REGIONS" ]; then
    echo "  (no VPN Gateways found — skipping)"
  else
    for region in $VPNGW_REGIONS; do
      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-VPNGW-BGP-${region}" \
        "VPN Gateway BGP peer availability < 100% (Critical) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/virtualNetworkGateways" "$region" \
        "avg BgpPeerStatus < 100" \
        "PT5M" "PT1M" "$SEV_CRITICAL"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-VPNGW-Bandwidth-${region}" \
        "VPN Gateway tunnel bandwidth < 1 Mbps for 15 min (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/virtualNetworkGateways" "$region" \
        "avg TunnelAverageBandwidth < 1000000" \
        "PT15M" "PT5M" "$SEV_HIGH"
    done
  fi

  # ── AZURE FIREWALL ────────────────────────────────────────
  echo ""
  echo "--- Azure Firewall ---"
  FW_REGIONS=$(az network firewall list --subscription "$sub" \
    --query "[].location" -o tsv 2>/dev/null | sort -u)

  if [ -z "$FW_REGIONS" ]; then
    echo "  (no Azure Firewalls found — skipping)"
  else
    for region in $FW_REGIONS; do
      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-FW-Health-${region}" \
        "Azure Firewall health state < 90% (Critical) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/azureFirewalls" "$region" \
        "avg FirewallHealth < 90" \
        "PT5M" "PT1M" "$SEV_CRITICAL"

      metric_alert \
        "${CLIENT_PREFIX}-MetricAlert-FW-SNATPort-${region}" \
        "Azure Firewall SNAT port utilization > 80% (High) — $CLIENT_NAME" \
        "$ALERT_RG" "$SUB_SCOPE" \
        "Microsoft.Network/azureFirewalls" "$region" \
        "avg SNATPortUtilization > 80" \
        "PT15M" "PT5M" "$SEV_HIGH"
    done
  fi

  echo ""
done

echo "══════════════════════════════════════════════════"
echo " Metric alert deployment complete"
echo "══════════════════════════════════════════════════"
echo ""
echo "Verify:"
echo "  az monitor metrics alert list \\"
echo "    --query \"[?starts_with(name, '${CLIENT_PREFIX}-MetricAlert-')].{Name:name, Sev:severity, Enabled:enabled}\" \\"
echo "    -o table"

#!/bin/bash
# ============================================================
# Deploy: Action Groups for Alert Routing
# ============================================================
# Creates one action group per subscription, all pointing to
# ALERT_EMAIL. Action groups are subscription-scoped so each
# sub routes alerts independently.
#
# Run this BEFORE the alert scripts — they look up the action
# group by name and skip deployment if it's missing.
#
# Idempotent: existing action groups are not modified.
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"                    # 3–5 letter code, used in resource names
CLIENT_NAME="Client Name"             # Full name, used in descriptions
ALERT_EMAIL="alerts@example.com"      # All alert notifications go here

# Leave empty to loop ALL enabled subscriptions.
# Set to a specific subscription ID to target only that one.
TARGET_SUBSCRIPTION_ID=""
# ============================

AG_NAME="${CLIENT_PREFIX}-AlertGroup-Email"
AG_SHORT_NAME="${CLIENT_PREFIX}Alerts"   # max 12 chars — truncate CLIENT_PREFIX if needed

echo "=================================================="
echo " Action Group Deployment"
echo " Client:  $CLIENT_NAME ($CLIENT_PREFIX)"
echo " Group:   $AG_NAME"
echo " Short:   $AG_SHORT_NAME"
echo " Email:   $ALERT_EMAIL"
echo "=================================================="
echo ""

# Build subscription list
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
  echo "── $subname ($sub) ──"

  # Use first available RG, or create a dedicated monitoring RG
  AG_RG=$(az group list --query "[0].name" -o tsv 2>/dev/null)

  if [ -z "$AG_RG" ]; then
    echo "  No resource groups found — creating rg-${CLIENT_PREFIX,,}-monitoring"
    az group create \
      --name "rg-${CLIENT_PREFIX,,}-monitoring" \
      --location "westus3" \
      --tags "client=${CLIENT_PREFIX}" "deployed_by=it1-baseline" \
      -o none 2>/dev/null
    AG_RG="rg-${CLIENT_PREFIX,,}-monitoring"
  fi

  echo "  Target RG: $AG_RG"

  az monitor action-group create \
    --name "$AG_NAME" \
    --resource-group "$AG_RG" \
    --short-name "$AG_SHORT_NAME" \
    --action email "${CLIENT_PREFIX}-Ops" "$ALERT_EMAIL" \
    --tags "client=${CLIENT_PREFIX}" "deployed_by=it1-baseline" \
    -o none 2>/dev/null

  if [ $? -eq 0 ]; then
    echo "  ✓ Deployed"
  else
    echo "  ⚠ Already exists or failed — check manually if expected to be new"
  fi
  echo ""
done

echo "══════════════════════════════════════════════════"
echo " Action group deployment complete"
echo "══════════════════════════════════════════════════"
echo ""
echo "Verify:"
echo "  az monitor action-group list \\"
echo "    --query \"[?name=='$AG_NAME'].{Name:name, RG:resourceGroup, Email:emailReceivers[0].emailAddress}\" \\"
echo "    -o table"

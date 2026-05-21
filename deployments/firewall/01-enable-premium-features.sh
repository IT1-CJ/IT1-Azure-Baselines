#!/bin/bash
# ============================================================
# Deploy: Enable Azure Firewall Premium Security Features
# ============================================================
# Enables on an existing Premium-tier firewall policy:
#   - DNS proxy       → required for FQDN rules to resolve
#   - Threat Intel    → Deny mode (blocks known malicious IPs)
#   - IDPS            → Deny mode (blocks intrusion patterns)
#
# Why these aren't on by default:
#   - DNS proxy changes DNS resolution behavior — must be
#     intentional as it reroutes VM DNS through the firewall
#   - IDPS in Deny mode can block legitimate traffic on first
#     deploy if signatures are over-tuned; Alert-only is the
#     Azure default to avoid breaking changes
#   - Threat Intel in Deny mode can block access to IPs that
#     were malicious at signature time but are now legitimate
#
# Does NOT enable TLS inspection — that requires Key Vault
# + cert chain and is a separate per-client workflow.
#
# Targets one specific policy. Not a subscription loop.
# Safe to re-run (update operation).
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"

POLICY_NAME="fwp-hub-westus3"          # firewall policy name
POLICY_RG="rg-hub-westus3"             # policy resource group
POLICY_SUB_ID="00000000-0000-0000-0000-000000000000"
# ============================

echo "=================================================="
echo " Firewall Premium Features"
echo " Client:  $CLIENT_NAME ($CLIENT_PREFIX)"
echo " Policy:  $POLICY_NAME"
echo " RG:      $POLICY_RG"
echo " Sub:     $POLICY_SUB_ID"
echo "=================================================="
echo ""

az account set --subscription "$POLICY_SUB_ID"

# Confirm the policy exists and is Premium SKU
POLICY_SKU=$(az network firewall policy show \
  --name "$POLICY_NAME" \
  --resource-group "$POLICY_RG" \
  --query "sku.tier" -o tsv 2>/dev/null)

if [ -z "$POLICY_SKU" ]; then
  echo "✗ Policy '$POLICY_NAME' not found in RG '$POLICY_RG'"
  echo "  Check policy name/RG and verify you're in the right subscription."
  exit 1
fi

if [ "$POLICY_SKU" != "Premium" ]; then
  echo "✗ Policy SKU is '$POLICY_SKU' — Premium SKU required for IDPS and FQDN rules"
  echo "  Standard SKU supports: DNS proxy, Threat Intel"
  echo "  Standard SKU does NOT support: IDPS, application FQDN rules"
  echo ""
  echo "  To enable only what Standard supports:"
  echo "    az network firewall policy update \\"
  echo "      --name \"$POLICY_NAME\" --resource-group \"$POLICY_RG\" \\"
  echo "      --enable-dns-proxy true --threat-intel-mode Deny"
  exit 1
fi

echo "Policy SKU: Premium ✓"
echo ""
echo "Enabling features..."

az network firewall policy update \
  --name "$POLICY_NAME" \
  --resource-group "$POLICY_RG" \
  --enable-dns-proxy true \
  --threat-intel-mode Deny \
  --idps-mode Deny

if [ $? -ne 0 ]; then
  echo ""
  echo "✗ Update failed — check output above for details"
  exit 1
fi

echo ""
echo "Verifying..."
az network firewall policy show \
  --name "$POLICY_NAME" \
  --resource-group "$POLICY_RG" \
  --query "{DNSProxy:dnsSettings.enableProxy, ThreatIntel:threatIntelMode, IDPS:intrusionDetection.mode, SKU:sku.tier}" \
  -o table

echo ""
echo "Expected:"
echo "  DNSProxy    ThreatIntel    IDPS      SKU"
echo "  ----------  -----------    ------    -------"
echo "  True        Deny           Deny      Premium"
echo ""
echo "══════════════════════════════════════════════════"
echo " Premium features enabled"
echo " Next: run 02-deploy-baseline-rules.sh"
echo "══════════════════════════════════════════════════"

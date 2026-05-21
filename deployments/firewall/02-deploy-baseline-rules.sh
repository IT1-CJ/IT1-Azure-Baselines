#!/bin/bash
# ============================================================
# Deploy: Azure Firewall Baseline Rule Collection Group
# ============================================================
# Deploys {CLIENT_PREFIX}-Baseline rule collection group via a
# single REST PUT call. The entire group is defined as JSON and
# deployed atomically — no per-collection CLI calls.
#
# Rule structure (priority 1000 group):
#   Net-Allow-Core         100  Network  Allow
#     NTP-Azure, DNS-to-Azure, AzureMonitor-AMA, EntraID, Windows-KMS
#   App-Allow-WindowsUpdate 200  App     Allow   (FQDN tags)
#   App-Allow-AzureMgmt    210  App     Allow   (management.azure.com etc)
#   App-Allow-CRL-OCSP     220  App     Allow   (cert revocation)
#   App-Allow-M365         230  App     Allow   (remove if no M365)
#   Deny-All-Catchall     65000  Network Deny   (explicit deny for logs)
#
# Prerequisite: 01-enable-premium-features.sh (DNS proxy required
# for FQDN rules to resolve; IDPS in Deny mode recommended).
#
# ALLOW_OVERWRITE: by default the script exits if the group
# already exists. Set ALLOW_OVERWRITE="true" to replace it.
# ============================================================

# ===== CLIENT VARIABLES =====
CLIENT_PREFIX="XXX"
CLIENT_NAME="Client Name"

POLICY_NAME="fwp-hub-westus3"
POLICY_RG="rg-hub-westus3"
POLICY_SUB_ID="00000000-0000-0000-0000-000000000000"

# Space-separated VNet CIDRs that route through this firewall.
# Scope to actual VNet ranges — not broad RFC1918.
# Discover with: az network vnet list --query "[].{VNet:name, CIDR:addressSpace.addressPrefixes}" -o table
SOURCES="10.150.0.0/22 10.151.0.0/16"

# Set to true to replace an existing rule collection group
ALLOW_OVERWRITE="false"
# ============================

GROUP_NAME="${CLIENT_PREFIX}-Baseline"

echo "=================================================="
echo " Firewall Baseline Rule Deployment"
echo " Client:  $CLIENT_NAME ($CLIENT_PREFIX)"
echo " Policy:  $POLICY_NAME"
echo " Group:   $GROUP_NAME"
echo " Sources: $SOURCES"
echo "=================================================="
echo ""

az account set --subscription "$POLICY_SUB_ID"

# ── Existence check ──────────────────────────────────────
EXISTING=$(az network firewall policy rule-collection-group show \
  --name "$GROUP_NAME" \
  --policy-name "$POLICY_NAME" \
  --resource-group "$POLICY_RG" 2>/dev/null)

if [ -n "$EXISTING" ]; then
  if [ "$ALLOW_OVERWRITE" != "true" ]; then
    echo "✗ Rule collection group '$GROUP_NAME' already exists."
    echo ""
    echo "  To replace it, set ALLOW_OVERWRITE=\"true\" in the script."
    echo "  To delete it manually:"
    echo "    az network firewall policy rule-collection-group delete \\"
    echo "      --name \"$GROUP_NAME\" \\"
    echo "      --policy-name \"$POLICY_NAME\" \\"
    echo "      --resource-group \"$POLICY_RG\""
    exit 1
  fi
  echo "⚠ Rule collection group exists — ALLOW_OVERWRITE=true, replacing..."
  echo ""
fi

# ── Convert SOURCES to JSON array ─────────────────────────
SOURCES_JSON=$(echo "$SOURCES" | tr ' ' '\n' | jq -R . | jq -s .)

if [ -z "$SOURCES_JSON" ] || [ "$SOURCES_JSON" = "null" ]; then
  echo "✗ Failed to parse SOURCES — check that jq is available"
  echo "  Install: sudo apt-get install jq  (Cloud Shell already has it)"
  exit 1
fi

echo "Source CIDRs (JSON): $SOURCES_JSON"
echo ""

# ── Build rule collection group JSON ──────────────────────
# This single JSON body defines the entire rule collection group.
# Edit here to add/remove rules, then re-run with ALLOW_OVERWRITE=true.
jq -n \
  --argjson sources "$SOURCES_JSON" \
  '{
    "properties": {
      "priority": 1000,
      "ruleCollections": [

        {
          "ruleCollectionType": "FirewallPolicyFilterRuleCollection",
          "name": "Net-Allow-Core",
          "priority": 100,
          "action": {"type": "Allow"},
          "rules": [
            {
              "ruleType": "NetworkRule",
              "name": "NTP-Azure",
              "description": "Azure platform NTP (Windows time sync)",
              "sourceAddresses": $sources,
              "destinationAddresses": ["AzurePlatformLKM"],
              "destinationPorts": ["123"],
              "ipProtocols": ["UDP"]
            },
            {
              "ruleType": "NetworkRule",
              "name": "DNS-to-Azure",
              "description": "DNS to Azure recursive resolver — required for private DNS zones",
              "sourceAddresses": $sources,
              "destinationAddresses": ["168.63.129.16"],
              "destinationPorts": ["53"],
              "ipProtocols": ["UDP", "TCP"]
            },
            {
              "ruleType": "NetworkRule",
              "name": "AzureMonitor-AMA",
              "description": "Azure Monitor Agent telemetry upload",
              "sourceAddresses": $sources,
              "destinationAddresses": ["AzureMonitor"],
              "destinationPorts": ["443"],
              "ipProtocols": ["TCP"]
            },
            {
              "ruleType": "NetworkRule",
              "name": "EntraID",
              "description": "Entra ID (Azure AD) authentication",
              "sourceAddresses": $sources,
              "destinationAddresses": ["AzureActiveDirectory"],
              "destinationPorts": ["443"],
              "ipProtocols": ["TCP"]
            },
            {
              "ruleType": "NetworkRule",
              "name": "Windows-KMS",
              "description": "Windows Server activation — KMS servers",
              "sourceAddresses": $sources,
              "destinationAddresses": [
                "20.118.99.224",
                "40.83.235.53",
                "23.102.135.246"
              ],
              "destinationPorts": ["1688"],
              "ipProtocols": ["TCP"]
            }
          ]
        },

        {
          "ruleCollectionType": "FirewallPolicyFilterRuleCollection",
          "name": "App-Allow-WindowsUpdate",
          "priority": 200,
          "action": {"type": "Allow"},
          "rules": [
            {
              "ruleType": "ApplicationRule",
              "name": "WindowsUpdate-FQDNTags",
              "description": "Windows Update, Defender signatures, diagnostics",
              "sourceAddresses": $sources,
              "protocols": [
                {"protocolType": "Http",  "port": 80},
                {"protocolType": "Https", "port": 443}
              ],
              "fqdnTags": [
                "WindowsUpdate",
                "WindowsDiagnostics",
                "MicrosoftActiveProtectionService"
              ]
            }
          ]
        },

        {
          "ruleCollectionType": "FirewallPolicyFilterRuleCollection",
          "name": "App-Allow-AzureMgmt",
          "priority": 210,
          "action": {"type": "Allow"},
          "rules": [
            {
              "ruleType": "ApplicationRule",
              "name": "Azure-Management-FQDN",
              "description": "Azure portal, ARM API, storage, Azure CLI",
              "sourceAddresses": $sources,
              "protocols": [
                {"protocolType": "Https", "port": 443}
              ],
              "targetFqdns": [
                "management.azure.com",
                "login.microsoftonline.com",
                "*.blob.core.windows.net",
                "*.azure.com",
                "*.azureedge.net",
                "aka.ms"
              ]
            }
          ]
        },

        {
          "ruleCollectionType": "FirewallPolicyFilterRuleCollection",
          "name": "App-Allow-CRL-OCSP",
          "priority": 220,
          "action": {"type": "Allow"},
          "rules": [
            {
              "ruleType": "ApplicationRule",
              "name": "CRL-OCSP-FQDN",
              "description": "Certificate revocation (HTTP required — CRL/OCSP does not use HTTPS)",
              "sourceAddresses": $sources,
              "protocols": [
                {"protocolType": "Http", "port": 80}
              ],
              "targetFqdns": [
                "*.digicert.com",
                "*.microsoft.com",
                "ocsp.digicert.com",
                "crl.microsoft.com",
                "ctldl.windowsupdate.com",
                "mscrl.microsoft.com",
                "crl3.digicert.com",
                "crl4.digicert.com"
              ]
            }
          ]
        },

        {
          "ruleCollectionType": "FirewallPolicyFilterRuleCollection",
          "name": "App-Allow-M365",
          "priority": 230,
          "action": {"type": "Allow"},
          "rules": [
            {
              "ruleType": "ApplicationRule",
              "name": "M365-FQDN",
              "description": "Microsoft 365 — remove this collection if tenant does not use M365",
              "sourceAddresses": $sources,
              "protocols": [
                {"protocolType": "Https", "port": 443}
              ],
              "targetFqdns": [
                "*.office.com",
                "*.office365.com",
                "*.outlook.com",
                "*.sharepoint.com",
                "*.lync.com",
                "*.teams.microsoft.com",
                "*.onmicrosoft.com"
              ]
            }
          ]
        },

        {
          "ruleCollectionType": "FirewallPolicyFilterRuleCollection",
          "name": "Deny-All-Catchall",
          "priority": 65000,
          "action": {"type": "Deny"},
          "rules": [
            {
              "ruleType": "NetworkRule",
              "name": "Deny-All-Logged",
              "description": "Explicit deny — Azure implicit deny is not logged; this rule creates an audit trail",
              "sourceAddresses": ["*"],
              "destinationAddresses": ["*"],
              "destinationPorts": ["*"],
              "ipProtocols": ["Any"]
            }
          ]
        }

      ]
    }
  }' > /tmp/it1-fw-rules.json

if [ $? -ne 0 ] || [ ! -s /tmp/it1-fw-rules.json ]; then
  echo "✗ Failed to build rule JSON — check jq is available"
  exit 1
fi

echo "Rule JSON built ✓ ($(wc -c < /tmp/it1-fw-rules.json) bytes)"
echo ""
echo "Deploying rule collection group via REST PUT..."
echo "(single call — may take 20–40 seconds)"
echo ""

# ── Deploy via single REST PUT ─────────────────────────────
API_VERSION="2024-01-01"
POLICY_ID="/subscriptions/${POLICY_SUB_ID}/resourceGroups/${POLICY_RG}/providers/Microsoft.Network/firewallPolicies/${POLICY_NAME}"
GROUP_URI="https://management.azure.com${POLICY_ID}/ruleCollectionGroups/${GROUP_NAME}?api-version=${API_VERSION}"

result=$(az rest \
  --method PUT \
  --uri "$GROUP_URI" \
  --body @/tmp/it1-fw-rules.json 2>&1)

if echo "$result" | grep -q '"provisioningState"'; then
  state=$(echo "$result" | python3 -c \
    "import sys,json; d=json.load(sys.stdin); print(d.get('properties',{}).get('provisioningState','unknown'))" \
    2>/dev/null || echo "unknown")
  echo "✓ Deployed — provisioningState: $state"
else
  echo "✗ Deployment failed:"
  echo "$result" | head -20
  rm -f /tmp/it1-fw-rules.json
  exit 1
fi

rm -f /tmp/it1-fw-rules.json

# ── Verify ────────────────────────────────────────────────
echo ""
echo "Verifying rule collection group..."
az network firewall policy rule-collection-group show \
  --name "$GROUP_NAME" \
  --policy-name "$POLICY_NAME" \
  --resource-group "$POLICY_RG" \
  --query "properties.ruleCollections[].{Name:name, Priority:priority, Action:action.type, Rules:length(rules)}" \
  -o table

echo ""
echo "══════════════════════════════════════════════════"
echo " Firewall baseline rules deployed"
echo "══════════════════════════════════════════════════"
echo ""
echo "Expected rule collections:"
echo "  Name                       Priority  Action  Rules"
echo "  ─────────────────────────  ────────  ──────  ─────"
echo "  Net-Allow-Core             100       Allow   5"
echo "  App-Allow-WindowsUpdate    200       Allow   1"
echo "  App-Allow-AzureMgmt        210       Allow   1"
echo "  App-Allow-CRL-OCSP         220       Allow   1"
echo "  App-Allow-M365             230       Allow   1"
echo "  Deny-All-Catchall          65000     Deny    1"
echo ""
echo "To modify rules: edit the JSON in this script, set"
echo "ALLOW_OVERWRITE=\"true\", and re-run."

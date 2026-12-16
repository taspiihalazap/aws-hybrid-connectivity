#!/bin/bash
# Prints evidence of the running environment. Usage: status.sh [routes|vpn|services]
source "$(dirname "$0")/env.sh"; export AWS_DEFAULT_REGION=$CLOUD
case ${1:-vpn} in
routes) for t in NonProd Prod OnPrem Hub; do echo "== TGW route table: $t"
  aws ec2 search-transit-gateway-routes --transit-gateway-route-table-id $(out $CLOUD hybrid-network Rt$t) --filters Name=state,Values=active,blackhole \
   --query 'Routes[].[DestinationCidrBlock,Type,State,TransitGatewayAttachments[0].ResourceType]' --output text | sort | column -t | sed 's/^/  /'; done ;;
vpn) echo "== VPN tunnels"
  aws ec2 describe-vpn-connections --vpn-connection-ids $(out $CLOUD hybrid-network VpnId) --query 'VpnConnections[0].VgwTelemetry[].{Status:Status,BgpRoutes:AcceptedRouteCount,Message:StatusMessage}' --output table
  echo "== BGP on the on-prem router"; onprem "vtysh -c 'show ip bgp summary' | tail -5 | cut -c1-28,54-95; ip route show proto bgp" ;;
services) echo "== Resolver"; aws route53resolver list-resolver-endpoints --query 'ResolverEndpoints[].[Name,Direction,Status]' --output text
  aws route53resolver list-resolver-rules --query "ResolverRules[?Name=='hybrid-corp-internal'].[Name,DomainName,RuleType,Status]" --output text
  echo "== Firewall appliance: dropped packets"; aws ec2 get-console-output --latest --instance-id $(out $CLOUD hybrid-inspection ApplianceId) --query Output --output text | grep -a INSPECTION-DROP | grep -aoE 'SRC=[^ ]+ DST=[^ ]+|DPT=[0-9]+' | paste - - | sort | uniq -c
  echo "== CloudTrail logging"; aws cloudtrail get-trail-status --name hybrid-trail --query IsLogging
  echo "== AWS Config"; aws configservice describe-compliance-by-config-rule --query 'ComplianceByConfigRules[].[ConfigRuleName,Compliance.ComplianceType]' --output text
  echo "== RAM share"; aws ram get-resource-shares --resource-owner SELF --query "resourceShares[?name=='hybrid-tgw-share'].[name,status]" --output text ;;
esac

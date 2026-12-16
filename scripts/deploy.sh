#!/bin/bash
# Usage: deploy.sh [network|inspection]   (default: network = everything except the inspection appliance)
set -e; source "$(dirname "$0")/env.sh"
RAW=${RAW:-https://raw.githubusercontent.com/taspiihalazap/aws-hybrid-connectivity/main}
if [ "${1:-network}" = inspection ]; then stack $CLOUD hybrid-inspection 04-inspection.yaml; exit; fi

stack $ONPREM hybrid-onprem 01-onprem.yaml
stack $CLOUD hybrid-network 02-cloud-network.yaml OnPremPublicIp=$(out $ONPREM hybrid-onprem PublicIp)

VPN=$(out $CLOUD hybrid-network VpnId)
ATT=$(aws ec2 describe-transit-gateway-attachments --region $CLOUD --filters Name=resource-id,Values=$VPN \
  --query 'TransitGatewayAttachments[0].TransitGatewayAttachmentId' --output text)
aws ec2 create-tags --region $CLOUD --resources $ATT --tags Key=Name,Value=hybrid-vpn-attach
aws ec2 associate-transit-gateway-route-table --region $CLOUD --transit-gateway-attachment-id $ATT \
  --transit-gateway-route-table-id $(out $CLOUD hybrid-network RtOnPrem) >/dev/null || true
for t in RtNonProd RtProd RtHub; do
  aws ec2 enable-transit-gateway-route-table-propagation --region $CLOUD --transit-gateway-attachment-id $ATT \
    --transit-gateway-route-table-id $(out $CLOUD hybrid-network $t) >/dev/null || true
done

stack $CLOUD hybrid-dns 03-dns.yaml & stack $CLOUD hybrid-governance 05-governance.yaml &
onprem "curl -fsSL $RAW/scripts/onprem-setup.sh -o /root/setup.sh && bash /root/setup.sh $VPN $CLOUD"
wait; echo DEPLOY-DONE

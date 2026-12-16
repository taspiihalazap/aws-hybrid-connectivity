#!/bin/bash
# Deletes only the hybrid-* stacks created by deploy.sh
source "$(dirname "$0")/env.sh"
del() { aws cloudformation delete-stack --region $1 --stack-name $2; }
gone() { aws cloudformation wait stack-delete-complete --region $1 --stack-name $2 && echo "deleted $2" || echo "FAILED $2"; }
B=$(out $CLOUD hybrid-governance Bucket)
aws cloudtrail stop-logging --region $CLOUD --name hybrid-trail
aws configservice stop-configuration-recorder --region $CLOUD --configuration-recorder-name hybrid-recorder
del $CLOUD hybrid-inspection; del $CLOUD hybrid-dns
sleep 60; [ -n "$B" ] && aws s3 rm s3://$B --recursive --quiet; del $CLOUD hybrid-governance
gone $CLOUD hybrid-inspection; gone $CLOUD hybrid-dns; gone $CLOUD hybrid-governance
VPN=$(out $CLOUD hybrid-network VpnId)
ATT=$(aws ec2 describe-transit-gateway-attachments --region $CLOUD --filters Name=resource-id,Values=$VPN \
  --query 'TransitGatewayAttachments[0].TransitGatewayAttachmentId' --output text)
aws ec2 disassociate-transit-gateway-route-table --region $CLOUD --transit-gateway-attachment-id $ATT \
  --transit-gateway-route-table-id $(out $CLOUD hybrid-network RtOnPrem) >/dev/null; sleep 60
del $CLOUD hybrid-network; gone $CLOUD hybrid-network
del $ONPREM hybrid-onprem; gone $ONPREM hybrid-onprem
echo CLEANUP-DONE

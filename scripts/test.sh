#!/bin/bash
# End-to-end checks from both sides of the tunnel
source "$(dirname "$0")/env.sh"
CHECK='
ping_() { ping -c2 -W2 $2 >/dev/null && r=OK || r=BLOCKED; printf "  ping %-22s %s\n" "$1" $r; }
web_()  { curl -s -m5 -o /dev/null http://$2 && r=OK || r=BLOCKED; printf "  http %-22s %s\n" "$1" $r; }
dns_()  { a=$(getent ahostsv4 $1 | head -1 | cut -d" " -f1); printf "  dns  %-22s %s\n" "$1" "${a:-FAILED}"; }
'
echo "== From on-prem (192.168.1.10) =="
onprem "$CHECK"'
ping_ Dev 10.10.1.10; ping_ Staging 10.20.1.10; ping_ Prod 10.30.1.10
web_ Dev:80 10.10.1.10:80; web_ Dev:8080 10.10.1.10:8080
for n in dev staging prod; do echo "  dns  $n.cloud.internal -> $(dig +short +time=3 @192.168.1.10 $n.cloud.internal)"; done'
echo "== From Dev (10.10.1.10) =="
DEV=$(out $CLOUD hybrid-network DevHostId); K=$(mktemp -u); ssh-keygen -q -t ed25519 -N '' -f $K
aws ec2-instance-connect send-ssh-public-key --region $CLOUD --instance-id $DEV --instance-os-user ec2-user --ssh-public-key file://$K.pub >/dev/null
ssh -i $K -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ProxyCommand="aws ec2-instance-connect open-tunnel --region $CLOUD --instance-id $DEV" ec2-user@$DEV "$CHECK"'
ping_ Staging 10.20.1.10; ping_ Prod 10.30.1.10; ping_ On-prem 192.168.1.10
dns_ app.corp.internal; dns_ prod.cloud.internal'
rm -f $K $K.pub

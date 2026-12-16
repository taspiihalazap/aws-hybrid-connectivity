#!/bin/bash
# Runs ON the on-prem router. Usage: onprem-setup.sh <vpn-id> <cloud-region>
# The pre-shared keys are read from the VPN API by the instance role, never stored in this repo.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
VPN=$1 REGION=$2
mkdir -p /etc/dnsmasq.d
cat > /etc/dnsmasq.d/hybrid.conf <<'D'
bind-interfaces
listen-address=192.168.1.10
no-resolv
server=169.254.169.253
local=/corp.internal/
address=/app.corp.internal/192.168.1.10
server=/cloud.internal/10.100.2.5
server=/cloud.internal/10.100.3.5
D
cloud-init status --wait >/dev/null || true
apt-get -o DPkg::Lock::Timeout=300 update -q >/dev/null
apt-get -o DPkg::Lock::Timeout=300 install -yq libreswan frr dnsmasq bind9-dnsutils python3-boto3 >/dev/null

cat > /etc/sysctl.d/99-vpn.conf <<'D'
net.ipv4.ip_forward=1
net.ipv4.conf.all.rp_filter=0
net.ipv4.conf.default.rp_filter=0
net.ipv4.conf.ens5.rp_filter=0
D
sysctl -q --system || true

python3 - "$VPN" "$REGION" <<'P'
import sys, os, boto3, xml.etree.ElementTree as E
v = boto3.client('ec2', region_name=sys.argv[2]).describe_vpn_connections(VpnConnectionIds=[sys.argv[1]])['VpnConnections'][0]
conf, sec, nb = '', '', []
for i, t in enumerate(E.fromstring(v['CustomerGatewayConfiguration']).findall('ipsec_tunnel'), 1):
    g = t.findtext
    me, aws = g('customer_gateway/tunnel_outside_address/ip_address'), g('vpn_gateway/tunnel_outside_address/ip_address')
    conf += f"""conn tunnel{i}
    authby=secret
    auto=start
    ikev2=insist
    left=%defaultroute
    leftid={me}
    right={aws}
    leftsubnet=0.0.0.0/0
    rightsubnet=0.0.0.0/0
    ike=aes256-sha2_256;modp2048
    phase2alg=aes256-sha2_256;modp2048
    ikelifetime=8h
    salifetime=1h
    dpddelay=10
    mark={i}00/0xffffffff
    vti-interface=vti{i}
    vti-routing=no
    leftvti={g('customer_gateway/tunnel_inside_address/ip_address')}/30

"""
    sec += f'{me} {aws} : PSK "{g("ike/pre_shared_key")}"\n'
    nb.append(g('vpn_gateway/tunnel_inside_address/ip_address'))
open('/etc/ipsec.d/aws.conf', 'w').write(conf)
fd = os.open('/etc/ipsec.d/aws.secrets', os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, sec.encode()); os.close(fd)
n = ''.join(f' neighbor {x} remote-as 64512\n neighbor {x} timers 10 30\n' for x in nb)
open('/etc/frr/frr.conf', 'w').write(f"""frr defaults traditional
hostname onprem
ip route 192.168.0.0/16 blackhole
route-map SETSRC permit 10
 set src 192.168.1.10
ip protocol bgp route-map SETSRC
router bgp 65000
 bgp router-id 192.168.1.10
 no bgp ebgp-requires-policy
{n} address-family ipv4 unicast
  network 192.168.0.0/16
  maximum-paths 1
 exit-address-family
""")
P
sed -i 's/^bgpd=no/bgpd=yes/' /etc/frr/daemons
systemctl enable -q ipsec frr dnsmasq
systemctl restart ipsec; sleep 15
for i in 1 2; do sysctl -qw net.ipv4.conf.vti$i.disable_policy=1 net.ipv4.conf.vti$i.rp_filter=0 || true; done
systemctl restart frr dnsmasq; sleep 30
ipsec trafficstatus | sed 's/ id=.*//' ; vtysh -c 'show ip bgp summary'

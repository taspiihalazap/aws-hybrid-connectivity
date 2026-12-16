# AWS Hybrid Connectivity

A hybrid network that joins a simulated on-premises data centre to four AWS VPCs through a segmented **Transit Gateway** and a **BGP Site-to-Site VPN**, with two-way **hybrid DNS** and **centralised traffic inspection**. Everything is CloudFormation plus a few shell scripts.

![Architecture](docs/architecture.png)

## Design

| Network | CIDR | Region | TGW route table |
|---|---|---|---|
| Dev | 10.10.0.0/16 | us-east-2 | NonProd |
| Staging | 10.20.0.0/16 | us-east-2 | NonProd |
| Prod | 10.30.0.0/16 | us-east-2 | Prod |
| Hub (DNS + inspection) | 10.100.0.0/16 | us-east-2 | Hub |
| On-premises (simulated) | 192.168.0.0/16 | us-west-2 | OnPrem (VPN) |

- **Segmentation:** default TGW association and propagation are off. Dev and Staging can talk to each other; Prod is isolated from both, with explicit blackhole routes.
- **VPN:** the on-prem router is an Ubuntu EC2 instance running Libreswan (two route-based IPsec tunnels) and FRR (BGP, ASN 65000 to 64512). It reads the pre-shared keys from the VPN API with its IAM role, so no key is stored in this repo.
- **Hybrid DNS:** on-prem resolves `cloud.internal` through a Route 53 Resolver inbound endpoint. The VPCs resolve `corp.internal` through an outbound endpoint and a forwarding rule.
- **Inspection:** static TGW routes send all on-prem to spoke traffic through a firewall in the Hub VPC. TGW appliance mode is on, to keep both directions of a flow in the same AZ.
- **Governance:** CloudTrail, AWS Config (no security group open to SSH from the internet) and a RAM share for the Transit Gateway.

## Results

| Test | Result |
|---|---|
| On-prem to Dev, Staging, Prod | OK |
| Dev to Staging | OK |
| Dev to Prod | Blocked by TGW segmentation |
| On-prem to Dev port 80 | OK |
| On-prem to Dev port 8080 | OK before inspection, **blocked after** |
| On-prem resolves `prod.cloud.internal` | 10.30.1.10 |
| Dev resolves `app.corp.internal` | 192.168.1.10 |

| | |
|---|---|
| **VPCs** ![](docs/screenshots/01-vpcs.png) | **TGW attachments** ![](docs/screenshots/02-tgw-attachments.png) |
| **TGW route tables** ![](docs/screenshots/03-tgw-route-tables.png) | **Both VPN tunnels up** ![](docs/screenshots/04-vpn-tunnels-up.png) |
| **Tests before inspection** ![](docs/screenshots/06-test-before-inspection.png) | **Tests after inspection** ![](docs/screenshots/07-test-after-inspection.png) |
| **BGP, DNS, dropped packets, governance** ![](docs/screenshots/08-bgp-dns-governance.png) | **Resolver inbound endpoint** ![](docs/screenshots/05-resolver-inbound.png) |

## Run it

From AWS CloudShell:

```bash
git clone https://github.com/taspiihalazap/aws-hybrid-connectivity && cd aws-hybrid-connectivity
scripts/deploy.sh               # network, VPN, DNS, governance (about 20 min)
scripts/test.sh                 # checks from both sides
scripts/deploy.sh inspection    # insert the firewall
scripts/test.sh                 # port 8080 is now blocked
scripts/cleanup.sh              # delete everything
```

The Transit Gateway attachments, VPN, Resolver endpoints and EC2 instances are billed by the hour, so run the cleanup as soon as you finish.

## Limitations

- **Firewall:** AWS Network Firewall was refused on this Free-plan account (`SubscriptionRequiredException`), so inspection uses an nftables EC2 appliance. `templates/optional/network-firewall.yaml` is the managed version; it passes linting but was **not deployed**.
- **Single AZ:** the lab uses one AZ and one firewall to save cost. Production needs at least two of each.
- **RAM:** the share exists but has no second account attached.
- **Two regions:** on-prem runs in its own region, so the VPN really crosses regions. This also stays inside the default limit of five VPCs per region.

# Secure Bastion Gateway | Terraform, WireGuard and AWS Network Isolation

A short-lived AWS infrastructure lab examining secure access to private EC2 instances, Linux hardening, failure recovery and audit visibility. Terraform provisions the network and instances; WireGuard gates administrative access to the bastion, which provides SSH access to a private target.

The goal was to test the access path and its failure modes rather than leave a permanent service running. The environment was destroyed after validation.

## Architecture

![Secure Bastion Gateway network diagram](docs/diagrams/architecture.svg)

This was a two-Availability-Zone subnet layout with a single active NAT instance and a bastion Auto Scaling Group maintaining one instance. It was **not** an end-to-end highly available architecture: NAT remained a single point of failure.

The architecture separates the administrator's encrypted access path from the private target's outbound traffic. The bastion Auto Scaling Group replaced a single host; it was not active-active high availability. The NAT instance was a shared single point of failure.

See [architecture](docs/architecture.md) for trust boundaries and [design decisions](docs/design-decisions.md) for trade-offs.

### Administrative access path

**Administrator (WireGuard + SSH)** → **Bastion VPN endpoint (UDP/51820)** → **SSH jump through bastion (TCP/22)** → **Private EC2 target**

The bastion's WireGuard ingress was restricted to the administrator's public IPv4 `/32`. The private target had no public IPv4 address and accepted SSH only from the bastion security group. Key-based SSH authentication was used for the jump.

[View the expanded access path diagram](docs/diagrams/access-path.svg).


## What I built

| Area | Implementation |
| --- | --- |
| Networking | Custom VPC; public and private subnets in two Availability Zones; route tables and gateway endpoints |
| Secure administration | WireGuard VPN to a bastion, with key-based SSH access to a private EC2 target |
| Bastion replacement | Auto Scaling Group maintaining one bastion, launch template and Elastic IP association |
| Private egress | NAT instance, source/destination checking disabled; private default routes through the NAT |
| Access restrictions | Private target SSH allowed from the bastion security group; no public IPv4 on the target |
| Audit and alerts | CloudTrail, VPC Flow Logs, SSH and WireGuard log metrics, CloudWatch alarms and SNS notifications |

## What the tests showed

| Exercise | Recorded observation |
| --- | --- |
| WireGuard access after administrator public-IP change | Security-group `/32` updated; 3/3 VPN pings succeeded, 0% packet loss, 28.893 ms mean RTT |
| Private-instance baseline | 3/3 HTTPS calls returned HTTP 200; mean response time ~0.213 seconds; TCP port 443 reachable |
| NAT outage | HTTPS changed from 3/3 successes to 0/3; each of the three failed calls timed out at approximately 4 seconds (curl exit 28) |
| NAT recovery | 3/3 HTTPS calls returned HTTP 200 after NAT restart; mean response time ~0.190 seconds |
| Access independence | SSH to the private target remained available while NAT was stopped |
| Private ingress | One inbound rule: TCP/22 from the bastion security group; zero public IPv4 CIDR ingress rules |
| Audit records | CloudTrail delivered audit files; VPC Flow Logs recorded ACCEPT and REJECT traffic; SNS delivery was confirmed during alarm testing |
| Cleanup | 62 Terraform-managed resources destroyed, all three EC2 instances terminated, and targeted residual-resource checks returned empty results |

These are samples from controlled test windows, **not** availability guarantees or penetration-test findings. See [validation results](docs/validation-results.md).

### Resilience: outage and dependency boundaries

![NAT outage test: before, during and after](docs/diagrams/nat-outage-test.svg)

![Failure domains and route dependencies](docs/diagrams/recovery-and-dependencies.svg)

### Monitoring and audit flow

![CloudWatch, SNS, CloudTrail and VPC Flow Logs](docs/diagrams/observability.svg)

### Verified teardown

![Controlled Terraform destroy and AWS-side verification](docs/diagrams/closeout.svg)

**Selected captured evidence:** [SNS subscription confirmed](docs/images/sns-subscription-confirmed-redacted.png) and [WireGuard no-receive diagnostic](docs/images/wireguard-zero-rx-redacted.png). The latter documents a troubleshooting condition before the `/32` ingress correction; it is not presented as the final working state.


## Repository guide

- [Architecture and access paths](docs/architecture.md)
- [Implementation trade-offs](docs/design-decisions.md)
- [Validation results and limitations](docs/validation-results.md)
- [Reproduction and cleanup](docs/deployment.md)

The Terraform configuration and startup scripts in this repository document the final lab implementation. Review the [deployment guide](docs/deployment.md) before recreating any resources.

## Project status

The lab is offline. Terraform completed a guarded destruction of 62 resources, with the bastion, NAT and private target terminated. Follow-up checks found no remaining Bastion Elastic IP allocations, VPC, VPC Flow Logs, Bastion CloudWatch log groups or CloudTrail trails. The shared remote-state backend was intentionally retained because it also serves other work.

The exercise did not implement multi-NAT failover, active-active bastions, automated cost-triggered shutdown or production-level intrusion detection. Budget notifications were configured. The infrastructure was intentionally short-lived to control cost.

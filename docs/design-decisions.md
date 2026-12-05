# Design decisions

## VPN before administrative SSH

A WireGuard tunnel made the bastion's administration path narrower than a directly exposed SSH service. The AWS ingress rule permitted the administrator's current public `/32`, while SSH from the bastion to the private target was restricted by security-group reference. This required maintaining the allowlist when the administrator's public IP changed; the failure and correction were tested.

## Bastion replacement versus full high availability

The Auto Scaling Group maintained one bastion instance. This enabled replacement after instance failure without paying for two permanently active bastions. A replacement still incurs bootstrapping and connectivity restoration time; a one-instance ASG is not active-active high availability.

## NAT instance versus NAT gateways

The lab used a NAT instance to learn the route, forwarding and failure behaviour at EC2 level while limiting cost. Source/destination checking was disabled and the private routes pointed to the NAT. This design has a clear single point of failure, demonstrated by the controlled outage. NAT gateways or redundant NAT instances could improve resilience at additional cost and complexity.

## Evidence-based monitoring

SSH authentication failures and WireGuard staleness were represented by CloudWatch log metric filters and alarms. Alarm transitions and SNS email delivery were tested separately from basic resource provisioning. CloudTrail and VPC Flow Logs were added for control-plane and network records, respectively. The collected samples describe activity in the test window, not continuous security coverage.

## Rebuildability and cost

Terraform defined the infrastructure and a saved destruction plan was verified against an explicit resource allowlist before apply. The test environment was dismantled at the end; keeping the remote-state backend was deliberate because that backend is shared with other work. Cost alerts were used, while an automatic cost watchdog was not implemented.

# Architecture and access paths

![AWS network architecture](diagrams/architecture.svg)

The lab was deployed in `ap-south-1` in a custom VPC with public and private subnets across two Availability Zones. Public subnets routed to an internet gateway. Both private subnet route tables pointed their default route at a single NAT instance.

## Administrative access

The administrator first established a WireGuard tunnel to the bastion. SSH to the private target then traversed the bastion, with the private target's ingress rule allowing TCP/22 from the **bastion security group** rather than a public CIDR. The target had no public IPv4 address.

The WireGuard listener's ingress was restricted to an administrator `/32` public IPv4. When that public address changed during testing, the tunnel showed no inbound traffic until the rule was updated. The corrected rule restored connectivity without changing instances.

## Private outbound traffic

The target's VPC route table sent internet-bound IPv4 traffic to the NAT instance. Source/destination checking was disabled on that instance. Private-instance SSH continued to work during a controlled NAT outage, but three external HTTPS requests timed out. The same tests succeeded after restart.

## Recovery and observability

An Auto Scaling Group maintained one bastion and could replace an unhealthy instance. CloudWatch collected SSH and WireGuard log signals and alarm state; SNS notification delivery was exercised. CloudTrail recorded AWS control-plane activity, and VPC Flow Logs provided network-flow visibility. Recorded flow decisions are not proof that all unwanted traffic was blocked or that the design is immune to attack.

## Design boundary

This lab did not provide simultaneous bastions, redundant NAT instances or cross-Region recovery. A single NAT instance was an intentional cost trade-off. Audit exports and raw test evidence are held privately rather than published with access identifiers and console screenshots.

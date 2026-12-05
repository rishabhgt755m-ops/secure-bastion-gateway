# Validation results

The results below were recorded from controlled tests. Each result is scoped to its own test window and should not be extrapolated to production uptime or security guarantees.

## VPN recovery after a changed administrator address

The administrator's public IPv4 changed while the WireGuard listener security group still allowed an older `/32`. The client showed an active tunnel with no received data, and VPN ping failed. An isolated Terraform update changed only the WireGuard ingress rule; it made no resource additions or deletions. Afterward **3/3** ICMP replies arrived, with **0%** loss and mean round-trip time **28.893 ms**. TCP/22 on the tunnel endpoint was reachable.

## Private target access and egress

The private target had no public IPv4 and one SSH ingress rule referencing the bastion security group. SSH via the bastion succeeded. Before the NAT test, three requests to an external HTTPS endpoint returned **HTTP 200** with response times **0.253156, 0.190800, 0.196081 seconds**. TCP connectivity to `1.1.1.1:443` succeeded.

![Observed NAT outage test](diagrams/nat-outage-test.svg)

## NAT failure and restart

A second pre-outage run returned HTTP 200 for all three HTTPS requests (**0.191953, 0.195057, 0.188206 seconds**). Once the NAT instance was stopped, three requests timed out at approximately **4.002 seconds** each, with curl exit code **28** and HTTP output **000**. Private SSH still completed successfully. After NAT restart and healthy instance checks, all three requests returned HTTP 200 (**0.190006, 0.191406, 0.189990 seconds**). This verifies loss and restoration of the tested outbound path, not a fixed recovery-time objective.

## Observability and audits

During the lab, CloudTrail delivered audit objects into its S3 destination. Eight audit files were exported before teardown. A VPC Flow Log was active and delivering to CloudWatch; the inspected sample included 18 ACCEPT and 61 REJECT records plus two other records. These counts reflect the examined flow-log dataset, not the NAT test alone. SSH-failure and WireGuard-stale alarms were exercised, including alarm recovery, and SNS email delivery was confirmed.

## Final removal

Terraform's saved destroy plan was checked against exactly **62** approved managed-resource addresses, with no additions or updates. Apply reported `62 destroyed` and zero remaining state addresses. Three tracked EC2 instances showed `terminated`. Further API checks found no matching Bastion Elastic IPs, VPC, VPC Flow Logs, CloudWatch log groups or CloudTrail trails. This is a targeted AWS resource check, not a billing reconciliation for the entire account. A shared state backend was retained deliberately.

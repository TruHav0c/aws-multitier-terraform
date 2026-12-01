# Automated Multi-Tier Secure Web Architecture (AWS + Terraform)

Declarative Infrastructure as Code (IaC) deployment of a highly available, multi-tier web architecture in AWS (`us-east-1`) using Terraform.

## Architecture Overview

- **Networking (`vpc.tf`):** Custom `10.0.0.0/16` VPC spanning two Availability Zones (`us-east-1a`, `us-east-1b`) with 2 Public Subnets, 2 Private Application Subnets, and 2 Isolated Private Database Subnets, backed by an Internet Gateway and NAT Gateway.
- **Security (`security.tf`):** Tiered Security Groups enforcing least-privilege traffic flow (`Internet -> ALB -> Private EC2 -> Private RDS`) plus a stateless Network ACL protecting the database subnets.
- **Database & Storage (`storage_db.tf`):** Private Amazon RDS MySQL 8.0 instance (`publicly_accessible = false`) and a private Amazon S3 static asset bucket with Block Public Access enabled.
- **Compute & Load Balancing (`compute.tf`):** Internet-facing Application Load Balancer forwarding HTTP traffic to an Auto Scaling Group of Amazon Linux 2023 `t3.micro` instances running Apache/PHP across private subnets.

## Deployment & Teardown

```bash
terraform init
terraform validate
terraform plan
terraform apply
terraform destroy

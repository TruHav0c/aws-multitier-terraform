output "vpc_id" {
  description = "Custom VPC ID"
  value       = aws_vpc.main.id
}

output "alb_url" {
  description = "Public URL of the Application Load Balancer"
  value       = "http://${aws_lb.app.dns_name}"
}

output "rds_endpoint" {
  description = "Private RDS MySQL endpoint"
  value       = aws_db_instance.mysql.address
}

output "s3_bucket_name" {
  description = "Private S3 bucket for static assets"
  value       = local.s3_bucket_name
}

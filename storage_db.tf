# Random suffix for globally unique S3 bucket name (provisioned via AWS CLI due to Learner Lab S3 ObjectLock SCP)
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

locals {
  s3_bucket_name = "multitier-cloud-proj-assets-3921e65d"
}

# 1. RDS DB Subnet Group (Locked inside Private DB Subnets across 2 AZs)
resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-db-subnet-group"
  subnet_ids = aws_subnet.private_db[*].id

  tags = {
    Name = "${var.project_name}-db-subnet-group"
  }
}

# Generate a secure random password for RDS
resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# 2. Managed Amazon RDS MySQL Instance (Zero Public Exposure)
resource "aws_db_instance" "mysql" {
  identifier             = "${var.project_name}-mysql"
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp2"
  db_name                = "webappdb"
  username               = "admin"
  password               = random_password.db_password.result
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false
  multi_az               = false
  skip_final_snapshot    = true
  monitoring_interval    = 0

  tags = {
    Name = "${var.project_name}-rds-mysql"
  }
}

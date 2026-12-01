# 1. Fetch latest Amazon Linux 2023 AMI ID
data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# 2. EC2 Launch Template (Private Subnets, IAM Instance Profile, Automated App Setup)
resource "aws_launch_template" "app" {
  name_prefix   = "${var.project_name}-lt-"
  image_id      = data.aws_ssm_parameter.al2023_ami.value
  instance_type = "t3.micro"

  iam_instance_profile {
    name = "LabInstanceProfile"
  }

  vpc_security_group_ids = [aws_security_group.ec2.id]

  user_data = base64encode(<<-EOF
    #!/bin/bash
    dnf update -y
    dnf install -y httpd php php-mysqlnd awscli
    systemctl enable httpd
    systemctl start httpd

    # Pull static architecture metadata from the private S3 bucket
    mkdir -p /var/www/html/static
    aws s3 cp s3://${local.s3_bucket_name}/static/architecture-info.json /var/www/html/static/architecture-info.json || echo '{"status":"S3 fallback"}' > /var/www/html/static/architecture-info.json

    # Create dynamic PHP status & RDS verification app
    cat <<'PHPAPP' > /var/www/html/index.php
    <?php
    $token = @file_get_contents("http://169.254.169.254/latest/api/token", false, stream_context_create([
        "http" => ["method" => "PUT", "header" => "X-aws-ec2-metadata-token-ttl-seconds: 60"]
    ]));
    $ctx = stream_context_create(["http" => ["header" => "X-aws-ec2-metadata-token: $token"]]);
    $az = @file_get_contents("http://169.254.169.254/latest/meta-data/placement/availability-zone", false, $ctx) ?: "unknown";
    $ip = @file_get_contents("http://169.254.169.254/latest/meta-data/local-ipv4", false, $ctx) ?: "unknown";
    $instance = @file_get_contents("http://169.254.169.254/latest/meta-data/instance-id", false, $ctx) ?: "unknown";

    $s3_raw = @file_get_contents("/var/www/html/static/architecture-info.json");
    $s3_data = json_decode($s3_raw, true);

    $db_host = "${aws_db_instance.mysql.address}";
    $db_name = "webappdb";
    $db_user = "admin";
    $db_pass = '${random_password.db_password.result}';

    $db_status = "Disconnected";
    $hit_count = 0;
    $mysqli = @new mysqli($db_host, $db_user, $db_pass, $db_name);
    if (!$mysqli->connect_error) {
        $db_status = "Connected (Private RDS MySQL 8.0)";
        $mysqli->query("CREATE TABLE IF NOT EXISTS traffic_log (id INT AUTO_INCREMENT PRIMARY KEY, instance_id VARCHAR(64), az VARCHAR(32), visited_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)");
        $stmt = $mysqli->prepare("INSERT INTO traffic_log (instance_id, az) VALUES (?, ?)");
        $stmt->bind_param("ss", $instance, $az);
        $stmt->execute();
        $res = $mysqli->query("SELECT COUNT(*) AS total FROM traffic_log");
        if ($row = $res->fetch_assoc()) { $hit_count = $row['total']; }
        $mysqli->close();
    }
    ?>
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <title>Multi-Tier Secure AWS Architecture</title>
      <style>
        body { font-family: system-ui, sans-serif; background: #0f172a; color: #f8fafc; max-width: 780px; margin: 40px auto; padding: 20px; }
        .card { background: #1e293b; border: 1px solid #334155; border-radius: 10px; padding: 20px; margin-bottom: 18px; }
        h1 { color: #38bdf8; margin-top: 0; }
        .badge { display: inline-block; background: #10b981; color: #022c22; font-weight: bold; padding: 4px 10px; border-radius: 999px; font-size: 0.85rem; }
        code { background: #0f172a; padding: 2px 6px; border-radius: 4px; color: #fbbf24; }
      </style>
    </head>
    <body>
      <div class="card">
        <h1>Automated Multi-Tier Secure Web Architecture</h1>
        <span class="badge">LIVE &amp; HEALTHY</span>
        <p>Served via Application Load Balancer &rarr; Private EC2 Auto Scaling Group &rarr; Private RDS &amp; S3.</p>
      </div>
      <div class="card">
        <h3>Compute &amp; Availability Zone Tier</h3>
        <p><strong>Instance ID:</strong> <code><?= htmlspecialchars($instance) ?></code></p>
        <p><strong>Private IPv4:</strong> <code><?= htmlspecialchars($ip) ?></code> (Zero Public IP)</p>
        <p><strong>Availability Zone:</strong> <code><?= htmlspecialchars($az) ?></code></p>
      </div>
      <div class="card">
        <h3>Database Tier (Private Subnet RDS)</h3>
        <p><strong>RDS Status:</strong> <code><?= htmlspecialchars($db_status) ?></code></p>
        <p><strong>RDS Endpoint:</strong> <code><?= htmlspecialchars($db_host) ?></code></p>
        <p><strong>Recorded ALB Requests in MySQL:</strong> <code><?= $hit_count ?></code></p>
      </div>
      <div class="card">
        <h3>Storage Tier (Private S3 Bucket)</h3>
        <p><strong>Bucket:</strong> <code>${local.s3_bucket_name}</code></p>
        <p><strong>Manifest Storage Tier:</strong> <code><?= htmlspecialchars($s3_data['storage_tier'] ?? 'Loaded') ?></code></p>
      </div>
    </body>
    </html>
    PHPAPP
    rm -f /var/www/html/index.html
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.project_name}-app-node"
    }
  }
}

# 3. Application Load Balancer (Public Subnets across 2 AZs)
resource "aws_lb" "app" {
  name               = "${var.project_name}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  tags = {
    Name = "${var.project_name}-alb"
  }
}

# 4. Target Group & HTTP Health Check
resource "aws_lb_target_group" "app" {
  name     = "${var.project_name}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/index.php"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

# 5. ALB HTTP Listener
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# 6. Auto Scaling Group (Private App Subnets across 2 AZs)
resource "aws_autoscaling_group" "app" {
  name                = "${var.project_name}-asg"
  desired_capacity    = 2
  min_size            = 2
  max_size            = 4
  vpc_zone_identifier = aws_subnet.private_app[*].id
  target_group_arns   = [aws_lb_target_group.app.arn]
  health_check_type   = "ELB"
  health_check_grace_period = 120

  launch_template {
    id      = aws_launch_template.app.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.project_name}-asg-instance"
    propagate_at_launch = true
  }
}

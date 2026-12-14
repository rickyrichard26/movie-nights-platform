resource "aws_lb" "this" {
  name                       = substr("${var.prefix}-alb", 0, 32)
  load_balancer_type         = "application"
  subnets                    = var.public_subnet_ids # 2 zones
  security_groups            = [var.alb_sg_id]
  drop_invalid_header_fields = true
  tags                       = { Name = "${var.prefix}-alb" }
}

resource "aws_lb_target_group" "app" {
  name        = substr("${var.prefix}-tg", 0, 32)
  vpc_id      = var.vpc_id
  port        = 30080 # Traefik NodePort on every k3s node
  protocol    = "HTTP"
  target_type = "instance"
  health_check {
    path                = "/readyz" # through the ingress -> app pods (checks DB + bucket)
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
  deregistration_delay = 30
  tags                 = { Name = "${var.prefix}-tg" }
}

# Self-signed cert (no domain in the lab). Browser warns; a real domain + ACM-issued cert removes it (ADR 0004).
resource "tls_private_key" "this" {
  algorithm = "RSA"
  rsa_bits  = 2048
}
resource "tls_self_signed_cert" "this" {
  private_key_pem       = tls_private_key.this.private_key_pem
  validity_period_hours = 24 * 30
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
  subject { common_name = "${var.prefix}.movie-nights.local" }
  dns_names = ["*.elb.amazonaws.com", "${var.prefix}.movie-nights.local"]
}
resource "aws_acm_certificate" "this" {
  private_key      = tls_private_key.this.private_key_pem
  certificate_body = tls_self_signed_cert.this.cert_pem
  tags             = { Name = "${var.prefix}-selfsigned" }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.this.arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

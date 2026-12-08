output "alb_dns_name" {
  description = "DNS público do Application Load Balancer."
  value       = aws_lb.web.dns_name
}

output "url" {
  description = "URL do site servido atrás do ALB."
  value       = "http://${aws_lb.web.dns_name}"
}

output "target_group_arn" {
  description = "ARN do Target Group que recebe o tráfego do ALB."
  value       = aws_lb_target_group.web.arn
}

output "autoscaling_group_name" {
  description = "Nome do Auto Scaling Group."
  value       = aws_autoscaling_group.web.name
}

output "asg_name" { value = aws_autoscaling_group.agents.name }
output "server_instance_id" { value = aws_instance.server.id }

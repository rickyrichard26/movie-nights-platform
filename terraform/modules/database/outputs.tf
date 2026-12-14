output "primary_ip" { value = local.ips[0] }
output "replica_ip" { value = local.ips[1] }
output "instance_ids" { value = aws_instance.db[*].id }

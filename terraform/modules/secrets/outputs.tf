output "param_prefix" { value = local.base }
output "k3s_token_param" { value = aws_ssm_parameter.k3s_token.name }

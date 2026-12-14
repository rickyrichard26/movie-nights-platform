variable "prefix" { type = string }
variable "vpc_cidr" { type = string }
variable "azs" { type = list(string) }
variable "nat_type" { type = string }
variable "ami_id" { type = string }
variable "profile" { type = string }

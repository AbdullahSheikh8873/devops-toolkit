output "vpc_id" {
  description = "VPC ID. Input `vpc_id` for security-groups, compute, database and other folders."
  value       = aws_vpc.this.id
}

output "vpc_arn" {
  description = "VPC ARN."
  value       = aws_vpc.this.arn
}

output "vpc_cidr_block" {
  description = "IPv4 CIDR block of the VPC."
  value       = aws_vpc.this.cidr_block
}

output "azs" {
  description = "Availability Zones used, in subnet order."
  value       = local.azs
}

output "public_subnet_ids" {
  description = "Public subnet IDs (one per AZ): load balancers, bastion, NAT Gateways."
  value       = aws_subnet.public[*].id
}

output "public_subnet_cidrs" {
  description = "Public subnet CIDR blocks."
  value       = aws_subnet.public[*].cidr_block
}

output "private_subnet_ids" {
  description = "Private (application) subnet IDs (one per AZ): EC2, ASG, ECS, EKS, Lambda in VPC."
  value       = aws_subnet.private[*].id
}

output "private_subnet_cidrs" {
  description = "Private subnet CIDR blocks."
  value       = aws_subnet.private[*].cidr_block
}

output "database_subnet_ids" {
  description = "Isolated database subnet IDs (one per AZ, no internet route): RDS, ElastiCache."
  value       = aws_subnet.database[*].id
}

output "database_subnet_cidrs" {
  description = "Database subnet CIDR blocks."
  value       = aws_subnet.database[*].cidr_block
}

output "database_subnet_group_name" {
  description = "RDS DB subnet group name (null when create_database_subnet_group = false)."
  value       = try(aws_db_subnet_group.this[0].name, null)
}

output "public_route_table_id" {
  description = "Route table of the public subnets."
  value       = aws_route_table.public.id
}

output "private_route_table_ids" {
  description = "Route tables of the private subnets (one per AZ)."
  value       = aws_route_table.private[*].id
}

output "database_route_table_id" {
  description = "Route table of the database subnets."
  value       = aws_route_table.database.id
}

output "internet_gateway_id" {
  description = "Internet Gateway ID."
  value       = aws_internet_gateway.this.id
}

output "nat_gateway_ids" {
  description = "NAT Gateway IDs (empty when enable_nat_gateway = false)."
  value       = aws_nat_gateway.this[*].id
}

output "nat_public_ips" {
  description = "Public IPs of the NAT Gateways: allow-list these at third parties for outbound traffic."
  value       = aws_eip.nat[*].public_ip
}

output "s3_gateway_endpoint_id" {
  description = "S3 gateway endpoint ID (null when disabled)."
  value       = try(aws_vpc_endpoint.s3[0].id, null)
}

output "interface_endpoint_ids" {
  description = "Interface endpoint IDs keyed by service short name."
  value       = { for k, e in aws_vpc_endpoint.interface : k => e.id }
}

output "endpoints_security_group_id" {
  description = "Security group of the interface endpoints (null when none are created)."
  value       = try(aws_security_group.endpoints[0].id, null)
}

output "flow_log_group_name" {
  description = "CloudWatch log group receiving VPC Flow Logs (null when disabled)."
  value       = try(aws_cloudwatch_log_group.flow_logs[0].name, null)
}

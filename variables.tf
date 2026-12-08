variable "aws_region" {
  description = "Região da AWS onde os recursos serão criados."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Nome do projeto, usado como prefixo nas tags e nos nomes dos recursos."
  type        = string
  default     = "workshop-mauro-alb-asg"
}

variable "instance_type" {
  description = "Tipo das instâncias EC2 lançadas pelo Auto Scaling Group."
  type        = string
  default     = "t3.micro"
}

variable "min_size" {
  description = "Quantidade mínima de instâncias do ASG (uma por AZ, para resiliência)."
  type        = number
  default     = 2
}

variable "desired_capacity" {
  description = "Quantidade desejada de instâncias do ASG."
  type        = number
  default     = 2
}

variable "max_size" {
  description = "Quantidade máxima de instâncias do ASG."
  type        = number
  default     = 4
}

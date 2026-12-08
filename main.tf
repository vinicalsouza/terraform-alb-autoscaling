# Projeto 4 — ALB com Auto Scaling (resiliência e self-healing)
#
# O que este projeto cria na AWS:
#   - Uma VPC com 2 subnets públicas em zonas de disponibilidade diferentes
#   - Internet Gateway + tabela de rotas para acesso à internet
#   - Um Application Load Balancer (ALB) como porta de entrada pública
#   - Um Target Group com health check em /index.html
#   - Um Launch Template (Amazon Linux 2023 + Nginx via user_data)
#   - Um Auto Scaling Group (mínimo 2, desejado 2) espalhado pelas 2 AZs:
#     se uma instância falhar no health check, ela é substituída
#     automaticamente (self-healing) — conceito do lab de resiliência
#     "primeira aplicação AWS" dos workshops AWS User Groups.
#
# NENHUM acesso SSH é liberado: a administração das instâncias deve ser
# feita pelo AWS Systems Manager (Session Manager), como manda a boa prática.
#
# Pré-requisitos: AWS CLI configurado (aws configure) e Terraform instalado.
# Uso:
#   terraform init
#   terraform plan
#   terraform apply
#   terraform destroy   # para remover tudo e não gerar custos

terraform {
  required_version = ">= 1.2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto    = var.project_name
      Ambiente   = "workshop"
      Gerenciado = "Terraform"
    }
  }
}

# Zonas de disponibilidade da região (usamos as 2 primeiras)
data "aws_availability_zones" "disponiveis" {
  #checkov:skip=CKV_AWS_394: Projeto didático: usar as 2 primeiras AZs padrão da região é intencional e suficiente para a demonstração.
  state = "available"
}

# Imagem Amazon Linux 2023 mais recente (x86_64)
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

# --- Rede ---

resource "aws_vpc" "principal" {
  #checkov:skip=CKV2_AWS_11: VPC Flow Logs fora do escopo deste workshop (geram custo de CloudWatch); recomendados em produção.
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_internet_gateway" "principal" {
  vpc_id = aws_vpc.principal.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

resource "aws_subnet" "publica_a" {
  #checkov:skip=CKV_AWS_130: Subnet pública intencional: o ALB precisa de IP público e as instâncias da demonstração ficam nas mesmas subnets.
  vpc_id                  = aws_vpc.principal.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = data.aws_availability_zones.disponiveis.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-subnet-publica-a"
  }
}

resource "aws_subnet" "publica_b" {
  #checkov:skip=CKV_AWS_130: Subnet pública intencional: o ALB precisa de IP público e as instâncias da demonstração ficam nas mesmas subnets.
  vpc_id                  = aws_vpc.principal.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = data.aws_availability_zones.disponiveis.names[1]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-subnet-publica-b"
  }
}

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.principal.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.principal.id
  }

  tags = {
    Name = "${var.project_name}-rt-publica"
  }
}

resource "aws_route_table_association" "publica_a" {
  subnet_id      = aws_subnet.publica_a.id
  route_table_id = aws_route_table.publica.id
}

resource "aws_route_table_association" "publica_b" {
  subnet_id      = aws_subnet.publica_b.id
  route_table_id = aws_route_table.publica.id
}

# --- Segurança ---

# Security Group padrão da VPC sem nenhuma regra (nega todo o tráfego)
resource "aws_default_security_group" "padrao" {
  vpc_id = aws_vpc.principal.id

  tags = {
    Name = "${var.project_name}-sg-padrao-bloqueado"
  }
}

# Security Group do ALB: recebe o tráfego HTTP da internet
resource "aws_security_group" "alb" {
  #checkov:skip=CKV_AWS_260: HTTP (80) aberto ao público é o objetivo do projeto: o ALB é a porta de entrada pública da demonstração.
  name        = "${var.project_name}-sg-alb"
  description = "ALB: recebe HTTP publico e repassa as instancias"
  vpc_id      = aws_vpc.principal.id

  ingress {
    description = "HTTP publico"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Repassa HTTP as instancias do Target Group"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-sg-alb"
  }
}

# Security Group das instâncias: só aceita tráfego vindo do ALB.
# Repare: NENHUMA porta de SSH — administração via Systems Manager.
resource "aws_security_group" "instancias" {
  #checkov:skip=CKV_AWS_382: Egress liberado para as instâncias atualizarem pacotes e instalarem o Nginx (user_data) na demonstração.
  name        = "${var.project_name}-sg-instancias"
  description = "Instancias do ASG: HTTP somente a partir do ALB"
  vpc_id      = aws_vpc.principal.id

  ingress {
    description     = "HTTP vindo apenas do ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    description = "Saida liberada"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-sg-instancias"
  }
}

# --- Load Balancer ---

resource "aws_lb" "web" {
  #checkov:skip=CKV_AWS_91: Access logs do ALB fora do escopo do workshop (exigem um bucket S3 dedicado); recomendados em produção.
  #checkov:skip=CKV_AWS_150: Proteção contra exclusão desativada de propósito, para o terraform destroy funcionar ao fim do laboratório.
  #checkov:skip=CKV2_AWS_20: O laboratório usa HTTP sem domínio nem certificado ACM; em produção, o listener seria HTTPS com redirect de HTTP para HTTPS.
  #checkov:skip=CKV2_AWS_28: WAF na frente do ALB fora do escopo e do orçamento do laboratório (custo por web ACL); recomendado em produção.
  name                       = "${var.project_name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = [aws_subnet.publica_a.id, aws_subnet.publica_b.id]
  drop_invalid_header_fields = true

  tags = {
    Name = "${var.project_name}-alb"
  }
}

resource "aws_lb_target_group" "web" {
  #checkov:skip=CKV_AWS_378: O trecho ALB -> instância usa HTTP dentro da VPC porque o laboratório não tem certificado; o TLS de ponta a ponta entraria junto do listener HTTPS em produção.
  name     = "${var.project_name}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.principal.id

  # Health check: só recebe tráfego a instância que responder HTTP 200
  # em /index.html — é isso que permite o self-healing do ASG.
  health_check {
    path                = "/index.html"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = {
    Name = "${var.project_name}-tg"
  }
}

resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_2: Listener HTTP intencional no laboratório (sem domínio/certificado); em produção, usar HTTPS com certificado ACM.
  #checkov:skip=CKV_AWS_103: Sem TLS porque o listener do laboratório é HTTP puro; ver a observação do CKV_AWS_2.
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

# --- Modelo de instância (Launch Template) ---

resource "aws_launch_template" "web" {
  name_prefix   = "${var.project_name}-lt-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type

  vpc_security_group_ids = [aws_security_group.instancias.id]

  # Exige IMDSv2 (proteção contra SSRF nas credenciais temporárias)
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # Volume raiz criptografado
  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      encrypted             = true
      volume_size           = 8
      volume_type           = "gp3"
      delete_on_termination = true
    }
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    dnf update -y
    dnf install -y nginx
    systemctl start nginx
    systemctl enable nginx
    cat > /usr/share/nginx/html/index.html <<'HTML'
    <!DOCTYPE html>
    <html lang="pt-BR">
    <head><meta charset="utf-8"><title>${var.project_name}</title></head>
    <body>
      <h1>Ola, Mauro! Site resiliente no ar.</h1>
      <p>ALB + Auto Scaling provisionados com Terraform: se esta instancia cair, outra sobe sozinha.</p>
    </body>
    </html>
    HTML
  EOF
  )

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.project_name}-asg-web"
    }
  }
}

# --- Auto Scaling Group ---

resource "aws_autoscaling_group" "web" {
  name                      = "${var.project_name}-asg"
  min_size                  = var.min_size
  desired_capacity          = var.desired_capacity
  max_size                  = var.max_size
  vpc_zone_identifier       = [aws_subnet.publica_a.id, aws_subnet.publica_b.id]
  target_group_arns         = [aws_lb_target_group.web.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 180

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.project_name}-asg-web"
    propagate_at_launch = true
  }
}

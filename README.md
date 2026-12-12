# Projeto 4 — ALB com Auto Scaling (resiliência e self-healing)

Cria uma arquitetura web **resiliente** na AWS: se uma instância cair, o
sistema percebe sozinho e coloca outra no lugar, sem intervenção manual.
É a arquitetura estudada no lab "primeira aplicação AWS" (resiliência) dos
workshops AWS User Groups.

- **VPC** `10.0.0.0/16` com DNS habilitado
- **2 subnets públicas** em zonas de disponibilidade diferentes
- **Application Load Balancer (ALB)** como única porta de entrada pública
- **Target Group** com health check em `/index.html` (só instância saudável
  recebe tráfego)
- **Launch Template** com Amazon Linux 2023 e Nginx instalado via `user_data`
- **Auto Scaling Group** com mínimo 2 e desejado 2 instâncias (uma por AZ),
  com `health_check_type = "ELB"`: instância reprovada no health check é
  encerrada e substituída automaticamente (**self-healing**)
- **Nenhum SSH liberado** — as instâncias só aceitam HTTP vindo do ALB;
  administração é via AWS Systems Manager (Session Manager)

## Pré-requisitos

- AWS CLI configurado com uma conta (`aws configure`)
- Terraform >= 1.2.0 instalado

## Como usar

```bash
terraform init
terraform plan
terraform apply
```

Ao final, o Terraform mostra a URL pública do ALB:

```
url = "http://workshop-mauro-alb-asg-alb-123456789.us-east-1.elb.amazonaws.com"
```

Abra a URL no navegador: a página é servida por uma das instâncias do ASG.

## Teste do caos (a graça do laboratório)

1. No console da AWS (EC2 → Instâncias), encerre (**Terminate**) uma das
   instâncias do ASG.
2. Observe o Target Group marcar a instância como `unhealthy`.
3. Em poucos minutos, o Auto Scaling Group lança uma instância nova, que
   entra no Target Group como `healthy` — o site **não sai do ar**.

## Personalizar

| Variável          | Padrão                  | Descrição                          |
| ----------------- | ----------------------- | ---------------------------------- |
| `aws_region`      | `us-east-1`             | Região da AWS                      |
| `project_name`    | `workshop-mauro-alb-asg`| Prefixo dos nomes e das tags       |
| `instance_type`   | `t3.micro`              | Tipo das instâncias do ASG         |
| `min_size`        | `2`                     | Mínimo de instâncias               |
| `desired_capacity`| `2`                     | Instâncias desejadas               |
| `max_size`        | `4`                     | Máximo de instâncias               |

## Custos estimados

- **ALB**: ~US$ 0,0225/hora + LCU — **não** faz parte do Free Tier; rodando
  24h, ≈ US$ 16–18/mês. Para o laboratório, aplique, teste e destrua.
- **EC2 t3.micro**: elegível ao Free Tier (750h/mês nos 12 primeiros meses);
  fora dele, ≈ US$ 0,0104/hora por instância.
- **VPC, subnets, Target Group, ASG e Launch Template**: sem custo próprio.
- ⚠️ Rode `terraform destroy` ao terminar para o ALB não gerar cobrança.

## O que este projeto demonstra

Balanceamento de carga com health check, escalonamento automático,
arquitetura multi-AZ, self-healing, Security Groups encadeados (instância só
fala com o ALB) e ausência total de SSH exposto.

## Remover tudo

```bash
terraform destroy
```


---

© 2026 Vinícius Almendanha de Souza / Forja Tech — Todos os Direitos Reservados. Este repositório é uma demonstração de portfólio. O produto completo — pacote organizado com os projetos, guia prático e licença de uso para projetos próprios e de clientes — é o kit "Terraform AWS na Prática", disponível nas lojas oficiais. É proibida a revenda ou redistribuição do kit.

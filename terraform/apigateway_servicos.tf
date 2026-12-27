# Rota /<serviço>/* do API Gateway para cada microserviço. Usam o mesmo VPC Link e o mesmo NLB
# da aplicação (apigateway.tf), com listener e NodePort próprios.

locals {
  # node_port é o mesmo de nginx.service.nodePort no chart do serviço.
  servicos = {
    execucao  = { listener_port = 8081, node_port = 30081 }
    orcamento = { listener_port = 8082, node_port = 30082 }
    pagamento = { listener_port = 8083, node_port = 30083 }
  }
}

resource "aws_vpc_security_group_egress_rule" "vpc_link_to_nlb_servicos" {
  for_each = local.servicos

  security_group_id            = aws_security_group.vpc_link.id
  description                  = "VPC Link para o NLB (${each.key})"
  referenced_security_group_id = aws_security_group.nlb.id
  from_port                    = each.value.listener_port
  ip_protocol                  = "tcp"
  to_port                      = each.value.listener_port
}

resource "aws_vpc_security_group_ingress_rule" "nlb_from_vpc_link_servicos" {
  for_each = local.servicos

  security_group_id            = aws_security_group.nlb.id
  description                  = "Somente o VPC Link do API Gateway (${each.key})"
  referenced_security_group_id = aws_security_group.vpc_link.id
  from_port                    = each.value.listener_port
  ip_protocol                  = "tcp"
  to_port                      = each.value.listener_port
}

resource "aws_vpc_security_group_egress_rule" "nlb_to_nodeport_servicos" {
  for_each = local.servicos

  security_group_id            = aws_security_group.nlb.id
  description                  = "NLB para o NodePort de ${each.key}"
  referenced_security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  from_port                    = each.value.node_port
  ip_protocol                  = "tcp"
  to_port                      = each.value.node_port
}

resource "aws_vpc_security_group_ingress_rule" "nodeport_servicos" {
  for_each = local.servicos

  security_group_id            = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  description                  = "NodePort de ${each.key} via NLB do API Gateway"
  referenced_security_group_id = aws_security_group.nlb.id
  from_port                    = each.value.node_port
  ip_protocol                  = "tcp"
  to_port                      = each.value.node_port
}

resource "aws_lb_target_group" "servicos" {
  for_each = local.servicos

  name        = "${var.cluster_name}-${each.key}"
  port        = each.value.node_port
  protocol    = "TCP"
  target_type = "instance"
  vpc_id      = aws_vpc.this.id

  preserve_client_ip = false

  health_check {
    protocol = "HTTP"
    port     = "traffic-port"
    path     = "/nginx-health"
  }
}

resource "aws_lb_listener" "servicos" {
  for_each = local.servicos

  load_balancer_arn = aws_lb.api.arn
  port              = each.value.listener_port
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.servicos[each.key].arn
  }
}

resource "aws_autoscaling_attachment" "servicos" {
  for_each = local.servicos

  autoscaling_group_name = aws_eks_node_group.this.resources[0].autoscaling_groups[0].name
  lb_target_group_arn    = aws_lb_target_group.servicos[each.key].arn
}

resource "aws_apigatewayv2_integration" "servicos" {
  for_each = local.servicos

  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "HTTP_PROXY"
  integration_method     = "ANY"
  integration_uri        = aws_lb_listener.servicos[each.key].arn
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.this.id
  payload_format_version = "1.0"

  request_parameters = {
    "overwrite:header.X-Request-Id" = "$context.requestId"
  }
}

resource "aws_apigatewayv2_route" "servicos" {
  for_each = local.servicos

  api_id    = aws_apigatewayv2_api.this.id
  route_key = "ANY /${each.key}/{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.servicos[each.key].id}"
}

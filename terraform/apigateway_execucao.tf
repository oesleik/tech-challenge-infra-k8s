# Rota /execucao/* do API Gateway para o microserviço de Execução. Usa o mesmo VPC Link e o
# mesmo NLB da aplicação (apigateway.tf), com listener e NodePort próprios.

locals {
  execucao_listener_port = 8081
  execucao_node_port     = 30081
}

resource "aws_vpc_security_group_egress_rule" "vpc_link_to_nlb_execucao" {
  security_group_id            = aws_security_group.vpc_link.id
  description                  = "VPC Link para o NLB (Execucao)"
  referenced_security_group_id = aws_security_group.nlb.id
  from_port                    = local.execucao_listener_port
  ip_protocol                  = "tcp"
  to_port                      = local.execucao_listener_port
}

resource "aws_vpc_security_group_ingress_rule" "nlb_from_vpc_link_execucao" {
  security_group_id            = aws_security_group.nlb.id
  description                  = "Somente o VPC Link do API Gateway (Execucao)"
  referenced_security_group_id = aws_security_group.vpc_link.id
  from_port                    = local.execucao_listener_port
  ip_protocol                  = "tcp"
  to_port                      = local.execucao_listener_port
}

resource "aws_vpc_security_group_egress_rule" "nlb_to_nodeport_execucao" {
  security_group_id            = aws_security_group.nlb.id
  description                  = "NLB para o NodePort da Execucao"
  referenced_security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  from_port                    = local.execucao_node_port
  ip_protocol                  = "tcp"
  to_port                      = local.execucao_node_port
}

resource "aws_vpc_security_group_ingress_rule" "nodeport_execucao" {
  security_group_id            = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  description                  = "NodePort da Execucao via NLB do API Gateway"
  referenced_security_group_id = aws_security_group.nlb.id
  from_port                    = local.execucao_node_port
  ip_protocol                  = "tcp"
  to_port                      = local.execucao_node_port
}

resource "aws_lb_target_group" "execucao" {
  name        = "${var.cluster_name}-execucao"
  port        = local.execucao_node_port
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

resource "aws_lb_listener" "execucao" {
  load_balancer_arn = aws_lb.api.arn
  port              = local.execucao_listener_port
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.execucao.arn
  }
}

resource "aws_autoscaling_attachment" "execucao" {
  autoscaling_group_name = aws_eks_node_group.this.resources[0].autoscaling_groups[0].name
  lb_target_group_arn    = aws_lb_target_group.execucao.arn
}

resource "aws_apigatewayv2_integration" "execucao" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "HTTP_PROXY"
  integration_method     = "ANY"
  integration_uri        = aws_lb_listener.execucao.arn
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.this.id
  payload_format_version = "1.0"

  request_parameters = {
    "overwrite:header.X-Request-Id" = "$context.requestId"
  }
}

resource "aws_apigatewayv2_route" "execucao" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "ANY /execucao/{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.execucao.id}"
}

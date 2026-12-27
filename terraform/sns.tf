# Um tópico para cada microserviço que publica eventos (ADR-016 do tech-chalange).
# As filas, DLQs e assinaturas ficam no repositório de cada serviço que consome. Os tópicos
# ficam aqui para já existirem quando os serviços sobem, em qualquer ordem.
resource "aws_sns_topic" "events" {
  for_each = toset(concat(["os"], keys(local.servicos)))

  name = "${var.cluster_name}-${each.key}"
}

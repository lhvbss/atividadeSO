"""Produtor de requisições de guia de transporte do sistema Rota Vital.

Publica 20 requisições válidas (R-001 a R-020) e 1 requisição inválida
(sem requisicaoId) na fila SQS compatível "guias" (ElasticMQ local por padrão).
"""

from datetime import datetime
import json
import os
import boto3


def agora() -> str:
    """Retorna o timestamp atual formatado para os logs."""
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


def criar_cliente_sqs():
    """Cria o cliente boto3 para o ElasticMQ local ou Amazon SQS real.

    As variáveis de ambiente têm valores padrão compatíveis com o ElasticMQ
    em Docker. Para usar o SQS real da AWS, basta definir AWS_ENDPOINT_URL=""
    (vazio) e informar suas credenciais e região reais.
    """
    endpoint_url = os.getenv("AWS_ENDPOINT_URL", "http://localhost:9324") or None
    region_name = os.getenv("AWS_DEFAULT_REGION", "us-east-1")
    access_key = os.getenv("AWS_ACCESS_KEY_ID", "x")
    secret_key = os.getenv("AWS_SECRET_ACCESS_KEY", "x")

    return boto3.client(
        "sqs",
        endpoint_url=endpoint_url,
        region_name=region_name,
        aws_access_key_id=access_key,
        aws_secret_access_key=secret_key,
    )


def main() -> None:
    nome_fila = os.getenv("SQS_QUEUE_NAME", "guias")
    sqs = criar_cliente_sqs()
    queue_url = sqs.get_queue_url(QueueName=nome_fila)["QueueUrl"]

    # Monta a lista com 20 pedidos válidos e 1 pedido inválido (sem requisicaoId)
    pedidos: list[dict[str, str]] = [
        {"requisicaoId": f"R-{i:03d}", "hospital": "H-Recife"}
        for i in range(1, 21)
    ]
    pedidos.append({"hospital": "H-Recife"})

    enviadas = 0
    for pedido in pedidos:
        corpo = json.dumps(pedido, ensure_ascii=False)
        resposta = sqs.send_message(QueueUrl=queue_url, MessageBody=corpo)
        enviadas += 1
        print(
            f"[{agora()}] Enviada ({enviadas}/21) MessageId={resposta['MessageId']} | {corpo}",
            flush=True,
        )

    print(f"[{agora()}] {enviadas} mensagens enviadas", flush=True)


if __name__ == "__main__":
    main()

"""Consumidor de requisições de guia de transporte do sistema Rota Vital.

Lê mensagens da fila SQS compatível "guias" usando long polling e só confirma
(delete_message) após o processamento concluir sem erro. Suporta ainda um modo
idempotente opcional via flag --idempotente.
"""

import argparse
from datetime import datetime
import json
import os
import signal
import sys
import boto3


def agora() -> str:
    """Retorna o timestamp atual formatado para os logs."""
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


def criar_cliente_sqs():
    """Cria o cliente boto3 para o ElasticMQ local ou Amazon SQS real.

    As variáveis de ambiente têm valores padrão compatíveis com o ElasticMQ
    em Docker. Para migrar para o SQS real, defina AWS_ENDPOINT_URL="" e
    configure credenciais/região válidas da AWS.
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


def processar(pedido: dict) -> None:
    """Processa o pedido e emite a guia de transporte correspondente.

    Se o campo obrigatório 'requisicaoId' estiver ausente ou vazio, lança
    ValueError para simular uma falha de processamento e impedir o delete.
    """
    if not isinstance(pedido, dict) or not pedido.get("requisicaoId"):
        raise ValueError("mensagem sem requisicaoId")

    requisicao_id = pedido["requisicaoId"]
    hospital = pedido.get("hospital", "desconhecido")
    print(
        f"[{agora()}] [PID {os.getpid()}] guia G-{requisicao_id} | hospital={hospital}",
        flush=True,
    )


def configurar_argumentos() -> argparse.Namespace:
    """Configura e interpreta os argumentos de linha de comando."""
    parser = argparse.ArgumentParser(
        description="Consumidor da fila 'guias' do sistema Rota Vital."
    )
    parser.add_argument(
        "--idempotente",
        action="store_true",
        help=(
            "Ativa controle de idempotência em memória: ignora (mas apaga da fila) "
            "mensagens cujo requisicaoId já tenha sido processado."
        ),
    )
    return parser.parse_args()


def main() -> None:
    args = configurar_argumentos()
    nome_fila = os.getenv("SQS_QUEUE_NAME", "guias")
    sqs = criar_cliente_sqs()
    queue_url = sqs.get_queue_url(QueueName=nome_fila)["QueueUrl"]

    # Conjunto em memória para o modo --idempotente (em produção, usar banco
    # compartilhado entre instâncias, como Redis, PostgreSQL ou DynamoDB).
    processados: set[str] = set()
    executando = True

    def parar_execucao(_signum, _frame) -> None:
        nonlocal executando
        executando = False
        print(
            f"\n[{agora()}] [PID {os.getpid()}] Sinal de parada recebido. Encerrando...",
            flush=True,
        )

    # SIGTERM encerra suavemente (usado por scripts como rodar_demo.sh).
    # SIGINT permanece com o comportamento padrão (KeyboardInterrupt) para
    # interromper imediatamente o long polling ao pressionar Ctrl+C.
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, parar_execucao)

    modo = "idempotente" if args.idempotente else "padrão"
    print(
        f"[{agora()}] [PID {os.getpid()}] Consumidor iniciado (modo={modo}) | "
        f"QueueUrl={queue_url} | Pressione Ctrl+C para sair.",
        flush=True,
    )

    try:
        while executando:
            # Long polling: espera até 10s por até 10 mensagens antes de responder.
            # Isso reduz requisições vazias e evita consumo desnecessário de CPU/rede.
            resposta = sqs.receive_message(
                QueueUrl=queue_url,
                MaxNumberOfMessages=10,
                WaitTimeSeconds=10,
                MessageSystemAttributeNames=["ApproximateReceiveCount"],
            )

            mensagens = resposta.get("Messages", [])
            for msg in mensagens:
                if not executando:
                    break

                receipt_handle = msg["ReceiptHandle"]
                attributes = msg.get("Attributes", {})

                try:
                    pedido = json.loads(msg["Body"])

                    if args.idempotente and isinstance(pedido, dict):
                        req_id = pedido.get("requisicaoId")
                        if req_id and req_id in processados:
                            # Duplicata já processada anteriormente: não reexecutamos
                            # o efeito colateral (emitir outra guia), mas apagamos da
                            # fila para que não continue sendo entregue.
                            print(
                                f"[{agora()}] [PID {os.getpid()}] duplicata ignorada "
                                f"(idempotência): requisicaoId={req_id}",
                                flush=True,
                            )
                            sqs.delete_message(
                                QueueUrl=queue_url,
                                ReceiptHandle=receipt_handle,
                            )
                            continue

                    processar(pedido)

                    if args.idempotente:
                        processados.add(pedido["requisicaoId"])

                    # IMPORTANTE: o delete_message só é chamado DEPOIS que processar()
                    # termina sem erro. Se apagássemos antes de processar e ocorresse
                    # uma falha (ex.: erro de validação, queda do processo ou indisponibilidade),
                    # a mensagem seria perdida para sempre em vez de voltar para a fila
                    # após o VisibilityTimeout.
                    sqs.delete_message(
                        QueueUrl=queue_url,
                        ReceiptHandle=receipt_handle,
                    )

                except Exception as erro:
                    # NÃO chamamos delete_message em caso de erro. Assim, a mensagem
                    # permanece invisível até expirar o VisibilityTimeout (15s) e então
                    # retorna automaticamente para a fila com ApproximateReceiveCount maior.
                    print(
                        f"[{agora()}] [PID {os.getpid()}] falhou; volta para a fila: "
                        f"{erro} | Attributes={attributes}",
                        flush=True,
                    )
    except KeyboardInterrupt:
        print(
            f"\n[{agora()}] [PID {os.getpid()}] Encerrado pelo usuário (Ctrl+C).",
            flush=True,
        )
        sys.exit(0)

    print(f"[{agora()}] [PID {os.getpid()}] Consumidor finalizado.", flush=True)


if __name__ == "__main__":
    main()

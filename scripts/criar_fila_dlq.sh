#!/usr/bin/env bash
# (Opcional) Cria a Dead-Letter Queue "guias-dlq" e configura a RedrivePolicy
# da fila "guias" com maxReceiveCount=3. Assim, após 3 falhas de processamento,
# a mensagem inválida sai da fila principal e vai para "guias-dlq".
#
# Compatível com Git Bash, WSL, Linux e macOS.
#
# Uso:
#   ./scripts/criar_fila_dlq.sh        -> cria as filas e aplica a RedrivePolicy
#   ./scripts/criar_fila_dlq.sh ler    -> lê as mensagens presentes na DLQ

set -euo pipefail

export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-x}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-x}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:9324}"
TMP_JSON=".tmp-redrive.json"

limpar() {
  rm -f "${TMP_JSON}"
}
trap limpar EXIT

if [ "${1:-}" = "ler" ]; then
  DLQ_URL=$(aws sqs get-queue-url \
    --queue-name guias-dlq \
    --endpoint-url "${ENDPOINT_URL}" \
    --query 'QueueUrl' \
    --output text)

  echo "Lendo mensagens de 'guias-dlq' (${DLQ_URL})..."
  aws sqs receive-message \
    --queue-url "${DLQ_URL}" \
    --max-number-of-messages 10 \
    --wait-time-seconds 5 \
    --attribute-names All \
    --endpoint-url "${ENDPOINT_URL}"
  exit 0
fi

echo "1) Criando fila DLQ 'guias-dlq'..."
DLQ_URL=$(aws sqs create-queue \
  --queue-name guias-dlq \
  --endpoint-url "${ENDPOINT_URL}" \
  --query 'QueueUrl' \
  --output text)
echo "   QueueUrl da DLQ: ${DLQ_URL}"

echo "2) Obtendo QueueArn da DLQ no ElasticMQ..."
DLQ_ARN=$(aws sqs get-queue-attributes \
  --queue-url "${DLQ_URL}" \
  --attribute-names QueueArn \
  --endpoint-url "${ENDPOINT_URL}" \
  --query 'Attributes.QueueArn' \
  --output text)

# Fallback para o formato padrão documentado pelo ElasticMQ caso QueueArn venha vazio
if [ -z "${DLQ_ARN}" ] || [ "${DLQ_ARN}" = "None" ]; then
  DLQ_ARN="arn:aws:sqs:elasticmq:000000000000:guias-dlq"
  echo "   Aviso: usando ARN padrão do ElasticMQ: ${DLQ_ARN}"
else
  echo "   QueueArn obtido: ${DLQ_ARN}"
fi

echo "3) Garantindo criação da fila principal 'guias' (VisibilityTimeout=15)..."
GUIAS_URL=$(aws sqs create-queue \
  --queue-name guias \
  --attributes VisibilityTimeout=15 \
  --endpoint-url "${ENDPOINT_URL}" \
  --query 'QueueUrl' \
  --output text)

echo "4) Aplicando RedrivePolicy (maxReceiveCount=3) na fila 'guias'..."
# Usamos arquivo JSON temporário relativo para evitar problemas de escape de aspas
# entre Git Bash (Windows), WSL, Linux e macOS.
cat > "${TMP_JSON}" <<EOF
{
  "QueueUrl": "${GUIAS_URL}",
  "Attributes": {
    "RedrivePolicy": "{\"deadLetterTargetArn\":\"${DLQ_ARN}\",\"maxReceiveCount\":3}"
  }
}
EOF

aws sqs set-queue-attributes \
  --cli-input-json "file://${TMP_JSON}" \
  --endpoint-url "${ENDPOINT_URL}"

echo ""
echo "DLQ configurada com sucesso!"
echo "Para ler mensagens que caírem na DLQ após 3 falhas, execute:"
echo "  aws sqs receive-message --queue-url ${DLQ_URL} --max-number-of-messages 10 --wait-time-seconds 5 --endpoint-url ${ENDPOINT_URL}"
echo "Ou rode: ./scripts/criar_fila_dlq.sh ler"

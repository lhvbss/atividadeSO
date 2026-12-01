#!/usr/bin/env bash
# Cria a fila padrão "guias" no ElasticMQ local com VisibilityTimeout de 15 segundos.
# Compatível com Git Bash, WSL, Linux e macOS.

set -euo pipefail

# Credenciais fictícias exigidas pelo cliente AWS CLI / boto3 mesmo no emulador local
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-x}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-x}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://localhost:9324}"

echo "Criando fila 'guias' em ${ENDPOINT_URL} com VisibilityTimeout=15..."
aws sqs create-queue \
  --queue-name guias \
  --attributes VisibilityTimeout=15 \
  --endpoint-url "${ENDPOINT_URL}"

echo "Fila 'guias' pronta."

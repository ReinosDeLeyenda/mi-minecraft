#!/usr/bin/env bash
set -e

DIR="./zip"
HOST="net-secondary.web.minecraft-services.net"
PATH_API="api/v1.0/download/links"
API_URL="https://${HOST}/${PATH_API}"
USER_AGENT="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

mkdir -p "$DIR"

# Obtener enlace de la última versión para Linux
URL=$(curl -fsSL -A "$USER_AGENT" "$API_URL" | jq -r '.result.links[] | select(.downloadType=="serverBedrockLinux") | .downloadUrl')

# Extraer nombre original del archivo (incluye la versión)
FILENAME=$(basename "$URL")
VERSION=$(echo "$FILENAME" | sed -E 's/bedrock-server-(.*)\.zip/\1/')

echo "Descargando versión: $VERSION ($FILENAME)..."

# Descargar conservando el nombre original y descomprimir en ./zip
curl -fL -A "$USER_AGENT" "$URL" -o "$DIR/$FILENAME"
unzip -o "$DIR/$FILENAME" -d "$DIR"
chmod +x "$DIR/bedrock_server"

echo "Listo. Versión $VERSION descargada (conservada en $DIR/$FILENAME) y descomprimida en $DIR"

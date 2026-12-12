#!/usr/bin/env bash

cd "$(dirname "$0")" || exit 1

CONFIG_FILE="./telegram.conf"
VERSION_FILE="./.version"

MC_HOST="net-secondary.web.minecraft-services.net"
MC_PATH="api/v1.0/download/links"
API_URL="https://${MC_HOST}/${MC_PATH}"

TG_HOST="api.telegram.org"
USER_AGENT="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

if [[ -f "$CONFIG_FILE" ]]; then
    source "$CONFIG_FILE"
else
    echo "Error: No se encuentra $CONFIG_FILE"
    exit 1
fi

enviar_telegram() {
    local MENSAJE="$1"
    curl -fsS -X POST "https://${TG_HOST}/bot${BOT_TOKEN}/sendMessage" \
        -d chat_id="${CHAT_ID}" \
        -d parse_mode="HTML" \
        --data-urlencode "text=${MENSAJE}" >/dev/null
}

obtener_version_online() {
    local URL FILENAME
    URL=$(curl -fsSL -A "$USER_AGENT" "$API_URL" | jq -r '.result.links[] | select(.downloadType=="serverBedrockLinux") | .downloadUrl')
    if [[ -n "$URL" && "$URL" != "null" ]]; then
        FILENAME=$(basename "$URL")
        echo "$FILENAME" | sed -E 's/bedrock-server-(.*)\.zip/\1/'
    fi
}

if screen -list | grep -q "\.minecraft"; then
    echo "El servidor ya está ejecutándose en una sesión de screen."
    exit 1
fi

# 1. Iniciar el servidor dentro de screen con reinicio automático ante caídas
screen -A -m -d -S minecraft bash -c '
    source ./telegram.conf
    HOST="api.telegram.org"
    TG_URL="https://${HOST}/bot${BOT_TOKEN}/sendMessage"

    while true; do
        ./bedrock_server
        EXIT_CODE=$?

        if [ $EXIT_CODE -eq 0 ]; then
            curl -s -X POST "$TG_URL" -d chat_id="$CHAT_ID" -d parse_mode="HTML" --data-urlencode "text=⚪ <b>Servidor Minecraft Bedrock DETENIDO</b> (cierre normal)." >/dev/null
            break
        else
            curl -s -X POST "$TG_URL" -d chat_id="$CHAT_ID" -d parse_mode="HTML" --data-urlencode "text=🔴 <b>¡ALERTA! El servidor se ha CAÍDO</b> (código: ${EXIT_CODE}). Reiniciando en 5 segundos..." >/dev/null
            sleep 5
            VER=$(tr -d "[:space:]" < ./.version 2>/dev/null || echo "desconocida")
            curl -s -X POST "$TG_URL" -d chat_id="$CHAT_ID" -d parse_mode="HTML" --data-urlencode "text=🔄 <b>Servidor Minecraft Bedrock REINICIADO</b> (v<code>${VER}</code>)" >/dev/null
        fi
    done
'

# 2. Comprobar inicio inicial, leer versión y notificar
sleep 1
if screen -list | grep -q "\.minecraft"; then
    LATEST_VER=$(obtener_version_online)

    if [[ -f "$VERSION_FILE" ]]; then
        CURRENT_VER=$(tr -d '[:space:]' < "$VERSION_FILE")
    elif [[ -n "$LATEST_VER" ]]; then
        CURRENT_VER="$LATEST_VER"
        echo "$CURRENT_VER" > "$VERSION_FILE"
    else
        CURRENT_VER="desconocida"
    fi

    enviar_telegram "🟢 <b>Servidor Minecraft Bedrock INICIADO</b> (v<code>${CURRENT_VER}</code>)"
    echo "Servidor iniciado correctamente (v${CURRENT_VER})."

    # 3. Avisar si hay una versión nueva disponible
    if [[ -n "$LATEST_VER" && "$CURRENT_VER" != "desconocida" && "$LATEST_VER" != "$CURRENT_VER" ]]; then
        enviar_telegram "🆕 <b>Actualización disponible</b>: <code>${LATEST_VER}</code> (instalada: <code>${CURRENT_VER}</code>)"
    fi
else
    enviar_telegram "🔴 <b>Error al iniciar el servidor Minecraft Bedrock</b>."
    echo "Error: El servidor no pudo mantenerse abierto."
    exit 1
fi

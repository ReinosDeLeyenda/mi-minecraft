#!/usr/bin/env bash

cd "$(dirname "$0")" || exit 1

CONFIG_FILE="./telegram.conf"
VERSION_FILE="./.version"
BACKUP_DIR="./backups"
BACKUP_INTERVAL_HOURS=24   # Cada cuántas horas hace backup automático (0 para desactivar)
MAX_BACKUPS=7              # Número máximo de backups locales a conservar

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
    local DESTINO="${2:-$CHAT_ID}"
    local TOPIC_ID="${3:-}"
    local EXTRA_ARGS=()

    if [[ -n "$TOPIC_ID" ]]; then
        EXTRA_ARGS+=(-d "message_thread_id=${TOPIC_ID}")
    fi

    curl -fsS -X POST "https://${TG_HOST}/bot${BOT_TOKEN}/sendMessage" \
        -d chat_id="${DESTINO}" \
        -d parse_mode="HTML" \
        "${EXTRA_ARGS[@]}" \
        --data-urlencode "text=${MENSAJE}" >/dev/null || true
}

subir_backup_telegram() {
    local ARCHIVO="$1"
    local CAPTION="$2"
    local DESTINO="${BACKUP_CHAT_ID:-$CHAT_ID}"
    local TOPIC_ID="${BACKUP_TOPIC_ID:-}"
    local MAX_BYTES=52428800 # Límite de 50 MB de la API de Telegram
    local FILE_BYTES
    local EXTRA_ARGS=()

    if [[ -n "$TOPIC_ID" ]]; then
        EXTRA_ARGS+=(-F "message_thread_id=${TOPIC_ID}")
    fi

    FILE_BYTES=$(stat -c%s "$ARCHIVO")

    if [[ "$FILE_BYTES" -le "$MAX_BYTES" ]]; then
        curl -fsS -X POST "https://${TG_HOST}/bot${BOT_TOKEN}/sendDocument" \
            -F chat_id="${DESTINO}" \
            -F parse_mode="HTML" \
            -F caption="${CAPTION}" \
            "${EXTRA_ARGS[@]}" \
            -F document=@"${ARCHIVO}" >/dev/null || true
    else
        enviar_telegram "⚠️ <b>Backup creado en local</b>, pero supera los 50 MB permitidos por Telegram para subirlo automáticamente." "$DESTINO" "$TOPIC_ID"
    fi
}

obtener_version_online() {
    local URL FILENAME
    URL=$(curl -fsSL -A "$USER_AGENT" "$API_URL" | jq -r '.result.links[] | select(.downloadType=="serverBedrockLinux") | .downloadUrl')
    if [[ -n "$URL" && "$URL" != "null" ]]; then
        FILENAME=$(basename "$URL")
        echo "$FILENAME" | sed -E 's/bedrock-server-(.*)\.zip/\1/'
    fi
}

realizar_backup() {
    local TIMESTAMP BACKUP_FILE SIZE
    mkdir -p "$BACKUP_DIR"
    TIMESTAMP=$(date +"%Y-%m-%d_%H-%M-%S")
    BACKUP_FILE="$BACKUP_DIR/bedrock_backup_${TIMESTAMP}.tar.gz"

    # Pausar guardado en disco
    screen -S minecraft -p 0 -X stuff "save hold$(printf '\r')"
    sleep 2

    # Esperar consolidación
    for i in {1..5}; do
        screen -S minecraft -p 0 -X stuff "save query$(printf '\r')"
        sleep 2
    done

    # Comprimir mundo y configuraciones
    tar -czf "$BACKUP_FILE" worlds/ server.properties allowlist.json permissions.json 2>/dev/null || tar -czf "$BACKUP_FILE" worlds/ || true

    # Reanudar guardado normal
    screen -S minecraft -p 0 -X stuff "save resume$(printf '\r')"

    if [[ -f "$BACKUP_FILE" ]]; then
        SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
        
        # Subir el archivo al grupo de backups
        subir_backup_telegram "$BACKUP_FILE" "💾 <b>Backup Minecraft Bedrock</b> (${SIZE})"
        
        # Notificar en el chat principal de avisos
        enviar_telegram "💾 <b>Backup automático completado y enviado</b>: <code>bedrock_backup_${TIMESTAMP}.tar.gz</code> (${SIZE})"
        
        # Rotación: borrar backups locales antiguos si superan MAX_BACKUPS
        ls -1t "$BACKUP_DIR"/bedrock_backup_*.tar.gz 2>/dev/null | tail -n +$((MAX_BACKUPS + 1)) | xargs -r rm -f
    fi
}

# Permite ejecutar "./start.sh backup" para forzar un backup manual al instante
if [[ "${1:-}" == "backup" ]]; then
    if screen -list | grep -q "\.minecraft"; then
        echo "Realizando backup manual..."
        realizar_backup
        echo "Backup finalizado."
        exit 0
    else
        echo "Error: El servidor no está en ejecución."
        exit 1
    fi
fi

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

    # 4. Lanzar vigilante de backups en segundo plano
    if [[ "$BACKUP_INTERVAL_HOURS" -gt 0 ]]; then
        (
            INTERVAL_SEC=$((BACKUP_INTERVAL_HOURS * 3600))
            while true; do
                sleep "$INTERVAL_SEC"
                if screen -list | grep -q "\.minecraft"; then
                    realizar_backup
                else
                    break
                fi
            done
        ) >/dev/null 2>&1 &
    fi
else
    enviar_telegram "🔴 <b>Error al iniciar el servidor Minecraft Bedrock</b>."
    echo "Error: El servidor no pudo mantenerse abierto."
    exit 1
fi

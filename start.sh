#!/usr/bin/env bash

cd "$(dirname "$0")" || exit 1

CONFIG_FILE="./telegram.conf"
VERSION_FILE="./.version"
NOTIFIED_FILE="./.notified_version"
STARTUP_LOG="./.startup.log"
UPDATE_PID_FILE="./.update.pid"
BACKUP_PID_FILE="./.backup.pid"
BACKUP_DIR="./backups"

BACKUP_INTERVAL_HOURS=24   # Cada cuántas horas hace backup automático (0 para desactivar)
UPDATE_CHECK_HOURS=1       # Cada cuántas horas busca nuevas versiones (0 para desactivar)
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
    local TIMESTAMP="$2"
    local SIZE="$3"
    local DESTINO="${BACKUP_CHAT_ID:-$CHAT_ID}"
    local TOPIC_ID="${BACKUP_TOPIC_ID:-}"
    local MODO="${UPLOAD_MODE:-bot}"

    # --- MODO USERBOT (Archivo único hasta 2 GB / 4 GB) ---
    if [[ "$MODO" == "userbot" ]]; then
        local PY_BIN="${USERBOT_PYTHON:-python3}"
        if [[ -z "${API_ID:-}" || -z "${API_HASH:-}" || ! -f "./userbot_upload.py" ]]; then
            enviar_telegram "⚠️ <b>Error en modo Userbot</b>: faltan credenciales API_ID/API_HASH o el archivo userbot_upload.py." "$DESTINO" "$TOPIC_ID"
            return 1
        fi

        enviar_telegram "📦 <b>Subiendo backup completo vía Userbot</b> (<code>${TIMESTAMP}</code> — ${SIZE})..." "$DESTINO" "$TOPIC_ID"

        "$PY_BIN" ./userbot_upload.py \
            "$API_ID" \
            "$API_HASH" \
            "$DESTINO" \
            "$TOPIC_ID" \
            "$ARCHIVO" \
            "💾 <b>Backup Minecraft Bedrock</b> (<code>${TIMESTAMP}</code> — ${SIZE})"
        return $?
    fi

    # --- MODO BOT (Subida directa < 49 MB o volúmenes RAR de 47 MiB) ---
    local MAX_BYTES=49000000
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
            -F caption="💾 <b>Backup Minecraft Bedrock</b> (${SIZE})" \
            "${EXTRA_ARGS[@]}" \
            -F document=@"${ARCHIVO}" >/dev/null || true
    else
        local TMP_SPLIT="${BACKUP_DIR}/split_${TIMESTAMP}"
        mkdir -p "$TMP_SPLIT"
        
        rar a -m0 -v47m -ep1 "${TMP_SPLIT}/bedrock_backup_${TIMESTAMP}.rar" "$ARCHIVO" >/dev/null
        
        local PARTES=("${TMP_SPLIT}"/*.rar)
        local TOTAL=${#PARTES[@]}
        local ACTUAL=1

        enviar_telegram "📦 <b>Iniciando subida de backup vía Bot</b> (<code>${TIMESTAMP}</code> - ${SIZE} en <b>${TOTAL} partes</b>)..." "$DESTINO" "$TOPIC_ID"

        for PARTE in "${PARTES[@]}"; do
            curl -fsS -X POST "https://${TG_HOST}/bot${BOT_TOKEN}/sendDocument" \
                -F chat_id="${DESTINO}" \
                -F parse_mode="HTML" \
                -F caption="💾 <code>${TIMESTAMP}</code> — Parte <b>${ACTUAL}/${TOTAL}</b>" \
                "${EXTRA_ARGS[@]}" \
                -F document=@"${PARTE}" >/dev/null || true
            
            ((ACTUAL++))
            sleep 2
        done

        rm -rf "$TMP_SPLIT"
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

comprobar_actualizacion() {
    local LATEST_VER CURRENT_VER LAST_NOTIFIED=""
    LATEST_VER=$(obtener_version_online)

    if [[ -z "$LATEST_VER" || ! -f "$VERSION_FILE" ]]; then
        return 0
    fi

    CURRENT_VER=$(tr -d '[:space:]' < "$VERSION_FILE")
    if [[ -f "$NOTIFIED_FILE" ]]; then
        LAST_NOTIFIED=$(tr -d '[:space:]' < "$NOTIFIED_FILE")
    fi

    if [[ "$CURRENT_VER" != "desconocida" && "$LATEST_VER" != "$CURRENT_VER" && "$LATEST_VER" != "$LAST_NOTIFIED" ]]; then
        enviar_telegram "🆕 <b>Actualización disponible</b> para Minecraft Bedrock: <code>${LATEST_VER}</code> (instalada: <code>${CURRENT_VER}</code>)"
        echo "$LATEST_VER" > "$NOTIFIED_FILE"
    fi
}

realizar_backup() {
    local TIMESTAMP BACKUP_FILE SIZE
    local DESTINO="${BACKUP_CHAT_ID:-$CHAT_ID}"
    local TOPIC_ID="${BACKUP_TOPIC_ID:-}"

    mkdir -p "$BACKUP_DIR"
    TIMESTAMP=$(date +"%Y-%m-%d_%H-%M-%S")
    BACKUP_FILE="$BACKUP_DIR/bedrock_backup_${TIMESTAMP}.rar"

    # Pausar guardado en disco
    screen -S minecraft -p 0 -X stuff "save hold$(printf '\r')"
    sleep 2

    # Esperar consolidación
    for i in {1..5}; do
        screen -S minecraft -p 0 -X stuff "save query$(printf '\r')"
        sleep 2
    done

    # Empaquetar mundo y configuraciones en RAR modo Store (-m0)
    local ITEMS=("worlds/")
    for cfg in server.properties allowlist.json permissions.json; do
        [[ -f "$cfg" ]] && ITEMS+=("$cfg")
    done
    rar a -r -m0 "$BACKUP_FILE" "${ITEMS[@]}" >/dev/null || true

    # Reanudar guardado normal
    screen -S minecraft -p 0 -X stuff "save resume$(printf '\r')"

    if [[ -f "$BACKUP_FILE" ]]; then
        SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
        
        subir_backup_telegram "$BACKUP_FILE" "$TIMESTAMP" "$SIZE"
        enviar_telegram "✅ <b>Backup completado y enviado</b>: <code>bedrock_backup_${TIMESTAMP}.rar</code> (${SIZE})" "$DESTINO" "$TOPIC_ID"
        
        # Rotación: borrar backups locales antiguos si superan MAX_BACKUPS
        ls -1t "$BACKUP_DIR"/bedrock_backup_*.rar 2>/dev/null | tail -n +$((MAX_BACKUPS + 1)) | xargs -r rm -f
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

# 1. Iniciar el servidor dentro de screen guardando la salida de arranque en un log temporal
rm -f "$STARTUP_LOG"
screen -A -m -d -S minecraft bash -c '
    source ./telegram.conf
    HOST="api.telegram.org"
    TG_URL="https://${HOST}/bot${BOT_TOKEN}/sendMessage"

    while true; do
        ./bedrock_server | tee ./.startup.log
        EXIT_CODE=${PIPESTATUS[0]}

        if [ $EXIT_CODE -eq 0 ]; then
            curl -s -X POST "$TG_URL" -d chat_id="$CHAT_ID" -d parse_mode="HTML" --data-urlencode "text=⚪ <b>Servidor Minecraft Bedrock DETENIDO</b> (cierre normal)." >/dev/null
            [[ -f ./.update.pid ]] && pkill -P "$(cat ./.update.pid)" 2>/dev/null; kill "$(cat ./.update.pid)" 2>/dev/null || true
            [[ -f ./.backup.pid ]] && pkill -P "$(cat ./.backup.pid)" 2>/dev/null; kill "$(cat ./.backup.pid)" 2>/dev/null || true
            rm -f ./.update.pid ./.backup.pid
            break
        else
            curl -s -X POST "$TG_URL" -d chat_id="$CHAT_ID" -d parse_mode="HTML" --data-urlencode "text=🔴 <b>¡ALERTA! El servidor se ha CAÍDO</b> (código: ${EXIT_CODE}). Reiniciando en 5 segundos..." >/dev/null
            sleep 5
            VER=$(grep -m1 -oE "Version: [0-9.]+" ./.startup.log | awk "{print \$2}")
            VER=${VER:-$(tr -d "[:space:]" < ./.version 2>/dev/null || echo "desconocida")}
            curl -s -X POST "$TG_URL" -d chat_id="$CHAT_ID" -d parse_mode="HTML" --data-urlencode "text=🔄 <b>Servidor Minecraft Bedrock REINICIADO</b> (v<code>${VER}</code>)" >/dev/null
        fi
    done
'

# 2. Comprobar inicio inicial, leer versión REAL desde la consola y notificar
sleep 2
if screen -list | grep -q "\.minecraft"; then
    LATEST_VER=$(obtener_version_online)
    
    # Extrae la versión real impresa por bedrock_server al arrancar
    REAL_VER=$(grep -m1 -oE "Version: [0-9.]+" "$STARTUP_LOG" | awk '{print $2}')

    if [[ -n "$REAL_VER" ]]; then
        CURRENT_VER="$REAL_VER"
        echo "$CURRENT_VER" > "$VERSION_FILE"
        rm -f "$NOTIFIED_FILE"
    elif [[ -f "$VERSION_FILE" ]]; then
        CURRENT_VER=$(tr -d '[:space:]' < "$VERSION_FILE")
    else
        CURRENT_VER="desconocida"
    fi

    enviar_telegram "🟢 <b>Servidor Minecraft Bedrock INICIADO</b> (v<code>${CURRENT_VER}</code>)"
    echo "Servidor iniciado correctamente (v${CURRENT_VER})."

    # 3. Comprobación inicial de actualizaciones
    comprobar_actualizacion

    # 4. Vigilante periódico de actualizaciones en tiempo real (evita duplicados con PID)
    if [[ "$UPDATE_CHECK_HOURS" -gt 0 ]]; then
        if [[ -f "$UPDATE_PID_FILE" ]]; then
            OLD_UPID=$(cat "$UPDATE_PID_FILE")
            pkill -P "$OLD_UPID" 2>/dev/null || true
            kill "$OLD_UPID" 2>/dev/null || true
        fi
        (
            UPDATE_SEC=$((UPDATE_CHECK_HOURS * 3600))
            while true; do
                sleep "$UPDATE_SEC"
                if screen -list | grep -q "\.minecraft"; then
                    comprobar_actualizacion
                else
                    break
                fi
            done
        ) >/dev/null 2>&1 &
        echo $! > "$UPDATE_PID_FILE"
    fi

    # 5. Vigilante periódico de backups en segundo plano (evita duplicados con PID)
    if [[ "$BACKUP_INTERVAL_HOURS" -gt 0 ]]; then
        if [[ -f "$BACKUP_PID_FILE" ]]; then
            OLD_BPID=$(cat "$BACKUP_PID_FILE")
            pkill -P "$OLD_BPID" 2>/dev/null || true
            kill "$OLD_BPID" 2>/dev/null || true
        fi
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
        echo $! > "$BACKUP_PID_FILE"
    fi
else
    enviar_telegram "🔴 <b>Error al iniciar el servidor Minecraft Bedrock</b>."
    echo "Error: El servidor no pudo mantenerse abierto."
    exit 1
fi

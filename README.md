# Minecraft Bedrock Server Manager (Linux + Telegram)

Conjunto de scripts en Bash para gestionar, actualizar y monitorizar un servidor dedicado de **Minecraft Bedrock** en Linux, con notificaciones automáticas y detección de caídas a través de **Telegram**.

## Características

* **Inicio en segundo plano:** Ejecuta el servidor dentro de una sesión de `screen` (`minecraft`).
* **Reinicio automático ante caídas:** Si el servidor se cierra de forma inesperada, notifica el código de error por Telegram, espera 5 segundos y lo vuelve a arrancar automáticamente.
* **Notificaciones de estado:** Avisa por Telegram cuando el servidor se inicia (indicando la versión activa), se detiene manualmente (`stop`) o sufre una caída.
* **Comprobación de actualizaciones:** Al arrancar, consulta la API oficial de Minecraft.net y avisa por Telegram si hay una nueva versión disponible.
* **Descarga sencilla (`update.sh`):** Descarga la última versión oficial para Linux en `./zip` conservando el archivo `.zip` original con su número de versión y lo descomprime en el mismo directorio.

---

## Requisitos previos

Asegúrate de tener instaladas las siguientes utilidades en tu servidor Linux (Ubuntu/Debian):

```bash
sudo apt update && sudo apt install -y curl jq unzip screen
```

---

## Instalación y configuración

1. **Clona o copia los archivos** en el directorio de tu servidor de Minecraft Bedrock.
2. **Crea tu archivo de configuración** a partir de la plantilla:
   ```bash
   cp telegram.conf.dist telegram.conf
   chmod 600 telegram.conf
   ```
3. **Edita `telegram.conf`** con los datos de tu bot:
   ```ini
   BOT_TOKEN="123456789:TU_TOKEN_DE_BOTFATHER"
   CHAT_ID="TU_CHAT_ID"
   ```
   > **¿Cómo obtener los datos?**
   > * Crea un bot hablando con [@BotFather](https://t.me) en Telegram para obtener el `BOT_TOKEN`.
   > * Escribe a [@userinfobot](https://t.me) (o consulta `https://telegram.org<TU_TOKEN>/getUpdates` tras enviarle un mensaje a tu bot) para obtener tu `CHAT_ID`.

4. **Asigna permisos de ejecución** a los scripts:
   ```bash
   chmod +x start.sh update.sh
   ```

---

## Uso

### Iniciar el servidor
```bash
./start.sh
```
* Para entrar a la consola interactiva del servidor: `screen -r minecraft`
* Para salir de la consola sin apagar el servidor: pulsa `Ctrl + A` y luego `D`.
* Para detener el servidor de forma segura (sin que se reinicie solo): escribe `stop` dentro de la consola.

### Descargar la última versión
```bash
./update.sh
```
Descargará el paquete oficial más reciente en la carpeta `./zip/` y lo descomprimirá dentro de ese mismo directorio sin borrar el `.zip` original.

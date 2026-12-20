#!/usr/bin/env python3
import sys
import asyncio
from telethon import TelegramClient

if len(sys.argv) < 6:
    print("Uso: userbot_upload.py <api_id> <api_hash> <chat_id> <topic_id> <archivo> [caption]")
    sys.exit(1)

api_id = int(sys.argv[1])
api_hash = sys.argv[2]
chat_id = int(sys.argv[3])
topic_id = int(sys.argv[4]) if sys.argv[4] else None
file_path = sys.argv[5]
caption = sys.argv[6] if len(sys.argv) > 6 else ""

async def main():
    # Guarda la sesión en el mismo directorio del script
    async with TelegramClient('userbot_backup', api_id, api_hash) as client:
        await client.send_file(
            chat_id,
            file_path,
            caption=caption,
            parse_mode='html',
            reply_to=topic_id,
            force_document=True
        )

if __name__ == '__main__':
    asyncio.run(main())

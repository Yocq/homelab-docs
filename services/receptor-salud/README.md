# Receptor de salud

Despliegue en el homelab del receptor de [salud-pipeline](https://github.com/Yocq/salud-pipeline): un servicio propio que recibe por webhook los datos de Health Connect del teléfono y los guarda en SQLite. El diseño, el código y la configuración del teléfono están en ese repo. Esta guía cubre solo cómo corre en este servidor.

| | |
|---|---|
| **Host** | VM 100 Docker (`192.168.100.4`) |
| **Ruta** | `/opt/docker/receptor-salud/` |
| **Puerto** | `192.168.100.4:8095` → `8080` en el contenedor |
| **Imagen** | Local, construida desde el `Dockerfile` de salud-pipeline |
| **Datos** | `./data/health.db` (SQLite en modo WAL) |
| **Exposición** | Solo LAN y Tailscale. **No** pasa por el túnel de Cloudflare |
| **Estado** | Desplegado y verificado el 2026-12-11 |

## Apps en el teléfono

| App | Versión en uso | Costo (Chile, dic 2026) |
|---|---|---|
| [HC Webhook](https://github.com/mcnaveen/health-connect-webhook) (`com.hcwebhook.app`) | Canal estable, de Google Play | CLP 5.100, compra única |
| Health Sync (`nl.appyhapps.healthsync`) | Licencia única, de Google Play | CLP 4.200 |

Uso el canal estable de HC Webhook y no la beta de GitHub. Si después de una actualización de la app el receptor deja de reconocer campos, lo primero que hay que revisar es si cambió el formato del payload. Los payloads crudos quedan guardados, así que esos datos se pueden reprocesar.

## Archivos

```
services/receptor-salud/
├── README.md
├── compose.yaml      # en la VM se llama docker-compose.yml
└── backup.sh
```

En la VM, junto al compose están `Dockerfile`, `app/receiver.py` y `.env.example`, copiados desde `receptor/` de salud-pipeline. `.env` y `data/` no se versionan en ningún repo.

## Apps en el teléfono

| App | Versión en uso | Costo (Chile, dic 2026) |
|---|---|---|
| [HC Webhook](https://github.com/mcnaveen/health-connect-webhook) | Estable, de Google Play | CLP 5.100, compra única |
| Health Sync | Licencia única | CLP 4.200 |

Uso el canal estable de HC Webhook y no la beta de GitHub. Si después de una actualización de la app el receptor deja de reconocer campos, lo primero que hay que revisar es si cambió el formato del payload.

## Red

- El teléfono llega por la Wi‑Fi de la casa o, fuera de ella, por **Tailscale** a través del subnet router (CT 104). En los logs, esas peticiones aparecen con origen `192.168.100.7`.
- El puerto se publica solo en `192.168.100.4`, no en `0.0.0.0`.

## Despliegue

Todo se ejecuta en la VM 100 desde `/opt/docker/receptor-salud/`.

### 1. Clave y permisos

```bash
cp .env.example .env
sed -i "s/CAMBIAR_POR_CLAVE_LARGA/$(openssl rand -hex 32)/" .env
chmod 600 .env
grep -c CAMBIAR .env                          # debe decir 0
awk -F= '/^API_KEY/{print length($2)}' .env   # debe decir 64
mkdir -p data && chown 1000:1000 data
ls -ln . | grep data                          # debe mostrar 1000 1000
```

- `grep -c` y `awk` verifican la clave **sin mostrarla** en pantalla ni dejarla en el historial.
- `chown 1000:1000 data` es obligatorio: `./data` es un bind mount, el contenedor ve los permisos del host tal cual y el proceso corre como uid 1000. Sin el `chown`, SQLite no puede crear la base y el contenedor termina con `unable to open database file`.

### 2. Construir y levantar

```bash
docker compose up -d --build
docker compose ps        # tras ~1 min debe decir (healthy)
docker compose logs --tail 20
```

Tiene `restart: unless-stopped` y un healthcheck cada 60 s contra `/health`.

### 3. Verificar

```bash
curl -s http://192.168.100.4:8095/health; echo
# sin clave: debe responder 401
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://192.168.100.4:8095/webhook -d '{}'
```

Además, conviene repetir el `curl` a `/health` **desde otro equipo de la LAN**, porque esa es la ruta que usa el teléfono.

### 4. Pasar la clave al teléfono

```bash
apt install -y qrencode
qrencode -t ansiutf8 "$(awk -F= '/^API_KEY/{print $2}' .env)"
clear
```

El QR no sale de la red y la clave no queda en el historial de bash. En HC Webhook, la URL es `http://192.168.100.4:8095/webhook`. El resto de la configuración está en salud-pipeline.

## Consultas

Las consultas **se hacen siempre como uid 1000**. SQLite en modo WAL crea `health.db-wal` y `health.db-shm` cuando alguien abre la base. Si los crea root, quedan con dueño root, el contenedor ya no puede escribirlos y los webhooks fallan con `500`.

```bash
echo "alias hdb='setpriv --reuid=1000 --regid=1000 --clear-groups sqlite3 /opt/docker/receptor-salud/data/health.db'" >> ~/.bashrc
. ~/.bashrc
hdb "SELECT * FROM v_sources;"
```

Si alguna vez se abrió como root, se corrige con `chown -R 1000:1000 data`.

**No hay que abrir la base por SMB (Samba) desde el PC.** SQLite depende de bloqueos de archivo que no funcionan bien sobre recursos compartidos de red.

## Respaldo

`backup.sh` corre todos los días a las 03:30 desde `/etc/cron.d/receptor-salud`:

```
30 3 * * * root /opt/docker/receptor-salud/backup.sh >> /var/log/receptor-backup.log 2>&1
```

1. Usa `.backup` de SQLite, que genera una copia consistente aunque el contenedor esté escribiendo. Un `cp` podría capturar la base a mitad de una transacción.
2. Verifica la copia con `PRAGMA integrity_check` y **solo la comprime si sale `ok`**.
3. La guarda como `data/backups/health-AAAA-MM-DD.db.gz` y borra las de más de 30 días.
4. Corre como uid 1000, por la misma razón que las consultas.

## Seguridad

- **Docker se salta ufw.** Los puertos publicados se manejan con reglas DNAT que se aplican antes de las reglas `INPUT` de ufw, así que ufw no protege este puerto. Lo que limita la exposición es: el bind solo a `192.168.100.4`, que es una IP privada detrás de CGNAT sin port forwarding, y que el servicio no está en el túnel de Cloudflare. Se comprueba con:
  ```bash
  ss -tlnp | grep 8095
  iptables -t nat -S DOCKER | grep 8095
  ```
- **Clave obligatoria.** Verificado: una petición sin `X-API-Key` recibe `401`.

## Limitaciones y pendientes

- **Sin TLS en la LAN.** El tramo por Tailscale va cifrado; el tramo por Wi‑Fi va en HTTP plano. Si hiciera falta, se puede poner detrás de Nginx Proxy Manager.
- **El respaldo vive en el mismo disco que la base.** Protege contra corrupción y errores humanos, pero no contra perder la VM. Hace falta el respaldo programado de la VM 100 en Proxmox, que ya está entre las mejoras previstas.
- **Código copiado a mano.** Los archivos se copiaron por `scp` y no hay un `git clone` de salud-pipeline en la VM. Para actualizar, hoy hay que volver a copiarlos. Queda pendiente desplegar desde el repo.
- **Google Fit:** falta confirmar que se le quitó el permiso de escritura en Health Connect.

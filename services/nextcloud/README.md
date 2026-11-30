# Nextcloud

Plataforma de almacenamiento y colaboración autoalojada, similar en función a Google Drive o OneDrive. Es el único servicio del laboratorio publicado en Internet para uso diario, con clientes en el navegador, el teléfono y el escritorio.

| | |
|---|---|
| **Plataforma** | VM Docker — `192.168.100.4` |
| **Versión** | Nextcloud 33.0.2 (`nextcloud:latest`) · MariaDB 10.11 |
| **Puerto** | `8082` (web) |
| **Datos** | `/mnt/storage/appdata/nextcloud` (aplicación y archivos) · `/mnt/storage/appdata/nextcloud-db` (base de datos), en el disco de la VM |
| **Acceso público** | `https://nextcloud.yocolab.dev` (Cloudflare Tunnel → Nginx Proxy Manager) |
| **Acceso en la LAN** | `http://192.168.100.4:8082` |

Esta guía cubre el despliegue, la publicación y la seguridad. La integración con las carpetas de Samba está en [Almacenamiento externo](almacenamiento-externo.md).

## Arquitectura

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    cliente["Navegador / clientes<br/>de Nextcloud"]
    cf["Cloudflare<br/>WAF · TLS"]
    cfd["cloudflared · .3"]
    npm["Nginx Proxy Manager · .5"]
    subgraph vm["VM Docker · .4"]
        app["nextcloud-app<br/>:8082"]
        db[("nextcloud-db<br/>MariaDB")]
    end
    smb["Samba · .6"]

    cliente -->|HTTPS| cf --> cfd -->|HTTP| npm -->|HTTP| app
    app --> db
    app -->|SMB| smb
```

## Dónde están los datos

Los archivos de los usuarios, la aplicación y la base de datos están **en el disco virtual de la VM Docker**, en el NVMe. Unos 11 GB de archivos y 295 MB de base de datos.

> La ruta `/mnt/storage/appdata/` sugiere el HDD del host, pero dentro de la VM es una carpeta local: no hay nada montado en `/mnt/storage`. Se comprueba con `findmnt /mnt/storage` en la VM, que no devuelve nada.

Esto tiene una consecuencia práctica: el espacio disponible es el del disco de la VM (unos 28 GB libres), y un respaldo de la VM incluye datos, base de datos y aplicación en un estado coherente.

## Despliegue

### 1. Directorios

```bash
mkdir -p /opt/docker/nextcloud
mkdir -p /mnt/storage/appdata/{nextcloud,nextcloud-db}
chown -R 33:33 /mnt/storage/appdata/nextcloud
chown -R 999:999 /mnt/storage/appdata/nextcloud-db
```

Cada directorio pertenece al usuario que escribe en él dentro de su contenedor:

- **`33:33`** es `www-data`, el usuario con el que corre Apache en la imagen oficial de Nextcloud.
- **`999:999`** es `mysql`, en la imagen oficial de MariaDB.

Si los propietarios no coinciden, los contenedores no pueden escribir en sus volúmenes y fallan al iniciar.

### 2. Compose

[`compose.yaml`](compose.yaml) es el archivo desplegado, con las contraseñas reemplazadas por marcadores. Define dos servicios:

- **`db` (`mariadb:10.11`):** la base de datos. `--transaction-isolation=READ-COMMITTED` y `--binlog-format=ROW` son las opciones que recomienda la documentación de Nextcloud para MariaDB.
- **`app` (`nextcloud:latest`):** la aplicación web, publicada en el puerto `8082` de la VM. `depends_on` hace que arranque después de la base de datos.
- **Variables `MYSQL_*`:** como están en los dos servicios, Nextcloud se configura solo contra la base de datos en la primera ejecución.
- **`dns`:** los contenedores usan Pi-hole como DNS principal y Cloudflare como respaldo.

MariaDB (`3306`) no se publica en la VM: solo es accesible desde la red interna del stack, que es lo deseable para una base de datos.

Dos detalles del archivo desplegado:

- **`version: "3.8"`:** Docker Compose v2 y posteriores consideran obsoleto este atributo y lo ignoran.
- **`environment` de nivel superior (`CURLOPT_IPRESOLVE=4`):** está fuera de los servicios, así que no llega a ningún contenedor. Si la intención era forzar IPv4, tendría que ir en el `environment` del servicio `app`.

### 3. Levantar el stack

```bash
cd /opt/docker/nextcloud
docker compose up -d
docker compose ps        # nextcloud-app y nextcloud-db en running
```

### 4. Primera configuración

En `http://192.168.100.4:8082`, Nextcloud detecta la configuración de la base de datos (generada a partir de las variables `MYSQL_*`) y solo pide crear la cuenta de administración.

## Cuentas

| Cuenta | Uso |
|---|---|
| `<admin>` | Administración |
| `jonathan` | Uso diario |
| `usuario2` | Uso diario |

Separar la cuenta de administración de las de uso diario reduce el impacto si una de estas se ve comprometida. El nombre real de la cuenta de administración no se publica: conocerlo facilitaría un ataque de fuerza bruta.

## Publicación

### Por el túnel de Cloudflare

`nextcloud.yocolab.dev` es una ruta del túnel que apunta a Nginx Proxy Manager (`http://192.168.100.5:80`), y NPM la reenvía a `http://192.168.100.4:8082` según el nombre de host ([guía de cloudflared](../cloudflared/README.md#rutas-publicadas)).

El certificado público lo emite y presenta Cloudflare. En el proxy host de NPM no se activa *Force SSL*, porque el túnel entrega el tráfico por HTTP y se formaría un bucle de redirecciones ([guía de NPM](../nginx-proxy-manager/README.md#proxy-hosts)).

### Ajustes en `config.php`

`/var/www/html/config/config.php`, dentro del contenedor. Se consultan con `occ` (`docker exec -u www-data nextcloud-app php occ config:system:get <clave>`):

| Clave | Valor | Para qué |
|---|---|---|
| `trusted_domains` | `192.168.100.4`, `nextcloud.yocolab.dev` | Nextcloud solo responde a solicitudes cuyo nombre de host esté en esta lista; el resto recibe *Acceso a través de un dominio del que no se confía* |
| `overwrite.cli.url` | `https://nextcloud.yocolab.dev` | URL base para los enlaces que se generan fuera de una solicitud web (tareas en segundo plano y comandos `occ`) |
| `overwriteprotocol` | `https` | Nextcloud recibe las solicitudes por HTTP desde el proxy, pero los usuarios acceden por HTTPS. Sin este ajuste generaría enlaces `http://`, con advertencias de contenido mixto o bucles de redirección |
| `trusted_proxies` | *(sin configurar)* | Ver [Limitaciones](#limitaciones) |

Después de editar `config.php` a mano se reinicia el contenedor: `docker restart nextcloud-app`.

### Evolución del certificado

Al principio, Nextcloud se publicaba solo en la LAN como `nextcloud.lab`, a través de NPM, con un **certificado autofirmado** generado con OpenSSL y *Force SSL* activado. Ese certificado siempre provocaba una advertencia en el navegador, por dos razones: el *Common Name* era la IP (`192.168.100.4`) y no el nombre, y no tenía el campo **SAN** (*Subject Alternative Name*), que es el que verifican los navegadores actuales.

Con el dominio propio publicado por Cloudflare Tunnel, el certificado pasó a gestionarlo Cloudflare en su borde, emitido para `nextcloud.yocolab.dev`. El proxy host local `nextcloud.lab` y su certificado se eliminaron.

## Seguridad

Nextcloud está expuesto a Internet **sin Cloudflare Access**: Access impedía sincronizar a los clientes de escritorio y móvil ([caso](../../docs/troubleshooting/nextcloud-clientes-cloudflare-access.md)). Las capas de protección son:

| Capa | Dónde | Qué hace |
|---|---|---|
| Regla WAF por país | Cloudflare | Bloquea toda solicitud a `nextcloud.yocolab.dev` que no venga de Chile, antes de entrar al túnel |
| Autenticación de dos factores | Nextcloud | TOTP (`twofactor_totp`) con códigos de respaldo (`twofactor_backupcodes`) |
| Protección contra fuerza bruta | Nextcloud | Retrasa los intentos de inicio de sesión fallidos por IP; configurable con `bruteforcesettings` |
| Cuenta de administración separada | Nextcloud | Las cuentas de uso diario no tienen privilegios de administración |

## Verificación

```bash
docker compose -f /opt/docker/nextcloud/docker-compose.yml ps
docker exec -u www-data nextcloud-app php occ status       # installed: true, maintenance: false
docker exec -u www-data nextcloud-app php occ config:system:get trusted_domains
```

Desde fuera de la casa, `https://nextcloud.yocolab.dev` muestra el inicio de sesión con un certificado válido, y después de la contraseña pide el código TOTP.

En **Administración → Vista general**, Nextcloud muestra las advertencias de configuración que detecta.

## Actualización

```bash
cd /opt/docker/nextcloud
docker compose pull
docker compose up -d
```

Nextcloud **no permite saltarse versiones mayores**: hay que pasar por cada una (por ejemplo, de 32 a 33 y después a 34). Con `latest`, un `pull` después de mucho tiempo puede caer en un salto de dos versiones, y la instancia no arranca. Antes de actualizar, conviene respaldar la VM y revisar a qué versión apunta `latest`.

## Problemas conocidos

- [Nextcloud responde "Acceso a través de un dominio del que no se confía"](../../docs/troubleshooting/nextcloud-trusted-domains.md)
- [Los clientes de Nextcloud no sincronizan con Cloudflare Access](../../docs/troubleshooting/nextcloud-clientes-cloudflare-access.md)
- [Docker Compose trunca una contraseña que contiene `$`](../../docs/troubleshooting/compose-contrasena-truncada.md)

## Limitaciones

- **Sin respaldos:** no hay trabajo de respaldo de la VM Docker, y el único respaldo es de abril de 2026, anterior a la mayoría de los datos actuales.
- **`trusted_proxies` sin configurar:** Nextcloud no reconoce al proxy, así que no lee la IP real del cliente desde la cabecera `X-Forwarded-For`. Ve todas las solicitudes como si vinieran de la misma IP interna. Por eso la protección contra fuerza bruta castiga a todos juntos (unos pocos intentos de un atacante pueden ralentizar también el inicio de sesión legítimo), y los registros no sirven para saber desde dónde se conectó alguien.
- **Tareas en segundo plano en modo AJAX:** `backgroundjobs_mode` no está definido, así que Nextcloud usa el modo por defecto, AJAX, que solo ejecuta tareas cuando alguien abre la interfaz web. Las tareas de mantenimiento (limpieza, avisos, indexación) se atrasan si nadie entra por el navegador. La documentación de Nextcloud recomienda Cron.
- **Imagen `latest`:** riesgo de saltar versiones mayores en una actualización (ver [Actualización](#actualización)).
- **Contraseñas en el compose:** están escritas en `docker-compose.yml`, no en un `.env` con permisos restringidos. Un `$` dentro de una contraseña debe escribirse `$$` (ver [el caso](../../docs/troubleshooting/compose-contrasena-truncada.md)).
- **Espacio limitado al disco de la VM:** unos 28 GB libres.
- **Paso por un contenedor privilegiado:** la ruta pública entra por Nginx Proxy Manager, que corre en un LXC privilegiado.
- **Expuesto a Internet sin Access:** la página de inicio de sesión y la API son alcanzables desde Chile; ver las limitaciones del [caso de Access](../../docs/troubleshooting/nextcloud-clientes-cloudflare-access.md#limitaciones).

## Pendiente

- [ ] Respaldo programado de la VM Docker, con retención.
- [ ] Configurar `trusted_proxies` con la IP del proxy que entrega el tráfico a Nextcloud.
- [ ] Pasar las tareas en segundo plano a Cron.
- [ ] Fijar la versión mayor de la imagen (`nextcloud:33`).
- [ ] Pasar las contraseñas a un `.env` con permisos `600`.
- [ ] Quitar `version` y el `environment` de nivel superior del compose.
- [ ] Evaluar la ruta del túnel directa a Nextcloud, sin pasar por NPM.

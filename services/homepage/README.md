# Homepage

Panel web que reúne en una sola página los accesos a los servicios del laboratorio, con widgets de uso de recursos, búsqueda y fecha. Resuelve el problema de recordar direcciones y puertos.

> **Estado: configuración inicial.** Homepage fue el último servicio instalado. Después de dejarlo publicado y protegido, el laboratorio no volvió a usarse, así que el panel quedó con una primera configuración: título, grupos y enlaces, sin widgets de servicios ni de contenedores. Las limitaciones de esta guía corresponden en buena parte a esa etapa.

| | |
|---|---|
| **Plataforma** | VM Docker — `192.168.100.4` |
| **Imagen** | `ghcr.io/gethomepage/homepage:latest` |
| **Puerto** | `3000` |
| **Configuración** | `/opt/docker/homepage/config/` (archivos YAML) |
| **Acceso** | `https://home.yocolab.dev` (Cloudflare Tunnel + Cloudflare Access) |

## Despliegue

### 1. Compose

```bash
mkdir -p /opt/docker/homepage
cd /opt/docker/homepage
# copiar compose.yaml como docker-compose.yml
docker compose up -d
```

[`compose.yaml`](compose.yaml) es el archivo desplegado:

- **`./config:/app/config`:** los archivos YAML del panel, editables desde la VM. En el primer arranque, Homepage los crea con una configuración de ejemplo.
- **`/var/run/docker.sock:ro`:** el socket de Docker, que permite a Homepage mostrar el estado de los contenedores (ver [Limitaciones](#limitaciones)).
- **`HOMEPAGE_ALLOWED_HOSTS`:** los nombres de host a los que Homepage responde.

### 2. Nombres de host permitidos

Desde la versión 1.0, Homepage **solo responde a los nombres de host autorizados** de forma explícita, como protección frente a ataques de *DNS rebinding*. Sin esta variable, el acceso por IP o por dominio devuelve *Host validation failed* ([caso](../../docs/troubleshooting/homepage-host-validation.md)).

```yaml
HOMEPAGE_ALLOWED_HOSTS: home.yocolab.dev,192.168.100.4:3000,localhost
```

Cuando el acceso usa un puerto distinto de 80 o 443, el valor tiene que incluirlo (`192.168.100.4:3000`).

## Configuración

Los archivos de configuración del repositorio son los desplegados:

| Archivo | Contenido |
|---|---|
| [`config/settings.yaml`](config/settings.yaml) | Apariencia: título `YocoLab`, tema oscuro, color `slate` y un *layout* por grupos |
| [`config/services.yaml`](config/services.yaml) | Los accesos, agrupados por función |
| [`config/widgets.yaml`](config/widgets.yaml) | Widgets superiores: recursos (CPU, memoria, disco), buscador de Google y fecha y hora |

Grupos de `services.yaml`:

| Grupo | Accesos |
|---|---|
| Infrastructure | Proxmox, Nginx Proxy Manager, Portainer |
| Network | Pi-hole, Tailscale (consola), Cloudflare (panel) |
| Services | Nextcloud, Uptime Kuma |
| Monitoring | Documentación de Homepage |

Los accesos a servicios internos usan las IP de la LAN, así que funcionan desde la red local o por Tailscale, pero no desde Internet sin VPN. Nextcloud usa su dirección pública.

Homepage detecta los cambios en los archivos de configuración. Si alguno no se aplica, `docker restart homepage`.

## Publicación

### Por el túnel de Cloudflare

`home.yocolab.dev` es una ruta del túnel que apunta **directo** a `http://192.168.100.4:3000`, sin pasar por Nginx Proxy Manager ([guía de cloudflared](../cloudflared/README.md#rutas-publicadas)).

NPM tiene un proxy host `home.yocolab.dev`, pero no participa en el acceso: el túnel no lo usa, y desde la LAN el dominio resuelve a Cloudflare.

### Cloudflare Access

Homepage muestra la estructura interna del laboratorio (servicios, nombres e IP). Publicarlo sin control le entregaría ese mapa a cualquier visitante, por eso está protegido con **Cloudflare Access**:

- Aplicación *Self-hosted* para `home.yocolab.dev`.
- Reutiliza la política `Auth` (agregada con *Add existing policy*). Mantener una sola política permite cambiar en un único lugar quién tiene acceso a todas las aplicaciones.
- Google como único método de autenticación.

## Verificación

```bash
docker compose -f /opt/docker/homepage/docker-compose.yml ps    # running (healthy)
curl -sI http://192.168.100.4:3000 | head -1                     # HTTP/1.1 200 OK
```

Desde fuera de la casa, `https://home.yocolab.dev` pide iniciar sesión con Google antes de mostrar el panel.

## Problemas conocidos

- [Homepage responde "Host validation failed"](../../docs/troubleshooting/homepage-host-validation.md)

## Limitaciones

- **Socket de Docker montado sin uso:** quedó montado como en el ejemplo de la documentación de Homepage, para los widgets de contenedores, pero la configuración no llegó a usarlo. Aunque sea `:ro`, el modo de solo lectura se aplica al archivo, no a las operaciones que se pueden pedir por él: el socket da acceso a la API completa de Docker. Si alguien pasara Cloudflare Access o explotara una vulnerabilidad de Homepage, tendría control de Docker en la VM donde viven Nextcloud y Pi-hole.
- **Enlace de Pi-hole incorrecto:** apunta a `http://192.168.100.4/admin`, sin el puerto `8081` en el que se publica la interfaz.
- **Enlaces solo para la LAN:** fuera de casa sin Tailscale, el panel carga pero sus enlaces internos no abren.
- **Valores de ejemplo:** `settings.yaml` conserva las claves de ejemplo de `openweathermap` y `weatherapi` que trae la configuración inicial, sin uso.
- **Imagen `latest`.**
- **Proxy host de NPM sin uso:** `home.yocolab.dev` en NPM no participa en el acceso.

## Pendiente

- [ ] Completar la configuración del panel: widgets de servicios (por ejemplo, estado de Pi-hole, Uptime Kuma o Proxmox) y, si se usan, de contenedores.
- [ ] Decidir sobre `docker.sock` al completar la configuración: quitarlo si no se usan widgets de contenedores, o pasar a un proxy del socket que limite las operaciones.
- [ ] Corregir el enlace de Pi-hole (`:8081/admin`), o usar los nombres `*.yocolab` en todos los accesos internos.
- [ ] Quitar los proveedores del clima de ejemplo.
- [ ] Fijar la versión de la imagen.
- [ ] Unificar el criterio del túnel (directo o por NPM) y borrar el proxy host que no se use.

# Nextcloud responde "Acceso a través de un dominio del que no se confía"

| | |
|---|---|
| **Componente** | Nextcloud en la VM Docker, publicado por Nginx Proxy Manager — [guía](../../services/nextcloud/README.md) |
| **Síntoma** | Al entrar por el nombre del proxy, Nextcloud muestra *Acceso a través de un dominio del que no se confía* |
| **Solución aplicada** | Agregar el nombre a `trusted_domains` en `config.php` |
| **Estado** | Resuelto |

## Contexto

Nextcloud se instaló y configuró entrando directamente por la IP y el puerto de la VM: `http://192.168.100.4:8082`. Después se creó en Nginx Proxy Manager el proxy host `nextcloud.lab`, para acceder por nombre dentro de la LAN.

## Síntoma

Por la IP, Nextcloud funcionaba. Por `nextcloud.lab`, la solicitud llegaba hasta Nextcloud (el proxy y el DNS funcionaban), pero en lugar del inicio de sesión aparecía:

```
Acceso a través de un dominio del que no se confía
```

## Causa

Como medida de seguridad, Nextcloud solo atiende solicitudes cuyo encabezado `Host` (el nombre con que se pidió la página) figure en la lista **`trusted_domains`** de su `config.php`. Así evita, por ejemplo, que alguien apunte un dominio propio a la instancia o manipule el encabezado `Host` para generar enlaces hacia otro sitio.

Durante la instalación, esa lista contiene **solo la dirección usada en ese momento**: `192.168.100.4:8082`. Al pasar por el proxy, la solicitud llega con `Host: nextcloud.lab`, un nombre que Nextcloud no conocía.

El proxy no cambia la IP de destino, pero sí el nombre con el que llega la solicitud, y la aplicación tiene que saber que ese nombre es legítimo.

## Solución

Agregar `192.168.100.4` y el nombre a `trusted_domains` en `config/config.php` (`/var/www/html/config/config.php` dentro del contenedor):

```php
'trusted_domains' =>
array (
  0 => '192.168.100.4',
  1 => 'nextcloud.lab',
),
```

Y reiniciar el contenedor para aplicar el cambio:

```bash
docker restart nextcloud-app
```

La misma lista se puede modificar sin editar el archivo, con `occ`:

```bash
docker exec -u www-data nextcloud-app php occ config:system:set trusted_domains 1 --value=nextcloud.lab
```

> `config.php` contiene valores sensibles (`secret`, `passwordsalt`, credenciales de la base de datos). No se publica completo, ni en capturas.

## Resultado

`nextcloud.lab` cargó el inicio de sesión de Nextcloud.

Lo mismo hizo falta más tarde al publicar Nextcloud en Internet por Cloudflare Tunnel: se agregó `nextcloud.yocolab.dev`. Hoy la lista es:

```bash
docker exec -u www-data nextcloud-app php occ config:system:get trusted_domains
# 192.168.100.4
# nextcloud.yocolab.dev
```

`nextcloud.lab` ya no está en la lista, igual que su proxy host en NPM.

## Aprendizajes

- Un reverse proxy cambia el nombre con el que llega la solicitud. Las aplicaciones que validan el encabezado `Host` (Nextcloud, Homepage) tienen que conocer cada nombre nuevo.
- Cada dominio o proxy nuevo hacia un servicio es también un cambio en la configuración del servicio, no solo en el proxy.
- El mensaje de error dice exactamente dónde mirar: la lista de dominios de confianza.

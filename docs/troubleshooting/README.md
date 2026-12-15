# Troubleshooting

Casos reales del laboratorio. Cada uno sigue el mismo orden: síntoma → diagnóstico → causa → solución. Los títulos describen lo que se ve cuando ocurre el problema, para poder buscarlos por el error.

## Contenedores

| Síntoma | Componente | Estado |
|---|---|---|
| [Docker no puede montar overlay dentro de un LXC](docker-overlay-en-lxc.md) | Nginx Proxy Manager | Provisional |
| [Docker Compose trunca una contraseña que contiene `$`](compose-contrasena-truncada.md) | Nextcloud + MariaDB | Causa identificada, con pendientes |

## DNS

| Síntoma | Componente | Estado |
|---|---|---|
| [La contraseña definida en el compose no funciona en Pi-hole](pihole-contrasena-web.md) | Pi-hole | Resuelto, con un pendiente |
| [Pi-hole ignora las consultas DNS de la LAN ("non-local network")](pihole-non-local-network.md) | Pi-hole | Resuelto |

## Acceso remoto

| Síntoma | Componente | Estado |
|---|---|---|
| [Tailscale no inicia en un LXC sin privilegios (`/dev/net/tun`)](tailscale-dev-net-tun.md) | Tailscale | Resuelto |
| [Se pierde el acceso remoto: clave del subnet router expirada](tailscale-clave-expirada.md) | Tailscale | Resuelto |
| [Los clientes de Nextcloud no sincronizan con Cloudflare Access](nextcloud-clientes-cloudflare-access.md) | Nextcloud, Cloudflare | Resuelto |

## Aplicaciones web

| Síntoma | Componente | Estado |
|---|---|---|
| [Homepage responde "Host validation failed"](homepage-host-validation.md) | Homepage | Resuelto |
| [Nextcloud responde "Acceso a través de un dominio del que no se confía"](nextcloud-trusted-domains.md) | Nextcloud | Resuelto |

## Archivos

| Síntoma | Componente | Estado |
|---|---|---|
| [Windows rechaza la conexión SMB después de un cambio en Samba](samba-credenciales-windows.md) | Samba, Windows | Resuelto |

Para agregar un caso, copia [`_plantilla.md`](_plantilla.md) y súmalo a esta lista.

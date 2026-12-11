# Homelab

Laboratorio de infraestructura doméstico sobre **Proxmox VE**, operado como un entorno de servicios permanente. Lo uso para practicar virtualización, redes, contenedores y otras cosas. Además de documentar cómo se diseña, se despliega y se diagnostica cada componente.

> Es un entorno de laboratorio, no de producción. Las decisiones priorizan aprender y documentar con un presupuesto bajo, y cada una explica sus limitaciones.

---

## Arquitectura

```mermaid
%%{init: {"flowchart": {"curve": "step", "nodeSpacing": 30, "rankSpacing": 50}}}%%
flowchart LR
    internet((Internet))
    cf["Cloudflare<br/>Tunnel · Access · WAF"]
    ts["Tailscale<br/>dispositivos remotos"]

    clientes["Clientes LAN<br/>192.168.100.0/24"]
    subgraph pve["Proxmox VE · 192.168.100.2"]
        cfd["LXC cloudflared<br/>.3"]
        npm["LXC Nginx Proxy Manager<br/>.5"]
        tsr["LXC Tailscale<br/>subnet router · .7"]
        smb["LXC Samba<br/>.6"]
        subgraph vm["VM Docker · .4"]
            home[Homepage]
            nc["Nextcloud + MariaDB"]
            kuma[Uptime Kuma]
            port[Portainer]
            pihole[Pi-hole]
            salud["Receptor de salud<br/>:8095"]
        end
    end

    internet --> cf --> cfd
    cfd -->|home.yocolab.dev| home
    cfd -->|nextcloud.yocolab.dev| npm
    npm --> nc
    nc -->|SMB| smb
    clientes -.->|"*.yocolab"| npm
    npm -.-> kuma & port & pihole
    clientes -.->|DNS| pihole
    clientes -.->|webhook| salud
    ts -.-> tsr -.->|acceso a la LAN| clientes
```

Líneas continuas: tráfico que entra desde Internet por el túnel. Líneas punteadas: uso desde la LAN o por Tailscale.

> [!NOTE]
> Este diagrama se reemplazará por uno hecho en Visio.

**Dos caminos de entrada, con propósitos distintos:**

- **Cloudflare Tunnel**: publica en Internet solo las aplicaciones web de uso diario (Nextcloud y Homepage). No hay puertos abiertos en el router, algo necesario porque la conexión está detrás de CGNAT.
  - **Homepage** está detrás de **Cloudflare Access**: antes de llegar al panel se exige autenticación con Google.
  - **Nextcloud** usa su propio inicio de sesión con **2FA** y una **regla WAF de Cloudflare** que solo admite tráfico desde Chile. Access se retiró porque impedía iniciar sesión con los clientes móvil.
- **Tailscale (subnet router)**: administración remota. Proxmox, SSH, Samba y los paneles de administración **no** se publican en Internet; se alcanzan por VPN como si estuviera en la LAN.

## Hardware

Instalación y configuración: [Proxmox base](docs/proxmox-base.md) · [VM Docker](docs/vm-docker.md).

| Componente | Detalle |
|---|---|
| Equipo | Lenovo ThinkCentre M75q-1 (mini-PC) |
| CPU | AMD Ryzen 3 3300GE, 4 núcleos / 8 hilos, AMD-V |
| RAM | 24 GB DDR4-2666 |
| SSD 1 TB | Proxmox, VM y LXC — pool ZFS `rpool` (un solo disco). Incluye los datos de Nextcloud, dentro del disco de la VM Docker |
| HDD 2 TB | ext4 en `/mnt/storage`: ISOs, plantillas, respaldos y carpetas compartidas de Samba |

## Servicios

| Servicio | Plataforma | Función | Acceso |
|---|---|---|---|
| [Pi-hole](services/pihole/) | VM Docker | DNS interno, filtrado, wildcard `*.yocolab` | LAN / Tailscale |
| [Uptime Kuma](services/uptime-kuma/) | VM Docker | Monitoreo de disponibilidad | LAN / Tailscale |
| [Portainer](docs/vm-docker.md#portainer) | VM Docker | Administración de Docker | LAN / Tailscale |
| [Nextcloud + MariaDB](services/nextcloud/) | VM Docker | Almacenamiento y colaboración | Internet (login + 2FA, WAF Chile) |
| [Homepage](services/homepage/) | VM Docker | Panel de accesos | Internet (Access) |
| [Receptor de salud](services/receptor-salud/) | VM Docker | Recibe los datos de Health Connect por webhook y los guarda en SQLite. Código propio en [salud-pipeline](https://github.com/Yocq/salud-pipeline) | LAN / Tailscale |
| [Nginx Proxy Manager](services/nginx-proxy-manager/) | LXC | Reverse proxy por nombre de host | LAN / Tailscale |
| [Samba](services/samba/) | LXC | Recursos SMB para Windows y Nextcloud | LAN / Tailscale |
| [cloudflared](services/cloudflared/) | LXC sin privilegios | Conector del túnel de Cloudflare | — |
| [Tailscale](services/tailscale/) | LXC sin privilegios | VPN y subnet router de la LAN | — |

## Decisiones de diseño

- **Docker dentro de una VM, no en el host.** El hipervisor queda limpio y la VM se puede respaldar, restaurar o reemplazar como una unidad.
- **Servicios de borde en LXC separados** (proxy, túnel, VPN). Siguen funcionando aunque la VM de aplicaciones se reinicie.
- **Cloudflare Tunnel en lugar de abrir puertos.** Funciona bajo CGNAT, no expone la IP del hogar y permite agregar controles en el borde (Access, WAF) sin tocar el servidor.
- **Tailscale para administrar, no el túnel.** Las interfaces de administración nunca quedan publicadas en Internet.
- **SSD para sistemas y aplicaciones, HDD para archivos compartidos, ISOs y respaldos.** El SSD queda reservado para lo que necesita baja latencia.
- **El código propio va en su propio repo.** Este repo documenta cómo se despliega cada servicio. Las aplicaciones que escribo, como el receptor de salud, guardan su código y su diseño en un repo aparte, igual que los servicios de terceros.

> Los datos de Nextcloud viven en el disco de la VM Docker (SSD). Su ruta, `/mnt/storage/appdata`, es una carpeta local de la VM, no el HDD del host, aunque el nombre lo sugiera.

## Troubleshooting

Casos reales encontrados durante el montaje, documentados como problema → diagnóstico → causa → solución.

- [Docker no puede montar overlay dentro de un LXC](docs/troubleshooting/docker-overlay-en-lxc.md)
- [La contraseña definida en el compose no funciona en Pi-hole](docs/troubleshooting/pihole-contrasena-web.md)
- [Pi-hole ignora las consultas DNS de la LAN ("non-local network")](docs/troubleshooting/pihole-non-local-network.md)
- [Tailscale no inicia en un LXC sin privilegios (`/dev/net/tun`)](docs/troubleshooting/tailscale-dev-net-tun.md)
- [Se pierde el acceso remoto: clave del subnet router de Tailscale expirada](docs/troubleshooting/tailscale-clave-expirada.md)
- [Los clientes de Nextcloud no sincronizan con Cloudflare Access](docs/troubleshooting/nextcloud-clientes-cloudflare-access.md)
- [Homepage responde "Host validation failed"](docs/troubleshooting/homepage-host-validation.md)
- [Nextcloud responde "Acceso a través de un dominio del que no se confía"](docs/troubleshooting/nextcloud-trusted-domains.md)
- [Windows rechaza la conexión SMB después de un cambio en Samba](docs/troubleshooting/samba-credenciales-windows.md)
- [Docker Compose trunca una contraseña que contiene `$`](docs/troubleshooting/compose-contrasena-truncada.md)

## Roadmap

**Hecho**
- [x] Proxmox VE con ZFS (compresión LZ4, autotrim) e HDD integrado como almacenamiento
- [x] VM Docker con Pi-hole, Uptime Kuma, Portainer, Nextcloud y Homepage
- [x] Reverse proxy con resolución wildcard en Pi-hole
- [x] Acceso remoto: Cloudflare Tunnel (Access en Homepage, 2FA + WAF en Nextcloud) y Tailscale con subnet routing
- [x] Receptor de datos de salud (Health Connect → webhook → SQLite) con respaldo diario de la base

**Siguiente**
- [ ] Trabajo de respaldo programado para la VM y los LXC, con política de retención. Hoy no hay ninguno: el único respaldo es uno manual de la VM Docker, de abril de 2026.
- [ ] Copia de los datos de usuario fuera del equipo y prueba de restauración
- [ ] Alertas en Uptime Kuma en Telegram
- [ ] Laboratorios de redes con Containerlab
- [ ] Diagrama de arquitectura en Visio

## Estructura del repositorio

```
.
├── README.md
├── docs/
│   ├── proxmox-base.md    # instalación y configuración del hipervisor
│   ├── vm-docker.md       # VM de contenedores, Docker y Portainer
│   └── troubleshooting/   # casos documentados + plantilla
└── services/              # un directorio por servicio: README y, si corresponde, compose.yaml
    ├── cloudflared/
    ├── homepage/
    ├── nginx-proxy-manager/
    ├── nextcloud/
    ├── pihole/
    ├── receptor-salud/
    ├── samba/
    ├── tailscale/
    └── uptime-kuma/
```

> Credenciales, tokens y archivos `.env` no se versionan. Cuando un compose use secretos, el servicio incluye un `.env.example` con los nombres de las variables, sin valores. En los servicios de código propio, el `.env.example` está en el repo de la aplicación.

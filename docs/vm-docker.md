# VM Docker

Máquina virtual dedicada a ejecutar contenedores. Aloja los servicios de aplicación del laboratorio (Pi-hole, Uptime Kuma, Nextcloud, Homepage, receptor de salud) y Portainer.

| | |
|---|---|
| **VM** | 100 — `VM-Docker` |
| **Sistema** | Debian 13 (*trixie*) |
| **IP** | `192.168.100.4/24` (estática) |
| **Recursos** | 2 vCPU · 8 GB RAM · disco de 50 GB |
| **Docker** | Docker Engine 29.3 · Docker Compose v5.1 |
| **Stacks** | `/opt/docker/<servicio>/docker-compose.yml` |

## Por qué una VM y no Docker en el host o en un LXC

- **No en el host:** el hipervisor queda limpio. Docker modifica reglas de red y requiere paquetes que no tienen que ver con Proxmox; separarlo evita interferencias y permite reinstalar Docker sin tocar el host.
- **No en un LXC:** dentro de una VM, Docker tiene su propio kernel y funciona sin ajustes. En un LXC comparte el kernel del host y puede chocar con sus restricciones, como pasó con Nginx Proxy Manager ([caso de overlay](troubleshooting/docker-overlay-en-lxc.md)).
- **Una sola unidad:** la VM se respalda, se restaura o se reemplaza completa, con todos sus contenedores y datos.

## Creación de la VM

Desde **Crear VM** en Proxmox, con una ISO de Debian guardada en `backup-hdd`:

| Pestaña | Parámetro | Valor | Motivo |
|---|---|---|---|
| SO | Tipo | Linux 6.x – 2.6 kernel (`l26`) | Le indica a Proxmox cómo optimizar la virtualización para un invitado Linux moderno |
| Sistema | BIOS / Máquina | SeaBIOS / i440fx | Valores simples y compatibles; Debian no necesita más |
| Sistema | Controlador SCSI | VirtIO SCSI single | Controlador paravirtualizado; permite un hilo de I/O por disco |
| Sistema | QEMU Agent | Activado | Proxmox puede consultar la IP de la VM y apagarla limpiamente |
| Disco | Almacenamiento / bus | `local-zfs` / SCSI | NVMe para que el sistema y los contenedores respondan rápido |
| Disco | Opciones | `discard`, `iothread`, `ssd` | `discard` permite que ZFS recupere el espacio que se borra dentro de la VM; `iothread` separa el I/O del disco; `ssd` le indica al invitado que es un disco sólido |
| CPU | Tipo / núcleos | `host` / 2 | `host` expone todas las funciones reales del procesador a la VM |
| Memoria | RAM | 8 GB | Margen para Nextcloud, MariaDB y el resto de los contenedores |
| Red | Puente | `vmbr0` (VirtIO) | La VM queda en la LAN como un equipo más |
| Opciones | Iniciar con el host | Sí | La VM arranca sola si se reinicia Proxmox |

Configuración resultante (`qm config 100`, extracto):

```
agent: 1
cores: 2
cpu: host
memory: 8192
net0: virtio=...,bridge=vmbr0,firewall=1
onboot: 1
ostype: l26
scsi0: local-zfs:vm-100-disk-0,discard=on,iothread=1,size=50G,ssd=1
scsihw: virtio-scsi-single
```

El disco se creó con 32 GB y luego se amplió a 50 GB. El instalador de Debian creó una partición de sistema de 47 GB y 2,6 GB de swap.

## Instalación del sistema

Debian 13 con la ISO *netinst*, instalación mínima con servidor SSH. Después de instalar se habilita el agente de QEMU:

```bash
apt install -y qemu-guest-agent
systemctl enable --now qemu-guest-agent
```

### Red

`/etc/network/interfaces`:

```
allow-hotplug ens18
iface ens18 inet static
    address 192.168.100.4/24
    gateway 192.168.100.1
```

La IP es fija porque esta VM aloja el DNS de la red (Pi-hole). Si su dirección cambiara, los clientes se quedarían sin resolución de nombres.

### Acceso SSH

El acceso de administración es con **llave**, a un usuario sin privilegios que usa `sudo`. Root no puede entrar por SSH y las contraseñas no sirven para autenticarse.

| | |
|---|---|
| **Usuario** | `<usuario>` (uid 1000), en el grupo `sudo` |
| **Autenticación** | Solo llave pública (ed25519, con passphrase) |
| **Root** | Sin acceso por SSH. Disponible con `sudo -i` o desde la consola de Proxmox |
| **Configuración** | `/etc/ssh/sshd_config.d/10-endurecimiento.conf` |

`/etc/ssh/sshd_config.d/10-endurecimiento.conf`:

```
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
X11Forwarding no
```

- **Un archivo aparte en lugar de editar `sshd_config`.** El cambio queda identificado, se revierte borrando un archivo y no choca con las actualizaciones del paquete.
- **Prevalece aunque `sshd_config` diga `yes`.** OpenSSH aplica el **primer** valor que lee de cada opción, y `sshd_config` incluye `sshd_config.d/*.conf` en su primera línea.
- **`X11Forwarding no`:** la VM no tiene entorno gráfico.
- **Sin `sudo` en la instalación:** Debian no lo instala si se define contraseña de root durante la instalación. Se agregó con `apt install sudo` y `usermod -aG sudo <usuario>`.
- **El usuario no está en el grupo `docker`.** Pertenecer a ese grupo equivale a ser root sin contraseña (se puede montar `/` en un contenedor); los comandos de Docker se ejecutan con `sudo`.

El mismo usuario tiene una segunda llave, restringida con `restrict`, `command=` y `from=`, que solo puede ejecutar el servidor MCP de solo lectura de [salud-pipeline](https://github.com/Yocq/salud-pipeline). Las opciones de `authorized_keys` se aplican a cada llave por separado, así que esa llave no da una shell aunque la de administración sí.

**Cómo se aplicó sin perder el acceso:**

1. Instalar `sudo`, agregar el usuario al grupo y comprobar que tiene contraseña (`passwd -S`).
2. Generar la llave en el PC (`ssh-keygen -t ed25519`) y agregar la pública a `~/.ssh/authorized_keys` del usuario.
3. Con la sesión de root **abierta**, probar desde otra terminal que la llave entra sin aceptar contraseñas:
   ```powershell
   ssh -i ~/.ssh/id_ed25519 -o IdentitiesOnly=yes -o PreferredAuthentications=publickey <usuario>@192.168.100.4 "echo ok"
   ```
4. Crear el archivo de configuración, validar y recargar. `reload` no corta las sesiones abiertas:
   ```bash
   sudo sshd -t && sudo systemctl reload ssh
   ```
5. Verificar la configuración efectiva y que root y las contraseñas quedan rechazados:
   ```bash
   sudo sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|x11forwarding) '
   ```
   ```powershell
   ssh -o PubkeyAuthentication=no root@192.168.100.4        # Permission denied (publickey)
   ssh -o PubkeyAuthentication=no <usuario>@192.168.100.4   # Permission denied (publickey)
   ```
6. Reiniciar Claude Desktop y comprobar que el MCP responde con una conexión nueva.

Si algo falla, la consola de la VM en Proxmox no depende de SSH. Para revertir: `sudo rm /etc/ssh/sshd_config.d/10-endurecimiento.conf && sudo systemctl reload ssh`.

### Actualizaciones automáticas

Las actualizaciones de Debian se aplican solas con `unattended-upgrades`:

```bash
sudo apt install -y unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades   # "Sí"
```

`dpkg-reconfigure` crea `/etc/apt/apt.conf.d/20auto-upgrades`, que activa dos tareas diarias:

```
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
```

Se usan los orígenes por defecto de `/etc/apt/apt.conf.d/50unattended-upgrades`:

| Origen | Se actualiza solo | Motivo |
|---|---|---|
| `trixie-security` | Sí | Parches de seguridad |
| `trixie` (versiones de mantenimiento 13.x) | Sí | Solo correcciones, nunca versiones mayores |
| `trixie-updates` | No | Correcciones urgentes que llegan igual con la siguiente versión 13.x |
| Repositorio de Docker | **No** | Una versión mayor de Docker puede romper los stacks; se actualiza a mano |

- **No reinicia la VM.** Un reinicio automático cortaría el DNS de la red. Si una actualización lo requiere, aparece `/var/run/reboot-required` (y la lista de paquetes en `reboot-required.pkgs`), y el reinicio se hace a mano.
- **Registro:** lo que se instaló queda en `/var/log/unattended-upgrades/`.

Para comprobar la configuración sin instalar nada:

```bash
sudo unattended-upgrades --dry-run --debug 2>&1 | head -30
```

La salida muestra las fuentes permitidas y marca el repositorio de Docker como *not allowed*.

**Actualización inicial (12-12-2026):** antes de activarlo había 112 paquetes pendientes. Se aplicaron con `apt upgrade`, la VM se reinició para cargar el kernel nuevo (`6.12.121`) y `apt autoremove` quitó el kernel anterior sin uso. Todos los contenedores volvieron solos después del reinicio.

## Instalación de Docker

Docker se instala desde el **repositorio oficial**, no desde los paquetes de Debian, para tener versiones actuales y las correcciones de seguridad apenas se publican.

### 1. Requisitos y clave del repositorio

```bash
apt update
apt install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
```

La clave permite que `apt` verifique que los paquetes vienen de Docker y no fueron alterados.

### 2. Repositorio

`/etc/apt/sources.list.d/docker.list`:

```
deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian trixie stable
```

### 3. Docker Engine y Compose

```bash
apt update
apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

El servicio queda habilitado al instalarse, así que Docker y los contenedores con política de reinicio arrancan junto con la VM. No se usa ningún `/etc/docker/daemon.json`: Docker corre con su configuración por defecto.

### 4. Verificación

```bash
docker version --format 'Docker {{.Server.Version}}'   # Docker 29.3.0
docker compose version                                  # v5.1.0
docker run --rm hello-world
```

## Organización de los servicios

Cada servicio es un stack de Docker Compose con su propio directorio:

```
/opt/docker/
├── homepage/       docker-compose.yml + config/
├── nextcloud/      docker-compose.yml
├── pihole/         docker-compose.yml + etc-pihole/ + etc-dnsmasq.d/
├── receptor-salud/ docker-compose.yml + Dockerfile + app/ + data/
└── uptime-kuma/    docker-compose.yml + uptime-kuma/
```

Junto al `docker-compose.yml` de cada servicio están sus datos persistentes, como volúmenes con rutas relativas. Así cada servicio se puede respaldar, mover o recrear sin afectar a los demás. Los datos de Nextcloud son la excepción: usan rutas absolutas en `/mnt/storage/appdata/`, que es una carpeta local de la VM, no el HDD del host.

Comandos de uso habitual, desde el directorio del servicio:

```bash
docker compose up -d        # crear o actualizar el stack
docker compose ps           # estado
docker compose logs -f      # registros
docker compose pull && docker compose up -d   # actualizar imágenes
```

### Redes

Cada stack tiene su propia red bridge (`<servicio>_default`), así que los contenedores de servicios distintos no se ven entre sí. Los puertos que necesitan acceso desde la LAN se publican en la IP de la VM:

| Puerto | Servicio |
|---|---|
| `53` TCP/UDP | Pi-hole (DNS) |
| `3000` | Homepage |
| `3001` | Uptime Kuma |
| `8081` | Pi-hole (web) |
| `8082` | Nextcloud |
| `8095` | [Receptor de salud](../services/receptor-salud/) (solo en `192.168.100.4`) |
| `9000` · `9443` | Portainer |

MariaDB (`3306`) no se publica: solo es accesible desde la red interna del stack de Nextcloud.

## Portainer

Interfaz web para administrar Docker: contenedores, imágenes, redes y volúmenes. Se instaló como apoyo visual al empezar con Docker. Hoy **no se usa** para administrar los servicios, que se gestionan con Compose desde la terminal.

A diferencia de los demás servicios, no tiene compose. Se lanzó con `docker run`. El comando equivalente, reconstruido a partir del contenedor (`docker inspect`), es:

```bash
docker run -d --name portainer --restart=always \
  -p 9000:9000 -p 9443:9443 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v portainer_data:/data \
  portainer/portainer-ce:latest
```

- **`docker.sock`:** el socket de la API de Docker. Es lo que le permite a Portainer administrar los contenedores.
- **`portainer_data`:** volumen con nombre, gestionado por Docker. Es el único del laboratorio; los demás servicios usan carpetas junto a su compose.
- **Puertos:** `9443` sirve la interfaz por HTTPS, con un certificado autofirmado propio, y `9000`, por HTTP sin cifrar.

En la LAN se accede como `portainer.yocolab` a través de Nginx Proxy Manager, que se conecta al puerto `9443`.

En el primer acceso, Portainer pide crear el usuario administrador. Si no se completa dentro de unos minutos, la pantalla se bloquea por seguridad y hay que reiniciar el contenedor (`docker restart portainer`).

## Respaldos

En la instalación se configuró un trabajo de respaldo diario de la VM en Proxmox (21:00, modo *snapshot*, compresión ZSTD, hacia `backup-hdd`). **Ese trabajo ya no existe.** El único respaldo de la VM es uno manual del 17 de abril de 2026.

Como los datos de Nextcloud y de todos los stacks están dentro del disco de la VM, un respaldo de la VM los incluye a todos. Hoy no hay ninguno reciente.

## Verificación general

```bash
ip -br addr show ens18                 # 192.168.100.4/24
systemctl is-active docker qemu-guest-agent
docker compose ls                      # los 5 stacks en running
docker ps --format 'table {{.Names}}\t{{.Status}}'
df -h /                                # espacio del disco de la VM
```

## Limitaciones

- **Sin respaldos:** no hay trabajo de respaldo programado, y el único respaldo es de abril de 2026.
- **Actualizaciones sin aviso:** `unattended-upgrades` no puede enviar correos porque la VM no tiene servidor de correo. Para saber qué se instaló o si hace falta reiniciar, hay que revisar `/var/log/unattended-upgrades/` y `/var/run/reboot-required`.
- **DNS de la propia VM:** `/etc/resolv.conf` no tiene ningún `nameserver` (lo genera `dhcpcd`, aunque la interfaz es estática). Sin servidores definidos, el sistema consulta a `127.0.0.1`, donde responde el Pi-hole publicado por la propia VM. Si Pi-hole se detiene, la VM pierde la resolución de nombres, incluida la necesaria para descargar imágenes de Docker.
- **Portainer:** expuesto en HTTP sin cifrar (`9000`), con control total de Docker a través del socket, y sin uso.
- **Imágenes `latest`:** todos los servicios usan la etiqueta `latest`. Una actualización puede traer una versión mayor incompatible sin aviso; en Nextcloud, eso puede impedir que arranque.
- **Firewall de Proxmox:** la interfaz tiene `firewall=1`, pero el firewall está desactivado a nivel de Datacenter ([guía de Proxmox](proxmox-base.md#limitaciones)).

## Pendiente

- [ ] Trabajo de respaldo programado de la VM, con retención.
- [x] Endurecer SSH: acceso con llave, `PermitRootLogin no` y sin contraseñas ([Acceso SSH](#acceso-ssh)).
- [x] Instalar `unattended-upgrades` para las actualizaciones de seguridad ([Actualizaciones automáticas](#actualizaciones-automáticas)).
- [ ] Avisar cuando se instalen actualizaciones o haga falta reiniciar (por ejemplo, junto con las alertas de Uptime Kuma por Telegram).
- [ ] Definir `dns-nameservers` en `/etc/network/interfaces`.
- [ ] Decidir sobre Portainer: quitarlo, o pasarlo a compose y publicar solo el puerto `9443`.
- [ ] Fijar las versiones de las imágenes, empezando por Nextcloud.

# Homepage responde "Host validation failed"

| | |
|---|---|
| **Componente** | Homepage en la VM Docker — [guía](../../services/homepage/README.md) |
| **Síntoma** | Al abrir `http://192.168.100.4:3000`, el panel no carga y muestra *Host validation failed* |
| **Solución aplicada** | Definir `HOMEPAGE_ALLOWED_HOSTS` y recrear el contenedor |
| **Estado** | Resuelto |

## Contexto

Homepage se desplegó con Docker Compose usando la imagen `latest`, publicado en el puerto `3000` de la VM Docker.

## Síntoma

El contenedor arranca sin errores, pero al abrir el panel por su IP aparece:

```
Host validation failed
```

## Causa

Desde la **versión 1.0**, Homepage solo responde a los nombres de host autorizados de forma explícita. Es una protección frente a ataques de **DNS rebinding**: un sitio malicioso puede hacer que un nombre de dominio bajo su control resuelva a una IP de la red local, y así lograr que el navegador de la víctima haga solicitudes a un servicio interno. Al exigir que el encabezado `Host` sea uno de los autorizados, Homepage rechaza esas solicitudes.

Con la imagen `latest`, la instalación tomó una versión que ya traía esta validación, y ninguno de los nombres de acceso estaba autorizado.

## Solución

### 1. Autorizar los nombres de host

En el `environment` del compose:

```yaml
environment:
  HOMEPAGE_ALLOWED_HOSTS: home.yocolab.dev,192.168.100.4:3000,localhost
```

Cuando el acceso usa un puerto distinto de 80 o 443, el valor tiene que incluirlo (`192.168.100.4:3000`).

### 2. Recrear el contenedor

Las variables de entorno se leen al **crear** el contenedor. Un `docker restart` reinicia el mismo contenedor con su configuración anterior, así que no aplica el cambio:

```bash
cd /opt/docker/homepage
docker compose down
docker compose up -d
```

`docker compose up -d` por sí solo también recrea el contenedor cuando detecta un cambio en el compose.

## Verificación

```bash
curl -sI http://192.168.100.4:3000 | head -1     # HTTP/1.1 200 OK
```

El panel carga con la configuración de ejemplo, tanto por IP como por `home.yocolab.dev`.

## Aprendizajes

- `restart` no es lo mismo que recrear: la configuración que viene del compose (variables, puertos, volúmenes) solo se aplica al crear el contenedor.
- Con `latest`, una instalación nueva puede traer comportamientos que las guías anteriores no mencionan. Ante un error nuevo, conviene revisar las notas de la versión instalada.
- Si un servicio necesita conocer los nombres con que se accede a él, cada proxy o dominio nuevo que se agregue también tiene que quedar autorizado.

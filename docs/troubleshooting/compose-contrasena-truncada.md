# Docker Compose trunca una contraseña que contiene `$`

| | |
|---|---|
| **Componente** | Stack de Nextcloud (Nextcloud + MariaDB) en la VM Docker — [guía](../../services/nextcloud/README.md) |
| **Síntoma** | Al levantar el stack, Compose advierte que una variable no está definida, aunque el archivo no usa variables |
| **Solución aplicada** | Escribir el `$` como `$$` en el compose |
| **Estado** | Causa identificada; ver [Pendiente](#pendiente) |

## Contexto

Las contraseñas de MariaDB se escribieron directamente en el `docker-compose.yml` de Nextcloud, en las variables `MYSQL_PASSWORD` de los servicios `db` y `app`. Una de ellas contenía el carácter `$`.

Para este caso se usa una contraseña de ejemplo: `Homelab$segura`.

## Síntoma

Al ejecutar `docker compose up -d`, el despliegue funciona: se crean los contenedores y Nextcloud se instala. Pero la salida incluye una advertencia:

```
WARN[0000] The "segura" variable is not set. Defaulting to a blank string.
```

Lo llamativo es que el compose no usa ninguna variable llamada `segura`.

## Diagnóstico

`docker compose config` muestra el archivo tal como lo ve Compose, ya interpolado, sin levantar nada:

```bash
docker compose config | grep MYSQL_PASSWORD
#   MYSQL_PASSWORD: Homelab
```

El valor efectivo no coincide con el escrito. Hay que usar este comando con cuidado, porque imprime las contraseñas en pantalla.

## Causa

Docker Compose hace **interpolación de variables**: antes de usar el archivo, reemplaza cada `$NOMBRE` o `${NOMBRE}` por el valor de esa variable de entorno (del sistema o de un `.env`). Esto ocurre en todo el archivo, también dentro de los valores entre comillas.

En `Homelab$segura`, Compose encuentra `$segura`, lo interpreta como una variable, no la encuentra y la reemplaza por una cadena vacía. **La contraseña efectiva queda como `Homelab`**, más corta y más débil que la que se escribió.

Nada falla, porque el reemplazo es el mismo en los dos servicios: MariaDB se crea con `Homelab` y Nextcloud se conecta con `Homelab`. Por eso el problema pasa inadvertido, salvo por la advertencia.

## Solución

### Escribir `$` literal

En un archivo de Compose, un `$` literal se escribe **`$$`**:

```yaml
MYSQL_PASSWORD: "Homelab$$segura"     # contraseña efectiva: Homelab$segura
```

### Alternativa: contraseñas en un `.env`

Mover las contraseñas a un archivo `.env` junto al compose, con permisos `600`, y referenciarlas:

```yaml
MYSQL_PASSWORD: ${MYSQL_PASSWORD}
```

Los valores de `.env` no vuelven a interpolarse, pero el archivo sigue sus propias reglas de comillas: para evitar sorpresas con caracteres especiales, el valor va entre comillas simples (`MYSQL_PASSWORD='Homelab$segura'`).

### Cambiar una contraseña que ya está en uso

Corregir el compose **no basta** si la base de datos ya existe. Las variables `MYSQL_*` de la imagen de MariaDB solo se usan al **crear** la base, en el primer arranque; después, la contraseña vive dentro de MariaDB, y Nextcloud la tiene guardada en su `config.php`. Para cambiarla hay que actualizar los tres lugares:

1. **MariaDB:**
   ```bash
   docker exec -it nextcloud-db mariadb -u root -p
   ```
   ```sql
   ALTER USER 'nextcloud'@'%' IDENTIFIED BY '<nueva-contraseña>';
   ```
2. **Nextcloud:** `dbpassword` en `/var/www/html/config/config.php`, dentro del contenedor `nextcloud-app`.
3. **El compose (o el `.env`):** el nuevo valor, escrito correctamente, para que una reinstalación use la misma contraseña.

Después, `docker compose up -d` y comprobar que Nextcloud sigue conectado a la base:

```bash
docker exec -u www-data nextcloud-app php occ status       # installed: true
```

## Resultado

Con `$$`, la advertencia desaparece y `docker compose config` muestra la contraseña completa.

## Pendiente

- Comprobar que la contraseña en uso por MariaDB y Nextcloud sea la completa y no la truncada; si no lo es, cambiarla en los tres lugares descritos arriba.
- Mover las contraseñas del compose a un `.env` con permisos restringidos (ver las [limitaciones de Nextcloud](../../services/nextcloud/README.md#limitaciones)).

## Aprendizajes

- Una advertencia en la salida de un despliegue que "funciona" puede esconder un problema real. Vale la pena leer cada `WARN`.
- En archivos que interpretan variables (Compose, shells, `.env`), los caracteres especiales en contraseñas se escapan o se entrecomillan según las reglas de cada formato.
- Cambiar una credencial no es solo editar un archivo: hay que encontrar todos los lugares donde vive (aquí, la base de datos, la aplicación y el compose).

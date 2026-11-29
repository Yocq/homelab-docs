# Nextcloud — almacenamiento externo (Samba)

Integración de Nextcloud con las carpetas compartidas por Samba. Así los mismos archivos son accesibles desde el Explorador de Windows (por SMB) y desde la web y los clientes de Nextcloud.

Parte de la [guía de Nextcloud](README.md). La configuración de Samba está en su [propia guía](../samba/README.md).

## Cómo funciona

Nextcloud no copia los archivos: los **monta**. La aplicación **External storage** se conecta por SMB al servidor Samba (`192.168.100.6`) y muestra una carpeta remota como si fuera una carpeta más del usuario.

```
Windows ──SMB──► Samba (.6) ◄──SMB── Nextcloud (.4) ◄── web, móvil, escritorio
                    │
          /mnt/storage/shared  (HDD)
```

Los archivos viven una sola vez, en el HDD. Lo que se modifica desde Windows aparece en Nextcloud, y al revés.

## Configuración

### 1. Habilitar la aplicación

**External storage support** (`files_external`) viene incluida en Nextcloud, pero deshabilitada. Se activa en **Aplicaciones → Apps deshabilitadas → External storage support**.

### 2. Agregar los montajes

En **Configuración de administración → Almacenamiento externo**, cada fila es un montaje:

| Campo | Valor |
|---|---|
| Nombre de la carpeta | Nombre con que aparece en Nextcloud |
| Almacenamiento externo | **SMB/CIFS** |
| Autenticación | **Inicio de sesión y contraseña** |
| Servidor | `192.168.100.6` |
| Compartir | `shared` (el recurso definido en `smb.conf`) |
| Subcarpeta remota | La carpeta privada del usuario dentro de `Shared` |
| Inicio de sesión / contraseña | Un usuario y su contraseña **de Samba** |
| Disponible para | Los usuarios de Nextcloud que ven el montaje |

## Montajes actuales

Salida de `occ files_external:list`, resumida:

| Carpeta en Nextcloud | Recurso SMB | Subcarpeta | Usuario de Samba | Disponible para |
|---|---|---|---|---|
| `/Carpeta Jonathan` | `shared` | `/jonathan` | `jonathan` | `<admin>`, `jonathan` |
| `/Carpeta usuario2` | `shared` | `/usuario2` | `usuario2` | `usuario2` |

Opciones de los dos montajes:

| Opción | Valor | Significado |
|---|---|---|
| `filesystem_check_changes` | `1` | Nextcloud revisa si hubo cambios en cada acceso directo a la carpeta. Es necesario porque los archivos también se modifican desde Windows, sin pasar por Nextcloud |
| `previews` | `1` | Genera miniaturas de imágenes y documentos |
| `enable_sharing` | `1` | Permite compartir archivos del montaje con enlaces o con otros usuarios |
| `encrypt` | `1` | Aplica al montaje el cifrado del lado del servidor de Nextcloud, solo si ese cifrado está activado en la instancia |
| `readonly` | *(no)* | El montaje permite escritura |

### Tres capas de control

El acceso a cada carpeta privada se controla en tres niveles, cada uno independiente:

1. **Nextcloud:** el campo *Disponible para* decide qué usuarios de Nextcloud ven el montaje.
2. **Samba:** `valid users` decide qué usuarios de Samba pueden conectarse al recurso `shared`.
3. **Sistema de archivos:** cada carpeta privada tiene permisos `700`, así que solo su propietario puede entrar.

Aunque un usuario de Nextcloud viera un montaje ajeno, Samba y el sistema de archivos seguirían aplicando los permisos del usuario con el que se autentica el montaje.

### Evolución

La primera prueba fue un solo montaje de todo el recurso `shared` (subcarpeta `/`), para confirmar que Nextcloud se comunicaba con Samba: mostraba las carpetas privadas y la carpeta común. Después se separó en montajes por usuario. Hubo además un montaje `/Carpeta Compartida` para la carpeta común, autenticado con **credenciales globales** (un usuario y contraseña definidos una vez y reutilizables entre montajes). Ese montaje ya no existe.

## Verificación

```bash
docker exec -u www-data nextcloud-app php occ files_external:list          # montajes y a quién aplican
docker exec -u www-data nextcloud-app php occ files_external:verify <ID>   # prueba la conexión de un montaje
```

En **Almacenamiento externo**, cada montaje correcto muestra un indicador verde. Desde Nextcloud, crear un archivo en la carpeta montada y comprobar que aparece en `\\192.168.100.6\Shared\<usuario>` desde Windows.

## Problemas conocidos

### La opción SMB/CIFS no aparecía en la lista

Al configurar el primer montaje, **SMB/CIFS** no se veía en la lista de tipos de almacenamiento. Esa opción depende del cliente SMB de PHP, así que la primera sospecha fue que faltaba en la imagen.

Para comprobarlo se entró al contenedor (`docker exec -it nextcloud-app bash`) y se intentó instalar `smbclient`, `libsmbclient-dev` y la extensión de PHP correspondiente. Las tres ya estaban instaladas: **la imagen oficial de Nextcloud incluye el soporte SMB**. SMB/CIFS es el último elemento de la lista, así que lo más probable es que estuviera más abajo y no se viera sin desplazarse.

Lo útil del caso: comprobar antes de instalar. Instalar paquetes dentro de un contenedor no es persistente (se pierde al recrearlo), y aquí además era innecesario.

## Limitaciones

- **La cuenta de administración ve la carpeta privada de Jonathan:** el montaje `/Carpeta Jonathan` está disponible también para `<admin>`. Eso reduce la separación entre la cuenta de administración y la de uso diario: si la de administración se viera comprometida, también tendría acceso a esos archivos.
- **Contraseñas de Samba guardadas en Nextcloud:** cada montaje guarda el usuario y la contraseña de Samba en la configuración de Nextcloud.
- **La carpeta común no está en Nextcloud:** desde que se quitó `/Carpeta Compartida`, solo es accesible por SMB.
- **Cambios desde Windows detectados al acceder:** Nextcloud no recibe avisos de Samba; descubre los cambios cuando alguien abre la carpeta. Con muchos archivos, abrir una carpeta puede tardar más.
- **Sin respaldo:** los archivos están en el HDD, sin copia fuera de él ([guía de Samba](../samba/README.md#limitaciones)).

## Pendiente

- [ ] Decidir si la cuenta de administración debe ver `/Carpeta Jonathan`.
- [ ] Decidir si la carpeta común vuelve a montarse en Nextcloud.

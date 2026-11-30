# Windows rechaza la conexión SMB después de un cambio en Samba

| | |
|---|---|
| **Componente** | Samba (CT 103) y cliente Windows — [guía](../../services/samba/README.md) |
| **Síntoma** | Después de modificar `smb.conf`, Windows deja de conectar a `\\192.168.100.6` aunque el servidor funciona |
| **Solución aplicada** | Cerrar las sesiones SMB abiertas en Windows; en el caso extremo, redefinir la contraseña de Samba |
| **Estado** | Resuelto |

## Contexto

Samba ya funcionaba desde Windows con el usuario `jonathan`. Al conectarse aparecía una tercera carpeta, `jonathan`, creada por la sección `[homes]` que Debian incluye por defecto. Esa sección se deshabilitó en `smb.conf` y se reinició `smbd`.

## Síntoma

Después del cambio, Windows rechazaba la conexión al servidor, aunque Samba estaba operativo y el usuario y la contraseña no habían cambiado.

## Diagnóstico

Desde Windows (PowerShell o CMD):

```powershell
net view \\192.168.100.6     # Acceso denegado
net use                      # muestra una sesión abierta con el servidor (IPC$)
```

`net view` confirmó el acceso denegado, y `net use` mostró que Windows mantenía una sesión abierta con el servidor desde antes del cambio.

## Causa

**El problema estaba en el cliente, no en el servidor.** Windows reutiliza la sesión SMB abierta con un servidor (la conexión `IPC$`) junto con las credenciales en caché. Mientras esa sesión exista, no vuelve a pedir usuario y contraseña, así que no se entera de los cambios que hubo en el servidor y sigue usando una sesión que ya no es válida.

## Solución

### 1. Cerrar las sesiones abiertas

```powershell
net use * /delete
```

Cierra todas las conexiones de red activas y obliga a Windows a autenticarse de nuevo en el próximo acceso. Después, en el contenedor:

```bash
systemctl restart smbd
```

### 2. Si sigue fallando: redefinir la contraseña de Samba

En un caso más raro, el acceso sigue fallando con el usuario y la contraseña correctos porque la contraseña en la base de Samba quedó desincronizada. Samba guarda sus contraseñas aparte de las del sistema (`/etc/shadow`), así que se redefine solo en Samba (puede ser la misma):

```bash
smbpasswd -a jonathan    # vuelve a definir la contraseña en la base de Samba
smbpasswd -e jonathan    # asegura que la cuenta esté habilitada
systemctl restart smbd
```

Si el error persiste después de esto, el siguiente lugar a revisar es la configuración de Samba (`testparm -s`).

## Resultado

Al reconectar desde Windows aparecieron solo `Shared` y `Media`, lo que confirmó además que `[homes]` había quedado deshabilitado.

## Aprendizajes

- Ante un fallo después de un cambio en el servidor, conviene descartar también el estado del cliente: sesiones abiertas, credenciales y caché.
- `net use` y `net view` son las herramientas de diagnóstico SMB del lado de Windows.
- Las credenciales de Samba son independientes de las del sistema: un usuario puede existir en Linux y no tener una contraseña válida en Samba, o al revés.

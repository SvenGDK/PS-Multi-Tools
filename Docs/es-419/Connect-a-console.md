<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Conectar una consola

La computadora y la consola tienen que estar en la misma red. Escribe una vez la dirección IP de la consola en **Configuración > Direcciones de las consolas**. Todas las herramientas la usan.

En la consola encuentras la dirección aquí:

| Consola | Menú |
| --- | --- |
| PS3 | Ajustes > Ajustes de red > Ajustes y lista de estado de conexión |
| PS4 | Configuración > Red > Ver estado de conexión |
| PS5 | Configuración > Red > Estado de conexión > Ver estado de conexión |

Asigna a la consola una dirección fija en tu router. De lo contrario, la dirección puede cambiar después de un reinicio.

[Buscar consolas](Tools-for-all-consoles.md#buscar-consolas) busca en la red y completa la dirección por ti.

## Servicios en la consola

Una consola solo responde si tiene un servicio en ejecución. Estos servicios forman parte de un custom firmware o de payloads.

### PS3

| Servicio | Puerto | Proporcionado por |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Interfaz web | 80 | webMAN MOD |

### PS4

| Servicio | Puerto | Proporcionado por |
| --- | --- | --- |
| Receptor de payloads | 9090 | GoldHEN (BinLoader Server). Termina después de cada payload y hay que volver a activarlo |
| Receptor de payloads | 9020, 9021 | Hosts de exploits, cargador de ELF |
| FTP | 2121 | GoldHEN |
| Instalador de paquetes | 12800 | Remote Package Installer |

### PS5

| Servicio | Puerto | Proporcionado por |
| --- | --- | --- |
| Cargador de ELF | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Registro del kernel | 3232, 9081 | klogsrv, etaHEN |
| Instalador de paquetes | 9090, 12800 | etaHEN |
| Instalador de paquetes | 12800 | Receptor de pkg-sender |
| Instalador de paquetes | 9040 | ezRemote |
| Interfaz web | 8080 | websrv |
| Shell | 2323 | shsrv |
| Administrador de payloads | 8084 | Payload Manager |

La herramienta **Verificación de puertos** de la página de PS5 muestra cuáles de ellos responden.

## Orden en la PS5

1. Inicia el exploit para tu firmware. La pestaña **Guías** contiene los enlaces.
2. Envía un cargador de ELF o etaHEN si el exploit no inicia ninguno.
3. Envía `ftpsrv` o etaHEN antes de usar una herramienta que necesite FTP.
4. Abre la herramienta en PS Multi Tools.

Los payloads están en la pestaña **Descargas**. La herramienta **Enviar payloads** los envía.

## Servicios en la computadora

Algunas funciones van en sentido contrario y es la consola la que se conecta a la computadora:

| Función | Puerto en la computadora |
| --- | --- |
| Servidor de red para la PS3 (ps3netsrv) | 38008 |
| Enviar PKG | 19397, y 19398 para el envío a través de GoldHEN. El primero se puede cambiar en la página de la herramienta |

El firewall tiene que permitir estas conexiones. Windows pregunta la primera vez que se inicia el servicio: elige las redes privadas. En Linux, permite el puerto, por ejemplo, con `sudo ufw allow 38008/tcp`.

## La consola no responde

1. Verifica que el servicio esté en ejecución. Después de reiniciar la consola, hay que volver a iniciarlo.
2. Verifica la dirección IP en la consola. Es posible que haya cambiado.
3. Abre **Verificación de puertos** para la PS5 o la interfaz web de webMAN MOD para la PS3.
4. El modo de reposo desactiva los servicios de red.
5. En macOS, permite PS Multi Tools en Configuración del Sistema > Privacidad y seguridad > Red local. En iPhone y iPad, permítelo en Configuración > Privacidad y seguridad > Red local.
6. Una VPN en la computadora, el teléfono o la tablet puede ocultar la red doméstica. Desactívala para hacer una prueba.

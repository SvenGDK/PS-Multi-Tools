<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Descargas

La pestaña **Descargas** de una consola muestra homebrew, payloads, exploits, firmware y programas para computadora.

| Columna | Significado |
| --- | --- |
| Nombre | Nombre, autor y una nota breve |
| Categoría | También disponible como botones de filtro |
| Versión y origen | GitHub, Sony, RetroArch o Servidor espejo |
| Tamaño | Tamaño de la versión conocida |
| Flecha | Abre la página del proyecto |

**Descargar** inicia la descarga de inmediato. El progreso aparece en la página **Actividad**. Cuando termina de descargarse un archivo comprimido, el mensaje ofrece extraerlo.

## Qué versión se descarga

- **GitHub**: el programa busca la versión más reciente que contiene el archivo. Si no se puede conectar a GitHub, descarga la versión que figura en la lista.
- **Sony**: “Software del sistema más reciente” lee la lista de actualizaciones que usa la propia consola y descarga el archivo de Sony.
- **Servidor espejo**: el firmware antiguo y los archivos sin página oficial vienen del servidor del autor.

Las descargas continúan tras una interrupción si el servidor lo permite. Los archivos de GitHub se verifican con su valor SHA-256.

## Firmware

Los archivos de firmware tienen el mismo nombre en todos los servidores. El programa los guarda con su versión, por ejemplo, `PS4UPDATE 9.00 recovery.PUP`. Cambia el nombre del archivo antes de copiarlo en una unidad USB:

| Consola | Carpeta de la unidad | Nombre de archivo |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Si instalas un firmware más reciente, es posible que ya no puedas ejecutar homebrew. Antes de actualizar, verifica qué firmware admite tu exploit.

## Servidor propio

Si tienes un servidor espejo propio con las mismas carpetas, escribe su dirección en la configuración, en **Descargas**.

<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# Configuración

Los cambios se aplican y se guardan de inmediato.

## Apariencia y sistema

| Opción | Efecto |
| --- | --- |
| Idioma | 18 idiomas. “Idioma del sistema” usa el de tu computadora. El cambio se aplica de inmediato y las tareas en curso continúan |
| Tema | Medianoche, Grafito, Azul profundo o Claro |
| Usar el tema claro cuando el sistema esté en modo claro | Sigue el modo claro y oscuro del sistema |
| Abrir los archivos .pkg con PS Multi Tools | Un doble clic en un paquete muestra su contenido. Solo en Windows y Linux, para el usuario actual |

## Direcciones de las consolas

Todas las herramientas que se conectan a una consola usan estas direcciones. La dirección IP se muestra en la configuración de red de la consola.

| Campo | Valor predeterminado |
| --- | --- |
| Puerto FTP | 21 para la PS3, 2121 para PS4 y PS5 |
| Puerto de payloads | 9090 para la PS4, 9021 para la PS5 |
| Usuario y contraseña de FTP | `anonymous` |

En [Conectar una consola](Connect-a-console.md) encuentras los servicios que necesita la consola.

## Descargas

| Opción | Efecto |
| --- | --- |
| Carpeta de descargas | Dónde se guardan los archivos. “Restablecer” vuelve a la carpeta Descargas del sistema |
| Servidor de descargas | Dirección propia del servidor para firmware antiguo y archivos sin página oficial. Déjala vacía para usar el servidor de la compilación |
| Buscar versiones nuevas de PS Multi Tools al iniciar | Muestra un mensaje cuando hay una versión nueva. No se instala nada sin tu confirmación |

## Bibliotecas

| Opción | Efecto |
| --- | --- |
| Reproducir la música del juego seleccionado | Inicia la música del juego cuando seleccionas un elemento |
| Descargar de internet las carátulas que falten | Las carátulas vienen del [repositorio de carátulas](https://github.com/SvenGDK/PSMT-Covers) y se guardan en la caché |
| Volumen | Para la música de los juegos y los archivos de sonido |
| Cargar íconos, cargar imágenes de fondo | Desactiva estas opciones si una biblioteca de PS5 está en una unidad o conexión lenta. Hay un par para los backups de esta computadora y otro para los de la consola |
| Verificar qué archivos contiene un backup | Marca los backups de PS5 a los que les faltan archivos |
| Carpetas que se leen a la vez | Un número mayor es más rápido en un SSD y más lento en un disco duro |
| Buscar en usb2 a usb7, ext0, ext1 | Lugares de la consola en los que la biblioteca busca backups |

## Espacio de almacenamiento

“Eliminar archivos temporales” elimina las carátulas y otros datos que el programa puede volver a descargar. “Abrir carpeta de configuración” abre la carpeta con `settings.json` y los registros.

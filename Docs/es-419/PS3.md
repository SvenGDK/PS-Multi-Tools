<!-- This guide comes from Translations/Guides/es-419.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Biblioteca

Agrega una carpeta con backups. La biblioteca encuentra:

- imágenes de disco (`.iso`), también divididas (`.iso.0`, `.iso.1`)
- carpetas de juegos con `PS3_GAME`
- paquetes (`.pkg`)
- backups de PS1, PS2 y PSP en las carpetas `PSXISO`, `PS2ISO` y `PSPISO`

Los detalles muestran el ID, la versión, el firmware necesario y si una imagen está cifrada.

### Backups en la consola

**Cargar desde la consola** lee los backups de la PS3: del disco duro, de las unidades USB y de todas las carpetas de red que usa webMAN MOD. La PS3 tiene que estar encendida y con webMAN MOD en ejecución. Escribe antes su dirección en la página **Consola**.

Si hay backups de ambos lugares, aparecen los filtros **Esta computadora** y **En la consola**.

### Acciones

| Backup | Acciones |
| --- | --- |
| Imagen o carpeta de esta computadora | Jugar con RPCS3, crear o extraer una ISO, parchear, dividir, descifrar, copiar a la PS3 |
| Paquete | Extraer, mostrar los detalles, copiar a la PS3 |
| Backup en la consola | Montar y jugar, montar, iniciar, instalar, copiar a esta computadora |

Para RPCS3, las imágenes ISO se montan como unidad, porque RPCS3 lee carpetas de juegos. RPCS3 necesita el firmware de PS3, que solo tienes que elegir una vez.

## Herramientas

### Herramientas ISO de PS3

| Tarea | Qué hace | Qué eliges |
| --- | --- | --- |
| Crear | Crea una imagen a partir de la carpeta de un juego | La carpeta que contiene `PS3_GAME` |
| Extraer | Guarda todos los archivos de una imagen en una carpeta | El archivo ISO |
| Parchear | Reduce la versión del firmware que pide el juego | El archivo ISO y el firmware mínimo |
| Dividir | Divide una imagen en partes para unidades FAT32 | El archivo ISO |
| Unir | Vuelve a unir las partes | La parte que termina en `.iso.0` o `.66600` |
| Descifrar | Descifra una imagen de disco | El archivo ISO cifrado y su clave de disco |

#### Descifrar una imagen

1. Elige **Descifrar** y el archivo ISO cifrado.
2. PS Multi Tools busca la clave de disco en los archivos `.dkey` y `.key` que están junto a la imagen y en la lista `Tools/dkeydb.html`, si existe. Si encuentra una clave, completa el campo.
3. Si no se encuentra ninguna clave, escribe los 32 caracteres o elige el archivo de la clave.
4. Presiona **Descifrar**. El archivo original se conserva y la imagen nueva recibe otro nombre.

El programa prueba la clave antes de escribir la imagen. Si los archivos del juego siguen siendo ilegibles, avisa que la clave es incorrecta y no escribe nada.

### Extractor de paquetes de PS3 y PSP

Extrae todos los archivos de un paquete, también de los paquetes de homebrew. Los archivos de los juegos de la tienda siguen cifrados con su licencia (EDAT, SDAT).

### Compartir con la PS3

Inicia `ps3netsrv` para que puedas jugar en la PS3 los backups de esta computadora a través de la red.

1. Elige una carpeta. La PS3 busca backups en sus subcarpetas `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` y `PSPISO`. **Crear las subcarpetas** agrega las que faltan.
2. Presiona **Empezar a compartir**. Windows pregunta una vez si el programa puede usar la red. Permítelo para redes privadas.
3. Abre la configuración de webMAN MOD en la PS3, activa un servidor de red (de net0 a net4) y escribe la dirección y el puerto que muestra la página.
4. Haz que webMAN MOD busque juegos. Los backups aparecen en el XMB.

Si los backups están en varias unidades, usa **Listas de carpetas para ps3netsrv** y comparte las listas en lugar de una sola carpeta. En una Mac con procesador Intel solo se puede compartir una carpeta, porque para ella solo hay un `ps3netsrv` más antiguo.

### webMAN MOD

Envía comandos a la PS3: iniciar, expulsar y desmontar discos, grabar video, buscar juegos, abrir una página web, instalar paquetes y temas, mostrar temperaturas, reiniciar y apagar. La pestaña **Interfaz web** muestra las páginas de webMAN MOD dentro del programa.

Con **Descargar un paquete**, la propia PS3 descarga un paquete de una dirección. webMAN MOD corta las direcciones en el signo `&`, así que esas direcciones no funcionan.

### Herramientas de CoreOS

Trabaja con el CoreOS de un firmware de PS3: descifrar, desempaquetar, empaquetar y cifrar. Los archivos de firmware modificados pueden dejar inservible una consola. Después de cifrar, PS Multi Tools vuelve a descifrar el paquete nuevo y lo compara. Si un paquete está dañado, lo elimina y muestra un mensaje.

### Más herramientas

- **Desempaquetador de firmware de PS3** desempaqueta `PS3UPDAT.PUP` con todos los archivos empaquetados que contiene.
- La página **Archivos de recursos de PS3 y PSP** separa archivos RCO en XML, imágenes y sonidos, y los vuelve a crear.
- **Corrector de TAR** corrige los datos de propietario de los archivos TAR para el actualizador de la PS3.
- **Lector de SELF** muestra el encabezado de los programas firmados.
- **Editor de PARAM.SFO**, **Información del paquete** y **Explorador FTP**: consulta [Herramientas para todas las consolas](Tools-for-all-consoles.md).

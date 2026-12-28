<img src="docs/icon.png" alt="" width="96" align="right">

# Dársena

Gestiona tus contenedores de [Colima](https://github.com/abiosoft/colima) desde una ventana nativa de macOS. Dársena agrupa los servicios por proyecto de Docker Compose y muestra sus métricas, registros, puertos y montajes. El núcleo está escrito en Rust y la interfaz en SwiftUI y AppKit.

## Inicio rápido

Necesitas una Mac con Apple Silicon, macOS 27, Xcode con el SDK de macOS 27 y Rust con soporte para la edición 2024. Si ya usas Colima con el perfil `default` y Docker, puedes pasar directamente a compilar.

Para preparar el entorno de contenedores con Homebrew, ejecuta estos comandos.

```sh
brew install colima docker
colima start --runtime docker
```

Para compilar la aplicación desde el código fuente, usa una cuenta con SSH configurado en GitHub o descarga el ZIP del repositorio.

```sh
git clone git@github.com:eliaquin/darsena.git
cd darsena
./scripts/build.sh
open build/Dársena.app
```

## Uso

Abre **Dársena.app**. Puedes guardarla en Aplicaciones. Selecciona un contenedor a la izquierda. El resumen muestra la CPU, la memoria, los datos recibidos y enviados, los puertos publicados y el identificador. Los botones superiores abren Terminal, reinician o detienen el servicio. El menú de encendido inferior controla la máquina virtual completa.

En **Registros**, desactiva **Seguir** para examinar la muestra sin que cambie. Las horas de los registros están en UTC. El filtro y el botón de copia operan sobre las últimas 250 líneas descargadas. Los registros pueden contener información privada. Revisa el texto antes de compartirlo.

Las páginas **Imágenes** y **Volúmenes** muestran referencias de todos los contenedores, incluidos los detenidos. **Limpiar** ofrece una selección manual de imágenes sin etiqueta o volúmenes sin referencias. La selección inicial está vacía. Eliminar un volumen puede borrar datos útiles aunque ningún contenedor lo use.

La ventana se puede cerrar sin apagar Colima. Usa el barco de la barra de menús para volver a abrirla. **Visualización → Apariencia** permite elegir el tema automático, claro u oscuro.

| Atajo | Acción |
| --- | --- |
| ⌘1, ⌘2, ⌘3 | Contenedores, imágenes, volúmenes |
| ⌘F | Buscar en la sección |
| ⌘R | Actualizar |
| ⌘L | Ver registros |
| ⇧⌘T | Abrir una sesión de shell |
| ⌘Q | Salir de Dársena |

## Requisitos y alcance

Esta compilación usa macOS 27 en Apple Silicon, Homebrew en `/opt/homebrew`, Colima con Docker y una API de Docker compatible con v1.47. Usa `~/.colima/default/docker.sock` incluso si el contexto actual de la terminal apunta a otro motor. El acceso al socket permite administrar los recursos de esa máquina virtual.

Terminal necesita el contexto Docker `colima`, una imagen con `/bin/sh` y autorización de macOS para controlar Terminal. Si no se obtiene autorización, Dársena copia el comando. Los puertos se presentan como conexiones locales. Abrir en el navegador solo sirve para servicios HTTP o HTTPS.

Las muestras de actividad se toman aproximadamente cada tres segundos con la ventana visible. La primera cifra de CPU requiere dos muestras. Un núcleo ocupado equivale al 100 %. La memoria excluye la caché inactiva de archivos y difiere del consumo de la máquina virtual en macOS. El historial de hasta dos minutos se mantiene en memoria. El panel de la barra de menús pide datos al abrirse. La aplicación no instala servicios ni activa el inicio automático de Colima.

## Detalles de compilación

Se necesitan Rust con edición 2024, Cargo y Xcode con el SDK de macOS 27. El script enlaza la biblioteca estática de Rust con SwiftUI, AppKit y Charts. Firma el paquete localmente con una firma ad hoc. Para distribución externa se necesitarían firma de desarrollador y notarización.

## Comprobar el proyecto

```sh
cargo test --locked
cargo clippy --all-targets --locked -- -D warnings
cargo test --locked live_read -- --ignored
```

La prueba opcional `cargo test --locked disposable -- --ignored` crea, reinicia y elimina un contenedor y un volumen temporales. Requiere `alpine:3.22` local para linux/amd64 y emulación habilitada. No descarga imágenes.

## Estructura

- `src/engine.rs` implementa el transporte HTTP sobre socket Unix y la lectura de registros.
- `src/lib.rs` gestiona los recursos, las métricas, las operaciones y la interfaz C.
- `Mac/Model.swift` contiene los modelos y coordina las actualizaciones.
- `Mac/App.swift` y `Mac/Detail.swift` contienen la ventana, la barra de menús y las vistas.
- `scripts/icon.swift` dibuja el icono. Para regenerarlo, ejecuta los comandos siguientes desde la raíz.

```sh
mkdir -p build
xcrun swift scripts/icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o Mac/AppIcon.icns
```

## Contribuir

Las propuestas y correcciones son bienvenidas. Para informar de un problema, incluye las versiones de macOS, Colima y Docker y los pasos para reproducirlo. Elimina datos privados de capturas y registros antes de compartirlos.

## Licencia

Dársena se distribuye bajo la [licencia MIT](LICENSE).

# Pet Home Boarding — Sistema de alojamiento para mascotas

Materia: Base de Datos 1 | Periodo: [2026-1] | Estado: Completado

Aplicación de escritorio para gestionar el alojamiento y cuidado de mascotas. Integra una interfaz gráfica desarrollada en Java Swing con una base de datos PostgreSQL y dispone de paneles para usuarios, cuidadores y administradores.

## Equipo de trabajo

- [Alejandra Iturralde](https://github.com/AlejandraIturralde)
- [Nathaly Ycaza](https://github.com/NathalyYcaza)
- [Juan Araujo](https://github.com/Juan04A)
- [Jerissel Sanchez](https://github.com/jerisselsanchez)
## Capturas / Demo

Pendiente: agregar capturas de la pantalla principal y de los paneles de usuario, cuidador y administrador en `docs/screenshots/`.

La aplicación se ejecuta localmente como programa de escritorio.

## Funcionalidad

El código incluye las siguientes funcionalidades, pendientes de documentar con sus pruebas y enlaces a commits:

- Registro, inicio de sesión y recuperación de contraseña.
- Gestión de mascotas y su información de cuidado.
- Consulta de alojamientos y gestión de reservas.
- Registro de alimentación, medicación y accesorios por reserva.
- Gestión de transporte asociado a las reservas.
- Registro y seguimiento de pagos.
- Registro de reseñas y contactos de emergencia.
- Panel del cuidador para administrar alojamientos.
- Panel de administración con reportes generales y mensuales.
- Generación de reportes en PDF.

## Tecnologías

- Java.
- Java Swing y AWT para la interfaz gráfica.
- PostgreSQL para la base de datos.
- JDBC y controlador PostgreSQL 42.7.13.
- IntelliJ IDEA como entorno de desarrollo.
- Git y GitHub para control de versiones.

## Ejecución

### Requisitos

- JDK configurado en el entorno de desarrollo. La configuración local revisada utiliza OpenJDK 26.
- PostgreSQL instalado y en ejecución.
- IntelliJ IDEA u otro entorno compatible con Java.
- Controlador JDBC `postgresql-42.7.13.jar`.
- Script o respaldo de la base de datos con las tablas y funciones utilizadas por la aplicación.

### Pasos

1. Clonar el repositorio:

   ```bash
   git clone https://github.com/AlejandraIturralde/proyecto_base_1.git
   cd proyecto_base_1
   ```

2. Abrir la carpeta del proyecto en IntelliJ IDEA.

3. Configurar el JDK y marcar `src` como carpeta de código fuente.

4. Agregar `postgresql-42.7.13.jar` como dependencia del módulo. Si existe una referencia a una ruta de otra computadora, reemplazarla por la ubicación local del archivo.

5. Restaurar o ejecutar el script de la base de datos PostgreSQL.

6. Configurar la URL, el usuario y la contraseña de conexión en:

   ```text
   src/conexion/ConexionBD.java
   ```

7. Ejecutar la clase principal:

   ```text
   src/principal/Main.java
   ```

### Restauración de la base de datos

El respaldo SQL incluye las tablas, funciones, triggers y datos necesarios para la aplicación.

**Requisito:** PostgreSQL 18, con las herramientas `createdb` y `psql` disponibles en CMD.

1. Desde la carpeta del repositorio, crear una base de datos vacía:

   ```cmd
   createdb -U postgres hotel_mascotas
   ```

2. Restaurar el respaldo:

   ```cmd
   psql -U postgres -d hotel_mascotas -v ON_ERROR_STOP=1 -f "database\hotel_mascotas.sql"
   ```

3. En `src/conexion/ConexionBD.java`, configurar la conexión:

   ```text
   URL: jdbc:postgresql://localhost:5432/hotel_mascotas
   Usuario: tu usuario de PostgreSQL
   Contraseña: tu contraseña de PostgreSQL
   ```

4. Ejecutar `src/principal/Main.java`.


## Estructura del proyecto

```text
src/
├── conexion/     # Conexión con PostgreSQL
├── dao/          # Acceso a datos y servicio de correo
├── imagenes/     # Recursos gráficos de alojamientos
├── modelo/       # Clases del modelo
├── principal/    # Punto de entrada de la aplicación
├── sesion/       # Gestión de la sesión
└── vista/        # Pantallas y generación de PDF
```

## Reflexión y Aprendizajes

- **Habilidades desarrolladas:** Aprendí a conectar una aplicación Java con PostgreSQL mediante JDBC y a realizar operaciones de consulta, registro y actualización desde una interfaz gráfica. También reforcé el diseño de tablas y las relaciones entre entidades.

- **Qué funcionó bien:** Organizar la información en tablas relacionadas permitió gestionar usuarios, mascotas, alojamientos y reservas. Las funciones y los triggers ayudaron a aplicar reglas y validar la información en la base de datos.

- **Qué se podría mejorar:** Mejoraría la separación entre la interfaz gráfica y las consultas SQL para facilitar el mantenimiento. También incorporaría pruebas y datos ficticios iniciales para comprobar el funcionamiento del sistema en otra computadora.

- **Conceptos clave aplicados de la materia:** Apliqué el modelo relacional, claves primarias y foráneas, restricciones de integridad y consultas SQL. Utilicé funciones, triggers y transacciones para gestionar operaciones relacionadas con las reservas y los pagos.

- **Aprendizaje sobre respaldos:** Aprendí a diferenciar un respaldo completo de uno que contiene únicamente la estructura y a preparar una versión sin registros personales para compartir el proyecto.

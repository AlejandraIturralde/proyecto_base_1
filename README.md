# Pet Home Boarding — Sistema de alojamiento para mascotas

Materia: [Nombre exacto de la materia] | Periodo: [YYYY-N] | Estado: [Completado / En desarrollo]

Aplicación de escritorio para gestionar el alojamiento y cuidado de mascotas. Integra una interfaz gráfica desarrollada en Java Swing con una base de datos PostgreSQL y dispone de paneles para usuarios, cuidadores y administradores.

## Equipo de trabajo

- [Alejandra Iturralde](https://github.com/AlejandraIturralde)
- [Agregar los demás integrantes, si corresponde]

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

**Pendiente de documentación:** incorporar el script o respaldo de la base de datos y detallar su restauración. No se encontró un archivo SQL en la carpeta local revisada. Crear una base vacía no es suficiente, porque el sistema utiliza tablas y funciones SQL específicas.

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

## Métricas de Progreso

| Indicador | Valor |
|---|---|
| Commits totales | [Consultar en GitHub] |
| Issues / PRs fusionados | [Completar] |
| Cobertura de pruebas | No medida |
| Última actualización | [YYYY-MM-DD] |

## Reflexión y Aprendizajes

- **Habilidades desarrolladas:** [Explicar qué aprendiste al integrar Java Swing, JDBC y PostgreSQL].
- **Qué funcionó bien:** [Describir una decisión o funcionalidad que dio buenos resultados].
- **Qué se podría mejorar:** [Describir una dificultad real y cómo la resolverías].
- **Conceptos clave aplicados de la materia:** [Relacionar el proyecto con los temas estudiados].

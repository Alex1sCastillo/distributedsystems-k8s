# Informe de implementación y pruebas del sistema distribuido

## 1. Introducción

El proyecto consiste en la implementación de un sistema distribuido de tres capas mediante Docker Compose. La arquitectura utiliza balanceadores de carga, mecanismos de alta disponibilidad, nodos replicados de aplicación y bases de datos distribuidas para mejorar la continuidad del servicio y permitir la distribución de solicitudes.

La implementación se realizó en Docker Desktop sobre macOS. Además de configurar los servicios, se ejecutaron pruebas para comprobar el balanceo de solicitudes, la replicación de datos y la recuperación ante fallos.

## 2. Arquitectura implementada

El sistema se compone de los siguientes elementos:

### 2.1. Capa de presentación

- Tres nodos web: `web1`, `web2` y `web3`.
- Balanceadores HAProxy principal y de respaldo.
- Keepalived para administrar una dirección IP virtual y permitir el cambio de balanceador ante fallos.
- Un servicio de entrada, `presentation-entry`, que publica el puerto 80 del equipo anfitrión y dirige el tráfico hacia la dirección virtual.

### 2.2. Capa de aplicación

- Tres instancias de la aplicación: `app1`, `app2` y `app3`.
- Balanceadores HAProxy principal y de respaldo.
- Keepalived para la administración de la dirección IP virtual de esta capa.
- Una API desarrollada con Node.js que se comunica con MariaDB Galera, MongoDB y Redis.

La API dispone de endpoints para consultar el estado de los servicios, obtener productos, consultar productos más económicos, administrar la caché y consultar o registrar reseñas de productos.

### 2.3. Capa de datos

- **MariaDB Galera:** tres nodos, `galera1`, `galera2` y `galera3`, configurados para mantener la replicación de los datos.
- **MongoDB:** tres nodos, `mongo1`, `mongo2` y `mongo3`, configurados como un conjunto de réplicas denominado `rs0`.
- **Redis:** servicio utilizado para almacenar resultados en caché y reducir consultas repetidas a la base de datos.

También se utilizan servicios de inicialización para preparar MongoDB y los datos del catálogo.

### 2.4. Monitoreo

Nagios permite supervisar el estado de los hosts y servicios configurados. Su interfaz web se publica en el puerto 8088 del equipo anfitrión.

## 3. Herramientas y tecnologías

- Docker Desktop y Docker Compose.
- HAProxy para el balanceo de carga.
- Keepalived para la administración de direcciones IP virtuales y la conmutación por fallos.
- Nginx para los nodos web.
- Node.js para la aplicación y API.
- MariaDB Galera para la replicación de datos relacionales.
- MongoDB Replica Set para la replicación de documentos.
- Redis para el almacenamiento en caché.
- Nagios para el monitoreo de los servicios.

## 4. Pruebas realizadas

### 4.1. Validación de la configuración

Se ejecutó `docker compose config --quiet` para comprobar que la configuración de Docker Compose fuera válida.

**Resultado:** la configuración se validó sin errores.

### 4.2. Balanceo de carga de la capa web

Se realizaron múltiples solicitudes al servicio publicado en `http://localhost`. Las respuestas mostraron la distribución de solicitudes entre `web1`, `web2` y `web3`.

**Resultado:** se confirmó la distribución de solicitudes entre los tres nodos web.

### 4.3. Recuperación ante fallos de nodos web

Se detuvo temporalmente `web2` y se realizaron nuevas solicitudes. Tras una respuesta transitoria sin conexión, las solicitudes posteriores fueron atendidas por los nodos disponibles. Después se inició nuevamente `web2`.

**Resultado:** los nodos restantes continuaron atendiendo solicitudes y, tras recuperar el servicio, los tres nodos volvieron a participar en el balanceo.

### 4.4. Balanceo de la capa de aplicación

Se realizaron solicitudes a través del balanceador de la aplicación y se verificó el encabezado `x-request-trace`, que permite identificar los componentes que atendieron cada petición.

**Resultado:** se comprobó la distribución de solicitudes entre `app1`, `app2` y `app3`.

### 4.5. Recuperación ante fallos de la aplicación

Se detuvo temporalmente `app2`. Después de una respuesta inicial transitoria con error, los nodos restantes continuaron atendiendo solicitudes. Una vez iniciado nuevamente `app2`, se verificó que los tres nodos participaran otra vez en el balanceo.

**Resultado:** la aplicación mantuvo la atención de solicitudes mediante los nodos disponibles y recuperó la distribución entre las tres instancias.

### 4.6. Alta disponibilidad de la capa de presentación

Se detuvo el balanceador principal de presentación y se verificó que el balanceador de respaldo asumiera la dirección IP virtual. Posteriormente, se reinició el servicio Keepalived del principal para recuperar la asignación original.

**Resultado:** se comprobó la conmutación hacia el balanceador de respaldo y la recuperación del principal. Las solicitudes realizadas a través de `http://localhost` continuaron obteniendo respuestas HTTP 200 durante las pruebas posteriores.

### 4.7. Alta disponibilidad de la capa de aplicación

Se detuvo el balanceador principal de aplicación y se comprobó que el respaldo asumiera la dirección IP virtual. Después de reiniciar Keepalived en el principal, se recuperó la asignación original.

**Resultado:** se verificó la conmutación por fallos entre los balanceadores de la capa de aplicación.

**Observación:** en las pruebas de ambas capas fue necesario reiniciar el servicio Keepalived del principal después de ciertas operaciones de parada y arranque para recuperar la asignación esperada de la IP virtual.

### 4.8. Replicación de MariaDB Galera

Se insertó un registro de prueba en la tabla `galera_replica_test.checks` del nodo `galera1`. Se comprobó su presencia en `galera2` y `galera3`.

También se verificaron los estados de sincronización de los nodos. Posteriormente, se detuvo temporalmente `galera3` y se comprobó que los dos nodos restantes mantuvieran el clúster operativo. Después de iniciar nuevamente el tercer nodo, se verificó la recuperación del clúster de tres integrantes.

**Resultado:** se comprobó la replicación del registro, el mantenimiento del clúster con dos nodos disponibles y la recuperación del tercer nodo.

### 4.9. Replicación de MongoDB

Se configuró el conjunto de réplicas `rs0` con los nodos `mongo1`, `mongo2` y `mongo3`. Se insertó un documento de prueba en la colección `replica_test.checks` y se comprobó su lectura desde un nodo secundario.

También se detuvo temporalmente `mongo2` para comprobar la elección de otro nodo como primario. Después de reiniciarlo y esperar su recuperación, se verificó nuevamente el estado del conjunto de réplicas.

**Resultado:** se comprobó la replicación de documentos, la elección de un nuevo primario y la recuperación de los tres nodos como un primario y dos secundarios.

### 4.10. Caché con Redis

Se limpió la clave de caché utilizada para consultar los productos más económicos. La primera solicitud consultó los datos en Galera y almacenó el resultado en Redis. La segunda solicitud obtuvo el resultado directamente desde la caché.

**Resultado:** se verificó el funcionamiento de la caché mediante una primera consulta con fallo de caché (*cache miss*) y una segunda consulta con acierto (*cache hit*).

### 4.11. Monitoreo con Nagios

Se accedió a la interfaz web mediante `http://localhost:8088` y se revisaron los hosts y servicios configurados.

También se validó la configuración de Nagios, que reportó 17 hosts y 17 servicios configurados, sin errores de configuración.

**Resultado:** la interfaz mostró los hosts y servicios en estado correcto durante la revisión.

## 5. Resultados generales

Las pruebas realizadas permitieron verificar los siguientes aspectos:

- Distribución de solicitudes entre los tres nodos web.
- Distribución de solicitudes entre las tres instancias de aplicación.
- Conmutación por fallos entre los balanceadores de las dos capas.
- Replicación y recuperación de los nodos de MariaDB Galera.
- Replicación, elección de primario y recuperación de los nodos de MongoDB.
- Almacenamiento y reutilización de resultados mediante Redis.
- Supervisión de hosts y servicios mediante Nagios.

En conjunto, las pruebas confirmaron el funcionamiento de los principales componentes del sistema distribuido en el entorno local de Docker Compose.

## 6. Limitaciones y consideraciones

La implementación se ejecuta en un solo equipo anfitrión. Por lo tanto, la distribución de servicios en contenedores no equivale a disponer de varios servidores físicos independientes.

Además, la publicación del puerto 80 en el equipo anfitrión depende de `presentation-entry`. Aunque Keepalived administra una IP virtual entre los balanceadores dentro de la red de Docker, esta configuración local no traslada automáticamente la publicación del puerto del anfitrión al balanceador de respaldo. En consecuencia, la conmutación de la IP virtual y la disponibilidad de la entrada publicada en el anfitrión son aspectos distintos.

También se observó que, después de determinadas operaciones de parada y arranque de los balanceadores principales, fue necesario reiniciar Keepalived para recuperar la asignación esperada de la IP virtual.

Las pruebas de acceso desde otro equipo de la red local y la validación integral desde un segundo dispositivo quedan pendientes de realizar al finalizar las comprobaciones locales.

## 7. Conclusión

Se implementó un sistema distribuido de tres capas mediante Docker Compose, integrando balanceo de carga, mecanismos de alta disponibilidad, replicación de bases de datos, caché y monitoreo.

Las pruebas realizadas demostraron el funcionamiento de los nodos web y de aplicación, la replicación de MariaDB Galera y MongoDB, el uso de Redis y la supervisión mediante Nagios. Asimismo, se comprobó la conmutación de los balanceadores y se documentaron las consideraciones relacionadas con el entorno de un solo anfitrión.

Como siguiente etapa, se debe completar la validación desde otro equipo de la red local y conservar evidencias de las pruebas para respaldar los resultados del proyecto.

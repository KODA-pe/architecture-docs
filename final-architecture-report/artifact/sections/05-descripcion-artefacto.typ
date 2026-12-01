= DESCRIPCIÓN DEL ARTEFACTO

#pad(left: 1.4em)[
  La arquitectura definitiva de *OMS - OmVital Management System* adopta un estilo híbrido de *Monolito Modular con Clean Architecture (Puertos y Adaptadores)* en *Java 21 LTS / Spring Boot 3*, respaldado por una *única base de datos PostgreSQL particionada en esquemas lógicos* (`personal`, `pagos`, `reportes`, `clinico`) y una interfaz *SPA Web* desacoplada por *HTTPS / REST + JWT*. Todo el sistema se despliega mediante *Docker Compose* en un *VPS único autoalojado*, operando las tres sedes físicas de Arequipa (*Cercado/Principal*, *Hunter* y *Cerro Colorado*) sin *brokers* externos ni pasarelas de pago online.
]

== Decisiones Arquitectónicas Vigentes (ADR)

#pad(left: 1.4em)[
  Las decisiones estructurales que gobiernan los diagramas siguientes se resumen en la Tabla 1.

  #figure(
    table(
      columns: (13%, 29%, 58%),
      table.header(
        [*Código*],
        [*Decisión Adoptada*],
        [*Justificación Técnica y de Negocio*],
      ),
      [ADR-0001], [Monolito Modular + Clean Architecture], [Reemplaza microservicios/Kubernetes por un único artefacto Java 21 / Spring Boot 3 en monorepo con fronteras modulares estrictas.],
      [ADR-0002], [PostgreSQL Único con Esquemas Lógicos], [Unifica la persistencia en 4 esquemas (`personal`, `pagos`, `reportes`, `clinico`), habilitando ACID y backups centralizados (`pg_dump`).],
      [ADR-0003], [Multi-Sede por Columna (`sede_id`)], [Descarta *multi-tenancy* por BD/esquema; permite rotación de terapeutas, continuidad de pacientes y consolidado gerencial inmediato.],
      [ADR-0004], [Comunicación Híbrida In-Process], [Elimina RabbitMQ/Outbox: usa llamadas directas `@Transactional` para consistencia inmediata y `ApplicationEventPublisher` para efectos `@Async`.],
      [ADR-0005], [Registro Manual sin Pasarela Online], [El 100% de cobros es presencial en mostrador (Efectivo, Yape/Plin, Transferencia); evita comisiones bancarias y alcance PCI-DSS.],
    ),
    caption: [Resumen de decisiones arquitectónicas vigentes (ADR-0001 a ADR-0005).],
  )
]

== Vistas Generales del Sistema (C4 Niveles 1, 2 y Despliegue)

#pad(left: 1.4em)[
  === Diagrama C4 Nivel 1: Contexto del Sistema

  Muestra al sistema unificado como una sola unidad lógica, delimitando formalmente su frontera perimetral (*System Boundary*) que integra en una misma plataforma el núcleo administrativo y el módulo clínico unificado (`ADR-0001`, sin pasarela online externa por `ADR-0005`). Modela a sus tres perfiles de usuario principales (`ACT-0001` Gerente General / Administrador, `ACT-0002` Recepcionista / Cajera y Personal Clínico Asistencial) y sus únicas dos integraciones externas reales: el hardware biométrico *ZKTeco Sensefp M1b* (`DVC-0030`) instalado por sede física y el equipo local del usuario para exportación de archivos contables desde el navegador cliente.

  #figure(
    image("../assets/diagrams/sys-01-c4-c1-contexto.svg", width: 96%),
    caption: [Diagrama C4 Nivel 1 (Contexto) — Sistema Integral Clínico y Administrativo OmVital.],
  )

  === Diagrama C4 Nivel 2: Contenedores de Todo el Sistema

  Detalla los contenedores ejecutables de la arquitectura unificada. El frontend se resuelve mediante una *SPA Web desacoplada* operada bajo *HTTPS / REST + JWT*. El backend se consolida en un único *Monolito Modular ejecutable en Java 21 LTS / Spring Boot 3*, empleando *Virtual Threads (Project Loom)* para absorber concurrencia ligera en ráfagas de I/O. Los cuatro módulos internos (`personal`, `pagos`, `reportes`, `clinico`) colaboran en memoria (*In-Process*) mediante llamadas directas `@Transactional` para transacciones atómicas inmediatas y `ApplicationEventPublisher` para notificaciones `@Async`. La persistencia reside en un único motor *PostgreSQL 16* particionado en cuatro esquemas lógicos dedicados, gestionados con migraciones versionadas (*Flyway*), garantizando aislamiento de datos e integridad ACID nativa.

  #figure(
    image("../assets/diagrams/sys-02-c4-c2-contenedores.svg", width: 100%),
    caption: [Diagrama C4 Nivel 2 (Contenedores) — Arquitectura Unificada del Sistema Completo.],
  )

  === Diagrama de Despliegue C4: Todo el Sistema

  Representa la topología de despliegue físico entre las tres sedes de Arequipa (*Principal/Cercado*, *Hunter* y *Cerro Colorado*) y el servidor central. En cada sede, las terminales web y el lector biométrico *ZKTeco Sensefp M1b* operan sobre red local, incorporando un buffer de persistencia offline de hasta 100,000 marcas (`RNF-0012`) ante caídas de enlace WAN. La infraestructura central corre en un *servidor VPS Linux (Ubuntu 22.04 LTS)* orquestado mediante *Docker Engine / Docker Compose* con tres contenedores independientes (`reverse-proxy` con *Nginx* sobre TLS 1.3 / HTTPS, `clinical-monolith` en Java 21 / Spring Boot 3 y `postgres-db` en PostgreSQL 16), complementado con respaldos diarios automatizados fuera de sitio mediante `pg_dump`.

  #figure(
    image("../assets/diagrams/sys-03-c4-despliegue.svg", width: 95%),
    caption: [Diagrama de Despliegue C4 — Topología en Sedes Físicas y VPS Autoalojado.],
  )
]

== Módulo de Pagos (`services/payments`)

#pad(left: 1.4em)[
  Gestiona la caja diaria (`EDU-0001`), venta de paquetes y cuotas (`EDU-0002`), comisiones a promotores/traumatólogos (`EDU-0005`) y gastos fijos mensuales (`EDU-0021`). El backend calcula internamente el 18% de IGV, el descuento de S/ 25 por evaluación en el día, valida el abono inicial mínimo de S/ 50, separa deuda (`installment`) de cobro efectivo (`installment_payment`) y aplica exclusivamente borrado lógico (`ANNULLED`).

  #figure(
    table(
      columns: (24%, 22%, 54%),
      table.header(
        [*Subdominio (EDU)*],
        [*Actor Autorizado*],
        [*Reglas Críticas y Tablas Afectadas (`schema: pagos`)*],
      ),
      [Caja Diaria (`EDU-0001`)], [`ACT-0001`, `ACT-0002`], [Ingresos/egresos en `cash_transaction` con `sede_id`; cierre diario separando `CASH` (Efectivo) y `YAPE`.],
      [Paquetes y Cuotas (`EDU-0002`)], [`ACT-0002`], [Consentimiento firmado obligatorio, +18% IGV, -S/ 25 mismo día, abono inicial $gt.eq$ S/ 50; deuda al vuelo y habilitación en `clinico`.],
      [Comisiones (`EDU-0005`)], [`ACT-0001`, `ACT-0002`], [Promotor (S/ 25 diario) o Traumatólogo (mensual) en `commission_record`; salida en caja al pagar y exportación `.xlsx`.],
      [Gastos Fijos (`EDU-0021`)], [`ACT-0001` (Exclusivo)], [Alquileres, sueldos, honorarios y servicios en `fixed_expense`; impacta `cash_transaction` solo al desembolsar.],
    ),
    caption: [Subdominios, control de acceso y reglas críticas del Módulo de Pagos.],
  )

  #figure(
    image("../assets/diagrams/mod-pagos-01-c3-componentes.svg", width: 100%),
    caption: [Diagrama C4 Nivel 3 (Componentes) — Módulo de Pagos bajo Clean Architecture.],
  )

  #figure(
    image("../assets/diagrams/mod-pagos-02-erd.svg", width: 100%),
    caption: [Diagrama ERD Simplificado (`schema: pagos` v02) — Separación entre deuda (`installment`) y cobro real (`installment_payment` / `cash_transaction`).],
  )

  #figure(
    image("../assets/diagrams/mod-pagos-03-secuencia.svg", width: 100%),
    caption: [Diagrama de Secuencia Esencial (Pagos) — Venta con abono inicial, cobro de cuota v02 y habilitación clínica in-process.],
  )
]

== Módulo de Reportes (`services/report`)

#pad(left: 1.4em)[
  Provee consolidados contables mensuales inmutables (`EDU-0007`) y gráficos de picos de producción (`EDU-0022`), con acceso exclusivo para el Gerente General (`ACT-0001`). Opera bajo aislamiento estricto de lectura (*Read-Only*) sobre `pagos` y `clinico`, escribiendo únicamente inserciones inmutables (`INSERT-only`) en `reportes.monthly_stats` y calculando consultas personalizadas de forma efímera en memoria RAM.

  #figure(
    image("../assets/diagrams/mod-reportes-01-c3-componentes.svg", width: 100%),
    caption: [Diagrama C4 Nivel 3 (Componentes) — Módulo de Reportes bajo Clean Architecture.],
  )

  #figure(
    image("../assets/diagrams/mod-reportes-02-erd.svg", width: 96%),
    caption: [Diagrama ERD Simplificado (`schema: reportes`) — Tabla consolidada `monthly_stats` y fuentes transversales Read-Only.],
  )

  #figure(
    image("../assets/diagrams/mod-reportes-03-secuencia.svg", width: 100%),
    caption: [Diagrama de Secuencia Esencial (Reportes) — Consolidación mensual inmutable y análisis estadístico en RAM.],
  )
]

== Módulo de Personal (`services/personal`)

#pad(left: 1.4em)[
  Administra el talento humano asistencial y administrativo del Policlínico OmVital (*Aguilar Salud E.I.R.L.*), gobernando el ciclo de vida laboral, control multi-sede, acreditación profesional médica, programación semanal de turnos, control biométrico de asistencia con tolerancia a fallos de red (`RNF-0012`) y gestión de incidencias con bloqueo inmediato de agenda clínica. Toda su persistencia opera de forma aislada sobre el esquema lógico `personal` en PostgreSQL 16 (`ADR-0002`).

  #figure(
    table(
      columns: (22%, 18%, 60%),
      table.header(
        [*Subdominio (EDU)*],
        [*Actor Autorizado*],
        [*Reglas Críticas y Tablas Afectadas (`schema: personal`)*],
      ),
      [Expediente y Especialidades (`EDU-0018`, `EDU-0004`)], [`ACT-0001` (Admin)], [Alta y legajo en `employee`. Agregado Raíz con máquina de estados finita determinista (`REGISTRADO` $arrow.r$ `ACTIVO` $arrow.r$ `CON_LICENCIA` / `SUSPENDIDO` $arrow.r$ `CESADO`); prohibición estricta de borrado físico (`DELETE`) por trazabilidad legal sanitaria. El perfil clínico `Physiotherapist` valida colegiatura CTMP, límite de fatiga de 16 pacientes/día y terapias invasivas en `specialization` y `employee_specialization`.],
      [Control Multi-Sede (`EDU-0009`)], [`ACT-0001`], [Sedes físicas en `branch` discriminadas por `branch_id` / `sede_id` (*Cercado*, *Hunter*, *Cerro Colorado*); asignación contractual base manteniendo capacidad de rotación operativa entre locales.],
      [Turnos Rotativos (`EDU-0017`)], [`ACT-0001`], [Programación en `shift_assignment` validando incompatibilidad horaria inter-sede en el mismo día y margen mínimo obligatorio de 45 minutos para traslado físico entre sedes.],
      [Biometría y Resiliencia (`EDU-0003`, `RNF-0012`)], [`ZKTeco Sensefp`, `ACT-0002` (Recepción)], [Captura de huella por reloj *ZKTeco Sensefp M1b* (`DVC-0030`) con buffer local de hasta 100,000 marcas ante cortes de internet. Sincronización en lote (`POST /attendance/sync-batch`) idempotente en `attendance`; tolerancia de 10 min (alerta a personal fijo vs bolsa de horas compensable en fines de semana para internos/practicantes).],
      [Incidencias, Licencias y Vacaciones (`EDU-0019`)], [`ACT-0001`], [Registro unificado en `exception`. Su aprobación ejecuta una llamada síncrona directa *in-process* (`blockTherapistAvailability()`) dentro de `@Transactional` hacia el módulo `clinico` para *bloquear de inmediato la agenda de citas* del fisioterapeuta.],
      [Seguridad RBAC (`EDU-0008`)], [`ACT-0001`, `ACT-0002`], [Gestión de perfiles en `role` con columna `permissions` (`JSON`/`JSONB`, máscara de privilegios sobre los 10 módulos hospitalarios); emisión de claims de rol y sede base en tokens criptográficos JWT (`RNF-0003`).],
    ),
    caption: [Subdominios, control de acceso y reglas críticas del Módulo de Personal.],
  )

  === Dominio Rico, Agregado Raíz y Subtipo Clínico (DDD)

  El diseño del núcleo de dominio rechaza expresamente el antipatrón de modelo anémico, formalizando reglas de negocio ejecutables:
  - *Agregado Raíz `Employee`:* Encapsula la máquina de estados laboral determinista (`activate()`, `requestLeave()`, `suspend()` y `terminate()`). Conforme al marco legal sanitario peruano y auditorías médicas, *queda prohibido el borrado físico (`DELETE`) de colaboradores*; la baja lógica a `CESADO` inhabilita credenciales de acceso y bloquea turnos, preservando intacto el historial asistencial.
  - *Subtipo Asistencial `Physiotherapist`:* Especializa al colaborador clínico incorporando su número de colegiatura ante el Colegio de Tecnólogos Médicos del Perú (`licenseNumber: CTMP`), el límite inquebrantable de fatiga clínica (máximo 16 pacientes diarios) y `canPerformInvasiveTherapy()` para verificar certificaciones vigentes antes de habilitar punción seca y neuromodulación ecoguiada.
  - *Acreditaciones Médicas y Value Objects:* Modela *composición fuerte* para certificaciones adjuntas al legajo (`certificate_file_url`) frente a *agregación débil* para el catálogo institucional `Specialization`, junto a Value Objects inmutables (`Dni`, `ContactInfo` y `RolePermissions`).
  - *Trazabilidad con el ERD Simplificado (Figura 11):* La vista relacional consolida las *8 tablas nucleares* de `schema: personal` (`branch`, `role`, `specialization`, `employee`, `employee_specialization`, `shift_assignment`, `attendance` y `exception`), mapeando el estado laboral y el perfil asistencial sobre `employee` y sus acreditaciones en `specialization`/`employee_specialization`, mientras las licencias, permisos y vacaciones se gestionan de forma unificada en `exception`.

  === Clean Architecture y Puertos de Salida (DIP)

  En estricto cumplimiento del principio de inversión de dependencias (*Dependency Inversion Principle*), el núcleo de dominio de Personal permanece aislado de frameworks web y detalles de persistencia (Figura 10):
  - *Adaptadores Primarios (Presentación):* Filtros de seguridad `JwtAuthSecurityFilter` y `BiometricTokenGuard`, junto a los controladores `Staff & BranchCtrl`, `ShiftController`, `ExceptionController` y `Attendance & BioCtrl`.
  - *Casos de Uso (Aplicación):* Orquestación modular mediante `StaffManagementUC`, `ShiftSchedulingUC`, `ExceptionPolicyUC` y `AttendanceIngestionUC`.
  - *Puertos de Salida (Output Ports):* Interfaces puras de dominio `StaffRepositoryPort`, `ClinicalAgendaSyncPort`, `OfflineBufferSyncPort` y `DomainEventPublisher`.
  - *Adaptadores Secundarios (Infraestructura):* `JpaPersonalAdapter` (Spring Data JPA sobre `schema: personal`), `InProcessClinicalAgendaAdp` (invocación síncrona directa en memoria hacia el módulo `clinico`), `OfflineBufferSyncAdapter` (resiliencia en lote `RNF-0012`) y `SpringEventAdapter` (publicación `@Async` de alertas hacia Reportes/Admin).

  === Concurrencia, No-Saturación y Resiliencia Offline (`RNF-0012`)

  Atendiendo el requerimiento de modelado de concurrencia y prevención de saturación del sistema:
  - *Punto de Concurrencia Crítica:* Aunque la operación clínica diaria presenta baja concurrencia (< 100 usuarios totales), las marcaciones de ingreso del personal ocurren en ráfagas simultáneas concentradas entre las 7:45 AM y 8:15 AM en las tres sedes físicas de Arequipa.
  - *Mitigación de Saturación y Buffer Local:* Cada reloj biométrico *ZKTeco Sensefp M1b* (`DVC-0030`) resuelve el emparejamiento 1:N localmente en $lt.eq 1.5 "s"$. Ante caídas de enlace WAN en sedes periféricas, el dispositivo o la terminal de sede retiene los eventos en memoria flash/SQLite (capacidad de hasta 100,000 registros). Al restablecerse la conectividad, `OfflineBufferSyncAdapter` procesa el lote (`POST /attendance/sync-batch`) de forma idempotente mediante clave natural compuesta `(employee_id, clock_in, branch_id)`.
  - *Concurrencia Ligera en Backend:* Java 21 LTS atiende cada petición mediante *Virtual Threads (Project Loom)* sobre un pool *HikariCP*, evitando bloqueo de hilos del sistema operativo durante las ráfagas matutinas y cumpliendo la meta de latencia (`RNF-0006` $lt.eq 1.5 "s"$).

  #figure(
    image("../assets/diagrams/mod-personal-01-c3-componentes.svg", width: 100%),
    caption: [Diagrama C4 Nivel 3 (Componentes) — Módulo de Personal bajo Clean Architecture.],
  )

  #figure(
    image("../assets/diagrams/mod-personal-02-erd.svg", width: 100%),
    caption: [Diagrama ERD Simplificado (`schema: personal`) — Maestro de sedes (`branch`), roles, turnos, asistencias y excepciones.],
  )

  #figure(
    image("../assets/diagrams/mod-personal-03-secuencia.svg", width: 100%),
    caption: [Diagrama de Secuencia Esencial (Personal) — Marcación biométrica con buffer offline y aprobación de incidencia con bloqueo clínico.],
  )
]

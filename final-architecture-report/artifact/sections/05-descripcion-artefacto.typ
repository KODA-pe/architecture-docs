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

  Muestra al sistema unificado dentro de su frontera perimetral (*System Boundary*), integrando los módulos administrativos y el módulo clínico unificado (`ADR-0001`, sin pasarela online por `ADR-0005`). Modela sus tres perfiles de usuario (`ACT-0001` Gerente General, `ACT-0002` Cajera/Recepcionista y Personal Clínico) y sus únicas dos integraciones externas reales: el reloj biométrico *ZKTeco Sensefp M1b* (`DVC-0030`) por sede y la exportación local de archivos en el navegador del usuario.

  #figure(
    image("../assets/diagrams/sys-01-c4-c1-contexto.svg", width: 96%),
    caption: [Diagrama C4 Nivel 1 (Contexto) — Sistema Integral Clínico y Administrativo OmVital.],
  )

  === Diagrama C4 Nivel 2: Contenedores de Todo el Sistema

  Detalla los contenedores ejecutables: una *SPA Web* sobre *HTTPS / REST + JWT*, un *Monolito Modular* en *Java 21 LTS / Spring Boot 3* (con *Virtual Threads* para ráfagas ligeras de I/O) cuyos cuatro módulos (`personal`, `pagos`, `reportes`, `clinico`) colaboran *in-process* (`@Transactional` y `ApplicationEventPublisher` `@Async`), y un único *PostgreSQL 16* con cuatro esquemas lógicos gestionados mediante *Flyway*.

  #figure(
    image("../assets/diagrams/sys-02-c4-c2-contenedores.svg", width: 100%),
    caption: [Diagrama C4 Nivel 2 (Contenedores) — Arquitectura Unificada del Sistema Completo.],
  )

  === Diagrama de Despliegue C4: Todo el Sistema

  Representa la topología entre las tres sedes de Arequipa (*Principal/Cercado*, *Hunter* y *Cerro Colorado*) —con navegador SPA y lector ZKTeco con buffer offline de 100,000 marcas (`RNF-0012`)— y el *VPS Linux (Ubuntu 22.04 LTS)* con *Docker Compose* en tres contenedores (`reverse-proxy` con *Nginx* TLS 1.3, `clinical-monolith` y `postgres-db`) más respaldos diarios `pg_dump`.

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
  Administra sedes (`EDU-0009`), seguridad RBAC/JWT (`EDU-0008`), fichas y acreditaciones de fisioterapeutas (`EDU-0004`, `EDU-0018`), turnos rotativos no solapados (`EDU-0017`), marcación biométrica con contingencia offline (`EDU-0003`, `RNF-0012`) e incidencias con bloqueo inmediato de agenda clínica (`EDU-0019`), operando de forma aislada sobre `schema: personal` en PostgreSQL 16 (`ADR-0002`).

  #figure(
    table(
      columns: (23%, 19%, 58%),
      table.header(
        [*Subdominio (EDU)*],
        [*Actor Autorizado*],
        [*Reglas Críticas y Tablas Afectadas (`schema: personal`)*],
      ),
      [Legajo y Especialidades (`EDU-0018`, `EDU-0004`)], [`ACT-0001`], [Ciclo de vida en `employee` (`REGISTRADO` $arrow.r$ `ACTIVO` $arrow.r$ `CON_LICENCIA`/`SUSPENDIDO` $arrow.r$ `CESADO`, sin `DELETE` físico); CTMP, tope 16 pac/día y terapias invasivas en `specialization` / `employee_specialization`.],
      [Sedes y Seguridad (`EDU-0009`, `EDU-0008`)], [`ACT-0001`, `ACT-0002`], [Sedes en `branch` (`branch_id`/`sede_id`) y perfiles en `role` con `permissions` (`JSON`/`JSONB` sobre 10 módulos) proyectados en claims JWT (`RNF-0003`).],
      [Turnos Rotativos (`EDU-0017`)], [`ACT-0001`], [Asignaciones en `shift_assignment` sin solapamiento inter-sede y margen mínimo de 45 min para traslado físico entre locales.],
      [Biometría Offline (`EDU-0003`, `RNF-0012`)], [`ZKTeco M1b`, `ACT-0002`], [Huella 1:N ($lt.eq 1.5 "s"$) con buffer local de 100,000 marcas y `POST /attendance/sync-batch` idempotente en `attendance`; tolerancia 10 min (alerta fijo vs. bolsa de horas internos).],
      [Incidencias y Vacaciones (`EDU-0019`)], [`ACT-0001`], [Licencias, permisos y vacaciones en `exception`; al aprobar, llamada síncrona *in-process* `blockTherapistAvailability()` hacia `clinico` en `@Transactional`.],
    ),
    caption: [Subdominios, control de acceso y reglas críticas del Módulo de Personal.],
  )

  La Figura 10 aplica *Clean Architecture / DIP* aislando el dominio puro (`Employee`, `Branch`, `Role`, `Specialization`, `ShiftAssignment`, `Attendance`, `Exception`). Los adaptadores primarios (`JwtAuthSecurityFilter`, `BiometricTokenGuard`, `Staff & BranchCtrl`, `ShiftController`, `ExceptionController` y `Attendance & BioCtrl`) delegan en cuatro casos de uso (`StaffManagementUC`, `ShiftSchedulingUC`, `ExceptionPolicyUC`, `AttendanceIngestionUC`), conectados por puertos puros (`StaffRepositoryPort`, `ClinicalAgendaSyncPort`, `OfflineBufferSyncPort`, `DomainEventPublisher`) a sus adaptadores secundarios (`JpaPersonalAdapter`, `InProcessClinicalAgendaAdp`, `OfflineBufferSyncAdapter` y `SpringEventAdapter`).

  #figure(
    image("../assets/diagrams/mod-personal-01-c3-componentes.svg", width: 100%),
    caption: [Diagrama C4 Nivel 3 (Componentes) — Módulo de Personal bajo Clean Architecture.],
  )

  La Figura 11 consolida las 8 tablas nucleares de `schema: personal`. El dominio rico de `Employee` (máquina de estados y baja lógica `CESADO` sin borrado físico por auditoría sanitaria) y el perfil asistencial `Physiotherapist` (colegiatura CTMP, tope de 16 pacientes/día y acreditaciones en `certificate_file_url`) se persisten sobre `employee` y `specialization`/`employee_specialization`, mientras que licencias, permisos y vacaciones se unifican en `exception`.

  #figure(
    image("../assets/diagrams/mod-personal-02-erd.svg", width: 100%),
    caption: [Diagrama ERD Simplificado (`schema: personal`) — Maestro de sedes (`branch`), roles, turnos, asistencias y excepciones.],
  )

  La Figura 12 detalla los dos flujos críticos del módulo: en el *Flujo 1*, el reloj *ZKTeco Sensefp M1b* (`DVC-0030`) absorbe las ráfagas matutinas (7:45–8:15 AM) y cortes WAN mediante buffer local de 100,000 marcas, sincronizando lotes idempotentes por `(employee_id, clock_in, branch_id)` sobre *Virtual Threads* (`RNF-0006` $lt.eq 1.5 "s"$); en el *Flujo 2*, la aprobación en `exception` invoca síncronamente `blockTherapistAvailability()` sobre `clinico` dentro de la misma transacción ACID.

  #figure(
    image("../assets/diagrams/mod-personal-03-secuencia.svg", width: 100%),
    caption: [Diagrama de Secuencia Esencial (Personal) — Marcación biométrica con buffer offline y aprobación de incidencia con bloqueo clínico.],
  )
]

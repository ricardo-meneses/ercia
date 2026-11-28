/* =========================================================================
   V0002 — BD del ente (una por ente y bando) — ERD v0: proceso de E-R
   RN-004 (entregables y evidencia inmutables)
   RN-005 (la resolución no libera de responsabilidad)
   SQL Server 2022+

   Referencias a la BD de catálogo (ente_id, ordenamiento_version_id,
   anexo_id, rol_codigo) son lógicas: no hay FK entre bases de datos.
   La versión referenciada está PUBLICADA y es inmutable (RN-002), así que
   la referencia no puede cambiar de significado. Se guardan además copias
   de códigos y nombres para lectura y para el acta.
   ========================================================================= */

/* ---------------------------------------------------------------------
   1. Proceso
   --------------------------------------------------------------------- */
CREATE TABLE proceso.proceso_er
(
    proceso_er_id            int IDENTITY(1,1) NOT NULL,
    ente_id                  int            NOT NULL,   -- catalogo.ente (lógica)
    bando                    varchar(9)     NOT NULL,   -- de esta BD: SALIENTE | ENTRANTE
    tipo_proceso             varchar(10)    NOT NULL,   -- FINAL | INTERMEDIO
    ordenamiento_version_id  int            NOT NULL,   -- versión del lineamiento del ente, congelada (lógica)
    etiqueta_version         nvarchar(60)   NOT NULL,   -- copia para lectura
    nombre                   nvarchar(200)  NOT NULL,   -- p. ej. 'Cambio de Ayuntamiento 2024-2027'
    periodo_inicio           date           NOT NULL,   -- periodo de la administración que entrega
    periodo_fin              date           NOT NULL,
    fecha_toma_protesta      date           NULL,
    fecha_acto               date           NULL,
    etapa                    varchar(12)    NOT NULL CONSTRAINT DF_proceso_etapa DEFAULT ('PREPARACION'),
    creado_en                datetime2(0)   NOT NULL CONSTRAINT DF_proceso_creado DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_proceso_er PRIMARY KEY (proceso_er_id),
    CONSTRAINT CK_proceso_bando   CHECK (bando IN ('SALIENTE', 'ENTRANTE')),
    CONSTRAINT CK_proceso_tipo    CHECK (tipo_proceso IN ('FINAL', 'INTERMEDIO')),
    CONSTRAINT CK_proceso_periodo CHECK (periodo_fin > periodo_inicio),
    CONSTRAINT CK_proceso_etapa   CHECK (etapa IN ('PREPARACION', 'TRANSICION', 'ACTO', 'VERIFICACION',
                                                    'DICTAMEN', 'CERRADO'))
);
GO

/* FK pendiente de V0001 */
ALTER TABLE proceso.plazo_proceso ADD CONSTRAINT FK_plazo_proceso_proceso
    FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id);
GO

/* Ejercicios fiscales de la administración: renglones de los anexos por ejercicio/mes */
CREATE TABLE proceso.ejercicio_proceso
(
    proceso_er_id  int       NOT NULL,
    ejercicio      smallint  NOT NULL,
    mes_desde      tinyint   NOT NULL,
    mes_hasta      tinyint   NOT NULL,
    CONSTRAINT PK_ejercicio_proceso PRIMARY KEY (proceso_er_id, ejercicio),
    CONSTRAINT FK_ejercicio_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id),
    CONSTRAINT CK_ejercicio_meses   CHECK (mes_desde BETWEEN 1 AND 12 AND mes_hasta BETWEEN mes_desde AND 12)
);
GO

/* Genera los ejercicios desde el periodo de la administración (decisión PO 2026-11-28) */
CREATE OR ALTER PROCEDURE proceso.sp_generar_ejercicios
    @proceso_er_id int
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @ini date, @fin date;
    SELECT @ini = periodo_inicio, @fin = periodo_fin FROM proceso.proceso_er WHERE proceso_er_id = @proceso_er_id;
    IF @ini IS NULL THROW 51010, N'Proceso inexistente.', 1;

    DELETE FROM proceso.ejercicio_proceso WHERE proceso_er_id = @proceso_er_id;

    ;WITH anios AS (
        SELECT YEAR(@ini) AS ejercicio
        UNION ALL
        SELECT ejercicio + 1 FROM anios WHERE ejercicio < YEAR(@fin)
    )
    INSERT INTO proceso.ejercicio_proceso (proceso_er_id, ejercicio, mes_desde, mes_hasta)
    SELECT @proceso_er_id, ejercicio,
           CASE WHEN ejercicio = YEAR(@ini) THEN MONTH(@ini) ELSE 1 END,
           CASE WHEN ejercicio = YEAR(@fin) THEN MONTH(@fin) ELSE 12 END
    FROM anios
    OPTION (MAXRECURSION 20);
END;
GO

/* ---------------------------------------------------------------------
   2. Estructura del ente y participantes
   --------------------------------------------------------------------- */
CREATE TABLE proceso.unidad_administrativa
(
    unidad_id        int IDENTITY(1,1) NOT NULL,
    clave            varchar(20)    NOT NULL,
    nombre           nvarchar(200)  NOT NULL,
    unidad_padre_id  int            NULL,
    vigente          bit            NOT NULL CONSTRAINT DF_unidad_vigente DEFAULT (1),
    CONSTRAINT PK_unidad_administrativa PRIMARY KEY (unidad_id),
    CONSTRAINT UQ_unidad_clave UNIQUE (clave),
    CONSTRAINT FK_unidad_padre FOREIGN KEY (unidad_padre_id) REFERENCES proceso.unidad_administrativa (unidad_id)
);
GO

CREATE TABLE proceso.participante
(
    participante_id  int IDENTITY(1,1) NOT NULL,
    proceso_er_id    int            NOT NULL,
    rol_codigo       varchar(30)    NOT NULL,   -- catalogo.rol_participante (lógica)
    nombre_legal_rol nvarchar(200)  NOT NULL,   -- copia de la equivalencia del estado (p. ej. 'Síndico/a Municipal Electo/a')
    nombre           nvarchar(200)  NOT NULL,
    cargo            nvarchar(200)  NULL,
    rfc              varchar(13)    NULL,
    correo           nvarchar(254)  NULL,
    unidad_id        int            NULL,
    CONSTRAINT PK_participante PRIMARY KEY (participante_id),
    CONSTRAINT FK_participante_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id),
    CONSTRAINT FK_participante_unidad  FOREIGN KEY (unidad_id) REFERENCES proceso.unidad_administrativa (unidad_id)
);
GO

CREATE TABLE proceso.comision
(
    comision_id        int IDENTITY(1,1) NOT NULL,
    proceso_er_id      int            NOT NULL,
    tipo_comision      varchar(10)    NOT NULL,   -- TRANSICION | SALIENTE | ENTRANTE
    fecha_instalacion  date           NULL,
    CONSTRAINT PK_comision PRIMARY KEY (comision_id),
    CONSTRAINT UQ_comision_tipo UNIQUE (proceso_er_id, tipo_comision),
    CONSTRAINT FK_comision_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id),
    CONSTRAINT CK_comision_tipo CHECK (tipo_comision IN ('TRANSICION', 'SALIENTE', 'ENTRANTE'))
);
GO

CREATE TABLE proceso.comision_integrante
(
    comision_id      int  NOT NULL,
    participante_id  int  NOT NULL,
    CONSTRAINT PK_comision_integrante PRIMARY KEY (comision_id, participante_id),
    CONSTRAINT FK_ci_comision     FOREIGN KEY (comision_id) REFERENCES proceso.comision (comision_id),
    CONSTRAINT FK_ci_participante FOREIGN KEY (participante_id) REFERENCES proceso.participante (participante_id)
);
GO

/* Minutas de la comisión de transición (inmutables una vez registradas) */
CREATE TABLE proceso.minuta
(
    minuta_id     int IDENTITY(1,1) NOT NULL,
    comision_id   int            NOT NULL,
    numero        smallint       NOT NULL,
    fecha         date           NOT NULL,
    resumen       nvarchar(2000) NOT NULL,
    registrada_en datetime2(0)   NOT NULL CONSTRAINT DF_minuta_registrada DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_minuta PRIMARY KEY (minuta_id),
    CONSTRAINT UQ_minuta_numero UNIQUE (comision_id, numero),
    CONSTRAINT FK_minuta_comision FOREIGN KEY (comision_id) REFERENCES proceso.comision (comision_id)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

/* ---------------------------------------------------------------------
   3. Anexos asignados (avance; con historial temporal)
   --------------------------------------------------------------------- */
CREATE TABLE proceso.anexo_asignado
(
    anexo_asignado_id          int IDENTITY(1,1) NOT NULL,
    proceso_er_id              int            NOT NULL,
    unidad_id                  int            NOT NULL,
    anexo_id                   int            NOT NULL,   -- catalogo.anexo (lógica)
    anexo_codigo               varchar(20)    NOT NULL,   -- copia
    anexo_nombre               nvarchar(300)  NOT NULL,   -- copia
    modelo_captura             varchar(30)    NOT NULL,   -- copia
    responsable_id             int            NULL,       -- participante
    estado_avance              varchar(11)    NOT NULL CONSTRAINT DF_aa_estado DEFAULT ('PENDIENTE'),
    justificacion_no_aplica    nvarchar(500)  NULL,
    fecha_compromiso           date           NULL,
    valido_desde               datetime2(7) GENERATED ALWAYS AS ROW START NOT NULL,
    valido_hasta               datetime2(7) GENERATED ALWAYS AS ROW END   NOT NULL,
    PERIOD FOR SYSTEM_TIME (valido_desde, valido_hasta),
    CONSTRAINT PK_anexo_asignado PRIMARY KEY (anexo_asignado_id),
    CONSTRAINT UQ_anexo_asignado UNIQUE (proceso_er_id, unidad_id, anexo_id),
    CONSTRAINT FK_aa_proceso     FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id),
    CONSTRAINT FK_aa_unidad      FOREIGN KEY (unidad_id) REFERENCES proceso.unidad_administrativa (unidad_id),
    CONSTRAINT FK_aa_responsable FOREIGN KEY (responsable_id) REFERENCES proceso.participante (participante_id),
    CONSTRAINT CK_aa_estado CHECK (estado_avance IN ('PENDIENTE', 'EN_CAPTURA', 'EN_REVISION', 'COMPLETO', 'NO_APLICA')),
    CONSTRAINT CK_aa_no_aplica CHECK (estado_avance <> 'NO_APLICA' OR justificacion_no_aplica IS NOT NULL),
    CONSTRAINT CK_aa_modelo CHECK (modelo_captura IN ('tabla', 'tabla_por_ejercicio', 'tabla_por_periodo_mensual', 'formulario_json'))
)
WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = proceso.anexo_asignado_historial));
GO

/* ---------------------------------------------------------------------
   4. Entregables y evidencia (RN-004: solo inserción)
   --------------------------------------------------------------------- */
CREATE TABLE proceso.entregable
(
    entregable_id      bigint IDENTITY(1,1) NOT NULL,
    anexo_asignado_id  int            NOT NULL,
    version            smallint       NOT NULL,
    datos_json         nvarchar(max)  NULL,       -- formulario_json: el documento completo
    nota               nvarchar(500)  NULL,       -- motivo de la versión
    creado_por         nvarchar(128)  NOT NULL CONSTRAINT DF_ent_creado_por DEFAULT (SUSER_SNAME()),
    creado_en          datetime2(0)   NOT NULL CONSTRAINT DF_ent_creado_en DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_entregable PRIMARY KEY (entregable_id),
    CONSTRAINT UQ_entregable_version UNIQUE (anexo_asignado_id, version),
    CONSTRAINT FK_entregable_aa FOREIGN KEY (anexo_asignado_id) REFERENCES proceso.anexo_asignado (anexo_asignado_id),
    CONSTRAINT CK_entregable_json CHECK (datos_json IS NULL OR ISJSON(datos_json) = 1),
    CONSTRAINT CK_entregable_version CHECK (version >= 1)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

/* Renglones de anexos tipo tabla. Los datos van en JSON por código de campo
   (anexo_campo.codigo). Los anexos que se concilian tendrán tablas tipadas
   en una migración posterior (ADR de almacenamiento de anexos). */
CREATE TABLE proceso.entregable_renglon
(
    entregable_id  bigint         NOT NULL,
    renglon        int            NOT NULL,
    ejercicio      smallint       NULL,   -- tabla_por_ejercicio / tabla_por_periodo_mensual
    mes            tinyint        NULL,   -- tabla_por_periodo_mensual
    datos_json     nvarchar(max)  NOT NULL,
    CONSTRAINT PK_entregable_renglon PRIMARY KEY (entregable_id, renglon),
    CONSTRAINT FK_renglon_entregable FOREIGN KEY (entregable_id) REFERENCES proceso.entregable (entregable_id),
    CONSTRAINT CK_renglon_json CHECK (ISJSON(datos_json) = 1),
    CONSTRAINT CK_renglon_mes  CHECK (mes IS NULL OR (mes BETWEEN 1 AND 12 AND ejercicio IS NOT NULL))
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

/* Versión vigente de cada anexo asignado */
CREATE OR ALTER VIEW proceso.v_entregable_vigente
AS
SELECT e.*
FROM proceso.entregable e
WHERE e.version = (SELECT MAX(e2.version) FROM proceso.entregable e2
                   WHERE e2.anexo_asignado_id = e.anexo_asignado_id);
GO

/* ---------------------------------------------------------------------
   5. Acta y firmas
   --------------------------------------------------------------------- */
CREATE TABLE proceso.acta
(
    acta_id         int IDENTITY(1,1) NOT NULL,
    proceso_er_id   int            NOT NULL,
    tipo_acta       varchar(30)    NOT NULL,
    fecha_hora      datetime2(0)   NULL,
    lugar           nvarchar(300)  NULL,
    estado_acta     varchar(8)     NOT NULL CONSTRAINT DF_acta_estado DEFAULT ('BORRADOR'),
    sha256_documento binary(32)    NULL,      -- huella del PDF final
    cerrada_en      datetime2(0)   NULL,
    CONSTRAINT PK_acta PRIMARY KEY (acta_id),
    CONSTRAINT FK_acta_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id),
    CONSTRAINT CK_acta_tipo   CHECK (tipo_acta IN ('ACTA_ER', 'ACTA_ADMINISTRATIVA_FALTA_ENTREGA', 'ACTA_ADMINISTRATIVA_NEGATIVA')),
    CONSTRAINT CK_acta_estado CHECK (estado_acta IN ('BORRADOR', 'FIRMADA')),
    CONSTRAINT CK_acta_firmada CHECK (estado_acta = 'BORRADOR'
                                   OR (sha256_documento IS NOT NULL AND cerrada_en IS NOT NULL AND fecha_hora IS NOT NULL))
);
GO

/* RN-004: un acta FIRMADA no se modifica ni se borra */
CREATE OR ALTER TRIGGER proceso.tr_acta_firmada_inmutable
ON proceso.acta
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted WHERE estado_acta = 'FIRMADA')
        THROW 51004, N'RN-004: un acta firmada no se modifica ni se borra.', 1;
END;
GO

CREATE TABLE proceso.acta_firma
(
    acta_firma_id    bigint IDENTITY(1,1) NOT NULL,
    acta_id          int            NOT NULL,
    participante_id  int            NOT NULL,
    firmado_en       datetime2(0)   NOT NULL CONSTRAINT DF_firma_en DEFAULT (SYSUTCDATETIME()),
    medio_firma      varchar(20)    NOT NULL,   -- EFIRMA | AUTOGRAFA_DIGITALIZADA
    evidencia_firma  nvarchar(max)  NULL,       -- cadena/sello de la firma electrónica
    CONSTRAINT PK_acta_firma PRIMARY KEY (acta_firma_id),
    CONSTRAINT UQ_acta_firma UNIQUE (acta_id, participante_id),
    CONSTRAINT FK_firma_acta         FOREIGN KEY (acta_id) REFERENCES proceso.acta (acta_id),
    CONSTRAINT FK_firma_participante FOREIGN KEY (participante_id) REFERENCES proceso.participante (participante_id),
    CONSTRAINT CK_firma_medio CHECK (medio_firma IN ('EFIRMA', 'AUTOGRAFA_DIGITALIZADA'))
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

/* ---------------------------------------------------------------------
   6. Verificación: observaciones, requerimientos, aclaraciones
   --------------------------------------------------------------------- */
CREATE TABLE proceso.observacion
(
    observacion_id     int IDENTITY(1,1) NOT NULL,
    proceso_er_id      int            NOT NULL,
    numero             smallint       NOT NULL,
    anexo_asignado_id  int            NULL,       -- NULL = observación general
    descripcion        nvarchar(2000) NOT NULL,
    monto              decimal(18,2)  NULL,
    estado_observacion varchar(13)    NOT NULL CONSTRAINT DF_obs_estado DEFAULT ('ABIERTA'),
    creada_en          datetime2(0)   NOT NULL CONSTRAINT DF_obs_creada DEFAULT (SYSUTCDATETIME()),
    valido_desde       datetime2(7) GENERATED ALWAYS AS ROW START NOT NULL,
    valido_hasta       datetime2(7) GENERATED ALWAYS AS ROW END   NOT NULL,
    PERIOD FOR SYSTEM_TIME (valido_desde, valido_hasta),
    CONSTRAINT PK_observacion PRIMARY KEY (observacion_id),
    CONSTRAINT UQ_observacion_numero UNIQUE (proceso_er_id, numero),
    CONSTRAINT FK_obs_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id),
    CONSTRAINT FK_obs_aa      FOREIGN KEY (anexo_asignado_id) REFERENCES proceso.anexo_asignado (anexo_asignado_id),
    CONSTRAINT CK_obs_estado CHECK (estado_observacion IN ('ABIERTA', 'REQUERIDA', 'ACLARADA', 'NO_SOLVENTADA'))
)
WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = proceso.observacion_historial));
GO

CREATE TABLE proceso.requerimiento
(
    requerimiento_id    int IDENTITY(1,1) NOT NULL,
    observacion_id      int            NOT NULL,
    fecha_notificacion  date           NOT NULL,
    plazo_proceso_id    bigint         NULL,       -- vencimiento congelado (RN-003)
    texto               nvarchar(2000) NOT NULL,
    registrado_en       datetime2(0)   NOT NULL CONSTRAINT DF_req_registrado DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_requerimiento PRIMARY KEY (requerimiento_id),
    CONSTRAINT FK_req_observacion FOREIGN KEY (observacion_id) REFERENCES proceso.observacion (observacion_id),
    CONSTRAINT FK_req_plazo       FOREIGN KEY (plazo_proceso_id) REFERENCES proceso.plazo_proceso (plazo_proceso_id)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

CREATE TABLE proceso.aclaracion
(
    aclaracion_id     int IDENTITY(1,1) NOT NULL,
    requerimiento_id  int            NOT NULL,
    fecha             date           NOT NULL,
    respuesta         nvarchar(4000) NOT NULL,
    registrada_en     datetime2(0)   NOT NULL CONSTRAINT DF_acl_registrada DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_aclaracion PRIMARY KEY (aclaracion_id),
    CONSTRAINT FK_acl_requerimiento FOREIGN KEY (requerimiento_id) REFERENCES proceso.requerimiento (requerimiento_id)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

/* ---------------------------------------------------------------------
   7. Cierre: dictamen y resolución (RN-005: no existe "liberación")
   --------------------------------------------------------------------- */
CREATE TABLE proceso.dictamen
(
    dictamen_id       int IDENTITY(1,1) NOT NULL,
    proceso_er_id     int            NOT NULL,
    fecha             date           NOT NULL,
    resumen           nvarchar(4000) NOT NULL,
    sha256_documento  binary(32)     NOT NULL,
    registrado_en     datetime2(0)   NOT NULL CONSTRAINT DF_dict_registrado DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_dictamen PRIMARY KEY (dictamen_id),
    CONSTRAINT FK_dictamen_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

CREATE TABLE proceso.resolucion
(
    resolucion_id                 int IDENTITY(1,1) NOT NULL,
    proceso_er_id                 int            NOT NULL,
    fecha                         date           NOT NULL,
    numero_acuerdo                nvarchar(100)  NULL,
    sha256_documento              binary(32)     NOT NULL,
    enviado_organo_fiscalizador   date           NULL,   -- Puebla: 2 días hábiles (art. 20)
    registrada_en                 datetime2(0)   NOT NULL CONSTRAINT DF_res_registrada DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_resolucion PRIMARY KEY (resolucion_id),
    CONSTRAINT FK_resolucion_proceso FOREIGN KEY (proceso_er_id) REFERENCES proceso.proceso_er (proceso_er_id)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

/* ---------------------------------------------------------------------
   8. Evidencia (archivos sellados). Un registro apunta a exactamente
      un objeto del proceso.
   --------------------------------------------------------------------- */
CREATE TABLE proceso.evidencia
(
    evidencia_id      bigint IDENTITY(1,1) NOT NULL,
    entregable_id     bigint         NULL,
    minuta_id         int            NULL,
    acta_id           int            NULL,
    aclaracion_id     int            NULL,
    nombre_archivo    nvarchar(260)  NOT NULL,
    tipo_mime         varchar(100)   NOT NULL,
    tamano_bytes      bigint         NOT NULL,
    sha256            binary(32)     NOT NULL,
    uri_almacenamiento nvarchar(500) NOT NULL,   -- objeto inmutable (WORM) en almacenamiento
    constancia_nom151 nvarchar(max)  NULL,       -- constancia de conservación (NOM-151)
    cargado_por       nvarchar(128)  NOT NULL CONSTRAINT DF_evi_cargado_por DEFAULT (SUSER_SNAME()),
    cargado_en        datetime2(0)   NOT NULL CONSTRAINT DF_evi_cargado_en DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_evidencia PRIMARY KEY (evidencia_id),
    CONSTRAINT FK_evi_entregable FOREIGN KEY (entregable_id) REFERENCES proceso.entregable (entregable_id),
    CONSTRAINT FK_evi_minuta     FOREIGN KEY (minuta_id) REFERENCES proceso.minuta (minuta_id),
    CONSTRAINT FK_evi_acta       FOREIGN KEY (acta_id) REFERENCES proceso.acta (acta_id),
    CONSTRAINT FK_evi_aclaracion FOREIGN KEY (aclaracion_id) REFERENCES proceso.aclaracion (aclaracion_id),
    CONSTRAINT CK_evi_un_objeto CHECK (
        (CASE WHEN entregable_id IS NOT NULL THEN 1 ELSE 0 END
       + CASE WHEN minuta_id     IS NOT NULL THEN 1 ELSE 0 END
       + CASE WHEN acta_id       IS NOT NULL THEN 1 ELSE 0 END
       + CASE WHEN aclaracion_id IS NOT NULL THEN 1 ELSE 0 END) = 1),
    CONSTRAINT CK_evi_tamano CHECK (tamano_bytes > 0)
)
WITH (LEDGER = ON (APPEND_ONLY = ON));
GO

CREATE INDEX IX_evidencia_sha256 ON proceso.evidencia (sha256);
GO

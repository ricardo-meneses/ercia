/* =========================================================================
   Pruebas ERD v0 del proceso (BD del ente)
   IMPORTANTE: ejecutar en una BD DESECHABLE con V0001 y V0002 del ente
   aplicadas. Las tablas ledger no permiten borrar datos (ni TRUNCATE), así
   que la limpieza es borrar la BD completa al terminar:

       CREATE DATABASE ercia_test_ente;  -- aplicar migraciones de db/migrations/ente
       -- correr este script
       DROP DATABASE ercia_test_ente;
   ========================================================================= */
SET NOCOUNT ON;
SET XACT_ABORT OFF;

DECLARE @err int, @msg nvarchar(400), @n int;

/* ---------- Caso 1: proceso y ejercicios generados del periodo ---------- */
INSERT INTO proceso.proceso_er (ente_id, bando, tipo_proceso, ordenamiento_version_id, etiqueta_version,
                                nombre, periodo_inicio, periodo_fin, fecha_toma_protesta)
VALUES (1, 'SALIENTE', 'FINAL', 1, N'2024', N'Cambio de Ayuntamiento 2024-2027', '20241015', '20271014', '20271015');
DECLARE @p int = SCOPE_IDENTITY();

EXEC proceso.sp_generar_ejercicios @proceso_er_id = @p;
SELECT @n = COUNT(*) FROM proceso.ejercicio_proceso WHERE proceso_er_id = @p;
IF @n <> 4 BEGIN SET @msg = CONCAT(N'Caso 1: se esperaban 4 ejercicios, hay ', @n); THROW 50000, @msg, 1; END;
IF NOT EXISTS (SELECT 1 FROM proceso.ejercicio_proceso WHERE proceso_er_id = @p AND ejercicio = 2024 AND mes_desde = 10 AND mes_hasta = 12)
   OR NOT EXISTS (SELECT 1 FROM proceso.ejercicio_proceso WHERE proceso_er_id = @p AND ejercicio = 2027 AND mes_desde = 1 AND mes_hasta = 10)
    THROW 50000, N'Caso 1: ejercicios parciales mal calculados', 1;
PRINT N'OK 1: ejercicios 2024 (oct-dic) a 2027 (ene-oct) generados';

/* ---------- Datos base ---------- */
INSERT INTO proceso.unidad_administrativa (clave, nombre) VALUES ('TES', N'Tesorería Municipal');
DECLARE @u int = SCOPE_IDENTITY();
INSERT INTO proceso.participante (proceso_er_id, rol_codigo, nombre_legal_rol, nombre, cargo, unidad_id)
VALUES (@p, 'ENLACE_SALIENTE', N'Enlace', N'Persona de prueba', N'Tesorero', @u);
DECLARE @part int = SCOPE_IDENTITY();

INSERT INTO proceso.anexo_asignado (proceso_er_id, unidad_id, anexo_id, anexo_codigo, anexo_nombre, modelo_captura, responsable_id)
VALUES (@p, @u, 101, '3.9', N'Relación de pasivos', 'tabla', @part);
DECLARE @aa int = SCOPE_IDENTITY();

/* ---------- Caso 2: mismo anexo dos veces a la misma unidad -> 2627 ---------- */
SET @err = 0;
BEGIN TRY
    INSERT INTO proceso.anexo_asignado (proceso_er_id, unidad_id, anexo_id, anexo_codigo, anexo_nombre, modelo_captura)
    VALUES (@p, @u, 101, '3.9', N'Relación de pasivos', 'tabla');
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err <> 2627 BEGIN SET @msg = CONCAT(N'Caso 2: se esperaba 2627, se obtuvo ', @err); THROW 50000, @msg, 1; END;
PRINT N'OK 2: anexo duplicado en la unidad rechazado';

/* ---------- Caso 3: NO_APLICA sin justificación -> 547 ---------- */
SET @err = 0;
BEGIN TRY
    UPDATE proceso.anexo_asignado SET estado_avance = 'NO_APLICA' WHERE anexo_asignado_id = @aa;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err <> 547 BEGIN SET @msg = CONCAT(N'Caso 3: se esperaba 547, se obtuvo ', @err); THROW 50000, @msg, 1; END;
PRINT N'OK 3: "no aplica" exige justificación';

/* ---------- Caso 4: historial temporal del avance ---------- */
UPDATE proceso.anexo_asignado SET estado_avance = 'EN_CAPTURA' WHERE anexo_asignado_id = @aa;
SELECT @n = COUNT(*) FROM proceso.anexo_asignado_historial WHERE anexo_asignado_id = @aa;
IF @n < 1 THROW 50000, N'Caso 4: no quedó historial del cambio de avance', 1;
PRINT N'OK 4: historial de avance registrado';

/* ---------- Caso 5: entregable versionado; vigente = última versión ---------- */
INSERT INTO proceso.entregable (anexo_asignado_id, version, nota) VALUES (@aa, 1, N'Captura inicial');
DECLARE @e1 bigint = SCOPE_IDENTITY();
INSERT INTO proceso.entregable_renglon (entregable_id, renglon, datos_json)
VALUES (@e1, 1, N'{"proveedor":"Proveedor A","folio_cfdi":"ABC-1","importe":1500.00}');
INSERT INTO proceso.entregable (anexo_asignado_id, version, nota) VALUES (@aa, 2, N'Corrección de importe');
DECLARE @e2 bigint = SCOPE_IDENTITY();
IF (SELECT entregable_id FROM proceso.v_entregable_vigente WHERE anexo_asignado_id = @aa) <> @e2
    THROW 50000, N'Caso 5: la versión vigente no es la 2', 1;
PRINT N'OK 5: versión vigente = 2';

/* ---------- Caso 6: entregable no se modifica (ledger append-only) ---------- */
SET @err = 0;
BEGIN TRY
    UPDATE proceso.entregable SET nota = N'Alterado' WHERE entregable_id = @e1;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err = 0 THROW 50000, N'Caso 6: se permitió UPDATE sobre entregable', 1;
PRINT CONCAT(N'OK 6: UPDATE de entregable rechazado (error ', @err, N')');

/* ---------- Caso 7: entregable no se borra ---------- */
SET @err = 0;
BEGIN TRY
    DELETE FROM proceso.entregable_renglon WHERE entregable_id = @e1;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err = 0 THROW 50000, N'Caso 7: se permitió DELETE sobre renglones', 1;
PRINT CONCAT(N'OK 7: DELETE de renglones rechazado (error ', @err, N')');

/* ---------- Caso 8: evidencia ligada a dos objetos -> 547 ---------- */
INSERT INTO proceso.acta (proceso_er_id, tipo_acta) VALUES (@p, 'ACTA_ER');
DECLARE @acta int = SCOPE_IDENTITY();
SET @err = 0;
BEGIN TRY
    INSERT INTO proceso.evidencia (entregable_id, acta_id, nombre_archivo, tipo_mime, tamano_bytes, sha256, uri_almacenamiento)
    VALUES (@e2, @acta, N'x.pdf', 'application/pdf', 10, HASHBYTES('SHA2_256', 'x'), N'worm://x');
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err <> 547 BEGIN SET @msg = CONCAT(N'Caso 8: se esperaba 547, se obtuvo ', @err); THROW 50000, @msg, 1; END;
PRINT N'OK 8: evidencia con dos objetos rechazada';

/* ---------- Caso 9: acta FIRMADA sin huella -> 547 ---------- */
SET @err = 0;
BEGIN TRY
    UPDATE proceso.acta SET estado_acta = 'FIRMADA' WHERE acta_id = @acta;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err <> 547 BEGIN SET @msg = CONCAT(N'Caso 9: se esperaba 547, se obtuvo ', @err); THROW 50000, @msg, 1; END;
PRINT N'OK 9: acta firmada exige huella, fecha y cierre';

/* ---------- Caso 10: acta firmada inmutable -> 51004 ---------- */
UPDATE proceso.acta
SET estado_acta = 'FIRMADA', sha256_documento = HASHBYTES('SHA2_256', 'acta'), fecha_hora = SYSUTCDATETIME(),
    cerrada_en = SYSUTCDATETIME(), lugar = N'Palacio Municipal'
WHERE acta_id = @acta;
SET @err = 0;
BEGIN TRY
    UPDATE proceso.acta SET lugar = N'Otro lugar' WHERE acta_id = @acta;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err <> 51004 BEGIN SET @msg = CONCAT(N'Caso 10: se esperaba 51004, se obtuvo ', @err); THROW 50000, @msg, 1; END;
PRINT N'OK 10: acta firmada no se modifica (RN-004)';

/* ---------- Caso 11: flujo observación -> requerimiento -> aclaración ---------- */
INSERT INTO proceso.observacion (proceso_er_id, numero, anexo_asignado_id, descripcion, monto)
VALUES (@p, 1, @aa, N'Pasivo sin CFDI que lo soporte', 1500.00);
DECLARE @obs int = SCOPE_IDENTITY();
INSERT INTO proceso.requerimiento (observacion_id, fecha_notificacion, texto)
VALUES (@obs, '20271120', N'Se solicita el CFDI del pasivo observado.');
DECLARE @req int = SCOPE_IDENTITY();
UPDATE proceso.observacion SET estado_observacion = 'REQUERIDA' WHERE observacion_id = @obs;
INSERT INTO proceso.aclaracion (requerimiento_id, fecha, respuesta)
VALUES (@req, '20271125', N'Se adjunta CFDI ABC-1.');
UPDATE proceso.observacion SET estado_observacion = 'ACLARADA' WHERE observacion_id = @obs;
SELECT @n = COUNT(*) FROM proceso.observacion_historial WHERE observacion_id = @obs;
IF @n <> 2 BEGIN SET @msg = CONCAT(N'Caso 11: se esperaban 2 estados previos en historial, hay ', @n); THROW 50000, @msg, 1; END;
PRINT N'OK 11: observación con historial ABIERTA -> REQUERIDA -> ACLARADA';

/* ---------- Caso 12: aclaración no se modifica (ledger) ---------- */
SET @err = 0;
BEGIN TRY
    UPDATE proceso.aclaracion SET respuesta = N'Alterada' WHERE requerimiento_id = @req;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
IF @err = 0 THROW 50000, N'Caso 12: se permitió UPDATE sobre aclaración', 1;
PRINT CONCAT(N'OK 12: aclaración inmutable (error ', @err, N')');

PRINT N'ERD v0 proceso: todas las pruebas pasaron.';

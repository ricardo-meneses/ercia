# RN-004: Entregables, evidencia y actas inmutables

- **Estado:** borrador (pendiente de aprobación del PO)
- **Fuente:** principio 3 de `CLAUDE.md`; art. 6 Ter de la Ley de E-R de Puebla (el acta debe permanecer inalterable cuando se usan sistemas informáticos)
- **Aplica a:** todos los estados, ambos bandos
- **Aprobó:** —

## Enunciado

Lo que se entrega, se firma o se registra como prueba **no se modifica ni se borra**. Una corrección es una versión nueva. El historial completo queda verificable con el ledger de SQL Server.

## Tabla de decisión

| Objeto | Mecanismo | Corrección |
| --- | --- | --- |
| Entregable y sus renglones | Ledger append-only | Nueva versión (`version` + 1); vigente = la mayor |
| Evidencia (archivo) | Ledger append-only + SHA-256 + almacenamiento WORM + constancia NOM-151 | Nueva evidencia |
| Minuta de la comisión de transición | Ledger append-only | Nueva minuta |
| Firma del acta | Ledger append-only | No aplica |
| Acta | Editable en `BORRADOR`; trigger bloquea cambios una vez `FIRMADA` (error 51004) | Acta administrativa o nueva acta, según la ley |
| Requerimiento, aclaración, dictamen, resolución | Ledger append-only | Nuevo registro |
| Avance del anexo asignado, estado de la observación | Tabla temporal (historial automático) | Se actualiza; el historial conserva cada estado |

## Implementación

- `db/migrations/ente/V0002__erd_v0_proceso.sql`: tablas con `LEDGER = ON (APPEND_ONLY = ON)`, `tr_acta_firmada_inmutable`, tablas temporales `anexo_asignado` y `observacion`.
- `CK_evi_un_objeto`: cada evidencia pertenece a exactamente un objeto (entregable, minuta, acta o aclaración).

## Casos de prueba (`db/tests/ente_erd_v0.sql`)

| Caso | Resultado esperado |
| --- | --- |
| 5. Dos versiones de un entregable | Vigente = versión 2 |
| 6. UPDATE de entregable | Rechazado por ledger |
| 7. DELETE de renglones | Rechazado por ledger |
| 8. Evidencia ligada a dos objetos | Error 547 |
| 9. Acta firmada sin huella | Error 547 |
| 10. Modificar acta firmada | Error 51004 |
| 12. UPDATE de aclaración | Rechazado por ledger |

## Notas

- Las tablas ledger no permiten borrar datos ni TRUNCATE: las pruebas corren en una BD desechable.
- La verificación criptográfica del ledger (`sys.sp_verify_database_ledger`) y el resguardo de los digests van en el ADR de infraestructura.

# ERD v0 — Proceso de E-R (BD del ente)

- **Estado:** v0 para revisión del PO/DBA
- **Migraciones:** `db/migrations/ente/V0001__rn003_calendario_y_plazos.sql`, `V0002__erd_v0_proceso.sql`
- **Reglas:** RN-003 (plazos), RN-004 (inmutabilidad), RN-005 (no hay liberación)

Una BD por ente y bando. El proceso referencia una versión **publicada** del lineamiento del ente en la BD de catálogo; como esa versión es inmutable (RN-002), la referencia lógica es segura sin FK entre bases.

```mermaid
erDiagram
    proceso_er ||--o{ ejercicio_proceso : "genera"
    proceso_er ||--o{ plazo_proceso : "vence"
    proceso_er ||--o{ participante : "tiene"
    proceso_er ||--o{ comision : "integra"
    comision ||--o{ comision_integrante : ""
    participante ||--o{ comision_integrante : ""
    comision ||--o{ minuta : "registra"
    unidad_administrativa |o--o{ unidad_administrativa : "depende de"
    unidad_administrativa ||--o{ participante : ""
    proceso_er ||--o{ anexo_asignado : "asigna"
    unidad_administrativa ||--o{ anexo_asignado : "entrega"
    participante |o--o{ anexo_asignado : "responsable"
    anexo_asignado ||--o{ entregable : "versiones"
    entregable ||--o{ entregable_renglon : "renglones"
    proceso_er ||--o{ acta : ""
    acta ||--o{ acta_firma : ""
    participante ||--o{ acta_firma : "firma"
    proceso_er ||--o{ observacion : ""
    anexo_asignado |o--o{ observacion : "sobre"
    observacion ||--o{ requerimiento : ""
    plazo_proceso |o--o{ requerimiento : "vence"
    requerimiento ||--o{ aclaracion : ""
    proceso_er ||--o{ dictamen : ""
    proceso_er ||--o{ resolucion : ""
    entregable |o--o{ evidencia : ""
    minuta |o--o{ evidencia : ""
    acta |o--o{ evidencia : ""
    aclaracion |o--o{ evidencia : ""

    proceso_er {
        varchar bando "SALIENTE | ENTRANTE"
        varchar tipo_proceso "FINAL | INTERMEDIO"
        int ordenamiento_version_id "lógica, congelada"
        varchar etapa "PREPARACION ... CERRADO"
    }
    anexo_asignado {
        varchar estado_avance "temporal"
    }
    entregable {
        smallint version "ledger"
        nvarchar datos_json "formulario_json"
    }
    entregable_renglon {
        smallint ejercicio
        tinyint mes
        nvarchar datos_json "por código de campo"
    }
    evidencia {
        binary sha256 "ledger + WORM + NOM-151"
    }
    acta {
        varchar estado_acta "BORRADOR | FIRMADA"
    }
```

## Mecanismo de inmutabilidad por tabla

| Ledger append-only | Temporal (historial) | Editable con reglas |
| --- | --- | --- |
| entregable, entregable_renglon, evidencia, minuta, acta_firma, requerimiento, aclaracion, dictamen, resolucion, plazo_proceso | anexo_asignado, observacion | acta (solo en BORRADOR), proceso_er, participante, comision, unidad_administrativa |

## Decisiones abiertas (requieren ADR)

1. **Intercambio entre bandos.** Saliente y entrante viven en BD separadas, pero las observaciones las crea el entrante y las aclaraciones el saliente. Propuesta: paquetes de intercambio firmados (exportación sellada con hash) en lugar de acceso cruzado. ADR del arquitecto.
2. **Almacenamiento de anexos que se concilian.** En v0 todos los renglones van en JSON por código de campo. Los anexos de conciliación (3.9 pasivos, 7.2 plantilla, 3.x bancos, 8.1.1 contratos) tendrán tablas tipadas en una migración posterior.
3. **RN-006 (el OIC no captura contenido)** se hará valer con permisos y RLS cuando exista el modelo de usuarios y seguridad (arquitecto).
4. **Verificación del ledger y resguardo de digests:** ADR de infraestructura.

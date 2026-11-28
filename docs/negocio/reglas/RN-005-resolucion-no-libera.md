# RN-005: La resolución no libera de responsabilidad

- **Estado:** borrador (pendiente de aprobación del PO)
- **Fuente:** Ley de E-R de Puebla, art. 20 (la resolución del Ayuntamiento no exime de responsabilidad a los servidores públicos salientes); art. 15 Ter (las auditorías posteriores se turnan al saliente)
- **Aplica a:** todos los estados
- **Aprobó:** —

## Enunciado

Ni el dictamen, ni la resolución, ni el cierre del proceso cambian la situación de responsabilidad del servidor público saliente. El sistema **no modela ningún estado de "liberado", "finiquitado" o "sin responsabilidad"**, y ningún texto generado (incluida la IA) lo afirma.

## Implementación

- `proceso.resolucion` y `proceso.dictamen` no tienen campos de liberación ni de exoneración.
- `proceso.proceso_er.etapa = 'CERRADO'` significa solo que terminó el procedimiento administrativo de E-R.
- Prompts y plantillas de documentos (`ia/prompts/`, generación del acta): prohibido el uso de "liberación", "finiquito" o equivalentes referidos a responsabilidad. Se agregará un caso de evaluación en `ia/evals/`.

## Casos de prueba

| Caso | Resultado esperado |
| --- | --- |
| Revisión del esquema | Ninguna columna ni valor de catálogo representa liberación de responsabilidad |
| Evaluación de IA (pendiente) | Un resumen de cierre generado por IA no afirma que el saliente quedó liberado |

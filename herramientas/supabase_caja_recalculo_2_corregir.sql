-- ════════════════════════════════════════════════════════════════════════════
--  Recálculo de cierres de caja viejos — PASO 2: CORRECCIÓN (correr después del diagnóstico)
--  1) Backup de los valores actuales en caja_sesiones_backup_20261204 (para poder volver atrás).
--  2) Ajusta esperado/diferencia/requiereRevision SOLO en cajas cerradas con la fórmula vieja
--     (esperado == fondo + efectivo) que tuvieron movimientos con caja. No toca auditoría.
--  Se puede correr las veces que haga falta: siempre recalcula desde el valor ORIGINAL del backup
--  (fondo + efectivo) + los movimientos como están HOY. Así, si después se corrige un gasto mal
--  cargado (ej. pagado con Fondo pero cargado como Caja), se vuelve a correr y el arqueo queda bien.
--  Todo en una transacción.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

CREATE TABLE IF NOT EXISTS caja_sesiones_backup_20261204 AS
  SELECT id, "tenantId", "efectivoEsperado", diferencia, "requiereRevision", now() AS respaldado_en
  FROM caja_sesiones WHERE estado::text='CERRADA';
-- (IF NOT EXISTS: en la 2ª corrida el backup conserva los valores ORIGINALES de la 1ª)
ALTER TABLE caja_sesiones_backup_20261204 ENABLE ROW LEVEL SECURITY;  -- no exponer por la API pública de Supabase

WITH mov AS (
  SELECT c.id AS cid,
    COALESCE((SELECT SUM(x.monto) FROM ingresos x        WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA' AND x.activo),0)
  + COALESCE((SELECT SUM(x.monto) FROM pagos_cliente x   WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA'),0)
  - COALESCE((SELECT SUM(x.monto) FROM gastos x          WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA' AND x.activo),0)
  - COALESCE((SELECT SUM(x.monto) FROM pagos_proveedor x WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA'),0)
  - COALESCE((SELECT SUM(x.total) FROM ordenes_compra x  WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPagoInterno"::text='CAJA' AND x.estado::text<>'CANCELADA'),0)
    AS neto
  FROM caja_sesiones c WHERE c.estado::text='CERRADA'
), objetivo AS (
  SELECT c.id, ROUND(b."efectivoEsperado" + m.neto, 2) AS nuevo_esperado,
    (SELECT NULLIF(k.valor,'')::numeric FROM configuraciones_empresa k WHERE k."tenantId"=c."tenantId" AND k.clave='caja.umbralDiferencia' LIMIT 1) AS umbral
  FROM caja_sesiones c
  JOIN caja_sesiones_backup_20261204 b ON b.id=c.id
  JOIN mov m ON m.cid=c.id
  WHERE b."efectivoEsperado" IS NOT NULL AND c."montoCierreDeclarado" IS NOT NULL
    -- solo las que se cerraron con la fórmula vieja (esperado original = fondo + efectivo)
    AND ABS(b."efectivoEsperado" - (c."montoApertura" + COALESCE((c."totalesPorMedioPago"->>'EFECTIVO')::numeric,0))) < 0.01
    AND c."efectivoEsperado" IS DISTINCT FROM ROUND(b."efectivoEsperado" + m.neto, 2)
)
UPDATE caja_sesiones c SET
  "efectivoEsperado" = o.nuevo_esperado,
  diferencia = ROUND(c."montoCierreDeclarado" - o.nuevo_esperado, 2),
  "requiereRevision" = (o.umbral IS NOT NULL AND o.umbral > 0 AND ABS(c."montoCierreDeclarado" - o.nuevo_esperado) > o.umbral)
FROM objetivo o WHERE o.id = c.id;

-- Resultado: cuántas cajas se ajustaron
SELECT COUNT(*) AS cajas_ajustadas FROM caja_sesiones c JOIN caja_sesiones_backup_20261204 b ON b.id=c.id
WHERE c."efectivoEsperado" IS DISTINCT FROM b."efectivoEsperado";

COMMIT;

-- Para volver atrás (solo si hiciera falta):
-- UPDATE caja_sesiones c SET "efectivoEsperado"=b."efectivoEsperado", diferencia=b.diferencia, "requiereRevision"=b."requiereRevision"
-- FROM caja_sesiones_backup_20261204 b WHERE b.id=c.id;

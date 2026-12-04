-- ════════════════════════════════════════════════════════════════════════════
--  Recálculo de cierres de caja viejos — PASO 1: DIAGNÓSTICO (solo lee, no cambia nada)
--  Bug: hasta V2.111.1 el cierre calculaba esperado = fondo + ventas en efectivo e ignoraba
--  lo pagado/cobrado con la caja (gastos, pagos a proveedor, compras, ingresos, cobros cta cte).
--  Esto muestra, por empresa y mes, cuánto "faltante" era en realidad del sistema.
--  Solo se ajustan cajas cuyo esperado guardado == fondo + efectivo (fórmula vieja): las
--  cerradas con la fórmula nueva ya incluyen los movimientos y se saltean (no hay doble ajuste).
-- ════════════════════════════════════════════════════════════════════════════
WITH mov AS (
  SELECT c.id AS cid,
    COALESCE((SELECT SUM(x.monto) FROM ingresos x        WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA' AND x.activo),0)
  + COALESCE((SELECT SUM(x.monto) FROM pagos_cliente x   WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA'),0)
  - COALESCE((SELECT SUM(x.monto) FROM gastos x          WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA' AND x.activo),0)
  - COALESCE((SELECT SUM(x.monto) FROM pagos_proveedor x WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPago"::text='CAJA'),0)
  - COALESCE((SELECT SUM(x.total) FROM ordenes_compra x  WHERE x."cajaSesionId"=c.id AND x."tenantId"=c."tenantId" AND x."formaPagoInterno"::text='CAJA' AND x.estado::text<>'CANCELADA'),0)
    AS neto
  FROM caja_sesiones c WHERE c.estado::text='CERRADA'
), calc AS (
  SELECT c.id, c."tenantId", c."abiertaEn", c."montoApertura", c."montoCierreDeclarado",
    c."efectivoEsperado" AS esperado_actual, c.diferencia AS dif_actual,
    COALESCE((c."totalesPorMedioPago"->>'EFECTIVO')::numeric,0) AS efvo,
    m.neto,
    ABS(c."efectivoEsperado" - (c."montoApertura" + COALESCE((c."totalesPorMedioPago"->>'EFECTIVO')::numeric,0))) < 0.01 AS formula_vieja
  FROM caja_sesiones c JOIN mov m ON m.cid=c.id
  WHERE c."efectivoEsperado" IS NOT NULL AND c."montoCierreDeclarado" IS NOT NULL
)
SELECT t.nombre AS empresa,
  to_char(date_trunc('month', (calc."abiertaEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires'),'YYYY-MM') AS mes,
  COUNT(*) AS cajas_cerradas,
  COUNT(*) FILTER (WHERE formula_vieja AND ABS(neto)>=0.01) AS cajas_a_corregir,
  COUNT(*) FILTER (WHERE NOT formula_vieja) AS ya_ok_o_distintas,
  ROUND(SUM(dif_actual),2) AS diferencia_actual_total,
  ROUND(SUM(CASE WHEN formula_vieja THEN "montoCierreDeclarado" - ROUND(esperado_actual + neto,2) ELSE dif_actual END),2) AS diferencia_corregida_total,
  ROUND(SUM(CASE WHEN formula_vieja THEN neto ELSE 0 END),2) AS ajuste_por_movimientos
FROM calc JOIN tenants t ON t.id=calc."tenantId"
GROUP BY 1,2 ORDER BY 1,2;

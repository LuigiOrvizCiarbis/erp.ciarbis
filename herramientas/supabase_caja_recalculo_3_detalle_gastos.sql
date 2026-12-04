-- ════════════════════════════════════════════════════════════════════════════
--  Recálculo de cajas — PASO 3: DETALLE (solo lee). Gastos/pagos cargados "con Caja" en las
--  cajas de Tantien, con la diferencia del día antes y después del recálculo, para ver cuáles
--  en realidad NO salieron del cajón (ej. pagados con Fondo/transferencia pero cargados como Caja).
--  Señales: monto grande, descripción con "fondo"/"transferencia", cargado por el admin,
--  o "cargado" muy distinto de la "fecha_caja".
-- ════════════════════════════════════════════════════════════════════════════
SELECT
  to_char((c."abiertaEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires','YYYY-MM-DD') AS fecha_caja,
  s.nombre AS sucursal,
  b.diferencia AS dif_antes,
  c.diferencia AS dif_ahora,
  x.tipo,
  x.categoria,
  x.descripcion,
  x.monto,
  u.nombre AS cargado_por,
  to_char((x.cargado AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires','YYYY-MM-DD HH24:MI') AS cargado,
  x.id
FROM caja_sesiones c
JOIN tenants t ON t.id=c."tenantId" AND t.nombre ILIKE 'Tantien%'
LEFT JOIN sucursales s ON s.id=c."sucursalId"
LEFT JOIN caja_sesiones_backup_20261204 b ON b.id=c.id
JOIN (
  SELECT 'Gasto' AS tipo, g.id, g."cajaSesionId", g.categoria, g.descripcion, g.monto, g."usuarioId", g."creadoEn" AS cargado
    FROM gastos g WHERE g."formaPago"::text='CAJA' AND g.activo
  UNION ALL
  SELECT 'Pago proveedor', p.id, p."cajaSesionId", 'Proveedor', NULL, p.monto, NULL, NULL
    FROM pagos_proveedor p WHERE p."formaPago"::text='CAJA'
  UNION ALL
  SELECT 'Compra', o.id, o."cajaSesionId", 'Orden de compra', NULL, o.total, NULL, NULL
    FROM ordenes_compra o WHERE o."formaPagoInterno"::text='CAJA' AND o.estado::text<>'CANCELADA'
) x ON x."cajaSesionId"=c.id
LEFT JOIN users u ON u.id=x."usuarioId"
WHERE c.estado::text='CERRADA'
ORDER BY c."abiertaEn", x.monto DESC;

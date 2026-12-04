-- ════════════════════════════════════════════════════════════════════════════
--  Recálculo de cajas — PASO 4: DETALLE COMPLETO (solo lee, no cambia nada)
--  Una fila por caja cerrada de Tantien con diferencia (faltante o sobrante): ventas por medio
--  de pago, ventas no-efectivo una por una, y gastos/pagos/compras/ingresos/cobros con Caja.
--  Sirve para cruzar cada diferencia con su causa (gasto mal cargado, venta en efectivo
--  registrada con otro medio, etc.). Resultado: copiar todo y pasárselo a Claude.
-- ════════════════════════════════════════════════════════════════════════════
SELECT
  to_char((c."abiertaEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires','YYYY-MM-DD HH24:MI') AS abre,
  to_char((c."cerradaEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires','MM-DD HH24:MI') AS cierra,
  s.nombre AS suc,
  c."montoApertura"::int AS fondo,
  c."montoCierreDeclarado"::int AS declarado,
  c."efectivoEsperado"::int AS esperado,
  c.diferencia::int AS dif,
  b.diferencia::int AS dif_original,
  c."cierreForzado" AS forzado,
  c."totalesPorMedioPago" AS por_medio,
  (SELECT json_agg(json_build_object('nro',t.nro,'hora',to_char((t.fecha AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires','HH24:MI'),'medio',t."medioPago",'total',t.total::int,'split',t."pagosSplit") ORDER BY t.fecha)
     FROM tickets t WHERE t."cajaSesionId"=c.id AND t.estado::text='EMITIDO'
       AND (t."medioPago"::text IS DISTINCT FROM 'EFECTIVO' OR t."pagosSplit" IS NOT NULL)) AS ventas_no_efectivo,
  (SELECT json_agg(json_build_object('id',g.id,'monto',g.monto::int,'cat',g.categoria,'desc',g.descripcion,'por',u.nombre,'cargado',to_char((g."creadoEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires','MM-DD HH24:MI')) ORDER BY g.monto DESC)
     FROM gastos g LEFT JOIN users u ON u.id=g."usuarioId"
     WHERE g."cajaSesionId"=c.id AND g."formaPago"::text='CAJA' AND g.activo) AS gastos_caja,
  (SELECT json_agg(json_build_object('id',p.id,'monto',p.monto::int)) FROM pagos_proveedor p WHERE p."cajaSesionId"=c.id AND p."formaPago"::text='CAJA') AS pagos_prov_caja,
  (SELECT json_agg(json_build_object('id',o.id,'total',o.total::int)) FROM ordenes_compra o WHERE o."cajaSesionId"=c.id AND o."formaPagoInterno"::text='CAJA' AND o.estado::text<>'CANCELADA') AS compras_caja,
  (SELECT json_agg(json_build_object('id',i.id,'monto',i.monto::int,'cat',i.categoria,'desc',i.descripcion)) FROM ingresos i WHERE i."cajaSesionId"=c.id AND i."formaPago"::text='CAJA' AND i.activo) AS ingresos_caja,
  (SELECT json_agg(json_build_object('id',pc.id,'monto',pc.monto::int)) FROM pagos_cliente pc WHERE pc."cajaSesionId"=c.id AND pc."formaPago"::text='CAJA') AS cobros_caja,
  c.id AS caja_id
FROM caja_sesiones c
JOIN tenants t ON t.id=c."tenantId" AND t.nombre ILIKE 'Tantien%'
LEFT JOIN sucursales s ON s.id=c."sucursalId"
LEFT JOIN caja_sesiones_backup_20261204 b ON b.id=c.id
WHERE c.estado::text='CERRADA' AND ABS(COALESCE(c.diferencia,0)) >= 1
ORDER BY c."abiertaEn";

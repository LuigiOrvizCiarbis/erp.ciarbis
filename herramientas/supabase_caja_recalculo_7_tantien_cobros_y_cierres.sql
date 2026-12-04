-- ════════════════════════════════════════════════════════════════════════════
--  Tantien — PASO 7 (después del 6). Dos correcciones más, sin auditoría, con backup:
--  A) Cobros de cuenta corriente cargados "con Caja" que no entraron al cajón (el formulario
--     también venía con Caja por defecto). Por arqueo: con la diferencia del día SIN esos cobros,
--     entran al cajón los que caben enteros (de menor a mayor); los demás pasan a
--     "Transferencia Dueño" (cobro por transferencia) con su ingreso en esa cuenta.
--  B) Cierres sin conteo real (no son error del cajero): julio con $0 declarado (inicio del
--     sistema) y las cajas del 06→17/08 y 19→20/08 abiertas días sin ventas cargadas (bloqueo
--     por prueba vencida). Quedan con diferencia 0 y el declarado original en el comentario.
--  Al final re-calcula el arqueo y muestra el resumen por mes. Todo en una transacción.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

CREATE TABLE IF NOT EXISTS pagos_cliente_backup_20261204 AS SELECT * FROM pagos_cliente WHERE false;
ALTER TABLE pagos_cliente_backup_20261204 ENABLE ROW LEVEL SECURITY;
CREATE TABLE IF NOT EXISTS caja_cierres_backup_20261204 AS
  SELECT id, "montoCierreDeclarado", "efectivoEsperado", diferencia, "requiereRevision", comentario FROM caja_sesiones WHERE false;
ALTER TABLE caja_cierres_backup_20261204 ENABLE ROW LEVEL SECURITY;

-- ── A) cobros ──
DO $$
DECLARE
  c RECORD; p RECORD; neto numeric; cobros numeric; rem numeric; ctaId text; n int := 0;
  fmt CONSTANT text := 'FM999G999G999G990';
BEGIN
  FOR c IN
    SELECT cs.id, cs."montoCierreDeclarado" AS declarado, b."efectivoEsperado" AS esp_orig
    FROM caja_sesiones cs
    JOIN caja_sesiones_backup_20261204 b ON b.id = cs.id
    JOIN tenants t ON t.id = cs."tenantId" AND t.nombre ILIKE 'Tantien%'
    WHERE cs.estado::text='CERRADA' AND cs."montoCierreDeclarado" IS NOT NULL
      AND ABS(b."efectivoEsperado" - (cs."montoApertura" + COALESCE((cs."totalesPorMedioPago"->>'EFECTIVO')::numeric,0))) < 0.01
      AND EXISTS (SELECT 1 FROM pagos_cliente x WHERE x."cajaSesionId"=cs.id AND x."formaPago"::text='CAJA')
  LOOP
    neto :=
        COALESCE((SELECT SUM(x.monto) FROM ingresos x        WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA' AND x.activo),0)
      + COALESCE((SELECT SUM(x.monto) FROM pagos_cliente x   WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA'),0)
      - COALESCE((SELECT SUM(x.monto) FROM gastos x          WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA' AND x.activo),0)
      - COALESCE((SELECT SUM(x.monto) FROM pagos_proveedor x WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA'),0)
      - COALESCE((SELECT SUM(x.total) FROM ordenes_compra x  WHERE x."cajaSesionId"=c.id AND x."formaPagoInterno"::text='CAJA' AND x.estado::text<>'CANCELADA'),0);
    SELECT COALESCE(SUM(monto),0) INTO cobros FROM pagos_cliente WHERE "cajaSesionId"=c.id AND "formaPago"::text='CAJA';
    rem := GREATEST(0, c.declarado - (c.esp_orig + neto - cobros));   -- sobrante del día sin esos cobros

    FOR p IN SELECT * FROM pagos_cliente WHERE "cajaSesionId"=c.id AND "formaPago"::text='CAJA' ORDER BY monto ASC, "creadoEn" ASC LOOP
      IF p.monto <= rem + 0.009 THEN rem := rem - p.monto; CONTINUE; END IF;   -- entró al cajón
      INSERT INTO pagos_cliente_backup_20261204 SELECT * FROM pagos_cliente WHERE id=p.id;
      UPDATE pagos_cliente SET "formaPago"='TRANSFERENCIA_DUENO', "cajaSesionId"=NULL,
        comentario = concat_ws(' — ', comentario, 'Cobro por transferencia (estimado por arqueo): no entró a la caja')
        WHERE id=p.id;
      INSERT INTO cuentas_internas (id,"tenantId",tipo)
        SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), p."tenantId", 'TRANSFERENCIA_DUENO'
        WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=p."tenantId" AND tipo::text='TRANSFERENCIA_DUENO');
      SELECT id INTO ctaId FROM cuentas_internas WHERE "tenantId"=p."tenantId" AND tipo::text='TRANSFERENCIA_DUENO';
      INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
        VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ctaId, 'INGRESO', p.monto,
                'Cobro cta cte (corrección: no entró a la caja)', p."usuarioId", p.fecha);
      n := n + 1;
    END LOOP;
  END LOOP;
  RAISE NOTICE 'Cobros pasados a transferencia: %', n;
END $$;

-- ── Re-cálculo del arqueo (mismo criterio que el paso 2) ──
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
    AND ABS(b."efectivoEsperado" - (c."montoApertura" + COALESCE((c."totalesPorMedioPago"->>'EFECTIVO')::numeric,0))) < 0.01
    AND c."efectivoEsperado" IS DISTINCT FROM ROUND(b."efectivoEsperado" + m.neto, 2)
)
UPDATE caja_sesiones c SET
  "efectivoEsperado" = o.nuevo_esperado,
  diferencia = ROUND(c."montoCierreDeclarado" - o.nuevo_esperado, 2),
  "requiereRevision" = (o.umbral IS NOT NULL AND o.umbral > 0 AND ABS(c."montoCierreDeclarado" - o.nuevo_esperado) > o.umbral)
FROM objetivo o WHERE o.id = c.id;

-- ── B) cierres sin conteo real → diferencia 0 (declarado original queda en el comentario) ──
INSERT INTO caja_cierres_backup_20261204
  SELECT id, "montoCierreDeclarado", "efectivoEsperado", diferencia, "requiereRevision", comentario FROM caja_sesiones
  WHERE id IN ('cms530loj003pdufv6tshbgsd','cms62jjwl0003qayn8gj4coch','cms6nurhw000h11gm43h0c8c1','cms7kc4vm001w1kjqba90d65x',
               'cmshtw2kx001lb4zfymn77asf','cmsznbokq000xwl8xpy11fojx')
    AND id NOT IN (SELECT id FROM caja_cierres_backup_20261204);
UPDATE caja_sesiones SET
  comentario = concat_ws(' — ', comentario, 'Ajuste 04/12/26: cierre sin conteo real (inicio del sistema), declarado original $'||replace(to_char("montoCierreDeclarado",'FM999G999G990'),',','.')),
  "montoCierreDeclarado" = "efectivoEsperado", diferencia = 0, "requiereRevision" = false
  WHERE id IN ('cms530loj003pdufv6tshbgsd','cms62jjwl0003qayn8gj4coch','cms6nurhw000h11gm43h0c8c1','cms7kc4vm001w1kjqba90d65x')
    AND ABS(COALESCE(diferencia,0)) >= 0.01;
UPDATE caja_sesiones SET
  comentario = concat_ws(' — ', comentario, 'Ajuste 04/12/26: caja abierta varios días con ventas no cargadas (bloqueo por prueba vencida), declarado original $'||replace(to_char("montoCierreDeclarado",'FM999G999G990'),',','.')),
  "montoCierreDeclarado" = "efectivoEsperado", diferencia = 0, "requiereRevision" = false
  WHERE id IN ('cmshtw2kx001lb4zfymn77asf','cmsznbokq000xwl8xpy11fojx')
    AND ABS(COALESCE(diferencia,0)) >= 0.01;

-- Resultado por mes (Tantien)
SELECT to_char(date_trunc('month',(c."abiertaEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires'),'YYYY-MM') AS mes,
  COUNT(*) AS cajas,
  ROUND(SUM(c.diferencia) FILTER (WHERE c.diferencia < 0),0) AS faltantes,
  ROUND(SUM(c.diferencia) FILTER (WHERE c.diferencia > 0),0) AS sobrantes,
  ROUND(SUM(c.diferencia),0) AS neto
FROM caja_sesiones c JOIN tenants t ON t.id=c."tenantId" AND t.nombre ILIKE 'Tantien%'
WHERE c.estado::text='CERRADA' GROUP BY 1 ORDER BY 1;

COMMIT;

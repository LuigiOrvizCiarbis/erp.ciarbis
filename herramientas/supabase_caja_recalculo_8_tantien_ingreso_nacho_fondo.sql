-- ════════════════════════════════════════════════════════════════════════════
--  Tantien — PASO 8: el ingreso "nacho dejo" de $160.000 del 03/11 fue un ingreso de Nacho al
--  FONDO, no a la caja (confirmado por el usuario 04/12/26). Se pasa a Fondo (con su ingreso en
--  el Fondo) y después se vuelve a correr el paso 6 completo, que re-estima los gastos sin
--  reparto de esa caja (ej. "monky" $32.000) con el arqueo ya correcto y re-calcula todo.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;
CREATE TABLE IF NOT EXISTS ingresos_backup_20261204 AS SELECT * FROM ingresos WHERE false;
ALTER TABLE ingresos_backup_20261204 ENABLE ROW LEVEL SECURITY;

DO $$ DECLARE i ingresos%ROWTYPE; ctaId text; BEGIN
  SELECT * INTO i FROM ingresos WHERE id='cmw0zo5q600z071fb3lacvxgj' AND "formaPago"::text='CAJA';
  IF NOT FOUND THEN RAISE NOTICE 'Ingreso de Nacho ya corregido'; RETURN; END IF;
  INSERT INTO ingresos_backup_20261204 SELECT * FROM ingresos WHERE id=i.id;
  UPDATE ingresos SET "formaPago"='FONDO', "cajaSesionId"=NULL,
    descripcion=concat_ws(' — ', descripcion, 'Corrección 04/12/26: ingreso de Nacho al Fondo, no a la caja')
    WHERE id=i.id;
  INSERT INTO cuentas_internas (id,"tenantId",tipo)
    SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), i."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=i."tenantId" AND tipo::text='FONDO');
  SELECT id INTO ctaId FROM cuentas_internas WHERE "tenantId"=i."tenantId" AND tipo::text='FONDO';
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
    VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ctaId, 'INGRESO', i.monto, 'Ingreso: '||i.categoria, i."usuarioId", i.fecha);
  RAISE NOTICE 'Ingreso de Nacho pasado a Fondo';
END $$;
COMMIT;

-- ═══════════════ A continuación, el PASO 6 completo (re-estimación + re-cálculo + resumen) ═══════════════
-- ════════════════════════════════════════════════════════════════════════════
--  Tantien — PASO 6 (correr DESPUÉS del paso 5): gastos cargados enteros "con Caja" SIN reparto
--  escrito. Se estima cuánto salió del cajón con el arqueo del día (decisión del dueño, 04/12/26):
--   · se calcula la diferencia del día como si esos gastos NO hubieran salido del cajón;
--   · si quedaba faltante, esa plata es la que salió: se asigna a esos gastos empezando por los
--     más chicos (compras del día en efectivo); lo que no entra pasa a Fondo;
--   · si no quedaba faltante, ninguno salió del cajón: pasan enteros a Fondo.
--  Cada parte a Fondo lleva su egreso en el Fondo (como "➗ Dividir pago" de la app) y la nota
--  "reparto estimado por arqueo". Sin auditoría. Backup en gastos_backup_20261204 (el del paso 5).
--  Después re-calcula el arqueo. Se puede correr de nuevo sin duplicar. Todo en una transacción.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

CREATE TABLE IF NOT EXISTS gastos_backup_20261204 AS SELECT * FROM gastos WHERE false;
ALTER TABLE gastos_backup_20261204 ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  c RECORD; g RECORD;
  neto numeric; unk numeric; difsin numeric; need numeric; part numeric; resto numeric;
  fondoId text; nGastos int := 0;
  fmt CONSTANT text := 'FM999G999G999G990';
BEGIN
  FOR c IN
    SELECT cs.id, cs."tenantId", cs."montoCierreDeclarado" AS declarado, b."efectivoEsperado" AS esp_orig
    FROM caja_sesiones cs
    JOIN caja_sesiones_backup_20261204 b ON b.id = cs.id
    JOIN tenants t ON t.id = cs."tenantId" AND t.nombre ILIKE 'Tantien%'
    WHERE cs.estado::text = 'CERRADA' AND cs."montoCierreDeclarado" IS NOT NULL
      AND ABS(b."efectivoEsperado" - (cs."montoApertura" + COALESCE((cs."totalesPorMedioPago"->>'EFECTIVO')::numeric, 0))) < 0.01
  LOOP
    neto :=
        COALESCE((SELECT SUM(x.monto) FROM ingresos x        WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA' AND x.activo),0)
      + COALESCE((SELECT SUM(x.monto) FROM pagos_cliente x   WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA'),0)
      - COALESCE((SELECT SUM(x.monto) FROM gastos x          WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA' AND x.activo),0)
      - COALESCE((SELECT SUM(x.monto) FROM pagos_proveedor x WHERE x."cajaSesionId"=c.id AND x."formaPago"::text='CAJA'),0)
      - COALESCE((SELECT SUM(x.total) FROM ordenes_compra x  WHERE x."cajaSesionId"=c.id AND x."formaPagoInterno"::text='CAJA' AND x.estado::text<>'CANCELADA'),0);
    -- gastos "sin dato": enteros en Caja y que no pasaron por ningún reparto
    SELECT COALESCE(SUM(monto),0) INTO unk FROM gastos
      WHERE "cajaSesionId"=c.id AND "formaPago"::text='CAJA' AND activo AND COALESCE(descripcion,'') NOT LIKE '%Pago dividido%';
    IF unk = 0 THEN CONTINUE; END IF;
    difsin := c.declarado - (c.esp_orig + neto + unk);   -- diferencia si ninguno hubiera salido del cajón
    need := GREATEST(0, -difsin);                         -- plata que sí salió del cajón

    FOR g IN SELECT * FROM gastos
      WHERE "cajaSesionId"=c.id AND "formaPago"::text='CAJA' AND activo AND COALESCE(descripcion,'') NOT LIKE '%Pago dividido%'
      ORDER BY monto ASC, "creadoEn" ASC
    LOOP
      part := LEAST(g.monto, need);
      need := need - part;
      resto := g.monto - part;
      IF resto < 0.01 THEN CONTINUE; END IF;              -- salió entero del cajón: queda como está

      INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id = g.id;
      nGastos := nGastos + 1;

      IF part >= 0.01 THEN
        UPDATE gastos SET monto = part,
          "montoUSD" = CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*part/g.monto,2) END,
          descripcion = concat_ws(' — ', descripcion, 'Pago dividido (reparto estimado por arqueo): Caja $'||replace(to_char(part,fmt),',','.')||' + Fondo $'||replace(to_char(resto,fmt),',','.')||' (total $'||replace(to_char(g.monto,fmt),',','.')||')')
          WHERE id = g.id;
        INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
        VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
          concat_ws(' — ', g.descripcion, 'Pago dividido (reparto estimado por arqueo): Caja $'||replace(to_char(part,fmt),',','.')||' + Fondo $'||replace(to_char(resto,fmt),',','.')||' (total $'||replace(to_char(g.monto,fmt),',','.')||')'),
          resto, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
          CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*resto/g.monto,2) END);
      ELSE
        UPDATE gastos SET "formaPago"='FONDO', "cajaSesionId"=NULL,
          descripcion = concat_ws(' — ', descripcion, 'Pago dividido (reparto estimado por arqueo): Fondo $'||replace(to_char(g.monto,fmt),',','.')||' — no salió de la caja')
          WHERE id = g.id;
      END IF;

      INSERT INTO cuentas_internas (id,"tenantId",tipo)
        SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
        WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
      SELECT id INTO fondoId FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO';
      INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
        VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), fondoId, 'EGRESO', resto, 'Gasto: '||g.categoria, g."usuarioId", g.fecha);
    END LOOP;
  END LOOP;
  RAISE NOTICE 'Gastos repartidos por arqueo: %', nGastos;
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
    -- solo las que se cerraron con la fórmula vieja (esperado original = fondo + efectivo)
    AND ABS(b."efectivoEsperado" - (c."montoApertura" + COALESCE((c."totalesPorMedioPago"->>'EFECTIVO')::numeric,0))) < 0.01
    AND c."efectivoEsperado" IS DISTINCT FROM ROUND(b."efectivoEsperado" + m.neto, 2)
)
UPDATE caja_sesiones c SET
  "efectivoEsperado" = o.nuevo_esperado,
  diferencia = ROUND(c."montoCierreDeclarado" - o.nuevo_esperado, 2),
  "requiereRevision" = (o.umbral IS NOT NULL AND o.umbral > 0 AND ABS(c."montoCierreDeclarado" - o.nuevo_esperado) > o.umbral)
FROM objetivo o WHERE o.id = c.id;

-- Resultado por mes (Tantien): faltantes y sobrantes que quedan
SELECT to_char(date_trunc('month',(c."abiertaEn" AT TIME ZONE 'UTC') AT TIME ZONE 'America/Argentina/Buenos_Aires'),'YYYY-MM') AS mes,
  COUNT(*) AS cajas,
  ROUND(SUM(c.diferencia) FILTER (WHERE c.diferencia < 0),0) AS faltantes,
  ROUND(SUM(c.diferencia) FILTER (WHERE c.diferencia > 0),0) AS sobrantes,
  ROUND(SUM(c.diferencia),0) AS neto
FROM caja_sesiones c JOIN tenants t ON t.id=c."tenantId" AND t.nombre ILIKE 'Tantien%'
WHERE c.estado::text='CERRADA' GROUP BY 1 ORDER BY 1;

COMMIT;

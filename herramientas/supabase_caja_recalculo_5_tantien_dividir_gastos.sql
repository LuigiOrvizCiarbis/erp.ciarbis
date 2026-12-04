-- ════════════════════════════════════════════════════════════════════════════
--  Tantien — PASO 5: dividir gastos cargados enteros "con Caja" según el reparto que se
--  anotó en la descripción (antes no existía el pago dividido). Igual que hace hoy la app con
--  "➗ Dividir pago": la parte de caja queda en el gasto original; cada otra parte es un gasto
--  nuevo (Fondo / Transferencia Dueño) con su egreso en esa cuenta. Sin auditoría.
--  Después re-corre el recálculo del arqueo (mismo criterio que el paso 2, desde el backup).
--  Backup de los gastos tocados en gastos_backup_20261204. Todo en una transacción.
-- ════════════════════════════════════════════════════════════════════════════
BEGIN;

CREATE TABLE IF NOT EXISTS gastos_backup_20261204 AS SELECT * FROM gastos WHERE false;
ALTER TABLE gastos_backup_20261204 ENABLE ROW LEVEL SECURITY;


-- 01/09 LG: "108000 fondo 32000 caja"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmtit5ldh00bk114i565bi0gy' AND "formaPago"::text='CAJA' AND monto=140000;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmtit5ldh00bk114i565bi0gy'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmtit5ldh00bk114i565bi0gy';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $32.000 + Fondo $108.000 (total $140.000)'), 108000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*108000/140000,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 108000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=32000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*32000/140000,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $32.000 + Fondo $108.000 (total $140.000)') WHERE id='cmtit5ldh00bk114i565bi0gy';
END $$;

-- 03/09 salice: "de la cajita" (cajita = fondo)
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmtllbrkn004h136xn2fwg4b3' AND "formaPago"::text='CAJA' AND monto=30000;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmtllbrkn004h136xn2fwg4b3'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmtllbrkn004h136xn2fwg4b3';
  UPDATE gastos SET monto=30000, "formaPago"='FONDO', "cajaSesionId"=NULL,
    "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*30000/30000,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Fondo $30.000 (total $30.000)') WHERE id='cmtllbrkn004h136xn2fwg4b3';
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 30000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
END $$;

-- 04/09 alimentos naturales: "30000 de la caja 29000 fondo"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmtn23lno00bqhjsyryloih7n' AND "formaPago"::text='CAJA' AND monto=59000;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmtn23lno00bqhjsyryloih7n'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmtn23lno00bqhjsyryloih7n';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $30.000 + Fondo $29.000 (total $59.000)'), 29000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*29000/59000,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 29000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=30000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*30000/59000,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $30.000 + Fondo $29.000 (total $59.000)') WHERE id='cmtn23lno00bqhjsyryloih7n';
END $$;

-- 22/09 Diego: "41000 mio. 13800 fondo"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmucrowyf01i9kze7g3je4a01' AND "formaPago"::text='CAJA' AND monto=54800;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmucrowyf01i9kze7g3je4a01'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmucrowyf01i9kze7g3je4a01';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Fondo $13.800 + Transferencia Dueño $41.000 (total $54.800)'), 41000, g.fecha, 'TRANSFERENCIA_DUENO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*41000/54800,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'TRANSFERENCIA_DUENO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='TRANSFERENCIA_DUENO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 41000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='TRANSFERENCIA_DUENO';
  UPDATE gastos SET monto=13800, "formaPago"='FONDO', "cajaSesionId"=NULL,
    "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*13800/54800,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Fondo $13.800 + Transferencia Dueño $41.000 (total $54.800)') WHERE id='cmucrowyf01i9kze7g3je4a01';
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 13800, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
END $$;

-- 06/10 LG: "$50 mil caja" (resto fondo)
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmuwxzdhf00eqeyu9ax2qoaqa' AND "formaPago"::text='CAJA' AND monto=70000;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmuwxzdhf00eqeyu9ax2qoaqa'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmuwxzdhf00eqeyu9ax2qoaqa';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $50.000 + Fondo $20.000 (total $70.000)'), 20000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*20000/70000,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 20000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=50000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*50000/70000,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $50.000 + Fondo $20.000 (total $70.000)') WHERE id='cmuwxzdhf00eqeyu9ax2qoaqa';
END $$;

-- 16/10 tazz: "50000 fondo 27000 caja"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmvb50u6e00bqlzwqen8ovozs' AND "formaPago"::text='CAJA' AND monto=77300;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmvb50u6e00bqlzwqen8ovozs'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmvb50u6e00bqlzwqen8ovozs';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $27.300 + Fondo $50.000 (total $77.300)'), 50000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*50000/77300,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 50000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=27300, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*27300/77300,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $27.300 + Fondo $50.000 (total $77.300)') WHERE id='cmvb50u6e00bqlzwqen8ovozs';
END $$;

-- 16/10 salice: "20000 caja" (resto fondo)
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmvb553gv00bwlzwqukceg1f0' AND "formaPago"::text='CAJA' AND monto=48300;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmvb553gv00bwlzwqukceg1f0'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmvb553gv00bwlzwqukceg1f0';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $20.000 + Fondo $28.300 (total $48.300)'), 28300, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*28300/48300,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 28300, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=20000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*20000/48300,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $20.000 + Fondo $28.300 (total $48.300)') WHERE id='cmvb553gv00bwlzwqukceg1f0';
END $$;

-- 20/10 La Francia: "27000 cajita 11800 caja"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmvgps75z00jg4ea0ej3ppu1s' AND "formaPago"::text='CAJA' AND monto=38800;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmvgps75z00jg4ea0ej3ppu1s'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmvgps75z00jg4ea0ej3ppu1s';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $11.800 + Fondo $27.000 (total $38.800)'), 27000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*27000/38800,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 27000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=11800, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*11800/38800,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $11.800 + Fondo $27.000 (total $38.800)') WHERE id='cmvgps75z00jg4ea0ej3ppu1s';
END $$;

-- 28/10 LG: "40000 caja resto fondo"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmvs819h800oep4z2kverdfi8' AND "formaPago"::text='CAJA' AND monto=207150;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmvs819h800oep4z2kverdfi8'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmvs819h800oep4z2kverdfi8';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $40.000 + Fondo $167.150 (total $207.150)'), 167150, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*167150/207150,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 167150, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=40000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*40000/207150,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $40.000 + Fondo $167.150 (total $207.150)') WHERE id='cmvs819h800oep4z2kverdfi8';
END $$;

-- 29/10 salice: "40000 caja resto fondo"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmvtmj6n1014up4z2t6tvkxcl' AND "formaPago"::text='CAJA' AND monto=81700;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmvtmj6n1014up4z2t6tvkxcl'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmvtmj6n1014up4z2t6tvkxcl';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $40.000 + Fondo $41.700 (total $81.700)'), 41700, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*41700/81700,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 41700, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=40000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*40000/81700,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $40.000 + Fondo $41.700 (total $81.700)') WHERE id='cmvtmj6n1014up4z2t6tvkxcl';
END $$;

-- 05/11 LG: "109000 fondo 40000 caja"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmw3vbrd500cz9hccs3fm49h8' AND "formaPago"::text='CAJA' AND monto=149000;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmw3vbrd500cz9hccs3fm49h8'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmw3vbrd500cz9hccs3fm49h8';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $40.000 + Fondo $109.000 (total $149.000)'), 109000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*109000/149000,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 109000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=40000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*40000/149000,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $40.000 + Fondo $109.000 (total $149.000)') WHERE id='cmw3vbrd500cz9hccs3fm49h8';
END $$;

-- 17/11 Puerto Sano: "PAGUE 12000 DE LA CAJA"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmwkv0dve00ba12unlaln5t9g' AND "formaPago"::text='CAJA' AND monto=55700;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmwkv0dve00ba12unlaln5t9g'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmwkv0dve00ba12unlaln5t9g';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $12.000 + Fondo $43.700 (total $55.700)'), 43700, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*43700/55700,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 43700, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  UPDATE gastos SET monto=12000, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*12000/55700,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $12.000 + Fondo $43.700 (total $55.700)') WHERE id='cmwkv0dve00ba12unlaln5t9g';
END $$;

-- 01/12 shaddai: "170mil nacho 121 mil fondo 10 mil caja"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmx4u4adv000o127kd1978sn3' AND "formaPago"::text='CAJA' AND monto=301030;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmx4u4adv000o127kd1978sn3'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmx4u4adv000o127kd1978sn3';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $10.030 + Fondo $121.000 + Transferencia Dueño $170.000 (total $301.030)'), 121000, g.fecha, 'FONDO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*121000/301030,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 121000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Caja $10.030 + Fondo $121.000 + Transferencia Dueño $170.000 (total $301.030)'), 170000, g.fecha, 'TRANSFERENCIA_DUENO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*170000/301030,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'TRANSFERENCIA_DUENO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='TRANSFERENCIA_DUENO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 170000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='TRANSFERENCIA_DUENO';
  UPDATE gastos SET monto=10030, "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*10030/301030,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Caja $10.030 + Fondo $121.000 + Transferencia Dueño $170.000 (total $301.030)') WHERE id='cmx4u4adv000o127kd1978sn3';
END $$;

-- 02/12 koko: "90000 mio 36000 fondo"
DO $$ DECLARE g gastos%ROWTYPE; BEGIN
  SELECT * INTO g FROM gastos WHERE id='cmx669ogg0002e599nluos9e2' AND "formaPago"::text='CAJA' AND monto=126000;
  IF NOT FOUND THEN RAISE NOTICE 'salteado (ya corregido o cambiado): cmx669ogg0002e599nluos9e2'; RETURN; END IF;
  INSERT INTO gastos_backup_20261204 SELECT * FROM gastos WHERE id='cmx669ogg0002e599nluos9e2';
  INSERT INTO gastos (id,"tenantId",categoria,descripcion,monto,fecha,"formaPago","cajaSesionId","usuarioId","creadoEn",activo,area,"empleadoId","servicioContratadoId","sucursalId","cotizacionTipo","cotizacionValor","montoUSD")
  VALUES ('c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", g.categoria,
    concat_ws(' — ', g.descripcion, 'Pago dividido: Fondo $36.000 + Transferencia Dueño $90.000 (total $126.000)'), 90000, g.fecha, 'TRANSFERENCIA_DUENO', NULL, g."usuarioId", g."creadoEn", g.activo, g.area, g."empleadoId", g."servicioContratadoId", g."sucursalId", g."cotizacionTipo", g."cotizacionValor",
    CASE WHEN g."montoUSD" IS NULL THEN NULL ELSE ROUND(g."montoUSD"*90000/126000,2) END);
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'TRANSFERENCIA_DUENO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='TRANSFERENCIA_DUENO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 90000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='TRANSFERENCIA_DUENO';
  UPDATE gastos SET monto=36000, "formaPago"='FONDO', "cajaSesionId"=NULL,
    "montoUSD"=CASE WHEN "montoUSD" IS NULL THEN NULL ELSE ROUND("montoUSD"*36000/126000,2) END,
    descripcion=concat_ws(' — ', descripcion, 'Pago dividido: Fondo $36.000 + Transferencia Dueño $90.000 (total $126.000)') WHERE id='cmx669ogg0002e599nluos9e2';
  INSERT INTO cuentas_internas (id,"tenantId",tipo) SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), g."tenantId", 'FONDO'
    WHERE NOT EXISTS (SELECT 1 FROM cuentas_internas WHERE "tenantId"=g."tenantId" AND tipo::text='FONDO');
  INSERT INTO movimientos_cuenta_interna (id,"cuentaId",tipo,monto,concepto,"usuarioId",fecha)
  SELECT 'c'||substr(md5(random()::text||clock_timestamp()::text),1,24), ci.id, 'EGRESO', 36000, 'Gasto: '||g.categoria, g."usuarioId", g.fecha
    FROM cuentas_internas ci WHERE ci."tenantId"=g."tenantId" AND ci.tipo::text='FONDO';
END $$;

-- ── Re-cálculo del arqueo de las cajas (mismo criterio que el paso 2) ──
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

SELECT COUNT(*) AS gastos_divididos FROM gastos_backup_20261204;
COMMIT;

-- Para volver atrás los gastos (solo si hiciera falta): restaurar desde gastos_backup_20261204,
-- borrar los gastos nuevos con descripción 'Pago dividido' creados hoy y sus movimientos, y re-correr el paso 2.

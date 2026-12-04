// ─────────────────────────────────────────────────────────────
//  Rutas: /api/v1/gastos, /api/v1/cuentas-internas
//  Punto 6 del pedido 2026-08-06: gastos, Fondo, Transferencia Dueño — ver
//  project_nexoerp_roadmap_20260806 en memoria del asistente para el contexto completo.
// ─────────────────────────────────────────────────────────────

import { z } from 'zod'
import { parcial } from '../../lib/zodUtil.js'
import { prisma } from '../../lib/prisma.js'
import { asegurarCuentaInterna, saldoCuentaInterna, registrarMovimientoCuentaInterna, validarCajaParaPago } from '../../lib/cuentasInternas.js'
import { tituloCase } from '../../lib/textUtils.js'
import { snapshotCotizacion } from '../../lib/cotizacion.js'
import { registrarAuditoria } from '../../lib/auditoria.js'

const servicioContratadoSchema = z.object({
  nombre: z.string().min(1),
})

// Prisma exige DateTime completo (ISO-8601 con hora) — <input type="datetime-local"> del
// frontend manda "AAAA-MM-DDTHH:mm" sin segundos/timezone, así que se completa acá antes de
// llegar a cualquier prisma.create/update (mismo criterio que normalizarFechaISO en productos.js).
function normalizarFechaISO(v) {
  if (!v) return undefined
  if (/^\d{4}-\d{2}-\d{2}$/.test(v)) return `${v}T00:00:00.000Z`
  if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(v)) return `${v}:00.000Z`
  return v
}

const gastoSchema = z.object({
  categoria: z.string().min(1),
  descripcion: z.string().optional(),
  monto: z.number().positive(),
  fecha: z.string().optional().transform(normalizarFechaISO), // opcional — si no viene, Prisma usa @default(now())
  formaPago: z.enum(['CAJA', 'FONDO', 'TRANSFERENCIA_DUENO']),
  cajaSesionId: z.string().optional(),
  area: z.enum(['PRODUCTO', 'SERVICIO', 'GENERAL']).optional(),
  sucursalId: z.string().nullable().optional(),
  empleadoId: z.string().nullable().optional(),
  servicioContratadoId: z.string().nullable().optional(),
  activo: z.boolean().optional(), // permite reactivar un gasto pausado vía PUT
  cotizacionOverride: z.object({ tipo: z.string(), valor: z.number().positive() }).optional(),
  pagos: z.array(z.object({ formaPago: z.enum(['CAJA', 'FONDO', 'TRANSFERENCIA_DUENO']), monto: z.number().positive() })).min(2).max(3).optional(), // pago dividido
})

// Ingreso manual (Feature 3b) — espejo exacto de gastoSchema para el lado "Haber": ingresos
// que no vienen de una venta (Ticket) ni de un cobro de plan (PagoPlanCliente).
const ingresoSchema = z.object({
  categoria: z.string().min(1),
  descripcion: z.string().optional(),
  monto: z.number().positive(),
  fecha: z.string().optional().transform(normalizarFechaISO),
  formaPago: z.enum(['CAJA', 'FONDO', 'TRANSFERENCIA_DUENO']),
  cajaSesionId: z.string().optional(),
  area: z.enum(['PRODUCTO', 'SERVICIO', 'GENERAL']).optional(),
  sucursalId: z.string().nullable().optional(),
  clienteId: z.string().nullable().optional(),
  activo: z.boolean().optional(),
  cotizacionOverride: z.object({ tipo: z.string(), valor: z.number().positive() }).optional(),
  pagos: z.array(z.object({ formaPago: z.enum(['CAJA', 'FONDO', 'TRANSFERENCIA_DUENO']), monto: z.number().positive() })).min(2).max(3).optional(), // pago dividido
})

// ── Alta / edición de Gasto e Ingreso (espejos) ──────────────────────────────
// Gasto: sale plata (EGRESO de Fondo/Transferencia, o del cajón si es CAJA).
// Ingreso: entra plata (INGRESO). La caja no lleva movimientos propios: el cierre suma/resta
// los registros con formaPago CAJA + cajaSesionId (ver lib/cajaMovimientos.js).
const MOV_CFG = {
  gasto: { model: 'gasto', schema: gastoSchema, mov: 'EGRESO', contra: 'INGRESO', label: 'Gasto', noEncontrado: 'Gasto no encontrado.' },
  ingreso: { model: 'ingreso', schema: ingresoSchema, mov: 'INGRESO', contra: 'EGRESO', label: 'Ingreso', noEncontrado: 'Ingreso no encontrado.' },
}
const FORMA_LABEL = { CAJA: 'Caja', FONDO: 'Fondo', TRANSFERENCIA_DUENO: 'Transferencia Dueño' }
const errResp = (reply, status, error, message) => reply.status(status).send({ error, message })
const fmtArs = (n) => '$' + Number(n).toLocaleString('es-AR', { maximumFractionDigits: 2 })

// Pago dividido (body.pagos, 2-3 partes de distinta forma de pago): se guarda un registro por
// parte, con la misma categoría y la descripción indicando el reparto — así el arqueo de caja,
// el saldo del Fondo y el libro contable cuadran sin lógica extra.
async function crearMovContable(kind, req, reply) {
  const cfg = MOV_CFG[kind]
  const body = cfg.schema.safeParse(req.body)
  if (!body.success) return errResp(reply, 400, 'validation_error', body.error.issues[0].message)
  const { formaPago, cajaSesionId, activo, cotizacionOverride, pagos, ...data } = body.data

  const partes = pagos?.length ? pagos : [{ formaPago, monto: data.monto }]
  if (pagos?.length) {
    const suma = Math.round(pagos.reduce((s, p) => s + p.monto, 0) * 100) / 100
    if (Math.abs(suma - data.monto) > 0.009) return errResp(reply, 400, 'validation_error', `Las partes suman ${fmtArs(suma)} y el total es ${fmtArs(data.monto)}.`)
    if (new Set(pagos.map(p => p.formaPago)).size !== pagos.length) return errResp(reply, 400, 'validation_error', 'Cada parte tiene que ser de una forma de pago distinta.')
  }
  if (req.user.rol !== 'ADMIN' && partes.some(p => p.formaPago !== 'CAJA')) {
    return errResp(reply, 403, 'forbidden', 'Solo un admin puede usar el Fondo o Transferencia Dueño.')
  }
  let caja = null
  if (partes.some(p => p.formaPago === 'CAJA')) {
    try { caja = await validarCajaParaPago(req, cajaSesionId) }
    catch (e) { return reply.status(e.status || 500).send(e.body || { error: 'error', message: e.message }) }
  }
  const detalleSplit = partes.length > 1
    ? 'Pago dividido: ' + partes.map(p => FORMA_LABEL[p.formaPago] + ' ' + fmtArs(p.monto)).join(' + ') + ' (total ' + fmtArs(data.monto) + ')'
    : null
  const descripcion = detalleSplit ? [data.descripcion, detalleSplit].filter(Boolean).join(' — ') : data.descripcion

  const cots = await Promise.all(partes.map(p => snapshotCotizacion(req.tenantId, p.monto, cotizacionOverride)))
  const creados = await prisma.$transaction(async (tx) => {
    const out = []
    for (let k = 0; k < partes.length; k++) {
      const p = partes[k]
      out.push(await tx[cfg.model].create({
        data: { tenantId: req.tenantId, usuarioId: req.user.id, ...data, descripcion, monto: p.monto, formaPago: p.formaPago, cajaSesionId: p.formaPago === 'CAJA' ? caja.id : null, ...cots[k] },
      }))
      if (p.formaPago !== 'CAJA') {
        await registrarMovimientoCuentaInterna({
          tenantId: req.tenantId, tipoCuenta: p.formaPago, tipoMovimiento: cfg.mov,
          monto: p.monto, concepto: cfg.label + ': ' + data.categoria, usuarioId: req.user.id,
        }, tx)
      }
    }
    return out
  })
  return reply.status(201).send({ ...creados[0], partes: creados })
}

// Edición: los campos descriptivos se cambian libres; forma de pago / monto / caja revierten lo
// movido en la cuenta anterior (Fondo/Transferencia) y lo aplican en la nueva, con auditoría.
async function editarMovContable(kind, req, reply) {
  const cfg = MOV_CFG[kind]
  const body = parcial(cfg.schema).safeParse(req.body)
  if (!body.success) return errResp(reply, 400, 'validation_error', body.error.issues[0].message)
  const { formaPago, cajaSesionId, pagos, cotizacionOverride, ...data } = body.data
  const actual = await prisma[cfg.model].findFirst({ where: { id: req.params.id, tenantId: req.tenantId } })
  if (!actual) return errResp(reply, 404, 'not_found', cfg.noEncontrado)

  const montoAntes = Number(actual.monto)
  const nuevaForma = formaPago || actual.formaPago
  const nuevoMonto = data.monto != null ? data.monto : montoAntes
  const nuevaCajaId = nuevaForma === 'CAJA' ? (cajaSesionId || (actual.formaPago === 'CAJA' ? actual.cajaSesionId : null)) : null
  const cambiaPago = nuevaForma !== actual.formaPago || Math.abs(nuevoMonto - montoAntes) > 0.009 || nuevaCajaId !== actual.cajaSesionId

  if (!cambiaPago) {
    const { monto, ...resto } = data
    await prisma[cfg.model].update({ where: { id: actual.id }, data: resto })
    return prisma[cfg.model].findUnique({ where: { id: actual.id } })
  }

  if (!actual.activo) return errResp(reply, 409, 'inactivo', 'Reactivalo antes de cambiar la forma de pago o el monto.')
  if (req.user.rol !== 'ADMIN' && (nuevaForma !== 'CAJA' || actual.formaPago !== 'CAJA')) {
    return errResp(reply, 403, 'forbidden', 'Solo un admin puede mover plata del Fondo o Transferencia Dueño.')
  }
  // Si era de una caja ya cerrada se permite corregirlo (caso real: gastos pagados con Fondo
  // cargados como Caja): el arqueo guardado de ese día no se recalcula y queda la auditoría.
  // Lo que no se puede es dejarlo en Caja con otro monto si esa caja ya cerró.
  if (nuevaForma === 'CAJA' && nuevaCajaId === actual.cajaSesionId && actual.cajaSesionId) {
    const cajaVieja = await prisma.cajaSesion.findFirst({ where: { id: actual.cajaSesionId, tenantId: req.tenantId }, select: { estado: true } })
    if (cajaVieja && cajaVieja.estado === 'CERRADA') {
      return errResp(reply, 409, 'caja_cerrada', 'Esa caja ya se cerró: no se puede cambiar el monto que salió de ella. Podés pasarlo a Fondo/Transferencia o cargar un ajuste.')
    }
  } else if (nuevaForma === 'CAJA') {
    if (!nuevaCajaId) return errResp(reply, 400, 'validation_error', 'No hay una caja abierta de la que salga la plata.')
    try { await validarCajaParaPago(req, nuevaCajaId) }
    catch (e) { return reply.status(e.status || 500).send(e.body || { error: 'error', message: e.message }) }
  }

  const categoria = data.categoria || actual.categoria
  const cotVal = actual.cotizacionValor != null ? Number(actual.cotizacionValor) : null
  const actualizado = await prisma.$transaction(async (tx) => {
    if (actual.formaPago !== 'CAJA') {
      await registrarMovimientoCuentaInterna({
        tenantId: req.tenantId, tipoCuenta: actual.formaPago, tipoMovimiento: cfg.contra,
        monto: montoAntes, concepto: 'Corrección ' + cfg.label.toLowerCase() + ': ' + categoria, usuarioId: req.user.id,
      }, tx)
    }
    if (nuevaForma !== 'CAJA') {
      await registrarMovimientoCuentaInterna({
        tenantId: req.tenantId, tipoCuenta: nuevaForma, tipoMovimiento: cfg.mov,
        monto: nuevoMonto, concepto: cfg.label + ': ' + categoria + ' (corregido)', usuarioId: req.user.id,
      }, tx)
    }
    return tx[cfg.model].update({
      where: { id: actual.id },
      data: {
        ...data, monto: nuevoMonto, formaPago: nuevaForma, cajaSesionId: nuevaCajaId,
        ...(cotVal ? { montoUSD: Math.round((nuevoMonto / cotVal) * 100) / 100 } : {}),
      },
    })
  })
  await registrarAuditoria({
    tenantId: req.tenantId, userId: req.user.id, req,
    accion: kind + '.cambio_pago', entidad: cfg.label, entidadId: actual.id,
    detalle: { antes: { formaPago: actual.formaPago, monto: montoAntes }, despues: { formaPago: nuevaForma, monto: nuevoMonto } },
  })
  return actualizado
}

export default async function contableRoutes(fastify) {
  const auth = { preHandler: [fastify.verifyJWT, fastify.verifyTenant] }
  // Alta de gasto habilitada para ADMIN y VENDEDOR (mismo criterio que Clientes/PoS) — un cajero
  // tiene que poder registrar un gasto chico (ej. compra de insumos de limpieza) sin depender de
  // un admin, pero solo puede pagarlo desde SU caja (ver validarCajaParaPago), nunca desde Fondo
  // ni Transferencia Dueño (esos dos filtran el saldo en el GET de abajo).
  const puedeGastar = { preHandler: [fastify.verifyJWT, fastify.verifyTenant, fastify.requireRole(['ADMIN', 'VENDEDOR'])] }
  const adminOnly = { preHandler: [fastify.verifyJWT, fastify.verifyTenant, fastify.requireRole(['ADMIN'])] }

  // ── GET /gastos ────────────────────────────────────────────
  fastify.get('/gastos', auth, async (req) => {
    const { desde, hasta, limit = 200, activo, area, sucursalId } = req.query
    const where = {
      tenantId: req.tenantId,
      ...(activo !== undefined && { activo: activo === 'true' }),
      ...(area && { area }),
      ...(sucursalId && { sucursalId }),
      ...((desde || hasta) && { fecha: { ...(desde && { gte: new Date(desde) }), ...(hasta && { lte: new Date(hasta) }) } }),
    }
    return prisma.gasto.findMany({
      where, orderBy: { fecha: 'desc' }, take: Number(limit),
      include: {
        usuario: { select: { nombre: true } },
        sucursal: { select: { id: true, nombre: true } },
        empleado: { select: { id: true, nombre: true } },
        servicioContratado: { select: { id: true, nombre: true } },
      },
    })
  })

  // ── POST /gastos ── (admite pago dividido: body.pagos = [{formaPago, monto}, ...])
  fastify.post('/gastos', puedeGastar, (req, reply) => crearMovContable('gasto', req, reply))

  // ── PUT /gastos/:id ─────────────────────────────────────────
  // Desde V2.111.1 permite corregir forma de pago y monto: revierte lo movido en Fondo/Transferencia
  // y lo aplica a la nueva cuenta; si pasa a Caja tiene que ser una caja abierta.
  fastify.put('/gastos/:id', puedeGastar, (req, reply) => editarMovContable('gasto', req, reply))

  // ── DELETE /gastos/:id (soft) ───────────────────────────────
  fastify.delete('/gastos/:id', puedeGastar, async (req, reply) => {
    const r = await prisma.gasto.updateMany({ where: { id: req.params.id, tenantId: req.tenantId }, data: { activo: false } })
    if (r.count === 0) return reply.status(404).send({ error: 'not_found', message: 'Gasto no encontrado.' })
    return { message: 'Gasto desactivado.' }
  })

  fastify.patch('/gastos/reactivar-masivo', puedeGastar, async (req, reply) => {
    const ids = Array.isArray(req.body?.ids) ? req.body.ids : []
    if (!ids.length) return reply.status(400).send({ error: 'validation_error', message: 'Sin gastos seleccionados.' })
    const r = await prisma.gasto.updateMany({ where: { id: { in: ids }, tenantId: req.tenantId }, data: { activo: true } })
    return { message: r.count + ' gasto(s) reactivado(s).', actualizados: r.count }
  })

  // ── Servicios contratados — catálogo liviano para asociar a un Gasto (ej. "Créditos IA",
  // "Servidor/hosting") — se usa en el libro contable de servicios para saber qué se pagó. ──
  fastify.get('/servicios-contratados', auth, async (req) => {
    const { activo } = req.query
    return prisma.servicioContratado.findMany({
      where: { tenantId: req.tenantId, ...(activo !== undefined ? { activo: activo === 'true' } : { activo: true }) },
      orderBy: { nombre: 'asc' },
    })
  })

  fastify.post('/servicios-contratados', puedeGastar, async (req, reply) => {
    const body = servicioContratadoSchema.safeParse(req.body)
    if (!body.success) return reply.status(400).send({ error: 'validation_error', message: body.error.issues[0].message })
    const nombre = tituloCase(body.data.nombre)
    const existe = await prisma.servicioContratado.findFirst({ where: { tenantId: req.tenantId, nombre: { equals: nombre, mode: 'insensitive' } } })
    if (existe) return reply.status(409).send({ error: 'nombre_duplicado', message: 'Ya existe un servicio contratado con ese nombre.' })
    const servicio = await prisma.servicioContratado.create({ data: { tenantId: req.tenantId, nombre } })
    return reply.status(201).send(servicio)
  })

  fastify.put('/servicios-contratados/:id', puedeGastar, async (req, reply) => {
    let { nombre, activo } = req.body || {}
    if (nombre !== undefined) {
      nombre = tituloCase(nombre)
      const existe = await prisma.servicioContratado.findFirst({ where: { tenantId: req.tenantId, nombre: { equals: nombre, mode: 'insensitive' }, id: { not: req.params.id } } })
      if (existe) return reply.status(409).send({ error: 'nombre_duplicado', message: 'Ya existe un servicio contratado con ese nombre.' })
    }
    const r = await prisma.servicioContratado.updateMany({
      where: { id: req.params.id, tenantId: req.tenantId },
      data: { ...(nombre !== undefined && { nombre }), ...(activo !== undefined && { activo }) },
    })
    if (r.count === 0) return reply.status(404).send({ error: 'not_found', message: 'Servicio contratado no encontrado.' })
    return prisma.servicioContratado.findUnique({ where: { id: req.params.id } })
  })

  fastify.delete('/servicios-contratados/:id', puedeGastar, async (req, reply) => {
    const r = await prisma.servicioContratado.updateMany({ where: { id: req.params.id, tenantId: req.tenantId }, data: { activo: false } })
    if (r.count === 0) return reply.status(404).send({ error: 'not_found', message: 'Servicio contratado no encontrado.' })
    return { message: 'Servicio contratado desactivado.' }
  })

  fastify.patch('/servicios-contratados/reactivar-masivo', puedeGastar, async (req, reply) => {
    const ids = Array.isArray(req.body?.ids) ? req.body.ids : []
    if (!ids.length) return reply.status(400).send({ error: 'validation_error', message: 'Sin servicios seleccionados.' })
    const r = await prisma.servicioContratado.updateMany({ where: { id: { in: ids }, tenantId: req.tenantId }, data: { activo: true } })
    return { message: r.count + ' servicio(s) reactivado(s).', actualizados: r.count }
  })

  // ── Ingresos manuales (Feature 3b) — espejo exacto de Gastos para el lado "Haber" ──
  fastify.get('/ingresos', auth, async (req) => {
    const { desde, hasta, limit = 200, activo, area, sucursalId } = req.query
    const where = {
      tenantId: req.tenantId,
      ...(activo !== undefined && { activo: activo === 'true' }),
      ...(area && { area }),
      ...(sucursalId && { sucursalId }),
      ...((desde || hasta) && { fecha: { ...(desde && { gte: new Date(desde) }), ...(hasta && { lte: new Date(hasta) }) } }),
    }
    return prisma.ingreso.findMany({
      where, orderBy: { fecha: 'desc' }, take: Number(limit),
      include: {
        usuario: { select: { nombre: true } },
        sucursal: { select: { id: true, nombre: true } },
        cliente: { select: { id: true, nombre: true } },
      },
    })
  })

  fastify.post('/ingresos', puedeGastar, (req, reply) => crearMovContable('ingreso', req, reply))

  fastify.put('/ingresos/:id', puedeGastar, (req, reply) => editarMovContable('ingreso', req, reply))

  fastify.delete('/ingresos/:id', puedeGastar, async (req, reply) => {
    const r = await prisma.ingreso.updateMany({ where: { id: req.params.id, tenantId: req.tenantId }, data: { activo: false } })
    if (r.count === 0) return reply.status(404).send({ error: 'not_found', message: 'Ingreso no encontrado.' })
    return { message: 'Ingreso desactivado.' }
  })

  fastify.patch('/ingresos/reactivar-masivo', puedeGastar, async (req, reply) => {
    const ids = Array.isArray(req.body?.ids) ? req.body.ids : []
    if (!ids.length) return reply.status(400).send({ error: 'validation_error', message: 'Sin ingresos seleccionados.' })
    const r = await prisma.ingreso.updateMany({ where: { id: { in: ids }, tenantId: req.tenantId }, data: { activo: true } })
    return { message: r.count + ' ingreso(s) reactivado(s).', actualizados: r.count }
  })

  // ── GET /cuentas-internas ──────────────────────────────────
  // Solo ADMIN — "el cajero/vendedor, con su permiso no sabe cuánto hay ahí" (pedido explícito
  // del usuario). Devuelve el saldo actual de Fondo y Transferencia Dueño.
  fastify.get('/cuentas-internas', adminOnly, async (req) => {
    const fondo = await asegurarCuentaInterna(req.tenantId, 'FONDO')
    const transferencia = await asegurarCuentaInterna(req.tenantId, 'TRANSFERENCIA_DUENO')
    const [saldoFondo, saldoTransferencia] = await Promise.all([
      saldoCuentaInterna(fondo.id), saldoCuentaInterna(transferencia.id),
    ])
    return { fondo: saldoFondo, transferenciaDueno: saldoTransferencia }
  })

  // ── POST /cuentas-internas/:tipo/carga ─────────────────────
  // Carga manual (ej. el dueño deposita $50.000 en el Fondo desde su bolsillo) — el único modo de
  // que el saldo de Fondo/Transferencia suba sin pasar por un gasto/pago.
  fastify.post('/cuentas-internas/:tipo/carga', adminOnly, async (req, reply) => {
    const tipo = req.params.tipo === 'fondo' ? 'FONDO' : (req.params.tipo === 'transferencia' ? 'TRANSFERENCIA_DUENO' : null)
    if (!tipo) return reply.status(400).send({ error: 'validation_error', message: 'Tipo de cuenta inválido.' })
    const monto = Number(req.body?.monto)
    if (!monto || monto <= 0) return reply.status(400).send({ error: 'validation_error', message: 'Monto inválido.' })
    const concepto = req.body?.concepto ? String(req.body.concepto) : 'Carga manual'
    await registrarMovimientoCuentaInterna({
      tenantId: req.tenantId, tipoCuenta: tipo, tipoMovimiento: 'INGRESO', monto, concepto, usuarioId: req.user.id,
    })
    const cuenta = await asegurarCuentaInterna(req.tenantId, tipo)
    return { saldo: await saldoCuentaInterna(cuenta.id) }
  })
}

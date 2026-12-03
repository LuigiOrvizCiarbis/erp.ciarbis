import { prisma } from './prisma.js'

// Plata que entró o salió del cajón de una sesión por fuera de las ventas: todo lo que se
// registró con formaPago CAJA + cajaSesionId (gastos, pagos a proveedor, compras, ingresos
// manuales, cobros de cta cte). neto > 0 = entró plata; < 0 = salió.
export async function movimientosDeCaja(tenantId, cajaSesionId) {
  const w = { tenantId, cajaSesionId, formaPago: 'CAJA' }
  const [g, pp, oc, ing, pc] = await Promise.all([
    prisma.gasto.aggregate({ where: { ...w, activo: true }, _sum: { monto: true } }),
    prisma.pagoProveedor.aggregate({ where: w, _sum: { monto: true } }),
    prisma.ordenCompra.aggregate({ where: { tenantId, cajaSesionId, formaPagoInterno: 'CAJA', estado: { not: 'CANCELADA' } }, _sum: { total: true } }),
    prisma.ingreso.aggregate({ where: { ...w, activo: true }, _sum: { monto: true } }),
    prisma.pagoCliente.aggregate({ where: w, _sum: { monto: true } }),
  ])
  const n = (v) => Math.round(Number(v || 0) * 100) / 100
  const m = {
    gastos: n(g._sum.monto),
    pagosProveedor: n(pp._sum.monto),
    compras: n(oc._sum.total),
    ingresos: n(ing._sum.monto),
    cobrosCtaCte: n(pc._sum.monto),
  }
  m.neto = n(m.ingresos + m.cobrosCtaCte - m.gastos - m.pagosProveedor - m.compras)
  return m
}

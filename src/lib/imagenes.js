// V2.113.0 — Imágenes de productos como archivo binario (tabla imagenes_archivos).
//
// Antes las fotos viajaban y se guardaban como data URI base64 (PNG 512px, 400–800 KB cada una)
// dentro de Producto.imagenes: los listados de 500 productos pesaban decenas de MB y cualquier
// pedido de más de 1 MB rebotaba con 413. Ahora:
//   - el front comprime (JPEG ≤1600px) y sube cada foto a POST /api/v1/imagenes → { url }
//   - Producto.imagenes / ProductoVariante.imagen guardan solo la URL corta "/media/<id>"
//   - GET /media/<id> la sirve pública y cacheable (la usa también BIMS ECOMM)
// Por compatibilidad, cualquier data URI que todavía llegue (pestaña vieja abierta) o que ya esté
// guardada se convierte a archivo al guardar / al arrancar el server (migrarLegado).
import { prisma } from './prisma.js'

export const MIMES_OK = ['image/jpeg', 'image/png', 'image/webp']
export const MAX_BYTES = 8 * 1024 * 1024 // 8 MB por imagen (ya comprimida en el front suele ser <400 KB)

const RE_DATA = /^data:(image\/[a-z+.-]+);base64,(.+)$/s

export function esDataUri(s) { return typeof s === 'string' && s.startsWith('data:image/') }

export function decodificarDataUri(s) {
  const m = RE_DATA.exec(s || '')
  if (!m) return { error: 'formato', message: 'La imagen no tiene un formato válido.' }
  let mime = m[1].toLowerCase()
  if (mime === 'image/jpg') mime = 'image/jpeg'
  if (!MIMES_OK.includes(mime)) return { error: 'formato', message: 'Formato no permitido. Usá JPG, JPEG, PNG o WEBP.' }
  const datos = Buffer.from(m[2], 'base64')
  if (!datos.length) return { error: 'vacia', message: 'La imagen está vacía.' }
  if (datos.length > MAX_BYTES) return { error: 'muy_pesada', message: 'La imagen supera los 8 MB.' }
  return { mime, datos }
}

export async function guardarDataUri(tenantId, dataUri, db = prisma) {
  const d = decodificarDataUri(dataUri)
  if (d.error) return d
  const a = await db.imagenArchivo.create({ data: { tenantId, mime: d.mime, datos: d.datos, bytes: d.datos.length }, select: { id: true, bytes: true } })
  return { id: a.id, url: '/media/' + a.id, bytes: a.bytes }
}

// Convierte los data URI de una lista a URLs /media (deja igual lo que ya es URL).
export async function normalizarImagenes(tenantId, lista) {
  if (!Array.isArray(lista)) return lista
  const out = []
  for (const s of lista) {
    if (esDataUri(s)) {
      const r = await guardarDataUri(tenantId, s)
      if (!r.error) out.push(r.url)
    } else if (s) out.push(s)
  }
  return out
}
export async function normalizarImagen(tenantId, s) {
  if (!esDataUri(s)) return s
  const r = await guardarDataUri(tenantId, s)
  return r.error ? null : r.url
}

// Una sola vez por arranque: pasa a archivo todas las fotos viejas guardadas como data URI.
// Idempotente (solo toca filas que todavía tienen "data:"); si dos procesos corren a la vez lo
// peor que pasa es un archivo huérfano.
export async function migrarLegado() {
  let n = 0
  try {
    const prods = await prisma.$queryRaw`SELECT id, "tenantId" FROM productos WHERE EXISTS (SELECT 1 FROM unnest(imagenes) x WHERE x LIKE 'data:%')`
    for (const p of prods) {
      const actual = await prisma.producto.findUnique({ where: { id: p.id }, select: { imagenes: true } })
      if (!actual || !actual.imagenes.some(esDataUri)) continue
      await prisma.producto.update({ where: { id: p.id }, data: { imagenes: await normalizarImagenes(p.tenantId, actual.imagenes) } })
      n++
    }
    const vars = await prisma.$queryRaw`SELECT id, "tenantId", imagen FROM producto_variantes WHERE imagen LIKE 'data:%'`
    for (const v of vars) {
      await prisma.productoVariante.update({ where: { id: v.id }, data: { imagen: await normalizarImagen(v.tenantId, v.imagen) } })
      n++
    }
    if (n) console.warn(`[imagenes] ${n} producto(s)/variante(s) con fotos viejas pasadas a /media`)
  } catch (e) {
    console.error('[imagenes] migrarLegado:', e.message)
  }
  return n
}

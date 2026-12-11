// V2.113.0 — Subida de imágenes (productos / variantes) y entrega pública en /media/<id>.
// Ver src/lib/imagenes.js para el porqué.
import { prisma } from '../../lib/prisma.js'
import { guardarDataUri } from '../../lib/imagenes.js'

// Registrar con prefix /api/v1
export default async function imagenesRoutes(fastify) {
  // POST /imagenes  { dataUri } → { id, url, bytes }
  fastify.post('/imagenes', {
    preHandler: [fastify.verifyJWT, fastify.verifyTenant],
  }, async (req, reply) => {
    const dataUri = req.body && req.body.dataUri
    if (typeof dataUri !== 'string' || !dataUri) {
      return reply.status(400).send({ error: 'sin_imagen', message: 'No llegó ninguna imagen.' })
    }
    const r = await guardarDataUri(req.tenantId, dataUri)
    if (r.error) return reply.status(r.error === 'muy_pesada' ? 413 : 400).send(r)
    return reply.status(201).send(r)
  })
}

// Registrar SIN prefix: GET /media/:id — público (lo pide un <img> sin token y BIMS ECOMM).
// El id es un cuid no adivinable; el contenido nunca cambia para un mismo id → caché de 1 año.
export async function mediaPublicaRoutes(fastify) {
  fastify.get('/media/:id', async (req, reply) => {
    const id = String(req.params.id || '').replace(/\.(jpe?g|png|webp)$/i, '')
    const a = await prisma.imagenArchivo.findUnique({ where: { id }, select: { mime: true, datos: true } }).catch(() => null)
    if (!a) return reply.status(404).send({ error: 'not_found', message: 'Imagen no encontrada.' })
    return reply
      .header('Content-Type', a.mime)
      .header('Cache-Control', 'public, max-age=31536000, immutable')
      .header('Access-Control-Allow-Origin', '*')
      .send(Buffer.from(a.datos))
  })
}

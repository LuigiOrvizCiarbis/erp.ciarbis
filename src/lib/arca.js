// ARCA (ex AFIP) — factura electrónica real: WSAA (login con certificado) + WSFEv1.
//
// Esquema "delegación a Ciarbis": UN certificado, el de Ciarbis (CUIT del proveedor del SaaS,
// ARCA_CUIT_REPRESENTANTE). Cada cliente delega el servicio wsfe a esa CUIT en ARCA, y acá se
// factura con Auth.Cuit = CUIT del cliente (representada).
//
// Config (env, NUNCA en git):
//   ARCA_ENTORNO              'homologacion' (default) | 'produccion'
//   ARCA_CERT_PEM / ARCA_KEY_PEM   certificado y llave en PEM (en hPanel con \n literales)
//   ARCA_CERT_FILE / ARCA_KEY_FILE alternativa local: rutas a los archivos
//   ARCA_CUIT_REPRESENTANTE   CUIT de Ciarbis (la del certificado)
//
// El ticket de acceso (TA) dura 12 h y WSAA RECHAZA pedir otro mientras haya uno vigente
// ("El CEE ya posee un TA valido") → se guarda en la base (arca_tokens), no solo en memoria:
// si no, un reinicio o un segundo proceso de Hostinger quedaría bloqueado hasta 12 h.
import https from 'node:https'
import fs from 'node:fs'
import crypto from 'node:crypto'
import forge from 'node-forge'
import { prisma } from './prisma.js'

const URLS = {
  homologacion: {
    wsaa: 'https://wsaahomo.afip.gov.ar/ws/services/LoginCms',
    wsfe: 'https://wswhomo.afip.gov.ar/wsfev1/service.asmx',
  },
  produccion: {
    wsaa: 'https://wsaa.afip.gov.ar/ws/services/LoginCms',
    wsfe: 'https://servicios1.afip.gov.ar/wsfev1/service.asmx',
  },
}

export function entorno() { return process.env.ARCA_ENTORNO === 'produccion' ? 'produccion' : 'homologacion' }

function pem(nombreEnv, nombreArchivo) {
  if (process.env[nombreEnv]) return process.env[nombreEnv].replace(/\\n/g, '\n')
  if (process.env[nombreArchivo]) return fs.readFileSync(process.env[nombreArchivo], 'utf8')
  return null
}
export function arcaConfigurado() { return !!(pem('ARCA_CERT_PEM', 'ARCA_CERT_FILE') && pem('ARCA_KEY_PEM', 'ARCA_KEY_FILE')) }

// Los servidores de ARCA usan claves DH viejas: con el nivel de seguridad default de OpenSSL 3
// Node corta el TLS ("dh key too small"). Se baja el nivel SOLO para estas conexiones.
const agente = new https.Agent({ keepAlive: true, ciphers: 'DEFAULT@SECLEVEL=1' })

function postSoap(url, accion, cuerpo) {
  return new Promise((resolve, reject) => {
    const u = new URL(url)
    const req = https.request({
      hostname: u.hostname, path: u.pathname, method: 'POST', agent: agente, timeout: 30000,
      headers: { 'Content-Type': 'text/xml; charset=utf-8', SOAPAction: accion, 'Content-Length': Buffer.byteLength(cuerpo) },
    }, (res) => {
      let d = ''
      res.setEncoding('utf8')
      res.on('data', (c) => { d += c })
      res.on('end', () => resolve({ status: res.statusCode, body: d }))
    })
    req.on('timeout', () => req.destroy(new Error('ARCA no respondió (timeout)')))
    req.on('error', reject)
    req.end(cuerpo)
  })
}

const xmlEsc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
const desEsc = (s) => String(s).replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&')
function tag(xml, nombre) { const m = new RegExp(`<(?:\\w+:)?${nombre}[^>]*>([\\s\\S]*?)</(?:\\w+:)?${nombre}>`).exec(xml); return m ? m[1] : null }
function tags(xml, nombre) { const re = new RegExp(`<(?:\\w+:)?${nombre}[^>]*>([\\s\\S]*?)</(?:\\w+:)?${nombre}>`, 'g'); const out = []; let m; while ((m = re.exec(xml))) out.push(m[1]); return out }

// Hora argentina en ISO con offset (WSAA compara contra su reloj; margen de ±10 min).
function isoAR(d) {
  const ar = new Date(d.getTime() - 3 * 3600 * 1000)
  return ar.toISOString().replace(/\.\d{3}Z$/, '-03:00')
}

function firmarTRA(servicio) {
  const certPem = pem('ARCA_CERT_PEM', 'ARCA_CERT_FILE'), keyPem = pem('ARCA_KEY_PEM', 'ARCA_KEY_FILE')
  if (!certPem || !keyPem) throw new Error('ARCA sin certificado configurado (ARCA_CERT_PEM / ARCA_KEY_PEM).')
  const ahora = new Date()
  const tra = '<?xml version="1.0" encoding="UTF-8"?><loginTicketRequest version="1.0"><header>'
    + `<uniqueId>${Math.floor(ahora.getTime() / 1000)}</uniqueId>`
    + `<generationTime>${isoAR(new Date(ahora.getTime() - 10 * 60000))}</generationTime>`
    + `<expirationTime>${isoAR(new Date(ahora.getTime() + 10 * 60000))}</expirationTime>`
    + `</header><service>${servicio}</service></loginTicketRequest>`
  const cert = forge.pki.certificateFromPem(certPem)
  const p7 = forge.pkcs7.createSignedData()
  p7.content = forge.util.createBuffer(tra, 'utf8')
  p7.addCertificate(cert)
  p7.addSigner({
    key: forge.pki.privateKeyFromPem(keyPem), certificate: cert, digestAlgorithm: forge.pki.oids.sha256,
    authenticatedAttributes: [
      { type: forge.pki.oids.contentType, value: forge.pki.oids.data },
      { type: forge.pki.oids.messageDigest },
      { type: forge.pki.oids.signingTime, value: ahora },
    ],
  })
  p7.sign()
  return forge.util.encode64(forge.asn1.toDer(p7.toAsn1()).getBytes())
}

// Ticket de acceso (token + sign) para un servicio, con caché en DB.
const _memTA = new Map()
export async function ticketAcceso(servicio = 'wsfe') {
  const ent = entorno(), clave = `${ent}:${servicio}`
  const enMem = _memTA.get(clave)
  if (enMem && enMem.vence > Date.now() + 5 * 60000) return enMem
  const enDb = await prisma.arcaToken.findUnique({ where: { clave } }).catch(() => null)
  if (enDb && enDb.vence.getTime() > Date.now() + 5 * 60000) {
    const ta = { token: enDb.token, sign: enDb.sign, vence: enDb.vence.getTime() }
    _memTA.set(clave, ta); return ta
  }
  const cms = firmarTRA(servicio)
  const sobre = '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:wsaa="http://wsaa.view.sua.dvadac.desein.afip.gov">'
    + `<soapenv:Header/><soapenv:Body><wsaa:loginCms><wsaa:in0>${cms}</wsaa:in0></wsaa:loginCms></soapenv:Body></soapenv:Envelope>`
  const r = await postSoap(URLS[ent].wsaa, '""', sobre)
  const ret = tag(r.body, 'loginCmsReturn')
  if (!ret) {
    const falla = desEsc(tag(r.body, 'faultstring') || `HTTP ${r.status}`)
    throw new Error('WSAA: ' + falla)
  }
  const xml = desEsc(ret)
  const ta = { token: tag(xml, 'token'), sign: tag(xml, 'sign'), vence: new Date(tag(xml, 'expirationTime')).getTime() }
  _memTA.set(clave, ta)
  await prisma.arcaToken.upsert({
    where: { clave },
    create: { clave, token: ta.token, sign: ta.sign, vence: new Date(ta.vence) },
    update: { token: ta.token, sign: ta.sign, vence: new Date(ta.vence) },
  }).catch((e) => console.error('[arca] no se pudo guardar el TA:', e.message))
  return ta
}

// ── WSFEv1 ──
async function wsfe(metodo, cuitRepresentada, interior, conAuth = true) {
  const ent = entorno()
  let auth = ''
  if (conAuth) {
    const ta = await ticketAcceso('wsfe')
    auth = `<ar:Auth><ar:Token>${ta.token}</ar:Token><ar:Sign>${ta.sign}</ar:Sign><ar:Cuit>${String(cuitRepresentada).replace(/\D/g, '')}</ar:Cuit></ar:Auth>`
  }
  const sobre = '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ar="http://ar.gov.afip.dif.FEV1/">'
    + `<soapenv:Header/><soapenv:Body><ar:${metodo}>${auth}${interior || ''}</ar:${metodo}></soapenv:Body></soapenv:Envelope>`
  const r = await postSoap(URLS[ent].wsfe, `http://ar.gov.afip.dif.FEV1/${metodo}`, sobre)
  if (r.status >= 500 && !tag(r.body, `${metodo}Result`)) throw new Error('WSFE: ' + desEsc(tag(r.body, 'faultstring') || `HTTP ${r.status}`))
  const res = tag(r.body, `${metodo}Result`) || ''
  const errores = tags(res, 'Err').map((e) => ({ code: Number(tag(e, 'Code')), msg: desEsc(tag(e, 'Msg') || '') }))
  return { xml: res, errores }
}

export async function feDummy() {
  const { xml } = await wsfe('FEDummy', null, '', false)
  return { app: tag(xml, 'AppServer'), db: tag(xml, 'DbServer'), auth: tag(xml, 'AuthServer') }
}

export async function ultimoAutorizado(cuit, ptoVta, cbteTipo) {
  const { xml, errores } = await wsfe('FECompUltimoAutorizado', cuit, `<ar:PtoVta>${ptoVta}</ar:PtoVta><ar:CbteTipo>${cbteTipo}</ar:CbteTipo>`)
  if (errores.length) throw arcaError(errores)
  return Number(tag(xml, 'CbteNro') || 0)
}

export async function puntosDeVenta(cuit) {
  const { xml, errores } = await wsfe('FEParamGetPtosVenta', cuit, '')
  // 602 = "Sin resultados" (ningún PV web services dado de alta todavía) → lista vacía, no error.
  if (errores.length && !errores.every((e) => e.code === 602)) throw arcaError(errores)
  return tags(xml, 'PtoVenta').map((p) => ({ nro: Number(tag(p, 'Nro')), tipo: tag(p, 'EmisionTipo'), bloqueado: tag(p, 'Bloqueado') === 'S', baja: tag(p, 'FchBaja') }))
}

function arcaError(errores) {
  const e = new Error(errores.map((x) => `${x.code}: ${x.msg}`).join(' | '))
  e.arca = errores
  return e
}

// Tipos de comprobante (tabla de ARCA)
export const CBTE = { FA: 1, NDA: 2, NCA: 3, FB: 6, NDB: 7, NCB: 8, FC: 11, NDC: 12, NCC: 13 }
// Alícuotas IVA → Id de ARCA
const IVA_ID = { 0: 3, 2.5: 9, 5: 8, 10.5: 4, 21: 5, 27: 6 }
const r2 = (n) => Math.round((Number(n) + Number.EPSILON) * 100) / 100
const fechaAR = (d = new Date()) => new Date(d.getTime() - 3 * 3600 * 1000).toISOString().slice(0, 10).replace(/-/g, '')

// Pide el CAE de UN comprobante. Numera con FECompUltimoAutorizado + 1 (el número lo manda
// ARCA, no el ERP). `alicuotas`: [{ pct: 21, neto: 100 }] (A y B); en C va sin IVA.
// receptor: { docTipo: 80 CUIT | 96 DNI | 99 consumidor final, docNro, condIVA: Id ARCA (1 RI, 4 exento, 5 CF, 6 monotributo …) }
export async function solicitarCAE({ cuit, ptoVta, cbteTipo, concepto = 1, receptor = {}, total, alicuotas = [], fecha, cbtesAsoc }) {
  const nro = (await ultimoAutorizado(cuit, ptoVta, cbteTipo)) + 1
  const esC = [CBTE.FC, CBTE.NDC, CBTE.NCC].includes(cbteTipo)
  const ivas = esC ? [] : alicuotas.filter((a) => Number(a.neto) > 0).map((a) => ({ id: IVA_ID[Number(a.pct)] ?? 5, base: r2(a.neto), imp: r2(a.neto * Number(a.pct) / 100) }))
  const impNeto = esC ? r2(total) : r2(ivas.reduce((s, a) => s + a.base, 0))
  const impIVA = esC ? 0 : r2(ivas.reduce((s, a) => s + a.imp, 0))
  const impTotal = esC ? r2(total) : r2(impNeto + impIVA)
  const docTipo = receptor.docTipo || 99, docNro = docTipo === 99 ? 0 : String(receptor.docNro || '').replace(/\D/g, '')
  const fch = fecha || fechaAR()
  const servicios = concepto !== 1 ? `<ar:FchServDesde>${fch}</ar:FchServDesde><ar:FchServHasta>${fch}</ar:FchServHasta><ar:FchVtoPago>${fch}</ar:FchVtoPago>` : ''
  const asoc = cbtesAsoc && cbtesAsoc.length ? '<ar:CbtesAsoc>' + cbtesAsoc.map((c) => `<ar:CbteAsoc><ar:Tipo>${c.tipo}</ar:Tipo><ar:PtoVta>${c.ptoVta}</ar:PtoVta><ar:Nro>${c.nro}</ar:Nro><ar:Cuit>${cuit}</ar:Cuit></ar:CbteAsoc>`).join('') + '</ar:CbtesAsoc>' : ''
  const ivaXml = ivas.length ? '<ar:Iva>' + ivas.map((a) => `<ar:AlicIva><ar:Id>${a.id}</ar:Id><ar:BaseImp>${a.base.toFixed(2)}</ar:BaseImp><ar:Importe>${a.imp.toFixed(2)}</ar:Importe></ar:AlicIva>`).join('') + '</ar:Iva>' : ''
  const det = '<ar:FeCAEReq><ar:FeCabReq><ar:CantReg>1</ar:CantReg>'
    + `<ar:PtoVta>${ptoVta}</ar:PtoVta><ar:CbteTipo>${cbteTipo}</ar:CbteTipo></ar:FeCabReq><ar:FeDetReq><ar:FECAEDetRequest>`
    + `<ar:Concepto>${concepto}</ar:Concepto><ar:DocTipo>${docTipo}</ar:DocTipo><ar:DocNro>${docNro}</ar:DocNro>`
    + `<ar:CbteDesde>${nro}</ar:CbteDesde><ar:CbteHasta>${nro}</ar:CbteHasta><ar:CbteFch>${fch}</ar:CbteFch>`
    + `<ar:ImpTotal>${impTotal.toFixed(2)}</ar:ImpTotal><ar:ImpTotConc>0</ar:ImpTotConc><ar:ImpNeto>${impNeto.toFixed(2)}</ar:ImpNeto>`
    + `<ar:ImpOpEx>0</ar:ImpOpEx><ar:ImpTrib>0</ar:ImpTrib><ar:ImpIVA>${impIVA.toFixed(2)}</ar:ImpIVA>`
    + servicios + '<ar:MonId>PES</ar:MonId><ar:MonCotiz>1</ar:MonCotiz>'
    + `<ar:CondicionIVAReceptorId>${receptor.condIVA || 5}</ar:CondicionIVAReceptorId>`
    + asoc + ivaXml + '</ar:FECAEDetRequest></ar:FeDetReq></ar:FeCAEReq>'
  const { xml, errores } = await wsfe('FECAESolicitar', cuit, det)
  const resultado = tag(xml, 'Resultado')
  const obs = tags(xml, 'Obs').map((o) => ({ code: Number(tag(o, 'Code')), msg: desEsc(tag(o, 'Msg') || '') }))
  if (resultado !== 'A') {
    const e = arcaError([...errores, ...obs].length ? [...errores, ...obs] : [{ code: 0, msg: 'ARCA rechazó el comprobante.' }])
    throw e
  }
  const vto = tag(xml, 'CAEFchVto')
  return {
    cae: tag(xml, 'CAE'), caeVto: vto ? new Date(`${vto.slice(0, 4)}-${vto.slice(4, 6)}-${vto.slice(6, 8)}T00:00:00-03:00`) : null,
    nro, ptoVta, cbteTipo, impTotal, impNeto, impIVA, observaciones: obs,
  }
}

// Cliente receptor → Id de condición frente al IVA (RG 5616) y tipo de comprobante a emitir
// según la condición del EMISOR. emisorCond: 'RI' | 'MONOTRIBUTO' | 'EXENTO'.
export const COND_IVA_ID = { RI: 1, EXENTO: 4, CF: 5, CONSUMIDOR_FINAL: 5, MONOTRIBUTO: 6, NO_CATEGORIZADO: 7, MONOTRIBUTO_SOCIAL: 13 }
// Emisor monotributista/exento → C. Emisor RI → A a inscriptos y monotributistas (RG 5003/21),
// B a consumidor final / exento / no categorizado. (Confirmar casos raros con el contador.)
export function tipoComprobante(emisorCond, receptorCond) {
  if (emisorCond !== 'RI') return CBTE.FC
  return receptorCond === 'RI' || receptorCond === 'MONOTRIBUTO' || receptorCond === 'MONOTRIBUTO_SOCIAL' ? CBTE.FA : CBTE.FB
}

export const _interno = { firmarTRA, isoAR, tag, hash: (s) => crypto.createHash('sha256').update(s).digest('hex') }

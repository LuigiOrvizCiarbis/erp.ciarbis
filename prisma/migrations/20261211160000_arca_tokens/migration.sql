-- ARCA factura electrónica: ticket de acceso WSAA cacheado (global).
CREATE TABLE IF NOT EXISTS "arca_tokens" (
    "clave" TEXT NOT NULL,
    "token" TEXT NOT NULL,
    "sign" TEXT NOT NULL,
    "vence" TIMESTAMP(3) NOT NULL,
    "actuEn" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "arca_tokens_pkey" PRIMARY KEY ("clave")
);

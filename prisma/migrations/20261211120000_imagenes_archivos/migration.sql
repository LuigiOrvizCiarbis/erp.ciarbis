-- V2.113.0 — Imágenes de productos como archivo (servidas en /media/<id>).
CREATE TABLE IF NOT EXISTS "imagenes_archivos" (
    "id" TEXT NOT NULL,
    "tenantId" TEXT NOT NULL,
    "mime" TEXT NOT NULL,
    "datos" BYTEA NOT NULL,
    "bytes" INTEGER NOT NULL,
    "creadoEn" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "imagenes_archivos_pkey" PRIMARY KEY ("id")
);
CREATE INDEX IF NOT EXISTS "imagenes_archivos_tenantId_idx" ON "imagenes_archivos"("tenantId");
DO $$ BEGIN
  ALTER TABLE "imagenes_archivos" ADD CONSTRAINT "imagenes_archivos_tenantId_fkey" FOREIGN KEY ("tenantId") REFERENCES "tenants"("id") ON DELETE CASCADE ON UPDATE CASCADE;
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

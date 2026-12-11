-- V2.115.0: origen de la venta (Local, Web, WhatsApp, Instagram...)
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "origen" TEXT;

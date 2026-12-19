/* ============================================================
   ERP 2026 - 026 - JUROS E MULTA EM CONTAS A PAGAR/RECEBER
   ------------------------------------------------------------
   F9 desktop: suporta juros/multa na baixa (parcial ou total) e
   estorno. Colunas aditivas e nullable com DEFAULT 0; nenhum dado
   existente e alterado. VALOR_PAGO continua acumulando o total
   efetivamente pago.
   ============================================================ */

SET NAMES UTF8;
SET ECHO ON;

ALTER TABLE CONTA_PAGAR ADD VALOR_JUROS DM_VALOR DEFAULT 0;
ALTER TABLE CONTA_PAGAR ADD VALOR_MULTA DM_VALOR DEFAULT 0;
ALTER TABLE CONTA_RECEBER ADD VALOR_JUROS DM_VALOR DEFAULT 0;
ALTER TABLE CONTA_RECEBER ADD VALOR_MULTA DM_VALOR DEFAULT 0;

COMMIT;

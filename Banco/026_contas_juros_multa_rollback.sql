/* ============================================================
   ERP 2026 - 026 - ROLLBACK (JUROS E MULTA EM CONTAS)
   Remove as colunas adicionadas por 026_contas_juros_multa.sql.
   ATENCAO: apaga juros/multa registrados - so use antes de
   colocar a F9 em producao.
   ============================================================ */

SET NAMES UTF8;
SET ECHO ON;

ALTER TABLE CONTA_PAGAR DROP VALOR_JUROS;
ALTER TABLE CONTA_PAGAR DROP VALOR_MULTA;
ALTER TABLE CONTA_RECEBER DROP VALOR_JUROS;
ALTER TABLE CONTA_RECEBER DROP VALOR_MULTA;

COMMIT;

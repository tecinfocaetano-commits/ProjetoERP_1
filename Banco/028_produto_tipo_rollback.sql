/* ============================================================
   ERP 2026 - Rollback da migracao 028 (marco 3.125)
   Remove TIPO e a restricao de estoque de servico do produto.
   ATENCAO: apaga a marcacao de servico dos produtos cadastrados.
   ============================================================ */

SET NAMES UTF8;
SET ECHO ON;

ALTER TABLE PRODUTO DROP CONSTRAINT CK_PRODUTO_SERV_ESTOQUE;
COMMIT;

ALTER TABLE PRODUTO DROP TIPO;
COMMIT;

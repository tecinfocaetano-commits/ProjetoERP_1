/* ============================================================
   ERP 2026 - Migracao 028
   Cadastro de produto (marco 3.125) - tipo produto/servico

   Fecha o opcional do F17:
     - PRODUTO ganha TIPO CHAR(1) DEFAULT 'P' NOT NULL:
       'P' = produto (comportamento atual) e 'S' = servico;
     - servico nunca controla estoque (CK_PRODUTO_SERV_ESTOQUE).

   Regras:
     - coluna aditiva, DEFAULT antes de NOT NULL;
     - nenhum dado existente e alterado (produtos antigos ficam 'P');
     - identificadores <= 31 caracteres, sem ALTER ... RENAME;
     - a Service forca CONTROLA_ESTOQUE='N' para TIPO='S'.

   Execucao unica. Aplicar com:
     isql -u SYSDBA -p masterkey -charset UTF8 Banco\DADOS.FDB -i Banco\028_produto_tipo.sql
   Reverter com:
     Banco\028_produto_tipo_rollback.sql
   ============================================================ */

SET NAMES UTF8;
SET ECHO ON;

ALTER TABLE PRODUTO ADD TIPO CHAR(1) DEFAULT 'P' NOT NULL
  CONSTRAINT CK_PRODUTO_TIPO CHECK (TIPO IN ('P', 'S'));
COMMIT;

ALTER TABLE PRODUTO ADD CONSTRAINT CK_PRODUTO_SERV_ESTOQUE
  CHECK (TIPO <> 'S' OR CONTROLA_ESTOQUE = 'N');
COMMIT;

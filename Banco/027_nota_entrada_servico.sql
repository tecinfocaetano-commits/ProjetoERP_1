/* ============================================================
   ERP 2026 - Migracao 027
   Fiscal (marco 3.123) - persistencia de servico na nota de entrada

   Fecha a persistencia da F17 iniciada no parser (3.93/3.122):
     - NOTA_ENTRADA ganha TIPO_DOCUMENTO e PROVEDOR do documento;
     - NOTA_ENTRADA_ITEM ganha TIPO (PRODUTO/SERVICO), CODIGO_SERVICO,
       MUNICIPIO_ID (CIDADE.ID resolvido pelo IBGE), MUNICIPIO_IBGE,
       ALIQUOTA_ISS e VALOR_ISS.

   Regras:
     - colunas aditivas, DEFAULT antes de NOT NULL;
     - nenhum dado existente e alterado (documentos antigos ficam
       TIPO_DOCUMENTO='55', PROVEDOR='NACIONAL' e itens 'PRODUTO');
     - identificadores <= 31 caracteres, sem ALTER ... RENAME;
     - MUNICIPIO_ID e resolvido pela Service via CIDADE.CODIGO_IBGE;
       MUNICIPIO_IBGE preserva o codigo informado no XML mesmo sem
       cidade cadastrada.

   Execucao unica. Aplicar com:
     isql -u SYSDBA -p masterkey -charset UTF8 Banco\DADOS.FDB -i Banco\027_nota_entrada_servico.sql
   Reverter com:
     Banco\027_nota_entrada_servico_rollback.sql
   ============================================================ */

SET NAMES UTF8;
SET ECHO ON;

ALTER TABLE NOTA_ENTRADA ADD TIPO_DOCUMENTO VARCHAR(12) DEFAULT '55' NOT NULL;
ALTER TABLE NOTA_ENTRADA ADD PROVEDOR VARCHAR(20) DEFAULT 'NACIONAL' NOT NULL;
COMMIT;

ALTER TABLE NOTA_ENTRADA_ITEM ADD TIPO VARCHAR(12) DEFAULT 'PRODUTO' NOT NULL
  CONSTRAINT CK_NEI_TIPO CHECK (TIPO IN ('PRODUTO', 'SERVICO'));
ALTER TABLE NOTA_ENTRADA_ITEM ADD CODIGO_SERVICO VARCHAR(20);
ALTER TABLE NOTA_ENTRADA_ITEM ADD MUNICIPIO_ID BIGINT;
ALTER TABLE NOTA_ENTRADA_ITEM ADD MUNICIPIO_IBGE VARCHAR(7);
ALTER TABLE NOTA_ENTRADA_ITEM ADD ALIQUOTA_ISS NUMERIC(9,2) DEFAULT 0 NOT NULL;
ALTER TABLE NOTA_ENTRADA_ITEM ADD VALOR_ISS NUMERIC(15,4) DEFAULT 0 NOT NULL;
COMMIT;

CREATE INDEX IX_NEI_MUNICIPIO ON NOTA_ENTRADA_ITEM (MUNICIPIO_ID);
COMMIT;

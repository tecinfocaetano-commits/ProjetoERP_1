unit uCaixaService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Service da tela Financeiro > Caixa
  ------------------------------------------------------------
  Consulta dos caixas (CAIXA) e dos seus movimentos
  (MOVIMENTO_CAIXA). Este service continua somente leitura; a escrita
  (abertura, sangria/suprimento e fechamento) fica em TPDVService e é
  reutilizada pela tela Financeiro > Caixa.

  Regras:
    - saldo do caixa = entradas (TIPO 'E' e 'V') menos saídas
      (TIPO 'S'), calculado no SQL; 'V' é a venda do PDV;
    - CAST(COALESCE((subconsulta), 0) AS NUMERIC(18,4)): sem o CAST
      o Firebird devolve o campo como ftUnknown e a grade não mostra
      o valor (convenção já usada no resto do projeto);
    - escopo da empresa da sessão (mesma regra da CONFIGURACAO);
    - somente leitura: nada grava, nada audita.

  A tela Financeiro > Caixa reutiliza TPDVService para abrir/fechar o
  caixa e lançar sangria/suprimento (regras e auditoria no service).
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uConexao;

type
  TCaixaService = class
  private
    FConexao: TConexao;
  public
    constructor Create;

    { Preenche AQuery (do chamador) com os caixas da empresa, já com o
      SALDO por caixa e o nome do usuário responsável. AFiltro (opcional)
      pesquisa no número do caixa e no nome do usuário. }
    procedure CarregarCaixas(AQuery: TSQLQuery; const AFiltro: string = '');

    { Preenche AQuery (do chamador) com os movimentos de um caixa.
      AFiltro (opcional) pesquisa na descrição, no tipo e no usuário. }
    procedure CarregarMovimentos(AQuery: TSQLQuery; ACaixaId: Int64;
      const AFiltro: string = '');

    { Preenche AQuery (do chamador) com ENTRADAS / SAIDAS / SALDO do caixa. }
    procedure CarregarResumo(AQuery: TSQLQuery; ACaixaId: Int64);
  end;

implementation

uses
  uSessao;

const
  { subconsulta de saldo: o CAST externo evita ftUnknown no Firebird }
  SQL_SALDO =
    'CAST(COALESCE((SELECT SUM(CASE MC.TIPO WHEN ''E'' THEN MC.VALOR ' +
    'WHEN ''V'' THEN MC.VALOR WHEN ''S'' THEN -MC.VALOR ELSE 0 END) ' +
    'FROM MOVIMENTO_CAIXA MC WHERE MC.CAIXA_ID = C.ID), 0) ' +
    'AS NUMERIC(18,4))';

constructor TCaixaService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
end;

procedure TCaixaService.CarregarCaixas(AQuery: TSQLQuery; const AFiltro: string);
var
  LSQL: string;
begin
  if AQuery = nil then
    raise Exception.Create('CarregarCaixas: query não informada.');

  LSQL :=
    'SELECT C.ID, CAST(C.NUMERO AS VARCHAR(20)) AS NUMERO, ' +
    'U.NOME AS USUARIO, C.DATA_ABERTURA, C.VALOR_ABERTURA, C.STATUS, ' +
    'C.DATA_FECHAMENTO, C.VALOR_FECHAMENTO, ' +
    SQL_SALDO + ' AS SALDO ' +
    'FROM CAIXA C ' +
    'LEFT JOIN USUARIO U ON U.ID = C.USUARIO_ID ' +
    'WHERE (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL)';

  if Trim(AFiltro) <> '' then
    LSQL := LSQL + ' AND (UPPER(COALESCE(U.NOME, '''')) CONTAINING ' +
                   'UPPER(CAST(:PESQ AS VARCHAR(1000)))' +
                   ' OR CAST(C.NUMERO AS VARCHAR(20)) CONTAINING ' +
                   'CAST(:PESQ2 AS VARCHAR(1000)))';

  LSQL := LSQL + ' ORDER BY C.ID DESC';

  AQuery.Close;
  AQuery.SQL.Text := LSQL;
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  if Trim(AFiltro) <> '' then
  begin
    AQuery.ParamByName('PESQ').AsString := Trim(AFiltro);
    AQuery.ParamByName('PESQ2').AsString := Trim(AFiltro);
  end;
  AQuery.Open;
end;

procedure TCaixaService.CarregarMovimentos(AQuery: TSQLQuery;
  ACaixaId: Int64; const AFiltro: string);
var
  LSQL: string;
begin
  if AQuery = nil then
    raise Exception.Create('CarregarMovimentos: query não informada.');
  if ACaixaId <= 0 then
    raise Exception.Create('Caixa inválido.');

  LSQL :=
    'SELECT MC.ID, ' +
    'CASE MC.TIPO WHEN ''E'' THEN ''ENTRADA'' WHEN ''S'' THEN ''SAIDA'' ' +
    'WHEN ''V'' THEN ''VENDA'' ELSE MC.TIPO END AS TIPO, MC.VALOR, MC.DESCRICAO, MC.DATA_MOVIMENTO, ' +
    'U.NOME AS USUARIO FROM MOVIMENTO_CAIXA MC ' +
    'JOIN CAIXA C ON C.ID = MC.CAIXA_ID ' +
    'LEFT JOIN USUARIO U ON U.ID = MC.USUARIO_ID ' +
    { T4: MOVIMENTO_CAIXA nao tem EMPRESA_ID; isola pelo caixa. }
    'WHERE MC.CAIXA_ID = :CX ' +
    '  AND (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL)';

  if Trim(AFiltro) <> '' then
    LSQL := LSQL + ' AND (UPPER(COALESCE(MC.DESCRICAO, '''')) CONTAINING ' +
                   'UPPER(CAST(:PESQ AS VARCHAR(1000)))' +
                   ' OR UPPER(CASE MC.TIPO WHEN ''E'' THEN ''ENTRADA'' ' +
                   'WHEN ''S'' THEN ''SAIDA'' WHEN ''V'' THEN ''VENDA'' ' +
                   'ELSE MC.TIPO END) CONTAINING ' +
                   'UPPER(CAST(:PESQ2 AS VARCHAR(1000)))' +
                   ' OR UPPER(COALESCE(U.NOME, '''')) CONTAINING ' +
                   'UPPER(CAST(:PESQ3 AS VARCHAR(1000))))';

  LSQL := LSQL + ' ORDER BY MC.ID';

  AQuery.Close;
  AQuery.SQL.Text := LSQL;
  AQuery.ParamByName('CX').AsLargeInt := ACaixaId;
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  if Trim(AFiltro) <> '' then
  begin
    AQuery.ParamByName('PESQ').AsString := Trim(AFiltro);
    AQuery.ParamByName('PESQ2').AsString := Trim(AFiltro);
    AQuery.ParamByName('PESQ3').AsString := Trim(AFiltro);
  end;
  AQuery.Open;
end;

procedure TCaixaService.CarregarResumo(AQuery: TSQLQuery; ACaixaId: Int64);
begin
  if AQuery = nil then
    raise Exception.Create('CarregarResumo: query não informada.');
  if ACaixaId <= 0 then
    raise Exception.Create('Caixa inválido.');

  AQuery.Close;
  AQuery.SQL.Text :=
    'SELECT ' +
    'CAST(COALESCE(SUM(CASE WHEN MC.TIPO IN (''E'',''V'') THEN MC.VALOR ELSE 0 END), 0) ' +
    'AS NUMERIC(18,4)) AS ENTRADAS, ' +
    'CAST(COALESCE(SUM(CASE WHEN MC.TIPO = ''S'' THEN MC.VALOR ELSE 0 END), 0) ' +
    'AS NUMERIC(18,4)) AS SAIDAS, ' +
    'CAST(COALESCE(SUM(CASE WHEN MC.TIPO IN (''E'',''V'') THEN MC.VALOR ' +
    'WHEN MC.TIPO = ''S'' THEN -MC.VALOR ELSE 0 END), 0) ' +
    'AS NUMERIC(18,4)) AS SALDO ' +
    'FROM MOVIMENTO_CAIXA MC ' +
    'JOIN CAIXA C ON C.ID = MC.CAIXA_ID ' +
    'WHERE MC.CAIXA_ID = :CX ' +
    '  AND (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL)';
  AQuery.ParamByName('CX').AsLargeInt := ACaixaId;
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  AQuery.Open;
end;

end.

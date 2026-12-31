unit uRelatorioService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F7 - Relatórios operacionais e exportação
  ------------------------------------------------------------
  Consultas parametrizadas e sempre limitadas à empresa da sessão
  (TSessao.EmpresaId):
    - Pedidos de venda (período, status, número/cliente);
    - Vendas por produto (agrega itens por produto, exclui cancelados);
    - Contas a receber e a pagar (vencimento, status, pessoa/descrição);
    - Estoque atual (soma as linhas de ESTOQUE por produto da empresa,
      calcula valor e situação);
    - Produtos (situação e pesquisa por código/descrição/código de barras);
    - Clientes (situação e pesquisa por nome/documento/cidade).

  Exportação:
    - CSV UTF-8 com BOM, separador ';' (Excel pt-BR), datas dd/mm/aaaa,
      números com vírgula decimal e aspas apenas quando necessário;
    - XLSX (OpenXML) gerado com TZipper, sem dependência externa, com
      cabeçalho congelado, texto escapado e números nativos.

  As consultas são somente leitura (não abrem transação própria): usam a
  conexão/transação fornecida pelo TConexao, como as telas de relatório.
  ============================================================ }

interface

uses
  Classes, SysUtils, DB, SQLDB, uConexao, uPedidoStatus;

type
  TRelatorioTipo = (rtPedidosVenda, rtVendasPorProduto, rtContasReceber,
    rtContasPagar, rtEstoqueAtual, rtProdutos, rtClientes);

  TRelatorioFiltro = record
    DataInicio: TDateTime;
    DataFim: TDateTime;
    Status: string;
    Pesquisa: string;
  end;

  TRelatorioService = class
  private
    FConexao: TConexao;
    function SQLDoRelatorio(ATipo: TRelatorioTipo;
      const AFiltro: TRelatorioFiltro): string;
    procedure AplicarRotulos(AQuery: TSQLQuery; ATipo: TRelatorioTipo);
  public
    constructor Create;
    procedure CarregarRelatorio(AQuery: TSQLQuery; ATipo: TRelatorioTipo;
      const AFiltro: TRelatorioFiltro);
    function ExportarCSV(AQuery: TSQLQuery; const AArquivo: string): Integer;
    function ExportarXLSX(AQuery: TSQLQuery; const AArquivo: string): Integer;
  end;

function NomeRelatorio(ATipo: TRelatorioTipo): string;
function CodigoRelatorioParaArquivo(ATipo: TRelatorioTipo): string;
function RelatorioUsaPeriodo(ATipo: TRelatorioTipo): Boolean;
function RelatorioUsaStatus(ATipo: TRelatorioTipo): Boolean;

implementation

uses
  Math, uSessao, zipper;

const
  { Filtros de texto usam VARCHAR(1000) para não truncar pesquisas longas
    (mesma correção aplicada aos cadastros da F4). }
  FILTRO_TEXTO = 'VARCHAR(1000)';

function NomeRelatorio(ATipo: TRelatorioTipo): string;
begin
  case ATipo of
    rtPedidosVenda:     Result := 'Pedidos de venda';
    rtVendasPorProduto: Result := 'Vendas por produto';
    rtContasReceber:    Result := 'Contas a receber';
    rtContasPagar:      Result := 'Contas a pagar';
    rtEstoqueAtual:     Result := 'Estoque atual';
    rtProdutos:         Result := 'Produtos';
    rtClientes:         Result := 'Clientes';
  else
    Result := '';
  end;
end;

function CodigoRelatorioParaArquivo(ATipo: TRelatorioTipo): string;
begin
  case ATipo of
    rtPedidosVenda:     Result := 'pedidos_venda';
    rtVendasPorProduto: Result := 'vendas_por_produto';
    rtContasReceber:    Result := 'contas_receber';
    rtContasPagar:      Result := 'contas_pagar';
    rtEstoqueAtual:     Result := 'estoque_atual';
    rtProdutos:         Result := 'produtos';
    rtClientes:         Result := 'clientes';
  else
    Result := 'relatorio';
  end;
end;

function RelatorioUsaPeriodo(ATipo: TRelatorioTipo): Boolean;
begin
  Result := ATipo in [rtPedidosVenda, rtVendasPorProduto, rtContasReceber,
    rtContasPagar];
end;

function RelatorioUsaStatus(ATipo: TRelatorioTipo): Boolean;
begin
  Result := ATipo <> rtEstoqueAtual;
end;

{ ------------------------------------------------------------------ }
{ Helpers de exportação                                              }
{ ------------------------------------------------------------------ }

function CampoQuantidade(const AFieldName: string): Boolean;
var
  LNome: string;
begin
  LNome := UpperCase(Trim(AFieldName));
  Result := (LNome = 'QUANTIDADE') or (LNome = 'MINIMO') or
    (LNome = 'MAXIMO') or (LNome = 'ESTOQUE_MIN') or
    (LNome = 'ESTOQUE_MINIMO') or (LNome = 'ESTOQUE_MAXIMO') or
    (Copy(LNome, 1, 3) = 'QTD') or (Pos('QUANTIDADE', LNome) > 0);
end;

function FormatCSVNumero(AValor: Double; AQuantidade: Boolean): string;
var
  LFS: TFormatSettings;
begin
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := ',';
  LFS.ThousandSeparator := #0;
  if AQuantidade then
    Result := FormatFloat('0.00####', AValor, LFS)
  else
    Result := FormatFloat('0.00##', AValor, LFS);
end;

function FormatXLSXNumero(AValor: Double): string;
var
  LFS: TFormatSettings;
begin
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  LFS.ThousandSeparator := #0;
  Result := FormatFloat('0.############', AValor, LFS);
end;

function TextoCSV(const AValor: string): string;
var
  LPrecisaAspas: Boolean;
begin
  LPrecisaAspas := (Pos(';', AValor) > 0) or (Pos('"', AValor) > 0) or
    (Pos(#10, AValor) > 0) or (Pos(#13, AValor) > 0);
  if (not LPrecisaAspas) and (AValor <> '') and
    ((AValor[1] = ' ') or (AValor[Length(AValor)] = ' ')) then
    LPrecisaAspas := True;
  if LPrecisaAspas then
    Result := '"' + StringReplace(AValor, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := AValor;
end;

function ValorCSV(AField: TField; out ATexto: Boolean): string;
begin
  ATexto := True;
  if AField.IsNull then
  begin
    Result := '';
    Exit;
  end;
  case AField.DataType of
    ftDate, ftDateTime, ftTimeStamp:
      begin
        ATexto := False;
        Result := FormatDateTime('dd/mm/yyyy', AField.AsDateTime);
      end;
    ftFloat, ftCurrency, ftBCD, ftFMTBcd:
      begin
        ATexto := False;
        Result := FormatCSVNumero(AField.AsFloat, CampoQuantidade(AField.FieldName));
      end;
    ftBoolean:
      begin
        ATexto := False;
        if AField.AsBoolean then
          Result := 'Sim'
        else
          Result := 'Não';
      end;
  else
    { Remove o preenchimento à direita de colunas CHAR (ex.: status). }
    Result := TrimRight(AField.AsString);
  end;
end;

function EscapeXML(const ATexto: string): string;
var
  I: Integer;
  LChar: Char;
  LSaida: string;
begin
  LSaida := '';
  for I := 1 to Length(ATexto) do
  begin
    LChar := ATexto[I];
    case LChar of
      '&': LSaida := LSaida + '&amp;';
      '<': LSaida := LSaida + '&lt;';
      '>': LSaida := LSaida + '&gt;';
      '"': LSaida := LSaida + '&quot;';
      '''': LSaida := LSaida + '&apos;';
      #9, #10, #13: LSaida := LSaida + LChar;
    else
      if Ord(LChar) >= 32 then
        LSaida := LSaida + LChar
      else
        LSaida := LSaida + ' ';
    end;
  end;
  Result := LSaida;
end;

function ColunaExcel(AIndice: Integer): string;
var
  LNumero: Integer;
begin
  { 0 -> A, 25 -> Z, 26 -> AA, ... }
  Result := '';
  LNumero := AIndice + 1;
  while LNumero > 0 do
  begin
    Dec(LNumero);
    Result := Chr(Ord('A') + (LNumero mod 26)) + Result;
    LNumero := LNumero div 26;
  end;
end;

procedure EscreverLinhaCSV(AStream: TStream; const ALinha: string);
const
  CRLF: array[0..1] of Byte = ($0D, $0A);
begin
  if ALinha <> '' then
    AStream.WriteBuffer(ALinha[1], Length(ALinha));
  AStream.WriteBuffer(CRLF, 2);
end;

function StreamDeTexto(const ATexto: string): TMemoryStream;
begin
  Result := TMemoryStream.Create;
  if ATexto <> '' then
    Result.WriteBuffer(ATexto[1], Length(ATexto));
  Result.Position := 0;
end;

procedure ValidarDestino(const AArquivo: string; const AFormato: string);
var
  LPasta: string;
begin
  if Trim(AArquivo) = '' then
    raise Exception.Create('Informe o arquivo de destino (' + AFormato + ').');
  LPasta := ExtractFileDir(AArquivo);
  if (LPasta <> '') and (not DirectoryExists(LPasta)) then
    raise Exception.Create('A pasta de destino não existe: ' + LPasta);
end;

function XMLConteudoTipos: string;
begin
  Result :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
    '<Default Extension="xml" ContentType="application/xml"/>' +
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
    '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' +
    '</Types>';
end;

function XMLRelsRaiz: string;
begin
  Result :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>' +
    '</Relationships>';
end;

function XMLWorkbook: string;
begin
  Result :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ' +
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
    '<sheets><sheet name="Relatorio" sheetId="1" r:id="rId1"/></sheets>' +
    '</workbook>';
end;

function XMLRelsWorkbook: string;
begin
  Result :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' +
    '</Relationships>';
end;

function XMLStyles: string;
begin
  Result :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
    '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>' +
    '<fills count="2"><fill><patternFill patternType="none"/></fill>' +
    '<fill><patternFill patternType="gray125"/></fill></fills>' +
    '<borders count="1"><border/></borders>' +
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
    '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>' +
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>' +
    '</styleSheet>';
end;

{ ------------------------------------------------------------------ }
{ TRelatorioService                                                  }
{ ------------------------------------------------------------------ }

constructor TRelatorioService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
end;

function TRelatorioService.SQLDoRelatorio(ATipo: TRelatorioTipo;
  const AFiltro: TRelatorioFiltro): string;
var
  LAlias, LTabela, LJuncao, LCampoNome, LCampoPessoa: string;
begin
  Result := '';
  case ATipo of
    rtPedidosVenda:
      begin
        Result :=
          'SELECT PV.NUMERO, PV.DATA_EMISSAO, ' +
          'COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, ' +
          'CAST(' + SqlCaseStatusPedido('PV.STATUS') +
          ' AS VARCHAR(30)) AS STATUS, ' +
          'COALESCE(PV.SUBTOTAL, 0) AS SUBTOTAL, ' +
          'COALESCE(PV.DESCONTO, 0) AS DESCONTO, ' +
          'COALESCE(PV.ACRESCIMO, 0) AS ACRESCIMO, ' +
          'COALESCE(PV.TOTAL, 0) AS TOTAL ' +
          'FROM PEDIDO_VENDA PV ' +
          'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID ' +
          'WHERE PV.EMPRESA_ID = :EMP ' +
          '  AND PV.DATA_EMISSAO >= :DI AND PV.DATA_EMISSAO <= :DF';
        if Trim(AFiltro.Status) <> '' then
          Result := Result + ' AND PV.STATUS = :STATUS';
        if Trim(AFiltro.Pesquisa) <> '' then
          Result := Result +
            ' AND (UPPER(COALESCE(PV.NUMERO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(C.NOME, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ2 AS ' + FILTRO_TEXTO + ')))';
        Result := Result + ' ORDER BY PV.DATA_EMISSAO DESC, PV.NUMERO DESC';
      end;

    rtVendasPorProduto:
      begin
        Result :=
          'SELECT P.CODIGO, P.DESCRICAO AS PRODUTO, ' +
          'CAST(SUM(COALESCE(IP.QUANTIDADE, 0)) AS NUMERIC(15,4)) AS QUANTIDADE, ' +
          'CAST(SUM(COALESCE(IP.VALOR_TOTAL, 0)) AS NUMERIC(15,4)) AS TOTAL_VENDIDO, ' +
          'COUNT(DISTINCT PV.ID) AS PEDIDOS ' +
          'FROM PEDIDO_VENDA PV ' +
          'JOIN ITEM_PEDIDO IP ON IP.PEDIDO_VENDA_ID = PV.ID ' +
          'JOIN PRODUTO P ON P.ID = IP.PRODUTO_ID ' +
          'WHERE PV.EMPRESA_ID = :EMP ' +
          '  AND PV.DATA_EMISSAO >= :DI AND PV.DATA_EMISSAO <= :DF ' +
          '  AND PV.STATUS <> ''C''';
        if Trim(AFiltro.Status) <> '' then
          Result := Result + ' AND PV.STATUS = :STATUS';
        if Trim(AFiltro.Pesquisa) <> '' then
          Result := Result +
            ' AND (UPPER(COALESCE(P.CODIGO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(P.DESCRICAO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ2 AS ' + FILTRO_TEXTO + ')))';
        Result := Result +
          ' GROUP BY P.ID, P.CODIGO, P.DESCRICAO' +
          ' ORDER BY TOTAL_VENDIDO DESC, P.DESCRICAO';
      end;

    rtContasReceber, rtContasPagar:
      begin
        if ATipo = rtContasReceber then
        begin
          LTabela := 'CONTA_RECEBER';
          LAlias := 'CR';
          LJuncao := 'LEFT JOIN PESSOA C ON C.ID = CR.CLIENTE_ID';
          LCampoNome := 'C.NOME';
          LCampoPessoa := 'CLIENTE';
        end
        else
        begin
          LTabela := 'CONTA_PAGAR';
          LAlias := 'CP';
          LJuncao := 'LEFT JOIN PESSOA F ON F.ID = CP.FORNECEDOR_ID';
          LCampoNome := 'COALESCE(F.NOME_FANTASIA, F.NOME)';
          LCampoPessoa := 'FORNECEDOR';
        end;

        Result :=
          'SELECT ' + LAlias + '.DATA_VENCIMENTO AS VENCIMENTO, ' +
          'COALESCE(' + LCampoNome + ', ''(sem ' + LowerCase(LCampoPessoa) + ')'') AS ' +
          LCampoPessoa + ', ' +
          LAlias + '.DESCRICAO, ' +
          'COALESCE(' + LAlias + '.VALOR, 0) AS VALOR, ' +
          'COALESCE(' + LAlias + '.VALOR_JUROS, 0) AS JUROS, ' +
          'COALESCE(' + LAlias + '.VALOR_MULTA, 0) AS MULTA, ' +
          'COALESCE(' + LAlias + '.VALOR_PAGO, 0) AS VALOR_PAGO, ' +
          '(COALESCE(' + LAlias + '.VALOR, 0) + ' +
          'COALESCE(' + LAlias + '.VALOR_JUROS, 0) + ' +
          'COALESCE(' + LAlias + '.VALOR_MULTA, 0) - ' +
          'COALESCE(' + LAlias + '.VALOR_PAGO, 0)) AS SALDO, ' +
          'CAST(CASE ' + LAlias + '.STATUS WHEN ''A'' THEN ''Aberta'' ' +
          'WHEN ''P'' THEN ''Paga'' WHEN ''C'' THEN ''Cancelada'' ' +
          'ELSE ' + LAlias + '.STATUS END AS VARCHAR(20)) AS STATUS ' +
          'FROM ' + LTabela + ' ' + LAlias + ' ' + LJuncao + ' ' +
          'WHERE ' + LAlias + '.EMPRESA_ID = :EMP ' +
          '  AND ' + LAlias + '.DATA_VENCIMENTO >= :DI ' +
          '  AND ' + LAlias + '.DATA_VENCIMENTO <= :DF';

        if Trim(AFiltro.Status) <> '' then
          Result := Result + ' AND ' + LAlias + '.STATUS = :STATUS';

        if Trim(AFiltro.Pesquisa) <> '' then
          Result := Result +
            ' AND (UPPER(COALESCE(' + LCampoNome + ', '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(' + LAlias + '.DESCRICAO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ2 AS ' + FILTRO_TEXTO + ')))';

        Result := Result + ' ORDER BY ' + LAlias + '.DATA_VENCIMENTO, ' +
          LAlias + '.ID';
      end;

    rtEstoqueAtual:
      begin
        Result :=
          'SELECT P.CODIGO, P.DESCRICAO AS PRODUTO, ' +
          'CAST(COALESCE(E.QTD, 0) AS NUMERIC(15,4)) AS QUANTIDADE, ' +
          'COALESCE(P.ESTOQUE_MINIMO, 0) AS MINIMO, ' +
          'COALESCE(P.ESTOQUE_MAXIMO, 0) AS MAXIMO, ' +
          'COALESCE(E.CUSTO_MEDIO, P.PRECO_CUSTO, 0) AS CUSTO_MEDIO, ' +
          'CAST(COALESCE(E.QTD, 0) AS DOUBLE PRECISION) * ' +
          'CAST(COALESCE(E.CUSTO_MEDIO, P.PRECO_CUSTO, 0) AS DOUBLE PRECISION) ' +
          'AS VALOR_ESTOQUE, ' +
          'CAST(CASE WHEN COALESCE(E.QTD, 0) <= 0 THEN ''Zerado'' ' +
          'WHEN COALESCE(E.QTD, 0) < COALESCE(P.ESTOQUE_MINIMO, 0) ' +
          'THEN ''Abaixo do mínimo'' ELSE ''Normal'' END AS VARCHAR(40)) ' +
          'AS SITUACAO ' +
          'FROM PRODUTO P ' +
          'LEFT JOIN (SELECT PRODUTO_ID, ' +
          '  SUM(COALESCE(QUANTIDADE, 0)) AS QTD, ' +
          '  MAX(COALESCE(CUSTO_MEDIO, 0)) AS CUSTO_MEDIO ' +
          '  FROM ESTOQUE WHERE EMPRESA_ID = :EMP2 GROUP BY PRODUTO_ID) E ' +
          '  ON E.PRODUTO_ID = P.ID ' +
          'WHERE P.EMPRESA_ID = :EMP';
        if Trim(AFiltro.Pesquisa) <> '' then
          Result := Result +
            ' AND (UPPER(COALESCE(P.CODIGO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(P.DESCRICAO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ2 AS ' + FILTRO_TEXTO + ')))';
        Result := Result + ' ORDER BY P.DESCRICAO';
      end;

    rtProdutos:
      begin
        Result :=
          'SELECT P.CODIGO, P.DESCRICAO AS PRODUTO, ' +
          'COALESCE(U.SIGLA, U.ABREVIATURA, '''') AS UNIDADE, ' +
          'COALESCE(P.PRECO_CUSTO, 0) AS PRECO_CUSTO, ' +
          'COALESCE(P.PRECO_VENDA, 0) AS PRECO_VENDA, ' +
          'COALESCE(P.ESTOQUE_MINIMO, 0) AS ESTOQUE_MIN, ' +
          'CAST(CASE WHEN COALESCE(P.ATIVO, ''A'') = ''I'' THEN ''Inativo'' ' +
          'ELSE ''Ativo'' END AS VARCHAR(20)) AS SITUACAO ' +
          'FROM PRODUTO P ' +
          'LEFT JOIN UNIDADE U ON U.ID = P.UNIDADE_ID ' +
          'WHERE P.EMPRESA_ID = :EMP';
        if Trim(AFiltro.Status) <> '' then
          Result := Result + ' AND COALESCE(P.ATIVO, ''A'') = :STATUS';
        if Trim(AFiltro.Pesquisa) <> '' then
          Result := Result +
            ' AND (UPPER(COALESCE(P.CODIGO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(P.DESCRICAO, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ2 AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(P.CODIGO_BARRAS, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ3 AS ' + FILTRO_TEXTO + ')))';
        Result := Result + ' ORDER BY P.DESCRICAO';
      end;

    rtClientes:
      begin
        Result :=
          'SELECT PE.NOME, ' +
          'CAST(CASE WHEN PE.TIPO_PESSOA = ''J'' THEN ''Jurídica'' ' +
          'ELSE ''Física'' END AS VARCHAR(30)) AS TIPO_PESSOA, ' +
          'COALESCE(PE.CPF_CNPJ, '''') AS CPF_CNPJ, ' +
          'COALESCE(PE.TELEFONE, '''') AS TELEFONE, ' +
          'COALESCE(PE.CIDADE, '''') AS CIDADE, ' +
          'COALESCE(PE.UF, '''') AS UF, ' +
          'CAST(CASE WHEN COALESCE(PE.ATIVO, ''A'') = ''I'' THEN ''Inativo'' ' +
          'ELSE ''Ativo'' END AS VARCHAR(20)) AS SITUACAO ' +
          'FROM PESSOA PE ' +
          'WHERE PE.EMPRESA_ID = :EMP AND PE.TIPO = ''C''';
        if Trim(AFiltro.Status) <> '' then
          Result := Result + ' AND COALESCE(PE.ATIVO, ''A'') = :STATUS';
        if Trim(AFiltro.Pesquisa) <> '' then
          Result := Result +
            ' AND (UPPER(COALESCE(PE.NOME, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(PE.CPF_CNPJ, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ2 AS ' + FILTRO_TEXTO + '))' +
            ' OR UPPER(COALESCE(PE.CIDADE, '''')) CONTAINING ' +
            'UPPER(CAST(:PESQ3 AS ' + FILTRO_TEXTO + ')))';
        Result := Result + ' ORDER BY PE.NOME';
      end;
  end;
end;

procedure TRelatorioService.AplicarRotulos(AQuery: TSQLQuery;
  ATipo: TRelatorioTipo);

  procedure Rotular(const ACampo, ARotulo: string);
  var
    LField: TField;
  begin
    if AQuery = nil then
      Exit;
    LField := AQuery.FindField(ACampo);
    if LField <> nil then
      LField.DisplayLabel := ARotulo;
  end;

begin
  if AQuery = nil then
    Exit;
  case ATipo of
    rtPedidosVenda:
      begin
        Rotular('NUMERO', 'Número');
        Rotular('DATA_EMISSAO', 'Emissão');
        Rotular('CLIENTE', 'Cliente');
        Rotular('STATUS', 'Status');
        Rotular('SUBTOTAL', 'Subtotal');
        Rotular('DESCONTO', 'Desconto');
        Rotular('ACRESCIMO', 'Acréscimo');
        Rotular('TOTAL', 'Total');
      end;
    rtVendasPorProduto:
      begin
        Rotular('CODIGO', 'Código');
        Rotular('PRODUTO', 'Produto');
        Rotular('QUANTIDADE', 'Quantidade');
        Rotular('TOTAL_VENDIDO', 'Total vendido');
        Rotular('PEDIDOS', 'Pedidos');
      end;
    rtContasReceber, rtContasPagar:
      begin
        Rotular('VENCIMENTO', 'Vencimento');
        if ATipo = rtContasReceber then
          Rotular('CLIENTE', 'Cliente')
        else
          Rotular('FORNECEDOR', 'Fornecedor');
        Rotular('DESCRICAO', 'Descrição');
        Rotular('VALOR', 'Valor');
        Rotular('JUROS', 'Juros');
        Rotular('MULTA', 'Multa');
        Rotular('VALOR_PAGO', 'Pago');
        Rotular('SALDO', 'Saldo');
        Rotular('STATUS', 'Situação');
      end;
    rtEstoqueAtual:
      begin
        Rotular('CODIGO', 'Código');
        Rotular('PRODUTO', 'Produto');
        Rotular('QUANTIDADE', 'Quantidade');
        Rotular('MINIMO', 'Mínimo');
        Rotular('MAXIMO', 'Máximo');
        Rotular('CUSTO_MEDIO', 'Custo médio');
        Rotular('VALOR_ESTOQUE', 'Valor em estoque');
        Rotular('SITUACAO', 'Situação');
      end;
    rtProdutos:
      begin
        Rotular('CODIGO', 'Código');
        Rotular('PRODUTO', 'Produto');
        Rotular('UNIDADE', 'Unid.');
        Rotular('PRECO_CUSTO', 'Preço de custo');
        Rotular('PRECO_VENDA', 'Preço de venda');
        Rotular('ESTOQUE_MIN', 'Estoque mínimo');
        Rotular('SITUACAO', 'Situação');
      end;
    rtClientes:
      begin
        Rotular('NOME', 'Nome');
        Rotular('TIPO_PESSOA', 'Tipo');
        Rotular('CPF_CNPJ', 'CPF/CNPJ');
        Rotular('TELEFONE', 'Telefone');
        Rotular('CIDADE', 'Cidade');
        Rotular('UF', 'UF');
        Rotular('SITUACAO', 'Situação');
      end;
  end;
end;

procedure TRelatorioService.CarregarRelatorio(AQuery: TSQLQuery;
  ATipo: TRelatorioTipo; const AFiltro: TRelatorioFiltro);
var
  LSQL: string;
begin
  if AQuery = nil then
    raise Exception.Create('CarregarRelatorio: query não informada.');
  if RelatorioUsaPeriodo(ATipo) and (AFiltro.DataFim < AFiltro.DataInicio) then
    raise Exception.Create('A data final não pode ser anterior à inicial.');

  if FConexao = nil then
    FConexao := TConexao.GetInstance;

  LSQL := SQLDoRelatorio(ATipo, AFiltro);

  AQuery.Close;
  AQuery.DataBase := FConexao.Connection;
  AQuery.Transaction := FConexao.Transaction;
  AQuery.SQL.Text := LSQL;

  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  if ATipo = rtEstoqueAtual then
    AQuery.ParamByName('EMP2').AsLargeInt := TSessao.GetInstance.EmpresaId;

  if RelatorioUsaPeriodo(ATipo) then
  begin
    AQuery.ParamByName('DI').AsDate := AFiltro.DataInicio;
    AQuery.ParamByName('DF').AsDate := AFiltro.DataFim;
  end;

  if RelatorioUsaStatus(ATipo) and (Trim(AFiltro.Status) <> '') then
    AQuery.ParamByName('STATUS').AsString := Trim(AFiltro.Status);

  if Trim(AFiltro.Pesquisa) <> '' then
  begin
    AQuery.ParamByName('PESQ').AsString := Trim(AFiltro.Pesquisa);
    AQuery.ParamByName('PESQ2').AsString := Trim(AFiltro.Pesquisa);
    if AQuery.Params.FindParam('PESQ3') <> nil then
      AQuery.ParamByName('PESQ3').AsString := Trim(AFiltro.Pesquisa);
  end;

  AQuery.Open;
  AplicarRotulos(AQuery, ATipo);
end;

function TRelatorioService.ExportarCSV(AQuery: TSQLQuery;
  const AArquivo: string): Integer;
var
  LStream: TFileStream;
  LLinha, LValor, LCabecalho: string;
  LField: TField;
  I: Integer;
  LTexto: Boolean;
const
  BOM: array[0..2] of Byte = ($EF, $BB, $BF);
begin
  if AQuery = nil then
    raise Exception.Create('ExportarCSV: query não informada.');
  if not AQuery.Active then
    raise Exception.Create('ExportarCSV: a consulta não está ativa.');
  ValidarDestino(AArquivo, 'CSV');

  Result := 0;
  LStream := TFileStream.Create(AArquivo, fmCreate);
  try
    LStream.WriteBuffer(BOM, 3);

    LLinha := '';
    for I := 0 to AQuery.FieldCount - 1 do
    begin
      if I > 0 then
        LLinha := LLinha + ';';
      LCabecalho := Trim(AQuery.Fields[I].DisplayLabel);
      if LCabecalho = '' then
        LCabecalho := AQuery.Fields[I].FieldName;
      LLinha := LLinha + TextoCSV(LCabecalho);
    end;
    EscreverLinhaCSV(LStream, LLinha);

    AQuery.DisableControls;
    try
      AQuery.First;
      while not AQuery.EOF do
      begin
        LLinha := '';
        for I := 0 to AQuery.FieldCount - 1 do
        begin
          if I > 0 then
            LLinha := LLinha + ';';
          LField := AQuery.Fields[I];
          LValor := ValorCSV(LField, LTexto);
          if LTexto then
            LValor := TextoCSV(LValor);
          LLinha := LLinha + LValor;
        end;
        EscreverLinhaCSV(LStream, LLinha);
        Inc(Result);
        AQuery.Next;
      end;
    finally
      AQuery.EnableControls;
    end;
    if AQuery.Active then
      AQuery.First;
  finally
    LStream.Free;
  end;
end;

function TRelatorioService.ExportarXLSX(AQuery: TSQLQuery;
  const AArquivo: string): Integer;
var
  LStreams: array[0..5] of TMemoryStream;
  LZip: TZipper;
  LSheet, LValor, LCabecalho, LCellRef, LUltimaColuna: string;
  LField: TField;
  I, LRowNum: Integer;
  LStream: TFileStream;
begin
  if AQuery = nil then
    raise Exception.Create('ExportarXLSX: query não informada.');
  if not AQuery.Active then
    raise Exception.Create('ExportarXLSX: a consulta não está ativa.');
  ValidarDestino(AArquivo, 'XLSX');

  Result := 0;
  LSheet := '';

  { Cabeçalho (linha 1) }
  LSheet := LSheet + '<row r="1">';
  for I := 0 to AQuery.FieldCount - 1 do
  begin
    LCabecalho := Trim(AQuery.Fields[I].DisplayLabel);
    if LCabecalho = '' then
      LCabecalho := AQuery.Fields[I].FieldName;
    LCellRef := ColunaExcel(I) + '1';
    LSheet := LSheet +
      '<c r="' + LCellRef + '" t="inlineStr"><is><t xml:space="preserve">' +
      EscapeXML(LCabecalho) + '</t></is></c>';
  end;
  LSheet := LSheet + '</row>';

  { Dados (a partir da linha 2) }
  LRowNum := 2;
  AQuery.DisableControls;
  try
    AQuery.First;
    while not AQuery.EOF do
    begin
      LSheet := LSheet + '<row r="' + IntToStr(LRowNum) + '">';
      for I := 0 to AQuery.FieldCount - 1 do
      begin
        LField := AQuery.Fields[I];
        if not LField.IsNull then
        begin
          LCellRef := ColunaExcel(I) + IntToStr(LRowNum);
          case LField.DataType of
            ftFloat, ftCurrency, ftBCD, ftFMTBcd:
              LSheet := LSheet + '<c r="' + LCellRef + '"><v>' +
                FormatXLSXNumero(LField.AsFloat) + '</v></c>';
            ftSmallint, ftInteger, ftWord, ftLargeint, ftAutoInc:
              LSheet := LSheet + '<c r="' + LCellRef + '"><v>' +
                LField.AsString + '</v></c>';
            ftDate, ftDateTime, ftTimeStamp:
              begin
                LValor := FormatDateTime('dd/mm/yyyy', LField.AsDateTime);
                LSheet := LSheet + '<c r="' + LCellRef +
                  '" t="inlineStr"><is><t xml:space="preserve">' +
                  EscapeXML(LValor) + '</t></is></c>';
              end;
          else
            LSheet := LSheet + '<c r="' + LCellRef +
              '" t="inlineStr"><is><t xml:space="preserve">' +
              EscapeXML(TrimRight(LField.AsString)) + '</t></is></c>';
          end;
        end;
      end;
      LSheet := LSheet + '</row>';
      Inc(Result);
      Inc(LRowNum);
      AQuery.Next;
    end;
  finally
    AQuery.EnableControls;
  end;
  if AQuery.Active then
    AQuery.First;

  if AQuery.FieldCount > 0 then
    LUltimaColuna := ColunaExcel(AQuery.FieldCount - 1)
  else
    LUltimaColuna := 'A';
  if LRowNum < 2 then
    LRowNum := 2;

  LSheet :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
    '<dimension ref="A1:' + LUltimaColuna + IntToStr(LRowNum - 1) + '"/>' +
    '<sheetViews><sheetView workbookViewId="0">' +
    '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>' +
    '</sheetView></sheetViews>' +
    '<cols><col min="1" max="' +
    IntToStr(Max(1, AQuery.FieldCount)) + '" width="20" customWidth="1"/></cols>' +
    '<sheetData>' + LSheet + '</sheetData>' +
    '</worksheet>';

  for I := Low(LStreams) to High(LStreams) do
    LStreams[I] := nil;
  LZip := TZipper.Create;
  try
    LStreams[0] := StreamDeTexto(XMLConteudoTipos);
    LStreams[1] := StreamDeTexto(XMLRelsRaiz);
    LStreams[2] := StreamDeTexto(XMLWorkbook);
    LStreams[3] := StreamDeTexto(XMLRelsWorkbook);
    LStreams[4] := StreamDeTexto(XMLStyles);
    LStreams[5] := StreamDeTexto(LSheet);

    LZip.Entries.AddFileEntry(LStreams[0], '[Content_Types].xml');
    LZip.Entries.AddFileEntry(LStreams[1], '_rels/.rels');
    LZip.Entries.AddFileEntry(LStreams[2], 'xl/workbook.xml');
    LZip.Entries.AddFileEntry(LStreams[3], 'xl/_rels/workbook.xml.rels');
    LZip.Entries.AddFileEntry(LStreams[4], 'xl/styles.xml');
    LZip.Entries.AddFileEntry(LStreams[5], 'xl/worksheets/sheet1.xml');
    LZip.FileName := AArquivo;
    LZip.ZipAllFiles;
  finally
    LZip.Free;
    for I := Low(LStreams) to High(LStreams) do
      if LStreams[I] <> nil then
        LStreams[I].Free;
  end;

  { Garante que o arquivo foi realmente criado (TZipper grava direto no destino). }
  LStream := TFileStream.Create(AArquivo, fmOpenRead or fmShareDenyWrite);
  try
    if LStream.Size <= 0 then
      raise Exception.Create('Falha ao gerar o arquivo XLSX.');
  finally
    LStream.Free;
  end;
end;

end.

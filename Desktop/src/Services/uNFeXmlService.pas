unit uNFeXmlService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Importacao de XML de NF-e
  ------------------------------------------------------------
  Le o XML da NF-e (autorizada ou nao) sem depender do ACBr e
  importa como nota de entrada da empresa da sessao:

    - parser proprio de tags, tolerante a prefixo de namespace;
    - fornecedor localizado pelo CNPJ (somente digitos) e, na
      falta, pelo nome do emitente;
    - produto localizado por CODIGO/CODIGO_BARRAS (cProd/cEAN);
    - itens sem produto ficam gravados e sao contados para o
      usuario vincular depois (duplo clique na tela);
    - chave de acesso repetida na empresa e recusada;
    - se um item falhar, a nota parcial e removida.

  A gravacao do cabecalho/item (totais, auditoria e transacao)
  continua em TNotaEntradaService.
  ============================================================ }

interface

uses
  Classes, SysUtils;

type
  ENFeXml = class(Exception);

  TNFeXmlItem = record
    Codigo: string;
    Ean: string;
    Descricao: string;
    Ncm: string;
    Cfop: string;
    CstIcms: string;
    Unidade: string;
    Quantidade: Double;
    ValorUnitario: Double;
    Desconto: Double;
  end;

  TNFeXml = class
  public
    ChaveAcesso: string;
    Numero: string;
    Serie: string;
    Modelo: string;
    DataEmissao: TDate;
    NaturezaOperacao: string;
    Cfop: string;
    EmitenteNome: string;
    EmitenteCnpj: string;
    ValorProdutos: Double;
    ValorFrete: Double;
    ValorSeguro: Double;
    ValorDesconto: Double;
    ValorOutras: Double;
    ValorTotal: Double;
    { Campos preenchidos quando o XML é de serviço: NFS-e nacional 1.01
      (Provedor = 'NACIONAL') ou municipal legado ABRASF (Provedor =
      'MUNICIPAL'/'SIGCORP'/'BETA').
      TipoDocumento = 'NFS-e' (Modelo 'NFS') ou 'RPS' (Modelo 'RPS'). }
    TipoDocumento: string;
    Provedor: string;
    ChaveOriginal: string;
    InscricaoMunicipal: string;
    MunicipioIBGE: string;
    CodigoServico: string;
    AliquotaISS: Double;
    ValorISS: Double;
    ValorRetPis: Double;
    ValorRetCofins: Double;
    ValorRetInss: Double;
    Itens: array of TNFeXmlItem;
    { Acrescenta um item vazio e devolve o indice criado. }
    function AdicionarItem: Integer;
  end;

  { Leitura pura do XML: nao toca no banco. }
  TNFeXmlParser = class
  public
    { Remove BOM e prefixos de namespace (nfe:, ns2: ...), para que a
      leitura por tags funcione tanto no XML padrao quanto no prefixado. }
    class function Normalizar(const AXml: string): string;
    class function DeArquivo(const ACaminho: string): TNFeXml;
    class function DeTexto(const AXml: string): TNFeXml;
  end;

  { Importacao do XML como nota de entrada (status Aberta). }
  TNFeImportService = class
  public
    { Devolve True quando a nota foi criada. ANotaId recebe o ID da nota,
      AItensIncluidos o total de itens gravados e AItensSemProduto quantos
      ficaram sem vinculo com o cadastro de produtos. }
    class function Importar(const ACaminhoXML: string; out ANotaId: Int64;
      out AItensIncluidos, AItensSemProduto: Integer): Boolean;
  end;

implementation

uses
  StrUtils, sha1, SQLDB, uConexao, uSessao, uAuditoria, uNotaEntradaService,
  uImportacaoXmlMapService;

const
  { XSD nacional 1.01: TSIdNFSe = 'NFS' + 50 dígitos (53 posições).
    CHAVE_ACESSO e IMPORTACAO_XML_ITEM.CHAVE têm só 44, por isso a chave
    interna é 'NFS' + SHA-1 em hexadecimal (43). A chave original fica no
    log de auditoria; a interna é determinística e cabe nas duas colunas. }
  NFS_ID_PREFIXO = 'NFS';

function ChaveInternaNFS(const AIdOriginal: string): string;
begin
  Result := NFS_ID_PREFIXO + SHA1Print(SHA1String(AIdOriginal));
end;

function SomenteDigitos(const AValor: string): string;
var
  LI: Integer;
begin
  Result := '';
  for LI := 1 to Length(AValor) do
    if AValor[LI] in ['0'..'9'] then
      Result := Result + AValor[LI];
end;

{ Entidades XML mais comuns (descricao de produto costuma vir com &amp;). }
function DecodificarXml(const AValor: string): string;
begin
  Result := StringReplace(AValor, '&lt;', '<', [rfReplaceAll]);
  Result := StringReplace(Result, '&gt;', '>', [rfReplaceAll]);
  Result := StringReplace(Result, '&quot;', '"', [rfReplaceAll]);
  Result := StringReplace(Result, '&apos;', '''', [rfReplaceAll]);
  // &amp; por ultimo para nao decodificar duas vezes (&amp;lt;)
  Result := StringReplace(Result, '&amp;', '&', [rfReplaceAll]);
end;

{ Texto interno da primeira tag encontrada. Aceita atributos na abertura
  (<tag ...>) e ignora tags cujo nome apenas comeca igual (ex.: detX). }
function TagTexto(const ATexto, ATag: string): string;
var
  LAbre, LFecha: string;
  LP1, LP2, LFim: Integer;
begin
  Result := '';
  LAbre := '<' + ATag;
  LFecha := '</' + ATag + '>';
  LP1 := 1;
  while True do
  begin
    LP1 := PosEx(LAbre, ATexto, LP1);
    if LP1 = 0 then
      Exit;
    if (LP1 + Length(LAbre) <= Length(ATexto)) and
       ((ATexto[LP1 + Length(LAbre)] = '>') or
        (ATexto[LP1 + Length(LAbre)] = ' ')) then
      Break;
    Inc(LP1, Length(LAbre));
  end;
  LFim := PosEx('>', ATexto, LP1);
  if LFim = 0 then
    Exit;
  LP2 := PosEx(LFecha, ATexto, LFim + 1);
  if LP2 = 0 then
    Exit;
  Result := DecodificarXml(Trim(Copy(ATexto, LFim + 1, LP2 - LFim - 1)));
end;

{ Todos os blocos de uma tag, na ordem do arquivo. }
function TagBlocos(const ATexto, ATag: string): TStringList;
var
  LAbre, LFecha: string;
  LP, LP1, LP2: Integer;
begin
  Result := TStringList.Create;
  LAbre := '<' + ATag;
  LFecha := '</' + ATag + '>';
  LP := 1;
  while True do
  begin
    LP1 := PosEx(LAbre, ATexto, LP);
    if LP1 = 0 then
      Break;
    if LP1 + Length(LAbre) > Length(ATexto) then
      Break;
    if not ((ATexto[LP1 + Length(LAbre)] = '>') or
            (ATexto[LP1 + Length(LAbre)] = ' ')) then
    begin
      LP := LP1 + Length(LAbre);
      Continue;
    end;
    LP1 := PosEx('>', ATexto, LP1) + 1;
    LP2 := PosEx(LFecha, ATexto, LP1);
    if LP2 = 0 then
      Break;
    Result.Add(Copy(ATexto, LP1, LP2 - LP1));
    LP := LP2 + Length(LFecha);
  end;
end;

function NumXml(const AValor: string): Double;
var
  LTexto: string;
begin
  LTexto := Trim(AValor);
  if LTexto = '' then
    Exit(0);
  LTexto := StringReplace(LTexto, ' ', '', [rfReplaceAll]);
  if FormatSettings.DecimalSeparator = ',' then
    LTexto := StringReplace(LTexto, '.', ',', [rfReplaceAll])
  else
    LTexto := StringReplace(LTexto, ',', '.', [rfReplaceAll]);
  Result := StrToFloatDef(LTexto, 0);
end;

function DataXml(const AValor: string): TDate;
var
  LAno, LMes, LDia: Integer;
begin
  Result := 0;
  // Formatos aceitos: ISO da NF-e/NFS-e (2026-10-17T13:50:48-03:00,
  // 2026-10-17) e o DD/MM/AAAA usado por alguns emissores municipais.
  if Length(AValor) < 10 then
    Exit;
  if (AValor[5] = '-') and (AValor[8] = '-') then
  begin
    LAno := StrToIntDef(Copy(AValor, 1, 4), 0);
    LMes := StrToIntDef(Copy(AValor, 6, 2), 0);
    LDia := StrToIntDef(Copy(AValor, 9, 2), 0);
  end
  else if ((AValor[3] = '/') or (AValor[3] = '-')) and
          ((AValor[6] = '/') or (AValor[6] = '-')) then
  begin
    LDia := StrToIntDef(Copy(AValor, 1, 2), 0);
    LMes := StrToIntDef(Copy(AValor, 4, 2), 0);
    LAno := StrToIntDef(Copy(AValor, 7, 4), 0);
  end
  else
    Exit;
  if (LAno > 1900) and (LMes >= 1) and (LMes <= 12) and
     (LDia >= 1) and (LDia <= 31) then
    Result := EncodeDate(LAno, LMes, LDia);
end;

function ChaveDoXml(const ATexto: string): string;
var
  LP, LFim: Integer;
begin
  Result := '';
  LP := Pos('Id="', ATexto);
  if LP = 0 then
    Exit;
  Result := Copy(ATexto, LP + 4, 60);
  LFim := Pos('"', Result);
  if LFim > 0 then
    Result := Copy(Result, 1, LFim - 1);
  Result := Trim(Result);
  if (Length(Result) > 3) and (Copy(Result, 1, 3) = 'NFe') then
    Result := Copy(Result, 4, Length(Result));
end;

{ Lê um atributo da tag de abertura (ex.: Id em <infNFSe Id="...">).
  TagBlocos devolve só o conteúdo, por isso o atributo é lido do texto todo. }
function AtributoTag(const ATexto, ATag, AAtrib: string): string;
var
  LP, LFim, LPos: Integer;
  LAbre, LCabecalho, LPadrao: string;
begin
  Result := '';
  LAbre := '<' + ATag;
  LP := PosEx(LAbre, ATexto, 1);
  if LP = 0 then
    Exit;
  LFim := PosEx('>', ATexto, LP);
  if LFim = 0 then
    Exit;
  LCabecalho := Copy(ATexto, LP, LFim - LP);
  LPadrao := AAtrib + '=';
  LPos := PosEx(LPadrao, LCabecalho);
  if LPos = 0 then
    Exit;
  LPos := LPos + Length(LPadrao);
  if (LPos > Length(LCabecalho)) or (LCabecalho[LPos] <> '"') then
    Exit;
  Inc(LPos);
  LFim := PosEx('"', LCabecalho, LPos);
  if LFim = 0 then
    Exit;
  Result := DecodificarXml(Trim(Copy(LCabecalho, LPos, LFim - LPos)));
end;

{ ------------------------------------------------------------------
  Leitura tolerante a maiúsculas/minúsculas (layout municipal ABRASF
  varia entre InfNfse/InfNFSe/InfNfs e Cnpj/CNPJ). O LowerCase preserva
  as posições dos bytes, então o recorte é feito no texto original.
  ------------------------------------------------------------------ }

function TagBlocosCI(const ATexto, ATag: string): TStringList;
var
  LTextoMin, LTagMin: string;
  LTextoLen, LTagLen, LP, LP1, LP2: Integer;
  LChar: Char;
begin
  Result := TStringList.Create;
  LTextoMin := LowerCase(ATexto);
  LTagMin := LowerCase(ATag);
  LTextoLen := Length(LTextoMin);
  LTagLen := Length(LTagMin);
  LP := 1;
  while LP <= LTextoLen do
  begin
    LP1 := PosEx('<' + LTagMin, LTextoMin, LP);
    if LP1 = 0 then
      Break;
    LP := LP1 + 1;
    if LP1 + 1 + LTagLen > LTextoLen then
      Continue;
    LChar := LTextoMin[LP1 + 1 + LTagLen];
    if not (LChar in ['>', ' ', #9, #10, #13]) then
      Continue;
    LP1 := PosEx('>', LTextoMin, LP1 + 1 + LTagLen);
    if LP1 = 0 then
      Break;
    if (LP1 > 1) and (LTextoMin[LP1 - 1] = '/') then
    begin
      LP := LP1 + 1;
      Continue;
    end;
    LP2 := PosEx('</' + LTagMin + '>', LTextoMin, LP1 + 1);
    if LP2 = 0 then
      Break;
    Result.Add(Copy(ATexto, LP1 + 1, LP2 - LP1 - 1));
    LP := LP2 + LTagLen + 3;
  end;
end;

function TagTextoCI(const ATexto, ATag: string): string;
var
  LLista: TStringList;
begin
  Result := '';
  LLista := TagBlocosCI(ATexto, ATag);
  try
    if LLista.Count > 0 then
      Result := Trim(DecodificarXml(LLista[0]));
  finally
    LLista.Free;
  end;
end;

function BlocoCI(const ATexto, ATag: string; out ABloco: string): Boolean;
var
  LLista: TStringList;
begin
  ABloco := '';
  LLista := TagBlocosCI(ATexto, ATag);
  try
    Result := LLista.Count > 0;
    if Result then
      ABloco := LLista[0];
  finally
    LLista.Free;
  end;
end;

function PrimeiroTextoCI(const ATexto: string;
  const ATags: array of string): string;
var
  LI: Integer;
begin
  Result := '';
  for LI := Low(ATags) to High(ATags) do
  begin
    Result := TagTextoCI(ATexto, ATags[LI]);
    if Trim(Result) <> '' then
      Exit;
  end;
  Result := '';
end;

function AtributoTagCI(const ATexto, ATag, AAtrib: string): string;
var
  LTextoMin, LTagMin, LAtribMin: string;
  LP, LFim, LPos: Integer;
  LCabecalho: string;
begin
  Result := '';
  LTextoMin := LowerCase(ATexto);
  LTagMin := LowerCase(ATag);
  LP := PosEx('<' + LTagMin, LTextoMin, 1);
  if LP = 0 then
    Exit;
  if (LP + Length(LTagMin) < Length(LTextoMin)) and
     not (LTextoMin[LP + 1 + Length(LTagMin)] in ['>', ' ', #9, #10, #13]) then
    Exit;
  LFim := PosEx('>', ATexto, LP);
  if LFim = 0 then
    Exit;
  LCabecalho := Copy(ATexto, LP, LFim - LP);
  LAtribMin := LowerCase(AAtrib) + '=';
  LPos := PosEx(LAtribMin, LowerCase(LCabecalho));
  if LPos = 0 then
    Exit;
  LPos := LPos + Length(LAtribMin);
  if (LPos > Length(LCabecalho)) or (LCabecalho[LPos] <> '"') then
    Exit;
  Inc(LPos);
  LFim := PosEx('"', LCabecalho, LPos);
  if LFim = 0 then
    Exit;
  Result := DecodificarXml(Trim(Copy(LCabecalho, LPos, LFim - LPos)));
end;

function PrimeiroAtributoCI(const ATexto: string;
  const ATags: array of string; const AAtrib: string): string;
var
  LI: Integer;
begin
  Result := '';
  for LI := Low(ATags) to High(ATags) do
  begin
    Result := AtributoTagCI(ATexto, ATags[LI], AAtrib);
    if Result <> '' then
      Exit;
  end;
end;

{ Provedor municipal pelo namespace do XML (SIGCORP/BETA) ou genérico. }
function ProvedorMunicipal(const ATexto: string): string;
var
  LTextoMin, LNs: string;
  LP, LFim, LPos: Integer;
begin
  LTextoMin := LowerCase(ATexto);
  LNs := '';
  LP := 1;
  while True do
  begin
    LP := PosEx('xmlns', LTextoMin, LP);
    if LP = 0 then
      Break;
    LFim := PosEx('=', LTextoMin, LP);
    if LFim = 0 then
      Break;
    if (LFim + 1 <= Length(ATexto)) and (ATexto[LFim + 1] = '"') then
    begin
      LPos := PosEx('"', ATexto, LFim + 2);
      if LPos = 0 then
        Break;
      LNs := LNs + ' ' + LowerCase(Copy(ATexto, LFim + 2,
        LPos - LFim - 2));
      LP := LPos + 1;
    end
    else
      LP := LP + 5;
  end;
  if Pos('sigcorp', LNs) > 0 then
    Exit('SIGCORP');
  if (Pos('beta.com', LNs) > 0) or (Pos('betasistemas', LNs) > 0) or
     (Pos('beta.org', LNs) > 0) or (Pos('beta.ind.br', LNs) > 0) then
    Exit('BETA');
  Result := 'MUNICIPAL';
end;

{ ABRASF grava a alíquota como fração (0,05) em alguns emissores e como
  percentual (5,00) em outros; o modelo interno usa percentual. }
function AliquotaPercentual(const AValor: Double): Double;
begin
  if (AValor > 0) and (AValor <= 1) then
    Result := AValor * 100
  else
    Result := AValor;
end;

{ ------------------------------------------------------------------
  NFS-e/RPS municipal legado (ABRASF 1.0/2.0x/2.04, Sigcorp, Beta e
  alias infNFS-e) — leitura pura, sem ACBr/rede.
  Layouts: InfNfse (nota emitida), InfRps (RPS antigo) e
  InfDeclaracaoPrestacaoServico (RPS 2.04); também aceita DPS/infDPS.
  Sintetiza 1 item de serviço (sem NCM/CFOP/estoque) para reaproveitar
  o importador e o rastro.
  ------------------------------------------------------------------ }
function ParseServicoMunicipal(const ATexto, ABloco,
  ADocumento: string): TNFeXml;
var
  LProvedor, LId, LChaveBase, LServ, LPrest, LIdent, LValores: string;
  LValoresNfse, LOrgao, LItemDescricao, LCodigoServico: string;
  LItem: TNFeXmlItem;
  LIndice: Integer;
  LValorServico, LDesconto, LAliquota, LValorISS, LValorTotal: Double;
  LEhNfse: Boolean;
begin
  Result := TNFeXml.Create;
  try
    LEhNfse := ADocumento = 'NFS-e';
    LProvedor := ProvedorMunicipal(ATexto);

    if LEhNfse then
      LId := PrimeiroAtributoCI(ATexto, ['InfNfse', 'infNFS-e'], 'Id')
    else
      LId := PrimeiroAtributoCI(ATexto,
        ['InfDeclaracaoPrestacaoServico', 'InfRps', 'infDPS', 'Rps'], 'Id');

    Result.TipoDocumento := ADocumento;
    Result.Modelo := 'NFS';
    if not LEhNfse then
      Result.Modelo := 'RPS';
    Result.Provedor := LProvedor;
    Result.NaturezaOperacao := 'PRESTACAO DE SERVICOS';
    Result.Cfop := '';
    Result.DataEmissao := DataXml(PrimeiroTextoCI(ABloco,
      ['DataEmissao', 'DataEmissaoRps', 'dhEmi', 'dEmi']));

    LIdent := TagTextoCI(ABloco, 'IdentificacaoRps');
    Result.Numero := PrimeiroTextoCI(LIdent, ['Numero']);
    if Result.Numero = '' then
      Result.Numero := PrimeiroTextoCI(ABloco, ['Numero', 'nDPS', 'nRps']);
    Result.Serie := PrimeiroTextoCI(LIdent, ['Serie']);
    if Result.Serie = '' then
      Result.Serie := PrimeiroTextoCI(ABloco, ['Serie', 'serie']);
    if Result.Serie = '' then
      Result.Serie := '1';

    LPrest := TagTextoCI(ABloco, 'PrestadorServico');
    if LPrest = '' then
      LPrest := TagTextoCI(ABloco, 'Prestador');
    if LPrest <> '' then
    begin
      Result.EmitenteCnpj := PrimeiroTextoCI(LPrest, ['CNPJ', 'CPF']);
      Result.EmitenteNome := PrimeiroTextoCI(LPrest,
        ['RazaoSocial', 'NomeFantasia', 'xNome', 'Nome']);
      Result.InscricaoMunicipal := PrimeiroTextoCI(LPrest,
        ['InscricaoMunicipal', 'IM']);
    end;
    if Result.EmitenteCnpj = '' then
      Result.EmitenteCnpj := PrimeiroTextoCI(ABloco, ['CNPJ', 'CPF']);
    if Result.EmitenteNome = '' then
      Result.EmitenteNome := PrimeiroTextoCI(ABloco,
        ['RazaoSocial', 'xNome', 'NomeFantasia']);
    if Result.InscricaoMunicipal = '' then
      Result.InscricaoMunicipal := PrimeiroTextoCI(ABloco,
        ['InscricaoMunicipal', 'IM']);

    LServ := TagTextoCI(ABloco, 'Servico');
    LOrgao := TagTextoCI(ABloco, 'OrgaoGerador');
    Result.MunicipioIBGE := PrimeiroTextoCI(LOrgao, ['CodigoMunicipio']);
    if Result.MunicipioIBGE = '' then
      Result.MunicipioIBGE := PrimeiroTextoCI(
        TagTextoCI(LServ, 'MunicipioPrestacao'),
        ['CodigoMunicipio', 'cLocPrestacao']);
    if Result.MunicipioIBGE = '' then
      Result.MunicipioIBGE := PrimeiroTextoCI(ABloco,
        ['cLocPrestacao', 'cLocEmi', 'CodigoMunicipio']);
    if Result.MunicipioIBGE = '' then
      Result.MunicipioIBGE := PrimeiroTextoCI(
        TagTextoCI(ABloco, 'MunicipioPrestacao'), ['CodigoMunicipio']);

    LValores := PrimeiroTextoCI(LServ,
      ['ValoresServico', 'ValoresNfse', 'Valores', 'valores']);
    if LValores = '' then
      LValores := PrimeiroTextoCI(ABloco,
        ['ValoresServico', 'ValoresNfse', 'Valores', 'valores']);
    LValoresNfse := PrimeiroTextoCI(ABloco, ['ValoresNfse']);
    if LValoresNfse = '' then
      LValoresNfse := TagTextoCI(ABloco, 'ValoresNfse');

    LCodigoServico := PrimeiroTextoCI(LServ,
      ['ItemListaServico', 'CodigoServico', 'CodigoTributarioMunicipio',
       'cTribNac']);
    if LCodigoServico = '' then
      LCodigoServico := PrimeiroTextoCI(ABloco,
        ['ItemListaServico', 'CodigoServico', 'cTribNac']);
    Result.CodigoServico := LCodigoServico;

    LItemDescricao := PrimeiroTextoCI(LServ,
      ['Discriminacao', 'xDescServ', 'DescricaoServico', 'Descricao']);
    if LItemDescricao = '' then
      LItemDescricao := PrimeiroTextoCI(ABloco,
        ['Discriminacao', 'xDescServ', 'DescricaoServico']);

    LValorServico := NumXml(PrimeiroTextoCI(LValores,
      ['ValorServicos', 'ValorServico', 'vServ']));
    if LValorServico <= 0 then
      LValorServico := NumXml(PrimeiroTextoCI(LServ,
        ['ValorServicos', 'ValorServico', 'vServ']));
    if LValorServico <= 0 then
      LValorServico := NumXml(PrimeiroTextoCI(ABloco,
        ['ValorServicos', 'ValorServico', 'vServ']));

    LDesconto := NumXml(PrimeiroTextoCI(LValores,
      ['DescontoIncondicionado', 'vDesc']));
    if LDesconto <= 0 then
      LDesconto := NumXml(PrimeiroTextoCI(LServ,
        ['DescontoIncondicionado', 'DescontoCondicionado']));

    LAliquota := NumXml(PrimeiroTextoCI(LValoresNfse, ['Aliquota', 'pAliq']));
    if LAliquota <= 0 then
      LAliquota := NumXml(PrimeiroTextoCI(LValores, ['Aliquota', 'pAliq']));
    Result.AliquotaISS := AliquotaPercentual(LAliquota);

    LValorISS := NumXml(PrimeiroTextoCI(LValoresNfse,
      ['ValorIss', 'vISSQN']));
    if LValorISS <= 0 then
      LValorISS := NumXml(PrimeiroTextoCI(LValores, ['ValorIss', 'vISSQN']));
    if LValorISS <= 0 then
      LValorISS := NumXml(PrimeiroTextoCI(LServ, ['ValorIss', 'vISSQN']));
    if (LValorISS <= 0) and (Result.AliquotaISS > 0) then
      LValorISS := LValorServico * Result.AliquotaISS / 100;
    Result.ValorISS := LValorISS;

    LValorTotal := NumXml(PrimeiroTextoCI(LValoresNfse,
      ['ValorLiquidoNfse', 'vLiq']));
    if LValorTotal <= 0 then
      LValorTotal := NumXml(PrimeiroTextoCI(LValores,
        ['ValorLiquidoNfse', 'vLiq']));
    if LValorTotal <= 0 then
      LValorTotal := NumXml(PrimeiroTextoCI(ABloco,
        ['ValorLiquidoNfse', 'vLiq']));
    if LValorTotal <= 0 then
      LValorTotal := LValorServico - LDesconto;

    Result.ValorProdutos := LValorServico;
    Result.ValorDesconto := LDesconto;
    Result.ValorTotal := LValorTotal;
    Result.ValorRetPis := NumXml(PrimeiroTextoCI(LValores,
      ['ValorPis', 'vPis']));
    Result.ValorRetCofins := NumXml(PrimeiroTextoCI(LValores,
      ['ValorCofins', 'vCofins']));
    Result.ValorRetInss := NumXml(PrimeiroTextoCI(LValores,
      ['ValorInss', 'vRetCP']));

    { Sem Id no XML (comum em RPS/declaração), a identidade é composta
      com provedor, prestador, série/número e município. A chave interna
      é sempre determinística e cabe em 44 posições. }
    if LId <> '' then
      LChaveBase := LId
    else
      LChaveBase := 'SEMID|' + LProvedor + '|' + ADocumento + '|' +
        SomenteDigitos(Result.EmitenteCnpj) + '|' +
        Result.InscricaoMunicipal + '|' + Result.Serie + '|' +
        Result.Numero + '|' + Result.MunicipioIBGE + '|' +
        FormatDateTime('yyyymmdd', Result.DataEmissao) + '|' +
        FormatFloat('0.00', LValorServico);
    Result.ChaveOriginal := LChaveBase;
    Result.ChaveAcesso := ChaveInternaNFS('MUNICIPAL|' + ADocumento + '|' +
      LProvedor + '|' + LChaveBase);

    LItem.Codigo := LCodigoServico;
    LItem.Ean := '';
    LItem.Descricao := LItemDescricao;
    LItem.Ncm := '';
    LItem.Cfop := '';
    LItem.CstIcms := '';
    LItem.Unidade := 'UN';
    LItem.Quantidade := 1;
    LItem.ValorUnitario := LValorServico;
    LItem.Desconto := LDesconto;
    LIndice := Result.AdicionarItem;
    Result.Itens[LIndice] := LItem;

    if Trim(Result.Numero) = '' then
      raise ENFeXml.Create(ADocumento +
        ' municipal sem número (Numero/IdentificacaoRps).');
    if LValorServico <= 0 then
      raise ENFeXml.Create(ADocumento +
        ' municipal sem valor de serviço (ValorServicos).');
    if Trim(LItemDescricao) = '' then
      raise ENFeXml.Create(ADocumento +
        ' municipal sem descrição do serviço (Discriminacao).');
    if (Trim(Result.EmitenteCnpj) = '') and
       (Trim(Result.EmitenteNome) = '') then
      raise ENFeXml.Create(ADocumento +
        ' municipal sem emitente/prestador (CNPJ/CPF/nome).');
  except
    Result.Free;
    raise;
  end;
end;

{ ------------------------------------------------------------------
  NFS-e Nacional 1.01 (Sistema Nacional) — leitura pura, sem ACBr/rede.
  Estrutura XSD: NFSe/infNFSe/emit + valores + DPS/infDPS(serv,valores).
  Como a NFS-e tem um único serviço por DPS, o parser sintetiza 1 item
  em TNFeXml.Itens para reaproveitar o importador e o rastro do 3.89.
  ------------------------------------------------------------------ }
function ParseNFSe(const LTexto, LBloco: string): TNFeXml;
var
  LIdNFSe, LDps, LInfDps, LServ, LCServ, LValServ, LValores, LTotal: string;
  LEmit, LPrest, LTrib, LTribMun, LTribFed, LPisCofins: string;
  LItem: TNFeXmlItem;
  LIndice: Integer;
  LValorServico: Double;
begin
  Result := TNFeXml.Create;
  try
    LIdNFSe := AtributoTag(LTexto, 'infNFSe', 'Id');
    if (Length(LIdNFSe) <> 53) or
       (Copy(LIdNFSe, 1, 3) <> NFS_ID_PREFIXO) or
       (Length(SomenteDigitos(Copy(LIdNFSe, 4, 50))) <> 50) then
      raise ENFeXml.Create('NFS-e sem Id válido (NFS + 50 dígitos).');

    Result.TipoDocumento := 'NFS-e';
    Result.Provedor := 'NACIONAL';
    Result.Modelo := 'NFS';
    Result.ChaveOriginal := LIdNFSe;
    Result.ChaveAcesso := ChaveInternaNFS(LIdNFSe);
    Result.NaturezaOperacao := 'PRESTACAO DE SERVICOS';
    Result.Cfop := '';

    LDps := TagTexto(LBloco, 'DPS');
    LInfDps := TagTexto(LDps, 'infDPS');
    Result.Numero := TagTexto(LBloco, 'nNFSe');
    Result.Serie := TagTexto(LInfDps, 'serie');
    if Trim(Result.Serie) = '' then
      Result.Serie := '1';
    Result.DataEmissao := DataXml(TagTexto(LBloco, 'dhProc'));
    if Result.DataEmissao <= 0 then
      Result.DataEmissao := DataXml(TagTexto(LInfDps, 'dhEmi'));

    LEmit := TagTexto(LBloco, 'emit');
    LPrest := TagTexto(LInfDps, 'prest');
    Result.EmitenteNome := TagTexto(LEmit, 'xNome');
    Result.EmitenteCnpj := TagTexto(LEmit, 'CNPJ');
    if Trim(Result.EmitenteCnpj) = '' then
      Result.EmitenteCnpj := TagTexto(LEmit, 'CPF');
    if Trim(Result.EmitenteNome) = '' then
      Result.EmitenteNome := TagTexto(LPrest, 'xNome');
    if Trim(Result.EmitenteCnpj) = '' then
      Result.EmitenteCnpj := TagTexto(LPrest, 'CNPJ');
    if Trim(Result.EmitenteCnpj) = '' then
      Result.EmitenteCnpj := TagTexto(LPrest, 'CPF');
    Result.InscricaoMunicipal := TagTexto(LEmit, 'IM');
    if Trim(Result.InscricaoMunicipal) = '' then
      Result.InscricaoMunicipal := TagTexto(LPrest, 'IM');
    Result.MunicipioIBGE := TagTexto(LInfDps, 'cLocEmi');
    if Trim(Result.MunicipioIBGE) = '' then
      Result.MunicipioIBGE := TagTexto(
        TagTexto(LInfDps, 'locPrest'), 'cLocPrestacao');

    LServ := TagTexto(LInfDps, 'serv');
    LCServ := TagTexto(LServ, 'cServ');
    Result.CodigoServico := TagTexto(LCServ, 'cTribNac');

    LValores := TagTexto(LInfDps, 'valores');
    LValServ := TagTexto(LValores, 'vServPrest');
    LValorServico := NumXml(TagTexto(LValServ, 'vServ'));
    if LValorServico <= 0 then
      LValorServico := NumXml(TagTexto(LValores, 'vServ'));
    LTotal := TagTexto(LBloco, 'valores');
    Result.ValorTotal := NumXml(TagTexto(LTotal, 'vLiq'));
    if Result.ValorTotal <= 0 then
      Result.ValorTotal := LValorServico;
    Result.ValorProdutos := LValorServico;
    Result.ValorDesconto := NumXml(TagTexto(
      TagTexto(LValores, 'vDescCondIncond'), 'vDescIncond'));

    LTrib := TagTexto(LValores, 'trib');
    LTribMun := TagTexto(LTrib, 'tribMun');
    LTribFed := TagTexto(LTrib, 'tribFed');
    LPisCofins := TagTexto(LTribFed, 'piscofins');
    Result.AliquotaISS := NumXml(TagTexto(LTribMun, 'pAliq'));
    Result.ValorISS := NumXml(TagTexto(LTotal, 'vISSQN'));
    if Result.ValorISS <= 0 then
      Result.ValorISS := Result.AliquotaISS * LValorServico / 100;
    Result.ValorRetPis := NumXml(TagTexto(LPisCofins, 'vPis'));
    Result.ValorRetCofins := NumXml(TagTexto(LPisCofins, 'vCofins'));
    Result.ValorRetInss := NumXml(TagTexto(LTribFed, 'vRetCP'));

    LItem.Codigo := Result.CodigoServico;
    LItem.Ean := '';
    LItem.Descricao := TagTexto(LCServ, 'xDescServ');
    LItem.Ncm := '';
    LItem.Cfop := '';
    LItem.CstIcms := '';
    LItem.Unidade := 'UN';
    LItem.Quantidade := 1;
    LItem.ValorUnitario := LValorServico;
    LItem.Desconto := Result.ValorDesconto;
    LIndice := Result.AdicionarItem;
    Result.Itens[LIndice] := LItem;

    if Trim(Result.Numero) = '' then
      raise ENFeXml.Create('NFS-e sem número (nNFSe).');
    if Trim(LItem.Descricao) = '' then
      raise ENFeXml.Create('NFS-e sem descrição do serviço (xDescServ).');
    if LValorServico <= 0 then
      raise ENFeXml.Create('NFS-e sem valor de serviço (vServ).');
    if (Trim(Result.EmitenteCnpj) = '') and
       (Trim(Result.EmitenteNome) = '') then
      raise ENFeXml.Create('NFS-e sem emitente (CNPJ/CPF/nome).');
  except
    Result.Free;
    raise;
  end;
end;

{ ------------------------------------------------------------------
  TNFeXml
  ------------------------------------------------------------------ }

function TNFeXml.AdicionarItem: Integer;
begin
  Result := Length(Itens);
  SetLength(Itens, Result + 1);
end;

{ ------------------------------------------------------------------
  TNFeXmlParser
  ------------------------------------------------------------------ }

class function TNFeXmlParser.Normalizar(const AXml: string): string;
var
  LI, LJ: Integer;
begin
  Result := '';
  LI := 1;
  // BOM UTF-8
  if (Length(AXml) >= 3) and (AXml[1] = #$EF) and
     (AXml[2] = #$BB) and (AXml[3] = #$BF) then
    LI := 4;
  while LI <= Length(AXml) do
  begin
    if AXml[LI] = '<' then
    begin
      Result := Result + '<';
      Inc(LI);
      if (LI <= Length(AXml)) and (AXml[LI] = '/') then
      begin
        Result := Result + '/';
        Inc(LI);
      end;
      // pula o prefixo de namespace (nfe:, ns2: ...)
      LJ := LI;
      while (LJ <= Length(AXml)) and
            (AXml[LJ] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.']) do
        Inc(LJ);
      if (LJ <= Length(AXml)) and (AXml[LJ] = ':') then
        LI := LJ + 1;
    end
    else
    begin
      Result := Result + AXml[LI];
      Inc(LI);
    end;
  end;
end;

class function TNFeXmlParser.DeTexto(const AXml: string): TNFeXml;
var
  LTexto, LBloco, LEmit, LTotal, LDet, LProd, LImposto, LCst: string;
  LLista: TStringList;
  LI, LIndice: Integer;
  LItem: TNFeXmlItem;
begin
  if Trim(AXml) = '' then
    raise ENFeXml.Create('Arquivo XML vazio ou ilegível.');

  LTexto := Normalizar(AXml);

  { NFS-e Nacional 1.01 tem prioridade na detecção: o bloco infNFSe
    carrega a DPS anexa e não deve cair no parser de NF-e. }
  if Pos('<infNFSe', LTexto) > 0 then
  begin
    LLista := TagBlocos(LTexto, 'infNFSe');
    try
      if LLista.Count = 0 then
        raise ENFeXml.Create('XML NFS-e inválido (infNFSe sem fechamento).');
      Exit(ParseNFSe(LTexto, LLista[0]));
    finally
      LLista.Free;
    end;
  end;

  { NFS-e municipal emitida (ABRASF 1.0/2.0x/2.04) e alias infNFS-e. }
  if BlocoCI(LTexto, 'InfNfse', LBloco) or
     BlocoCI(LTexto, 'infNFS-e', LBloco) then
    Exit(ParseServicoMunicipal(LTexto, LBloco, 'NFS-e'));

  { RPS/declaração de serviço municipal (ABRASF 2.04 usa
    InfDeclaracaoPrestacaoServico; 1.0/2.0x usa InfRps; alguns
    emissores mandam só o bloco Rps ou o DPS/infDPS). }
  if BlocoCI(LTexto, 'InfDeclaracaoPrestacaoServico', LBloco) or
     BlocoCI(LTexto, 'InfRps', LBloco) or
     BlocoCI(LTexto, 'infDPS', LBloco) or
     BlocoCI(LTexto, 'Rps', LBloco) or
     BlocoCI(LTexto, 'DPS', LBloco) then
    Exit(ParseServicoMunicipal(LTexto, LBloco, 'RPS'));

  LLista := TagBlocos(LTexto, 'infNFe');
  try
    if LLista.Count = 0 then
      raise ENFeXml.Create(
        'XML não parece ser NF-e nem NFS-e (tags infNFe/infNFSe ausentes).');
    LBloco := LLista[0];
  finally
    LLista.Free;
  end;

  Result := TNFeXml.Create;
  try
    Result.ChaveAcesso := ChaveDoXml(LTexto);
    Result.Numero := TagTexto(LBloco, 'nNF');
    Result.Serie := TagTexto(LBloco, 'serie');
    Result.Modelo := TagTexto(LBloco, 'mod');
    if Trim(Result.Modelo) = '' then
      Result.Modelo := '55';
    Result.TipoDocumento := Result.Modelo;
    Result.Provedor := 'NACIONAL';
    Result.DataEmissao := DataXml(TagTexto(LBloco, 'dhEmi'));
    if Result.DataEmissao <= 0 then
      Result.DataEmissao := DataXml(TagTexto(LBloco, 'dEmi'));
    Result.NaturezaOperacao := TagTexto(LBloco, 'natOp');

    LEmit := TagTexto(LBloco, 'emit');
    if LEmit <> '' then
    begin
      Result.EmitenteNome := TagTexto(LEmit, 'xNome');
      Result.EmitenteCnpj := TagTexto(LEmit, 'CNPJ');
      if Trim(Result.EmitenteCnpj) = '' then
        Result.EmitenteCnpj := TagTexto(LEmit, 'CPF');
    end;

    { totais vem do bloco ICMSTot; sem ele, tenta no proprio infNFe }
    LTotal := TagTexto(LBloco, 'ICMSTot');
    if Trim(LTotal) = '' then
      LTotal := LBloco;
    Result.ValorProdutos := NumXml(TagTexto(LTotal, 'vProd'));
    Result.ValorFrete := NumXml(TagTexto(LTotal, 'vFrete'));
    Result.ValorSeguro := NumXml(TagTexto(LTotal, 'vSeg'));
    Result.ValorDesconto := NumXml(TagTexto(LTotal, 'vDesc'));
    Result.ValorOutras := NumXml(TagTexto(LTotal, 'vOutro'));
    Result.ValorTotal := NumXml(TagTexto(LTotal, 'vNF'));

    LLista := TagBlocos(LBloco, 'det');
    try
      for LI := 0 to LLista.Count - 1 do
      begin
        LDet := LLista[LI];
        LProd := TagTexto(LDet, 'prod');
        if Trim(LProd) = '' then
          LProd := LDet;

        LItem.Codigo := TagTexto(LProd, 'cProd');
        LItem.Ean := TagTexto(LProd, 'cEAN');
        LItem.Descricao := TagTexto(LProd, 'xProd');
        LItem.Ncm := TagTexto(LProd, 'NCM');
        LItem.Cfop := TagTexto(LProd, 'CFOP');
        LItem.CstIcms := '';
        LItem.Unidade := TagTexto(LProd, 'uCom');
        LItem.Quantidade := NumXml(TagTexto(LProd, 'qCom'));
        LItem.ValorUnitario := NumXml(TagTexto(LProd, 'vUnCom'));
        LItem.Desconto := NumXml(TagTexto(LProd, 'vDesc'));

        LImposto := TagTexto(LDet, 'ICMS');
        if Trim(LImposto) <> '' then
        begin
          LCst := TagTexto(LImposto, 'CST');
          if Trim(LCst) = '' then
            LCst := TagTexto(LImposto, 'CSOSN');
          LItem.CstIcms := LCst;
        end;

        if LItem.Quantidade <= 0 then
          LItem.Quantidade := 1;

        LIndice := Result.AdicionarItem;
        Result.Itens[LIndice] := LItem;
      end;
    finally
      LLista.Free;
    end;

    if Length(SomenteDigitos(Result.ChaveAcesso)) <> 44 then
      raise ENFeXml.Create('XML sem chave de acesso válida (44 dígitos).');
    if Trim(Result.Numero) = '' then
      raise ENFeXml.Create('XML sem o número da nota (nNF).');
    if Length(Result.Itens) = 0 then
      raise ENFeXml.Create('XML sem itens (det).');
    if (Trim(Result.EmitenteCnpj) = '') and
       (Trim(Result.EmitenteNome) = '') then
      raise ENFeXml.Create('XML sem emitente (CNPJ/nome).');

    Result.Cfop := Result.Itens[0].Cfop;
  except
    Result.Free;
    raise;
  end;
end;

class function TNFeXmlParser.DeArquivo(const ACaminho: string): TNFeXml;
var
  LArquivo: TStringList;
begin
  if not FileExists(ACaminho) then
    raise ENFeXml.Create('Arquivo XML não encontrado: ' + ACaminho);
  LArquivo := TStringList.Create;
  try
    LArquivo.LoadFromFile(ACaminho);
    Result := DeTexto(LArquivo.Text);
  finally
    LArquivo.Free;
  end;
end;

{ ------------------------------------------------------------------
  TNFeImportService
  ------------------------------------------------------------------ }

function LocalizarFornecedor(const ANFe: TNFeXml;
  AQuery: TSQLQuery): Int64;
var
  LDOC: string;
begin
  Result := 0;
  LDOC := SomenteDigitos(ANFe.EmitenteCnpj);
  if LDOC <> '' then
  begin
    AQuery.Close;
    AQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PESSOA WHERE TIPO = ''F'' AND ' +
      'EMPRESA_ID = :EMP AND ' +
      'REPLACE(REPLACE(REPLACE(CAST(COALESCE(CPF_CNPJ, '''') AS VARCHAR(40)), ' +
      '''.'', ''''), ''/'', ''''), ''-'', '''') = CAST(:DOC AS VARCHAR(40)) ' +
      'ORDER BY ID';
    AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    AQuery.ParamByName('DOC').AsString := LDOC;
    AQuery.Open;
    if not AQuery.IsEmpty then
      Result := AQuery.FieldByName('ID').AsLargeInt;
    AQuery.Close;
  end;

  if (Result = 0) and (Trim(ANFe.EmitenteNome) <> '') then
  begin
    AQuery.Close;
    AQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PESSOA WHERE TIPO = ''F'' AND ' +
      'EMPRESA_ID = :EMP AND ' +
      '(UPPER(COALESCE(NOME, NOME_FANTASIA)) = UPPER(:NOME) OR ' +
      ' UPPER(COALESCE(NOME_FANTASIA, NOME)) = UPPER(:NOME)) ORDER BY ID';
    AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    AQuery.ParamByName('NOME').AsString := Trim(ANFe.EmitenteNome);
    AQuery.Open;
    if not AQuery.IsEmpty then
      Result := AQuery.FieldByName('ID').AsLargeInt;
    AQuery.Close;
  end;
end;

function LocalizarProduto(const AItem: TNFeXmlItem;
  AQuery: TSQLQuery): Int64;
var
  LEan: string;
begin
  Result := 0;
  if Trim(AItem.Codigo) <> '' then
  begin
    AQuery.Close;
    AQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PRODUTO WHERE EMPRESA_ID = :EMP AND ' +
      '(CODIGO = :C OR CODIGO_BARRAS = :C) ORDER BY ID';
    AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    AQuery.ParamByName('C').AsString := Trim(AItem.Codigo);
    AQuery.Open;
    if not AQuery.IsEmpty then
      Result := AQuery.FieldByName('ID').AsLargeInt;
    AQuery.Close;
  end;

  if Result = 0 then
  begin
    LEan := Trim(AItem.Ean);
    if (LEan <> '') and (UpperCase(LEan) <> 'SEM GTIN') then
    begin
      AQuery.Close;
      AQuery.SQL.Text :=
        'SELECT FIRST 1 ID FROM PRODUTO WHERE EMPRESA_ID = :EMP AND ' +
        'CODIGO_BARRAS = :C ORDER BY ID';
      AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      AQuery.ParamByName('C').AsString := LEan;
      AQuery.Open;
      if not AQuery.IsEmpty then
        Result := AQuery.FieldByName('ID').AsLargeInt;
      AQuery.Close;
    end;
  end;
end;

{ NFS-e (nacional ou municipal) e RPS/DPS são documentos de serviço:
  não movimentam estoque e a classificação do rastro é o código do serviço. }
function DocumentoServico(const ATipo: string): Boolean;
begin
  Result := (ATipo = 'NFS-e') or (ATipo = 'RPS');
end;

function NotaDaChave(const AChave: string; AQuery: TSQLQuery): Int64;
begin
  Result := 0;
  AQuery.Close;
  AQuery.SQL.Text :=
    'SELECT FIRST 1 ID FROM NOTA_ENTRADA WHERE EMPRESA_ID = :EMP AND ' +
    'CHAVE_ACESSO = :CHAVE AND STATUS <> ''C'' ORDER BY ID';
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  AQuery.ParamByName('CHAVE').AsString := AChave;
  AQuery.Open;
  if not AQuery.IsEmpty then
    Result := AQuery.FieldByName('ID').AsLargeInt;
  AQuery.Close;
end;

procedure RemoverNotaParcial(ANotaId: Int64; AQuery: TSQLQuery;
  AConexao: TConexao);
begin
  if ANotaId <= 0 then
    Exit;
  try
    AConexao.IniciarTransacao;
    AQuery.Close;
    AQuery.SQL.Text :=
      'DELETE FROM IMPORTACAO_XML_ITEM WHERE NOTA_ENTRADA_ID = :ID';
    AQuery.ParamByName('ID').AsLargeInt := ANotaId;
    AQuery.ExecSQL;
    AQuery.Close;
    AQuery.SQL.Text :=
      'DELETE FROM NOTA_ENTRADA_ITEM WHERE NOTA_ENTRADA_ID = :ID';
    AQuery.ParamByName('ID').AsLargeInt := ANotaId;
    AQuery.ExecSQL;
    AConexao.Confirmar;

    AQuery.Close;
    AQuery.SQL.Text :=
      'DELETE FROM NOTA_ENTRADA WHERE ID = :ID AND STATUS = ''A''';
    AQuery.ParamByName('ID').AsLargeInt := ANotaId;
    AConexao.IniciarTransacao;
    AQuery.ExecSQL;
    AConexao.Confirmar;
  except
    // compensacao best effort: nao esconde o erro original
  end;
end;

class function TNFeImportService.Importar(const ACaminhoXML: string;
  out ANotaId: Int64; out AItensIncluidos, AItensSemProduto: Integer): Boolean;
var
  LNFe: TNFeXml;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LNota: TNotaEntradaService;
  LMapa: TImportacaoXmlMapService;
  LDados: TNotaEntradaCabecalho;
  LFornecedorId, LProdutoId, LNotaExistente, LItemId: Int64;
  LI: Integer;
  LClassificacao, LSituacao, LChaveAuditoria, LTipoItem: string;
  LCodigoServico, LMunicipioIBGE: string;
  LAliquotaISS, LValorISS: Double;
begin
  Result := False;
  ANotaId := 0;
  AItensIncluidos := 0;
  AItensSemProduto := 0;

  LNFe := TNFeXmlParser.DeArquivo(ACaminhoXML);
  try
    { NFS-e/RPS: a chave original não cabe em CHAVE_ACESSO; o log guarda
      o valor completo, o banco usa a chave interna determinística de 43. }
    if DocumentoServico(LNFe.TipoDocumento) then
      LChaveAuditoria := LNFe.ChaveOriginal
    else
      LChaveAuditoria := LNFe.ChaveAcesso;
    LConexao := TConexao.GetInstance;
    LQuery := TSQLQuery.Create(nil);
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;

      LNotaExistente := NotaDaChave(LNFe.ChaveAcesso, LQuery);
      if LNotaExistente > 0 then
        raise ENFeXml.Create(Format(
          'Este XML (%s) já foi importado (nota de entrada %d).',
          [LNFe.TipoDocumento, LNotaExistente]));

      LFornecedorId := LocalizarFornecedor(LNFe, LQuery);
      if LFornecedorId <= 0 then
        raise ENFeXml.Create(Format(
          'Fornecedor "%s" (CNPJ %s) não encontrado no cadastro da empresa. ' +
          'Cadastre-o e importe novamente.',
          [Trim(LNFe.EmitenteNome), Trim(LNFe.EmitenteCnpj)]));

      LDados.FornecedorId := LFornecedorId;
      LDados.Numero := LNFe.Numero;
      LDados.Serie := LNFe.Serie;
      LDados.Modelo := LNFe.Modelo;
      LDados.ChaveAcesso := LNFe.ChaveAcesso;
      LDados.DataEmissao := LNFe.DataEmissao;
      if LDados.DataEmissao <= 0 then
        LDados.DataEmissao := Date;
      LDados.DataEntrada := Date;
      LDados.NaturezaOperacao := LNFe.NaturezaOperacao;
      LDados.Cfop := LNFe.Cfop;
      LDados.ValorFrete := LNFe.ValorFrete;
      LDados.ValorSeguro := LNFe.ValorSeguro;
      LDados.ValorOutras := LNFe.ValorOutras;
      LDados.ValorDesconto := LNFe.ValorDesconto;
      LDados.CondicaoPagamentoId := 0;
      LDados.TipoDocumento := LNFe.TipoDocumento;
      LDados.Provedor := LNFe.Provedor;

      LNota := TNotaEntradaService.Create;
      LMapa := TImportacaoXmlMapService.Create;
      try
        ANotaId := LNota.SalvarCabecalho(0, LDados);
        try
          for LI := 0 to High(LNFe.Itens) do
          begin
            LProdutoId := LocalizarProduto(LNFe.Itens[LI], LQuery);
            if LProdutoId <= 0 then
            begin
              Inc(AItensSemProduto);
              LSituacao := 'PENDENTE';
            end
            else
              LSituacao := 'MAPEADO';
            if DocumentoServico(LNFe.TipoDocumento) then
            begin
              LTipoItem := 'SERVICO';
              LCodigoServico := LNFe.CodigoServico;
              LMunicipioIBGE := LNFe.MunicipioIBGE;
              LAliquotaISS := LNFe.AliquotaISS;
              LValorISS := LNFe.ValorISS;
            end
            else
            begin
              LTipoItem := 'PRODUTO';
              LCodigoServico := '';
              LMunicipioIBGE := '';
              LAliquotaISS := 0;
              LValorISS := 0;
            end;
            LItemId := LNota.SalvarItem(ANotaId, 0, LProdutoId,
              LNFe.Itens[LI].Descricao, LNFe.Itens[LI].Quantidade,
              LNFe.Itens[LI].ValorUnitario, LNFe.Itens[LI].Desconto,
              LNFe.Itens[LI].Ncm, LNFe.Itens[LI].Cfop,
              LNFe.Itens[LI].CstIcms, -1,
              not DocumentoServico(LNFe.TipoDocumento),
              LTipoItem, LCodigoServico, LMunicipioIBGE,
              LAliquotaISS, LValorISS);
            if DocumentoServico(LNFe.TipoDocumento) then
              LClassificacao := 'SERVICO ' + LNFe.CodigoServico
            else
              LClassificacao := TImportacaoXmlMapService.ClassificacaoDoItem(
                LNFe.Itens[LI].Ncm, LNFe.Itens[LI].Cfop,
                LNFe.Itens[LI].CstIcms, '');
            LMapa.RegistrarItem(LNFe.ChaveAcesso, LNFe.TipoDocumento,
              LNFe.Provedor,
              LNFe.EmitenteCnpj, LNFe.Itens[LI].Descricao,
              LNFe.Itens[LI].Codigo, LClassificacao,
              LNFe.Itens[LI].Ncm, LNFe.Itens[LI].Cfop,
              LNFe.Itens[LI].CstIcms, '', LNFe.Itens[LI].Unidade,
              LNFe.Itens[LI].Quantidade, LNFe.Itens[LI].ValorUnitario,
              ANotaId, LItemId, LProdutoId, LSituacao);
            Inc(AItensIncluidos);
          end;

          { guarda o nome do XML para rastrear a origem da nota }
          LQuery.Close;
          LQuery.SQL.Text :=
            'UPDATE NOTA_ENTRADA SET XML_ARQUIVO = :ARQ ' +
            'WHERE ID = :ID AND STATUS = ''A''';
          LQuery.ParamByName('ARQ').AsString := ExtractFileName(ACaminhoXML);
          LQuery.ParamByName('ID').AsLargeInt := ANotaId;
          LConexao.IniciarTransacao;
          LQuery.ExecSQL;
          LConexao.Confirmar;

          RegistrarAuditoria('XML_FISCAL', 'IMPORTACAO_XML', ANotaId, '',
            'Arquivo=' + ExtractFileName(ACaminhoXML) +
            '; Tipo=' + LNFe.TipoDocumento +
            '; Provedor=' + LNFe.Provedor +
            '; Chave=' + LChaveAuditoria +
            '; Itens=' + IntToStr(AItensIncluidos) +
            '; SemProduto=' + IntToStr(AItensSemProduto));

          Result := True;
        except
          RemoverNotaParcial(ANotaId, LQuery, LConexao);
          ANotaId := 0;
          AItensIncluidos := 0;
          AItensSemProduto := 0;
          raise;
        end;
      finally
        LMapa.Free;
        LNota.Free;
      end;
    finally
      LQuery.Free;
    end;
  finally
    LNFe.Free;
  end;
end;

end.

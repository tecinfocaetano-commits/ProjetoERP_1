unit uAssistenteIAService;

{$mode objfpc}{$H+}

{ ERP 2026 - Assistente IA por tela (MVP local/simulado)
  - Sem dependencia externa/token: matching local por similaridade de tokens.
  - Consultas SOMENTE por whitelist (sem SQL vindo do usuario).
  - Registra historico em IA_INTERACAO para evolucao da base.
}

interface

uses
  Classes, SysUtils, SQLDB, StrUtils, Math, uConexao, uSessao, uAssistenteIALlm;

type
  TIAResposta = record
    InteracaoId: Int64;
    Intencao: string;
    Confianca: Double;
    Texto: string;
    Modo: string; // SIMULADO (local) ou LLM (classificado pelo provedor externo)
  end;

  TIAUIPref = record
    PosX: Integer;
    PosY: Integer;
    Visivel: Boolean;
    Encontrou: Boolean;
  end;

  TAssistenteIAService = class
  private
    FConexao: TConexao;
    function Normalizar(const ATexto: string): string;
    function Tokens(const ATexto: string): TStringList;
    function Similaridade(const A, B: string): Double;
    function ExtrairNumero(const ATexto: string; APadrao: Int64): Int64;
    function FormatarMoeda(AValor: Double): string;
    function ExecutarIntencao(const AIntencao: string; const APergunta: string): string;
    function RegistrarInteracao(const ATela, APergunta, AIntencao: string;
      AConfianca: Double; const AResposta: string): Int64;
  public
    constructor Create;
    function Responder(const ATela, APergunta: string): TIAResposta;
    procedure RegistrarFeedback(AInteracaoId: Int64; AUtil: Boolean);
    procedure SalvarPreferenciaUI(const ATela: string; APosX, APosY: Integer; AVisivel: Boolean);
    function CarregarPreferenciaUI(const ATela: string): TIAUIPref;
    procedure SalvarConhecimento(const ATela, AFraseExemplo, AIntencao, AChaveConsulta: string);
    function ListarIntencoes: string;
  end;

implementation

constructor TAssistenteIAService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
end;

function TAssistenteIAService.Normalizar(const ATexto: string): string;
var
  S: string;
  I: Integer;
begin
  S := LowerCase(Trim(ATexto));
  // remove acentos comuns PT-BR
  S := StringReplace(S, 'á', 'a', [rfReplaceAll]);
  S := StringReplace(S, 'à', 'a', [rfReplaceAll]);
  S := StringReplace(S, 'ã', 'a', [rfReplaceAll]);
  S := StringReplace(S, 'â', 'a', [rfReplaceAll]);
  S := StringReplace(S, 'é', 'e', [rfReplaceAll]);
  S := StringReplace(S, 'ê', 'e', [rfReplaceAll]);
  S := StringReplace(S, 'í', 'i', [rfReplaceAll]);
  S := StringReplace(S, 'ó', 'o', [rfReplaceAll]);
  S := StringReplace(S, 'ô', 'o', [rfReplaceAll]);
  S := StringReplace(S, 'õ', 'o', [rfReplaceAll]);
  S := StringReplace(S, 'ú', 'u', [rfReplaceAll]);
  S := StringReplace(S, 'ç', 'c', [rfReplaceAll]);
  for I := 1 to Length(S) do
    if not (S[I] in ['a'..'z','0'..'9',' ']) then
      S[I] := ' ';
  while Pos('  ', S) > 0 do
    S := StringReplace(S, '  ', ' ', [rfReplaceAll]);
  Result := Trim(S);
end;

function TAssistenteIAService.Tokens(const ATexto: string): TStringList;
var
  S: string;
  P: Integer;
  T: string;
begin
  Result := TStringList.Create;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
  S := Normalizar(ATexto) + ' ';
  while S <> '' do
  begin
    P := Pos(' ', S);
    if P <= 0 then Break;
    T := Trim(Copy(S, 1, P - 1));
    Delete(S, 1, P);
    if Length(T) >= 2 then
      Result.Add(T);
  end;
end;

function TAssistenteIAService.Similaridade(const A, B: string): Double;
var
  TA, TB: TStringList;
  I, Inter, Uniao: Integer;
begin
  Result := 0;
  TA := Tokens(A);
  TB := Tokens(B);
  try
    if (TA.Count = 0) or (TB.Count = 0) then Exit(0);
    Inter := 0;
    for I := 0 to TA.Count - 1 do
      if TB.IndexOf(TA[I]) >= 0 then
        Inc(Inter);
    Uniao := TA.Count + TB.Count - Inter;
    if Uniao > 0 then
      Result := Inter / Uniao;
    // bonus por contem a frase exemplo normalizada
    if (Length(Normalizar(B)) >= 4) and (Pos(Normalizar(B), Normalizar(A)) > 0) then
      Result := Max(Result, 0.90);
    if (Length(Normalizar(A)) >= 4) and (Pos(Normalizar(A), Normalizar(B)) > 0) then
      Result := Max(Result, 0.90);
  finally
    TA.Free;
    TB.Free;
  end;
end;

function TAssistenteIAService.ExtrairNumero(const ATexto: string; APadrao: Int64): Int64;
var
  S, Dig: string;
  I: Integer;
begin
  Result := APadrao;
  S := ATexto;
  Dig := '';
  for I := 1 to Length(S) do
  begin
    if S[I] in ['0'..'9'] then
      Dig := Dig + S[I]
    else if Dig <> '' then
      Break; // primeiro numero
  end;
  if Dig <> '' then
    Result := StrToInt64Def(Dig, APadrao);
end;

function TAssistenteIAService.FormatarMoeda(AValor: Double): string;
begin
  Result := 'R$ ' + FormatFloat('#,##0.00', AValor);
end;

function TAssistenteIAService.ExecutarIntencao(const AIntencao: string; const APergunta: string): string;
var
  Q: TSQLQuery;
  EmpresaId: Int64;
  MapaId: Int64;
  Total: Double;
  Qtde: Int64;
begin
  Result := '';
  EmpresaId := TSessao.GetInstance.EmpresaId;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;

    if AIntencao = 'VENDAS_HOJE' then
    begin
      Q.SQL.Text := 'SELECT COUNT(*) AS QTDE, COALESCE(SUM(TOTAL),0) AS TOTAL ' +
        'FROM PEDIDO_VENDA WHERE EMPRESA_ID = :EMP AND CAST(DATA_EMISSAO AS DATE) = CURRENT_DATE ' +
        'AND COALESCE(STATUS,''A'') <> ''C''';
      Q.ParamByName('EMP').AsLargeInt := EmpresaId;
      Q.Open;
      Qtde := Q.FieldByName('QTDE').AsLargeInt;
      Total := Q.FieldByName('TOTAL').AsFloat;
      Result := Format('Vendas de hoje: %d venda(s), total %s.', [Qtde, FormatarMoeda(Total)]);
      Exit;
    end;

    if AIntencao = 'FATURAMENTO_MES' then
    begin
      Q.SQL.Text := 'SELECT COUNT(*) AS QTDE, COALESCE(SUM(TOTAL),0) AS TOTAL ' +
        'FROM PEDIDO_VENDA WHERE EMPRESA_ID = :EMP ' +
        'AND EXTRACT(MONTH FROM DATA_EMISSAO)=EXTRACT(MONTH FROM CURRENT_DATE) ' +
        'AND EXTRACT(YEAR FROM DATA_EMISSAO)=EXTRACT(YEAR FROM CURRENT_DATE) ' +
        'AND COALESCE(STATUS,''A'') <> ''C''';
      Q.ParamByName('EMP').AsLargeInt := EmpresaId;
      Q.Open;
      Qtde := Q.FieldByName('QTDE').AsLargeInt;
      Total := Q.FieldByName('TOTAL').AsFloat;
      Result := Format('Faturamento do mes: %d venda(s), total %s.', [Qtde, FormatarMoeda(Total)]);
      Exit;
    end;

    if AIntencao = 'ORCAMENTOS_PENDENTES' then
    begin
      Q.SQL.Text := 'SELECT COUNT(*) AS QTDE, COALESCE(SUM(TOTAL),0) AS TOTAL ' +
        'FROM PEDIDO_VENDA WHERE EMPRESA_ID = :EMP AND STATUS = ''O''';
      Q.ParamByName('EMP').AsLargeInt := EmpresaId;
      Q.Open;
      Qtde := Q.FieldByName('QTDE').AsLargeInt;
      Total := Q.FieldByName('TOTAL').AsFloat;
      Result := Format('Orcamentos pendentes: %d, valor total %s. (Status O = orcamento)', [Qtde, FormatarMoeda(Total)]);
      Exit;
    end;

    if AIntencao = 'INADIMPLENTES' then
    begin
      Q.SQL.Text := 'SELECT COUNT(*) AS QTDE, COALESCE(SUM(VALOR - COALESCE(VALOR_PAGO,0)),0) AS TOTAL ' +
        'FROM FINANCEIRO WHERE EMPRESA_ID = :EMP AND TIPO = ''R'' ' +
        'AND DATA_VENCIMENTO < CURRENT_DATE AND COALESCE(STATUS,''A'') = ''A''';
      Q.ParamByName('EMP').AsLargeInt := EmpresaId;
      Q.Open;
      Qtde := Q.FieldByName('QTDE').AsLargeInt;
      Total := Q.FieldByName('TOTAL').AsFloat;
      Result := Format('Inadimplentes: %d titulo(s) vencido(s), saldo %s.', [Qtde, FormatarMoeda(Total)]);
      Exit;
    end;

    if AIntencao = 'ESTOQUE_BAIXO' then
    begin
      Q.SQL.Text := 'SELECT FIRST 10 p.DESCRICAO AS NOME, COALESCE(e.QUANTIDADE,0) AS QTD, COALESCE(p.ESTOQUE_MINIMO,0) AS MINIMO ' +
        'FROM PRODUTO p LEFT JOIN ESTOQUE e ON e.PRODUTO_ID = p.ID AND e.EMPRESA_ID = p.EMPRESA_ID ' +
        'WHERE p.EMPRESA_ID = :EMP AND COALESCE(p.ATIVO,''S'') = ''S'' ' +
        'AND COALESCE(p.ESTOQUE_MINIMO,0) > 0 ' +
        'AND COALESCE(e.QUANTIDADE,0) <= COALESCE(p.ESTOQUE_MINIMO,0) ' +
        'ORDER BY COALESCE(e.QUANTIDADE,0) ASC';
      Q.ParamByName('EMP').AsLargeInt := EmpresaId;
      Q.Open;
      if Q.EOF then
      begin
        Result := 'Nenhum produto com estoque baixo no momento.';
        Exit;
      end;
      Result := 'Produtos com estoque baixo:' + LineEnding;
      while not Q.EOF do
      begin
        Result := Result + Format('- %s (qtd %.2f / min %.2f)', [
          Trim(Q.FieldByName('NOME').AsString),
          Q.FieldByName('QTD').AsFloat,
          Q.FieldByName('MINIMO').AsFloat]) + LineEnding;
        Q.Next;
      end;
      Exit;
    end;

    if AIntencao = 'MAPA_PRODUTOS' then
    begin
      MapaId := ExtrairNumero(APergunta, 0);
      if MapaId <= 0 then
      begin
        Result := 'Informe o numero do mapa. Exemplo: "produtos do mapa 12".';
        Exit;
      end;
      Q.SQL.Text := 'SELECT p.DESCRICAO AS NOME, i.QUANTIDADE ' +
        'FROM MAPA_PRODUCAO_ITEM i ' +
        'JOIN MAPA_PRODUCAO m ON m.ID = i.MAPA_PRODUCAO_ID ' +
        'JOIN PRODUTO p ON p.ID = i.PRODUTO_ID AND p.EMPRESA_ID = m.EMPRESA_ID ' +
        'WHERE m.NUMERO = :MAPA AND m.EMPRESA_ID = :EMP ' +
        'ORDER BY p.DESCRICAO';
      Q.ParamByName('MAPA').AsLargeInt := MapaId;
      Q.ParamByName('EMP').AsLargeInt := EmpresaId;
      Q.Open;
      if Q.EOF then
      begin
        Result := Format('Nao encontrei itens para o mapa %d (ou mapa de outra empresa/inexistente).', [MapaId]);
        Exit;
      end;
      Result := Format('Produtos do mapa %d:', [MapaId]) + LineEnding;
      while not Q.EOF do
      begin
        Result := Result + Format('- %s (qtd %.2f)', [
          Trim(Q.FieldByName('NOME').AsString),
          Q.FieldByName('QUANTIDADE').AsFloat]) + LineEnding;
        Q.Next;
      end;
      Exit;
    end;

    if AIntencao = 'AJUDA' then
    begin
      Result := 'Posso responder (modo local/simulado, dados da sua empresa):' + LineEnding +
        '- "quanto vendi hoje"' + LineEnding +
        '- "faturamento do mes"' + LineEnding +
        '- "orcamentos pendentes"' + LineEnding +
        '- "inadimplentes"' + LineEnding +
        '- "estoque baixo"' + LineEnding +
        '- "produtos do mapa 12"' + LineEnding +
        'Vou aprendendo com as perguntas registradas na base IA_CONHECIMENTO.';
      Exit;
    end;

    Result := 'Nao entendi ainda. Tente: "vendas hoje", "faturamento do mes", "orcamentos pendentes", "estoque baixo" ou "produtos do mapa 12".';
  finally
    Q.Free;
  end;
end;

function TAssistenteIAService.RegistrarInteracao(const ATela, APergunta,
  AIntencao: string; AConfianca: Double; const AResposta: string): Int64;
var
  Q: TSQLQuery;
begin
  Result := 0;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'INSERT INTO IA_INTERACAO (EMPRESA_ID, USUARIO_ID, TELA, PERGUNTA, INTENCAO, CONFIANCA, RESPOSTA) ' +
      'VALUES (:EMP, :USU, :TELA, :PERG, :INTENCAO, :CONF, :RESP) ' +
      'RETURNING ID';
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.ParamByName('USU').AsLargeInt := TSessao.GetInstance.UsuarioId;
    Q.ParamByName('TELA').AsString := Copy(ATela, 1, 100);
    Q.ParamByName('PERG').AsString := Copy(APergunta, 1, 4000);
    Q.ParamByName('INTENCAO').AsString := Copy(AIntencao, 1, 100);
    Q.ParamByName('CONF').AsFloat := AConfianca;
    Q.ParamByName('RESP').AsString := Copy(AResposta, 1, 4000);
    try
      Q.Open;
      if not Q.EOF then
        Result := Q.Fields[0].AsLargeInt;
    except
      // fallback se RETURNING nao funcionar no provider: insere sem retorno
      Q.Close;
      Q.SQL.Text := 'INSERT INTO IA_INTERACAO (EMPRESA_ID, USUARIO_ID, TELA, PERGUNTA, INTENCAO, CONFIANCA, RESPOSTA) ' +
        'VALUES (:EMP, :USU, :TELA, :PERG, :INTENCAO, :CONF, :RESP)';
      Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      Q.ParamByName('USU').AsLargeInt := TSessao.GetInstance.UsuarioId;
      Q.ParamByName('TELA').AsString := Copy(ATela, 1, 100);
      Q.ParamByName('PERG').AsString := Copy(APergunta, 1, 4000);
      Q.ParamByName('INTENCAO').AsString := Copy(AIntencao, 1, 100);
      Q.ParamByName('CONF').AsFloat := AConfianca;
      Q.ParamByName('RESP').AsString := Copy(AResposta, 1, 4000);
      Q.ExecSQL;
    end;
    FConexao.Transaction.CommitRetaining;
  except
    // log de IA nao pode quebrar a resposta ao usuario
    try FConexao.Transaction.RollbackRetaining; except end;
    Result := 0;
  end;
  Q.Free;
end;

procedure TAssistenteIAService.RegistrarFeedback(AInteracaoId: Int64; AUtil: Boolean);
var
  Q: TSQLQuery;
  V: string;
begin
  if AInteracaoId <= 0 then Exit;
  if AUtil then V := 'S' else V := 'N';
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'UPDATE IA_INTERACAO SET UTIL = :UTIL WHERE ID = :ID AND EMPRESA_ID = :EMP';
    Q.ParamByName('UTIL').AsString := V;
    Q.ParamByName('ID').AsLargeInt := AInteracaoId;
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.ExecSQL;
    FConexao.Transaction.CommitRetaining;
  finally
    Q.Free;
  end;
end;

procedure TAssistenteIAService.SalvarPreferenciaUI(const ATela: string; APosX, APosY: Integer; AVisivel: Boolean);
var
  Q: TSQLQuery;
  Emp, Usu: Int64;
  Tela, Vis: string;
begin
  Emp := TSessao.GetInstance.EmpresaId;
  Usu := TSessao.GetInstance.UsuarioId;
  Tela := UpperCase(Trim(ATela));
  if AVisivel then Vis := 'S' else Vis := 'N';
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'UPDATE OR INSERT INTO IA_UI_PREF (EMPRESA_ID, USUARIO_ID, TELA, POS_X, POS_Y, VISIVEL, DT_ATUALIZACAO) ' +
      'VALUES (:EMP, :USU, :TELA, :X, :Y, :VIS, CURRENT_TIMESTAMP) ' +
      'MATCHING (EMPRESA_ID, USUARIO_ID, TELA)';
    Q.ParamByName('EMP').AsLargeInt := Emp;
    Q.ParamByName('USU').AsLargeInt := Usu;
    Q.ParamByName('TELA').AsString := Copy(Tela, 1, 100);
    Q.ParamByName('X').AsInteger := APosX;
    Q.ParamByName('Y').AsInteger := APosY;
    Q.ParamByName('VIS').AsString := Vis;
    Q.ExecSQL;
    FConexao.Transaction.CommitRetaining;
  finally
    Q.Free;
  end;
end;

function TAssistenteIAService.CarregarPreferenciaUI(const ATela: string): TIAUIPref;
var
  Q: TSQLQuery;
begin
  Result.PosX := 0;
  Result.PosY := 0;
  Result.Visivel := True;
  Result.Encontrou := False;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'SELECT POS_X, POS_Y, VISIVEL FROM IA_UI_PREF WHERE EMPRESA_ID=:EMP AND USUARIO_ID=:USU AND TELA=:TELA';
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.ParamByName('USU').AsLargeInt := TSessao.GetInstance.UsuarioId;
    Q.ParamByName('TELA').AsString := Copy(UpperCase(Trim(ATela)), 1, 100);
    Q.Open;
    if not Q.EOF then
    begin
      Result.PosX := Q.FieldByName('POS_X').AsInteger;
      Result.PosY := Q.FieldByName('POS_Y').AsInteger;
      Result.Visivel := Trim(Q.FieldByName('VISIVEL').AsString) <> 'N';
      Result.Encontrou := True;
    end;
  finally
    Q.Free;
  end;
end;

procedure TAssistenteIAService.SalvarConhecimento(const ATela, AFraseExemplo,
  AIntencao, AChaveConsulta: string);
var
  Q: TSQLQuery;
begin
  if (Trim(AFraseExemplo) = '') or (Trim(AChaveConsulta) = '') then
    Exit;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'INSERT INTO IA_CONHECIMENTO (EMPRESA_ID, TELA, FRASE_EXEMPLO, INTENCAO, CHAVE_CONSULTA, PRIORIDADE, ATIVO) ' +
      'VALUES (:EMP, :TELA, :FRASE, :INTENCAO, :CHAVE, 5, ''S'')';
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.ParamByName('TELA').AsString := Copy(UpperCase(Trim(ATela)), 1, 100);
    Q.ParamByName('FRASE').AsString := Copy(Trim(AFraseExemplo), 1, 2000);
    Q.ParamByName('INTENCAO').AsString := Copy(UpperCase(Trim(AIntencao)), 1, 100);
    Q.ParamByName('CHAVE').AsString := Copy(UpperCase(Trim(AChaveConsulta)), 1, 100);
    Q.ExecSQL;
    FConexao.Transaction.CommitRetaining;
  finally
    Q.Free;
  end;
end;

function TAssistenteIAService.ListarIntencoes: string;
begin
  Result := 'Intencoes suportadas (whitelist): VENDAS_HOJE, FATURAMENTO_MES, ORCAMENTOS_PENDENTES, INADIMPLENTES, ESTOQUE_BAIXO, MAPA_PRODUTOS, AJUDA';
end;

function TAssistenteIAService.Responder(const ATela, APergunta: string): TIAResposta;
var
  Q: TSQLQuery;
  MelhorIntencao, MelhorChave, Frase: string;
  MelhorScore, Score: Double;
  EmpresaId: Int64;
  Tela: string;
  P, FraseNova, ChaveNova, IntencaoNova: string;
  PPos: Integer;
  LConfigLLM: TIALLMConfig;
  LClassLLM: TIALLMClassificacao;
  LUsouLLM: Boolean;
begin
  Result.InteracaoId := 0;
  Result.Intencao := 'DESCONHECIDA';
  Result.Confianca := 0;
  Result.Texto := '';
  Result.Modo := IA_MODO_SIMULADO;
  MelhorIntencao := 'AJUDA';
  MelhorChave := 'AJUDA';
  MelhorScore := 0;
  EmpresaId := TSessao.GetInstance.EmpresaId;
  Tela := UpperCase(Trim(ATela));

  // Comando de ensino (evolucao da base, modo local): 
  // "ensinar: frase = INTENCAO" ou "aprender: frase = INTENCAO"
  P := Trim(APergunta);
  if (Pos('ensinar', LowerCase(Normalizar(P))) = 1) or (Pos('aprender', LowerCase(Normalizar(P))) = 1) then
  begin
    FraseNova := P;
    // remove prefixo
    PPos := Pos(':', FraseNova);
    if PPos > 0 then Delete(FraseNova, 1, PPos) else
    begin
      PPos := Pos(' ', FraseNova);
      if PPos > 0 then Delete(FraseNova, 1, PPos) else FraseNova := '';
    end;
    FraseNova := Trim(FraseNova);
    ChaveNova := '';
    PPos := Pos('=>', FraseNova);
    if PPos > 0 then
    begin
      ChaveNova := Trim(Copy(FraseNova, PPos + 2, MaxInt));
      FraseNova := Trim(Copy(FraseNova, 1, PPos - 1));
    end
    else
    begin
      PPos := Pos('=', FraseNova);
      if PPos > 0 then
      begin
        ChaveNova := Trim(Copy(FraseNova, PPos + 1, MaxInt));
        FraseNova := Trim(Copy(FraseNova, 1, PPos - 1));
      end;
    end;
    if (FraseNova <> '') and (ChaveNova <> '') then
    begin
      IntencaoNova := UpperCase(ChaveNova);
      SalvarConhecimento(Tela, FraseNova, IntencaoNova, UpperCase(ChaveNova));
      Result.Intencao := 'ENSINAR';
      Result.Confianca := 1;
      Result.Texto := 'Aprendido para a tela ' + Tela + ': "' + FraseNova + '" -> ' + UpperCase(ChaveNova) + LineEnding +
        'A base IA_CONHECIMENTO foi atualizada (modo local).';
      Result.InteracaoId := RegistrarInteracao(Tela, APergunta, Result.Intencao, Result.Confianca, Result.Texto);
      Exit;
    end;
    Result.Intencao := 'AJUDA_ENSINAR';
    Result.Confianca := 1;
    Result.Texto := 'Para ensinar, use: ensinar: frase exemplo = INTENCAO' + LineEnding +
      'Ex.: ensinar: quantos orcamentos abertos = ORCAMENTOS_PENDENTES' + LineEnding +
      ListarIntencoes;
    Result.InteracaoId := RegistrarInteracao(Tela, APergunta, Result.Intencao, Result.Confianca, Result.Texto);
    Exit;
  end;

  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'SELECT TELA, FRASE_EXEMPLO, INTENCAO, CHAVE_CONSULTA, PRIORIDADE ' +
      'FROM IA_CONHECIMENTO WHERE ATIVO = ''S'' ' +
      'AND (EMPRESA_ID = :EMP OR EMPRESA_ID IS NULL) ' +
      'AND (UPPER(TELA) = :TELA OR UPPER(TELA) = ''*'' OR UPPER(TELA) = ''COPILOTO'') ' +
      'ORDER BY PRIORIDADE DESC, ID';
    Q.ParamByName('EMP').AsLargeInt := EmpresaId;
    Q.ParamByName('TELA').AsString := Tela;
    Q.Open;
    while not Q.EOF do
    begin
      Frase := Q.FieldByName('FRASE_EXEMPLO').AsString;
      Score := Similaridade(APergunta, Frase);
      // pequeno bonus por mesma tela
      if UpperCase(Trim(Q.FieldByName('TELA').AsString)) = Tela then
        Score := Score + 0.02;
      if Score > MelhorScore then
      begin
        MelhorScore := Score;
        MelhorIntencao := Trim(Q.FieldByName('INTENCAO').AsString);
        MelhorChave := Trim(Q.FieldByName('CHAVE_CONSULTA').AsString);
      end;
      Q.Next;
    end;
  finally
    Q.Free;
  end;

  LUsouLLM := False;
  LConfigLLM := CarregarConfigLLM;
  if LLMAtivo(LConfigLLM) then
  begin
    LClassLLM := ClassificarPerguntaLLM(LConfigLLM, APergunta);
    if LClassLLM.UsouLLM then
    begin
      LUsouLLM := True;
      MelhorIntencao := LClassLLM.Intencao;
      MelhorChave := LClassLLM.Intencao;
      MelhorScore := LClassLLM.Confianca;
    end;
  end;

  if (not LUsouLLM) and (MelhorScore < 0.12) then
  begin
    MelhorIntencao := 'AJUDA';
    MelhorChave := 'AJUDA';
    MelhorScore := 0;
  end;

  Result.Intencao := MelhorIntencao;
  Result.Confianca := MelhorScore;
  Result.Texto := ExecutarIntencao(MelhorChave, APergunta);
  if LUsouLLM then
    Result.Modo := IA_MODO_LLM;
  Result.InteracaoId := RegistrarInteracao(Tela, APergunta, Result.Intencao, Result.Confianca, Result.Texto);
end;

end.

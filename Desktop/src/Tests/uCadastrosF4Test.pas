unit uCadastrosF4Test;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Testes dos cadastros da F4
  ------------------------------------------------------------
  Cobre os Services novos:
    - TEmpresaService: CRUD, validações, CNPJ/razão única,
      bloqueio de exclusão (sessão e vínculos);
    - TGrupoService: CRUD, nome único, exclusão bloqueada;
    - TUnidadeService: CRUD, limites, sigla única, exclusão
      bloqueada;
    - TCondicaoPagamentoService: CRUD, parcelas/dias, sincronia
      STATUS/ATIVO, exclusão bloqueada;
    - TFormaPagamentoService: CRUD, TIPO/TEF, sincronia
      STATUS/ATIVO, exclusão bloqueada;
    - catálogo de permissões com as 5 telas novas.

  Padrão da suíte: sufixo de timestamp, limpeza explícita no
  finally e nenhum mock de banco. A auditoria (LOG_SISTEMA) é
  conferida e apagada ao final.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uAssert, uConexao, uSessao, uPermissao,
  uEmpresa, uGrupo, uUnidade, uCondicaoPagamento, uFormaPagamento,
  uEmpresaService, uGrupoService, uUnidadeService,
  uCondicaoPagamentoService, uFormaPagamentoService;

type
  { TCadastrosF4Test }
  TCadastrosF4Test = class
  public
    class procedure RunAllTests(ASuite: TTestSuite);
  end;

implementation

{ TCadastrosF4Test }

class procedure TCadastrosF4Test.RunAllTests(ASuite: TTestSuite);
var
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LEmpresaService: TEmpresaService;
  LGrupoService: TGrupoService;
  LUnidadeService: TUnidadeService;
  LCondicaoService: TCondicaoPagamentoService;
  LFormaService: TFormaPagamentoService;
  LSufixo: string;
  LTopoLog: Int64;

  procedure ExecutarSQL(const ASQL: string; const ANome: string;
    const AValor: string);
  begin
    LQuery.Close;
    LQuery.SQL.Text := ASQL;
    if ANome <> '' then
      LQuery.ParamByName(ANome).AsString := AValor;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  function ContarPorId(const ATabela: string; AId: Int64): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text := 'SELECT COUNT(*) FROM ' + ATabela + ' WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function ContarPorCampo(const ATabela, ACampo, AValor: string): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text := 'SELECT COUNT(*) FROM ' + ATabela +
      ' WHERE ' + ACampo + ' = :V';
    LQuery.ParamByName('V').AsString := AValor;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function ContarLog(const ATabela: string; ARegistroId: Int64;
    const AOperacao: string): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM LOG_SISTEMA WHERE TABELA = :T AND ' +
      'REGISTRO_ID = :R AND OPERACAO = :O AND ID > :TOPO';
    LQuery.ParamByName('T').AsString := ATabela;
    LQuery.ParamByName('R').AsLargeInt := ARegistroId;
    LQuery.ParamByName('O').AsString := AOperacao;
    LQuery.ParamByName('TOPO').AsLargeInt := LTopoLog;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function FormatarCNPJ(const ADigitos: string): string;
  begin
    Result := Copy(ADigitos, 1, 2) + '.' + Copy(ADigitos, 3, 3) + '.' +
      Copy(ADigitos, 6, 3) + '/' + Copy(ADigitos, 9, 4) + '-' +
      Copy(ADigitos, 13, 2);
  end;

  procedure TestCatalogoTemTelasF4;
  const
    CLASSES: array[0..4] of string = (
      'TfrmEmpresa', 'TfrmGrupo', 'TfrmUnidade',
      'TfrmCondicaoPagamento', 'TfrmFormaPagamento');
    TELAS: array[0..4] of string = (
      'EMPRESAS', 'GRUPOS', 'UNIDADES',
      'CONDICOES_PAGAMENTO', 'FORMAS_PAGAMENTO');
  var
    I: Integer;
    LModulo, LTela: string;
  begin
    try
      AssertTrue(QuantidadeTelasPermissao >= 40,
        'o catálogo deve ter as 40 telas (35 + 5 da F4)');
      for I := Low(CLASSES) to High(CLASSES) do
      begin
        AssertTrue(PermissaoDaTela(CLASSES[I], LModulo, LTela),
          'tela F4 fora do catálogo: ' + CLASSES[I]);
        AssertEquals(MODULO_CADASTROS, LModulo,
          'módulo de ' + CLASSES[I]);
        AssertEquals(TELAS[I], LTela, 'tela de ' + CLASSES[I]);
      end;
      ASuite.AddResult('TestCatalogoTemTelasF4', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestCatalogoTemTelasF4', False, E.Message);
    end;
  end;

  procedure TestEmpresaCicloCompleto;
  var
    LEmpresa, LLido: TEmpresa;
    LLista: TSQLQuery;
    LId: Int64;
    LNome, LCnpj: string;
    LAchou: Boolean;
  begin
    LEmpresa := TEmpresa.Create;
    LId := 0;
    LNome := 'EMPRESA TESTE ' + LSufixo;
    LCnpj := FormatarCNPJ(Copy(LSufixo, 1, 14));
    try
      try
        LEmpresa.RazaoSocial := LNome;
        LEmpresa.NomeFantasia := 'FANTASIA TESTE ' + LSufixo;
        LEmpresa.CNPJ := LCnpj;
        LEmpresa.IE := '123';
        LEmpresa.IM := '456';
        LEmpresa.Endereco := 'Rua Teste';
        LEmpresa.Numero := '10';
        LEmpresa.Complemento := 'Sala 1';
        LEmpresa.Bairro := 'Centro';
        LEmpresa.Cidade := 'São Paulo';
        LEmpresa.UF := 'sp';
        LEmpresa.CEP := '01000-000';
        LEmpresa.Telefone := '11999999999';
        LEmpresa.Email := 'teste@empresa.com';
        LEmpresa.Logo := 'logo.png';
        LEmpresa.RegimeTributario := 1;
        LEmpresa.CRT := 1;
        LId := LEmpresaService.Inserir(LEmpresa);
        AssertTrue(LId > 0, 'o INSERT da empresa deve devolver o ID');
        AssertEquals('1', IntToStr(ContarPorId('EMPRESA', LId)),
          'a empresa deve existir no banco');

        LLido := LEmpresaService.BuscarPorId(LId);
        try
          AssertNotNull(LLido, 'BuscarPorId deve achar a empresa');
          AssertEquals(LNome, LLido.RazaoSocial, 'razão social gravada');
          AssertEquals(LCnpj, LLido.CNPJ, 'CNPJ gravado');
          AssertEquals('SP', LLido.UF, 'UF deve ser normalizada');
          AssertEquals('1', IntToStr(LLido.RegimeTributario),
            'regime tributário padrão');
          AssertEquals('A', LLido.Ativo, 'situação padrão');
        finally
          LLido.Free;
        end;

        LEmpresa.Id := LId;
        LEmpresa.NomeFantasia := 'FANTASIA ATUALIZADA ' + LSufixo;
        LEmpresa.Ativo := 'I';
        LEmpresa.RegimeTributario := 3;
        LEmpresa.CRT := 2;
        AssertTrue(LEmpresaService.Atualizar(LEmpresa),
          'Atualizar deve retornar True');
        LLido := LEmpresaService.BuscarPorId(LId);
        try
          AssertEquals('FANTASIA ATUALIZADA ' + LSufixo,
            LLido.NomeFantasia, 'nome fantasia atualizado');
          AssertEquals('I', LLido.Ativo, 'situação atualizada');
          AssertEquals('3', IntToStr(LLido.RegimeTributario),
            'regime tributário atualizado');
          AssertEquals('2', IntToStr(LLido.CRT), 'CRT atualizado');
        finally
          LLido.Free;
        end;

        LLista := LEmpresaService.BuscarTodos(LSufixo);
        try
          LAchou := False;
          LLista.First;
          while not LLista.EOF do
          begin
            if LLista.FieldByName('ID').AsLargeInt = LId then
              LAchou := True;
            LLista.Next;
          end;
          AssertTrue(LAchou, 'BuscarTodos deve listar a empresa');
        finally
          LLista.Close;
        end;

        AssertTrue(LEmpresaService.Excluir(LId), 'Excluir deve retornar True');
        AssertNil(LEmpresaService.BuscarPorId(LId),
          'a empresa excluída não deve ser encontrada');
        AssertEquals('1', IntToStr(ContarLog('EMPRESA', LId, 'I')),
          'auditoria INSERT da empresa');
        AssertEquals('1', IntToStr(ContarLog('EMPRESA', LId, 'U')),
          'auditoria UPDATE da empresa');
        AssertEquals('1', IntToStr(ContarLog('EMPRESA', LId, 'D')),
          'auditoria DELETE da empresa');
        LId := 0;
        ASuite.AddResult('TestEmpresaCicloCompleto', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestEmpresaCicloCompleto', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM EMPRESA WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LEmpresa.Free;
    end;
  end;

  procedure TestEmpresaValidacoes;
  var
    LEmpresa, LOutra: TEmpresa;
    LId: Int64;
    LDeu: Boolean;
    LNomeFantasia, LDigitos: string;
  begin
    LEmpresa := TEmpresa.Create;
    LOutra := TEmpresa.Create;
    LId := 0;
    LDigitos := Copy(LSufixo, 1, 14);
    LNomeFantasia := 'FANTASIA VALIDACAO ' + LSufixo;
    try
      try
        { razão social obrigatória }
        LEmpresa.RazaoSocial := '';
        LEmpresa.NomeFantasia := LNomeFantasia;
        LEmpresa.CNPJ := FormatarCNPJ(LDigitos);
        LDeu := False;
        try
          LEmpresaService.Inserir(LEmpresa);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'empresa sem razão social deve ser recusada');
        AssertEquals('0', IntToStr(ContarPorCampo('EMPRESA',
          'NOME_FANTASIA', LNomeFantasia)), 'nada deve ser gravado');

        { nome fantasia obrigatório }
        LEmpresa.RazaoSocial := 'EMPRESA VALIDACAO ' + LSufixo;
        LEmpresa.NomeFantasia := '';
        LDeu := False;
        try
          LEmpresaService.Inserir(LEmpresa);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'empresa sem nome fantasia deve ser recusada');

        { UF com 1 caractere }
        LEmpresa.NomeFantasia := LNomeFantasia;
        LEmpresa.UF := 'S';
        LDeu := False;
        try
          LEmpresaService.Inserir(LEmpresa);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'UF fora de 2 letras deve ser recusada');
        AssertEquals('0', IntToStr(ContarPorCampo('EMPRESA',
          'RAZAO_SOCIAL', 'EMPRESA VALIDACAO ' + LSufixo)),
          'nada deve ser gravado com UF inválida');

        { regime tributário e CRT fora da faixa }
        LEmpresa.UF := 'SP';
        LEmpresa.RegimeTributario := 9;
        LDeu := False;
        try
          LEmpresaService.Inserir(LEmpresa);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'regime tributário inválido deve ser recusado');
        LEmpresa.RegimeTributario := 1;
        LEmpresa.CRT := 0;
        LDeu := False;
        try
          LEmpresaService.Inserir(LEmpresa);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'CRT inválido deve ser recusado');

        { cria a empresa base }
        LEmpresa.CRT := 1;
        LId := LEmpresaService.Inserir(LEmpresa);
        AssertTrue(LId > 0, 'empresa válida deve ser gravada');

        { razão social duplicada (sem diferenciar maiúsculas) }
        LOutra.RazaoSocial := LowerCase(LEmpresa.RazaoSocial);
        LOutra.NomeFantasia := 'OUTRA FANTASIA ' + LSufixo;
        LOutra.CNPJ := FormatarCNPJ('98' + Copy(LSufixo, 3, 12));
        LDeu := False;
        try
          LEmpresaService.Inserir(LOutra);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'razão social duplicada deve ser recusada');

        { CNPJ duplicado com formatação diferente }
        LOutra.RazaoSocial := 'OUTRA EMPRESA ' + LSufixo;
        LOutra.CNPJ := LDigitos;
        LDeu := False;
        try
          LEmpresaService.Inserir(LOutra);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'CNPJ duplicado deve ser recusado');
        AssertEquals('0', IntToStr(ContarPorCampo('EMPRESA',
          'RAZAO_SOCIAL', 'OUTRA EMPRESA ' + LSufixo)),
          'nada deve ser gravado em duplicidade');

        ExecutarSQL('DELETE FROM EMPRESA WHERE ID = :ID', 'ID', IntToStr(LId));
        LId := 0;
        ASuite.AddResult('TestEmpresaValidacoes', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestEmpresaValidacoes', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM EMPRESA WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LEmpresa.Free;
      LOutra.Free;
    end;
  end;

  procedure TestEmpresaExclusaoBloqueada;
  var
    LIdSessao: Int64;
    LDeu: Boolean;
  begin
    try
      LIdSessao := TSessao.GetInstance.EmpresaId;
      LDeu := False;
      try
        LEmpresaService.Excluir(LIdSessao);
      except
        on E: Exception do
          LDeu := True;
      end;
      AssertTrue(LDeu, 'a empresa da sessão não pode ser excluída');
      AssertEquals('1', IntToStr(ContarPorId('EMPRESA', LIdSessao)),
        'a empresa da sessão deve continuar no banco');
      ASuite.AddResult('TestEmpresaExclusaoBloqueada', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestEmpresaExclusaoBloqueada', False, E.Message);
    end;
  end;

  procedure TestGrupoCicloCompleto;
  var
    LGrupo, LLido: TGrupo;
    LLista: TSQLQuery;
    LId: Int64;
    LNome: string;
    LAchou: Boolean;
  begin
    LGrupo := TGrupo.Create;
    LId := 0;
    LNome := 'GRUPO TESTE ' + LSufixo;
    try
      try
        LGrupo.Nome := LNome;
        LGrupo.Descricao := 'Grupo criado pelo teste';
        LGrupo.Ativo := 'A';
        LId := LGrupoService.Inserir(LGrupo);
        AssertTrue(LId > 0, 'o INSERT do grupo deve devolver o ID');

        LLido := LGrupoService.BuscarPorId(LId);
        try
          AssertNotNull(LLido, 'BuscarPorId deve achar o grupo');
          AssertEquals(LNome, LLido.Nome, 'nome gravado');
          AssertEquals('Grupo criado pelo teste', LLido.Descricao,
            'descrição gravada');
          AssertEquals('A', LLido.Ativo, 'situação gravada');
        finally
          LLido.Free;
        end;

        LGrupo.Id := LId;
        LGrupo.Nome := LNome + ' II';
        LGrupo.Ativo := 'I';
        AssertTrue(LGrupoService.Atualizar(LGrupo),
          'Atualizar deve retornar True');
        LLido := LGrupoService.BuscarPorId(LId);
        try
          AssertEquals(LNome + ' II', LLido.Nome, 'nome atualizado');
          AssertEquals('I', LLido.Ativo, 'situação atualizada');
        finally
          LLido.Free;
        end;

        LLista := LGrupoService.BuscarTodos(LSufixo);
        try
          LAchou := False;
          LLista.First;
          while not LLista.EOF do
          begin
            if LLista.FieldByName('ID').AsLargeInt = LId then
              LAchou := True;
            LLista.Next;
          end;
          AssertTrue(LAchou, 'BuscarTodos deve listar o grupo');
        finally
          LLista.Close;
        end;

        AssertTrue(LGrupoService.Excluir(LId), 'Excluir deve retornar True');
        AssertNil(LGrupoService.BuscarPorId(LId),
          'o grupo excluído não deve ser encontrado');
        AssertEquals('1', IntToStr(ContarLog('GRUPO', LId, 'I')),
          'auditoria INSERT do grupo');
        AssertEquals('1', IntToStr(ContarLog('GRUPO', LId, 'U')),
          'auditoria UPDATE do grupo');
        AssertEquals('1', IntToStr(ContarLog('GRUPO', LId, 'D')),
          'auditoria DELETE do grupo');
        LId := 0;
        ASuite.AddResult('TestGrupoCicloCompleto', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestGrupoCicloCompleto', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM GRUPO WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LGrupo.Free;
    end;
  end;

  procedure TestGrupoNomeDuplicado;
  var
    LGrupo, LOutro: TGrupo;
    LId: Int64;
    LDeu: Boolean;
  begin
    LGrupo := TGrupo.Create;
    LOutro := TGrupo.Create;
    LId := 0;
    try
      try
        LGrupo.Nome := 'GRUPO UNICO ' + LSufixo;
        LId := LGrupoService.Inserir(LGrupo);
        AssertTrue(LId > 0, 'grupo base deve ser gravado');

        LOutro.Nome := UpperCase(LGrupo.Nome);
        LDeu := False;
        try
          LGrupoService.Inserir(LOutro);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'nome de grupo duplicado deve ser recusado');
        AssertEquals('1', IntToStr(ContarPorCampo('GRUPO', 'NOME',
          LGrupo.Nome)), 'não pode gravar duplicado');

        LOutro.Nome := '';
        LDeu := False;
        try
          LGrupoService.Inserir(LOutro);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'grupo sem nome deve ser recusado');

        ExecutarSQL('DELETE FROM GRUPO WHERE ID = :ID', 'ID', IntToStr(LId));
        LId := 0;
        ASuite.AddResult('TestGrupoNomeDuplicado', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestGrupoNomeDuplicado', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM GRUPO WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LGrupo.Free;
      LOutro.Free;
    end;
  end;

  procedure TestGrupoExclusaoBloqueada;
  var
    LGrupo: TGrupo;
    LId: Int64;
    LDeu: Boolean;
  begin
    LGrupo := TGrupo.Create;
    LId := 0;
    try
      try
        LDeu := False;
        try
          LGrupoService.Excluir(1);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'grupo com permissões/usuários não pode ser excluído');
        AssertEquals('1', IntToStr(ContarPorId('GRUPO', 1)),
          'o grupo 1 deve continuar no banco');

        LGrupo.Nome := 'GRUPO VINCULO ' + LSufixo;
        LId := LGrupoService.Inserir(LGrupo);
        ExecutarSQL(
          'INSERT INTO PERMISSAO (GRUPO_ID, MODULO, TELA, PODE_VISUALIZAR, ' +
          'PODE_INSERIR, PODE_EDITAR, PODE_EXCLUIR, PODE_IMPRIMIR) ' +
          'VALUES (:G, ''TESTE_F4'', ''VINCULO'', ''N'', ''N'', ''N'', ''N'', ''N'')',
          'G', IntToStr(LId));
        LDeu := False;
        try
          LGrupoService.Excluir(LId);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'grupo com permissão vinculada não pode ser excluído');
        ExecutarSQL('DELETE FROM PERMISSAO WHERE GRUPO_ID = :G ' +
          'AND MODULO = ''TESTE_F4''', 'G', IntToStr(LId));
        AssertTrue(LGrupoService.Excluir(LId),
          'sem vínculo o grupo deve ser excluído');
        LId := 0;
        ASuite.AddResult('TestGrupoExclusaoBloqueada', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestGrupoExclusaoBloqueada', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM PERMISSAO WHERE GRUPO_ID = :G ' +
            'AND MODULO = ''TESTE_F4''', 'G', IntToStr(LId));
          ExecutarSQL('DELETE FROM GRUPO WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LGrupo.Free;
    end;
  end;

  procedure TestUnidadeCicloCompleto;
  var
    LUnidade, LLido: TUnidade;
    LLista: TSQLQuery;
    LId: Int64;
    LNome, LSigla: string;
    LAchou: Boolean;
  begin
    LUnidade := TUnidade.Create;
    LId := 0;
    LNome := 'UNIDADE TESTE ' + LSufixo;
    LSigla := 'U' + Copy(LSufixo, 1, 5);
    try
      try
        LUnidade.Nome := LNome;
        LUnidade.Sigla := LowerCase(LSigla);
        LUnidade.Abreviatura := 'ut';
        LUnidade.Descricao := 'Unidade criada pelo teste';
        LUnidade.Ativo := 'A';
        LId := LUnidadeService.Inserir(LUnidade);
        AssertTrue(LId > 0, 'o INSERT da unidade deve devolver o ID');

        LLido := LUnidadeService.BuscarPorId(LId);
        try
          AssertNotNull(LLido, 'BuscarPorId deve achar a unidade');
          AssertEquals(LNome, LLido.Nome, 'nome gravado');
          AssertEquals(LSigla, LLido.Sigla, 'sigla normalizada');
          AssertEquals('UT', LLido.Abreviatura, 'abreviatura normalizada');
          AssertEquals('A', LLido.Ativo, 'situação gravada');
        finally
          LLido.Free;
        end;

        LUnidade.Id := LId;
        LUnidade.Nome := LNome + ' II';
        LUnidade.Abreviatura := 'UT2';
        LUnidade.Ativo := 'I';
        AssertTrue(LUnidadeService.Atualizar(LUnidade),
          'Atualizar deve retornar True');
        LLido := LUnidadeService.BuscarPorId(LId);
        try
          AssertEquals(LNome + ' II', LLido.Nome, 'nome atualizado');
          AssertEquals('UT2', LLido.Abreviatura, 'abreviatura atualizada');
          AssertEquals('I', LLido.Ativo, 'situação atualizada');
        finally
          LLido.Free;
        end;

        LLista := LUnidadeService.BuscarTodos(LSufixo);
        try
          LAchou := False;
          LLista.First;
          while not LLista.EOF do
          begin
            if LLista.FieldByName('ID').AsLargeInt = LId then
              LAchou := True;
            LLista.Next;
          end;
          AssertTrue(LAchou, 'BuscarTodos deve listar a unidade');
        finally
          LLista.Close;
        end;

        LLista := LUnidadeService.BuscarTodos(StringOfChar('X', 60));
        try
          LLista.First;
          AssertTrue(LLista.EOF,
            'BuscarTodos com filtro longo não deve falhar por truncamento');
        finally
          LLista.Close;
        end;

        AssertTrue(LUnidadeService.Excluir(LId),
          'Excluir deve retornar True');
        AssertNil(LUnidadeService.BuscarPorId(LId),
          'a unidade excluída não deve ser encontrada');
        AssertEquals('1', IntToStr(ContarLog('UNIDADE', LId, 'I')),
          'auditoria INSERT da unidade');
        AssertEquals('1', IntToStr(ContarLog('UNIDADE', LId, 'U')),
          'auditoria UPDATE da unidade');
        AssertEquals('1', IntToStr(ContarLog('UNIDADE', LId, 'D')),
          'auditoria DELETE da unidade');
        LId := 0;
        ASuite.AddResult('TestUnidadeCicloCompleto', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestUnidadeCicloCompleto', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM UNIDADE WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LUnidade.Free;
    end;
  end;

  procedure TestUnidadeValidacoes;
  var
    LUnidade, LOutra: TUnidade;
    LId: Int64;
    LDeu: Boolean;
    LSigla, LNome: string;
  begin
    LUnidade := TUnidade.Create;
    LOutra := TUnidade.Create;
    LId := 0;
    LNome := 'UNIDADE VALIDACAO ' + LSufixo;
    LSigla := 'V' + Copy(LSufixo, 1, 5);
    try
      try
        LUnidade.Nome := LNome;
        LUnidade.Sigla := 'SIGLA7X';
        LDeu := False;
        try
          LUnidadeService.Inserir(LUnidade);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'sigla com mais de 6 caracteres deve ser recusada');

        LUnidade.Sigla := LSigla;
        LUnidade.Abreviatura := 'ABREVIATURA';
        LDeu := False;
        try
          LUnidadeService.Inserir(LUnidade);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'abreviatura com mais de 10 caracteres deve ser recusada');

        LUnidade.Abreviatura := 'VAL';
        LUnidade.Nome := '';
        LDeu := False;
        try
          LUnidadeService.Inserir(LUnidade);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'unidade sem nome deve ser recusada');
        AssertEquals('0', IntToStr(ContarPorCampo('UNIDADE', 'SIGLA', LSigla)),
          'nada deve ser gravado');

        LUnidade.Nome := LNome;
        LId := LUnidadeService.Inserir(LUnidade);
        AssertTrue(LId > 0, 'unidade válida deve ser gravada');

        LOutra.Nome := 'OUTRA UNIDADE ' + LSufixo;
        LOutra.Sigla := LowerCase(LSigla);
        LDeu := False;
        try
          LUnidadeService.Inserir(LOutra);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'sigla duplicada deve ser recusada');

        ExecutarSQL('DELETE FROM UNIDADE WHERE ID = :ID', 'ID', IntToStr(LId));
        LId := 0;
        ASuite.AddResult('TestUnidadeValidacoes', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestUnidadeValidacoes', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM UNIDADE WHERE ID = :ID', 'ID', IntToStr(LId));
        except
        end;
      LUnidade.Free;
      LOutra.Free;
    end;
  end;

  procedure TestUnidadeExclusaoBloqueada;
  var
    LDeu: Boolean;
  begin
    try
      LDeu := False;
      try
        LUnidadeService.Excluir(1);
      except
        on E: Exception do
          LDeu := True;
      end;
      AssertTrue(LDeu, 'unidade com produtos/materiais não pode ser excluída');
      AssertEquals('1', IntToStr(ContarPorId('UNIDADE', 1)),
        'a unidade 1 deve continuar no banco');
      ASuite.AddResult('TestUnidadeExclusaoBloqueada', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestUnidadeExclusaoBloqueada', False, E.Message);
    end;
  end;

  procedure TestCondicaoPagamentoCicloCompleto;
  var
    LCondicao, LLido: TCondicaoPagamento;
    LLista: TSQLQuery;
    LId: Int64;
    LDescricao: string;
    LAchou: Boolean;
  begin
    LCondicao := TCondicaoPagamento.Create;
    LId := 0;
    LDescricao := 'CONDICAO TESTE ' + LSufixo;
    try
      try
        LCondicao.Descricao := LDescricao;
        LCondicao.Parcelas := 3;
        LCondicao.DiasEntreParcelas := 30;
        LId := LCondicaoService.Inserir(LCondicao);
        AssertTrue(LId > 0, 'o INSERT da condição deve devolver o ID');

        LLido := LCondicaoService.BuscarPorId(LId);
        try
          AssertNotNull(LLido, 'BuscarPorId deve achar a condição');
          AssertEquals(LDescricao, LLido.Descricao, 'descrição gravada');
          AssertEquals('3', IntToStr(LLido.Parcelas), 'parcelas gravadas');
          AssertEquals('30', IntToStr(LLido.DiasEntreParcelas),
            'dias gravados');
          AssertEquals('A', LLido.Status, 'status padrão');
          AssertEquals('A', LLido.Ativo, 'ativo padrão');
        finally
          LLido.Free;
        end;

        LCondicao.Id := LId;
        LCondicao.Descricao := LDescricao + ' II';
        LCondicao.Parcelas := 4;
        LCondicao.DiasEntreParcelas := 15;
        LCondicao.Status := 'I';
        AssertTrue(LCondicaoService.Atualizar(LCondicao),
          'Atualizar deve retornar True');
        LLido := LCondicaoService.BuscarPorId(LId);
        try
          AssertEquals(LDescricao + ' II', LLido.Descricao,
            'descrição atualizada');
          AssertEquals('4', IntToStr(LLido.Parcelas), 'parcelas atualizadas');
          AssertEquals('15', IntToStr(LLido.DiasEntreParcelas),
            'dias atualizados');
          AssertEquals('I', LLido.Status, 'status sincronizado');
          AssertEquals('I', LLido.Ativo, 'ativo sincronizado');
        finally
          LLido.Free;
        end;

        LLista := LCondicaoService.BuscarTodos(LSufixo);
        try
          LAchou := False;
          LLista.First;
          while not LLista.EOF do
          begin
            if LLista.FieldByName('ID').AsLargeInt = LId then
              LAchou := True;
            LLista.Next;
          end;
          AssertTrue(LAchou, 'BuscarTodos deve listar a condição');
        finally
          LLista.Close;
        end;

        AssertTrue(LCondicaoService.Excluir(LId),
          'Excluir deve retornar True');
        AssertNil(LCondicaoService.BuscarPorId(LId),
          'a condição excluída não deve ser encontrada');
        AssertEquals('1', IntToStr(ContarLog('CONDICAO_PAGAMENTO', LId, 'I')),
          'auditoria INSERT da condição');
        AssertEquals('1', IntToStr(ContarLog('CONDICAO_PAGAMENTO', LId, 'U')),
          'auditoria UPDATE da condição');
        AssertEquals('1', IntToStr(ContarLog('CONDICAO_PAGAMENTO', LId, 'D')),
          'auditoria DELETE da condição');
        LId := 0;
        ASuite.AddResult('TestCondicaoPagamentoCicloCompleto', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestCondicaoPagamentoCicloCompleto', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM CONDICAO_PAGAMENTO WHERE ID = :ID',
            'ID', IntToStr(LId));
        except
        end;
      LCondicao.Free;
    end;
  end;

  procedure TestCondicaoPagamentoValidacoes;
  var
    LCondicao, LLido: TCondicaoPagamento;
    LId: Int64;
    LDeu: Boolean;
  begin
    LCondicao := TCondicaoPagamento.Create;
    LId := 0;
    try
      try
        LCondicao.Descricao := '';
        LDeu := False;
        try
          LCondicaoService.Inserir(LCondicao);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'condição sem descrição deve ser recusada');

        LCondicao.Descricao := 'CONDICAO INVALIDA ' + LSufixo;
        LCondicao.Parcelas := 0;
        LDeu := False;
        try
          LCondicaoService.Inserir(LCondicao);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'condição com parcelas < 1 deve ser recusada');

        LCondicao.Parcelas := 2;
        LCondicao.DiasEntreParcelas := -1;
        LDeu := False;
        try
          LCondicaoService.Inserir(LCondicao);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'condição com dias negativos deve ser recusada');

        LCondicao.DiasEntreParcelas := 10;
        LCondicao.Status := 'X';
        LDeu := False;
        try
          LCondicaoService.Inserir(LCondicao);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'status inválido deve ser recusado');
        AssertEquals('0', IntToStr(ContarPorCampo('CONDICAO_PAGAMENTO',
          'DESCRICAO', 'CONDICAO INVALIDA ' + LSufixo)),
          'nada deve ser gravado');

        { sincronia: status 'I' zera também o ativo }
        LCondicao.Descricao := 'CONDICAO SYNC ' + LSufixo;
        LCondicao.Status := 'I';
        LCondicao.Ativo := '';
        LId := LCondicaoService.Inserir(LCondicao);
        LLido := LCondicaoService.BuscarPorId(LId);
        try
          AssertEquals('I', LLido.Status, 'status I gravado');
          AssertEquals('I', LLido.Ativo, 'ativo acompanha o status');
        finally
          LLido.Free;
        end;

        LCondicao.Id := LId;
        LCondicao.Status := 'A';
        LCondicao.Ativo := 'A';
        AssertTrue(LCondicaoService.Atualizar(LCondicao),
          'reativação deve retornar True');
        LLido := LCondicaoService.BuscarPorId(LId);
        try
          AssertEquals('A', LLido.Status, 'status A gravado');
          AssertEquals('A', LLido.Ativo, 'ativo acompanha o status');
        finally
          LLido.Free;
        end;

        ExecutarSQL('DELETE FROM CONDICAO_PAGAMENTO WHERE ID = :ID',
          'ID', IntToStr(LId));
        LId := 0;
        ASuite.AddResult('TestCondicaoPagamentoValidacoes', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestCondicaoPagamentoValidacoes', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM CONDICAO_PAGAMENTO WHERE ID = :ID',
            'ID', IntToStr(LId));
        except
        end;
      LCondicao.Free;
    end;
  end;

  procedure TestCondicaoPagamentoExclusaoBloqueada;
  var
    LDeu: Boolean;
  begin
    try
      LDeu := False;
      try
        LCondicaoService.Excluir(1);
      except
        on E: Exception do
          LDeu := True;
      end;
      AssertTrue(LDeu,
        'condição vinculada a notas/pedidos não pode ser excluída');
      AssertEquals('1', IntToStr(ContarPorId('CONDICAO_PAGAMENTO', 1)),
        'a condição 1 deve continuar no banco');
      ASuite.AddResult('TestCondicaoPagamentoExclusaoBloqueada', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestCondicaoPagamentoExclusaoBloqueada', False,
          E.Message);
    end;
  end;

  procedure TestFormaPagamentoCicloCompleto;
  var
    LForma, LLido: TFormaPagamento;
    LLista: TSQLQuery;
    LId: Int64;
    LDescricao: string;
    LAchou: Boolean;
  begin
    LForma := TFormaPagamento.Create;
    LId := 0;
    LDescricao := 'FORMA TESTE ' + LSufixo;
    try
      try
        LForma.Descricao := LDescricao;
        LForma.Tipo := 'cd';
        LForma.Tef := 's';
        LId := LFormaService.Inserir(LForma);
        AssertTrue(LId > 0, 'o INSERT da forma deve devolver o ID');

        LLido := LFormaService.BuscarPorId(LId);
        try
          AssertNotNull(LLido, 'BuscarPorId deve achar a forma');
          AssertEquals(LDescricao, LLido.Descricao, 'descrição gravada');
          AssertEquals('CD', LLido.Tipo, 'tipo normalizado');
          AssertEquals('S', LLido.Tef, 'TEF normalizado');
          AssertEquals('A', LLido.Status, 'status padrão');
          AssertEquals('A', LLido.Ativo, 'ativo padrão');
        finally
          LLido.Free;
        end;

        LForma.Id := LId;
        LForma.Descricao := LDescricao + ' II';
        LForma.Tipo := 'PI';
        LForma.Tef := 'N';
        LForma.Status := 'I';
        AssertTrue(LFormaService.Atualizar(LForma),
          'Atualizar deve retornar True');
        LLido := LFormaService.BuscarPorId(LId);
        try
          AssertEquals(LDescricao + ' II', LLido.Descricao,
            'descrição atualizada');
          AssertEquals('PI', LLido.Tipo, 'tipo atualizado');
          AssertEquals('N', LLido.Tef, 'TEF atualizado');
          AssertEquals('I', LLido.Status, 'status sincronizado');
          AssertEquals('I', LLido.Ativo, 'ativo sincronizado');
        finally
          LLido.Free;
        end;

        LLista := LFormaService.BuscarTodos(LSufixo);
        try
          LAchou := False;
          LLista.First;
          while not LLista.EOF do
          begin
            if LLista.FieldByName('ID').AsLargeInt = LId then
              LAchou := True;
            LLista.Next;
          end;
          AssertTrue(LAchou, 'BuscarTodos deve listar a forma');
        finally
          LLista.Close;
        end;

        LLista := LFormaService.BuscarTodos(StringOfChar('X', 60));
        try
          LLista.First;
          AssertTrue(LLista.EOF,
            'BuscarTodos com filtro longo não deve falhar por truncamento');
        finally
          LLista.Close;
        end;

        AssertTrue(LFormaService.Excluir(LId), 'Excluir deve retornar True');
        AssertNil(LFormaService.BuscarPorId(LId),
          'a forma excluída não deve ser encontrada');
        AssertEquals('1', IntToStr(ContarLog('FORMA_PAGAMENTO', LId, 'I')),
          'auditoria INSERT da forma');
        AssertEquals('1', IntToStr(ContarLog('FORMA_PAGAMENTO', LId, 'U')),
          'auditoria UPDATE da forma');
        AssertEquals('1', IntToStr(ContarLog('FORMA_PAGAMENTO', LId, 'D')),
          'auditoria DELETE da forma');
        LId := 0;
        ASuite.AddResult('TestFormaPagamentoCicloCompleto', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestFormaPagamentoCicloCompleto', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM FORMA_PAGAMENTO WHERE ID = :ID',
            'ID', IntToStr(LId));
        except
        end;
      LForma.Free;
    end;
  end;

  procedure TestFormaPagamentoValidacoes;
  var
    LForma, LLido: TFormaPagamento;
    LId: Int64;
    LDeu: Boolean;
  begin
    LForma := TFormaPagamento.Create;
    LId := 0;
    try
      try
        LForma.Descricao := '';
        LDeu := False;
        try
          LFormaService.Inserir(LForma);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'forma sem descrição deve ser recusada');

        LForma.Descricao := 'FORMA INVALIDA ' + LSufixo;
        LForma.Tipo := 'DIN';
        LDeu := False;
        try
          LFormaService.Inserir(LForma);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'tipo com 3 caracteres deve ser recusado');

        LForma.Tipo := 'DI';
        LForma.Tef := 'X';
        LDeu := False;
        try
          LFormaService.Inserir(LForma);
        except
          on E: Exception do
            LDeu := True;
        end;
        AssertTrue(LDeu, 'TEF diferente de S/N deve ser recusado');
        AssertEquals('0', IntToStr(ContarPorCampo('FORMA_PAGAMENTO',
          'DESCRICAO', 'FORMA INVALIDA ' + LSufixo)),
          'nada deve ser gravado');

        { padrões: TIPO DI, TEF N }
        LForma.Descricao := 'FORMA PADRAO ' + LSufixo;
        LForma.Tipo := '';
        LForma.Tef := '';
        LForma.Status := 'I';
        LForma.Ativo := '';
        LId := LFormaService.Inserir(LForma);
        LLido := LFormaService.BuscarPorId(LId);
        try
          AssertEquals('DI', LLido.Tipo, 'tipo padrão DI');
          AssertEquals('N', LLido.Tef, 'TEF padrão N');
          AssertEquals('I', LLido.Status, 'status I gravado');
          AssertEquals('I', LLido.Ativo, 'ativo acompanha o status');
        finally
          LLido.Free;
        end;

        ExecutarSQL('DELETE FROM FORMA_PAGAMENTO WHERE ID = :ID',
          'ID', IntToStr(LId));
        LId := 0;
        ASuite.AddResult('TestFormaPagamentoValidacoes', True, '');
      except
        on E: Exception do
          ASuite.AddResult('TestFormaPagamentoValidacoes', False, E.Message);
      end;
    finally
      if LId > 0 then
        try
          ExecutarSQL('DELETE FROM FORMA_PAGAMENTO WHERE ID = :ID',
            'ID', IntToStr(LId));
        except
        end;
      LForma.Free;
    end;
  end;

  procedure TestFormaPagamentoExclusaoBloqueada;
  var
    LDeu: Boolean;
  begin
    try
      LDeu := False;
      try
        LFormaService.Excluir(1);
      except
        on E: Exception do
          LDeu := True;
      end;
      AssertTrue(LDeu,
        'forma vinculada a lançamentos/pedidos não pode ser excluída');
      AssertEquals('1', IntToStr(ContarPorId('FORMA_PAGAMENTO', 1)),
        'a forma 1 deve continuar no banco');
      ASuite.AddResult('TestFormaPagamentoExclusaoBloqueada', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestFormaPagamentoExclusaoBloqueada', False,
          E.Message);
    end;
  end;

begin
  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LQuery.DataBase := LConexao.Connection;
  LQuery.Transaction := LConexao.Transaction;

  LSufixo := FormatDateTime('yyyymmddhhnnsszzz', Now);
  LTopoLog := 0;
  LQuery.SQL.Text := 'SELECT FIRST 1 ID FROM LOG_SISTEMA ORDER BY ID DESC';
  LQuery.Open;
  if not LQuery.IsEmpty then
    LTopoLog := LQuery.FieldByName('ID').AsLargeInt;
  LQuery.Close;

  LEmpresaService := TEmpresaService.Create;
  LGrupoService := TGrupoService.Create;
  LUnidadeService := TUnidadeService.Create;
  LCondicaoService := TCondicaoPagamentoService.Create;
  LFormaService := TFormaPagamentoService.Create;
  try
    try
      TestCatalogoTemTelasF4;
      TestEmpresaCicloCompleto;
      TestEmpresaValidacoes;
      TestEmpresaExclusaoBloqueada;
      TestGrupoCicloCompleto;
      TestGrupoNomeDuplicado;
      TestGrupoExclusaoBloqueada;
      TestUnidadeCicloCompleto;
      TestUnidadeValidacoes;
      TestUnidadeExclusaoBloqueada;
      TestCondicaoPagamentoCicloCompleto;
      TestCondicaoPagamentoValidacoes;
      TestCondicaoPagamentoExclusaoBloqueada;
      TestFormaPagamentoCicloCompleto;
      TestFormaPagamentoValidacoes;
      TestFormaPagamentoExclusaoBloqueada;
    finally
      { limpeza de qualquer sobra e da trilha de auditoria gerada }
      try
        ExecutarSQL(
          'DELETE FROM LOG_SISTEMA WHERE ID > :TOPO AND TABELA IN ' +
          '(''EMPRESA'', ''GRUPO'', ''UNIDADE'', ''CONDICAO_PAGAMENTO'', ' +
          '''FORMA_PAGAMENTO'')', 'TOPO', IntToStr(LTopoLog));
        ExecutarSQL(
          'DELETE FROM PERMISSAO WHERE MODULO = ''TESTE_F4''', '', '');
        ExecutarSQL(
          'DELETE FROM EMPRESA WHERE RAZAO_SOCIAL CONTAINING :S', 'S', LSufixo);
        ExecutarSQL(
          'DELETE FROM GRUPO WHERE NOME CONTAINING :S', 'S', LSufixo);
        ExecutarSQL(
          'DELETE FROM UNIDADE WHERE NOME CONTAINING :S', 'S', LSufixo);
        ExecutarSQL(
          'DELETE FROM CONDICAO_PAGAMENTO WHERE DESCRICAO CONTAINING :S',
          'S', LSufixo);
        ExecutarSQL(
          'DELETE FROM FORMA_PAGAMENTO WHERE DESCRICAO CONTAINING :S',
          'S', LSufixo);
      except
        { limpeza não pode derrubar a suíte }
      end;
    end;
  finally
    LFormaService.Free;
    LCondicaoService.Free;
    LUnidadeService.Free;
    LGrupoService.Free;
    LEmpresaService.Free;
    LQuery.Free;
  end;
end;

end.

unit uFrmIAConhecimento;

{$mode objfpc}{$H+}

{ ERP 2026 - Administracao da base do Assistente IA (IA_CONHECIMENTO)
  - Lista frases/intencoes globais e da empresa.
  - Permite incluir/editar/ativar/desativar/excluir registros da empresa.
  - Registros globais (EMPRESA_ID NULL) sao somente leitura aqui.
}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  Buttons, Grids, SQLDB,
  uConexao, uSessao;

type
  TfrmIAConhecimento = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    lblResumo: TLabel;
    sgDados: TStringGrid;
    pnlEdicao: TPanel;
    lblTela: TLabel;
    edtTela: TEdit;
    lblFrase: TLabel;
    edtFrase: TEdit;
    lblIntencao: TLabel;
    edtIntencao: TEdit;
    lblChave: TLabel;
    edtChave: TEdit;
    lblPrioridade: TLabel;
    edtPrioridade: TEdit;
    chkAtivo: TCheckBox;
    pnlBotoes: TPanel;
    btnNovo: TBitBtn;
    btnSalvar: TBitBtn;
    btnExcluir: TBitBtn;
    btnAlternar: TBitBtn;
    btnAtualizar: TBitBtn;
    btnFechar: TBitBtn;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure sgDadosSelectCell(Sender: TObject; aCol, aRow: Integer;
      var CanSelect: Boolean);
    procedure btnNovoClick(Sender: TObject);
    procedure btnSalvarClick(Sender: TObject);
    procedure btnExcluirClick(Sender: TObject);
    procedure btnAlternarClick(Sender: TObject);
    procedure btnAtualizarClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
  private
    FConexao: TConexao;
    FId: Int64;
    FEditavel: Boolean;
    procedure Carregar;
    procedure AtualizarResumo;
    procedure LimparEdicao;
    procedure SelecionarLinha(ARow: Integer);
    procedure HabilitarEdicao(AHabilitar: Boolean);
  public
  end;

var
  frmIAConhecimento: TfrmIAConhecimento;

implementation

{$R *.lfm}

procedure TfrmIAConhecimento.FormCreate(Sender: TObject);
begin
  FConexao := TConexao.GetInstance;
  if not FConexao.Conectado then
    FConexao.Conectar;
  FId := 0;
  FEditavel := True;
  sgDados.FixedRows := 1;
  sgDados.RowCount := 1;
  sgDados.Cells[0, 0] := 'ID';
  sgDados.Cells[1, 0] := 'Origem';
  sgDados.Cells[2, 0] := 'Tela';
  sgDados.Cells[3, 0] := 'Frase exemplo';
  sgDados.Cells[4, 0] := 'Intencao';
  sgDados.Cells[5, 0] := 'Chave consulta';
  sgDados.Cells[6, 0] := 'Prior.';
  sgDados.Cells[7, 0] := 'Ativo';
  sgDados.ColWidths[0] := 50;
  sgDados.ColWidths[1] := 70;
  sgDados.ColWidths[2] := 90;
  sgDados.ColWidths[3] := 330;
  sgDados.ColWidths[4] := 140;
  sgDados.ColWidths[5] := 140;
  sgDados.ColWidths[6] := 50;
  sgDados.ColWidths[7] := 50;
end;

procedure TfrmIAConhecimento.FormShow(Sender: TObject);
begin
  Carregar;
  LimparEdicao;
end;

procedure TfrmIAConhecimento.Carregar;
var
  Q: TSQLQuery;
  Row: Integer;
begin
  sgDados.RowCount := 1;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text :=
      'SELECT ID, EMPRESA_ID, TELA, FRASE_EXEMPLO, INTENCAO, CHAVE_CONSULTA, ' +
      '       PRIORIDADE, ATIVO ' +
      'FROM IA_CONHECIMENTO ' +
      'WHERE (EMPRESA_ID = :EMP) OR (EMPRESA_ID IS NULL) ' +
      'ORDER BY TELA, PRIORIDADE DESC, ID';
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.Open;
    while not Q.EOF do
    begin
      Row := sgDados.RowCount;
      sgDados.RowCount := Row + 1;
      sgDados.Cells[0, Row] := Q.FieldByName('ID').AsString;
      if Q.FieldByName('EMPRESA_ID').IsNull then
        sgDados.Cells[1, Row] := 'Global'
      else
        sgDados.Cells[1, Row] := 'Empresa';
      sgDados.Cells[2, Row] := Trim(Q.FieldByName('TELA').AsString);
      sgDados.Cells[3, Row] := Trim(Q.FieldByName('FRASE_EXEMPLO').AsString);
      sgDados.Cells[4, Row] := Trim(Q.FieldByName('INTENCAO').AsString);
      sgDados.Cells[5, Row] := Trim(Q.FieldByName('CHAVE_CONSULTA').AsString);
      sgDados.Cells[6, Row] := Q.FieldByName('PRIORIDADE').AsString;
      if Trim(Q.FieldByName('ATIVO').AsString) = 'S' then
        sgDados.Cells[7, Row] := 'Sim'
      else
        sgDados.Cells[7, Row] := 'Nao';
      sgDados.Objects[0, Row] := TObject(PtrInt(Q.FieldByName('ID').AsLargeInt));
      if Q.FieldByName('EMPRESA_ID').IsNull then
        sgDados.Objects[1, Row] := nil
      else
        sgDados.Objects[1, Row] := TObject(PtrInt(Q.FieldByName('EMPRESA_ID').AsLargeInt));
      Q.Next;
    end;
  finally
    Q.Free;
  end;
  AtualizarResumo;
end;

procedure TfrmIAConhecimento.AtualizarResumo;
var
  Q: TSQLQuery;
  Total, Uteis, NaoUteis: Integer;
begin
  Total := 0;
  Uteis := 0;
  NaoUteis := 0;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text :=
      'SELECT COUNT(*) AS TOTAL, ' +
      '       COALESCE(SUM(CASE WHEN UTIL = ''S'' THEN 1 ELSE 0 END),0) AS UTEIS, ' +
      '       COALESCE(SUM(CASE WHEN UTIL = ''N'' THEN 1 ELSE 0 END),0) AS NAO_UTEIS ' +
      'FROM IA_INTERACAO WHERE EMPRESA_ID = :EMP';
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.Open;
    if not Q.EOF then
    begin
      Total := Q.FieldByName('TOTAL').AsInteger;
      Uteis := Q.FieldByName('UTEIS').AsInteger;
      NaoUteis := Q.FieldByName('NAO_UTEIS').AsInteger;
    end;
  finally
    Q.Free;
  end;
  lblResumo.Caption := Format('Interacoes registradas: %d (uteis: %d, nao uteis: %d)',
    [Total, Uteis, NaoUteis]);
end;

procedure TfrmIAConhecimento.HabilitarEdicao(AHabilitar: Boolean);
begin
  edtTela.Enabled := AHabilitar;
  edtFrase.Enabled := AHabilitar;
  edtIntencao.Enabled := AHabilitar;
  edtChave.Enabled := AHabilitar;
  edtPrioridade.Enabled := AHabilitar;
  chkAtivo.Enabled := AHabilitar;
  btnSalvar.Enabled := AHabilitar;
  btnExcluir.Enabled := AHabilitar;
  btnAlternar.Enabled := AHabilitar;
end;

procedure TfrmIAConhecimento.LimparEdicao;
begin
  FId := 0;
  FEditavel := True;
  edtTela.Text := 'COPILOTO';
  edtFrase.Clear;
  edtIntencao.Clear;
  edtChave.Clear;
  edtPrioridade.Text := '5';
  chkAtivo.Checked := True;
  HabilitarEdicao(True);
  edtFrase.SetFocus;
end;

procedure TfrmIAConhecimento.SelecionarLinha(ARow: Integer);
var
  Q: TSQLQuery;
  LId: Int64;
begin
  if (ARow < 1) or (sgDados.Objects[0, ARow] = nil) then
    Exit;
  LId := PtrInt(sgDados.Objects[0, ARow]);
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text :=
      'SELECT ID, EMPRESA_ID, TELA, FRASE_EXEMPLO, INTENCAO, CHAVE_CONSULTA, ' +
      '       PRIORIDADE, ATIVO ' +
      'FROM IA_CONHECIMENTO WHERE ID = :ID';
    Q.ParamByName('ID').AsLargeInt := LId;
    Q.Open;
    if not Q.EOF then
    begin
      FId := LId;
      FEditavel := not Q.FieldByName('EMPRESA_ID').IsNull;
      edtTela.Text := Trim(Q.FieldByName('TELA').AsString);
      edtFrase.Text := Trim(Q.FieldByName('FRASE_EXEMPLO').AsString);
      edtIntencao.Text := Trim(Q.FieldByName('INTENCAO').AsString);
      edtChave.Text := Trim(Q.FieldByName('CHAVE_CONSULTA').AsString);
      edtPrioridade.Text := Q.FieldByName('PRIORIDADE').AsString;
      chkAtivo.Checked := Trim(Q.FieldByName('ATIVO').AsString) = 'S';
      HabilitarEdicao(FEditavel);
    end;
  finally
    Q.Free;
  end;
end;

procedure TfrmIAConhecimento.sgDadosSelectCell(Sender: TObject; aCol,
  aRow: Integer; var CanSelect: Boolean);
begin
  if aRow >= 1 then
    SelecionarLinha(aRow);
end;

procedure TfrmIAConhecimento.btnNovoClick(Sender: TObject);
begin
  LimparEdicao;
end;

procedure TfrmIAConhecimento.btnSalvarClick(Sender: TObject);
var
  Q: TSQLQuery;
  LTela, LFrase, LIntencao, LChave: string;
  LPrioridade: Integer;
  LAtivo: string;
begin
  LTela := UpperCase(Trim(edtTela.Text));
  LFrase := Trim(edtFrase.Text);
  LIntencao := UpperCase(Trim(edtIntencao.Text));
  LChave := UpperCase(Trim(edtChave.Text));
  if LFrase = '' then
  begin
    MessageDlg('Informe a frase de exemplo.', mtWarning, [mbOK], 0);
    edtFrase.SetFocus;
    Exit;
  end;
  if LChave = '' then
  begin
    MessageDlg('Informe a chave de consulta (ex.: VENDAS_HOJE).', mtWarning, [mbOK], 0);
    edtChave.SetFocus;
    Exit;
  end;
  if LIntencao = '' then
    LIntencao := LChave;
  LPrioridade := StrToIntDef(Trim(edtPrioridade.Text), 5);
  if chkAtivo.Checked then LAtivo := 'S' else LAtivo := 'N';

  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    if FId = 0 then
    begin
      Q.SQL.Text :=
        'INSERT INTO IA_CONHECIMENTO (EMPRESA_ID, TELA, FRASE_EXEMPLO, INTENCAO, ' +
        '  CHAVE_CONSULTA, PRIORIDADE, ATIVO) ' +
        'VALUES (:EMP, :TELA, :FRASE, :INTENCAO, :CHAVE, :PRIOR, :ATIVO)';
      Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    end
    else
    begin
      Q.SQL.Text :=
        'UPDATE IA_CONHECIMENTO SET TELA = :TELA, FRASE_EXEMPLO = :FRASE, ' +
        '  INTENCAO = :INTENCAO, CHAVE_CONSULTA = :CHAVE, PRIORIDADE = :PRIOR, ' +
        '  ATIVO = :ATIVO ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP';
      Q.ParamByName('ID').AsLargeInt := FId;
      Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    end;
    Q.ParamByName('TELA').AsString := Copy(LTela, 1, 100);
    Q.ParamByName('FRASE').AsString := Copy(LFrase, 1, 2000);
    Q.ParamByName('INTENCAO').AsString := Copy(LIntencao, 1, 100);
    Q.ParamByName('CHAVE').AsString := Copy(LChave, 1, 100);
    Q.ParamByName('PRIOR').AsInteger := LPrioridade;
    Q.ParamByName('ATIVO').AsString := LAtivo;
    Q.ExecSQL;
    FConexao.Transaction.CommitRetaining;
  finally
    Q.Free;
  end;
  Carregar;
  LimparEdicao;
  MessageDlg('Registro salvo.', mtInformation, [mbOK], 0);
end;

procedure TfrmIAConhecimento.btnExcluirClick(Sender: TObject);
var
  Q: TSQLQuery;
begin
  if FId <= 0 then
  begin
    MessageDlg('Selecione um registro da empresa para excluir.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not FEditavel then
  begin
    MessageDlg('Registro global: nao pode ser excluido por aqui.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Excluir esta frase da base?', mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then
    Exit;
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'DELETE FROM IA_CONHECIMENTO WHERE ID = :ID AND EMPRESA_ID = :EMP';
    Q.ParamByName('ID').AsLargeInt := FId;
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.ExecSQL;
    FConexao.Transaction.CommitRetaining;
  finally
    Q.Free;
  end;
  Carregar;
  LimparEdicao;
end;

procedure TfrmIAConhecimento.btnAlternarClick(Sender: TObject);
var
  Q: TSQLQuery;
  LNovo: string;
begin
  if FId <= 0 then
  begin
    MessageDlg('Selecione um registro da empresa.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not FEditavel then
  begin
    MessageDlg('Registro global: crie um novo para a sua empresa.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if chkAtivo.Checked then LNovo := 'N' else LNovo := 'S';
  Q := TSQLQuery.Create(nil);
  try
    Q.DataBase := FConexao.Connection;
    Q.Transaction := FConexao.Transaction;
    Q.SQL.Text := 'UPDATE IA_CONHECIMENTO SET ATIVO = :ATIVO WHERE ID = :ID AND EMPRESA_ID = :EMP';
    Q.ParamByName('ATIVO').AsString := LNovo;
    Q.ParamByName('ID').AsLargeInt := FId;
    Q.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    Q.ExecSQL;
    FConexao.Transaction.CommitRetaining;
  finally
    Q.Free;
  end;
  Carregar;
  LimparEdicao;
end;

procedure TfrmIAConhecimento.btnAtualizarClick(Sender: TObject);
begin
  Carregar;
  LimparEdicao;
end;

procedure TfrmIAConhecimento.btnFecharClick(Sender: TObject);
begin
  Close;
end;

end.

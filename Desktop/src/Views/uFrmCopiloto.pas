unit uFrmCopiloto;

{$mode objfpc}{$H+}

{ ERP 2026 - Assistente IA por tela (Copiloto)
  MVP local/simulado: responde por base IA_CONHECIMENTO + consultas SQL
  whitelisted (sem token externo). Registra interacoes para evolucao.
}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, LCLType,
  uConexao, uAssistenteIAService, uFrmIAConhecimento;

type
  TfrmCopiloto = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    pnlChat: TPanel;
    mmoChat: TMemo;
    pnlInput: TPanel;
    edtPergunta: TEdit;
    btnEnviar: TBitBtn;
    btnUtil: TBitBtn;
    btnNaoUtil: TBitBtn;
    pnlAtalhos: TPanel;
    lblAtalhos: TLabel;
    btnFaturamento: TBitBtn;
    btnInadimplentes: TBitBtn;
    btnEstoqueBaixo: TBitBtn;
    btnTopProdutos: TBitBtn;
    btnTopClientes: TBitBtn;
    btnFluxoCaixa: TBitBtn;
    btnSugestaoCompra: TBitBtn;
    btnAlertasFinanc: TBitBtn;
    btnBaseIA: TBitBtn;
    btnFechar: TBitBtn;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnEnviarClick(Sender: TObject);
    procedure edtPerguntaKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure btnFaturamentoClick(Sender: TObject);
    procedure btnInadimplentesClick(Sender: TObject);
    procedure btnEstoqueBaixoClick(Sender: TObject);
    procedure btnTopProdutosClick(Sender: TObject);
    procedure btnTopClientesClick(Sender: TObject);
    procedure btnFluxoCaixaClick(Sender: TObject);
    procedure btnSugestaoCompraClick(Sender: TObject);
    procedure btnAlertasFinancClick(Sender: TObject);
    procedure btnBaseIAClick(Sender: TObject);
    procedure btnUtilClick(Sender: TObject);
    procedure btnNaoUtilClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
  private
    FService: TAssistenteIAService;
    FUltimaInteracaoId: Int64;
    procedure AdicionarMensagem(const AAutor, AMensagem: string);
    procedure ProcessarPergunta(const APergunta: string);
  public
    TelaContexto: string;
  end;

var
  frmCopiloto: TfrmCopiloto;

implementation

{$R *.lfm}

procedure TfrmCopiloto.FormCreate(Sender: TObject);
begin
  if Trim(TelaContexto) = '' then
    TelaContexto := 'COPILOTO';
  FService := TAssistenteIAService.Create;
  FUltimaInteracaoId := 0;
  mmoChat.Clear;
  AdicionarMensagem('Assistente', 'Ola! Sou o assistente do ERP (modo local/simulado, sem token externo).' + LineEnding +
    'Pergunte em linguagem natural. Exemplos: "quanto vendi hoje", "orcamentos pendentes", "produtos do mapa 12".' + LineEnding +
    'As perguntas ficam registradas para melhorar a base de respostas. Use "Util/Nao util" para dar feedback.' + LineEnding +
    'Tela: ' + TelaContexto);
end;

procedure TfrmCopiloto.FormDestroy(Sender: TObject);
begin
  FService.Free;
end;

procedure TfrmCopiloto.AdicionarMensagem(const AAutor, AMensagem: string);
begin
  mmoChat.Lines.Add('[' + FormatDateTime('hh:nn', Now) + '] ' + AAutor + ':');
  mmoChat.Lines.Add(AMensagem);
  mmoChat.Lines.Add('');
  mmoChat.SelStart := Length(mmoChat.Text);
end;

procedure TfrmCopiloto.ProcessarPergunta(const APergunta: string);
var
  R: TIAResposta;
begin
  if Trim(APergunta) = '' then
  begin
    AdicionarMensagem('Assistente', 'Digite uma pergunta antes de enviar.');
    edtPergunta.SetFocus;
    Exit;
  end;
  AdicionarMensagem('Voce', APergunta);
  edtPergunta.Clear;
  try
    R := FService.Responder(TelaContexto, APergunta);
    FUltimaInteracaoId := R.InteracaoId;
    AdicionarMensagem('Assistente', R.Texto + LineEnding +
      Format('(intencao=%s confianca=%.2f modo=%s)', [R.Intencao, R.Confianca, R.Modo]));
  except
    on E: Exception do
      AdicionarMensagem('Erro', 'Nao consegui responder: ' + E.Message);
  end;
end;

procedure TfrmCopiloto.btnEnviarClick(Sender: TObject);
begin
  ProcessarPergunta(edtPergunta.Text);
end;

procedure TfrmCopiloto.edtPerguntaKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    Key := 0;
    ProcessarPergunta(edtPergunta.Text);
  end;
end;

procedure TfrmCopiloto.btnFaturamentoClick(Sender: TObject);
begin
  ProcessarPergunta('qual o faturamento do mes');
end;

procedure TfrmCopiloto.btnInadimplentesClick(Sender: TObject);
begin
  ProcessarPergunta('quais clientes estao inadimplentes');
end;

procedure TfrmCopiloto.btnEstoqueBaixoClick(Sender: TObject);
begin
  ProcessarPergunta('quais produtos estao com estoque baixo');
end;

procedure TfrmCopiloto.btnTopProdutosClick(Sender: TObject);
begin
  ProcessarPergunta('quais orcamentos estao pendentes');
end;

procedure TfrmCopiloto.btnTopClientesClick(Sender: TObject);
begin
  ProcessarPergunta('quanto vendi hoje');
end;

procedure TfrmCopiloto.btnFluxoCaixaClick(Sender: TObject);
begin
  ProcessarPergunta('quais produtos do mapa 1');
end;

procedure TfrmCopiloto.btnSugestaoCompraClick(Sender: TObject);
begin
  ProcessarPergunta('ajuda');
end;

procedure TfrmCopiloto.btnAlertasFinancClick(Sender: TObject);
begin
  mmoChat.Clear;
  AdicionarMensagem('Assistente', 'Chat limpo. Pode perguntar.');
end;

procedure TfrmCopiloto.btnBaseIAClick(Sender: TObject);
begin
  if frmIAConhecimento = nil then
    frmIAConhecimento := TfrmIAConhecimento.Create(Application);
  frmIAConhecimento.Show;
  frmIAConhecimento.BringToFront;
end;

procedure TfrmCopiloto.btnUtilClick(Sender: TObject);
begin
  if FUltimaInteracaoId <= 0 then
  begin
    AdicionarMensagem('Assistente', 'Ainda nao ha resposta para avaliar.');
    Exit;
  end;
  try
    FService.RegistrarFeedback(FUltimaInteracaoId, True);
    AdicionarMensagem('Assistente', 'Obrigado! Feedback UTIL registrado.');
  except
    on E: Exception do
      AdicionarMensagem('Erro', 'Falha ao registrar feedback: ' + E.Message);
  end;
end;

procedure TfrmCopiloto.btnNaoUtilClick(Sender: TObject);
begin
  if FUltimaInteracaoId <= 0 then
  begin
    AdicionarMensagem('Assistente', 'Ainda nao ha resposta para avaliar.');
    Exit;
  end;
  try
    FService.RegistrarFeedback(FUltimaInteracaoId, False);
    AdicionarMensagem('Assistente', 'Feedback NAO UTIL registrado. Vamos melhorar a base.');
  except
    on E: Exception do
      AdicionarMensagem('Erro', 'Falha ao registrar feedback: ' + E.Message);
  end;
end;

procedure TfrmCopiloto.btnFecharClick(Sender: TObject);
begin
  Close;
end;

end.

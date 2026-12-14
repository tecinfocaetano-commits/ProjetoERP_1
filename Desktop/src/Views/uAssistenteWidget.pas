unit uAssistenteWidget;

{$mode objfpc}{$H+}

{ ERP 2026 - Widget flutuante do Assistente IA
  - Cria um botao "IA" movel sobre o form.
  - Posicao/visibilidade persistidas por usuario+tela em IA_UI_PREF.
  - Modo local: ao clicar abre o Copiloto (assistente).
  - InstalarAssistenteGlobal: anexa automaticamente em cada tela ativada
    (ignora login, splash, dialogos pequenos e o proprio Copiloto).
}

interface

uses
  Classes, SysUtils, Math, Controls, Forms, Buttons, Graphics, Menus, Dialogs,
  uAssistenteIAService, uFrmCopiloto;

type
  TAssistenteWidget = class(TComponent)
  private
    FForm: TForm;
    FBtn: TSpeedButton;
    FPopup: TPopupMenu;
    FService: TAssistenteIAService;
    FTela: string;
    FDragging: Boolean;
    FDragOffsetX: Integer;
    FDragOffsetY: Integer;
    FMoveu: Boolean;
    procedure BtnMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure BtnMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure BtnMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure BtnClick(Sender: TObject);
    procedure MenuOcultar(Sender: TObject);
    procedure MenuMostrar(Sender: TObject);
    procedure SalvarPosicao;
  public
    constructor Create(AForm: TForm; const ATela: string);
    destructor Destroy; override;
  end;

  { Hook de tela ativa (Screen.OnActiveFormChange exige metodo de objeto). }
  TAssistenteHook = class
    procedure FormAtivaMudou(Sender: TObject);
  end;

procedure AnexarAssistenteIA(AForm: TForm; const ATela: string = '');
{ Liga o assistente em todas as telas ativadas a partir de agora. }
procedure InstalarAssistenteGlobal;

implementation

var
  GInstalado: Boolean = False;
  GAnterior: TNotifyEvent = nil;
  GHook: TAssistenteHook = nil;

function PodeAnexar(AForm: TForm): Boolean;
begin
  Result := False;
  if AForm = nil then Exit;
  if AForm = frmCopiloto then Exit;
  if AForm.ClassNameIs('TfrmCopiloto') or AForm.ClassNameIs('TfrmLogin') then Exit;
  if AForm.FormStyle = fsSplash then Exit;
  if AForm.BorderStyle = bsDialog then Exit;
  if (AForm.ClientWidth < 360) or (AForm.ClientHeight < 260) then Exit;
  if AForm.FindComponent('btnAssistenteIAFloat') <> nil then Exit;
  Result := True;
end;

procedure TAssistenteHook.FormAtivaMudou(Sender: TObject);
var
  LForm: TForm;
  LTela: string;
begin
  if Assigned(GAnterior) then
    GAnterior(Sender);
  LForm := Screen.ActiveForm;
  if not PodeAnexar(LForm) then Exit;
  LTela := UpperCase(Trim(LForm.Name));
  if LTela = '' then
    LTela := UpperCase(LForm.ClassName);
  AnexarAssistenteIA(LForm, LTela);
end;

procedure InstalarAssistenteGlobal;
begin
  if GInstalado then Exit;
  GInstalado := True;
  if GHook = nil then
    GHook := TAssistenteHook.Create;
  GAnterior := Screen.OnActiveFormChange;
  Screen.OnActiveFormChange := @GHook.FormAtivaMudou;
end;

procedure AnexarAssistenteIA(AForm: TForm; const ATela: string = '');
var
  Tela: string;
begin
  if AForm = nil then Exit;
  if AForm.FindComponent('btnAssistenteIAFloat') <> nil then Exit;
  Tela := ATela;
  if Tela = '' then Tela := AForm.Name;
  // TComponent owner = form: o widget se libera junto com a tela.
  TAssistenteWidget.Create(AForm, Tela);
end;

constructor TAssistenteWidget.Create(AForm: TForm; const ATela: string);
var
  Pref: TIAUIPref;
  M: TMenuItem;
begin
  inherited Create(AForm);
  FForm := AForm;
  FTela := ATela;
  FDragging := False;
  FMoveu := False;
  FService := TAssistenteIAService.Create;

  FPopup := TPopupMenu.Create(FForm);
  M := TMenuItem.Create(FPopup);
  M.Caption := 'Ocultar assistente nesta tela';
  M.OnClick := @MenuOcultar;
  FPopup.Items.Add(M);
  M := TMenuItem.Create(FPopup);
  M.Caption := 'Mostrar assistente';
  M.OnClick := @MenuMostrar;
  FPopup.Items.Add(M);

  FBtn := TSpeedButton.Create(FForm);
  FBtn.Name := 'btnAssistenteIAFloat';
  FBtn.Parent := FForm;
  FBtn.Caption := 'IA';
  FBtn.Hint := 'Assistente IA (arraste para mover; clique para abrir)';
  FBtn.ShowHint := True;
  FBtn.Width := 40;
  FBtn.Height := 40;
  FBtn.Font.Style := [fsBold];
  FBtn.Flat := False;
  FBtn.Anchors := [akRight, akBottom];
  FBtn.Left := Max(0, FForm.ClientWidth - FBtn.Width - 12);
  FBtn.Top := Max(0, FForm.ClientHeight - FBtn.Height - 12);
  FBtn.OnMouseDown := @BtnMouseDown;
  FBtn.OnMouseMove := @BtnMouseMove;
  FBtn.OnMouseUp := @BtnMouseUp;
  FBtn.OnClick := @BtnClick;
  FBtn.PopupMenu := FPopup;

  try
    Pref := FService.CarregarPreferenciaUI(FTela);
    if Pref.Encontrou then
    begin
      if (Pref.PosX >= 0) and (Pref.PosX < FForm.ClientWidth) then
        FBtn.Left := Pref.PosX;
      if (Pref.PosY >= 0) and (Pref.PosY < FForm.ClientHeight) then
        FBtn.Top := Pref.PosY;
      FBtn.Visible := Pref.Visivel;
      // quando posicao foi salva, nao ancora em canto padrao
      FBtn.Anchors := [akLeft, akTop];
    end;
  except
    // preferencia de UI nao pode quebrar abertura da tela
  end;
end;

destructor TAssistenteWidget.Destroy;
begin
  FService.Free;
  inherited Destroy;
end;

procedure TAssistenteWidget.BtnMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbLeft then
  begin
    FDragging := True;
    FMoveu := False;
    FDragOffsetX := X;
    FDragOffsetY := Y;
  end;
end;

procedure TAssistenteWidget.BtnMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  NewLeft, NewTop: Integer;
begin
  if not FDragging then Exit;
  NewLeft := FBtn.Left + (X - FDragOffsetX);
  NewTop := FBtn.Top + (Y - FDragOffsetY);
  if NewLeft < 0 then NewLeft := 0;
  if NewTop < 0 then NewTop := 0;
  if NewLeft > FForm.ClientWidth - FBtn.Width then NewLeft := FForm.ClientWidth - FBtn.Width;
  if NewTop > FForm.ClientHeight - FBtn.Height then NewTop := FForm.ClientHeight - FBtn.Height;
  if (NewLeft <> FBtn.Left) or (NewTop <> FBtn.Top) then
  begin
    FBtn.Left := NewLeft;
    FBtn.Top := NewTop;
    FBtn.Anchors := [akLeft, akTop];
    FMoveu := True;
  end;
end;

procedure TAssistenteWidget.BtnMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if (Button = mbLeft) and FDragging then
  begin
    FDragging := False;
    if FMoveu then
      SalvarPosicao;
  end;
end;

procedure TAssistenteWidget.SalvarPosicao;
begin
  try
    FService.SalvarPreferenciaUI(FTela, FBtn.Left, FBtn.Top, FBtn.Visible);
  except
    // nao bloquear UI por falha de preferencia
  end;
end;

procedure TAssistenteWidget.BtnClick(Sender: TObject);
begin
  if FMoveu then
  begin
    FMoveu := False;
    Exit;
  end;
  if frmCopiloto = nil then
    frmCopiloto := TfrmCopiloto.Create(Application);
  frmCopiloto.TelaContexto := FTela;
  frmCopiloto.Caption := 'Copiloto ERP - Assistente (' + FTela + ')';
  frmCopiloto.Show;
  frmCopiloto.BringToFront;
end;

procedure TAssistenteWidget.MenuOcultar(Sender: TObject);
begin
  FBtn.Visible := False;
  SalvarPosicao;
end;

procedure TAssistenteWidget.MenuMostrar(Sender: TObject);
begin
  FBtn.Visible := True;
  SalvarPosicao;
end;

end.

unit uFormaPagamento;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Model FormaPagamento
  Descricao: Entidade de formas de pagamento
  Padrao: Entity
  ============================================================ }

interface

uses
  Classes, SysUtils, uModelBase;

type
  { TFormaPagamento - Forma de pagamento }
  TFormaPagamento = class(TModelBase)
  private
    FDescricao: string;
    FTipo: string;
    FTef: string;
    FStatus: string;
    FAtivo: string;
  public
    constructor Create; override;

    property Descricao: string read FDescricao write FDescricao;
    property Tipo: string read FTipo write FTipo;
    property Tef: string read FTef write FTef;
    property Status: string read FStatus write FStatus;
    property Ativo: string read FAtivo write FAtivo;
  end;

implementation

{ TFormaPagamento }

constructor TFormaPagamento.Create;
begin
  inherited Create;
  FDescricao := '';
  FTipo := 'DI';
  FTef := 'N';
  FStatus := 'A';
  FAtivo := 'A';
end;

end.

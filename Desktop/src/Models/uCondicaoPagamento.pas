unit uCondicaoPagamento;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Model CondicaoPagamento
  Descricao: Entidade de condicoes de pagamento
  Padrao: Entity
  ============================================================ }

interface

uses
  Classes, SysUtils, uModelBase;

type
  { TCondicaoPagamento - Condicao de pagamento }
  TCondicaoPagamento = class(TModelBase)
  private
    FDescricao: string;
    FParcelas: Integer;
    FDiasEntreParcelas: Integer;
    FStatus: string;
    FAtivo: string;
  public
    constructor Create; override;

    property Descricao: string read FDescricao write FDescricao;
    property Parcelas: Integer read FParcelas write FParcelas;
    property DiasEntreParcelas: Integer read FDiasEntreParcelas write FDiasEntreParcelas;
    property Status: string read FStatus write FStatus;
    property Ativo: string read FAtivo write FAtivo;
  end;

implementation

{ TCondicaoPagamento }

constructor TCondicaoPagamento.Create;
begin
  inherited Create;
  FDescricao := '';
  FParcelas := 1;
  FDiasEntreParcelas := 30;
  FStatus := 'A';
  FAtivo := 'A';
end;

end.

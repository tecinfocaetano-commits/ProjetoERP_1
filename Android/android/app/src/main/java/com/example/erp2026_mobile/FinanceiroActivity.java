package com.example.erp2026_mobile;

import android.app.AlertDialog;
import android.view.View;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.List;

/**
 * Resumo financeiro e contas em aberto.
 *
 * <p>Os totais e as contas vem do cache local, preenchido pela sincronizacao.
 * Quando ha rede, a tela atualiza o cache sozinha na primeira exibicao. F3:
 * tocar em uma conta permite dar baixa (total ou parcial, com juros/multa)
 * online pela API, com confirmacao e tratamento de erro; depois do sucesso o
 * resumo e as listas sao rebaixados do servidor.
 */
public class FinanceiroActivity extends BaseListaActivity {

    private static final class ItemConta {
        final ContaLocal conta;
        final boolean receber;

        ItemConta(ContaLocal conta, boolean receber) {
            this.conta = conta;
            this.receber = receber;
        }
    }

    private TextView textViewTotalReceber;
    private TextView textViewTotalPagar;

    private String resumoReceber = "A Receber: -";
    private String resumoPagar = "A Pagar: -";
    private volatile List<ItemConta> contas = new ArrayList<>();

    private boolean sincronizando;
    private boolean sincronizouNestaVisita;
    private boolean enviandoBaixa;

    @Override
    protected int layoutId() {
        return R.layout.activity_financeiro;
    }

    @Override
    protected String titulo() {
        return "Financeiro";
    }

    @Override
    protected String textoVazio() {
        return "Nenhuma conta em aberto salva no aparelho.\n"
                + "Use ⋮ › Sincronizar dados para baixar.";
    }

    @Override
    protected int itemMenuAtual() {
        return R.id.navFinanceiro;
    }

    @Override
    protected void onResume() {
        sincronizouNestaVisita = false;
        super.onResume();
    }

    @Override
    protected void aoCriar() {
        textViewTotalReceber = findViewById(R.id.textViewTotalReceber);
        textViewTotalPagar = findViewById(R.id.textViewTotalPagar);
    }

    @Override
    protected void aoPublicar() {
        textViewTotalReceber.setText(resumoReceber);
        textViewTotalPagar.setText(resumoPagar);

        if (!sincronizouNestaVisita && Conectividade.temRede(this)) {
            sincronizouNestaVisita = true;
            sincronizar();
        }
    }

    @Override
    protected List<String> buscar() throws Exception {
        BancoLocal banco = BancoLocal.get(this);

        // Primeira carga (cache vazio): espera o download para nao abrir vazio.
        if (banco.lerResumoFinanceiro() == null && Conectividade.temRede(this)) {
            try {
                Sincronizacao.baixarResumoFinanceiro(this);
                Sincronizacao.baixarContasReceber(this);
                Sincronizacao.baixarContasPagar(this);
            } catch (Exception ignorado) {
                // segue com o que existe localmente
            }
        }

        BancoLocal.ResumoFinanceiro resumo = banco.lerResumoFinanceiro();
        if (resumo != null) {
            resumoReceber = "A Receber: " + Fmt.moeda(resumo.aReceber);
            resumoPagar = "A Pagar: " + Fmt.moeda(resumo.aPagar);
        } else {
            resumoReceber = "A Receber: -";
            resumoPagar = "A Pagar: -";
        }

        List<ItemConta> lista = new ArrayList<>();
        List<String> itens = new ArrayList<>();
        for (ContaLocal conta : banco.listarContasReceber()) {
            lista.add(new ItemConta(conta, true));
            itens.add(conta.resumo(true));
        }
        for (ContaLocal conta : banco.listarContasPagar()) {
            lista.add(new ItemConta(conta, false));
            itens.add(conta.resumo(false));
        }
        contas = lista;
        return itens;
    }

    @Override
    protected void aoSelecionarItem(int posicao, String texto) {
        List<ItemConta> atual = contas;
        if (posicao < 0 || posicao >= atual.size()) {
            return;
        }
        final ItemConta item = atual.get(posicao);
        AlertDialog.Builder builder = new AlertDialog.Builder(this)
                .setTitle(item.receber ? "Conta a receber" : "Conta a pagar")
                .setMessage(texto)
                .setNegativeButton("Fechar", null);
        if (item.conta.idServidor != null && item.conta.idServidor > 0) {
            builder.setMessage(texto
                    + "\n\nSaldo em aberto: " + Fmt.moeda(item.conta.saldo)
                    + "\n\nDeseja dar baixa neste título?");
            builder.setPositiveButton("Dar baixa",
                    (dialog, which) -> abrirBaixa(item));
        } else {
            builder.setMessage(texto + "\n\nConta sem vínculo com o servidor.");
        }
        builder.show();
    }

    private void abrirBaixa(final ItemConta item) {
        final long id = item.conta.idServidor == null ? 0 : item.conta.idServidor;
        if (id <= 0) {
            Toast.makeText(this, "Conta sem vínculo com o servidor.",
                    Toast.LENGTH_LONG).show();
            return;
        }

        View view = getLayoutInflater().inflate(R.layout.dialog_baixa_titulo, null);
        TextView resumo = view.findViewById(R.id.textViewResumoBaixa);
        final EditText valor = view.findViewById(R.id.editTextValorBaixa);
        final EditText juros = view.findViewById(R.id.editTextJurosBaixa);
        final EditText multa = view.findViewById(R.id.editTextMultaBaixa);

        String pessoa = Fmt.limpar(item.conta.pessoaNome);
        resumo.setText((item.receber ? "A receber" : "A pagar")
                + (pessoa.isEmpty() ? "" : " - " + pessoa)
                + "\nSaldo em aberto: " + Fmt.moeda(item.conta.saldo));
        valor.setText(Fmt.editavel(item.conta.saldo));
        if (item.conta.juros > 0) {
            juros.setText(Fmt.editavel(item.conta.juros));
        }
        if (item.conta.multa > 0) {
            multa.setText(Fmt.editavel(item.conta.multa));
        }

        final AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle(item.receber ? "Baixa de conta a receber" : "Baixa de conta a pagar")
                .setView(view)
                .setNegativeButton("Cancelar", null)
                .setPositiveButton("Confirmar", null)
                .create();
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            double valorPago = 0;
            String sValor = valor.getText().toString().trim();
            if (!sValor.isEmpty()) {
                try {
                    valorPago = Fmt.decimal(sValor);
                } catch (NumberFormatException e) {
                    valor.setError("Informe um valor válido.");
                    return;
                }
            }
            double valorJuros = 0;
            String sJuros = juros.getText().toString().trim();
            if (!sJuros.isEmpty()) {
                try {
                    valorJuros = Fmt.decimal(sJuros);
                } catch (NumberFormatException e) {
                    juros.setError("Informe juros válidos.");
                    return;
                }
            }
            double valorMulta = 0;
            String sMulta = multa.getText().toString().trim();
            if (!sMulta.isEmpty()) {
                try {
                    valorMulta = Fmt.decimal(sMulta);
                } catch (NumberFormatException e) {
                    multa.setError("Informe uma multa válida.");
                    return;
                }
            }
            try {
                BaixaTitulo.validar(id, valorPago, valorJuros, valorMulta);
            } catch (IllegalArgumentException e) {
                Toast.makeText(FinanceiroActivity.this, e.getMessage(),
                        Toast.LENGTH_LONG).show();
                return;
            }
            dialog.dismiss();
            enviarBaixa(item.receber, id, valorPago, valorJuros, valorMulta);
        });
    }

    private void enviarBaixa(final boolean receber, final long id,
                             final double valorPago, final double juros,
                             final double multa) {
        if (enviandoBaixa) {
            Toast.makeText(this, "Já existe um envio em andamento.",
                    Toast.LENGTH_SHORT).show();
            return;
        }
        enviandoBaixa = true;

        new Thread(() -> {
            try {
                final ApiClient.Result r = BaixaTitulo.registrar(
                        receber, id, valorPago, juros, multa);
                if (r.ok()) {
                    atualizarCacheFinanceiro();
                    runOnUiThread(() -> {
                        enviandoBaixa = false;
                        if (isFinishing()) {
                            return;
                        }
                        Toast.makeText(FinanceiroActivity.this,
                                "Baixa registrada com sucesso.",
                                Toast.LENGTH_LONG).show();
                        recarregar();
                    });
                } else {
                    runOnUiThread(() -> {
                        enviandoBaixa = false;
                        if (isFinishing()) {
                            return;
                        }
                        if (Sessao.tratarSessaoExpirada(FinanceiroActivity.this, r)) {
                            return;
                        }
                        String msg = r.status == 400 ? r.mensagemErro()
                                : "Não foi possível dar baixa: " + r.mensagemErro();
                        Toast.makeText(FinanceiroActivity.this, msg,
                                Toast.LENGTH_LONG).show();
                    });
                }
            } catch (final Exception e) {
                runOnUiThread(() -> {
                    enviandoBaixa = false;
                    if (isFinishing()) {
                        return;
                    }
                    Toast.makeText(FinanceiroActivity.this,
                            "Falha de conexão.\nVerifique se a API está no ar.",
                            Toast.LENGTH_LONG).show();
                });
            }
        }).start();
    }

    private void atualizarCacheFinanceiro() {
        try {
            Sincronizacao.baixarResumoFinanceiro(this);
        } catch (Exception ignorado) {
            // segue atualizando as listas
        }
        try {
            Sincronizacao.baixarContasReceber(this);
        } catch (Exception ignorado) {
            // mantem a ultima lista local
        }
        try {
            Sincronizacao.baixarContasPagar(this);
        } catch (Exception ignorado) {
            // mantem a ultima lista local
        }
    }

    private void sincronizar() {
        if (sincronizando || isFinishing()) {
            return;
        }
        sincronizando = true;

        new Thread(() -> {
            try {
                Sincronizacao.baixarResumoFinanceiro(this);
                Sincronizacao.baixarContasReceber(this);
                Sincronizacao.baixarContasPagar(this);
            } catch (Sincronizacao.ErroApi e) {
                if (e.resposta.status == 401) {
                    runOnUiThread(() -> Sessao.tratarSessaoExpirada(this, e.resposta));
                    sincronizando = false;
                    return;
                }
            } catch (Exception ignorado) {
                // mantem o cache anterior
            }
            sincronizando = false;
            runOnUiThread(() -> {
                if (!isFinishing()) {
                    recarregar();
                }
            });
        }).start();
    }
}

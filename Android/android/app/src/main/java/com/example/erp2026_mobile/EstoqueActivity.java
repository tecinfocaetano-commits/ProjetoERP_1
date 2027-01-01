package com.example.erp2026_mobile;

import android.app.AlertDialog;
import android.view.View;
import android.widget.EditText;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Posicao de estoque dos produtos.
 *
 * <p>A lista vem do cache local, preenchido pela sincronizacao. Quando ha
 * rede, a tela atualiza o cache sozinha na primeira exibicao. F3: tocar em um
 * produto permite registrar um movimento (E/S/A/I) online pela API, com
 * confirmacao e tratamento de erro; depois do sucesso o cache e atualizado.
 */
public class EstoqueActivity extends BaseListaActivity {

    private volatile List<EstoqueLocal> produtos = new ArrayList<>();
    private boolean sincronizando;
    private boolean sincronizouNestaVisita;
    private boolean enviandoMovimento;

    @Override
    protected int layoutId() {
        return R.layout.activity_estoque;
    }

    @Override
    protected String titulo() {
        return "Estoque";
    }

    @Override
    protected String textoVazio() {
        return "Nenhum produto com estoque salvo no aparelho.\n"
                + "Use ⋮ › Sincronizar dados para baixar.";
    }

    @Override
    protected int itemMenuAtual() {
        return R.id.navEstoque;
    }

    @Override
    protected void onResume() {
        sincronizouNestaVisita = false;
        super.onResume();
    }

    @Override
    protected void aoPublicar() {
        if (!sincronizouNestaVisita && Conectividade.temRede(this)) {
            sincronizouNestaVisita = true;
            sincronizar();
        }
    }

    @Override
    protected List<String> buscar() throws Exception {
        BancoLocal banco = BancoLocal.get(this);

        // Primeira carga (cache vazio): espera o download para nao abrir vazio.
        if (banco.contarEstoque() == 0 && Conectividade.temRede(this)) {
            try {
                Sincronizacao.baixarEstoque(this);
            } catch (Exception ignorado) {
                // segue com o que existe localmente
            }
        }

        List<EstoqueLocal> locais = banco.listarEstoque();
        List<String> itens = new ArrayList<>();
        for (EstoqueLocal item : locais) {
            itens.add(item.resumo());
        }
        produtos = locais;
        return itens;
    }

    @Override
    protected void aoSelecionarItem(int posicao, String texto) {
        List<EstoqueLocal> atual = produtos;
        if (posicao < 0 || posicao >= atual.size()) {
            return;
        }
        final EstoqueLocal produto = atual.get(posicao);
        AlertDialog.Builder builder = new AlertDialog.Builder(this)
                .setTitle("Estoque")
                .setMessage(texto)
                .setNegativeButton("Fechar", null);
        if (produto.idServidor != null && produto.idServidor > 0) {
            builder.setMessage(texto
                    + "\n\nDeseja registrar um movimento para este produto?");
            builder.setPositiveButton("Movimento", (dialog, which) -> abrirMovimento(produto));
        } else {
            builder.setMessage(texto + "\n\nProduto sem vínculo com o servidor.");
        }
        builder.show();
    }

    private void abrirMovimento(final EstoqueLocal produto) {
        final long produtoId = produto.idServidor == null ? 0 : produto.idServidor;
        if (produtoId <= 0) {
            Toast.makeText(this, "Produto sem vínculo com o servidor.",
                    Toast.LENGTH_LONG).show();
            return;
        }

        View view = getLayoutInflater().inflate(R.layout.dialog_movimento_estoque, null);
        final EditText tipo = view.findViewById(R.id.editTextTipoMovimento);
        final EditText quantidade = view.findViewById(R.id.editTextQuantidadeMovimento);
        final EditText custo = view.findViewById(R.id.editTextCustoMovimento);
        final EditText documento = view.findViewById(R.id.editTextDocumentoMovimento);
        final EditText observacao = view.findViewById(R.id.editTextObservacaoMovimento);
        tipo.setText("E");
        if (produto.precoCusto > 0) {
            custo.setText(Fmt.editavel(produto.precoCusto));
        }

        final AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("Movimento de estoque")
                .setView(view)
                .setNegativeButton("Cancelar", null)
                .setPositiveButton("Registrar", null)
                .create();
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            String sTipo = tipo.getText().toString().trim().toUpperCase(Locale.ROOT);
            double qtd;
            try {
                qtd = Fmt.decimal(quantidade.getText().toString());
            } catch (NumberFormatException e) {
                quantidade.setError("Informe uma quantidade válida.");
                return;
            }
            double custoUnitario = 0;
            String sCusto = custo.getText().toString().trim();
            if (!sCusto.isEmpty()) {
                try {
                    custoUnitario = Fmt.decimal(sCusto);
                } catch (NumberFormatException e) {
                    custo.setError("Informe um custo válido.");
                    return;
                }
            }
            String sDocumento = documento.getText().toString().trim();
            String sObservacao = observacao.getText().toString().trim();
            try {
                MovimentoEstoque.validar(produtoId, sTipo, qtd, custoUnitario,
                        sDocumento, sObservacao);
            } catch (IllegalArgumentException e) {
                Toast.makeText(EstoqueActivity.this, e.getMessage(),
                        Toast.LENGTH_LONG).show();
                return;
            }
            dialog.dismiss();
            enviarMovimento(produtoId, sTipo, qtd, custoUnitario,
                    sDocumento, sObservacao);
        });
    }

    private void enviarMovimento(final long produtoId, final String tipoMov,
                                 final double quantidade, final double custo,
                                 final String documento, final String observacao) {
        if (enviandoMovimento) {
            Toast.makeText(this, "Já existe um envio em andamento.",
                    Toast.LENGTH_SHORT).show();
            return;
        }
        enviandoMovimento = true;

        new Thread(() -> {
            try {
                final ApiClient.Result r = MovimentoEstoque.registrar(
                        produtoId, tipoMov, quantidade, custo, documento, observacao);
                if (r.ok()) {
                    try {
                        Sincronizacao.baixarEstoque(EstoqueActivity.this);
                    } catch (Exception ignorado) {
                        // o movimento ja foi gravado; a proxima sincronizacao atualiza
                    }
                    runOnUiThread(() -> {
                        enviandoMovimento = false;
                        if (isFinishing()) {
                            return;
                        }
                        Toast.makeText(EstoqueActivity.this,
                                "Movimento registrado com sucesso.",
                                Toast.LENGTH_LONG).show();
                        recarregar();
                    });
                } else {
                    runOnUiThread(() -> {
                        enviandoMovimento = false;
                        if (isFinishing()) {
                            return;
                        }
                        if (Sessao.tratarSessaoExpirada(EstoqueActivity.this, r)) {
                            return;
                        }
                        String msg = r.status == 400 ? r.mensagemErro()
                                : "Não foi possível registrar o movimento: "
                                        + r.mensagemErro();
                        Toast.makeText(EstoqueActivity.this, msg,
                                Toast.LENGTH_LONG).show();
                    });
                }
            } catch (final Exception e) {
                runOnUiThread(() -> {
                    enviandoMovimento = false;
                    if (isFinishing()) {
                        return;
                    }
                    Toast.makeText(EstoqueActivity.this,
                            "Falha de conexão.\nVerifique se a API está no ar.",
                            Toast.LENGTH_LONG).show();
                });
            }
        }).start();
    }

    private void sincronizar() {
        if (sincronizando || isFinishing()) {
            return;
        }
        sincronizando = true;

        new Thread(() -> {
            try {
                Sincronizacao.baixarEstoque(this);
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

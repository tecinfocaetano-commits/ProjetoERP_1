package com.example.erp2026_mobile;

import org.json.JSONObject;

import java.util.Locale;

/**
 * F3: movimento de estoque enviado online para {@code POST /api/estoque/movimento}.
 * As mesmas regras do {@code TEstoqueService} sao validadas aqui para dar
 * mensagem imediata; a API/Service continua sendo a fonte da verdade.
 */
public final class MovimentoEstoque {

    public static final int TAMANHO_DOCUMENTO = 50;
    public static final int TAMANHO_OBSERVACAO = 255;

    private MovimentoEstoque() { }

    public static boolean tipoValido(String tipo) {
        if (tipo == null) {
            return false;
        }
        String t = tipo.trim().toUpperCase(Locale.ROOT);
        return "E".equals(t) || "S".equals(t) || "A".equals(t) || "I".equals(t);
    }

    /** Valida os dados digitados; lanca IllegalArgumentException com a mensagem ao usuario. */
    public static void validar(long produtoId, String tipo, double quantidade,
                               double custoUnitario, String documento, String observacao) {
        if (produtoId <= 0) {
            throw new IllegalArgumentException("Selecione um produto para a movimentação.");
        }
        if (!tipoValido(tipo)) {
            throw new IllegalArgumentException("Tipo de movimentação inválido (use E, S, A ou I).");
        }
        if (quantidade <= 0) {
            throw new IllegalArgumentException("A quantidade deve ser maior que zero.");
        }
        if (custoUnitario < 0) {
            throw new IllegalArgumentException("O custo unitário não pode ser negativo.");
        }
        if (documento != null && documento.trim().length() > TAMANHO_DOCUMENTO) {
            throw new IllegalArgumentException("O documento deve ter no máximo "
                    + TAMANHO_DOCUMENTO + " caracteres.");
        }
        if (observacao != null && observacao.trim().length() > TAMANHO_OBSERVACAO) {
            throw new IllegalArgumentException("A observação deve ter no máximo "
                    + TAMANHO_OBSERVACAO + " caracteres.");
        }
    }

    /** Corpo JSON do POST /api/estoque/movimento. */
    public static String json(long produtoId, String tipo, double quantidade,
                              double custoUnitario, String documento,
                              String observacao) throws Exception {
        JSONObject o = new JSONObject();
        o.put("produto_id", produtoId);
        o.put("tipo", tipo == null ? "" : tipo.trim().toUpperCase(Locale.ROOT));
        o.put("quantidade", quantidade);
        o.put("custo_unitario", custoUnitario);
        o.put("documento", documento == null ? "" : documento.trim());
        o.put("observacao", observacao == null ? "" : observacao.trim());
        return o.toString();
    }

    /** Envia o movimento; devolve a resposta crua da API para a tela tratar. */
    public static ApiClient.Result registrar(long produtoId, String tipo,
                                             double quantidade, double custoUnitario,
                                             String documento, String observacao)
            throws Exception {
        validar(produtoId, tipo, quantidade, custoUnitario, documento, observacao);
        return ApiClient.post("/api/estoque/movimento",
                json(produtoId, tipo, quantidade, custoUnitario, documento, observacao));
    }
}

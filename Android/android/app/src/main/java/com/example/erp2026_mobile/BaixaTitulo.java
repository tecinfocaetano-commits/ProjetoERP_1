package com.example.erp2026_mobile;

import org.json.JSONObject;

/**
 * F3: baixa total ou parcial de um titulo (conta a receber/a pagar) enviada
 * online para {@code POST /api/financeiro/receber/:id/baixa} ou
 * {@code /api/financeiro/pagar/:id/baixa}. O valor zero pede ao Service a
 * baixa do saldo em aberto (valor + juros + multa - valor pago).
 */
public final class BaixaTitulo {

    private BaixaTitulo() { }

    public static String caminho(boolean receber, long id) {
        return "/api/financeiro/" + (receber ? "receber" : "pagar")
                + "/" + id + "/baixa";
    }

    /** Valida os dados digitados; lanca IllegalArgumentException com a mensagem ao usuario. */
    public static void validar(long id, double valorPago, double juros, double multa) {
        if (id <= 0) {
            throw new IllegalArgumentException("ID do título inválido.");
        }
        if (valorPago < 0) {
            throw new IllegalArgumentException("O valor da baixa não pode ser negativo.");
        }
        if (juros < 0) {
            throw new IllegalArgumentException("Os juros não podem ser negativos.");
        }
        if (multa < 0) {
            throw new IllegalArgumentException("A multa não pode ser negativa.");
        }
    }

    /** Corpo JSON da baixa (valor_pago, juros e multa). */
    public static String json(double valorPago, double juros, double multa) throws Exception {
        JSONObject o = new JSONObject();
        o.put("valor_pago", valorPago);
        o.put("juros", juros);
        o.put("multa", multa);
        return o.toString();
    }

    /** Envia a baixa; devolve a resposta crua da API para a tela tratar. */
    public static ApiClient.Result registrar(boolean receber, long id,
                                             double valorPago, double juros,
                                             double multa) throws Exception {
        validar(id, valorPago, juros, multa);
        return ApiClient.post(caminho(receber, id), json(valorPago, juros, multa));
    }
}

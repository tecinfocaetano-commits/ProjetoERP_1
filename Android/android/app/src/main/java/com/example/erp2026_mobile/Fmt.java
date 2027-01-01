package com.example.erp2026_mobile;

import java.text.NumberFormat;
import java.util.Locale;

/**
 * Formatacao de valores no padrao brasileiro (pt-BR).
 */
public final class Fmt {

    private static final Locale BR = new Locale("pt", "BR");

    private Fmt() { }

    /** 1234.5 -> "R$ 1.234,50" */
    public static String moeda(double valor) {
        NumberFormat nf = NumberFormat.getCurrencyInstance(BR);
        return nf.format(valor);
    }

    /** 20.0 -> "20" | 9.5 -> "9,5" | 9.456 -> "9,46" */
    public static String quantidade(double valor) {
        if (valor == Math.rint(valor)) {
            return String.format(BR, "%.0f", valor);
        }
        return String.format(BR, "%.2f", valor);
    }

    /** Remove espaços de preenchimento vindos do banco (CHAR(n)). */
    public static String limpar(String texto) {
        return texto == null ? "" : texto.trim();
    }

    /**
     * Converte um numero digitado pelo usuario: aceita "1234,56", "1.234,56",
     * "1234.56" e "R$ 10,00". Lanca NumberFormatException quando vazio/invalido.
     */
    public static double decimal(String texto) {
        if (texto == null) {
            throw new NumberFormatException("vazio");
        }
        String t = texto.trim().replace("R$", "").replace(" ", "");
        if (t.isEmpty()) {
            throw new NumberFormatException("vazio");
        }
        boolean temVirgula = t.indexOf(',') >= 0;
        boolean temPonto = t.indexOf('.') >= 0;
        if (temVirgula && temPonto) {
            // Formato pt-BR completo: ponto separa milhar e virgula e decimal.
            t = t.replace(".", "").replace(',', '.');
        } else if (temVirgula) {
            t = t.replace(',', '.');
        }
        return Double.parseDouble(t);
    }

    /** Valor para preencher um campo de edicao (ex.: 1234.5 -> "1234,50"). */
    public static String editavel(double valor) {
        return String.format(BR, "%.2f", valor);
    }

    /** Monta "Cidade/UF" ignorando as partes vazias. */
    public static String cidadeUf(String cidade, String uf) {
        String c = limpar(cidade);
        String u = limpar(uf);
        if (c.isEmpty()) {
            return u;
        }
        if (u.isEmpty()) {
            return c;
        }
        return c + "/" + u;
    }
}

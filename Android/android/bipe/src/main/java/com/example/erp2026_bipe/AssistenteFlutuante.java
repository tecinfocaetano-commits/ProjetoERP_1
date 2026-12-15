package com.example.erp2026_bipe;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.InputType;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONObject;

import java.util.Locale;

/**
 * Icone flutuante do Assistente IA no Bipe.
 *
 * <p>Pode ser arrastado; a posicao fica salva por tela nas preferencias locais.
 * Ao tocar, pergunta e chama {@code POST /api/assistente/perguntar} (modo
 * local/simulado do ERP, sem token externo).
 */
public final class AssistenteFlutuante {

    private static final String PREFS = "assistente_ia";
    private static final String TAG = "btnAssistenteIAFlutuante";
    private static final int TAMANHO_DP = 44;
    private static final int MARGEM_DP = 12;

    private AssistenteFlutuante() { }

    public static void instalar(final Activity atividade, final String tela) {
        final ViewGroup raiz = atividade.findViewById(android.R.id.content);
        if (raiz == null || raiz.findViewWithTag(TAG) != null) {
            return;
        }

        final int tamanho = dp(atividade, TAMANHO_DP);
        final TextView botao = new TextView(atividade);
        botao.setTag(TAG);
        botao.setText("IA");
        botao.setTextColor(Color.WHITE);
        botao.setTextSize(14);
        botao.setTypeface(null, Typeface.BOLD);
        botao.setGravity(Gravity.CENTER);
        GradientDrawable fundo = new GradientDrawable();
        fundo.setColor(Color.rgb(33, 150, 243));
        fundo.setCornerRadius(tamanho / 2f);
        botao.setBackground(fundo);
        botao.setElevation(dp(atividade, 6));

        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(tamanho, tamanho);
        lp.gravity = Gravity.TOP | Gravity.START;
        raiz.addView(botao, lp);

        final SharedPreferences pref = atividade.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        raiz.post(() -> {
            int x = pref.getInt(chave(tela, "x"), -1);
            int y = pref.getInt(chave(tela, "y"), -1);
            int maxX = Math.max(0, raiz.getWidth() - tamanho);
            int maxY = Math.max(0, raiz.getHeight() - tamanho);
            if (x < 0 || x > maxX) x = Math.max(0, maxX - dp(atividade, MARGEM_DP));
            if (y < 0 || y > maxY) y = Math.max(0, maxY - dp(atividade, MARGEM_DP + 56));
            botao.setX(x);
            botao.setY(y);
        });

        botao.setOnTouchListener(new View.OnTouchListener() {
            private float deslocamentoX;
            private float deslocamentoY;
            private float inicioX;
            private float inicioY;
            private boolean movendo;

            @Override
            public boolean onTouch(View v, MotionEvent evento) {
                switch (evento.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        deslocamentoX = evento.getRawX() - botao.getX();
                        deslocamentoY = evento.getRawY() - botao.getY();
                        inicioX = evento.getRawX();
                        inicioY = evento.getRawY();
                        movendo = false;
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        float nx = evento.getRawX() - deslocamentoX;
                        float ny = evento.getRawY() - deslocamentoY;
                        int maxX = Math.max(0, raiz.getWidth() - tamanho);
                        int maxY = Math.max(0, raiz.getHeight() - tamanho);
                        nx = Math.max(0, Math.min(nx, maxX));
                        ny = Math.max(0, Math.min(ny, maxY));
                        botao.setX(nx);
                        botao.setY(ny);
                        if (Math.abs(evento.getRawX() - inicioX) > dp(atividade, 6)
                                || Math.abs(evento.getRawY() - inicioY) > dp(atividade, 6)) {
                            movendo = true;
                        }
                        return true;
                    case MotionEvent.ACTION_UP:
                        if (movendo) {
                            pref.edit()
                                    .putInt(chave(tela, "x"), Math.round(botao.getX()))
                                    .putInt(chave(tela, "y"), Math.round(botao.getY()))
                                    .apply();
                        } else {
                            abrirPergunta(atividade, tela);
                        }
                        return true;
                    default:
                        return false;
                }
            }
        });
    }

    private static String chave(String tela, String sufixo) {
        return (tela == null ? "TELA" : tela) + "_" + sufixo;
    }

    private static int dp(Context contexto, int valor) {
        return Math.round(valor * contexto.getResources().getDisplayMetrics().density);
    }

    private static void abrirPergunta(final Activity atividade, final String tela) {
        final EditText entrada = new EditText(atividade);
        entrada.setHint("Ex.: quanto vendi hoje? orcamentos pendentes? mapa 12?");
        entrada.setInputType(InputType.TYPE_CLASS_TEXT);
        new AlertDialog.Builder(atividade)
                .setTitle("Assistente IA (" + tela + ")")
                .setView(entrada)
                .setPositiveButton("Perguntar",
                        (d, w) -> perguntar(atividade, tela, entrada.getText().toString()))
                .setNegativeButton("Fechar", null)
                .show();
    }

    private static void perguntar(final Activity atividade, final String tela, String pergunta) {
        final String texto = pergunta == null ? "" : pergunta.trim();
        if (texto.isEmpty()) {
            Toast.makeText(atividade, "Digite uma pergunta.", Toast.LENGTH_SHORT).show();
            return;
        }
        new Thread(() -> {
            try {
                JSONObject corpo = new JSONObject();
                corpo.put("tela", tela);
                corpo.put("pergunta", texto);
                ApiClient.Result r = ApiClient.post("/api/assistente/perguntar", corpo.toString());
                if (r.status == 401) {
                    Sessao.encerrar(atividade);
                    Intent i = new Intent(atividade, LoginActivity.class);
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
                    atividade.startActivity(i);
                    atividade.finish();
                    return;
                }
                final String mensagem;
                if (r.ok()) {
                    JSONObject j = new JSONObject(r.body);
                    String resposta = j.optString("resposta", "");
                    String intencao = j.optString("intencao", "");
                    double confianca = j.optDouble("confianca", 0);
                    mensagem = resposta + "\n\n(intencao=" + intencao
                            + " confianca=" + String.format(Locale.getDefault(), "%.2f", confianca)
                            + ")";
                } else {
                    mensagem = "Falha ao consultar o assistente (" + r.status + ").";
                }
                atividade.runOnUiThread(() -> new AlertDialog.Builder(atividade)
                        .setTitle("Assistente IA")
                        .setMessage(mensagem)
                        .setPositiveButton("OK", null)
                        .setNeutralButton("Nova pergunta",
                                (d, w) -> abrirPergunta(atividade, tela))
                        .show());
            } catch (Exception e) {
                atividade.runOnUiThread(() -> Toast.makeText(atividade,
                        "Sem conexao com o servidor.", Toast.LENGTH_LONG).show());
            }
        }).start();
    }
}

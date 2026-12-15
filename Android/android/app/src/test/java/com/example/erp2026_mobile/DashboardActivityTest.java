package com.example.erp2026_mobile;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Application;
import android.content.Context;
import android.content.Intent;
import android.view.MenuItem;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.fakes.RoboMenu;

/**
 * Navegacao do dashboard (F8): cards financeiros abrem o Financeiro e a
 * consulta online de clientes deixa de ser tela orfa (acessivel pelo menu).
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class DashboardActivityTest {

    private Application contexto;

    @Before
    public void preparar() {
        contexto = RuntimeEnvironment.getApplication();
        contexto.getSharedPreferences("erp2026", Context.MODE_PRIVATE).edit().clear().commit();
        contexto.getSharedPreferences("erp2026_config", Context.MODE_PRIVATE).edit().clear().commit();
        Configuracao.definirEmpresaAtual(contexto, "1");
        Sessao.guardar(contexto, "token-teste", "Teste");
        ApiClient.setBaseUrl("");
    }

    @After
    public void encerrar() {
        Sessao.encerrar(contexto);
        ApiClient.setBaseUrl("");
        ApiClient.setToken("");
    }

    @Test
    public void cardFaturamentoAbreFinanceiro() {
        DashboardActivity tela =
                Robolectric.buildActivity(DashboardActivity.class).create().get();

        assertNotNull(tela.findViewById(R.id.cardFaturamento));
        tela.findViewById(R.id.cardFaturamento).performClick();

        Intent destino = shadowOf(tela).getNextStartedActivity();
        assertNotNull(destino);
        assertEquals(FinanceiroActivity.class.getName(),
                destino.getComponent().getClassName());
    }

    @Test
    public void cardsAReceberEPagarAbremFinanceiro() {
        DashboardActivity tela =
                Robolectric.buildActivity(DashboardActivity.class).create().get();

        assertNotNull(tela.findViewById(R.id.cardAReceber));
        tela.findViewById(R.id.cardAReceber).performClick();
        Intent receber = shadowOf(tela).getNextStartedActivity();
        assertNotNull(receber);
        assertEquals(FinanceiroActivity.class.getName(),
                receber.getComponent().getClassName());

        assertNotNull(tela.findViewById(R.id.cardAPagar));
        tela.findViewById(R.id.cardAPagar).performClick();
        Intent pagar = shadowOf(tela).getNextStartedActivity();
        assertNotNull(pagar);
        assertEquals(FinanceiroActivity.class.getName(),
                pagar.getComponent().getClassName());
    }

    @Test
    public void menuConsultaClientesAbreTelaOnline() {
        DashboardActivity tela =
                Robolectric.buildActivity(DashboardActivity.class).create().get();

        RoboMenu menu = new RoboMenu(tela);
        assertTrue(tela.onCreateOptionsMenu(menu));
        MenuItem item = menu.findItem(R.id.action_consultar_clientes);
        assertNotNull("Item de consulta de clientes deve existir no menu", item);

        assertTrue(shadowOf(tela).clickMenuItem(R.id.action_consultar_clientes));
        Intent destino = shadowOf(tela).getNextStartedActivity();
        assertNotNull(destino);
        assertEquals(ConsultarClientesActivity.class.getName(),
                destino.getComponent().getClassName());
    }
}

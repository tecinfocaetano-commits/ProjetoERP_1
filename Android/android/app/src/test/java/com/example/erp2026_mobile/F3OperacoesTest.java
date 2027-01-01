package com.example.erp2026_mobile;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;
import static org.robolectric.Shadows.shadowOf;

import android.app.AlertDialog;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.os.Looper;
import android.view.View;
import android.widget.EditText;

import org.json.JSONObject;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowAlertDialog;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.reflect.Field;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Testes da F3 Android: movimento de estoque e baixa de titulo enviados
 * online para a API, campos novos do cache local, migracao v4 -> v5 e os
 * dialogos de acao das telas Estoque e Financeiro.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class F3OperacoesTest {

    private Context contexto;
    private ServerSocket servidor;
    private Thread threadServidor;

    private final List<String> chamadas = Collections.synchronizedList(new ArrayList<String>());
    private final Map<String, Integer> status = Collections.synchronizedMap(new HashMap<String, Integer>());
    private final Map<String, String> corpos = Collections.synchronizedMap(new HashMap<String, String>());
    private final Map<String, String> requisicoes = Collections.synchronizedMap(new HashMap<String, String>());

    @Before
    public void preparar() throws Exception {
        contexto = RuntimeEnvironment.getApplication();
        fecharBanco();
        contexto.deleteDatabase(ErpDbHelper.NOME_BANCO);
        contexto.getSharedPreferences("erp2026", Context.MODE_PRIVATE).edit().clear().commit();
        contexto.getSharedPreferences("erp2026_config", Context.MODE_PRIVATE).edit().clear().commit();
        Configuracao.definirEmpresaAtual(contexto, "1");
        Sessao.guardar(contexto, "token-teste", "Teste");
        ApiClient.setToken("token-teste");
        ApiClient.setBaseUrl("");

        chamadas.clear();
        status.clear();
        corpos.clear();
        requisicoes.clear();

        servidor = new ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"));
        threadServidor = new Thread(this::lacoServidor, "servidor-falso-f3");
        threadServidor.setDaemon(true);
        threadServidor.start();
        ApiClient.setBaseUrl("http://127.0.0.1:" + servidor.getLocalPort());
    }

    @After
    public void encerrar() throws Exception {
        if (servidor != null) {
            servidor.close();
            servidor = null;
        }
        if (threadServidor != null) {
            threadServidor.join(2000);
            threadServidor = null;
        }
        fecharBanco();
        contexto.deleteDatabase(ErpDbHelper.NOME_BANCO);
        ApiClient.setBaseUrl("");
        ApiClient.setToken("");
        Sessao.encerrar(contexto);
    }

    // ------------------------------------------------------------------
    // Helpers de negocio
    // ------------------------------------------------------------------

    @Test
    public void formataEConverteDecimais() {
        assertEquals(1234.56, Fmt.decimal("1.234,56"), 0.001);
        assertEquals(1234.56, Fmt.decimal("1234,56"), 0.001);
        assertEquals(1234.56, Fmt.decimal("1234.56"), 0.001);
        assertEquals(10.50, Fmt.decimal("R$ 10,50"), 0.001);
        assertEquals("10,50", Fmt.editavel(10.5));
        try {
            Fmt.decimal("   ");
            fail("vazio deve falhar");
        } catch (NumberFormatException esperado) {
            // ok
        }
    }

    @Test
    public void movimentoValidaAsMesmasRegrasDoService() {
        MovimentoEstoque.validar(5, "e", 2, 10, "DOC", "obs");
        MovimentoEstoque.validar(5, "S", 0.5, 0, "", "");

        try {
            MovimentoEstoque.validar(0, "E", 1, 0, "", "");
            fail("produto invalido deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("Selecione um produto"));
        }
        try {
            MovimentoEstoque.validar(5, "X", 1, 0, "", "");
            fail("tipo invalido deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("Tipo de movimentação"));
        }
        try {
            MovimentoEstoque.validar(5, "E", 0, 0, "", "");
            fail("quantidade zero deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("quantidade"));
        }
        try {
            MovimentoEstoque.validar(5, "E", 1, -1, "", "");
            fail("custo negativo deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("custo"));
        }
        try {
            MovimentoEstoque.validar(5, "E", 1, 0, repetir('D', 51), "");
            fail("documento longo deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("documento"));
        }
        try {
            MovimentoEstoque.validar(5, "E", 1, 0, "", repetir('O', 256));
            fail("observacao longa deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("observação"));
        }
    }

    @Test
    public void baixaAceitaTotalParcialEValidaNegativos() throws Exception {
        assertEquals("/api/financeiro/receber/7/baixa", BaixaTitulo.caminho(true, 7));
        assertEquals("/api/financeiro/pagar/9/baixa", BaixaTitulo.caminho(false, 9));
        BaixaTitulo.validar(7, 0, 0, 0);
        BaixaTitulo.validar(7, 50, 2.5, 1.0);

        try {
            BaixaTitulo.validar(0, 10, 0, 0);
            fail("id invalido deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("ID"));
        }
        try {
            BaixaTitulo.validar(7, -1, 0, 0);
            fail("valor negativo deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("valor da baixa"));
        }
        try {
            BaixaTitulo.validar(7, 10, -1, 0);
            fail("juros negativo deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("juros"));
        }
        try {
            BaixaTitulo.validar(7, 10, 0, -1);
            fail("multa negativa deve falhar");
        } catch (IllegalArgumentException e) {
            assertTrue(e.getMessage().contains("multa"));
        }
    }

    // ------------------------------------------------------------------
    // Envio online (POST) + tratamento de erro
    // ------------------------------------------------------------------

    @Test
    public void movimentoEnviaPostComCorpoCorreto() throws Exception {
        json("POST", "/api/estoque/movimento", 201,
                "{\"id\":15,\"message\":\"Movimento registrado com sucesso\"}");

        ApiClient.Result r = MovimentoEstoque.registrar(5, "e", 2.5, 10.25,
                "NF 10", "Compra");

        assertTrue(r.ok());
        assertTrue(chamadas.contains("POST /api/estoque/movimento"));
        String enviado = requisicoes.get("POST /api/estoque/movimento");
        assertNotNull(enviado);
        assertTrue(enviado.contains("\"produto_id\":5"));
        assertTrue(enviado.contains("\"tipo\":\"E\""));
        assertTrue(enviado.contains("\"quantidade\":2.5"));
        assertTrue(enviado.contains("\"custo_unitario\":10.25"));
        assertTrue(enviado.contains("\"documento\":\"NF 10\""));
        assertTrue(enviado.contains("\"observacao\":\"Compra\""));
        assertEquals(0, BancoLocal.get(contexto).contarPendentes());
    }

    @Test
    public void baixaEnviaPostParaReceberEPagar() throws Exception {
        json("POST", "/api/financeiro/receber/7/baixa", 200,
                "{\"message\":\"Baixa registrada com sucesso\",\"id\":7,\"status\":\"A\","
                        + "\"valor_pago\":50.0,\"juros\":2.5,\"multa\":1.0,\"saldo\":60.0}");
        json("POST", "/api/financeiro/pagar/9/baixa", 400,
                "{\"error\":\"O valor da baixa não pode ser maior que o saldo em aberto (R$ 100,00).\"}");

        ApiClient.Result r = BaixaTitulo.registrar(true, 7, 50, 2.5, 1.0);
        assertTrue(r.ok());
        String enviado = requisicoes.get("POST /api/financeiro/receber/7/baixa");
        assertNotNull(enviado);
        JSONObject corpo = new JSONObject(enviado);
        assertEquals(50.0, corpo.getDouble("valor_pago"), 0.001);
        assertEquals(2.5, corpo.getDouble("juros"), 0.001);
        assertEquals(1.0, corpo.getDouble("multa"), 0.001);

        ApiClient.Result erro = BaixaTitulo.registrar(false, 9, 500, 0, 0);
        assertFalse(erro.ok());
        assertEquals(400, erro.status);
        assertTrue(erro.mensagemErro().contains("saldo em aberto"));
        assertEquals(0, BancoLocal.get(contexto).contarPendentes());
    }

    // ------------------------------------------------------------------
    // Cache local / migracao
    // ------------------------------------------------------------------

    @Test
    public void sincronizacaoGuardaSaldoJurosMultaECustoNoCache() throws Exception {
        json("GET", "/api/estoque",
                "[{\"id\":1,\"codigo\":\"P1\",\"descricao\":\"Produto A\",\"quantidade\":7.0,"
                        + "\"estoque_minimo\":2.0,\"estoque_maximo\":20.0,\"preco_custo\":12.5,"
                        + "\"valor_estoque\":87.5}]");
        json("GET", "/api/financeiro/receber",
                "[{\"id\":10,\"cliente\":\"Cliente A\",\"descricao\":\"Parcela 1\","
                        + "\"valor\":100.0,\"vencimento\":\"10/11/2026\",\"status\":\"A\","
                        + "\"valor_pago\":40.0,\"juros\":5.0,\"multa\":2.0,\"saldo\":67.0}]");
        json("GET", "/api/financeiro/pagar",
                "[{\"id\":20,\"fornecedor\":\"Fornecedor A\",\"descricao\":\"Compra\","
                        + "\"valor\":200.0,\"vencimento\":\"15/11/2026\"}]");

        assertEquals(1, Sincronizacao.baixarEstoque(contexto));
        assertEquals(1, Sincronizacao.baixarContasReceber(contexto));
        assertEquals(1, Sincronizacao.baixarContasPagar(contexto));

        BancoLocal banco = BancoLocal.get(contexto);
        EstoqueLocal estoque = banco.listarEstoque().get(0);
        assertEquals(12.5, estoque.precoCusto, 0.001);
        assertEquals(7.0, estoque.quantidade, 0.001);

        ContaLocal receber = banco.listarContasReceber().get(0);
        assertEquals("A", receber.status);
        assertEquals(67.0, receber.saldo, 0.001);
        assertEquals(40.0, receber.valorPago, 0.001);
        assertEquals(5.0, receber.juros, 0.001);
        assertEquals(2.0, receber.multa, 0.001);
        assertTrue(receber.resumo(true).contains("Saldo:"));
        assertTrue(receber.resumo(true).contains("A RECEBER"));

        ContaLocal pagar = banco.listarContasPagar().get(0);
        assertEquals("A", pagar.status);
        assertEquals(200.0, pagar.saldo, 0.001);
        assertEquals(0.0, pagar.valorPago, 0.001);
        assertFalse(pagar.resumo(false).contains("Saldo:"));
        assertTrue(pagar.resumo(false).contains("A PAGAR"));
    }

    @Test
    public void migracaoV4ParaV5AdicionaColunasEPreservaSaldo() {
        SQLiteDatabase db = SQLiteDatabase.openOrCreateDatabase(":memory:", null);
        try {
            db.execSQL("CREATE TABLE estoque_local (id INTEGER PRIMARY KEY AUTOINCREMENT, "
                    + "empresa TEXT NOT NULL DEFAULT '', id_servidor INTEGER NOT NULL, "
                    + "codigo TEXT, descricao TEXT, quantidade REAL NOT NULL DEFAULT 0, "
                    + "estoque_minimo REAL NOT NULL DEFAULT 0, valor_estoque REAL NOT NULL DEFAULT 0, "
                    + "atualizado_em INTEGER NOT NULL DEFAULT 0)");
            db.execSQL("CREATE TABLE conta_receber_local (id INTEGER PRIMARY KEY AUTOINCREMENT, "
                    + "empresa TEXT NOT NULL DEFAULT '', id_servidor INTEGER NOT NULL, "
                    + "pessoa_nome TEXT, descricao TEXT, valor REAL NOT NULL DEFAULT 0, "
                    + "vencimento TEXT, status TEXT, atualizado_em INTEGER NOT NULL DEFAULT 0)");
            db.execSQL("CREATE TABLE conta_pagar_local (id INTEGER PRIMARY KEY AUTOINCREMENT, "
                    + "empresa TEXT NOT NULL DEFAULT '', id_servidor INTEGER NOT NULL, "
                    + "pessoa_nome TEXT, descricao TEXT, valor REAL NOT NULL DEFAULT 0, "
                    + "vencimento TEXT, status TEXT, atualizado_em INTEGER NOT NULL DEFAULT 0)");
            db.execSQL("INSERT INTO estoque_local (empresa,id_servidor,codigo,descricao,quantidade) "
                    + "VALUES ('1',1,'P1','Produto',3)");
            db.execSQL("INSERT INTO conta_receber_local (empresa,id_servidor,pessoa_nome,descricao,valor,status) "
                    + "VALUES ('1',10,'Cliente','Parcela',100,'A')");
            db.execSQL("INSERT INTO conta_pagar_local (empresa,id_servidor,pessoa_nome,descricao,valor,status) "
                    + "VALUES ('1',20,'Fornecedor','Compra',200,'A')");

            ErpDbHelper helper = new ErpDbHelper(contexto);
            helper.onUpgrade(db, 4, 5);

            assertEquals(0.0, colunaDouble(db, "estoque_local", "preco_custo", 1), 0.001);
            assertEquals(100.0, colunaDouble(db, "conta_receber_local", "saldo", 10), 0.001);
            assertEquals(0.0, colunaDouble(db, "conta_receber_local", "valor_pago", 10), 0.001);
            assertEquals(200.0, colunaDouble(db, "conta_pagar_local", "saldo", 20), 0.001);
            assertTrue(temColuna(db, "conta_receber_local", "juros"));
            assertTrue(temColuna(db, "conta_receber_local", "multa"));
            assertTrue(temColuna(db, "conta_pagar_local", "juros"));
            assertTrue(temColuna(db, "conta_pagar_local", "multa"));
        } finally {
            db.close();
        }
    }

    @Test
    public void telaEstoqueOfereceMovimentoNoClique() throws Exception {
        BancoLocal banco = BancoLocal.get(contexto);
        EstoqueLocal produto = new EstoqueLocal();
        produto.idServidor = 5L;
        produto.codigo = "P1";
        produto.descricao = "Produto A";
        produto.quantidade = 3;
        produto.estoqueMinimo = 1;
        produto.precoCusto = 12.5;
        banco.substituirEstoqueServidor(Collections.singletonList(produto));

        EstoqueActivity tela = Robolectric.buildActivity(EstoqueActivity.class).create().get();
        List<String> itens = tela.buscar();
        assertEquals(1, itens.size());

        tela.aoSelecionarItem(0, itens.get(0));
        AlertDialog detalhe = ShadowAlertDialog.getLatestAlertDialog();
        assertNotNull(detalhe);
        assertEquals("Movimento", detalhe.getButton(AlertDialog.BUTTON_POSITIVE).getText().toString());
        detalhe.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
        shadowOf(Looper.getMainLooper()).idle();

        AlertDialog form = ShadowAlertDialog.getLatestAlertDialog();
        assertNotNull(form);
        View qtd = form.findViewById(R.id.editTextQuantidadeMovimento);
        assertNotNull(qtd);
        EditText tipo = form.findViewById(R.id.editTextTipoMovimento);
        assertNotNull(tipo);
        assertEquals("E", tipo.getText().toString());
        EditText custo = form.findViewById(R.id.editTextCustoMovimento);
        assertNotNull(custo);
        assertEquals("12,50", custo.getText().toString());
    }

    @Test
    public void telaFinanceiroOfereceBaixaNoClique() throws Exception {
        BancoLocal banco = BancoLocal.get(contexto);
        ContaLocal receber = new ContaLocal();
        receber.idServidor = 10L;
        receber.pessoaNome = "Cliente A";
        receber.descricao = "Parcela 1";
        receber.valor = 100;
        receber.saldo = 67;
        receber.juros = 5;
        receber.multa = 2;
        receber.vencimento = "10/11/2026";
        receber.status = "A";
        banco.substituirContasReceberServidor(Collections.singletonList(receber));
        banco.salvarResumoFinanceiro(0, 0, 67, 0);

        FinanceiroActivity tela = Robolectric.buildActivity(FinanceiroActivity.class).create().get();
        List<String> itens = tela.buscar();
        assertEquals(1, itens.size());

        tela.aoSelecionarItem(0, itens.get(0));
        AlertDialog detalhe = ShadowAlertDialog.getLatestAlertDialog();
        assertNotNull(detalhe);
        assertEquals("Dar baixa", detalhe.getButton(AlertDialog.BUTTON_POSITIVE).getText().toString());
        detalhe.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
        shadowOf(Looper.getMainLooper()).idle();

        AlertDialog form = ShadowAlertDialog.getLatestAlertDialog();
        assertNotNull(form);
        EditText valor = form.findViewById(R.id.editTextValorBaixa);
        assertNotNull(valor);
        assertEquals("67,00", valor.getText().toString());
        EditText juros = form.findViewById(R.id.editTextJurosBaixa);
        assertNotNull(juros);
        assertEquals("5,00", juros.getText().toString());
        EditText multa = form.findViewById(R.id.editTextMultaBaixa);
        assertNotNull(multa);
        assertEquals("2,00", multa.getText().toString());
    }

    // ------------------------------------------------------------------
    // Utilidades
    // ------------------------------------------------------------------

    private static String repetir(char c, int n) {
        StringBuilder sb = new StringBuilder(n);
        for (int i = 0; i < n; i++) {
            sb.append(c);
        }
        return sb.toString();
    }

    private static boolean temColuna(SQLiteDatabase db, String tabela, String coluna) {
        Cursor c = db.rawQuery("PRAGMA table_info(" + tabela + ")", null);
        try {
            while (c.moveToNext()) {
                if (coluna.equals(c.getString(c.getColumnIndexOrThrow("name")))) {
                    return true;
                }
            }
            return false;
        } finally {
            c.close();
        }
    }

    private static double colunaDouble(SQLiteDatabase db, String tabela, String coluna, long idServidor) {
        Cursor c = db.rawQuery("SELECT " + coluna + " FROM " + tabela
                + " WHERE id_servidor = " + idServidor, null);
        try {
            assertTrue(c.moveToFirst());
            return c.getDouble(0);
        } finally {
            c.close();
        }
    }

    // ------------------------------------------------------------------
    // Servidor falso (HTTP/1.1 minimo sobre ServerSocket)
    // ------------------------------------------------------------------

    private void lacoServidor() {
        ServerSocket atual = servidor;
        while (atual != null && !atual.isClosed()) {
            try (Socket conexao = atual.accept()) {
                conexao.setSoTimeout(5000);
                atender(conexao);
            } catch (IOException e) {
                if (atual.isClosed()) {
                    return;
                }
            }
        }
    }

    private void atender(Socket conexao) throws IOException {
        InputStream entrada = conexao.getInputStream();
        String linha = lerLinha(entrada);
        if (linha == null || linha.isEmpty()) {
            return;
        }
        String[] partes = linha.split(" ");
        if (partes.length < 2) {
            responder(conexao, 400, "{\"error\":\"Requisicao invalida\"}");
            return;
        }
        String metodo = partes[0];
        String caminho = partes[1];

        Map<String, String> cabecalhos = new HashMap<>();
        String cabecalho;
        while ((cabecalho = lerLinha(entrada)) != null && !cabecalho.isEmpty()) {
            int separador = cabecalho.indexOf(':');
            if (separador > 0) {
                cabecalhos.put(cabecalho.substring(0, separador).trim().toLowerCase(Locale.ROOT),
                        cabecalho.substring(separador + 1).trim());
            }
        }

        int tamanho = 0;
        String comprimento = cabecalhos.get("content-length");
        if (comprimento != null) {
            try {
                tamanho = Integer.parseInt(comprimento);
            } catch (NumberFormatException ignorado) {
                tamanho = 0;
            }
        }
        byte[] corpo = new byte[tamanho];
        int lidos = 0;
        while (lidos < tamanho) {
            int n = entrada.read(corpo, lidos, tamanho - lidos);
            if (n < 0) {
                break;
            }
            lidos += n;
        }

        String chave = metodo + " " + caminho;
        chamadas.add(chave);
        if (lidos > 0) {
            requisicoes.put(chave, new String(corpo, 0, lidos, StandardCharsets.UTF_8));
        }

        Integer codigo = status.get(chave);
        if (codigo == null) {
            responder(conexao, 404, "{\"error\":\"Rota nao configurada: " + chave + "\"}");
            return;
        }
        responder(conexao, codigo, corpos.get(chave));
    }

    private void json(String metodo, String caminho, String corpo) {
        json(metodo, caminho, 200, corpo);
    }

    private void json(String metodo, String caminho, int codigo, String corpo) {
        status.put(metodo + " " + caminho, codigo);
        corpos.put(metodo + " " + caminho, corpo);
    }

    private static void responder(Socket conexao, int codigo, String corpo) throws IOException {
        byte[] bytes = (corpo == null ? "" : corpo).getBytes(StandardCharsets.UTF_8);
        String cabecalho = "HTTP/1.1 " + codigo + " " + motivo(codigo) + "\r\n"
                + "Content-Type: application/json; charset=UTF-8\r\n"
                + "Content-Length: " + bytes.length + "\r\n"
                + "Connection: close\r\n\r\n";
        OutputStream saida = conexao.getOutputStream();
        saida.write(cabecalho.getBytes(StandardCharsets.US_ASCII));
        saida.write(bytes);
        saida.flush();
    }

    private static String motivo(int codigo) {
        switch (codigo) {
            case 200:
                return "OK";
            case 201:
                return "Created";
            case 400:
                return "Bad Request";
            case 401:
                return "Unauthorized";
            case 404:
                return "Not Found";
            default:
                return "OK";
        }
    }

    private static String lerLinha(InputStream entrada) throws IOException {
        ByteArrayOutputStream linha = new ByteArrayOutputStream();
        int b;
        while ((b = entrada.read()) >= 0) {
            if (b == '\n') {
                break;
            }
            if (b != '\r') {
                linha.write(b);
            }
        }
        if (b < 0 && linha.size() == 0) {
            return null;
        }
        return new String(linha.toByteArray(), StandardCharsets.US_ASCII);
    }

    private void fecharBanco() throws Exception {
        Field campoInstancia = BancoLocal.class.getDeclaredField("instancia");
        campoInstancia.setAccessible(true);
        BancoLocal banco = (BancoLocal) campoInstancia.get(null);
        if (banco == null) {
            return;
        }
        Field campoHelper = BancoLocal.class.getDeclaredField("helper");
        campoHelper.setAccessible(true);
        Object helper = campoHelper.get(banco);
        if (helper instanceof SQLiteOpenHelper) {
            ((SQLiteOpenHelper) helper).close();
        }
        campoInstancia.set(null, null);
    }
}

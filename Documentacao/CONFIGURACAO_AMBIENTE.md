# Configuração por variáveis de ambiente

O ERP 2026 não guarda mais caminho do banco nem segredo JWT no código.
Desktop e API leem a configuração do ambiente do processo, então o mesmo
executável roda em desenvolvimento e em produção sem recompilar.

## Banco de dados (Desktop e API)

| Variável | Padrão | Observação |
|---|---|---|
| `ERP_DB_HOST` | vazio | Vazio usa a conexão local do Firebird. Em servidor, use o IP/nome da máquina do Firebird. |
| `ERP_DB_PATH` | `<pasta do exe>\..\..\Banco\dados.fdb` | Caminho do `.FDB`. Aceita caminho absoluto ou relativo. |
| `ERP_DB_USER` | `SYSDBA` | Usuário do Firebird. |
| `ERP_DB_PASSWORD` | `masterkey` | Senha do Firebird. **Não versionar a senha real.** |
| `ERP_DB_PORT` | `3050` | Porta do Firebird (só é usada quando `ERP_DB_HOST` não está vazio). |

O padrão do caminho é calculado a partir da pasta do executável:
`Desktop\bin` e `API\bin` apontam para `Banco\dados.fdb` na raiz do
projeto. Isso mantém o desenvolvimento funcionando sem variáveis e evita
o caminho absoluto de uma máquina específica.

## API REST

| Variável | Padrão | Observação |
|---|---|---|
| `ERP_JWT_SECRET` | segredo de desenvolvimento | Chave HMAC-SHA256 dos tokens. Mínimo de 32 caracteres em produção. |
| `ERP_JWT_EXPIRACAO_HORAS` | `8` | Validade do token, limitada a 1..720 horas. |
| `ERP_AMBIENTE` | vazio | `producao` ou `production` ativa as travas de produção. |
| `ERP_PRODUCAO` | vazio | `1` é equivalente a `ERP_AMBIENTE=producao`. |
| `ERP_API_POOL` | `8` | Conexões simultâneas com o Firebird, limitada a 2..64. |

Com `ERP_AMBIENTE=producao` (ou `ERP_PRODUCAO=1`) e sem
`ERP_JWT_SECRET` forte, a API **não inicia**: imprime o erro e sai com
código 2. Em desenvolvimento, sem a variável, ela sobe com o segredo
padrão e imprime um aviso no `stderr`.

## Emissão fiscal (Desktop)

| Variável | Observação |
|---|---|
| `ERP_NFE_CERT` | Caminho do certificado A1 (`.pfx`) usado na validação/emissão. |
| `ERP_NFE_SENHA` | Senha do certificado. Evite deixar em script versionado. |
| `ERP_FB_BIN` | Pasta `bin` do Firebird para `gbak` (backup/restauração). |

### Configuração fiscal no banco (tabela `CONFIGURACAO`)

A partir do marco 3.67 a tela de NF-e **e o PDV** leem a configuração
fiscal da tabela `CONFIGURACAO`, sem recompilar e sem caminho fixo no
código. As chaves são lidas da empresa da sessão; se não existirem, vale
a linha global (`EMPRESA_ID IS NULL`).

| Chave | Valor | Observação |
|---|---|---|
| `NFE_CERTIFICADO` | caminho do `.pfx` | Certificado A1 usado na emissão/validação. |
| `NFE_AMBIENTE` | `1` ou `2` | `1` = produção, `2` = homologação. |
| `NFE_MODO` | `REAL` | Só `REAL` desliga o modo simulado. Qualquer outro valor (ou a ausência da chave) mantém a simulação. |
| `NFCE_ID_CSC` | código do CSC | Exigido pela SEFAZ na NFC-e. |
| `NFCE_CSC` | código de segurança | Exigido pela SEFAZ na NFC-e. |

**A senha do certificado não fica no banco** — o aplicativo pergunta com
`InputQuery` no momento da emissão/validação. Guardar a senha no banco
exigiria criptografia da chave, que ainda não existe no ERP.

Exemplo de cadastro (pela tela *Sistema > Configurações*):

```sql
INSERT INTO CONFIGURACAO (EMPRESA_ID, CHAVE, VALOR, DESCRICAO)
VALUES (1, 'NFE_CERTIFICADO', 'C:\certificados\empresa.pfx', 'Certificado A1'),
       (1, 'NFE_AMBIENTE', '2', 'Homologacao'),
       (1, 'NFE_MODO', 'REAL', 'Emissao real'),
       (1, 'NFCE_ID_CSC', 'C0000000000000000000000000000000000000000000', 'Id do CSC'),
       (1, 'NFCE_CSC', 'CSC0000000000000000000000000000000000000', 'CSC');
```

Sem essas chaves o ERP continua funcionando em **modo simulado** — nada é
enviado à SEFAZ.

## Assistente de IA (opcional)

Por padrão o assistente funciona em **modo SIMULADO/local**: o matching por
palavras e as consultas whitelisted (por `EMPRESA_ID`) rodam dentro do ERP,
sem nenhuma chamada externa e sem token. O provedor LLM externo é **opcional**
e só é acionado quando `IA_MODO=LLM` com URL e modelo configurados.

Configuração na tabela `CONFIGURACAO` (empresa ou global) ou variáveis de
ambiente (a variável de ambiente tem precedência):

| Chave (`CONFIGURACAO`) | Variável de ambiente | Padrão | Observação |
|---|---|---|---|
| `IA_MODO` | `ERP_IA_MODO` | `SIMULADO` | `LLM` (ou `EXTERNO`) ativa o provedor externo. Qualquer outro valor mantém o modo local/simulado. |
| `IA_LLM_URL` | `ERP_IA_LLM_URL` | vazio | URL completa do endpoint compatível com OpenAI Chat Completions (ex.: `https://api.openai.com/v1/chat/completions`). |
| `IA_LLM_MODELO` | `ERP_IA_LLM_MODELO` | vazio | Nome do modelo no provedor (ex.: `gpt-4o-mini`). |
| `IA_LLM_CHAVE` | `ERP_IA_LLM_CHAVE` | vazio | Chave/API token do provedor; opcional para servidores locais sem autenticação. **Nunca commitar/versionar.** |
| `IA_LLM_TIMEOUT_MS` | `ERP_IA_LLM_TIMEOUT_MS` | `8000` | Timeout da chamada em ms (limitado a 500..30000). |

Como funciona (seguro por desenho):

- O LLM **apenas classifica** a pergunta em uma das intenções da whitelist
  (`VENDAS_HOJE`, `FATURAMENTO_MES`, `ORCAMENTOS_PENDENTES`, `INADIMPLENTES`,
  `ESTOQUE_BAIXO`, `MAPA_PRODUTOS`); o SQL continua vindo do código, filtrado
  por `EMPRESA_ID`. O modelo não recebe permissão para gerar/executar SQL.
- A chave vai somente no header `Authorization: Bearer ...`, não é gravada em
  log, não aparece na resposta e não entra no corpo da requisição.
- Qualquer falha (timeout, HTTP de erro, JSON inválido, intenção fora da
  whitelist) faz o assistente cair automaticamente no matching local
  (`modo` da resposta volta a `SIMULADO`), sem quebrar a tela.
- Chamadas HTTPS usam OpenSSL (`libssl-3.dll`/`libcrypto-3.dll` presentes em
  `API\bin` e `Desktop\bin`). Para servidor local (ex.: Ollama) pode-se usar
  `http://127.0.0.1:.../v1/chat/completions` sem chave.

Exemplo (provedor externo OpenAI-compatível; nunca commitar a chave):

```sql
INSERT INTO CONFIGURACAO (EMPRESA_ID, CHAVE, VALOR, DESCRICAO)
VALUES (1, 'IA_MODO', 'LLM', 'Assistente IA: LLM externo'),
       (1, 'IA_LLM_URL', 'https://api.openai.com/v1/chat/completions', 'Endpoint OpenAI-compativel'),
       (1, 'IA_LLM_MODELO', 'gpt-4o-mini', 'Modelo do assistente'),
       (1, 'IA_LLM_CHAVE', 'COLOQUE_A_CHAVE_NO_SERVIDOR', 'Chave do provedor (nao versionar)');
```

Ou via ambiente no servidor:

```bat
setx ERP_IA_MODO LLM
setx ERP_IA_LLM_URL "https://api.openai.com/v1/chat/completions"
setx ERP_IA_LLM_MODELO "gpt-4o-mini"
setx ERP_IA_LLM_CHAVE "sua-chave-aqui"
```

Sem essas chaves (ou apagando `IA_MODO`) o assistente continua 100% local/simulado.

## Exemplo de produção (Windows)

Em um prompt de administrador, uma vez por máquina:

```bat
setx ERP_AMBIENTE producao
setx ERP_DB_HOST 192.168.0.10
setx ERP_DB_PATH D:\ERP\Banco\dados.fdb
setx ERP_DB_USER ERP_APP
setx ERP_DB_PASSWORD "senha-forte-do-banco"
setx ERP_DB_PORT 3050
setx ERP_JWT_SECRET "uma-chave-aleatoria-com-32-caracteres-ou-mais"
```

Abra um prompt novo depois do `setx` (ele não altera o ambiente atual) e
inicie `API\bin\ERP2026API.exe`.

Para uma sessão apenas, use `set` em vez de `setx`.

## Cuidados

- Não commitar senhas, tokens ou `.env` com valores reais. O `.gitignore`
  já bloqueia `.FDB`, `.fbk` e artefatos de build.
- O segredo JWT é a chave de todos os tokens: trocá-lo invalida as sessões
  ativas dos aplicativos Android.
- A API continua usando HTTP simples; para publicar fora da rede local,
  coloque-a atrás de um proxy HTTPS (IIS, nginx ou similar).

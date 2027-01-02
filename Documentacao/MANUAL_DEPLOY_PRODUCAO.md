# Manual de deploy e operação em produção — ERP 2026

Guia prático para colocar a API, o banco Firebird e o acesso HTTPS em
produção, com rate limiting, monitoramento, backup e rotina de atualização.
Complementa `CONFIGURACAO_AMBIENTE.md` (variáveis) e `ROADMAP_PRODUCAO.md`
(item de operação, marco 3.118).

---

## 1. Visão geral

```text
 Estações Windows (Desktop)      Celulares/tablets (Android release)
            |                                   |
            | HTTP/HTTPS conforme erp2026.ini   | HTTPS obrigatório (443)
            v                                   v
        +-----------------------------------------------+
        |  Proxy reverso TLS (IIS+ARR ou nginx)          |
        |  - certificado da empresa                       |
        |  - encaminha X-Forwarded-For / X-Forwarded-Proto|
        +-----------------------------------------------+
                            |
                            | HTTP interno 127.0.0.1:9000
                            v
        +-----------------------------------------------+
        |  API ERP 2026 (ERP2026API.exe, Windows Service) |
        |  - JWT, CORS, rate limiting, pool Firebird      |
        +-----------------------------------------------+
                            |
                            | Firebird 5 (3050, rede interna)
                            v
        +-----------------------------------------------+
        |  Servidor Firebird 5 + DADOS.FDB               |
        +-----------------------------------------------+
```

Regras de exposição:

- Publique **somente 443/TLS** para estações e celulares.
- A API na **9000** deve escutar apenas em `127.0.0.1` ou ficar bloqueada no
  firewall externo; quem fala com ela é o proxy reverso.
- O Firebird (**3050**) fica acessível somente na rede interna / pelo servidor
  da API. Não exponha o banco à internet.
- Os builds **release** do Android exigem HTTPS (`usesCleartextTraffic=false`);
  os builds **debug** aceitam HTTP local para desenvolvimento.

---

## 2. Pré-requisitos do servidor

- Windows Server (ou Windows 10/11 dedicado) com:
  - Firebird 5 Server instalado e serviço ativo;
  - pasta do ERP com `API\bin`, `Desktop\bin` e `Banco\`;
  - proxy reverso (IIS com ARR + URL Rewrite, ou nginx) com certificado TLS
    válido para o domínio (Let's Encrypt/win-acme ou certificado corporativo);
  - DNS apontando o domínio para o servidor;
  - firewall liberando 443 para as estações e a rede interna, e 3050 apenas
    para a rede interna.
- Copiar `API\bin` completo (exe + DLLs, inclusive `libssl-3.dll`/`libcrypto-3.dll`
  usados no assistente LLM).
- Definir as variáveis de ambiente **da máquina** (ou do serviço) e reiniciar
  o serviço/terminal para valerem.

---

## 3. Configuração da API

Tabela completa em `CONFIGURACAO_AMBIENTE.md`. Resumo para produção:

| Variável | Exemplo em produção | Observação |
|---|---|---|
| `ERP_AMBIENTE` | `producao` | Ativa travas de produção (JWT forte etc.). `ERP_PRODUCAO=1` equivale. |
| `ERP_JWT_SECRET` | segredo aleatório ≥ 32 caracteres | Sem ele a API **não inicia** em produção. Trocar invalida sessões ativas. |
| `ERP_JWT_EXPIRACAO_HORAS` | `8` | Validade do token (1..720). |
| `ERP_CORS_ORIGEM` | `https://erp.suaempresa.com.br` | Lista separada por vírgula; sem ela o CORS fica fechado em produção. Apps nativos não precisam de CORS; navegadores/clientes web precisam. |
| `ERP_API_PORTA` | `9000` | Porta HTTP interna. |
| `ERP_API_POOL` | `8` | Conexões simultâneas com o Firebird (2..64). Dimensione conforme concorrência. |
| `ERP_DB_HOST` | `127.0.0.1` ou IP do Firebird | Vazio = conexão local. |
| `ERP_DB_PATH` | `D:\ERP\Banco\dados.fdb` | Caminho do banco (aceita alias do `databases.conf`). |
| `ERP_DB_USER` / `ERP_DB_PASSWORD` | usuário dedicado e senha forte | **Nunca** commitar; não use `masterkey` em produção. |
| `ERP_DB_PORT` | `3050` | Porta do Firebird. |
| `ERP_RATE_LIMIT_MAX` | `300` | Requisições por IP por janela; `0` desativa. |
| `ERP_RATE_LIMIT_JANELA_SEG` | `60` | Janela em segundos (1..3600). |
| `ERP_RATE_LIMIT_LOGIN_MAX` | `20` | Limite extra de `POST /api/login` por IP na janela; `0` desativa. |
| `ERP_PROXY_CONFIAVEL` | `1` | Use `1` somente quando a API estiver atrás do proxy reverso. |

Exemplo (prompt de administrador, uma vez por máquina):

```bat
setx ERP_AMBIENTE producao
setx ERP_JWT_SECRET "uma-chave-aleatoria-com-32-caracteres-ou-mais"
setx ERP_CORS_ORIGEM "https://erp.suaempresa.com.br"
setx ERP_API_PORTA 9000
setx ERP_API_POOL 8
setx ERP_DB_HOST 127.0.0.1
setx ERP_DB_PATH "D:\ERP\Banco\dados.fdb"
setx ERP_DB_USER ERP_APP
setx ERP_DB_PASSWORD "senha-forte-do-banco"
setx ERP_DB_PORT 3050
setx ERP_RATE_LIMIT_MAX 300
setx ERP_RATE_LIMIT_JANELA_SEG 60
setx ERP_RATE_LIMIT_LOGIN_MAX 20
setx ERP_PROXY_CONFIAVEL 1
```

`setx` não altera o ambiente do processo atual: abra um prompt/serviço novo.

Observações:

- Em `API\bin\erp2026.ini` ficam os dados de conexão lidos pela API
  (`[servidor] banco_host`, `banco_caminho`, `banco_usuario`, `banco_senha`,
  `banco_porta`); a variável de ambiente tem precedência sobre o `.ini`.
- O log de inicialização mostra a configuração efetiva do rate limit
  (`Rate limit: 300 req/60s por IP; login 20 req/60s; ...`).
- Em produção, a API recusa subir com o segredo JWT padrão e avisa no
  `stderr` se o CORS ficar fechado sem `ERP_CORS_ORIGEM` ou se o rate limiting
  for desativado com `ERP_RATE_LIMIT_MAX=0`.

---

## 4. Rate limiting

Implementado em `API\src\Middleware\uMiddlewareRateLimit.pas`, registrado
como middleware global logo após o CORS:

- **Janela fixa por IP**: cada IP pode fazer até `ERP_RATE_LIMIT_MAX`
  requisições por `ERP_RATE_LIMIT_JANELA_SEG` segundos.
- **Login**: `POST /api/login` também respeita `ERP_RATE_LIMIT_LOGIN_MAX` na
  mesma janela (proteção contra força bruta), independente do limite geral.
- **Saúde isenta**: `GET /api/health` não conta e não é bloqueado, para
  monitoramento e health check do proxy/serviço.
- **Respostas permitidas** levam:
  - `X-RateLimit-Limit`: limite aplicável (geral ou login);
  - `X-RateLimit-Remaining`: requisições restantes na janela;
  - `X-RateLimit-Reset`: segundos até a janela reiniciar.
- **Bloqueio** (`429 Too Many Requests`):
  - cabeçalhos `Retry-After` e `X-RateLimit-*`;
  - corpo JSON `{"error":"Muitas requisições. Tente novamente em Ns."}`.
- **IP do cliente**: por padrão é o IP do socket (`RemoteAddress`). Com
  `ERP_PROXY_CONFIAVEL=1`, usa o **último** IP de `X-Forwarded-For` (o
  acrescentado pelo proxy confiável), depois `X-Real-IP`. Não ative essa
  confiança se a API estiver exposta diretamente — o cabeçalho poderia ser
  forjado.
- **Proxy com múltiplos saltos**: se houver CDN antes do proxy, ajuste o proxy
  para sobrescrever `X-Forwarded-For` com o IP do cliente real ou use apenas
  um proxy confiável.
- **Dimensionamento**: para uma empresa pequena, `ERP_RATE_LIMIT_MAX=300`,
  janela `60` e login `20` são ponto de partida; aumente se houver muitos
  usuários atrás do mesmo NAT. Monitore respostas 429 nos logs do proxy/API.
- **Desativar**: `ERP_RATE_LIMIT_MAX=0` desliga o limitador (não recomendado;
  em produção gera aviso no `stderr`).
- **Teste local**: `Scripts\testes\api_rate_limit.ps1` sobe instâncias
  temporárias na porta 9002 e valida 429, `Retry-After`, headers, isenção do
  health, limite de login e `X-Forwarded-For` confiável.

---

## 5. Proxy reverso HTTPS

Escolha **uma** opção. Em ambas, a API continua ouvindo HTTP em
`127.0.0.1:9000`; só o proxy tem o certificado TLS.

### 5.1 nginx (Windows ou Linux)

Arquivo de exemplo: `Documentacao\Exemplos\nginx-erp2026.conf`.

1. Ajuste `server_name` e os caminhos de `ssl_certificate`/`ssl_certificate_key`.
2. Recarregue o nginx (`nginx -t` e depois `nginx -s reload`).
3. Verifique de fora: `https://erp.suaempresa.com.br/api/health` deve
   devolver `{"status":"ok",...}`.

O exemplo redireciona HTTP/80 para HTTPS/443, repassa `/api/` para
`http://127.0.0.1:9000` e envia `X-Forwarded-For`, `X-Real-IP` e
`X-Forwarded-Proto`. Com `ERP_PROXY_CONFIAVEL=1` o rate limiting enxerga o IP
real do cliente.

### 5.2 IIS + ARR + URL Rewrite

Arquivo de exemplo: `Documentacao\Exemplos\iis-web.config`.

1. Instale os módulos **Application Request Routing (ARR)** e **URL Rewrite**.
2. Crie um site HTTPS (443) com o certificado da empresa apontando para uma
   pasta vazia.
3. Habilite o proxy no ARR (Server > Application Request Routing Cache >
   Server Proxy Settings > Enable proxy).
4. No site, importe/cole a regra de `iis-web.config` (ou adicione ao
   `web.config`) para reescrever `^api/(.*)` para `http://127.0.0.1:9000/api/{R:1}`.
5. Garanta que o ARR envie `X-Forwarded-For` (comportamento padrão ao ativar
   o proxy) e defina `ERP_PROXY_CONFIAVEL=1` na API.
6. Teste `https://erp.suaempresa.com.br/api/health` por fora.

### 5.3 Firewall

```powershell
# Exemplo (executar como administrador; ajuste nomes/regras):
New-NetFirewallRule -DisplayName "ERP 2026 HTTPS" -Direction Inbound -Protocol TCP -LocalPort 443 -Action Allow
# 9000 e 3050: liberar somente para 127.0.0.1/rede interna ou nao criar regra publica
```

Confira se a API não está exposta diretamente na 9000 pela internet:

```powershell
Test-NetConnection SEU_DOMINIO -Port 9000
```

---

## 6. Execução como serviço do Windows

Execute a API e o Firebird como serviços, com usuário dedicado e sem tela
aberta. Duas opções comuns:

### 6.1 NSSM (Non-Sucking Service Manager)

```bat
nssm install ERP2026API "C:\ERP\API\bin\ERP2026API.exe"
nssm set ERP2026API AppDirectory "C:\ERP\API\bin"
nssm set ERP2026API AppStdout "C:\ERP\Logs\api.out.log"
nssm set ERP2026API AppStderr "C:\ERP\Logs\api.err.log"
nssm set ERP2026API AppRotateFiles 1
nssm set ERP2026API AppRotateBytes 10485760
nssm set ERP2026API Start SERVICE_AUTO_START
nssm start ERP2026API
```

As variáveis `setx` da máquina são herdadas pelo serviço; se preferir por
serviço, use `nssm set ERP2026API AppEnvironmentExtra "ERP_AMBIENTE=producao" ...`.
`AppRotateFiles 1` com `AppRotateBytes` evita log infinito.

### 6.2 Agendador de Tarefas

- Tarefa "Ao iniciar o computador", usuário dedicado, "Executar estando o
  usuário conectado ou não", ação `API\bin\ERP2026API.exe` com pasta inicial
  `API\bin`, reiniciar em falha a cada 1 minuto.

Depois de subir, confirme:

```powershell
Invoke-RestMethod http://127.0.0.1:9000/api/health
```

Resposta esperada (HTTP 200):

```json
{"status":"ok","servico":"ERP2026API","banco":"ok","pool":"pool=8 conexoes, 1 em uso"}
```

Se o banco falhar, `/api/health` responde **503** com `"status":"erro"` e a
mensagem do banco — use isso nos alertas.

---

## 7. Monitoramento

### 7.1 Health check

- Endpoint público: `GET /api/health` (isento de JWT e rate limit).
- Verifica o banco de verdade (`SELECT 1` com renovação de socket) e informa o
  uso do pool.
- Script pronto: `Scripts\monitorar_api.ps1`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\monitorar_api.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\monitorar_api.ps1 -Url https://erp.suaempresa.com.br/api/health -TimeoutSec 10 -LimitePoolPercentual 80
```

Códigos de saída do script:

| Código | Significado | Ação |
|---|---|---|
| `0` | API ok, banco ok e pool abaixo do limite de alerta | Nada |
| `1` | API fora do ar, timeout, JSON inválido ou `status`/`banco` != `ok` | Verificar serviço, Firebird, firewall e logs |
| `2` | API ok, mas uso do pool ≥ `LimitePoolPercentual` (padrão 80%) | Avaliar aumento de `ERP_API_POOL`, consultas lentas ou travamentos |

Agende o script no Agendador de Tarefas (ex.: a cada 5 minutos) e ligue a
saída a um alerta por e-mail/Telegram/ferramenta de monitoramento. Um
monitor externo (UptimeRobot, Zabbix, Grafana, etc.) pode chamar diretamente
`GET /api/health` esperando HTTP 200 e `status=ok`.

### 7.2 Logs e auditoria

- API: `stdout`/`stderr` (via NSSM/Tarefa) guardam o log de inicialização,
  avisos de configuração e erros inesperados; faça rotação por tamanho.
- Proxy: mantenha o access log (nginx/IIS) com status HTTP, IP e tempo; picos
  de **429** indicam limite de rate limit (ajuste ou investigue abuso), picos
  de **401** podem indicar tentativa de força bruta ou token expirado.
- Banco/negócio: a tabela `LOG_SISTEMA` recebe a auditoria das escritas
  (empresa, usuário, tabela, operação, registro, dados antes/depois). Backups
  periódicos já preservam esse histórico.
- Firebird: monitore espaço em disco, arquivos `firebird.log` e o serviço.

### 7.3 Alertas recomendados

- `/api/health` diferente de 200/`status=ok` por 2 verificações seguidas.
- Pool ≥ 80% por alguns minutos (`monitorar_api.ps1` retorna 2).
- Disco livre do banco/backup abaixo do limite operacional.
- Falha do backup automático (`Backup`/`BACKUP` ausente ou com erro).
- Aumento anormal de 429/401/5xx no proxy.

---

## 8. Backup, restauração e atualização

### 8.1 Backup

- Use a tela **Sistema > Backup** (F15) ou `gbak -b -g` agendado; mantenha
  cópias fora do servidor (outro disco/nuvem) e teste a restauração
  periodicamente.
- Backup do banco deve ocorrer antes de qualquer atualização de versão ou
  migração de schema.

### 8.2 Atualização de versão (checklist)

1. Avise os usuários e pare o serviço da API (`nssm stop ERP2026API` ou
   equivalente).
2. Faça backup do banco (`gbak`/tela de backup) e copie `API\bin`,
   `Desktop\bin` e scripts da versão atual.
3. Publique os novos binários e, se houver, execute as migrações SQL/scripts
   de banco documentadas no release.
4. Inicie a API e confira `http://127.0.0.1:9000/api/health` (200, banco ok).
5. Valide pelo proxy `https://erp.suaempresa.com.br/api/health`.
6. Rode `Scripts\testes\api_todos.ps1` (9 smokes) e, se aplicável, os testes
   de operação `api_cors.ps1` / `api_rate_limit.ps1`.
7. Libere os usuários e acompanhe logs/health por alguns minutos.
8. Em caso de falha, pare a API, restaure os binários e o backup anterior e
   suba novamente.

---

## 9. Checklist de go-live

- [ ] Firebird 5 como serviço, `DADOS.FDB` em disco redundante, backup testado.
- [ ] Usuário/senha do banco fortes (sem `masterkey`), gravados só no
      ambiente/`erp2026.ini` do servidor (nunca no repositório).
- [ ] `ERP_AMBIENTE=producao` e `ERP_JWT_SECRET` forte (≥ 32 caracteres).
- [ ] `ERP_CORS_ORIGEM` definido (ou vazio de propósito, CORS fechado).
- [ ] `ERP_PROXY_CONFIAVEL=1` somente se atrás de proxy reverso confiável.
- [ ] Proxy HTTPS testado por fora (`/api/health` 200); portas 9000/3050
      fechadas para a internet.
- [ ] Rate limiting ativo (`ERP_RATE_LIMIT_*`) e testado com
      `api_rate_limit.ps1` em instância temporária ou ambiente de teste.
- [ ] Monitoramento agendado (`monitorar_api.ps1` ou monitor externo) com
      alertas configurados.
- [ ] Rotação de logs (API e proxy) e espaço em disco monitorado.
- [ ] APK Android **release** gerado apontando para o domínio HTTPS.
- [ ] Desktop configurado no `erp2026.ini` com IP/porta da API conforme a
      rede (e proxy HTTPS se aplicável).
- [ ] Procedimento de backup/restauração e de atualização conhecido pela
      equipe.

---

## 10. Problemas comuns

| Sintoma | Causa provável | Ação |
|---|---|---|
| `429` com `Retry-After` | Limite por IP excedido (ou login) | Aguardar a janela, ajustar `ERP_RATE_LIMIT_MAX`/`ERP_RATE_LIMIT_LOGIN_MAX` ou investigar abuso |
| Todos os clientes recebem 429 juntos | Proxy não envia `X-Forwarded-For` ou `ERP_PROXY_CONFIAVEL` está vazio | Configure o cabeçalho no proxy e `ERP_PROXY_CONFIAVEL=1` |
| `401 Token não informado/inválido` | Token expirado ou `ERP_JWT_SECRET` alterado | Fazer login novamente nos apps/desktop; planeje trocas de segredo |
| `/api/health` 503 com `banco` de erro | Firebird parado, credenciais/caminho errados ou rede | Conferir serviço Firebird, `ERP_DB_*`, firewall 3050 e `firebird.log` |
| Pool esgotado / lentidão | Muitas requisições simultâneas ou consultas presas | Aumentar `ERP_API_POOL` (até 64), revisar rede/banco e horários de pico |
| API não inicia em produção | `ERP_JWT_SECRET` ausente/curto | Definir segredo ≥ 32 caracteres ou corrigir `ERP_AMBIENTE` |
| Android release não conecta | URL HTTP sem TLS | Publicar via HTTPS e gerar APK apontando para `https://...` |
| CORS bloqueando navegador | Origem fora de `ERP_CORS_ORIGEM` ou variável vazia em produção | Incluir a origem exata (esquema + domínio + porta) na lista |

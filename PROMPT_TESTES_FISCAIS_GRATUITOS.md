# PROMPT — Testes fiscais gratuitos (sem MEI, sem SEFAZ) — ERP 2026

> Entregável: qualquer agente deve conseguir executar, sozinho, uma bateria de
> testes fiscais **locais e gratuitos**, o mais próxima da realidade que o
> ambiente permite, e ao final registrar as melhorias futuras de NFS-e e de
> nota de entrada. **Não é homologação real**: nada é enviado à SEFAZ.

Copie este arquivo como instrução de trabalho. Não é necessário conhecimento
prévio do projeto além dos comandos e regras abaixo.

---

## 0. Regras de ouro (não negociáveis)

1. **Nunca enviar nada à SEFAZ.** Mantenha `NFE_MODO=SIMULADO` (ou a chave
   ausente, que já vale como simulado). `NFE_AMBIENTE=2` apenas deixa o XML
   com `tpAmb=2` (homologação); **não** configure `NFE_MODO=REAL`.
2. **Não usar dados de terceiros.** Não pegue CNPJ, IE, e-CNPJ ou CSC de
   ninguém "emprestado", nem em homologação. O CNPJ/IE de demonstração do
   banco (`00000000000191` / `111111111111`) é suficiente para a simulação.
3. **Pedido de teste: `1003` (`PV-TESTE-5`).** Não use `3581` /
   `CEN-FISCAL-01` (cenário do outro agente: talão 533 / mapa 1014).
4. **Não commitar** certificados (`.pfx`, `.p12`), senhas,
   `Desktop\bin\nfe\*` nem `tmp_shots/`. Certificados ficam **fora** do repo.
5. **Não tocar** em `Android\android\pdv\**`, `Android\android\bipe\**`,
   `HistoricoActivity.java`, `API\src\Rotas\uRotasPDV.pas` ou
   `Android\android\settings.gradle`. O `:pdv` **já está** em
   `Scripts\build_pdv.bat`, no CI/bateria e nos docs (marco 3.91, usuário
   autorizou em 21/11) — não precisa mais pedir licença para incluí-lo,
   mas não edite o código dele sem pedido específico.
6. **Comunicação:** ler e escrever `Documentacao\COMUNICACAO_AGENTES.md` no
   início e no fim do bloco, antes de mexer em arquivo compartilhado e antes
   de parar/reiniciar a API na porta 9000. Deixar recado mesmo que seja
   "sem novidades".
7. **Não prometer o que não existe:** o PDF gerado localmente é DANFE/cupom
   **off-line, sem protocolo de autorização**. Cupom NFC-e autorizado exige
   certificado ICP-Brasil, CSC e dados fiscais reais — hoje indisponíveis.

---

## 1. Pré-requisitos

| Item | Valor / comando |
|---|---|
| Repositório | `C:\Users\Charles\Documents\ProjetoERP_1` |
| Desktop | `Desktop\bin\ERP2026.exe` (compilado com `-dACBR`, já configurado no `.lpi`). Se faltar: `Scripts\build_desktop.bat` |
| Firebird 5 | `C:\Program Files\Firebird\Firebird_5_0\isql.exe`, usuário `SYSDBA`, senha `masterkey`, banco `Banco\dados.fdb` |
| Login do ERP | `admin` / `admin123` |
| Certificado local | `C:\certificados\teste.pfx`, senha `teste123` (gerado por `Scripts\gerar_certificado_teste.ps1`) |
| Certificado vencido | `Scripts\gerar_certificado_teste.ps1 -Vencido` (grava `C:\certificados\teste_vencido.pfx`, fora do repo) |
| Schemas | `Desktop\bin\schemas` (já presentes) |

Os certificados acima são **autoassinados**: servem para assinar e validar o
XML localmente. **Nenhum deles é aceito pela SEFAZ, nem em homologação.**
Não importe o `.pfx` no armazenamento do Windows e não o copie para o repo.

---

## 2. Conferir a configuração fiscal (somente leitura)

```sql
-- salve como temp/config_fiscal.sql e rode com:
-- isql Banco\dados.fdb -user SYSDBA -password masterkey -ch UTF8 -i temp\config_fiscal.sql -q
SELECT EMPRESA_ID, CHAVE, VALOR
FROM CONFIGURACAO
WHERE CHAVE LIKE 'NFE_%' OR CHAVE LIKE 'NFCE_%'
ORDER BY CHAVE;
```

Hoje **não há** chaves `NFE_*`/`NFCE_*` na `CONFIGURACAO`: isso é correto para
a simulação (o padrão do `TACBrHelper` é `FAmbiente=2` e
`FModoSimulado=True`). Se encontrar `NFE_MODO=REAL`, anote o valor original,
troque para `SIMULADO` apenas durante a bateria e **restaure no final**. Se
encontrar `NFE_AMBIENTE=1`, troque para `2` e restaure depois — nunca deixe
`REAL` ligado sem certificado ICP-Brasil.

Não crie coluna/tabela/estado novo para "homologação": a decisão do projeto
é reutilizar `CONFIGURACAO` (`NFE_AMBIENTE=2` + `NFE_MODO=REAL` liga;
`NFE_MODO=SIMULADO` desliga).

---

## 3. Bateria (execute em ordem)

### 3.1 Suíte desktop — cobre NFC-e e importação de XML

```bat
cd /d C:\Users\Charles\Documents\ProjetoERP_1
Scripts\run_tests.bat
```

Esperado: `Total: 491 | Passou: 491 | Falhou: 0`.

Testes relevantes dentro dela:
- `TestNFeGerarNFCe` — emissão simulada de NFC-e (`GerarNFCe` →
  `GerarSimulada`, sem envio);
- `TestNFeDestinatarioOpcionalNFCe` — na NFC-e (modelo 65) o destinatário é
  opcional; na NF-e (55) endereço é obrigatório; a validação local de NFC-e
  usa `IdCSC`/`CSC` fictícios (`ID-TESTE`/`CSC-TESTE`) apenas em memória;
- `TestImportarXmlNotaEntrada` — XML com prefixo de namespace, fornecedor por
  CNPJ, produto por código, NCM/CFOP/CST/quantidade conferidos, chave
  duplicada recusada e auditoria `XML_FISCAL/IMPORTACAO_XML`;
- `TestNFeCertificadoPeriodoValido` — período do certificado (válido, vencido,
  ainda não válido, limite do vencimento e ausência de validade);
- testes de CC-e, inutilização, manifestação e DANFE (a "baixa" e a geração
  de XML da rotina fiscal).

### 3.2 Assinar e validar um XML de NF-e real (modelo 55, `tpAmb=2`)

```bat
Scripts\validar_nfe.bat 1003 C:\certificados\teste.pfx teste123
```

Esperado (exit code `0`):

```
OK
Numero=5
Serie=1
Chave=<44 dígitos>
Motivo=XML assinado e validado localmente (não enviado à SEFAZ)
```

Artefatos em `Desktop\bin\nfe\`: `validacao_1003.txt` e `<chave>-nfe.xml`.
O XML é um documento 4.00 completo, assinado e validado contra os schemas —
é o teste local mais próximo da realidade. **Não tem protocolo da SEFAZ.**

> **Validade do certificado (marco 3.120):** o validador agora recusa
> certificado vencido, ainda não válido, com senha incorreta ou ausente, sem
> assinar o XML. Para conferir a recusa, gere um `.pfx` vencido fora do repo
> com `powershell -ExecutionPolicy Bypass -File Scripts\gerar_certificado_teste.ps1 -Vencido`
> e rode `Scripts\validar_nfe.bat 1003 C:\certificados\teste_vencido.pfx teste123`
> (deve sair com `ERRO=Certificado digital vencido em ...` e exit code `1`).
> O smoke `Scripts\testes\fiscal_certificado.ps1` cobre os 6 casos
> (NF-e válido/vencido/senha incorreta/arquivo ausente e NFC-e
> válido/vencido) com certificados temporários e restaura os artefatos.

### 3.3 Gerar o PDF (DANFE off-line)

```bat
Desktop\bin\ERP2026.exe --danfe=<chave de 44 dígitos>
```

Esperado: `Desktop\bin\nfe\danfe_<chave>.txt` com `OK: DANFE gerado...` e o
arquivo `<chave>-nfe.pdf`. Para o XML do passo 3.2 isso é um **DANFE de NF-e
modelo 55**; o mesmo comando atende o cupom (modelo 65) quando o XML salvo
é de NFC-e.

Para assinar e validar localmente um XML de **NFC-e** (modelo 65,
`tpAmb=2`), sem enviar à SEFAZ:

```bat
Scripts\validar_nfce.bat 1003 C:\certificados\teste.pfx teste123
```

Esperado (exit code `0`): `Desktop\bin\nfe\validacao_nfce_1003.txt` com
`OK`, `Numero`, `Serie`, `Chave` (44 dígitos, modelo 65) e `Motivo=XML
assinado e validado localmente (não enviado à SEFAZ)`, e o XML
`<chave>-nfe.xml` em `Desktop\bin\nfe\`. Sem CSC/IdCSC informados, a
validação local usa `ID-TESTE`/`CSC-TESTE` fictícios apenas em memória;
também aceita `--idcsc`/`--csc` ou `ERP_NFCE_ID_CSC`/`ERP_NFCE_CSC`.
`--validar-nfce=todos` grava `validacao_nfce_todos.txt`. Nada é enviado
à SEFAZ; o cupom autorizado continua dependendo de homologação real.

### 3.4 Venda no PDV desktop (pagamento + NFC-e simulada)

1. Abra `Desktop\bin\ERP2026.exe`, entre com `admin`/`admin123`.
2. Vá em **PDV**, escolha produto, forma de pagamento (ex.: Dinheiro),
   finalize a venda.
3. Com `NFE_MODO=SIMULADO`, `TACBrHelper.GerarNFCe` chama `GerarSimulada`:
   não há XML schema-válido, não há protocolo e **não é gerado PDF de cupom**
   nesse modo (o PDF do PDV desktop só sai de NFC-e autorizada). Isso é
   comportamento esperado, não falha.
4. Anote o número da venda e o recibo/cupom de tela como evidência.

### 3.5 Importar XML de nota de entrada (manual)

1. Use o XML assinado do passo 3.2 ou um XML de exemplo com `<infNFe>` e
   `mod=55` (o teste 3.1 contém um modelo com namespace prefixado).
2. No ERP: **Fiscal > NF-e > Importar XML**, selecione o arquivo.
3. Esperado: `NOTA_ENTRADA` criada como **Aberta**, fornecedor localizado pelo
   CNPJ do `<emit>`, itens com `cProd`/`xProd`/`NCM`/`CFOP`/`CST_ICMS`/
   quantidade/valor, total igual a `ICMSTot/vNF`, auditoria
   `XML_FISCAL/IMPORTACAO_XML` e recusa de chave repetida numa 2ª importação.
4. O parser aceita BOM e prefixos de namespace (`nfe:`, `ns2:`). Além de
   `infNFe` (modelo 55/65), desde o marco 3.122 aceita NFS-e nacional
   (`infNFSe`) e XML municipal legado de NFS-e/RPS (`InfNfse`/`infNFS-e`,
   `InfRps`/`Rps`, `InfDeclaracaoPrestacaoServico`, `DPS`/`infDPS`), com
   provedor `MUNICIPAL`/`SIGCORP`/`BETA`/`NACIONAL`, item de serviço sem
   NCM/CFOP/estoque e rastro `TIPO_DOCUMENTO`/`PROVEDOR` em
   `IMPORTACAO_XML_ITEM`. Desde o marco 3.123 (migração 027) a importação
   também persiste `NOTA_ENTRADA.TIPO_DOCUMENTO`/`PROVEDOR` e
   `NOTA_ENTRADA_ITEM.TIPO`/`CODIGO_SERVICO`/`MUNICIPIO_ID`/
   `MUNICIPIO_IBGE`/`ALIQUOTA_ISS`/`VALOR_ISS` (item `SERVICO` sem estoque
   ou custo, município resolvido por `CIDADE.CODIGO_IBGE` e ISS calculado
   pela alíquota quando ausente); a edição manual preserva esses metadados.

### 3.6 Saúde da API (opcional, não é fiscal)

```bat
Scripts\testes\api_todos.ps1
```

Esperado: `API-TODOS CONCLUIDO: 9 smokes OK` e `GET /api/health` com
`"status":"ok"` **e** `"banco":"ok"`. Se o banco falhar, o health deve
devolver HTTP 503 (foi justamente o fix feito no pool/health).

---

## 4. Relatório do agente (modelo curto)

```
Data/hora:
Commit/PID da API:
Suíte desktop: 497/497
validação local 1003 (NF-e): OK / chave ...
validação local 1003 (NFC-e): OK / chave ...
DANFE: <caminho do PDF>
Importação de XML: NOTA_ENTRADA id=..., itens=..., duplicata recusada sim/não
API: 9 smokes OK, health banco=ok
git status: nenhum certificado/PDF/tmp_shots commitado
Limitações encontradas:
```

---

## 5. NFS-e de prefeitura — geração off-line CONCLUÍDA no marco 3.92

> Já entregue (22/11): preferências `NFSE_*`, DPS nacional 1.01 em
> `NFSE_MODO=SIMULADO` (sem certificado/assinatura/envio), tabela
> `NOTA_SAIDA_SERVICO`, retenções, auditoria e dedupe.Para conferir, rode
> `Scripts\run_tests.bat` e veja os 9 testes `TestNFSe*` e os 3 testes
> `Test*NFS_e*` do parser/importação (suíte 400/400). O XSD oficial está em
> `Schemas\NFSe\1.01` e é copiado por `Scripts\preparar_nfse.bat`.
> **Concluído no 3.93:** tela resumida de nota de serviço e NFS-e no parser
> da nota de entrada. **Concluído no 3.122:** parser municipal legado
> ABRASF/Sigcorp/Beta (RPS/InfDeclaracaoPrestacaoServico/InfNfse/infNFS-e),
> com item sem estoque e rastro de tipo/provedor. **Concluído no 3.123:**
> persistência de `TIPO_DOCUMENTO`/`PROVEDOR` e dos campos de serviço
> (`TIPO`, `CODIGO_SERVICO`, `MUNICIPIO_ID`/`MUNICIPIO_IBGE`,
> `ALIQUOTA_ISS`/`VALOR_ISS`) na nota de entrada (migração 027), com
> exposição aditiva em `GET /api/notas/entrada(/:id)` a partir do 3.124.
> **Ainda é plano:** emissão com protocolo, adapters Sigcorp/Beta e
> integração homologada.

Motivo: nota de serviço está em alta e, a partir de 2026, o padrão nacional
de NFS-e passou a ser exigido (confirmar prazos específicos no portal oficial
/ com o contador). Ainda assim existem prefeituras com emissor próprio
(exemplos citados pelo usuário: **Sigcorp**, **Beta**).

Plano proposto:

1. **Preferências** na mesma tela *Sistema > Configurações*, reaproveitando
   `CONFIGURACAO` (empresa antes da linha global, sem estado redundante):
   - `NFSE_PROVEDOR` — **Código do provedor** (ex.: `SIGCORP`, `BETA`,
     `NACIONAL`, `OUTRO`);
   - `NFSE_MUNICIPIO_IBGE`, `NFSE_INSCRICAO_MUNICIPAL`;
   - `NFSE_AMBIENTE` (1 produção / 2 homologação) e `NFSE_MODO`
     (`SIMULADO`/`REAL`, o mesmo padrão de NF-e/NFC-e);
   - `NFSE_SERIE`, `NFSE_RPS_SEQUENCIA`, usuário/token do provedor — **senha
     nunca em claro no banco**, seguir o padrão de pedir na hora do envio.
2. **Arquitetura**: preferir o **layout nacional** como adapter principal e
   manter adapters por provedor (Sigcorp/Beta) apenas como legado/fallback;
   um `TNFSeHelper` paralelo ao `TACBrHelper`, com `GerarRPS`,
   `Emitir`, `Consultar`, `Cancelar`, `GerarPDF`.
3. **Regras de serviço**: reter ISS (e PIS/COFINS/INSS conforme regime),
   código de serviço/CMC, município do fato gerador; **sem baixa de estoque**
   e sem contas a receber automáticas sem decisão do usuário.
4. **Auditoria**: `LOG_SISTEMA` com provedor, ambiente, chave/RPS e resultado;
   dedupe por chave + provedor.
5. **Testes locais gratuitos**: validar XML contra schemas do padrão
   nacional/adapter com token fictício, sem envio; estender a suíte sem
   quebrar os 397 testes atuais.

---

## 6. Melhoria da nota de entrada para serviços e notas de prefeitura

**Implementado até o marco 3.125:**
- 3.93: NFS-e nacional 1.01 (`infNFSe`, provedor `NACIONAL`) no parser e no
  importador, com chave interna de 43 posições e rastro em `IMPORTACAO_XML_ITEM`.
- 3.122: XML municipal legado ABRASF/Sigcorp/Beta (`InfNfse`/`infNFS-e`,
  `InfRps`/`Rps`, `InfDeclaracaoPrestacaoServico`, `DPS`/`infDPS`), provedor
  detectado pelo namespace (`MUNICIPAL`/`SIGCORP`/`BETA`), alíquota
  fracionária normalizada para percentual, ISS calculado quando ausente, data
  ISO ou DD/MM/AAAA, item de serviço sem NCM/CFOP/estoque (`MODELO='NFS'` ou
  `'RPS'`), auditoria com tipo/provedor e chave original.
- 3.123: migração aditiva 027 (`Banco\027_nota_entrada_servico.sql` + rollback)
  com `NOTA_ENTRADA.TIPO_DOCUMENTO`/`PROVEDOR` e `NOTA_ENTRADA_ITEM.TIPO`/
  `CODIGO_SERVICO`/`MUNICIPIO_ID`/`MUNICIPIO_IBGE`/`ALIQUOTA_ISS`/`VALOR_ISS`
  (índice `IX_NEI_MUNICIPIO`, `CHECK` de `TIPO`); `TNotaEntradaService`
  preenche/valida os campos, resolve `MUNICIPIO_ID` em `CIDADE` pelo
  `CODIGO_IBGE`, calcula o ISS sobre o líquido quando não informado, força
  `ATUALIZA_ESTOQUE/CUSTO='N'` em item `SERVICO` e preserva tipo/provedor/
  campos de serviço quando a tela manual salva sem esses dados; a importação
  (`TNFeImportService`) repassa os dados de NFS-e/RPS. Testes novos/ampliados:
  `TestEntradaServicoPersistencia` em `uNotasFiscaisTest.pas`, asserções das
  novas colunas em `TestImportacaoNFS_eRastro` e
  `TestImportacaoMunicipalRPSRastro` (suíte desktop 497/497).
- 3.124: a API expõe os campos de forma aditiva em `GET /api/notas/entrada`
  (`tipo_documento`, `provedor`) e `GET /api/notas/entrada/:id` (também
  `tipo`, `codigo_servico`, `municipio_id`, `municipio_ibge`, `aliquota_iss`
  e `valor_iss` em cada item); contrato anterior preservado e XML continua
  oculto. Smoke `api_f2.ps1` ampliado (valores default de NF-e e serviço
  RPS/BETA com dados de serviço); API recompilada/reiniciada (PID 2548),
  `api_todos.ps1` 9/9 OK.
- 3.125: cadastro de produto com tipo de serviço — migração aditiva 028
  (`Banco\028_produto_tipo.sql` + rollback) adiciona `PRODUTO.TIPO`
  (`'P'` produto / `'S'` serviço, default `'P'`, `CHECK` de valores e
  `CK_PRODUTO_SERV_ESTOQUE` exigindo `CONTROLA_ESTOQUE='N'` em serviço);
  `TProduto`/`TProdutoService` validam/normalizam o tipo (serviço força
  estoque `N`), persistem no INSERT/UPDATE e devolvem na busca; `uFrmProdutos`
  ganhou combo Tipo (desabilita/desmarca estoque em serviço), coluna Tipo no
  grid e carga/gravação do campo; `TestProdutoTipoServico` em
  `uCadastrosFase1Test.pas` (suíte desktop 498/498); `schema_canonico.sql`
  regenerado (701 campos, 55 tabelas, 54 generators).

**Pendências opcionais (fora do escopo fechado):**
1. **Detecção de outros documentos**: `infCTe` (CT-e), `infCFe` (CF-e) —
   não implementado.
2. **Modelo interno comum** `TNFeXml` já carrega chave, emitente
   (CNPJ/CPF/IM), data, município, código de serviço, descrição, valor,
   ISS/PIS/COFINS/INSS, alíquota e provedor; adapters dedicados por provedor
   (Sigcorp/Beta) permanecem no plano da F16.
3. **Serviços de comunicação e internet** entram como item de serviço sem
   NCM/CFOP/estoque; o cadastro de produto ganhou `TIPO='S'` com
   `CONTROLA_ESTOQUE='N'` no marco 3.125 (opcional concluído; a API ainda
   não expõe `tipo` no JSON de produto).
4. **Auditoria e dedupe**: já registra tipo/provedor em `LOG_SISTEMA` e no
   rastro; a chave interna inclui tipo/provedor, evitando colisão entre
   documentos.

---

## 7. Limites que **não** devem ser inventados como "feitos"

- Certificado autoassinado (local ou kit) **nunca** autoriza nota na SEFAZ.
- PDF local não tem protocolo e não substitui cupom autorizado.
- Homologação real exige CNPJ/IE regulares, e-CNPJ A1 ICP-Brasil,
  habilitação do contribuinte na SEFAZ e IdCSC/CSC — o usuário não tem e não
  quer usar dados de terceiros.
- O app `:pdv` não emite NFC-e na fase atual; emissão fiscal continua no
  desktop.

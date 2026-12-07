---
name: weknow-mcp
description: Instala, reinstala ou desinstala o MCP do Weknow (weknow-mcp.exe) no Claude Code, e define onde salvar os arquivos de painéis/dashboards. Use quando o usuário pedir para instalar, configurar, reconfigurar, trocar servidor/usuário ou remover o MCP do Weknow, e também quando pedir para criar ou alterar um painel ou dashboard (Weknow ou página web local).
---

# MCP do Weknow: instalar / desinstalar / painéis

## Caminhos: `<SKILL>` e `<PASTA>`

Nada aqui tem caminho fixo: a skill e a pasta do MCP podem estar em qualquer lugar, com qualquer nome.

- **`<SKILL>`**: a pasta desta skill, o "Base directory" informado quando ela é carregada. Contém este `SKILL.md` e o instalador `instalar-weknow-mcp.ps1`.
- **`<PASTA>`**: a pasta do MCP, a que contém `weknow-mcp.exe` e `_internal/`. Descubra assim, parando no primeiro que tiver `weknow-mcp.exe`:
  1. Três níveis acima de `<SKILL>` (quando a skill está dentro do projeto, em `<PASTA>/.claude/skills/weknow-mcp/`).
  2. O diretório de trabalho atual.
  3. Se nenhum tiver, **pergunte ao usuário** onde está a pasta do MCP.

  Confirme com `ls "<PASTA>/weknow-mcp.exe"`.

Nos comandos abaixo, troque `<SKILL>` e `<PASTA>` pelos caminhos encontrados, **sempre entre aspas** (podem ter espaços) e com barras `/` no Bash. Passe sempre `-PastaMcp "<PASTA>"` ao instalador.

## Regra principal: a senha nunca passa pelo chat

- **Não peça a senha** ao usuário no chat, nem a passe com `-Senha` na linha de comando.
- **Não leia** o arquivo `weknow-mcp.ini` (nem com Read, `cat`, `type`, `Get-Content`, grep etc.): ele pode conter a senha. Quem lê o arquivo é só o script.
- Se o usuário digitar a senha no chat mesmo assim, não a repita nem a use: peça que a coloque no arquivo.

## Instalar

1. **Pergunte no chat** (ferramenta de perguntas ou mensagem). Não reaproveite valores de outras sessões nem invente:
   - **URL do servidor Weknow**: ex. `http://localhost` ou `http://192.168.0.27`. O script acrescenta `/weknow` se faltar.
   - **Token da conta** (account token): GUID, normalmente entre chaves (`{xxxxxxxx-...}`). Mantenha exatamente como informado.
   - **Usuário** do Weknow.
   - **Escopo** (opcional, padrão `user` = todos os projetos; `project` = `.mcp.json` em `<PASTA>`; `local` = só `<PASTA>`).

2. **Gere o arquivo de configuração** (sem senha). Ele é criado em `<PASTA>/weknow-mcp.ini` e aberto no Bloco de Notas. Rode **pelo Bash** (no PowerShell 5.1 os argumentos podem ser corrompidos):

   ```bash
   powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL>/instalar-weknow-mcp.ps1" -PastaMcp "<PASTA>" \
     -CriarConfig -BaseUrl "<url>" -AccountToken "<token>" -Usuario "<usuario>" -Escopo <escopo>
   ```

3. **Oriente o usuário** e espere a resposta dele:
   > Abri o arquivo `weknow-mcp.ini` no Bloco de Notas. Preencha a linha `SENHA=` com a sua senha, salve (Ctrl+S), feche e me avise.

   Se o Bloco de Notas não abriu, informe o caminho completo `<PASTA>\weknow-mcp.ini`.

4. Quando o usuário avisar, **instale a partir do arquivo**:

   ```bash
   powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL>/instalar-weknow-mcp.ps1" -PastaMcp "<PASTA>" \
     -ArquivoConfig "<PASTA>/weknow-mcp.ini" -Substituir
   ```

   O script lê a senha do arquivo, nunca a imprime, testa a conexão (`wk_listar_dashboards`) **antes** de registrar e, depois de registrar, apaga a senha do arquivo. Os escopos `local` e `project` são sempre aplicados a `<PASTA>`, de onde quer que o comando seja rodado.
   - Saída `exit 2` / "Campos vazios": o usuário não salvou a senha (ou outro campo). Peça para preencher e salvar, e rode de novo.
   - Saída "Falha no teste": nada foi gravado. Mostre o erro e peça para conferir os dados (URL/token/usuário você corrige regerando o arquivo; a senha, o usuário corrige no arquivo).

5. Confirme o resultado mostrado pelo script (status `Connected`; a senha aparece como `********`). **Não rode `claude mcp get weknow` sozinho**: ele mostra a senha em texto puro. Avise que é preciso abrir uma nova sessão para as ferramentas `wk_*` aparecerem.

Alternativa sem o Claude: o usuário pode rodar o script sozinho num terminal, sem parâmetros; ele pergunta tudo, com a senha oculta:

```powershell
powershell -ExecutionPolicy Bypass -File "<SKILL>\instalar-weknow-mcp.ps1" -PastaMcp "<PASTA>"
```

## Desinstalar

Descubra o escopo sem expor a senha e remova desse escopo. Rode **dentro de `<PASTA>`** (os escopos `local` e `project` dependem da pasta):

```bash
cd "<PASTA>" && claude mcp get weknow 2>&1 | grep -E "^weknow:|Scope:|Status:"
cd "<PASTA>" && claude mcp remove weknow -s local    # ou -s user / -s project, conforme o Scope
```

Confirme com `cd "<PASTA>" && claude mcp get weknow 2>&1 | head -1` (deve responder "No MCP server named weknow"). Se a sessão atual ainda mostrar ferramentas `wk_*`, elas somem ao abrir uma nova sessão.

## Painéis e dashboards: onde salvar os arquivos

Quando o usuário pedir para criar (ou alterar) um painel ou dashboard e isso gerar arquivos locais (HTML, CSS, JS, imagens, JSON de dados, scripts que geram o painel etc.):

- **Nunca salve na raiz de `<PASTA>`.** Todos os arquivos vão em `<PASTA>/dashboards/`. Crie essa pasta se não existir.
- **Uma subpasta por painel**: `<PASTA>/dashboards/<nome-do-painel>/`.
  - `<nome-do-painel>`: curto, minúsculo, sem acentos e sem espaços, com hífens. Ex.: "Saldo de Estoque" → `saldo-estoque`; "Vendas por Região 2026" → `vendas-por-regiao-2026`.
  - Página principal: `index.html`. Separe CSS e JS em arquivos próprios (`style.css`, `app.js`) quando passarem de algumas linhas; mais de um de cada tipo vai em `css/`, `js/`, `img/`, `data/`.
  - Scripts auxiliares do painel (ex.: `.py` que gera ou atualiza o HTML) ficam na mesma subpasta.
- **Alterar um painel existente**: procure primeiro em `<PASTA>/dashboards/` e edite os arquivos da subpasta dele, em vez de criar outra.
- **Painel novo com nome parecido** com um que já existe: pergunte se é o mesmo painel (alterar) ou um novo (criar outra subpasta).
- **Painel criado no Weknow** (`wk_criar_painel` / `wk_atualizar_painel`): o HTML enviado ao servidor também é salvo localmente em `<PASTA>/dashboards/<nome-do-painel>/index.html`, como cópia de trabalho. Anote o `dashboardId` retornado em `<PASTA>/dashboards/<nome-do-painel>/README.md`, para saber qual painel do Weknow corresponde à pasta.
- Ao terminar, informe ao usuário o caminho da subpasta criada ou alterada.

## Observações conhecidas

- A skill é autocontida (`SKILL.md` + `instalar-weknow-mcp.ps1`): pode ficar em `<PASTA>/.claude/skills/weknow-mcp/` (só aparece com o Claude Code aberto em `<PASTA>`) ou em `%USERPROFILE%\.claude\skills\weknow-mcp\` (aparece em qualquer pasta; aí `<PASTA>` vem do diretório atual ou do usuário).
- Se a pasta do MCP for movida, a instalação já feita para de funcionar (o caminho do exe fica gravado). Reinstale.
- A URL base precisa terminar em `/weknow`; sem isso a API responde 404.
- A senha fica gravada em texto puro em `%USERPROFILE%\.claude.json` (é como o Claude Code guarda variáveis de ambiente de MCP).
- Em algumas versões do servidor Weknow, `wk_listar_metadados` falha com `TAiFunctionsApi.updateGetMetadataListForAi method not found`: é limitação da versão do servidor, não da configuração.

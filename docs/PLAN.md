# Plano — Go beyond your stack (Elixir)

Prazo de entrega: **quarta, 9 dez 2026, 09:00 CET**. Meta interna: tudo pronto na terça à noite, vídeo incluído.

Idioma: código, commits, README e worklog em inglês (os jurados leem). Este plano é só para uso interno.

## 1. O que será entregue

Um app Phoenix LiveView chamado `skillpath`, em `~/Documents/projetos/skillpath`, que cobre as cinco capacidades do desafio numa única tela por usuário:

| Capacidade | Como aparece no app |
|---|---|
| Skill profile | Formulário de perfil: skills do grafo com nível (1–5) e anos de experiência, mais um objetivo (role, project ou stack) |
| Gap analysis | Lista de skills que faltam, com o motivo de cada uma (alvo direto ou pré-requisito); botões para adicionar e remover |
| Learning path | Passos ordenados, pré-requisitos antes, com justificativa por passo |
| Progress check | Marcar passo como concluído, destaque do próximo passo, e histórico de revisões quando a trilha muda |
| Agent feature | O LLM traduz um objetivo em texto livre para skills do grafo e escreve orientação personalizada por passo; com fallback visível quando falha |

## 2. Stack

| Camada | Escolha |
|---|---|
| Linguagem/runtime | Elixir + Erlang/OTP, instalados via Homebrew |
| Web/UI | Phoenix + LiveView (versão estável atual; conferir no `mix phx.new`) |
| Persistência | Ecto + SQLite (`mix phx.new skillpath --database sqlite3`) |
| HTTP para o LLM | `Req` |
| LLM | Claude via Messages API; modelo em `LLM_MODEL` (padrão `claude-sonnet-5-5`), chave em `ANTHROPIC_API_KEY` |
| Qualidade | `mix format`, Credo (`--strict`), ExUnit, `mix compile --warnings-as-errors` |

Antes de escrever a integração, conferir na documentação atual da API o formato de structured output/tool use e os IDs de modelo.

## 3. Arquitetura

Contextos (um módulo público por domínio, sem lógica em LiveView):

- `Skillpath.Graph` — carrega `priv/skills.json` na inicialização e guarda em `:persistent_term`. Funções puras: `get/1`, `ancestors/1`, `children/1`, `siblings/1`, `search/1`. Trata o nó cujo pai aparece depois na lista (ex.: Jira antes de Project Management).
- `Skillpath.Profiles` — usuários e `user_skills`.
- `Skillpath.Goals` — objetivo e skills exigidas por ele.
- `Skillpath.Paths` — gap, trilha, progresso e revisões. O cálculo fica em `Skillpath.Paths.Planner`, módulo puro e fácil de testar.
- `Skillpath.Coach` — a feature de agente. Depende de um behaviour `Skillpath.LLM` com duas implementações: `LLM.Anthropic` e `LLM.Fake` (testes).

### Modelo de dados

| Tabela | Campos principais |
|---|---|
| `users` | `name` |
| `user_skills` | `user_id`, `skill_id`, `level` (1–5), `years` |
| `goals` | `user_id`, `kind` (`role`/`project`/`stack`), `title`, `description` |
| `goal_skills` | `goal_id`, `skill_id`, `target_level`, `source` (`graph`/`manual`/`agent`), `excluded` |
| `path_steps` | `goal_id`, `skill_id`, `position`, `status` (`pending`/`active`/`done`), `reason`, `guidance`, `guidance_source` (`agent`/`fallback`), `completed_at` |
| `path_revisions` | `goal_id`, `number`, `cause`, `added`, `removed`, `kept_done`, `inserted_at` |

`skill_id` referencia o grafo em memória, não uma tabela.

### Regras de negócio

**Skills exigidas pelo objetivo**
- Objetivo `stack`: o usuário escolhe skills-alvo no grafo; os ancestrais entram como pré-requisitos (Next.js → Node.js → JavaScript).
- Objetivo `role`/`project`: o texto livre vai para o agente, que devolve IDs do grafo. Sem agente, o fallback casa nomes de skills citados no texto e usa um catálogo pequeno de roles em `priv/roles.json`.
- O usuário adiciona skills (`source: manual`) e remove (`excluded: true`). A exclusão sobrevive a um recálculo.

**Gap** = skills exigidas, mais ancestrais, menos as que o usuário já tem em nível igual ou acima do alvo. Cada item diz por que está ali.

**Trilha** = ordenação topológica do gap (pai antes do filho); em empate, vem primeiro a skill com irmã que o usuário já domina (ex.: sabe Vue.js, então React.js fica mais barato) e depois a de menor profundidade.

**Progresso**
- Concluir um passo grava `completed_at`, atualiza o nível em `user_skills` e ativa o próximo passo pendente.
- Sempre há no máximo um passo `active`; a tela mostra "next up" e o percentual.

**Mudança de trilha** (edição do perfil, do objetivo ou do gap)
- Recalcula a trilha, mantém os passos `done`, reordena os pendentes, cria uma `path_revision` com o diff.
- Se um passo `done` deixa de ser exigido, ele fica no histórico e sai da trilha ativa.
- A tela mostra a lista de revisões: o que entrou, o que saiu, o que foi preservado.

## 4. Feature de agente

Dois usos, ambos opcionais para o funcionamento do app:

1. **Objetivo → skills.** Entrada: texto do objetivo, perfil do usuário, lista de skills do grafo. Saída estruturada: `[{skill_id, target_level, why}]`. Todo ID é validado contra o grafo; IDs inexistentes são descartados.
2. **Orientação por passo.** Texto curto que relaciona o passo ao que o usuário já sabe ("you know Laravel, so in Django…") e um critério de "pronto".

### Tratamento de falha (critério de nota)

- A chamada roda fora do processo da LiveView, com `start_async`/`assign_async` sob `Task.Supervisor`; a UI nunca trava.
- `Coach` sempre devolve `{:ok, result, :agent}` ou `{:ok, result, :fallback, reason}`. Nunca propaga exceção para a tela.
- Falhas cobertas: sem chave, timeout, HTTP 4xx/5xx/429, JSON inválido, schema errado, IDs inventados, resposta vazia.
- Uma nova tentativa com backoff curto para 429/5xx; depois, fallback determinístico.
- A tela mostra um selo "AI suggestion" ou "AI unavailable — graph-based result" com o motivo e um botão "Retry with AI".
- Para o vídeo: `LLM_SIMULATE_FAILURE=timeout|http_500|bad_json` força cada falha sem depender da rede.
- Testes com `Req.Test` cobrem cada tipo de falha.

## 5. Ordem de execução

Cada etapa termina com `mix format`, testes passando e um commit. O worklog recebe a decisão no mesmo commit do primeiro código que a implementa.

| # | Etapa | Decisão |
|---|---|---|
| 0 | Instalar Elixir; `mix phx.new skillpath --database sqlite3`; `git init`; copiar `skills.json`, `STACK_TIERS.md` e `.worklog/`; `AGENTS.md`/`CLAUDE.md` com as regras do desafio | D1 stack Elixir; D2 LiveView + SQLite |
| 1 | `Skillpath.Graph` com testes | D3 grafo em memória, não em tabela |
| 2 | `Profiles` + tela de perfil | — |
| 3 | `Goals` + `Planner.gap/2` + tela de gap com adicionar/remover | D4 como derivar skills exigidas |
| 4 | `Planner.path/2` + tela da trilha | D5 critério de ordenação |
| 5 | Progresso + revisões | D6 revisões preservam passos concluídos |
| 6 | `LLM` behaviour, `LLM.Anthropic`, `Coach`, fallback, UI assíncrona | D7 LLM atrás de behaviour com fallback determinístico |
| 7 | Seeds de demonstração, Credo strict, README (stack + como rodar) | — |
| 7b | Extensão PWA (ver seção 4b) | D8 PWA em vez de app nativo |
| 8 | Logs de sessão sanitizados, revisão do worklog, vídeo, submissão | — |

Outras extensões, só se sobrar tempo: API JSON espelhando a UI; pergunta de verificação gerada pelo agente antes de concluir um passo; estimativa de esforço por passo.

## 4b. Extensão PWA

Objetivo: o app instalável no celular e no desktop, com todo o código em Elixir. Um app nativo (Swift, Kotlin, React Native, Flutter) ficaria fora da stack atribuída e arriscaria o descarte.

- `priv/static/manifest.webmanifest`: `name`, `short_name`, `start_url: "/"`, `display: "standalone"`, `theme_color`, `background_color`, ícones 192 e 512 (PNG, mais um `maskable`).
- `<link rel="manifest">`, `theme-color` e `apple-touch-icon` no layout raiz.
- `priv/static/sw.js` mínimo: cache dos assets estáticos (CSS, JS, ícones) e uma página offline simples ("You're offline — Skillpath needs a connection"). Não cachear HTML de LiveView nem respostas dinâmicas.
- Registrar o service worker em `assets/js/app.js`.
- Incluir `manifest.webmanifest` e `sw.js` em `static_paths` no endpoint, com o `sw.js` servido da raiz para ter escopo `/`.
- Layout mobile-first com Tailwind: trilha em coluna única no celular, botões com área de toque adequada, nenhuma rolagem horizontal.
- Indicador de reconexão do LiveView visível quando a rede cair.
- Verificação: Lighthouse/DevTools reconhece como instalável; testar instalação no Chrome do desktop e no celular via rede local (`mix phx.server` ouvindo em `0.0.0.0`).
- No vídeo: um trecho curto com o app instalado em janela própria.

## 6. Regras do desafio que valem em todo commit

- Trailer `Decision: Dn` na **última linha** de todo commit que implementa uma decisão.
- Sem squash, rebase ou force-push.
- Nenhum segredo no repositório, nos logs ou no banco. `.env` no `.gitignore`; o banco SQLite de dev também.
- Nenhum código anterior próprio nem dados de cliente; dados de seed fictícios.
- Worklog abaixo de 200 linhas, sem nome nem dados pessoais; apagar o exemplo antes de submeter.
- Logs de sessão: remover caminhos, e-mails e IDs de conta antes de incluir.

## 7. O que depende de você

- Exportar `ANTHROPIC_API_KEY` no seu shell (o agente não manipula a chave).
- Criar o repositório público no GitHub e fazer o push.
- Preencher no worklog o campo "Agent's role" com o que você de fato dirigiu ou corrigiu; revisar "Looking back".
- Gravar o vídeo de até 3 minutos. Roteiro: perfil → objetivo em texto livre com o agente → gap (adicionar/remover) → trilha → concluir passo → mudar objetivo e ver revisão → falha simulada do LLM e fallback → app instalado como PWA.
- Submeter pelo app Proxify Hackathons.

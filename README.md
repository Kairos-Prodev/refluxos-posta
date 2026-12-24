# Refluxos · Controle colaborativo

Ferramenta independente para registrar produtos que retornam da área de abastecimento por falta de espaço. Interface estática em HTML, CSS e JavaScript, com backend no Supabase. O repositório é público. Nunca publique senhas, dados operacionais ou chaves privilegiadas.

## Funcionalidades

- Relógio local com data e segundos, 15 setores configuráveis com cores.
- Registros com setor, LM, quantidade, data, status e autoria. Os novos status são Refluxo posta, Refluxo recebimento e Refluxo logística.
- Colaboradores solicitam criação, edição e exclusão. O administrador aprova ou recusa. O administrador também altera registros diretamente.
- Contas locais criadas pelo administrador, sem e-mail ou documento. São contas pseudônimas, com autoria rastreável.
- Atualização automática a cada 10 segundos em abas visíveis, com controle de versão para evitar sobrescritas.
- Pesquisa, filtros, cópia e download de PDF dos registros ativos. Ativo significa status diferente de Resolvido.

Na migração de status, registros antigos mantêm seus rótulos atuais para não serem reclassificados sem orientação. As opções novas ficam disponíveis para os próximos registros e edições.

## Implantação

1. Crie um projeto Supabase. Confira os limites e custos do plano escolhido. A região e o tratamento de dados devem ser aprovados pelo responsável pela operação.
2. Instale o Supabase CLI e autentique com `supabase login`. Na raiz deste projeto, execute `supabase link --project-ref SEU_PROJECT_REF` e `supabase db push`. Alternativamente, execute a migração SQL no SQL Editor de um projeto novo.
3. Execute o conteúdo de `supabase/bootstrap.sql.example` no SQL Editor após substituir os valores por credenciais fortes. Não faça commit da senha. Use um nome de 3 a 32 caracteres ASCII e senha de 12 a 72 bytes. Proteja também o histórico do SQL Editor.
4. Publique a função com `supabase functions deploy gateway --no-verify-jwt`. A função usa as variáveis de ambiente de serviço fornecidas pelo Supabase. Nunca copie a chave service_role para o navegador.
5. Em `config.js`, preencha somente `API_URL` com `https://SEU_PROJECT_REF.supabase.co`, sem barra final. O endpoint fica público para login e exige sessão válida nas demais operações.
6. Hospede os arquivos estáticos em um serviço cujos termos permitam esse uso. GitHub Pages tem restrições para determinados usos comerciais e não oferece controle de acesso ao conteúdo estático. Verifique os termos e as regras da empresa antes de usar Pages em contexto profissional. O backend protege os dados mesmo que os arquivos da interface sejam públicos.
7. Entre como administrador, nomeie os setores e crie contas. Distribua senhas por canal seguro. Revise a política de privacidade e preencha identidade e contato do responsável antes de usar dados reais.

## Desenvolvimento

Requer Node.js 20 ou superior para os testes locais, sem dependências npm.

```sh
node --test tests/*.test.js
```

Para testar o backend, use um projeto Supabase de homologação separado. A interface precisa da URL configurada e de um servidor HTTP local. Teste com duas sessões em navegadores distintos, inclusive aprovação, edição concorrente, exclusão e bloqueio de login.

## Segurança e limitações

O gateway chama uma única função SQL restrita à service_role. Tabelas ficam em esquema privado. A autorização administrativa é conferida no banco a cada operação. Senhas usam bcrypt e sessões aleatórias são armazenadas como hashes, com validade de oito horas. Após cinco falhas por nome de usuário, o acesso fica bloqueado até terminar a janela de dez minutos. Isso não impede ataques distribuídos ou bloqueio deliberado de uma conta. Configure proteção de tráfego e monitore o provedor conforme a exposição real.

A interface administrativa pode ser identificada no código público, mas suas operações exigem uma sessão de administrador validada no servidor. Não há conta administrativa padrão. O projeto não inclui rastreadores, fontes externas ou cookies próprios. Por padrão, o token de sessão fica no sessionStorage da aba e expira em oito horas. Se a pessoa marcar “Manter conectado neste dispositivo”, o token fica no localStorage do navegador e a sessão expira em até 30 dias; a senha nunca é salva. O limite de login combina nome de usuário e IP, limita tentativas por IP e guarda apenas hashes dos identificadores. Evite dispositivos compartilhados e encerre a sessão ao sair.

Faça backups adequados e teste restauração. A limpeza administrativa remove auditoria e solicitações revisadas com mais de 90 dias. Pendências e registros operacionais exigem revisão e exclusão conforme a política definida. A remoção de uma conta anonimiza a autoria dos registros e remove suas solicitações. O histórico técnico do provedor e backups seguem regras próprias.

## Privacidade e uso profissional

As páginas de privacidade e termos são modelos que precisam de revisão antes da publicação. A LGPD pode se aplicar mesmo sem e-mail ou CPF. Defina controlador, base legal, canal de atendimento, retenção e medidas de segurança. Obtenha autorização para tratar informações da operação e avalie transferências internacionais e contratos dos provedores. A declaração de independência não elimina responsabilidade jurídica nem garante proteção contra processos.

Referências [LGPD](https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm), [direitos dos titulares](https://www.gov.br/anpd/pt-br/assuntos/titular-de-dados/direito-dos-titulares), [guia de cookies da ANPD](https://www.gov.br/anpd/pt-br/centrais-de-conteudo/materiais-educativos-e-publicacoes/anonimizado___guia_de_cookies.pdf) e [limites do GitHub Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits).


# Validade · Controle colaborativo

Ferramenta independente para uma equipe acompanhar produtos, setores, quantidades e datas de validade. Interface estática em HTML, CSS e JavaScript; autenticação e dados ficam no Supabase. O repositório permanece com o nome técnico anterior. Nunca publique senhas ou chaves privilegiadas.

## Funcionalidades

- Cadastro de nome do produto, código/EAN, setor, quantidade e validade.
- Situação calculada pela data: dentro da validade, vence em breve (até 7 dias), vencido ou retirado.
- Colaboradores solicitam criação, edição e exclusão; o administrador aprova ou recusa. O administrador também gerencia produtos diretamente.
- Contas locais criadas pelo administrador, sem email ou documento. São contas pseudônimas, com autoria rastreável.
- Pesquisa e filtro por setor e situação, cópia e PDF dos produtos em estoque.
- Sessões de oito horas por padrão ou até 30 dias ao marcar “Manter conectado neste dispositivo”.

## Implantação

1. Confira os limites e custos do projeto Supabase e as regras da operação.
2. Execute as migrações SQL pendentes em ordem, incluindo `20261223000500_expiry_inventory.sql`. Essa migração arquiva os registros e solicitações anteriores em tabelas privadas sem apagá-los e inicia a lista de validade vazia.
3. Publique a função gateway atualizada e mantenha a chave `service_role` somente no servidor.
4. Em `config.js`, configure `API_URL` com `https://SEU_PROJECT_REF.supabase.co`, sem barra final.
5. Hospede os arquivos estáticos num serviço cujos termos permitam esse uso. Entre como administrador, configure setores e contas da equipe.
6. Revise privacidade, retenção e procedimentos aplicáveis antes de inserir dados reais.

## Segurança e privacidade

As tabelas operacionais ficam em esquema privado e as operações exigem uma sessão validada pelo servidor. A opção de permanência guarda apenas o token no navegador, não a senha. O arquivo antigo fica em tabelas privadas até revisão e exclusão pelo responsável. A política de privacidade descreve os dados e a retenção.

## Desenvolvimento

Requer Node.js 20 ou superior para os testes locais, sem dependências npm.

```sh
node --test tests/*.test.js
```

Para testes de backend, use um projeto Supabase de homologação separado.


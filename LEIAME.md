# Barbearia Seu Luiz: site + agendamento + painel

## O que tem na pasta

| Arquivo | Para que serve |
|---|---|
| `index.html` | Site dos clientes: fachada 3D, tabela de valores, agendamento |
| `admin.html` | Painel do Everton: agenda, lembretes, folgas, preços, horários, clientes |
| `config.js` | Onde entram a URL e a chave do Supabase (vale para os dois) |
| `supabase/schema.sql` | Cria o banco inteiro: é só colar e rodar |
| `logo.jpg`, `fachada.jpg` | Imagens usadas no site |

Sem o `config.js` preenchido, o site roda em **modo demonstração**: mostra tudo, mas o pedido só sai pelo WhatsApp e não bloqueia horário.

## Passo a passo (uns 20 minutos, uma vez só)

**1. Criar o projeto no Supabase**
Entre em supabase.com, crie uma conta grátis e um projeto novo. Escolha a região São Paulo e guarde a senha do banco.

**2. Criar o banco**
No projeto, abra **SQL Editor**, cole todo o conteúdo de `supabase/schema.sql` e clique em **Run**. Isso cria as tabelas, as regras de segurança, os 8 serviços com os preços da tabela, o Everton como profissional e um horário de funcionamento de exemplo.

**3. Ligar o site ao banco**
Em **Project Settings > API**, copie:
- **Project URL** → `supabaseUrl` no `config.js`
- a chave **anon / public** → `supabaseAnonKey` no `config.js`

Nunca coloque a chave `service_role` no site. A chave `anon` pode ficar pública: as regras do banco só deixam o visitante ver serviços e horários ocupados (sem nome nem telefone de ninguém) e fazer um pedido.

**4. Criar o login do Everton**
Em **Authentication > Users**, clique em **Add user**, informe e-mail e senha e marque para confirmar o usuário automaticamente.

**5. Tornar esse login administrador**
De volta ao **SQL Editor**, rode (trocando o e-mail):

```sql
insert into public.admins (user_id)
select id from auth.users where email = 'email-do-everton@exemplo.com';
```

Recomendado: nas configurações de **Authentication**, desligue a opção que permite novos cadastros. Mesmo ligada, quem se cadastrar não vira administrador; desligar só evita contas sobrando.

**6. Publicar o site**
O jeito mais simples é o Netlify Drop (app.netlify.com/drop): arraste a pasta inteira e pronto. Você ganha um endereço tipo `seuluiz.netlify.app`, que depois pode virar um domínio próprio.
- Site dos clientes: `https://SEU-ENDERECO/`
- Painel: `https://SEU-ENDERECO/admin.html` (dá para salvar na tela inicial do celular)

**7. Ajustar no painel (aba Horários e aba Serviços)**
- Horário de funcionamento real (o que vem no banco é exemplo)
- Duração real de cada serviço (veio estimada; é ela que define quanto tempo o horário fica ocupado)
- No `index.html`, procure `endereco: ""` e coloque o endereço

## Como o Everton usa no dia a dia

- **Pedido novo pelo site** chega como *A confirmar*. Toque em **Confirmar e avisar**: o WhatsApp abre com a mensagem de confirmação pronta para o cliente, é só enviar.
- **À noite**, toque em **Amanhã**. Em cada cliente confirmado, toque em **Lembrar**: o WhatsApp abre com o lembrete pronto. O painel marca quem já recebeu e avisa no topo quantos ainda faltam.
- **Cancelar** pede dois toques e libera o horário no site na hora.
- **Cliente no balcão ou por telefone**: em *Novo agendamento*, o horário entra já confirmado.
- **Folga, feriado ou compromisso**: na aba *Folgas e bloqueios*. O período some do site.

## Caixa e pagamento pelo WhatsApp

Antes, cadastre a **chave Pix** na aba *Horários* (campo "Chave Pix"). Ela vai junto na mensagem de cobrança.

- Depois do corte, no cartão do cliente, toque em **Cobrar no WhatsApp**. Abre a conversa com o valor e a chave Pix prontos.
- Quando o comprovante chegar, toque em **Recebi**, confira o valor, escolha a forma (Pix, dinheiro, cartão) e salve. O atendimento vira *Concluído* e o valor entra no caixa. O mesmo atendimento não entra duas vezes.
- Na aba **Caixa** você vê, por dia, 7 dias, mês, mês passado ou qualquer período: entradas, saídas, saldo, quanto falta receber, número de atendimentos pagos, ticket médio, o fluxo dia a dia e quanto entrou em cada forma de pagamento.
- **A receber** lista quem foi atendido e ainda não pagou, com o botão de cobrar.
- **Lançar entrada ou saída**: produto vendido, gorjeta, aluguel, luz, compra de material...
- **Copiar planilha** copia as movimentações do período para colar no Excel ou no Google Planilhas.

O caixa só registra o que o Everton marca. O sistema não confere se o Pix caiu na conta: isso continua sendo pelo comprovante ou pelo app do banco.

Se o banco já estava criado antes desta versão, rode o `schema.sql` de novo no SQL Editor. Ele só adiciona o caixa e a chave Pix, sem apagar nada.

## O que o sistema garante

- Dois clientes nunca pegam o mesmo horário: o próprio banco recusa a sobreposição, mesmo se os dois clicarem no mesmo segundo.
- No site, horário já marcado aparece riscado como **ocupado** e não dá para escolher. A lista se atualiza sozinha a cada 30 segundos; se alguém pegar o horário que o cliente tinha escolhido, ele é avisado para escolher outro.
- Preço e duração são calculados pelo banco, não pelo navegador do cliente.
- Cada número de WhatsApp pode ter até 3 pedidos futuros em aberto (ajustável na aba Horários).
- O site lembra nome e telefone do cliente no próprio aparelho dele, para a próxima vez.
- Observações sobre a criança (autismo, TDAH, sensibilidade a barulho) só ficam guardadas no cadastro se o responsável marcar a autorização (LGPD). Na aba Clientes dá para editar ou apagar.

## Limites conhecidos

- O lembrete é semiautomático: o painel monta a mensagem, mas quem aperta enviar é o Everton. O envio 100% automático exige a API oficial do WhatsApp Business (paga por mensagem).
- O cliente não cancela sozinho pelo site; ele avisa pelo WhatsApp e o Everton cancela no painel.
- No plano grátis do Supabase, projetos sem uso por um tempo podem ser pausados. Confira as regras atuais na página de preços do Supabase.

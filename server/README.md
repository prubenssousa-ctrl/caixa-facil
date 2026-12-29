# Caixa Fácil — servidor de sincronização

Backend Django que guarda os dados da loja e sincroniza os aparelhos.
O app continua **offline-first**: tudo é gravado no celular primeiro e
sincroniza quando há internet e login. Sem servidor no ar, o app funciona
igual a hoje (só não sincroniza entre aparelhos).

## O que sincroniza

Contatos/clientes (com endereço), produtos/estoque, despesas fixas,
lançamentos, contas a pagar/receber, **vendas (com entrada)** e **parcelas**.
Exclusão é lógica (viaja para os outros aparelhos, nada é apagado de
verdade no servidor) e, em conflito de edição, vence a mais recente.

## Como a loja usa (depois do servidor no ar)

1. No **aparelho principal**: Mais → Entrar ou criar conta → conferir o
   campo **Servidor** (`https://seu-dominio`) → criar a conta da loja
   (um usuário e uma senha só para a loja) → entrar. O app envia tudo
   que já existe nele.
2. No **outro aparelho**: mesmo campo Servidor, **mesmo usuário e senha**
   → entrar. O app baixa clientes, vendas, parcelas, produtos e caixa.
3. Daí em diante, cada aparelho sincroniza ao abrir e pelo botão de
   sincronizar. Vendeu num, aparece no outro.
4. O **backup** continua existindo e deve continuar sendo compartilhado
   de vez em quando: sincronização não substitui backup.

> Importante: se os dois aparelhos já tiverem dados diferentes antes do
> primeiro login, os dois conjuntos se juntam no servidor (registros com
> o mesmo cliente cadastrado duas vezes viram dois clientes). O caminho
> seguro é entrar primeiro no aparelho principal, conferir, e só depois
> entrar no segundo — de preferência com o segundo ainda vazio ou após
> restaurar nele o backup do principal.

## Rodar local (desenvolvimento)

```bash
cd server
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python manage.py migrate
.venv/bin/python manage.py runserver 0.0.0.0:8000
.venv/bin/python manage.py test syncapi   # testes
```

No emulador Android, o app já aponta para `http://10.0.2.2:8000`.
Num celular de verdade na mesma rede, informe na tela de entrada
`http://IP-DO-COMPUTADOR:8000` (só para teste local).

## Colocar no ar (produção, HTTPS obrigatório)

Precisa de uma hospedagem que rode Python/Django com HTTPS — por exemplo
uma VPS pequena, PythonAnywhere, Render, Railway ou similar. O passo a
passo geral:

1. Subir esta pasta `server/` para a hospedagem (sem `.venv/` nem
   `db.sqlite3` de desenvolvimento).
2. Instalar dependências: `pip install -r requirements.txt`.
3. Definir variáveis de ambiente:
   - `DJANGO_SECRET_KEY` — uma chave longa e secreta, gerada na hora;
   - `DJANGO_DEBUG=0`;
   - `DJANGO_ALLOWED_HOSTS=seu-dominio`;
   - `DATABASE_URL=postgres://...` — recomendado (PostgreSQL da
     hospedagem). Sem ela, usa SQLite no disco do servidor, o que só
     serve se a hospedagem tiver disco persistente e backup.
4. `python manage.py migrate && python manage.py collectstatic --noinput`
5. Servir com gunicorn atrás do HTTPS da hospedagem, ex.:
   `gunicorn config.wsgi:application --bind 0.0.0.0:8000`
   (a hospedagem normalmente entrega o certificado HTTPS e repassa).
6. Conferir `https://seu-dominio/api/health/` → `{"status": "ok"}`.
7. No app, campo **Servidor** = `https://seu-dominio` nos dois aparelhos.
8. Fazer backup do banco do servidor com regularidade (a hospedagem
   costuma oferecer; com PostgreSQL, `pg_dump` agendado).

Nunca rode em produção com `DJANGO_DEBUG=1` nem só HTTP: a senha da loja
e os dados dos clientes trafegam nessa conexão.

## Segurança

- Login JWT (access 30 min, refresh 30 dias), senha com validação de
  força mínima e limite de tentativas (throttling).
- Cada conta só enxerga os próprios dados (isolamento por usuário,
  coberto por teste).
- Tokens no app ficam no armazenamento seguro do Android.

# 🎄 Amigo Oculto por E-mail

Faz o sorteio do amigo oculto e manda para cada pessoa um e-mail de Natal com quem ela tirou. **Ninguém vê o resultado, nem quem organiza.**

Serve para qualquer família ou turma, com quantas pessoas quiser. Roda no Windows sem instalar nada e envia por uma conta Gmail.

<p align="center">
  <img src="docs/exemplo-email.png" width="380" alt="Exemplo do e-mail que cada pessoa recebe">
</p>

## O que ele faz

- **Sorteio secreto e justo.** Ninguém tira a si mesmo, e o sorteio forma uma roda só, que passa por todo mundo. Na revelação, quem foi tirado continua até voltar a quem começou.
- **Resultado escondido.** Ele não aparece na tela, e nem o assunto nem a prévia da caixa de entrada entregam o nome.
- **E-mail bonito.** Tem uma árvore de Natal com um enfeite para cada pessoa (a estrelinha marca quem está lendo) e uma etiqueta de presente com o nome e o tamanho. Fica bom no celular e no computador.
- **Crianças sem e-mail.** O resultado delas vai para o responsável.
- **Sem rastro.** Depois do envio, o programa apaga as cópias da pasta Enviados da conta que enviou e os avisos de e-mail que voltou.
- **Reenvio.** Manda de novo o e-mail de quem perdeu, com o mesmo resultado.

## Do que você precisa

- **Windows 10 ou 11.** O programa usa o PowerShell que já vem no Windows.
- **Uma conta Gmail para enviar**, de preferência criada só para o amigo oculto, com verificação em 2 etapas e uma senha de app. O passo 3 explica como fazer.
  Contas Outlook e Hotmail não servem: desde 2024, a Microsoft recusa senha em programas de e-mail.
- Os participantes podem ter qualquer e-mail (Gmail, Outlook, iCloud, Yahoo...).

## Passo a passo

### 1. Baixe o programa

Clone o repositório:

```powershell
git clone https://github.com/lucassilva-dev/amigo-oculto.git
```

Ou clique em **Code > Download ZIP** aqui no GitHub e extraia a pasta.

### 2. Monte a lista

Dentro da pasta, copie o modelo:

```powershell
Copy-Item participantes.exemplo.json participantes.json
```

Abra o `participantes.json` no Bloco de Notas e troque pelos dados da sua turma. Cada pessoa é uma linha:

```json
"participantes": [
  { "nome": "Ana",    "tamanho": "35/36", "email": "ana@exemplo.com" },
  { "nome": "Davi",   "tamanho": "27/28", "email": "carla@exemplo.com", "responsavel": "Carla" },
  { "nome": "Lurdes", "tamanho": "",      "email": "lurdes@exemplo.com", "apelido": "Vó Lurdes" }
]
```

| Campo | Para quê |
|---|---|
| `nome` | Nome da pessoa. Não pode repetir. |
| `email` | Para onde vai o resultado. |
| `tamanho` | Opcional. Se ficar vazio, o e-mail diz "descubra no privado 😉". |
| `responsavel` | Para criança sem e-mail: o nome de quem recebe por ela. Use o e-mail dessa pessoa. |
| `apelido` | Opcional. É como o nome aparece no e-mail (ex.: "Vó Lurdes"). |

O resto do arquivo personaliza o e-mail:

| Campo | Para quê |
|---|---|
| `familia` | Sobrenome que aparece no título ("Família Silva"), no tronco da árvore e na assinatura. Pode ficar vazio. |
| `evento`, `ano`, `frase` | Nome do amigo oculto, ano do Natal e frase embaixo do título. |
| `topo_da_arvore` | O `nome` de quem fica no topo da árvore (ex.: a avó). Opcional. |
| `organizador_email` | O seu e-mail, que recebe o e-mail de teste. |
| `remetente` | O nome que aparece como remetente e o Gmail que envia. Se o Gmail ficar vazio, o programa pergunta. |
| `presente` | Ícone e nome do presente na linha do tamanho (ex.: "🩴 Havaianas tamanho 39/40"). Com `"tem_tamanho": false`, essa linha some. |
| `regras` | As regras que aparecem no e-mail, cada uma com ícone e texto. O aviso para não responder o e-mail entra sozinho. |
| `servidor` | Servidores do Gmail. Não precisa mexer. |

O mínimo é 3 pessoas e não há máximo: a árvore se ajusta sozinha.

### 3. Prepare o Gmail que vai enviar

1. Crie a conta em [accounts.google.com/signup](https://accounts.google.com/signup).
2. Ative a [verificação em 2 etapas](https://myaccount.google.com/signinoptions/two-step-verification).
3. Crie uma [senha de app](https://myaccount.google.com/apppasswords) com o nome "Amigo Oculto". O Google mostra 16 letras uma única vez, e é essa a senha que o programa pede.

### 4. Confira, teste e envie

Abra o PowerShell dentro da pasta. No Windows 11, clique com o botão direito na pasta e escolha **Abrir no Terminal**; no Windows 10, segure Shift e clique com o botão direito. Depois rode, nesta ordem:

```powershell
.\sorteio.cmd conferir
```

Confere a lista, testa 2.000 sorteios e gera o `previa-email.html`, com nomes de mentira, para você ver o visual. Não envia nada. Dar dois cliques no `sorteio.cmd` faz o mesmo.

```powershell
.\sorteio.cmd teste
```

Pede a senha de app e manda um e-mail de TESTE, com resultado de mentira, só para o organizador. Confira se ele chegou certinho, olhando também o Spam.

```powershell
.\sorteio.cmd enviar
```

Pede a senha de app, sorteia e manda para todo mundo. Antes de enviar, pede para você digitar `ENVIAR`.

Depois do envio:

| Comando | O que faz |
|---|---|
| `.\sorteio.cmd reenviar Bruno` | Reenvia o e-mail de quem perdeu, com o mesmo resultado. Nome com espaço vai entre aspas: `.\sorteio.cmd reenviar "Maria Eduarda"`. |
| `.\sorteio.cmd limpar` | Apaga de novo as cópias e os avisos de falha na conta que enviou. É útil se algum aviso chegar atrasado. |

Se o e-mail não aparecer para alguém, peça para a pessoa olhar o Spam ou o Lixo eletrônico.

## Como o segredo é guardado

- O sorteio acontece no seu computador, com um gerador aleatório criptográfico.
- A tela mostra os envios na ordem da lista, nunca na ordem do sorteio.
- O resultado fica só no `resultado-lacrado.txt`, que serve para o `reenviar`. Ele fica embaralhado para ninguém ler sem querer, então não abra esse arquivo.
- As cópias dos e-mails são apagadas de vez da conta que enviou, sem ficar nem na Lixeira. Os avisos de e-mail que voltou também são apagados, porque trazem o resultado dentro.
- O e-mail pede para ninguém responder, porque a resposta levaria o resultado junto.

## Pares já definidos (opcional)

Se o sorteio já foi feito de outro jeito, como no papel ou em outro app, crie um `resultado-definido.json` na pasta:

```json
{
  "pares": {
    "Ana": "Bruno",
    "Bruno": "Carla",
    "Carla": "Ana"
  }
}
```

Quem está à esquerda tirou quem está à direita. O `conferir` checa se cada pessoa tira e é tirada uma vez só e se ninguém tirou a si mesmo. O `enviar` manda esses pares em vez de sortear. Para voltar ao sorteio, apague o arquivo.

## No ano seguinte

1. Atualize o `ano` e a lista no `participantes.json`.
2. Apague o `resultado-lacrado.txt` e o `envio-registro.csv`. Enquanto o resultado do ano anterior existir, o programa se recusa a enviar de novo, para ninguém mandar dois resultados por engano.
3. Rode `conferir`, `teste` e `enviar`.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `sorteio.ps1` | O programa. |
| `sorteio.cmd` | Atalho que roda o programa sem precisar mudar a política de execução do PowerShell. |
| `participantes.exemplo.json` | Modelo da lista. |
| `participantes.json` | A sua lista. |
| `previa-email.html` | Prévia do e-mail, gerada pelo `conferir`. |
| `resultado-lacrado.txt` | Resultado guardado para o `reenviar`. Aparece depois do envio. |
| `envio-registro.csv` | Para quem foi cada e-mail e quando, sem o resultado. |

O `.gitignore` deixa a lista, o resultado, o registro e a prévia fora do Git, para os dados da sua turma não irem parar no GitHub.

## Problemas comuns

- **"O Gmail recusou o login"**: use a senha de app de 16 letras, não a senha normal da conta.
- **"A configuração que você está procurando não está disponível para sua conta"**, na página de senha de app: ative a verificação em 2 etapas antes.
- **"Contas da Microsoft não servem para enviar"**: use uma conta Gmail para enviar.
- **Alguém não recebeu**: peça para a pessoa olhar Spam, Promoções ou Lixo eletrônico. Se não achar, use o `reenviar`.
- **Acentos estranhos**: salve o `participantes.json` em UTF-8, que é o padrão do Bloco de Notas. Se editar o `sorteio.ps1`, salve como "UTF-8 com BOM".

Testado no Windows 11 com o Windows PowerShell 5.1.

## Licença

[MIT](LICENSE)

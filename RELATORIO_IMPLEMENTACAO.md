# Relatorio de implementacao - Tunel secreto em P4

## 1. Objetivo do trabalho

O objetivo do trabalho e implementar, dentro do switch programavel, um filtro
que so encaminha mensagens quando elas carregam um token secreto correto. Esse
token deve ter 16 bytes e deve ficar armazenado no proprio switch, usando os
registradores disponiveis no modelo Tofino.

A solucao foi mantida simples, seguindo as dicas do README:

- usar `scapy` para montar pacotes de teste;
- fazer a funcionalidade basica primeiro;
- nao mexer no control plane;
- usar registradores para guardar o segredo.

## 2. Referencias usadas

As decisoes foram baseadas nas referencias do README:

- Especificacao P4_16 v1.2.5: define headers, parsers, controls, tables e
  deparsers. A implementacao usa principalmente as secoes sobre header types,
  parser states/transition select, control blocks e deparsing.
  Link: https://p4.org/wp-content/uploads/sites/53/2024/10/P4-16-spec-v1.2.5.html
- Tutoriais P4: os exercicios de tunelamento e calculadora mostram a ideia de
  criar cabecalhos proprios e tomar decisoes no parser a partir de um campo do
  pacote.
  Link: https://github.com/p4lang/tutorials
- Especificacao publica do Tofino/TNA: o projeto usa a arquitetura TNA, com
  pipeline de ingress/egress e metadados especificos do Tofino.
  Link: https://raw.githubusercontent.com/barefootnetworks/Open-Tofino/master/PUBLIC_Tofino-Native-Arch.pdf
- Arquitetura de switches programaveis: a solucao segue o modelo PISA:
  parser, match-action no ingress, trafego pelo pipeline e deparser.
  Link: https://sdn.systemsapproach.org/switch.html

## 3. Ideia geral da solucao

Foi definido um protocolo simples em cima de Ethernet, usando dois EtherTypes
experimentais:

| EtherType | Funcao | Conteudo depois do Ethernet |
| --- | --- | --- |
| `0x88B5` | gravar o token secreto | token de 16 bytes |
| `0x88B6` | enviar mensagem autenticada | token de 16 bytes + payload |

O pacote `0x88B5` e tratado como pacote de configuracao. Ele grava o token no
switch e depois e descartado, porque nao representa uma mensagem normal.

O pacote `0x88B6` e tratado como mensagem. O switch le o token salvo nos
registradores e compara com o token que veio no pacote. Se forem iguais, o
encaminhamento por MAC continua. Se forem diferentes, o pacote e dropado.

Qualquer pacote sem o cabecalho secreto tambem e dropado, porque o requisito
diz que as mensagens so devem trafegar corretamente quando carregam o token.

## 4. Decisoes de projeto

### 4.1. Por que criar um cabecalho proprio?

O README pede "um mecanismo para transportar uma mensagem qualquer, que tambem
carrega o token secreto". A forma mais direta em P4 e criar um cabecalho de
protocolo proprio. Isso combina com a especificacao P4_16, que permite definir
headers com campos de tamanho fixo, e com os tutoriais P4, que usam cabecalhos
customizados em exercicios de tunelamento.

No arquivo `headers.p4`, foi criado o header `secret_token_h`:

```p4
header secret_token_h {
    bit<32> token0;
    bit<32> token1;
    bit<32> token2;
    bit<32> token3;
}
```

O token tem 16 bytes, isto e, 128 bits. Ele foi dividido em quatro campos de
32 bits para encaixar na dica do proprio README sobre registradores.

### 4.2. Por que dois EtherTypes?

Foram usados dois EtherTypes para separar duas operacoes diferentes:

- gravar token;
- enviar mensagem.

Isso evita depender do control plane para configurar o segredo. O README diz
que nao precisa mexer no control plane, entao o proprio pacote `0x88B5` faz a
gravacao do segredo no data plane.

### 4.3. Por que quatro registradores?

O enunciado informa que o token deve ter 16 bytes. A solucao guarda esse valor
como quatro palavras de 32 bits, o que deixa a comparacao simples no ingress:

- 16 bytes = 128 bits;
- 128 bits / 32 bits = 4 partes;
- cada parte fica em um registrador.

Tambem foi usado um registrador `secret_ready` para indicar se algum token ja
foi gravado. Sem isso, uma mensagem com token todo zero poderia passar antes da
primeira configuracao, dependendo do valor inicial dos registradores.

### 4.4. Por que manter o encaminhamento MAC?

O arquivo original ja tinha a tabela `forward`, preenchida pelo `setup.py`.
Essa parte foi mantida porque o README diz para nao excluir o roteamento MAC.
A validacao do segredo foi adicionada depois do `forward.apply()`: primeiro o
switch escolhe a porta de saida pelo destino MAC, depois decide se o pacote
pode sair ou deve ser dropado.

### 4.5. Por que usar Scapy nos testes?

O README recomenda usar `scapy` para criar pacotes e prototipos. Como o
protocolo usa EtherTypes customizados, o Scapy e conveniente porque permite
montar quadros Ethernet diretamente com `Ether(..., type=...) / Raw(...)`.

O script `src/secret/send_secret_packet.py` gera dois tipos de pacote:

- `set`: grava o token;
- `send`: envia token + mensagem.

## 5. Passo a passo da implementacao

### 5.1. `headers.p4`

Foram adicionados:

- constantes dos EtherTypes `0x88B5` e `0x88B6`;
- o header `secret_token_h`;
- dois campos no `header_t`: `secret_set` e `secret_msg`.

Dois campos separados foram usados para deixar claro, no codigo, quando o
pacote e de configuracao e quando e de mensagem.

### 5.2. `parser.p4`

Depois de extrair o Ethernet, o parser olha `hdr.ethernet.ether_type`.

- Se for `0x88B5`, extrai `hdr.secret_set`.
- Se for `0x88B6`, extrai `hdr.secret_msg`.
- Caso contrario, aceita o pacote sem cabecalho secreto, mas ele sera dropado
  no ingress.

Essa decisao segue o modelo de parser por estados da especificacao P4_16.

### 5.3. `secret.p4`

No ingress foram adicionados cinco registradores:

- `secret_token0`;
- `secret_token1`;
- `secret_token2`;
- `secret_token3`;
- `secret_ready`.

O fluxo ficou assim:

1. A tabela `forward` roda normalmente.
2. Se o pacote for `secret_set`, grava os quatro pedacos do token, marca
   `secret_ready = 1` e dropa o pacote.
3. Se o pacote for `secret_msg`, le os registradores e compara com o token do
   pacote.
4. Se o token nao bater, dropa.
5. Se o token bater, nao altera o drop e o pacote segue pela porta escolhida.
6. Se nao houver cabecalho secreto, dropa.

### 5.4. `send_secret_packet.py`

O script aceita token em dois formatos:

- 16 bytes em texto;
- 32 digitos hexadecimais.

Exemplo de token hexadecimal:

```bash
00112233445566778899aabbccddeeff
```

Esse formato facilita o teste porque deixa visivel que o token tem exatamente
16 bytes.

## 6. Como apresentar os testes

Com o container rodando, compilar:

```bash
cd /home/dev/project/simulator
./p4_build.sh secret
```

Iniciar o switch:

```bash
./start_switch.sh secret
```

Em outro terminal, monitorar a porta 2:

```bash
sudo tcpdump -eni veth8 ether proto 0x88b6
```

Gravar o segredo:

```bash
cd /home/dev/project
sudo python3 src/secret/send_secret_packet.py set \
  --iface veth0 \
  --dst 00:00:00:00:00:02 \
  --token 00112233445566778899aabbccddeeff
```

Enviar mensagem com token correto:

```bash
sudo python3 src/secret/send_secret_packet.py send \
  --iface veth0 \
  --dst 00:00:00:00:00:02 \
  --token 00112233445566778899aabbccddeeff \
  --payload "mensagem autorizada"
```

Resultado esperado: o pacote aparece no `tcpdump` da `veth8`.

Enviar mensagem com token errado:

```bash
sudo python3 src/secret/send_secret_packet.py send \
  --iface veth0 \
  --dst 00:00:00:00:00:02 \
  --token ffeeddccbbaa99887766554433221100 \
  --payload "mensagem bloqueada"
```

Resultado esperado: o pacote nao aparece no `tcpdump`, porque foi dropado.

Na validacao final no simulador, a compilacao de `secret` terminou com sucesso. O pacote com token correto apareceu uma vez na porta de saida; o pacote com token errado, o pacote de configuracao e um pacote Ethernet comum nao apareceram na captura.

## 7. Resumo para apresentacao oral

A solucao cria um protocolo Ethernet simples. Um tipo de pacote grava o segredo
no switch e outro tipo transporta mensagens. O parser identifica o tipo pelo
EtherType, o ingress usa registradores para guardar e comparar o token, e a
tabela de encaminhamento MAC original continua responsavel por escolher a porta
de saida. Isso atende ao requisito de manter o segredo dentro do switch e evita
alteracoes no control plane, seguindo as dicas do proprio repositorio.

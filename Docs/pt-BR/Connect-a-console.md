<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Conectar um console

O computador e o console precisam estar na mesma rede. Digite o endereço IP do console uma vez em **Configurações > Endereços dos consoles**. Todas as ferramentas usam esse endereço.

Você encontra o endereço no console:

| Console | Menu |
| --- | --- |
| PS3 | Configurações > Configurações de rede > Lista de configurações e status de conexão |
| PS4 | Configurações > Rede > Exibir status da conexão à Internet |
| PS5 | Configurações > Rede > Status da conexão > Exibir status da conexão |

Defina um endereço fixo para o console no seu roteador. Caso contrário, o endereço pode mudar após uma reinicialização.

[Procurar consoles](Tools-for-all-consoles.md#procurar-consoles) faz uma busca na rede e preenche o endereço para você.

## Serviços no console

Um console só responde quando há um serviço em execução nele. Esses serviços fazem parte de um custom firmware ou de payloads.

### PS3

| Serviço | Porta | Fornecido por |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Interface web | 80 | webMAN MOD |

### PS4

| Serviço | Porta | Fornecido por |
| --- | --- | --- |
| Receptor de payloads | 9090 | GoldHEN (BinLoader Server). Ele é encerrado depois de cada payload e precisa ser ativado novamente |
| Receptor de payloads | 9020, 9021 | Hosts de exploit, loader de ELF |
| FTP | 2121 | GoldHEN |
| Instalador de pacotes | 12800 | Remote Package Installer |

### PS5

| Serviço | Porta | Fornecido por |
| --- | --- | --- |
| Loader de ELF | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Log do kernel | 3232, 9081 | klogsrv, etaHEN |
| Instalador de pacotes | 9090, 12800 | etaHEN |
| Instalador de pacotes | 12800 | Receptor do pkg-sender |
| Instalador de pacotes | 9040 | ezRemote |
| Interface web | 8080 | websrv |
| Shell | 2323 | shsrv |
| Gerenciador de payloads | 8084 | Payload Manager |

A ferramenta **Verificação de portas**, na página do PS5, mostra quais deles respondem.

## Ordem no PS5

1. Inicie o exploit para o seu firmware. Os links estão na aba **Guias**.
2. Envie um loader de ELF ou o etaHEN, se o exploit não iniciar nenhum loader.
3. Envie o `ftpsrv` ou o etaHEN antes de usar uma ferramenta que precisa de FTP.
4. Abra a ferramenta no PS Multi Tools.

Os payloads estão na aba **Downloads**. A ferramenta **Envio de payloads** os envia.

## Serviços no computador

Em algumas funções, é o contrário, e o console se conecta ao computador:

| Função | Porta no computador |
| --- | --- |
| Servidor de rede para o PS3 (ps3netsrv) | 38008 |
| Envio de PKG | 19397, e 19398 quando o envio passa pelo GoldHEN. Você pode alterar a primeira na página da ferramenta |

O firewall precisa permitir essas conexões. O Windows pergunta na primeira vez que o serviço é iniciado. Escolha redes privadas. No Linux, libere a porta, por exemplo com `sudo ufw allow 38008/tcp`.

## O console não responde

1. Verifique se o serviço está em execução. Depois de reiniciar o console, é preciso iniciá-lo novamente.
2. Verifique o endereço IP no console. Ele pode ter mudado.
3. Abra **Verificação de portas** para o PS5 ou a interface web do webMAN MOD para o PS3.
4. O modo de repouso desativa os serviços de rede.
5. No macOS, permita o PS Multi Tools em Ajustes do Sistema > Privacidade e Segurança > Rede Local. No iPhone e no iPad, permita-o em Ajustes > Privacidade e Segurança > Rede Local.
6. Uma VPN no computador, celular ou tablet pode ocultar a rede doméstica. Desative-a para testar.

<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Ligação a uma consola

O computador e a consola têm de estar na mesma rede. Introduza uma vez o endereço IP da consola em **Definições > Endereços das consolas**. Todas as ferramentas usam esse endereço.

O endereço aparece na consola:

| Consola | Menu |
| --- | --- |
| PS3 | Definições > Definições de rede > Lista de definições e estado da ligação |
| PS4 | Definições > Rede > Ver estado da ligação |
| PS5 | Definições > Rede > Estado da ligação > Ver estado da ligação |

Defina no router um endereço fixo para a consola. Caso contrário, o endereço pode mudar depois de um reinício.

[Procurar consolas](Tools-for-all-consoles.md#procurar-consolas) procura na rede e preenche o endereço por si.

## Serviços na consola

Uma consola só responde quando tem um serviço em execução. Estes serviços fazem parte de um custom firmware ou de payloads.

### PS3

| Serviço | Porta | Fornecido por |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Interface web | 80 | webMAN MOD |

### PS4

| Serviço | Porta | Fornecido por |
| --- | --- | --- |
| Recetor de payloads | 9090 | GoldHEN (BinLoader Server). Encerra depois de cada payload e tem de ser ativado novamente |
| Recetor de payloads | 9020, 9021 | Hosts de exploit, loader de ELF |
| FTP | 2121 | GoldHEN |
| Instalador de pacotes | 12800 | Remote Package Installer |

### PS5

| Serviço | Porta | Fornecido por |
| --- | --- | --- |
| Loader de ELF | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Registo do kernel | 3232, 9081 | klogsrv, etaHEN |
| Instalador de pacotes | 9090, 12800 | etaHEN |
| Instalador de pacotes | 12800 | Recetor do pkg-sender |
| Instalador de pacotes | 9040 | ezRemote |
| Interface web | 8080 | websrv |
| Shell | 2323 | shsrv |
| Gestor de payloads | 8084 | Payload Manager |

A ferramenta **Verificação de portas**, na página da PS5, mostra quais deles respondem.

## Ordem na PS5

1. Inicie o exploit para o seu firmware. Os links estão no separador **Guias**.
2. Envie um loader de ELF ou o etaHEN, se o exploit não iniciar nenhum loader.
3. Envie o `ftpsrv` ou o etaHEN antes de usar uma ferramenta que precisa de FTP.
4. Abra a ferramenta no PS Multi Tools.

Os payloads estão no separador **Transferências**. A ferramenta **Envio de payloads** envia-os.

## Serviços no computador

Em algumas funções, é ao contrário, e é a consola que se liga ao computador:

| Função | Porta no computador |
| --- | --- |
| Servidor de rede para a PS3 (ps3netsrv) | 38008 |
| Envio de PKG | 19397, e 19398 quando o envio passa pelo GoldHEN. Pode alterar a primeira na página da ferramenta |

A firewall tem de permitir estas ligações. O Windows pergunta no primeiro arranque do serviço. Escolha redes privadas. No Linux, permita as ligações nesta porta, por exemplo com `sudo ufw allow 38008/tcp`.

## A consola não responde

1. Verifique se o serviço está em execução. Depois de reiniciar a consola, é preciso iniciá-lo novamente.
2. Verifique o endereço IP na consola. Pode ter mudado.
3. Abra **Verificação de portas** para a PS5 ou a interface web do webMAN MOD para a PS3.
4. O modo de repouso desativa os serviços de rede.
5. No macOS, permita o PS Multi Tools em Definições do Sistema > Privacidade e segurança > Rede local. No iPhone e no iPad, permita-o em Definições > Privacidade e segurança > Rede local.
6. Uma VPN no computador, telemóvel ou tablet pode ocultar a rede doméstica. Desative-a para testar.

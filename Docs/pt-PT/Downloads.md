<!-- This guide comes from Translations/Guides/pt-PT.po. Change its texts there, see Docs/Translations.md. -->

# Transferências

O separador **Transferências** de uma consola lista homebrew, payloads, exploits, firmware e programas para computador.

| Coluna | Significado |
| --- | --- |
| Nome | Nome, autor e uma breve observação |
| Categoria | Também disponível como botões de filtro |
| Versão e origem | GitHub, Sony, RetroArch ou Espelho |
| Tamanho | Tamanho da versão conhecida |
| Seta | Abre a página do projeto |

**Transferir** inicia a transferência imediatamente. O progresso aparece na página **Atividade**. Quando a transferência de um ficheiro comprimido termina, a mensagem oferece a extração.

## Que versão é transferida

- **GitHub**: o programa procura a versão mais recente que contém o ficheiro. Se não for possível aceder ao GitHub, transfere a versão da lista.
- **Sony**: “Software do sistema mais recente” lê a mesma lista de atualizações que a consola usa e transfere o ficheiro da Sony.
- **Espelho**: o firmware mais antigo e os ficheiros sem página oficial vêm do servidor do autor.

As transferências continuam após uma interrupção, se o servidor o permitir. Os ficheiros do GitHub são verificados com o respetivo valor SHA-256.

## Firmware

Os ficheiros de firmware têm o mesmo nome em todos os servidores. O programa guarda-os com a versão no nome, por exemplo `PS4UPDATE 9.00 recovery.PUP`. Renomeie o ficheiro antes de o copiar para uma unidade USB:

| Consola | Pasta na unidade | Nome do ficheiro |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Instalar um firmware mais recente pode eliminar a possibilidade de executar homebrew. Antes de atualizar, verifique com que versões de firmware o seu exploit é compatível.

## Servidor próprio

Se mantém um espelho próprio com as mesmas pastas, introduza o respetivo endereço nas definições, em **Transferências**.

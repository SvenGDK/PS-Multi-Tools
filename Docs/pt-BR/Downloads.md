<!-- This guide comes from Translations/Guides/pt-BR.po. Change its texts there, see Docs/Translations.md. -->

# Downloads

A aba **Downloads** de um console lista homebrew, payloads, exploits, firmware e programas para computador.

| Coluna | Significado |
| --- | --- |
| Nome | Nome, autor e uma breve observação |
| Categoria | Também disponível como botões de filtro |
| Versão e origem | GitHub, Sony, RetroArch ou Espelho |
| Tamanho | Tamanho da versão conhecida |
| Seta | Abre a página do projeto |

**Baixar** inicia o download imediatamente. O progresso aparece na página **Atividade**. Quando o download de um arquivo compactado termina, a mensagem oferece a extração.

## Qual versão é baixada

- **GitHub**: o programa procura a versão mais recente que contém o arquivo. Se não for possível acessar o GitHub, ele baixa a versão da lista.
- **Sony**: “Software do sistema mais recente” lê a mesma lista de atualizações que o console usa e baixa o arquivo da Sony.
- **Espelho**: firmwares mais antigos e arquivos sem página oficial vêm do servidor do autor.

Os downloads continuam após uma interrupção, se o servidor permitir. Os arquivos do GitHub são verificados com o valor SHA-256 deles.

## Firmware

Os arquivos de firmware têm o mesmo nome em todos os servidores. O programa os salva com a versão no nome, por exemplo `PS4UPDATE 9.00 recovery.PUP`. Renomeie o arquivo antes de copiá-lo para uma unidade USB:

| Console | Pasta na unidade | Nome do arquivo |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Instalar um firmware mais novo pode eliminar a possibilidade de executar homebrew. Antes de atualizar, verifique com quais firmwares o seu exploit é compatível.

## Servidor próprio

Se você mantém um espelho próprio com as mesmas pastas, digite o endereço dele nas configurações, em **Downloads**.

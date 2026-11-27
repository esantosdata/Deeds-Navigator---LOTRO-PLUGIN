# Deeds Navigator para LOTRO

[Read in English](README.md) · [Guia do jogador (PDF)](docs/guia-do-jogador-pt-br.pdf)

Bom dia! Meu nome é Hyper e sou desenvolvedor na área de MMORPGs. Comecei a jogar LOTRO há pouco tempo e me peguei pensando por que não tinha começado antes. Estou gostando muito do jogo. Quando procurei addons e guias de interface, encontrei principalmente edições de XML e alguns addons úteis. No começo, me senti um pouco perdido. Para quem está chegando, o jogo pode ser pouco intuitivo, e vejo certa beleza nisso. Pensando nisso, criei uma ferramenta que pode ajudar. Fique à vontade para contar o que achou e sugerir melhorias. Também estou aprendendo a jogar.

Uma dica para o primeiro uso. Depois de instalar, abra o atalho **Deeds Navigator** e procure o ícone na bandeja do Windows, perto do relógio. O menu do botão direito tem a opção **Importar histórico**. Dentro do jogo, use `/deeds pt` ou escolha **PT-BR** em **Opções** no guia. A escolha vale no próximo carregamento do plugin.

Eu jogava havia cerca de seis dias quando comecei os testes. Esta versão ainda está em teste. O plugin usa a interface Lua do LOTRO, o auxiliar lê as informações visíveis no minimapa e no rastreador, e o LOTRO Companion faz a importação inicial do histórico.

![Diário do Deeds Navigator com a contagem de abates da conquista Algoz de Moscas-foice](docs/screenshots/journal.png)

## Download

[**Baixar DeedsNavigator.zip para Windows**](https://github.com/esantosdata/Deeds-Navigator---LOTRO-PLUGIN/releases/download/v0.3.7/DeedsNavigator.zip)

O ZIP contém o instalador **0.3.7** e os dois guias do jogador. Use o cliente LOTRO de 64 bits. O instalador inclui o plugin, o auxiliar do Windows e o LOTRO Companion.

Os espelhos compartilhados por Hyper estão no [UploadNow](https://uploadnow.io/s/e4915091-ddab-423f-bb48-e4da38c19458) e no [Google Drive](https://drive.google.com/file/d/1gaiz3WMj56c_LP7bTo44IL-zUTqa16yB/view?usp=drive_link). Compare o ZIP baixado com as somas abaixo. [Relatório do VirusTotal para este SHA-256](https://www.virustotal.com/gui/file/c8ddefc9665e44ef263153619dbd1e5795c88b937b9115951163a67afe7ce843)

| Soma de verificação de `DeedsNavigator.zip` | Valor |
| --- | --- |
| SHA-256 | `c8ddefc9665e44ef263153619dbd1e5795c88b937b9115951163a67afe7ce843` |
| MD5 | `8708218d414a34456bedbd41ab81ddfd` |

## Instalação e primeiro import

1. Extraia o ZIP e execute `DeedsNavigator-Setup-0.3.7.exe`. Selecione a pasta do LOTRO que contém `x64`. A pasta de dados padrão do jogo é `Documentos\The Lord of the Rings Online`. Use **Procurar** se o cliente usa outro local.
2. Clique em **Instalar** e abra o atalho na Área de Trabalho. Deixe o auxiliar na bandeja.
3. Entre no mundo com o personagem que quer importar. Abra **Importar histórico** no menu da bandeja. No Companion, selecione **Misc** e **Import from LOTRO**. Marque **Deeds Status** e **Quests Status**, clique em **Refresh**, selecione o personagem e clique em **Start**. O auxiliar repassa o histórico ao plugin. [Guia de importação do LOTRO Companion](https://github.com/LotroCompanion/lotro-companion-doc/blob/master/UserManual/Overview/main.md#character-import)
4. Em uma conta nova, saia do LOTRO uma vez com o auxiliar aberto para preparar o carregamento automático. Entre no mundo de novo e digite `/deeds`. Para carregar o plugin manualmente na sessão atual, use `/plugins load DeedsNavigator`.

## Como usar

- **Diário.** Busque conquistas em português ou inglês. Filtre por região, área, tipo e estado. Marque **Com rota** para encontrar deeds com pontos no mapa. A ficha mostra o progresso, os objetivos e as recompensas disponíveis.
- **Mapa da área e mapa da rota.** O mapa da área usa bússolas para pontos de exploração e pins vermelhos para áreas de caça. Para guiar até um ponto de uma deed, clique em **Abrir rota no mapa** e selecione um pin. Passe o mouse sobre ele para ver o local e a conquista.
- **Guia de Rota.** Abra pelo ícone azul junto ao minimapa. Deixe o auxiliar aberto e o LOTRO em primeiro plano. Para a leitura automática, mantenha o norte no topo do minimapa, com coordenadas e indicador do personagem visíveis.
- **Progresso de extermínio.** Adicione a conquista ao rastreador no Diário de Conquistas do LOTRO e deixe a contagem visível. Use **Contagem** se quiser informar o valor à mão. Um pin compartilhado entre etapas normal e avançada fica disponível enquanto houver uma deed ligada a ele por concluir.
- **Opções.** Ajuste a distância para marcar um ponto e a validade da posição. Controle a leitura automática, o diagnóstico, as áreas de caça, os pontos visitados e as janelas visíveis. O modo de dados locais exige uma fonte compatível.

[Filtros](docs/screenshots/filters.png) · [Mapa da rota](docs/screenshots/route-map.png) · [Guia de Rota](docs/screenshots/route-guide.png) · [Atalho no minimapa](docs/screenshots/minimap-shortcut.png) · [Opções](docs/screenshots/options.png) · [Instalador](docs/screenshots/installer.png)

## Comandos

| Comando | O que faz |
| --- | --- |
| `/deeds` ou `/deeds diario` | Abre o diário |
| `/deeds rotas` | Mostra deeds com rota |
| `/deeds guia` ou `/deeds seta` | Abre o Guia de Rota |
| `/deeds resumo` | Abre o resumo no mapa |
| `/deeds mapa` | Abre o mapa da área |
| `/deeds mapa rota` | Abre a rota da deed selecionada |
| `/deeds opcoes` | Abre as opções |
| `/deeds fechar` | Fecha as janelas do plugin |
| `/deeds pt` ou `/deeds en` | Escolhe o idioma para o próximo carregamento |
| `/deeds help` | Mostra a lista rápida de comandos |

Os comandos também aceitam os prefixos `/dn`, `/deednav`, `/deedsnavigator` e `/pf`.

## Projeto e feedback

- [Guia do jogador PT-BR (PDF)](docs/guia-do-jogador-pt-br.pdf) e [English player guide (PDF)](docs/player-guide-en.pdf) trazem o passo a passo com capturas de tela.
- [Instruções para gerar o instalador](docs/build-windows.md) a partir deste repositório.
- [Enviar feedback ou relatar um problema](https://github.com/esantosdata/Deeds-Navigator---LOTRO-PLUGIN/issues). Inclua a versão do plugin e a sequência de ações que levou ao problema.

Projeto de **Hyperz**. O código de rotas deriva de **Pathfinder**, por mennigju, sob a [licença MIT](LICENSE). O [LOTRO Companion](https://github.com/LotroCompanion/lotro-companion) é um projeto independente e o instalador inclui os seus avisos de licença. As artes e os dados do LOTRO pertencem aos respectivos titulares.

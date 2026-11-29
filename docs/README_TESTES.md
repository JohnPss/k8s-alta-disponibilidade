# Roteiro prático: Kubernetes e alta disponibilidade

Roteiro baseado na implementação da `main` inspecionada em 28/11/2026, commit `20cdf2b`. Execute um bloco por vez e confira o resultado antes de avançar. Os resultados abaixo são expectativas de teste; a criação deste documento não representa execução dos experimentos.

## Ferramentas e organização

- **Docker:** permite criar imagens e executar contêineres. Neste projeto, o driver Docker fornece o ambiente onde o Minikube executa o nó local.
- **Minikube:** prepara e administra um ambiente Kubernetes local. Um cluster é o conjunto de máquinas administradas pelo Kubernetes; aqui há um nó local.
- **Kubernetes:** administra os pods e tenta manter a quantidade e o estado definidos nos manifestos.
- **kubectl:** cliente de terminal que envia pedidos ao Kubernetes e consulta seu estado.
- **Imagem:** pacote com o programa e as dependências. **Contêiner:** execução desse pacote. **Pod:** unidade administrada pelo Kubernetes, contendo um ou mais contêineres.

Use o **Terminal 1** para comandos, o **Terminal 2** para acompanhar mudanças e o navegador para observar o painel. `Ctrl+C` encerra um acompanhamento ou gerador de tráfego sem desligar a aplicação. No gerador HPA, também remove o pod de carga.

## 1. Pasta e ferramentas

```bash
cd "/home/lucas-roseno/CEFET/6 periodo/Sistemas operacionais/k8s-alta-disponibilidade"
docker info
minikube version
kubectl version --client
```

`docker info` deve mostrar informações do cliente e do servidor Docker. Corrija erros de conexão ou permissão antes de continuar. O comando deste roteiro é `docker info`, não `docker init`.

`minikube version` e `kubectl version --client` mostram versões das ferramentas; não comprovam que o cluster está funcionando.

## 2. Preparar o cluster

```bash
./scripts/setup-cluster.sh
kubectl config current-context
kubectl get nodes
```

O script usa por padrão quatro CPUs e 6144 MB de RAM, driver Docker e rede Calico. Habilita metrics-server, constrói a imagem `api:1.6` e obtém PostgreSQL e BusyBox. A primeira preparação precisa de internet.

O contexto deve ser `minikube` para este roteiro com perfil padrão. Confirme isso antes dos comandos que modificam recursos. O nó deve ficar `Ready`. Nó é a máquina que executa os pods.

## 3. Implantar a aplicação

```bash
./scripts/deploy.sh
kubectl get pods -n ha-demo
```

O script aplica os arquivos de `k8s/` e aguarda os rollouts do banco e da API. Espere três pods `api-...` e um `postgres-0` prontos. Se já houver HPA ou escala anterior, normalize a quantidade conforme o passo 6.

| Coluna | Interpretação |
|---|---|
| NAME | Nome do pod |
| READY | Contêineres principais prontos, normalmente 1/1 |
| STATUS | Running indica execução |
| RESTARTS | Reinícios de contêineres |
| AGE | Tempo desde a criação do pod |

`-n ha-demo` seleciona o namespace que agrupa os recursos do projeto. Pending, ContainerCreating e Init podem aparecer durante a inicialização. A API tem um contêiner inicial que aguarda a porta do PostgreSQL.

No Terminal 2:

```bash
kubectl get pods -n ha-demo -w
```

`-w` acompanha mudanças continuamente. Ctrl+C encerra somente a observação.

## 4. Abrir e interpretar o painel

No Terminal 1:

```bash
URL=$(minikube service api -n ha-demo --url)
echo "$URL"
```

Abra o endereço no navegador. A variável URL existe apenas no terminal onde foi definida; repita a definição se mudar de terminal ou reiniciar o ambiente.

| Campo | Significado |
|---|---|
| Pod respondendo agora | Cópia que respondeu à consulta |
| Endereço IP / Nó | Endereço interno do pod e onde ele executa |
| Versão | Texto de configuração APP_VERSION, não a tag da imagem |
| Total de visitas | Contagem no banco compartilhado |
| Requisições / Falhas | Tentativas e falhas observadas pela página atual |
| Média · últimas 50 | Tempo médio das últimas cinquenta tentativas HTTP |
| Pods respondendo | Nomes que responderam nos últimos oito segundos |

O painel faz cinco consultas concorrentes por rodada, aproximadamente uma rodada por segundo se as respostas forem rápidas. Deixar a página aberta aumenta visitas. Cartões desaparecem após quinze segundos sem resposta. O painel não consulta o inventário de pods do Kubernetes; use kubectl para confirmar a quantidade real.

## 5. Distribuição das requisições

```bash
./scripts/traffic.sh
```

Observe horário, nome do pod e visitas. Nomes diferentes mostram que diferentes cópias atendem pelo mesmo endereço. Não há garantia de alternância perfeita entre pods. Todas usam o mesmo banco. Encerre com Ctrl+C.

## 6. Remover uma cópia: autorrecuperação

Prepare três réplicas sem controle automático:

```bash
kubectl delete hpa api -n ha-demo --ignore-not-found
kubectl scale deployment api -n ha-demo --replicas=3
kubectl rollout status deployment/api -n ha-demo
```

Selecione e remova um pod da API:

```bash
POD=$(kubectl get pods -n ha-demo -l app=api -o jsonpath='{.items[0].metadata.name}')
echo "$POD"
kubectl delete pod "$POD" -n ha-demo
kubectl rollout status deployment/api -n ha-demo
```

`-l app=api` seleciona pods com essa identificação. Observe outro nome surgir. A ordem de manter três cópias continua vigente; por isso a cópia removida é reposta. As outras podem atender durante a reposição, mas falhas pontuais ainda podem ocorrer.

## 7. Simular um contêiner não saudável

```bash
curl -X POST "$URL/api/crash"
```

A resposta informa qual pod recebeu o pedido. A rota cria uma marca de falha; as verificações de saúde passam a falhar. Após falhas consecutivas, o Kubernetes reinicia o contêiner. Observe RESTARTS aumentar no mesmo pod. Pode levar dezenas de segundos; não é instantâneo.

Diferença: remover o pod cria outro pod; a liveness reinicia um contêiner dentro do pod existente. Aguarde a estabilização antes de avançar.

## 8. Escalar manualmente de três para dez

```bash
kubectl scale deployment api -n ha-demo --replicas=10
kubectl rollout status deployment/api -n ha-demo
kubectl get deployment api -n ha-demo
```

Observe sete novas cópias e READY 10/10 ao concluir. O painel detecta nomes conforme recebe respostas e pode demorar para observar todos.

Volte à configuração de três cópias:

```bash
kubectl scale deployment api -n ha-demo --replicas=3
kubectl rollout status deployment/api -n ha-demo
```

Agora os pods retirados não serão repostos, pois o estado desejado mudou para três.

## 9. Persistência ao recriar o banco

Feche o painel e pare traffic.sh para reduzir consultas concorrentes. Consulte uma vez e anote visits:

```bash
curl -s "$URL/api/whoami"
kubectl get pvc -n ha-demo
```

O PVC data-postgres-0 deve estar Bound: o pedido de armazenamento foi associado a um volume.

```bash
kubectl delete pod postgres-0 -n ha-demo
kubectl rollout status statefulset/postgres -n ha-demo --timeout=180s
curl -s "$URL/api/whoami"
kubectl get pvc -n ha-demo
```

O pod é recriado com o mesmo nome e reutiliza o PVC. A contagem deve continuar, com mais uma visita registrada pela nova consulta se não houver outros clientes. Compare também AGE do pod. Não remova o PVC neste teste. Isso não verifica recuperação após perda do disco nem restauração de backup.

## 10. Degradação enquanto o banco está desligado

Abra novamente o painel. Mantenha a API funcionando e reduza apenas o banco a zero:

```bash
kubectl scale statefulset postgres -n ha-demo --replicas=0
```

Aguarde postgres-0 desaparecer e consulte:

```bash
curl -i "$URL/api/whoami"
```

Espere HTTP 200 com visits null e db indisponível. A aplicação atende, mas não registra a visita. O painel pode manter o último valor conhecido. O contador de falhas HTTP pode não aumentar porque a resposta HTTP foi recebida com sucesso.

Restaure antes de continuar:

```bash
kubectl scale statefulset postgres -n ha-demo --replicas=1
kubectl rollout status statefulset/postgres -n ha-demo --timeout=180s
```

A prontidão da API não consulta o banco; por isso ela permanece disponível durante a degradação. Novos pods da API ainda precisam passar pela espera inicial do banco.

## 11. Configuração e atualização gradual

```bash
kubectl patch configmap api-config -n ha-demo --type merge \
  -p '{"data":{"APP_MESSAGE":"Teste do Lucas","APP_COLOR":"#16a34a","APP_VERSION":"2.0"}}'
kubectl rollout restart deployment/api -n ha-demo
kubectl rollout status deployment/api -n ha-demo
```

Os valores do ConfigMap chegam aos processos quando iniciam. O restart solicita a substituição gradual dos pods. Observe novos pods, mensagem e cor; o painel pode mostrar versões misturadas durante a transição. A estratégia tenta manter as cópias disponíveis enquanto as novas ficam prontas.

APP_VERSION 2.0 é apenas um texto; este teste não altera o código nem a imagem.

Restaure o ConfigMap do repositório e recrie as cópias:

```bash
kubectl apply -f k8s/10-configmap.yaml
kubectl rollout restart deployment/api -n ha-demo
kubectl rollout status deployment/api -n ha-demo
```

## 12. Isolamento de rede

Com o banco pronto, teste uma conexão a partir da API:

```bash
kubectl exec -n ha-demo deployment/api -- \
  python -c 'import socket; s=socket.create_connection(("postgres",5432),timeout=3); print("Conexao permitida"); s.close()'
```

Espere Conexao permitida. Agora crie um pod temporário sem a identificação app=api:

```bash
kubectl run teste-rede -n ha-demo \
  --image=busybox:1.36 \
  --image-pull-policy=IfNotPresent \
  --restart=Never \
  --command -- sh -c \
  'if nc -z -v -w 3 postgres 5432; then echo CONECTOU; else echo NAO_CONECTOU; fi'
```

Depois de alguns segundos:

```bash
kubectl logs teste-rede -n ha-demo
```

Espere NAO_CONECTOU. Se o primeiro teste conectou e o banco continua pronto, o contraste é consistente com o bloqueio pela NetworkPolicy. Uma falha isolada de conexão não comprova o motivo. Se ainda estiver criando o contêiner, aguarde e repita logs.

Limpeza:

```bash
kubectl delete pod teste-rede -n ha-demo
```

## 13. Escala automática por CPU

```bash
kubectl apply -f extras/50-hpa.yaml
```

No Terminal 2, encerre o watch anterior com Ctrl+C e execute:

```bash
kubectl get hpa -n ha-demo -w
```

No Terminal 1:

```bash
./scripts/load-hpa.sh
```

O script cria um gerador de carga para /api/cpu. Observe TARGETS e REPLICAS. A meta de 50% refere-se ao pedido de CPU configurado para os pods, não a metade do notebook. O mecanismo ajusta entre três e dez réplicas conforme as métricas; não precisa saltar diretamente para dez.

Ctrl+C no Terminal 1 interrompe a carga e remove o gerador. A redução das réplicas pode levar minutos. Se a métrica estiver unknown, confira metrics-server e aguarde disponibilidade de medições.

Ao terminar, volte ao controle manual:

```bash
kubectl delete hpa api -n ha-demo
kubectl scale deployment api -n ha-demo --replicas=3
kubectl rollout status deployment/api -n ha-demo
```

## 14. Medir autorrecuperação

Use três réplicas e HPA removido. O script sobrescreve o CSV de resultados, portanto preserve uma cópia:

```bash
cp relatorio/dados/selfheal.csv \
  "relatorio/dados/selfheal.backup-$(date +%Y%m%d-%H%M%S).csv"
./scripts/measure-selfheal.sh 5
```

Resultados em relatorio/dados/selfheal.csv:

| Campo | Significado |
|---|---|
| execucao | Número da rodada |
| segundos_ate_ready | Tempo observado até três pods prontos, excluindo o removido |
| erros_http | Consultas HTTP malsucedidas |
| total_requisicoes | Consultas feitas na rodada |

O tempo inclui as consultas de observação do script. HTTP 200 em modo degradado não comprova uma escrita no banco. O experimento altera arquivos de dados locais; confira git diff antes de publicar resultados.

## 15. Recuperação sem internet

Com o ambiente já preparado:

```bash
minikube image ls
```

Confira api:1.6, postgres:16-alpine e busybox:1.36, possivelmente com prefixos nos nomes. Desconecte temporariamente a rede externa, mantendo o cluster local, e repita a remoção de um pod da API conforme passo 6. Observe a criação de outra cópia e o atendimento. Reconecte a rede ao terminar.

Não execute setup do zero desconectado. Este teste verifica uso do cache já preparado, não instalação offline. Se perder o acesso local à página ao trocar a conexão, diferencie o problema de acesso do estado dos pods consultando kubectl.

## 16. Rotas e diagnóstico

| Método e rota | Função |
|---|---|
| GET / | Painel |
| GET /api/whoami | Dados do pod e tentativa de registrar visita |
| GET /healthz | Saúde; responde 500 após marca de falha |
| GET /readyz | Prontidão HTTP, independente do banco |
| POST /api/crash | Marca um contêiner como não saudável |
| GET /api/cpu?ms=200 | Gera trabalho durante um intervalo solicitado |

```bash
curl -i "$URL/healthz"
curl -i "$URL/readyz"
curl -s "$URL/api/cpu?ms=200"
kubectl get pods -n ha-demo -o wide
kubectl top pods -n ha-demo
kubectl logs -n ha-demo deployment/api --tail=50
kubectl logs -n ha-demo postgres-0 --tail=50
kubectl get events -n ha-demo --sort-by=.metadata.creationTimestamp
```

top depende de métricas disponíveis. logs mostra mensagens dos programas; events mostra acontecimentos do Kubernetes. Para detalhes de um pod, copie seu nome da listagem e use `kubectl describe pod NOME_DO_POD -n ha-demo`, substituindo NOME_DO_POD.

## 17. Parar, retomar ou descartar

Para parar preservando o ambiente:

```bash
minikube stop
```

Para retomar:

```bash
minikube start
kubectl get pods -n ha-demo
URL=$(minikube service api -n ha-demo --url)
echo "$URL"
```

Para descartar os recursos e dados da demonstração:

```bash
./scripts/reset.sh
```

**Reset apaga o namespace e seus recursos, incluindo o PVC. Trate como descarte dos dados do banco.** O script pede confirmação; a opção -y pula essa confirmação. Depois, `./scripts/deploy.sh` recria os recursos.

## Checklist de execução

Marque apenas depois de observar o resultado correspondente:

- [ ] Ferramentas acessíveis; Docker servidor respondendo.
- [ ] Nó Ready no contexto correto.
- [ ] Três pods da API e um do banco prontos.
- [ ] Painel acessível e distribuição observada.
- [ ] Pod removido reposto por outro.
- [ ] Contêiner marcado como não saudável reiniciado.
- [ ] Escala manual 3 → 10 → 3.
- [ ] Contador preservado após recriação do banco.
- [ ] Degradação observada e banco restaurado.
- [ ] Configuração alterada gradualmente e restaurada.
- [ ] Conexão permitida e conexão bloqueada comparadas.
- [ ] HPA sob carga observado e depois removido.
- [ ] Medição registrada, preservando os dados anteriores.
- [ ] Recuperação com imagens em cache observada offline.

## Limites da demonstração

Um nó e um banco não oferecem redundância contra perda da máquina ou do armazenamento. As rotas de falha e carga e a senha de demonstração são recursos de laboratório. Os testes deste roteiro não certificam segurança ou disponibilidade para produção.

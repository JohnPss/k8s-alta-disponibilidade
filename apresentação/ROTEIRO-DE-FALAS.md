# Roteiro de falas — Kubernetes e alta disponibilidade

**Grupo G3 · 30/12 · 40 minutos de apresentação e demonstração · arguição depois**
**Como usar:** o texto entre aspas é a fala sugerida, pronta para ser lida ou ensaiada. As ações entre colchetes são instruções para quem opera o computador; não devem ser lidas. Os horários são metas, não promessas de duração dos comandos.

| Pessoa | Slides | Janela |
|---|---:|---:|
| Thallys | 1–3 | 00:00–04:00 |
| Luiz Fernando | 4–8 | 04:00–11:00 |
| João Vitor | 9 + terminal | 11:00–15:00 |
| Lucas | 10 + demo | 15:00–19:00 |
| João Pedro | 11–14 + demo | 19:00–28:00 |
| Ahmed | 15–16 + demo | 28:00–32:00 |
| Bernardo | 17–18 + demo | 32:00–36:00 |
| Hugo | 19–22 | 36:00–40:00 |

## Preparação antes de iniciar o cronômetro

**Responsável pelo computador:** executar este bloco no terminal principal, antes da apresentação. Todos os blocos seguintes presumem que esse terminal está na raiz do repositório. Se outro terminal for aberto, repita apenas o `cd` nele. Confira o contexto antes de alterar o cluster.

```bash
cd "/home/lucas-roseno/CEFET/6 periodo/Sistemas operacionais/k8s-alta-disponibilidade"
kubectl config current-context
kubectl get nodes
kubectl get pods -n ha-demo
kubectl get hpa -n ha-demo
URL=$(minikube service api -n ha-demo --url)
printf 'URL da API: %s\n' "$URL"
kubectl get deployment api -n ha-demo -o jsonpath='{.spec.template.spec.containers[?(@.name=="api")].image}{"\n"}'
```

**O que conferir:** o contexto deve ser o Minikube pretendido, o nó deve estar `Ready`, três pods da API e `postgres-0` devem estar prontos. `kubectl get hpa` pode dizer `No resources found`: é o estado desejado antes da escala manual. A imagem declarada no repositório consultado é `api:1.6`; confirme o que está implantado antes de falar sobre versões. Se o cluster não estiver pronto, prepare-o **antes** de iniciar o cronômetro com `./scripts/setup-cluster.sh` e `./scripts/deploy.sh`; a preparação inicial das imagens pode exigir internet. Abra o painel no navegador pela URL impressa. Deixe um segundo terminal disponível para as demos que precisam de acompanhamento. Nunca use `scripts/reset.sh` durante a apresentação, pois ele remove o namespace e pode descartar o PVC.

## 1 — Thallys · Abertura (00:00–00:45)

**Fala:** “Boa noite. Nosso tema é alta disponibilidade com Kubernetes. Imaginem a entrada de um show muito disputado: muita gente chega ao mesmo tempo, e a bilheteria precisa continuar atendendo mesmo se um guichê parar. Usamos essa imagem para explicar o sistema. Na aplicação de verdade, cada pedido registra uma **visita**, não vende um ingresso real. Vamos mostrar como as cópias da API dividem esses pedidos, como o Kubernetes reage a falhas e o que acontece com os registros.”

**Ação:** apontar título e avançar.

## 2 — Thallys · O problema (00:45–02:20)

**Fala:** “Se existe um servidor só, ele é um ponto único de falha. Se o processo trava, ninguém recebe resposta. Se a procura aumenta de repente, a fila cresce. E se os dados ficam apenas na memória desse processo, reiniciar pode apagar o que foi registrado. Pensem em um único atendente com um caderno que só existe na cabeça dele: quando ele sai, atendimento e memória somem juntos. A solução precisa tratar três coisas diferentes: continuar respondendo, aumentar a capacidade e guardar os dados fora dos processos que podem ser substituídos. Um único computador ainda pode falhar; vamos voltar a esse limite no final.”

## 3 — Thallys · Quatro metas (02:20–04:00)

**Fala:** “Nossas quatro metas são: primeiro, repor uma cópia que desaparece ou reiniciar um contêiner que não passa na verificação de saúde; segundo, trocar as cópias gradualmente durante uma atualização; terceiro, passar de três para dez cópias e observar a escala automática; quarto, preservar visitas já gravadas e limitar quem alcança o banco. Essas metas não são a mesma coisa. Ter dez cópias não salva os dados se todas dependem de um banco sem volume. E ter um volume não impede uma parada se todas as cópias estiverem no mesmo nó. Agora o Luiz mostra as peças da solução.”

## 4 — Luiz Fernando · Entrada e balanceamento (04:00–05:20)

**Fala:** “O navegador entra por um único endereço, na porta 30080 do Minikube. Esse endereço é o Service. Ele funciona como a placa ‘bilheteria’: a pessoa usa a mesma entrada, independentemente do guichê que atenderá. Atrás dela estão três pods da API. Um pod é a unidade que o Kubernetes coloca para rodar; aqui, cada pod contém uma cópia da aplicação. O Service encaminha conexões a pods prontos. Como cada nova conexão pode escolher outro pod, veremos nomes diferentes respondendo. A distribuição não precisa ser perfeitamente um terço para cada um.”

## 5 — Luiz Fernando · Aplicação, banco e rede (05:20–07:00)

**Fala:** “A API é administrada por um Deployment: declaramos três cópias, e o Kubernetes tenta manter três. Ela pode ser trocada porque não guarda o histórico dentro do próprio contêiner. O PostgreSQL é diferente: usa um StatefulSet, que dá identidade estável ao pod `postgres-0`, e um PVC, o pedido de um volume persistente. É como trocar o atendente sem jogar fora o livro de registros. ConfigMap guarda configurações e Secret fornece credenciais; neste projeto, a credencial é de demonstração. A NetworkPolicy, aplicada pelo Calico, deixa a API entrar no banco na porta 5432 e bloqueia um pod intruso sem a identificação autorizada.”

## 6 — Luiz Fernando · Caminho de uma visita (07:00–08:10)

**Fala:** “Vamos acompanhar um único pedido. O navegador chama `/api/whoami` pelo Service. Uma cópia pronta recebe a chamada e identifica seu nome e seu IP. Ela tenta gravar uma visita no PostgreSQL; o banco fica atrás da regra de rede que acabamos de ver. A resposta volta com o nome do pod e, quando o banco está disponível, com o total compartilhado de visitas. Assim, o nome muda entre cópias, mas o contador pertence ao mesmo banco. Se o banco estiver fora, a API pode responder em modo degradado. Nesse caso, receber HTTP 200 significa que a API avisou sobre a falha; **não** significa que a visita foi gravada.”

## 7 — Luiz Fernando · Quem controla e quem executa (08:10–09:40)

**Fala:** “O Kubernetes separa decisão e execução. O control plane guarda o estado desejado: por exemplo, ‘quero três cópias’. Seus controladores comparam esse pedido com o que existe. Se restam duas, pedem outra. O scheduler escolhe onde colocá-la. No nó, o kubelet inicia os contêineres, verifica a saúde e reinicia os que falham. O kube-proxy participa do caminho do Service; o Calico aplica a política de rede. A analogia é um gerente que confere quantos guichês deveriam estar abertos e chama um substituto quando falta alguém. No nosso Minikube, gerente e guichês estão em um único nó local.”

## 8 — Luiz Fernando · Ligação com Sistemas Operacionais e offline (09:40–11:00)

**Fala:** “Por baixo do Kubernetes há recursos do Linux. Namespaces isolam a visão de processos e rede de cada contêiner. Cgroups impõem limites e reservas de CPU e memória; se a memória ultrapassa o limite, o processo pode ser encerrado por OOM. O volume coloca os dados fora da camada efêmera do contêiner, e o PostgreSQL usa seu log de escrita, o WAL, na recuperação. A preparação inicial do cluster e das imagens precisa de internet; a demonstração pode seguir sem rede externa quando as imagens já estão no cache. Isso não torna o nó imune a falhas. João Vitor vai mostrar o estado real do cluster.”

## 9 — João Vitor · Deploy declarativo (11:00–15:00)

**Fala de abertura:** “Agora saímos do desenho e consultamos o cluster. ‘Declarativo’ significa escrever nos arquivos o estado que queremos, em vez de criar cada contêiner manualmente. Vou confirmar que o nó está pronto, aplicar os manifestos e conferir os recursos.”

**Cole no terminal principal, na raiz do repositório:**

```bash
kubectl get nodes -o wide
./scripts/deploy.sh
kubectl get pods,svc,pvc -n ha-demo
kubectl logs -n ha-demo deployment/api -c wait-for-postgres --tail=12
```

**O que fazer:** deixe cada comando terminar. Enquanto o deploy aguarda, aponte no slide o PostgreSQL, o contêiner inicial `wait-for-postgres` e as três cópias da API. Ao final, mostre as linhas de pods, Service e PVC; o último comando é uma inspeção dos logs do contêiner inicial.

**Resultado esperado:** o nó aparece `Ready`; o script informa o rollout concluído; há três pods `api-...` e `postgres-0` prontos, Service `api` na porta 30080 e PVC `data-postgres-0` em `Bound`. Os logs podem ser curtos ou vazios se o banco já estava disponível. Se `kubectl apply` responder `unchanged`, os recursos já correspondiam aos manifestos; não diga que foram criados naquele instante.

**Fala ao inspecionar:** “O contêiner inicial espera a porta do PostgreSQL. Só depois a API inicia. `Ready` indica que a cópia passou na verificação para receber tráfego; `Bound` indica que o pedido de armazenamento foi associado a um volume. Com o cluster pronto, o Lucas mostra os pedidos chegando ao mesmo endereço.”

## 10 — Lucas · Bilheteria e balanceamento (15:00–19:00)

**Fala de abertura:** “Esta página é um painel de observação. As letras A, B e C são apelidos locais para as cópias que a página descobriu; o nome técnico do pod aparece abaixo. As letras nas respostas recentes indicam qual cópia respondeu. Uma página aberta já gera visitas ao banco. Vou gerar pedidos pelo terminal para vermos a distribuição pelo mesmo endereço.”

**Cole no terminal principal:**

```bash
kubectl get pods -n ha-demo -l app=api
URL=$(minikube service api -n ha-demo --url)
INTERVAL=0.4 ./scripts/traffic.sh
```

**O que fazer:** mostre o painel aberto, depois o terminal. Deixe o script imprimir aproximadamente 20 linhas e pressione `Ctrl+C`. Esse comando fica rodando até ser interrompido; o `Ctrl+C` encerra só o tráfego, não a API. A variável `URL` precisa ser definida neste terminal, pois variáveis de shell não passam automaticamente para outro terminal.

**Resultado esperado:** a coluna `POD` mostra nomes de mais de uma cópia ao longo dos pedidos e a coluna `VISITAS` tende a crescer. Não há ordem fixa nem divisão exatamente igual. Se aparecer `FALHA`, identifique a falha observada; não a apague da explicação. O painel pode mostrar menos cópias por alguns segundos porque conta respostas recentes, não consulta o inventário do Kubernetes.

**Fala ao observar:** “O endereço não mudou, mas os nomes dos pods que responderam mudaram. Isso mostra distribuição. O total de visitas vem do banco compartilhado. Para confirmar quantos pods existem agora, usamos `kubectl`, não apenas os cartões da página. João Pedro vai explicar como o sistema reage quando uma dessas cópias falha.”

## 11 — João Pedro · Controle e sondas (19:00–20:45)

**Fala:** “A regra do Deployment continua sendo ‘três cópias’. Um controlador observa a diferença entre o pedido e a realidade e tenta corrigi-la: esse é o control loop. Há também verificações de saúde com papéis distintos. O initContainer espera o banco na partida. A readiness decide se um pod já pode entrar no Service. A liveness verifica se o contêiner continua vivo e pode provocar seu reinício. Pensem em três perguntas: ‘já posso abrir este guichê?’, ‘ele está atendendo?’ e ‘precisa reiniciar o atendente?’. Se o banco cair depois que a API iniciou, as cópias existentes podem responder em modo degradado; novas cópias ainda esperam a porta do banco no initContainer.”

## 12 — João Pedro · Remover pod e testar liveness (20:45–23:45)

**Fala antes da exclusão:** “Vou apagar **um pod**, não o Deployment. Como o pedido continua sendo três, o ReplicaSet cria outro pod com nome novo. Os dois restantes podem continuar atendendo durante essa troca, mas uma falha HTTP pontual é possível.”

**Demo A — cole no terminal principal:**

```bash
kubectl get deployment api -n ha-demo
POD=$(kubectl get pods -n ha-demo -l app=api -o jsonpath='{.items[0].metadata.name}')
printf 'Pod escolhido: %s\n' "$POD"
kubectl delete pod "$POD" -n ha-demo --wait=false
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get pods -n ha-demo -l app=api
```

**O que fazer:** mostre o nome escolhido antes de apagar. Depois compare esse nome com os três nomes finais. O `rollout status` aguarda o Deployment voltar ao estado desejado; se der timeout, use `kubectl get pods -n ha-demo` para mostrar o estado real e siga a apresentação.

**Resultado esperado:** o pod apagado entra em `Terminating`, outro pod surge com nome diferente e o Deployment volta a `3/3` prontos. A reposição medida anteriormente levou 7,57 ± 1,54 s em cinco rodadas; não é um prazo garantido para esta execução.

**Fala depois:** “O nome removido desapareceu e outro apareceu; voltamos a três cópias prontas. A medição do slide é histórica, feita em cinco rodadas.”

**Demo B — só se houver tempo; cole no mesmo terminal:**

```bash
URL=$(minikube service api -n ha-demo --url)
curl -sS -X POST "$URL/api/crash"
kubectl get pods -n ha-demo -l app=api
```

**O que fazer e esperar:** a rota marca **a cópia que recebeu o POST** como não saudável. Aguarde cerca de 15 a 30 segundos e repita `kubectl get pods -n ha-demo -l app=api`. A coluna `RESTARTS` deve aumentar no mesmo pod. Ao contrário da Demo A, liveness reinicia o contêiner dentro do pod. Se não houver tempo para esperar, explique a distinção sem afirmar que o reinício foi observado ao vivo.

## 13 — João Pedro · Atualização gradual e reversão (23:45–26:00)

**Fala:** “Atualizar é outro tipo de mudança. O Deployment foi configurado com `maxSurge: 1` e `maxUnavailable: 0`. Com três cópias desejadas, ele pode criar uma quarta temporária e espera a nova ficar pronta antes de retirar uma antiga. É como reformar um guichê por vez enquanto os outros trabalham. Essa configuração busca manter três pods disponíveis, mas não é prova de zero falhas para todo cliente ou de alta disponibilidade do nó.”

**Demo condicional — cole no terminal principal:**

```bash
ATUAL=$(kubectl get deployment api -n ha-demo -o jsonpath='{.spec.template.spec.containers[?(@.name=="api")].image}')
printf 'Imagem atual: %s\n' "$ATUAL"
minikube image ls | grep -E 'api:1\.[67]'
if [ "$ATUAL" = 'api:1.6' ]; then OUTRA='api:1.7'; elif [ "$ATUAL" = 'api:1.7' ]; then OUTRA='api:1.6'; else OUTRA=''; fi
if [ -n "$OUTRA" ] && minikube image ls | grep -Fq "$OUTRA"; then
  kubectl set image deployment/api api="$OUTRA" -n ha-demo
  kubectl rollout status deployment/api -n ha-demo --timeout=90s
  kubectl rollout undo deployment/api -n ha-demo
  kubectl rollout status deployment/api -n ha-demo --timeout=90s
  kubectl get deployment api -n ha-demo -o jsonpath='{.spec.template.spec.containers[?(@.name=="api")].image}{"\n"}'
else
  printf 'Demonstração de troca omitida: imagem alternativa não confirmada no cache.\n'
fi
```

**O que fazer:** só narre a troca se o bloco de fato executar `kubectl set image`. A primeira consulta mostra a imagem atual; o segundo comando verifica as imagens disponíveis no Minikube. O bloco escolhe a outra tag, espera a atualização e desfaz a alteração. Se a imagem alternativa não estiver no cache, ele não altera o Deployment. Se o rollout falhar, verifique `kubectl get pods -n ha-demo` e recupere a versão anterior com `kubectl rollout undo deployment/api -n ha-demo` antes de prosseguir.

**Resultado esperado:** com as duas imagens preparadas, aparecem pods novos durante o rollout, a operação termina e a última linha volta à tag inicial. Sem a segunda imagem, aparece a mensagem de omissão; apresente apenas o conceito. Não trate `APP_VERSION` mostrado no painel como prova da tag da imagem.

## 14 — João Pedro · Política de rede (26:00–28:00)

**Fala:** “A NetworkPolicy funciona como uma portaria para a porta do banco. Primeiro testamos uma cópia autorizada: ela deve conseguir abrir conexão com o PostgreSQL. Depois tentamos um pod sem o rótulo `app=api`: ele deve sofrer bloqueio. A comparação é importante. Um timeout sozinho também poderia ser um banco fora do ar.”

**Cole no terminal principal:**

```bash
kubectl get pod postgres-0 -n ha-demo
kubectl exec -n ha-demo deployment/api -- python -c 'import socket; s=socket.create_connection(("postgres",5432),timeout=3); print("PERMITIDO"); s.close()'
kubectl run intruso --rm -i --restart=Never -n ha-demo --image=busybox:1.36 --image-pull-policy=IfNotPresent -- sh -c 'nc -zv -w 2 postgres 5432 || echo BLOQUEADO'
```

**O que fazer:** confirme primeiro que `postgres-0` está pronto. O segundo comando é o controle positivo, executado de dentro da API. O terceiro cria um pod temporário sem a label `app=api`, tenta a mesma porta e o remove ao terminar. Se o pod temporário não for removido automaticamente, use `kubectl delete pod intruso -n ha-demo --ignore-not-found`.

**Resultado esperado:** a API imprime `PERMITIDO`; o intruso sofre timeout e imprime `BLOQUEADO`. Se o controle positivo falhar, não atribua o timeout do intruso à NetworkPolicy: investigue o banco e a rede primeiro.

**Fala ao concluir:** “A cópia autorizada alcançou o banco, enquanto o pod sem permissão não alcançou a mesma porta. O Calico aplica essa restrição; um Secret sozinho não substituiria a barreira de rede.”

## 15 — Ahmed · Escala manual de 3 para 10 (28:00–30:15)

**Fala:** “Agora não estamos repondo uma falha. Estamos pedindo **sete cópias adicionais** para um pico. Antes, confirmamos que o HPA não está controlando a quantidade; ele poderia desfazer uma escala manual com CPU baixa.”

**Demo de subida — cole no terminal principal:**

```bash
kubectl delete hpa api -n ha-demo --ignore-not-found
kubectl get deployment api -n ha-demo
kubectl scale deployment api -n ha-demo --replicas=10
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get deployment api -n ha-demo
kubectl get pods -n ha-demo -l app=api
```

**O que fazer:** deixe o `rollout status` aguardar. Durante a espera, narre que os novos pods recebem IP, esperam o banco no initContainer e só entram no Service quando passam na readiness. Mostre `READY 10/10` no Deployment. O painel pode descobrir as novas cópias com atraso; o terminal é a confirmação.

**Resultado esperado:** dez pods da API prontos e o Service preservando o mesmo endereço. Se o timeout de 90 segundos ocorrer, mostre `kubectl get pods -n ha-demo -l app=api` e diga quantos estão prontos de fato. A média histórica de 6,82 ± 0,21 s não é promessa de duração ao vivo.

**Volta para três — cole antes do slide 16:**

```bash
kubectl scale deployment api -n ha-demo --replicas=3
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get deployment api -n ha-demo
```

**Resultado esperado:** `READY 3/3`. **Fala:** “Volto ao ponto de partida para que a próxima escala seja atribuída ao HPA, não à ordem manual que acabamos de executar.”

## 16 — Ahmed · CPU, teste de carga e HPA (30:15–32:00)

**Fala:** “Cópias também consomem recursos. `kubectl top` mostra CPU e memória observadas, se o metrics-server estiver disponível. O HPA é um controlador opcional que consulta a CPU e ajusta a quantidade entre três e dez. O alvo de 50% é calculado em relação à CPU **reservada por pod**, não à metade do computador.”

**Terminal principal — cole primeiro:**

```bash
kubectl top pods -n ha-demo
kubectl apply -f extras/50-hpa.yaml
kubectl get hpa -n ha-demo
```

**O que fazer e esperar:** a primeira linha mostra uso observado de CPU e memória; a segunda cria o HPA; a terceira deve mostrar alvo `50%`, mínimo 3 e máximo 10. Se `kubectl top` disser que métricas não estão disponíveis, não prometa escala automática nesta execução.

**Segundo terminal — entre na pasta e cole; deixe rodando:**

```bash
cd "/home/lucas-roseno/CEFET/6 periodo/Sistemas operacionais/k8s-alta-disponibilidade"
./scripts/load-hpa.sh
```

**Terminal principal — acompanhe com uma consulta curta:**

```bash
kubectl get hpa -n ha-demo
kubectl get deployment api -n ha-demo
kubectl top pods -n ha-demo
```

**O que fazer e esperar:** o script do segundo terminal cria o pod `load` e gera chamadas de CPU. O HPA pode levar minutos para atualizar métricas e aumentar as réplicas; dentro da janela do slide, talvez só seja possível mostrar o início da carga. O slide contém um registro histórico de subida e redução. Diga claramente qual resultado é ao vivo e qual veio do registro anterior. Não descreva uma redução manual como ação do HPA.

**Encerramento — pressione `Ctrl+C` no segundo terminal e cole no principal:**

```bash
kubectl delete hpa api -n ha-demo --ignore-not-found
kubectl scale deployment api -n ha-demo --replicas=3
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get deployment api -n ha-demo
```

**Resultado esperado:** o script remove o pod de carga ao receber `Ctrl+C`; o Deployment volta a `3/3`. Se o pod `load` permanecer, remova-o com `kubectl delete pod load -n ha-demo --ignore-not-found`. **Transição:** “Bernardo vai mostrar que trocar o processo do banco é diferente de apagar seus dados.”

## 17 — Bernardo · Queda do PostgreSQL (32:00–34:00)

**Fala:** “O PostgreSQL é o livro de registros da analogia. Vou anotar a quantidade de linhas já gravadas e a identidade do PVC, apagar apenas o pod `postgres-0` e comparar depois. O StatefulSet recria o pod com o mesmo nome e associa o mesmo volume. Durante a queda, a API pode continuar respondendo, mas uma visita não gravada nesse intervalo não deve ser anunciada como venda concluída.”

**Cole o bloco inteiro no mesmo terminal principal:**

```bash
ANTES=$(kubectl exec -n ha-demo postgres-0 -- psql -U app -d appdb -tAc 'SELECT count(*) FROM visits;')
PVC_ANTES=$(kubectl get pvc data-postgres-0 -n ha-demo -o jsonpath='{.metadata.uid}')
printf 'Antes: %s visitas; PVC UID: %s\n' "$ANTES" "$PVC_ANTES"
kubectl delete pod postgres-0 -n ha-demo --wait=true
kubectl rollout status statefulset/postgres -n ha-demo --timeout=120s
DEPOIS=$(kubectl exec -n ha-demo postgres-0 -- psql -U app -d appdb -tAc 'SELECT count(*) FROM visits;')
PVC_DEPOIS=$(kubectl get pvc data-postgres-0 -n ha-demo -o jsonpath='{.metadata.uid}')
printf 'Depois: %s visitas; PVC UID: %s\n' "$DEPOIS" "$PVC_DEPOIS"
```

**O que fazer:** leia em voz alta o valor inicial e o UID antes de excluir o pod. O `kubectl delete` espera o pod antigo desaparecer; o `rollout status` aguarda o StatefulSet recuperar a réplica pronta. Compare os valores finais. Se houver timeout, mostre `kubectl get pods,pvc -n ha-demo` e não declare recuperação concluída.

**Resultado esperado:** a contagem depois é igual ou maior que a anterior, e os dois UIDs do PVC são idênticos. A página aberta pode acrescentar visitas durante o teste; por isso não espere exatamente `antes + 1`. A captura de resposta degradada no slide é histórica caso o banco volte rápido demais para observá-la ao vivo. O mesmo PVC demonstra preservação após a troca do pod; não é prova de backup nem de sobrevivência à perda do nó.

**Fala ao comparar:** “O processo mudou, mas a contagem anterior e a identidade do volume permaneceram. A página pode ter gravado novas visitas enquanto medíamos; o critério é não perder as que já estavam confirmadas.”

## 18 — Bernardo · PVC, PV e WAL (34:00–36:00)

**Fala:** “Por que os dados continuaram? O contêiner tem uma camada efêmera, que pode sumir quando ele é substituído. O PostgreSQL grava em um volume montado fora dessa camada. PVC é o pedido de armazenamento; PV é o volume associado. O StatefulSet mantém o vínculo para `postgres-0`. Dentro do banco, o WAL é um registro sequencial que ajuda a recuperar transações confirmadas depois de uma interrupção. Na experiência histórica, cinco quedas preservaram os dados já registrados. Isso demonstra persistência ao trocar o pod. **Não** é backup e não protege contra perda do disco nem contra a queda do nó único.”

## 19 — Hugo · Quatro decisões da API (36:00–37:15)

**Fala:** “Quatro escolhas internas ajudam a arquitetura a funcionar. A API roda sem root, com menos privilégios. A readiness não consulta o banco, para que uma queda do PostgreSQL não retire de uma vez todas as cópias já em execução. A conexão ao banco tem espera limitada: se ele não responde, a API informa a indisponibilidade em vez de prender a requisição indefinidamente. E cada chamada abre sua conexão depois que o Gunicorn criou os processos, evitando compartilhar uma conexão herdada entre trabalhadores. Além disso, novas conexões ajudam o Service a distribuir os pedidos. Essas escolhas reduzem falhas específicas; nenhuma elimina o limite de um nó.”

## 20 — Hugo · Resultados das cinco rodadas (37:15–38:30)

**Fala:** “Os números deste slide são de ensaios registrados, não da execução que acabamos de fazer. Em cinco rodadas, a reposição de uma cópia levou 7,57 segundos em média, com desvio padrão de 1,54 segundo. Entre 182 consultas HTTP durante esse teste, 181 tiveram sucesso e uma falhou. A escala de três para dez levou 6,82 segundos em média, com desvio padrão de 0,21. Nos cinco testes de persistência, as visitas anteriores permaneceram no volume. São resultados deste computador, desta carga e deste método; não garantem o mesmo tempo em outro ambiente.”

## 21 — Hugo · Limites e encerramento (38:30–40:00)

**Fala:** “Hoje mostramos quatro peças trabalhando juntas: o Service distribui pedidos, controladores repõem e escalam pods, as verificações retiram cópias ainda não prontas, e o volume preserva registros quando o pod do banco muda. A NetworkPolicy limita o acesso ao PostgreSQL. O principal limite é que nosso Minikube tem um nó e uma instância do banco. Se esse nó cair, dez pods no mesmo lugar também param. Para produção, precisaríamos distribuir a aplicação entre nós, replicar o banco e usar armazenamento resiliente, além de revisar segurança e operação. Concluímos a apresentação de 40 minutos.”

## 22 — Hugo · Agradecimento (ao final dos 40 minutos)

**Fala:** “Obrigado pela atenção. Agora podemos responder às perguntas.”

## Se a demonstração atrasar

Não tente recuperar o cronograma apagando o PVC. No slide 9, mostre `kubectl get pods,svc,pvc -n ha-demo` e diga o estado observado. Nos slides 12 e 15, dê prioridade à exclusão de um pod e à escala manual de três para dez; são as demonstrações centrais. Corte primeiro a espera do HPA e a troca de imagem do slide 13. Se algum resultado não aparecer, mostre a evidência histórica do deck com essa identificação explícita e prossiga. Os horários do print reservam os 40 minutos para apresentação e demo; a arguição começa depois.

## Fontes técnicas usadas na revisão

- Repositório local: `README.md`, `docs/README_TESTES.md`, manifestos `k8s/` e `relatorio/dados/resumo.md`.
- Documentação oficial: [Deployment e atualização gradual](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/), [StatefulSet](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/), [Persistent Volumes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/) e [NetworkPolicy](https://kubernetes.io/docs/concepts/services-networking/network-policies/).

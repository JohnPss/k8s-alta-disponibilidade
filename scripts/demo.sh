#!/usr/bin/env bash
# Roteiro guiado da demo no terminal: mostra o comando do roteiro de falas,
# roda ao apertar Enter, pausa no resultado e só exibe o passo seguinte ao apertar Enter.
# Os comandos são os 8 blocos obrigatórios do apresentação/ROTEIRO-DE-FALAS.md (slides 9, 10, 12, 14, 15 e 17).
#
# Uso: ./scripts/demo.sh            começa do início (preparação)
#      ./scripts/demo.sh 12         começa no slide 12
#      ./scripts/demo.sh --list     lista os passos
#      ./scripts/demo.sh --dry-run [slide]   ensaio interativo sem executar comandos (sem cluster)
#
# Teclas (seguidas de Enter): Enter = roda | p = pula | v = volta um passo
#                             r = repete o último passo rodado | l = lista | q = sai
# Ctrl+C durante um comando para só aquele comando e volta ao guia.
# Nunca roda scripts/reset.sh nem apaga namespace ou PVC.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

# Mensagens do Minikube sem emojis (mesma escolha do setup-cluster.sh).
export MINIKUBE_IN_STYLE=false

# ---------------------------------------------------------------------------
# Aparência: cores só em terminal, respeitando NO_COLOR (https://no-color.org)
# ---------------------------------------------------------------------------
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'; C_CYAN=$'\033[36m'; C_INV=$'\033[7m'
else
  C_RESET=''; C_BOLD=''; C_DIM=''; C_RED=''; C_GREEN=''; C_YELLOW=''
  C_BLUE=''; C_CYAN=''; C_INV=''
fi

_demo_cols="${COLUMNS:-}"
if [[ -z "$_demo_cols" ]]; then
  _demo_cols="$(tput cols 2>/dev/null || echo 80)"
fi
[[ "$_demo_cols" =~ ^[0-9]+$ ]] || _demo_cols=80
(( _demo_cols > 100 )) && _demo_cols=100
(( _demo_cols < 50 )) && _demo_cols=50

if [[ "$(locale charmap 2>/dev/null || true)" == "UTF-8" ]]; then
  _demo_ch_heavy='═'; _demo_ch_light='─'
else
  _demo_ch_heavy='='; _demo_ch_light='-'
fi

_demo_rule() { # $1 = caractere, $2 = cor
  local _l
  printf -v _l '%*s' "$_demo_cols" ''
  printf '%s%s%s\n' "${2:-}" "${_l// /$1}" "$C_RESET"
}

_demo_info() { printf '%s%s%s\n' "$C_BLUE" "$*" "$C_RESET"; }
_demo_ok()   { printf '%s%s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
_demo_warn() { printf '%s%s%s\n' "$C_YELLOW$C_BOLD" "$*" "$C_RESET"; }
_demo_err()  { printf '%s%s%s\n' "$C_RED$C_BOLD" "$*" "$C_RESET"; }

# ---------------------------------------------------------------------------
# Passos do roteiro (os 8 blocos obrigatórios do ROTEIRO-DE-FALAS.md)
# ---------------------------------------------------------------------------
S_SLIDE=(); S_WHO=(); S_NAME=(); S_EXP=(); S_CMDS=(); S_STATUS=()

_demo_step() { # slide, pessoa, nome, resultado esperado; comandos pela entrada padrão
  local _cmds=''
  IFS= read -r -d '' _cmds || true
  S_SLIDE+=("$1"); S_WHO+=("$2"); S_NAME+=("$3"); S_EXP+=("$4")
  S_CMDS+=("${_cmds%$'\n'}"); S_STATUS+=("")
}

_demo_step "Prep" "Responsável pelo computador" "Preparação antes do cronômetro" \
  "Contexto minikube, nó Ready, 3 pods da API e postgres-0 prontos; HPA: \"No resources found\". Abra o painel pela URL impressa." <<'EOF'
kubectl config current-context
kubectl get nodes
kubectl get pods -n ha-demo
kubectl get hpa -n ha-demo
URL=$(minikube service api -n ha-demo --url)
printf 'URL da API: %s\n' "$URL"
kubectl get deployment api -n ha-demo -o jsonpath='{.spec.template.spec.containers[?(@.name=="api")].image}{"\n"}'
EOF

_demo_step 9 "João Vitor" "Deploy declarativo" \
  "Nó Ready; rollout concluído; 3 pods api-... e postgres-0 prontos, Service api na porta 30080, PVC data-postgres-0 Bound. \"unchanged\" = já estava aplicado." <<'EOF'
kubectl get nodes -o wide
./scripts/deploy.sh
kubectl get pods,svc,pvc -n ha-demo
kubectl logs -n ha-demo deployment/api -c wait-for-postgres --tail=12
EOF

_demo_step 10 "Lucas" "Bilheteria e balanceamento" \
  "A coluna POD mostra mais de uma cópia e VISITAS tende a crescer. Fica rodando: após umas 20 linhas, Ctrl+C para só o tráfego." <<'EOF'
kubectl get pods -n ha-demo -l app=api
URL=$(minikube service api -n ha-demo --url)
INTERVAL=0.4 ./scripts/traffic.sh
EOF

_demo_step 12 "João Pedro" "Remover um pod" \
  "O pod apagado entra em Terminating, surge outro com nome diferente e o Deployment volta a 3/3 prontos." <<'EOF'
kubectl get deployment api -n ha-demo
POD=$(kubectl get pods -n ha-demo -l app=api -o jsonpath='{.items[0].metadata.name}')
printf 'Pod escolhido: %s\n' "$POD"
kubectl delete pod "$POD" -n ha-demo --wait=false
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get pods -n ha-demo -l app=api
EOF

_demo_step 14 "João Pedro" "Política de rede" \
  "postgres-0 pronto; a API imprime PERMITIDO; o intruso sofre timeout e imprime BLOQUEADO." <<'EOF'
kubectl get pod postgres-0 -n ha-demo
kubectl exec -n ha-demo deployment/api -- python -c 'import socket; s=socket.create_connection(("postgres",5432),timeout=3); print("PERMITIDO"); s.close()'
kubectl run intruso --rm -i --restart=Never -n ha-demo --image=busybox:1.36 --image-pull-policy=IfNotPresent -- sh -c 'nc -zv -w 2 postgres 5432 || echo BLOQUEADO'
EOF

_demo_step 15 "Ahmed" "Escala manual: subida de 3 para 10" \
  "READY 10/10 no Deployment e o Service no mesmo endereço. O painel pode descobrir as cópias com atraso." <<'EOF'
kubectl delete hpa api -n ha-demo --ignore-not-found
kubectl get deployment api -n ha-demo
kubectl scale deployment api -n ha-demo --replicas=10
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get deployment api -n ha-demo
kubectl get pods -n ha-demo -l app=api
EOF

_demo_step 15 "Ahmed" "Escala manual: volta para 3" \
  "READY 3/3." <<'EOF'
kubectl scale deployment api -n ha-demo --replicas=3
kubectl rollout status deployment/api -n ha-demo --timeout=90s
kubectl get deployment api -n ha-demo
EOF

_demo_step 17 "Bernardo" "Queda do PostgreSQL" \
  "Contagem depois igual ou maior que a anterior, e os dois UIDs do PVC idênticos." <<'EOF'
ANTES=$(kubectl exec -n ha-demo postgres-0 -- psql -U app -d appdb -tAc 'SELECT count(*) FROM visits;')
PVC_ANTES=$(kubectl get pvc data-postgres-0 -n ha-demo -o jsonpath='{.metadata.uid}')
printf 'Antes: %s visitas; PVC UID: %s\n' "$ANTES" "$PVC_ANTES"
kubectl delete pod postgres-0 -n ha-demo --wait=true
kubectl rollout status statefulset/postgres -n ha-demo --timeout=120s
DEPOIS=$(kubectl exec -n ha-demo postgres-0 -- psql -U app -d appdb -tAc 'SELECT count(*) FROM visits;')
PVC_DEPOIS=$(kubectl get pvc data-postgres-0 -n ha-demo -o jsonpath='{.metadata.uid}')
printf 'Depois: %s visitas; PVC UID: %s\n' "$DEPOIS" "$PVC_DEPOIS"
EOF

S_TOTAL=${#S_SLIDE[@]}

# ---------------------------------------------------------------------------
# Utilidades de passos
# ---------------------------------------------------------------------------
_demo_entries=()
_demo_split() { # $1 = índice do passo; preenche _demo_entries com um comando por item
  _demo_entries=()
  local _line _cur='' _have=0
  while IFS= read -r _line; do
    if (( _have )) && [[ "$_line" =~ ^[[:space:]] || "$_line" =~ ^(else|elif|fi)([[:space:];]|$) ]]; then
      _cur+=$'\n'"$_line"
    else
      (( _have )) && _demo_entries+=("$_cur")
      _cur="$_line"; _have=1
    fi
  done <<<"${S_CMDS[$1]}"
  (( _have )) && _demo_entries+=("$_cur")
  return 0
}

_demo_label() { # $1 = índice; "Slide 12 · João Pedro · Remover um pod"
  local _s="${S_SLIDE[$1]}" _t
  if [[ "$_s" == "Prep" ]]; then _t="Preparação"; else _t="Slide $_s"; fi
  _t+=" · ${S_WHO[$1]} · ${S_NAME[$1]}"
  printf '%s' "$_t"
}

_demo_print_cmd() { # $1 = comando; $2 = prefixo; imprime como no terminal ($ e >)
  local _first=1 _line
  while IFS= read -r _line; do
    if (( _first )); then
      printf '%s%s$ %s%s\n' "$2" "$C_BOLD$C_CYAN" "$_line" "$C_RESET"; _first=0
    else
      printf '%s%s> %s%s\n' "$2" "$C_BOLD$C_CYAN" "$_line" "$C_RESET"
    fi
  done <<<"$1"
}

_demo_show_step() { # $1 = índice
  local _i="$1" _e
  echo
  _demo_rule "$_demo_ch_heavy" "$C_BLUE"
  local _s="${S_SLIDE[$_i]}"
  [[ "$_s" == "Prep" ]] && _s="Preparação" || _s="Slide $_s"
  printf ' %s %s %s  %s%s%s  %s(passo %d de %d)%s\n' \
    "$C_INV$C_BOLD" "$_s" "$C_RESET" "$C_BOLD" "${S_WHO[$_i]}" "$C_RESET" \
    "$C_DIM" "$((_i + 1))" "$S_TOTAL" "$C_RESET"
  printf ' %s%s%s\n' "$C_BOLD" "${S_NAME[$_i]}" "$C_RESET"
  _demo_rule "$_demo_ch_light" "$C_DIM"
  _demo_split "$_i"
  for _e in "${_demo_entries[@]}"; do
    _demo_print_cmd "$_e" "  "
  done
  _demo_rule "$_demo_ch_light" "$C_DIM"
  printf ' %sEsperado:%s %s\n' "$C_GREEN$C_BOLD" "$C_RESET" "${S_EXP[$_i]}"
  _demo_rule "$_demo_ch_heavy" "$C_BLUE"
}

_demo_list() { # $1 = índice atual (-1 = nenhum)
  local _i _mark _st
  echo
  printf '%sPassos do roteiro (%d):%s\n' "$C_BOLD" "$S_TOTAL" "$C_RESET"
  for (( _i = 0; _i < S_TOTAL; _i++ )); do
    _mark='  '; [[ "$_i" == "$1" ]] && _mark='->'
    _st="${S_STATUS[$_i]}"
    case "$_st" in
      feito)  _st="${C_GREEN}[feito]${C_RESET}  " ;;
      pulado) _st="${C_DIM}[pulado]${C_RESET} " ;;
      falhou) _st="${C_RED}[falhou]${C_RESET} " ;;
      *)      _st='         ' ;;
    esac
    printf '%s%s %2d. %s%s%s\n' "$C_BOLD" "$_mark" "$((_i + 1))" "$C_RESET" "$_st" "$(_demo_label "$_i")"
  done
}

# ---------------------------------------------------------------------------
# Execução: os comandos rodam neste mesmo shell (eval), para variáveis como URL,
# POD, ANTES e PVC_ANTES passarem entre linhas e passos. Durante o comando,
# Ctrl+C só marca a interrupção: o comando em primeiro plano recebe o sinal e
# para, e o guia continua.
# ---------------------------------------------------------------------------
_demo_was_int=0
_demo_last_int=-100
_demo_rc=0

_demo_on_int_cmd() { _demo_was_int=1; _demo_last_int=$SECONDS; }

_demo_on_int_menu() {
  # Um segundo Ctrl+C logo depois de interromper um comando não derruba o guia.
  if (( SECONDS - _demo_last_int <= 2 )); then
    printf '\n%s(Ctrl+C ignorado aqui; para sair digite q e Enter)%s\n' "$C_DIM" "$C_RESET"
    return 0
  fi
  printf '\n'
  _demo_warn "Ctrl+C no menu: saindo do guia."
  exit 130
}

_demo_exec() { # $1 = comando; define _demo_rc e _demo_was_int
  _demo_was_int=0
  trap _demo_on_int_cmd INT
  # Mesmo comportamento de colar no terminal: sem -e, -u e pipefail.
  set +e +u +o pipefail
  eval "$1"
  _demo_rc=$?
  set -euo pipefail
  trap _demo_on_int_menu INT
  return 0
}

_demo_flush_input() { # descarta teclas digitadas enquanto um comando rodava
  [[ -t 0 ]] || return 0
  local _junk
  while IFS= read -r -s -t 0.05 -n 10000 _junk; do :; done
  return 0
}

_demo_key=''
_demo_ask() { # $1 = texto das opções; resultado em _demo_key (minúsculo, sem espaços)
  _demo_flush_input
  printf '%s%s%s\n%s>%s ' "$C_DIM" "$1" "$C_RESET" "$C_BOLD" "$C_RESET"
  if ! IFS= read -r _demo_key; then
    echo
    _demo_key='q'
  fi
  _demo_key="$(printf '%s' "$_demo_key" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
}

_demo_quit() {
  _demo_info "Saindo do guia."
  exit 0
}

_demo_run_step() { # $1 = índice; executa todos os comandos do passo (ou simula em --dry-run)
  local _i="$1" _k=0 _n _fails=0 _e
  _demo_split "$_i"
  local _cmds=("${_demo_entries[@]}")
  _n=${#_cmds[@]}
  echo
  if [[ "$_demo_mode" == dry ]]; then
    printf '%s>>> Rodando (ensaio): %s%s\n' "$C_BOLD$C_YELLOW" "$(_demo_label "$_i")" "$C_RESET"
    for _e in "${_cmds[@]}"; do
      echo
      _demo_print_cmd "$_e" ""
    done
    echo
    printf '%s(ensaio: nenhum comando foi executado)%s\n' "$C_DIM" "$C_RESET"
    echo
    S_STATUS[_i]=feito
    _demo_ok "Passo concluído."
    return 0
  fi
  printf '%s>>> Rodando: %s%s\n' "$C_BOLD$C_BLUE" "$(_demo_label "$_i")" "$C_RESET"
  while (( _k < _n )); do
    _e="${_cmds[$_k]}"
    echo
    _demo_print_cmd "$_e" ""
    _demo_exec "$_e"
    if (( _demo_was_int )); then
      echo
      _demo_warn "Comando interrompido com Ctrl+C."
      if (( _k + 1 >= _n )); then break; fi
      _demo_ask "Enter = continuar com o resto do passo | r = repetir este comando | p = pular o resto do passo | q = sair"
      case "$_demo_key" in
        r) continue ;;
        p) break ;;
        q) _demo_quit ;;
        *) ;;
      esac
    elif (( _demo_rc != 0 )); then
      echo
      _demo_err "Falhou (código $_demo_rc)."
      local _opts="Enter ou r = repetir este comando | p = seguir para o próximo passo | q = sair"
      (( _k + 1 < _n )) && _opts="Enter ou r = repetir este comando | c = continuar com o resto do passo | p = pular o resto do passo | q = sair"
      while true; do
        _demo_ask "$_opts"
        case "$_demo_key" in
          ''|r) continue 2 ;;
          c) (( _k + 1 < _n )) && break ;;
          p) _fails=$((_fails + 1)); break 2 ;;
          q) _demo_quit ;;
        esac
        _demo_warn "Opção inválida: $_demo_key"
      done
      _fails=$((_fails + 1))
    fi
    _k=$((_k + 1))
  done
  echo
  if (( _fails )); then
    S_STATUS[_i]=falhou
    _demo_warn "Passo terminado com $_fails comando(s) com falha."
  else
    S_STATUS[_i]=feito
    _demo_ok "Passo concluído."
  fi
  return 0
}

_demo_pause_after_step() { # pausa no resultado; só exibe o próximo passo ao apertar Enter
  local _opts
  while true; do
    if (( _demo_cur < S_TOTAL )); then
      _opts="Enter = ver próximo passo | r = repetir | l = lista | q = sair"
    else
      _opts="Enter = concluir guia | r = repetir | l = lista | q = sair"
    fi
    _demo_ask "$_opts"
    case "$_demo_key" in
      '')
        if (( _demo_cur >= S_TOTAL )); then
          echo
          _demo_rule "$_demo_ch_heavy" "$C_GREEN"
          printf ' %sFim do roteiro.%s\n' "$C_GREEN$C_BOLD" "$C_RESET"
          _demo_rule "$_demo_ch_heavy" "$C_GREEN"
          exit 0
        fi
        return 0
        ;;
      r)
        _demo_info "Repetindo: $(_demo_label "$_demo_last_run")"
        _demo_run_step "$_demo_last_run"
        ;;
      l)
        if (( _demo_cur < S_TOTAL )); then
          _demo_list "$_demo_cur"
        else
          _demo_list -1
        fi
        echo
        ;;
      q) _demo_quit ;;
      *) _demo_warn "Opção inválida: '$_demo_key'. Use Enter, r, l ou q." ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# Argumentos
# ---------------------------------------------------------------------------
_demo_usage() {
  cat <<'EOF'
Uso: ./scripts/demo.sh [slide]            roda o roteiro guiado (padrão: desde a preparação)
     ./scripts/demo.sh --list             lista os passos
     ./scripts/demo.sh --dry-run [slide]  ensaio interativo sem executar comandos (sem cluster)

Teclas (seguidas de Enter): Enter = roda | p = pula | v = volta um passo
                            r = repete o último passo rodado | l = lista | q = sai
Ctrl+C durante um comando para só aquele comando e volta ao guia.
EOF
}

_demo_mode=run
_demo_slide=''
while (( $# )); do
  case "$1" in
    -l|--list) _demo_mode=list ;;
    -n|--dry-run) _demo_mode=dry ;;
    -h|--help) _demo_usage; exit 0 ;;
    *)
      if [[ "$1" =~ ^[0-9]+$ ]] && [[ -z "$_demo_slide" ]]; then
        _demo_slide="$1"
      else
        echo "ERRO: argumento inválido: $1" >&2
        _demo_usage >&2
        exit 1
      fi
      ;;
  esac
  shift
done

if [[ "$_demo_mode" == list ]]; then
  _demo_list -1
  exit 0
fi

_demo_start=0
if [[ -n "$_demo_slide" ]]; then
  _demo_start=-1
  for (( _i = 0; _i < S_TOTAL; _i++ )); do
    if [[ "${S_SLIDE[$_i]}" =~ ^[0-9]+$ ]] && (( S_SLIDE[_i] >= 10#$_demo_slide )); then
      _demo_start=$_i; break
    fi
  done
  if (( _demo_start < 0 )); then
    echo "ERRO: não há passos a partir do slide $_demo_slide. Slides com comandos: 9, 10, 12, 14, 15, 17." >&2
    exit 1
  fi
  if [[ "${S_SLIDE[$_demo_start]}" != "$((10#$_demo_slide))" ]]; then
    _demo_warn "O slide $_demo_slide não tem comandos; começando no slide ${S_SLIDE[$_demo_start]}."
  fi
fi

# ---------------------------------------------------------------------------
# Modo guiado (e modo ensaio --dry-run)
# ---------------------------------------------------------------------------
trap 'exit 143' TERM
trap 'exit 129' HUP
trap _demo_on_int_menu INT

if [[ "$_demo_mode" == dry ]]; then
  _demo_rule "$_demo_ch_heavy" "$C_YELLOW"
  printf ' %sMODO ENSAIO (--dry-run): nada será executado.%s\n' "$C_YELLOW$C_BOLD" "$C_RESET"
  printf ' Raiz do repositório: %s\n' "$REPO_ROOT"
  printf ' %sEnter simula o passo mostrado; p pula, v volta, r repete o último, l lista, q sai.%s\n' "$C_DIM" "$C_RESET"
  _demo_rule "$_demo_ch_heavy" "$C_YELLOW"
else
  _demo_rule "$_demo_ch_heavy" "$C_BLUE"
  printf ' %sRoteiro guiado da demo · Kubernetes e alta disponibilidade (G3)%s\n' "$C_BOLD" "$C_RESET"
  printf ' Raiz do repositório: %s\n' "$REPO_ROOT"
  printf ' %sEnter roda o passo mostrado; p pula, v volta, r repete o último, l lista, q sai.%s\n' "$C_DIM" "$C_RESET"
  printf ' %sCtrl+C durante um comando para só aquele comando.%s\n' "$C_DIM" "$C_RESET"
  _demo_rule "$_demo_ch_heavy" "$C_BLUE"

  if ! command -v kubectl >/dev/null 2>&1; then
    _demo_err "ERRO: kubectl não encontrado no PATH."
    exit 1
  fi
  _demo_ctx="$(kubectl config current-context 2>/dev/null || true)"
  if [[ "$_demo_ctx" == "minikube" ]]; then
    printf ' Contexto do kubectl: %s%s%s\n' "$C_GREEN$C_BOLD" "$_demo_ctx" "$C_RESET"
  else
    _demo_warn "ATENÇÃO: o contexto do kubectl é '${_demo_ctx:-nenhum}', não 'minikube'."
    _demo_warn "Os comandos do roteiro vão alterar ESSE cluster."
    _demo_ask "Continuar mesmo assim? s = sim | qualquer outra tecla = sair"
    case "$_demo_key" in
      s|sim) ;;
      *) _demo_quit ;;
    esac
  fi
fi

_demo_cur=$_demo_start
_demo_last_run=-1
while true; do
  if (( _demo_cur >= S_TOTAL )); then
    echo
    _demo_rule "$_demo_ch_heavy" "$C_GREEN"
    printf ' %sFim do roteiro.%s\n' "$C_GREEN$C_BOLD" "$C_RESET"
    _demo_rule "$_demo_ch_heavy" "$C_GREEN"
    _demo_ask "v = voltar | r = repetir o último | l = lista | Enter ou q = sair"
    case "$_demo_key" in
      ''|q) _demo_quit ;;
      v) _demo_cur=$((S_TOTAL - 1)) ;;
      r)
        if (( _demo_last_run >= 0 )); then
          _demo_info "Repetindo: $(_demo_label "$_demo_last_run")"
          _demo_run_step "$_demo_last_run"
          _demo_pause_after_step
        else
          _demo_warn "Nenhum passo rodado ainda."
        fi
        ;;
      l) _demo_list -1 ;;
      *) _demo_warn "Opção inválida: $_demo_key" ;;
    esac
    continue
  fi

  _demo_show_step "$_demo_cur"
  _demo_ask "Enter = rodar | p = pular | v = voltar | r = repetir o último | l = lista | q = sair"
  case "$_demo_key" in
    '')
      _demo_run_step "$_demo_cur"
      _demo_last_run=$_demo_cur
      _demo_cur=$((_demo_cur + 1))
      _demo_pause_after_step
      ;;
    p)
      S_STATUS[_demo_cur]=pulado
      _demo_info "Pulado: $(_demo_label "$_demo_cur")"
      _demo_cur=$((_demo_cur + 1))
      ;;
    v)
      if (( _demo_cur > 0 )); then
        _demo_cur=$((_demo_cur - 1))
        _demo_info "Voltando um passo."
      else
        _demo_warn "Já está no primeiro passo."
      fi
      ;;
    r)
      if (( _demo_last_run >= 0 )); then
        _demo_info "Repetindo: $(_demo_label "$_demo_last_run")"
        _demo_run_step "$_demo_last_run"
        _demo_pause_after_step
      else
        _demo_warn "Nenhum passo rodado ainda; Enter roda o passo mostrado."
      fi
      ;;
    l) _demo_list "$_demo_cur" ;;
    q) _demo_quit ;;
    *) _demo_warn "Opção inválida: '$_demo_key'. Use Enter, p, v, r, l ou q." ;;
  esac
done

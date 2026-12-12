#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ ${1:-} != @ ]] || shift
[[ ${1:-} != install ]] || shift
directory=$(mktemp -d /tmp/remnacust-install.XXXXXXXX)
trap '[[ $directory == /tmp/remnacust-install.* ]] && rm -rf -- "$directory"' EXIT
cat > "$directory/installer.sh" <<'REMNACUST_INSTALLER_PAYLOAD_V1'
#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export PYTHONDONTWRITEBYTECODE=1
HELPER_BUNDLE_SHA256='6cb7cc3f257ac3e6fd9d55c785afc12d9bd40513e8e48e4b13ad475cc3f3467d'
ENTRY_SCRIPT_PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/${BASH_SOURCE[0]##*/}"
HELPER_ROOT='' HELPER_ENTRY='' INSTALLED_HELPER_ROOT=''

REPO=${REMNACUST_REPOSITORY:-lottman/Remnacust-installer}
ROOT=${REMNACUST_ROOT:-/opt/remnacust}
export REMNACUST_ROOT="$ROOT"
ACTION='' VERSION='' COMPONENT='' DIRECTORY='' COMPOSE_FILE='' CONTAINER=''
PAGE_ID='' PAGE_OPERATION='' PAGE_PANEL_URL='' PAGE_TOKEN_FILE=''
DOMAIN_PLAN=''
PROJECT='' DOMAIN=${REMNACUST_PANEL_DOMAIN:-} NODE_DOMAIN='' EMAIL='' PANEL_IP=''
SUBSCRIPTION_URLS=${REMNACUST_SUBSCRIPTION_URLS:-} SUBSCRIPTION_SET=false
SUBSCRIPTION_PAGE=false SUBSCRIPTION_PAGE_SET=false SUBSCRIPTION_PORT=3010 SUBSCRIPTION_IMAGE='' SUBSCRIPTION_IMAGE_VERSION=''
PANEL_NET_ADMIN=false PANEL_NET_ADMIN_SET=false
PANEL_IPV6_MODE=auto PANEL_IPV6_MODE_SET=false
NODE_NET_ADMIN=false
NODE_NET_ADMIN_ADDED=false
NODE_DOMAIN_CONFIRMED=''
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT=''
NODE_MIGRATION_TLS=false
NODE_CORE_REQUIRED=false
ALLOW_DISRUPTION=false
PORT='' PROXY=caddy PROXY_SET=false TLS_METHOD='' CERT_FILE='' KEY_FILE='' DNS_CREDENTIALS='' ACME_ROOT='' CERTBOT='' YES=false WORK='' SOURCE='' HELPER='' LOG=''
STATE='' DEPLOY='' CHANGED=false BACKUP='' IMAGE='' TAG='' COMPONENT_VERSION=''
DB_CHANGED=false MARZBAN_URL='' DESTINATION_URL='' INTERNAL_SQUAD='' DRY_RUN=false
REINSTALL_RECORD=''
SERVER_IPS='' HTTPS_TIMEOUT=180
QUOTA_MODE=remaining PRESERVE_SUBHASH=false
declare -a FILES=() APPS=() START_APPS=() RUNNING_APPS=() EXTRAS=()
TEAL='' PURPLE='' ROSE='' DIM='' GRAY='' RESET=''
BOLD='' ACCENT=''
OPERATION_LOG_PID='' OPERATION_STDERR='' OPERATION_STARTED=0 OPERATION_LOG_ACTIVE=false
Y_LABEL=y N_LABEL=n
if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
    TEAL=$'\033[38;2;25;190;160m'; PURPLE=$'\033[38;2;167;139;250m'
    ROSE=$'\033[38;2;239;128;153m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    Y_LABEL=$'\033[1;32my\033[0m'; N_LABEL=$'\033[1;31mn\033[0m'
    BOLD=$'\033[1m'
    ACCENT=$'\033[38;2;231;111;122m'
    GRAY=$'\033[38;2;128;132;142m'
    PURPLE=$ACCENT
fi
info() { printf '%s  %s%s\n' "$TEAL" "$*" "$RESET"; operation_log_event INFO "$*"; }
die() { printf '%s  Ошибка: %s%s\n' "$ROSE" "$*" "$RESET" >&2; exit 1; }
ask() { local value display_default=${3:-${2:-}}; [[ -t 0 ]] || die "Задайте параметр: $1"; IFS= read -r -p "$1${2:+ [$display_default]}: " value || return 1; value=$(trim_answer "$value"); printf '%s' "${value:-${2:-}}"; }
ask_required() {
    local value
    while true; do
        value=$(ask "$1") || return $?
        if [[ -n $value ]]; then printf '%s' "$value"; return 0; fi
        printf '  ! пустой ответ, повторите ввод\n' >&2
    done
}
ask_node_secret() {
    [[ -t 0 ]] || die 'Задайте REMNACUST_NODE_SECRET или введите ключ интерактивно'
    REMNACUST_NODE_SECRET=$(ask_required 'SECRET_KEY из панели') || return 1
    export REMNACUST_NODE_SECRET
}
trim_answer() {
    local value=$1
    value=${value#"${value%%[![:space:]]*}"}; value=${value%"${value##*[![:space:]]}"}
    printf '%s' "$value"
}
discard_pending_input() {
    [[ -t 0 ]] || return 0
    if command -v python3 >/dev/null; then
        python3 -c 'import sys,termios; termios.tcflush(sys.stdin.fileno(),termios.TCIFLUSH)' 2>/dev/null || true
    else
        local discarded attempt
        for ((attempt=0; attempt<64; attempt++)); do IFS= read -r -t .01 -N 4096 discarded || break; done
    fi
}
ask_yes_no() {
    local answer default=${2:-n} display_default=$N_LABEL
    [[ $default == y || $default == n ]] || die 'Некорректный ответ по умолчанию'
    [[ $default != y ]] || display_default=$Y_LABEL
    while true; do
        answer=$(ask "$1 $Y_LABEL/$N_LABEL" "$default" "$display_default") || return $?
        answer=$(trim_answer "$answer")
        [[ -n $answer ]] || answer=$default
        # Literal Cyrillic alternatives also work with the byte-oriented C locale.
        case "${answer,,}" in
            y|yes|д|Д|да|Да|дА|ДА) printf yes; return 0;;
            n|no|н|Н|нет|Нет|нЕт|неТ|НЕт|НеТ|нЕТ|НЕТ) printf no; return 0;;
            *) printf '  Введите %s/%s.\n' "$Y_LABEL" "$N_LABEL" >&2; discard_pending_input;;
        esac
    done
}
ask_confirmed_domain() {
    local title=$1 value=${2:-} answer
    while true; do
        [[ -n $value ]] || value=$(ask_required "$title") || return $?
        value=$(trim_answer "$value")
        if ! helper validate --domain "$value" >/dev/null; then
            [[ -t 0 ]] && ! $YES || return 1
            value=''; continue
        fi
        if [[ -t 0 ]] && ! $YES; then
            answer=$(ask_yes_no "Использовать домен $value?" y) || return $?
            if [[ $answer != yes ]]; then value=''; continue; fi
        fi
        printf '%s' "${value,,}"; return 0
    done
}
ask_menu_choice() {
    local answer maximum=$1
    while true; do
        answer=$(ask 'Действие') || return $?
        answer=$(trim_answer "$answer")
        if [[ $answer =~ ^[0-9]{1,2}$ ]] && ((10#$answer<=maximum)); then printf '%s' "$((10#$answer))"; return 0; fi
        printf '  Выберите номер от 0 до %s.\n' "$maximum" >&2
        discard_pending_input
    done
}
valid_version() { [[ $1 == latest || $1 =~ ^v?[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9]+([.-][A-Za-z0-9]+)*)?$ ]]; }
download() { curl --fail --show-error --silent --location --retry 3 --connect-timeout 15 --max-time 600 --proto '=https' --proto-redir '=https' --tlsv1.2 "$1" -o "$2"; }
usage() {
    cat <<'HELP'
Remnacust · installer.sh
  sudo bash installer.sh
  sudo bash installer.sh COMMAND [--version latest|1.2.24] [--yes]

  install-panel             Установить панель: Docker, БД, кеш, HTTPS
  normalize-layout          Постоянный каталог панели/ноды (--component panel|node)
  cleanup-backups           Убрать старые копии конфигов в backups (все компоненты)
  install-subscription-page Установить страницу подписки
  upgrade-subscription-page Обновить выбранную страницу подписки
  manage-subscription-page  Список, запуск, остановка или перезапуск страниц
  configure-subscription-page Сменить панель и API-токен выбранной страницы
  manage-panel | manage-node Меню управления установленной панелью или нодой
  change-domain             Сменить домен --component panel|node|subscription-page
  show-config               Показать адреса и пути настроек без секретов
  install-node              Установить ноду и Xray; TLS/XHTTP по желанию
  upgrade-panel             Все процессы панели; БД и настройки сохраняются
  upgrade-node              Полное обновление ноды и встроенного Xray
  uninstall-panel           Удалить контейнеры панели; сохранить данные и копии
  uninstall-node            Удалить контейнеры ноды; сохранить конфигурацию
  uninstall-subscription-page Удалить выбранную страницу; сохранить настройки и данные
  migrate-remnawave-panel    Переход существующей панели на Remnacust
  migrate-remnawave-node     Переход существующей ноды на Remnacust
  migrate-remnawave-subscription-page Перенос страницы подписки с сохранением настроек
  migrate-marzban-panel      Перенос пользователей Marzban через API
  --check-release           Скачать и проверить выпуск без установки
  status                    Состояние установленных компонентов
  check-panel               Проверить DNS и HTTPS без изменения установки
  logs                      Журнал приложения, последние 100 строк
  start | stop | restart    Управление процессами приложения
  backup-panel              Копия БД и конфигурации панели
  restore-panel             Данные и ключи из копии; текущая версия сохраняется
  renew-node-certificate    Копирование обновлённого TLS и перезапуск ноды
  configure-node-site       Случайный новый сайт selfsteal; прежний сохраняется в копии
  renew-panel-certificate   Копирование обновлённого TLS и reload Caddy
  --help, -h                Эта справка

  --page-id ID              ID зарегистрированной страницы (из списка)
  --page-operation ACTION   list, status, logs, start, stop или restart
  --panel-url URL           HTTPS панели; auto для панели на этом сервере
  --panel-token-file FILE   Файл API-токена страницы с правами 0600
  --component COMPONENT    panel, node или subscription-page для управления
  --directory PATH          Каталог существующей установки
  --compose-file PATH       Основной Compose-файл при миграции
  --panel-ipv6 MODE         IPv6 egress панели: auto (по умолчанию), on или off
  --container NAME          Контейнер приложения при миграции
  --project-name NAME       Имя новой установки Compose
  --domain DOMAIN           Домен установки / новый домен для change-domain
  --net-admin               Добавить NET_ADMIN новой панели или устанавливаемой/обновляемой ноде
  --node-site-mode          standalone (отдельный HTTPS) или selfsteal (локальный HTTPS за Xray)
  --node-site-port          Порт отдельного HTTPS-сайта (по умолчанию 443)
  --node-inbound-port       Порт входа Xray для настройки профиля панели (по умолчанию 8443)
  --no-net-admin            Новая панель/нода без NET_ADMIN; при обновлении включённое право сохраняется
  --subscription-urls URLS  Один или два адреса сайта подписки через запятую; первый — основной
  --subscription-page       Установить сайт подписки / перенести найденный при миграции
  --no-subscription-page    Не устанавливать / не переносить существующий сайт подписки
  --subscription-port PORT Порт сайта на loopback для вашего reverse proxy (3010)
  --server-ip IP[,IP]        Публичные IP сервера для проверки A/AAAA (NAT)
  --port PORT               Порт панели на loopback / API ноды
  --proxy caddy|existing    Новый Caddy (по умолчанию) / собственный proxy
  --node-domain DOMAIN      TLS и Nginx для XHTTP/self-steal при установке или переносе ноды
  --email EMAIL             Email для регистрации ACME (панель и нода)
  --tls-method METHOD       auto (Caddy), http (нода), cloudflare, gcore, existing
  --cert-file PATH          Готовый fullchain.pem для --tls-method existing
  --key-file PATH           Его приватный ключ privkey.pem
  --dns-credentials PATH    Закрытый INI-файл выбранного DNS-провайдера
  --panel-ip IP[/CIDR]      Разрешить обычный ping ноды только с этого адреса. Порты не фильтруются
  --backup PATH             Каталог копии для restore-panel
  --yes                     Пропустить подтверждение выбранного действия
  --allow-disruption        upgrade-panel: пропустить диагностику автономности нод
  --source-url URL          Адрес Marzban для переноса
  --destination-url URL     Адрес уже установленной панели Remnacust
  --internal-squad UUID     Внутренний сквад для перенесённых пользователей
  --quota-mode remaining|total  Остаток квоты / полная квота (см. README)
  --dry-run                 Отчёт Marzban без записи пользователей
  --preserve-subhash        Перенос короткого токена подписки, если совместим

Версия запрашивается перед установкой/обновлением/миграцией; Enter = latest.
Подтверждение: y/n; Enter = n. Регистр и пробелы не важны.
Перед действиями CLI: apt update -y и apt upgrade -y (кроме проверки выпуска и фонового обновления панели).
Продолжение APT подтверждается автоматически. На вопросы настройки пакетов отвечайте в SSH-терминале.
Без терминала изменение пакетов требует SSH; --yes не выбирает настройки пакетов.
Справка, меню, выход и --dry-run пакеты не изменяют. Автоматической перезагрузки сервера нет.
После удаления доступна только новая установка через install-panel/install-node.
Установка и обновление: Ubuntu 22.04 / 24.04 / 26.04 LTS, Debian 12 / 13; amd64 / arm64.
SECRET_KEY виден при вводе или задаётся через REMNACUST_NODE_SECRET. В журналы он не записывается.
Существующие APP_SECRET, SECRET_KEY, БД, сети и тома не пересоздаются.
Если панель подключена к нескольким сетям Docker, сеть БД выбирается по DATABASE_URL и работающему контейнеру базы. Для внешней БД без Docker-алиаса укажите REMNACUST_DATABASE_NETWORK; сеть должна быть подключена к панели.
Новая панель: REMNACUST_BACKUP_PASSWORD задаёт пароль копий (16–256 ASCII без пробелов).
Без него установщик спрашивает пароль; Enter или запуск без терминала создаёт его.
Пароль сохраняется в закрытом backup-password.txt и показывается после установки.
HELP
}
show_menu() {
    local panel_note='' node_note='' panel_upgrade='Не установлена' node_upgrade='Не установлена' page_upgrade='Не установлена'
    local panel_available=false node_available=false page_available=false panel_install=true node_install=true service_available=false service_note='Компоненты не установлены'
    if component_installed panel; then panel_available=true; panel_install=false; panel_note='Уже установлена. Обновить: пункт 4; удалить: пункт 15.'; panel_upgrade=''; fi
    if component_installed node; then node_available=true; node_install=false; node_note='Уже установлена. Обновить: пункт 5; удалить: пункт 16.'; node_upgrade=''; fi
    if subscription_page_installed; then page_available=true; page_upgrade=''; fi
    if $panel_available || $node_available || $page_available; then service_available=true; service_note=''; fi
    terminal_banner
    terminal_server_card
    terminal_section 'Установка'
    terminal_action 1 'Установить панель' install-panel "$panel_note" "$panel_install"
    terminal_action 2 'Установить ноду и Xray' install-node "$node_note" "$node_install"
    terminal_action 3 'Установить страницу подписки' install-subscription-page
    terminal_section 'Обновление'
    terminal_action 4 'Обновить панель' upgrade-panel "$panel_upgrade" "$panel_available"
    terminal_action 5 'Обновить ноду и Xray' upgrade-node "$node_upgrade" "$node_available"
    terminal_action 6 'Обновить страницу подписки' upgrade-subscription-page "$page_upgrade" "$page_available"
    terminal_section 'Перенос'
    terminal_action 7 'Панель из Remnawave' migrate-remnawave-panel
    terminal_action 8 'Нода из Remnawave' migrate-remnawave-node
    terminal_action 9 'Пользователи из Marzban' migrate-marzban-panel
    terminal_action 10 'Страница подписки из Remnawave' migrate-remnawave-subscription-page
    terminal_section 'Обслуживание'
    terminal_action 11 'Проверить выпуск' --check-release
    terminal_action 12 'Состояние компонентов' status
    terminal_action 13 'Управление компонентами' ''
    terminal_action 14 'Логи, запуск и резервные копии' '' "$service_note" "$service_available"
    terminal_section 'Удаление'
    terminal_text 'Данные, тома, настройки и резервные копии сохраняются.' '      ' '      ' "$DIM"
    terminal_action 15 'Удалить панель' uninstall-panel "$panel_upgrade" "$panel_available"
    terminal_action 16 'Удалить ноду' uninstall-node "$node_upgrade" "$node_available"
    terminal_action 17 'Удалить страницу подписки' uninstall-subscription-page "$page_upgrade" "$page_available"
    terminal_rule
    terminal_action 0 Выход ''
    printf '\n'
}
terminal_width() {
    local width=${COLUMNS:-}
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=$(tput cols 2>/dev/null || printf 80)
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=80
    ((width < 24)) && width=24
    ((width > 88)) && width=88
    printf '%s' "$width"
}
terminal_rule() {
    local width; width=$(terminal_width)
    printf '  %s' "$DIM"
    printf '%*s' "$((width-4))" '' | tr ' ' '-'
    printf '%s\n' "$RESET"
}
terminal_section() {
    printf '\n'
    terminal_text "$1" '  ' '  ' "$BOLD"
    terminal_rule
}
terminal_banner() {
    printf '\n  %s▂▄▆█▆▄▂%s  %sREMNACUST%s\n' "$ACCENT" "$RESET" "$BOLD" "$RESET"
    terminal_text 'Установка и обслуживание' '  ' '  ' "$DIM"
}
terminal_text() {
    local LC_ALL=C.UTF-8
    local text prefix=${2:-'  '} continuation=${3:-${2:-'  '}} color=${4:-} width available line
    text=$(printf '%s' "$1" | LC_ALL=C tr -d '\000-\037\177')
    width=$(terminal_width)
    while [[ -n $text ]]; do
        available=$((width-${#prefix}))
        ((available > 0)) || available=1
        if ((${#text} > available)); then
            line=${text:0:available}
            if [[ $line == *' '* ]]; then line=${line% *}; fi
        else line=$text; fi
        printf '%s%s%s%s\n' "$prefix" "$color" "$line" "$RESET"
        text=${text:${#line}}
        text=${text#"${text%%[![:space:]]*}"}
        prefix=$continuation
    done
}
terminal_value() {
    local LC_ALL=C.UTF-8
    local padding prefix
    if (($(terminal_width) >= 64)); then
        padding=$((14-${#1})); ((padding > 0)) || padding=1
        printf -v prefix '  %s%*s' "$1" "$padding" ''
        terminal_text "$2" "$prefix" '                ' "$BOLD"
    else
        terminal_text "$1: $2" '  ' '    '
    fi
}
terminal_server_card() {
    local system='Linux' memory='—' available='—' panel='не установлена' node='не установлена'
    [[ ! -r /etc/os-release ]] || system=$(sed -n 's/^PRETTY_NAME="\(.*\)"$/\1/p' /etc/os-release)
    [[ ! -r /proc/meminfo ]] || read -r memory available < <(awk '/^MemTotal:/ {total=$2} /^MemAvailable:/ {available=$2} END {printf "%.1f %.1f\n",total/1048576,available/1048576}' /proc/meminfo)
    component_installed panel && panel='установлена'
    component_installed node && node='установлена'
    printf '\n'
    terminal_value 'Система' "$system"
    terminal_value 'Архитектура' "$(uname -m) · $(uname -r)"
    terminal_value 'Память' "$memory GiB · доступно $available GiB"
    terminal_value 'Панель' "$panel"
    terminal_value 'Нода' "$node"
}
terminal_action() {
    local LC_ALL=C.UTF-8
    local number=$1 title=$2 command=${3:-} note=${4:-} available=${5:-true} number_color=$ACCENT padding width first remaining command_prefix='      '
    [[ $available != false ]] || number_color=$GRAY
    width=$(terminal_width)
    if ((width >= 74)); then
        padding=$((30-${#title})); ((padding > 0)) || padding=1
        printf '  %s%2s%s  %s%s%s' "$number_color" "$number" "$RESET" "$BOLD" "$title" "$RESET"
        [[ -z $command ]] || printf '%*s%s%s%s' "$padding" '' "$DIM" "$command" "$RESET"
        printf '\n'
    else
        first=$title
        if ((${#title} > width-6)); then
            first=${title:0:width-6}
            [[ $first != *' '* ]] || first=${first% *}
        fi
        printf '  %s%2s%s  %s%s%s\n' "$number_color" "$number" "$RESET" "$BOLD" "$first" "$RESET"
        remaining=${title:${#first}}; remaining=${remaining#"${remaining%%[![:space:]]*}"}
        [[ -z $remaining ]] || terminal_text "$remaining" '      ' '      ' "$BOLD"
        ((width >= 32)) || command_prefix='  '
        [[ -z $command ]] || terminal_text "$command" "$command_prefix" "$command_prefix" "$DIM"
    fi
    [[ -z $note ]] || terminal_text "$note" '      ' '      ' "$DIM"
}
parse_args() {
    while (($#)); do
        case "$1" in
            manage-panel|manage-node|configure-node-site|change-domain|show-config|install-subscription-page|upgrade-subscription-page|uninstall-subscription-page|manage-subscription-page|configure-subscription-page|normalize-layout|cleanup-backups|install-panel|install-node|upgrade-panel|upgrade-node|uninstall-panel|uninstall-node|migrate-remnawave-panel|migrate-remnawave-node|migrate-remnawave-subscription-page|migrate-marzban-panel|--check-release|status|check-panel|logs|start|stop|restart|backup-panel|restore-panel|renew-node-certificate|renew-panel-certificate)
                [[ -z $ACTION ]] || die 'Укажите одно действие'; ACTION=$1 ;;
            --panel-ipv6|--node-site-mode|--node-site-port|--node-inbound-port|--page-id|--page-operation|--panel-url|--panel-token-file|--version|--component|--directory|--compose-file|--container|--project-name|--domain|--subscription-urls|--subscription-port|--server-ip|--port|--proxy|--node-domain|--email|--tls-method|--cert-file|--key-file|--dns-credentials|--panel-ip|--backup|--source-url|--destination-url|--internal-squad|--quota-mode)
                (($#>=2)) && [[ -n $2 && $2 != --* ]] || die "Нужно значение после $1"
                case "$1" in
                    --panel-ipv6) PANEL_IPV6_MODE=$2; PANEL_IPV6_MODE_SET=true;;
                    --node-site-mode) NODE_SITE_MODE=$2;; --node-site-port) NODE_SITE_PORT=$2;; --node-inbound-port) NODE_INBOUND_PORT=$2;;
                    --page-id) PAGE_ID=$2;; --page-operation) PAGE_OPERATION=$2;; --panel-url) PAGE_PANEL_URL=$2;; --panel-token-file) PAGE_TOKEN_FILE=$2;;
                    --version) VERSION=$2;; --component) COMPONENT=$2;; --directory) DIRECTORY=$2;; --compose-file) COMPOSE_FILE=$2;;
                    --container) CONTAINER=$2;; --project-name) PROJECT=$2;; --domain) DOMAIN=$2;; --port) PORT=$2;; --proxy) PROXY=$2; PROXY_SET=true;;
                    --subscription-urls) SUBSCRIPTION_URLS=$2; SUBSCRIPTION_SET=true;;
                    --subscription-port) SUBSCRIPTION_PORT=$2; SUBSCRIPTION_SET=true;;
                    --server-ip) SERVER_IPS=$2;;
                    --node-domain) NODE_DOMAIN=$2;; --email) EMAIL=$2;; --tls-method) TLS_METHOD=$2;; --cert-file) CERT_FILE=$2;; --key-file) KEY_FILE=$2;; --dns-credentials) DNS_CREDENTIALS=$2;; --panel-ip) PANEL_IP=$2;; --backup) BACKUP=$2;;
                    --source-url) MARZBAN_URL=$2;; --destination-url) DESTINATION_URL=$2;; --internal-squad) INTERNAL_SQUAD=$2;; --quota-mode) QUOTA_MODE=$2;;
                esac; shift ;;
            --subscription-page|--no-subscription-page)
                $SUBSCRIPTION_PAGE_SET && die 'Выберите один вариант установки сайта подписки'
                SUBSCRIPTION_PAGE_SET=true; [[ $1 != --subscription-page ]] || SUBSCRIPTION_PAGE=true;;
            --net-admin|--no-net-admin)
                $PANEL_NET_ADMIN_SET && die 'Выберите один вариант NET_ADMIN для панели'
                PANEL_NET_ADMIN_SET=true; [[ $1 != --net-admin ]] || PANEL_NET_ADMIN=true;;
            --allow-disruption) ALLOW_DISRUPTION=true;;
            --yes) YES=true;; --dry-run) DRY_RUN=true;; --preserve-subhash) PRESERVE_SUBHASH=true;;
            --help|-h) usage; return 10;; *) die "Неизвестная команда или параметр: $1";;
        esac; shift
    done
    [[ $REPO =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die 'Некорректный REMNACUST_REPOSITORY'
    [[ $ROOT == /* && $ROOT != / && $ROOT != /opt && $ROOT != /usr ]] || die 'Некорректный корневой каталог'
    [[ -z $VERSION ]] || valid_version "$VERSION" || die 'Версия: latest или SemVer'
    [[ -z $COMPONENT || $COMPONENT == panel || $COMPONENT == node || $COMPONENT == subscription-page ]] || die 'Компонент: panel, node или subscription-page'
    if [[ $COMPONENT == subscription-page ]]; then
        case "$ACTION" in status|logs|start|stop|restart|show-config|change-domain|cleanup-backups|*subscription-page) ;; *) die 'Этот компонент доступен только в командах управления страницами';; esac
    fi
    [[ $PROXY == caddy || $PROXY == existing ]] || die 'Proxy: caddy или existing'
    [[ $PANEL_IPV6_MODE == auto || $PANEL_IPV6_MODE == on || $PANEL_IPV6_MODE == off ]] || die 'IPv6: auto, on или off'
    [[ $PANEL_IPV6_MODE_SET == false || -z $ACTION || $ACTION == install-panel || $ACTION == upgrade-panel || $ACTION == migrate-remnawave-panel ]] || die '--panel-ipv6 доступен для установки, обновления и переноса панели'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == install-subscription-page || $SUBSCRIPTION_SET == false ]] || die '--subscription-urls доступен для новой панели; обновление сохраняет существующие адреса подписки'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == upgrade-panel || $ACTION == migrate-remnawave-panel || $SUBSCRIPTION_PAGE_SET == false ]] || die 'Установка сайта подписки доступна для новой панели или миграции Remnawave'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == install-node || $ACTION == upgrade-node || $ACTION == migrate-remnawave-node || $PANEL_NET_ADMIN_SET == false ]] || die '--net-admin/--no-net-admin доступны для новой панели, установки, переноса или обновления ноды'
    [[ -z $TLS_METHOD || $TLS_METHOD =~ ^(auto|http|cloudflare|gcore|existing)$ ]] || die 'Способ TLS: auto, http, cloudflare, gcore или existing'
    [[ -z $NODE_SITE_MODE || $NODE_SITE_MODE == selfsteal || $NODE_SITE_MODE == standalone ]] || die 'Режим сайта: selfsteal или standalone'
    local website_port
    for website_port in "${NODE_SITE_PORT:-443}" "${NODE_INBOUND_PORT:-8443}"; do
        [[ $website_port =~ ^[0-9]{1,5}$ ]] && ((10#$website_port >= 1 && 10#$website_port <= 65535)) || die 'Порт должен быть от 1 до 65535'
    done
    [[ -z $NODE_SITE_MODE$NODE_SITE_PORT$NODE_INBOUND_PORT || $ACTION == install-node || $ACTION == migrate-remnawave-node || ( $ACTION == change-domain && $COMPONENT == node ) ]] || die 'Параметры сайта ноды доступны при установке, переносе и смене домена ноды'
    [[ $ACTION == install-* || $ACTION == migrate-remnawave-node || $ACTION == change-domain || -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_DOMAIN ]] || die 'Параметры TLS доступны при установке, переносе ноды и смене домена; обновление сохраняет ваш proxy и сертификаты'
    [[ $QUOTA_MODE == remaining || $QUOTA_MODE == total ]] || die 'Quota: remaining или total'
    [[ $ALLOW_DISRUPTION == false || $ACTION == upgrade-panel ]] || die '--allow-disruption доступен только для upgrade-panel'
    if [[ $ACTION != migrate-marzban-panel ]] && { $DRY_RUN || $PRESERVE_SUBHASH || [[ -n $MARZBAN_URL$DESTINATION_URL$INTERNAL_SQUAD ]]; }; then die 'Параметры Marzban предназначены только для migrate-marzban-panel'; fi
}
subscription_page_installed() {
    if command -v python3 >/dev/null && python3 - "$ROOT" <<'PY'
import json,sys
from pathlib import Path
root=Path(sys.argv[1])
def load(path):
    try:
        if path.is_symlink() or not path.is_file() or path.stat().st_size>1024*1024:return {}
        value=json.loads(path.read_text())
        return value if isinstance(value,dict) else {}
    except (OSError,ValueError):return {}
def present(item):
    try:
        directory=Path(item.get('directory',''))
        files=item.get('composeFiles',[])
        return not item.get('uninstalled') and directory.is_absolute() and directory.is_dir() and not directory.is_symlink() and isinstance(files,list) and bool(files) and all(isinstance(value,str) and (path:=directory/value).is_file() and not path.is_symlink() for value in files)
    except (OSError,TypeError,ValueError):return False
try:
    folder=root/'registry/subscription-pages'
    if not folder.is_symlink():
        for path in folder.glob('*.json'):
            if present(load(path)):raise SystemExit(0)
    panel=load(root/'registry/panel.json')
    if not panel.get('uninstalled'):
        if panel.get('subscriptionPage') and present(panel):raise SystemExit(0)
        migrated=panel.get('subscriptionMigration')
        if isinstance(migrated,dict) and present(migrated):raise SystemExit(0)
except (OSError,TypeError,ValueError):pass
raise SystemExit(1)
PY
    then return 0; fi
    command -v docker >/dev/null || return 1
    local image rows
    rows=$(docker ps --all --format '{{.Image}}' 2>/dev/null) || return 1
    while IFS= read -r image; do
        case "${image%%@*}" in
            ghcr.io/lottman/remnacust-subscription-page|ghcr.io/lottman/remnacust-subscription-page:*|remnawave/subscription-page|remnawave/subscription-page:*|docker.io/remnawave/subscription-page|docker.io/remnawave/subscription-page:*|ghcr.io/remnawave/subscription-page|ghcr.io/remnawave/subscription-page:*) return 0;;
        esac
    done <<< "$rows"
    return 1
}
component_installed() {
    local component=$1 directory="$ROOT/$1" registry="$ROOT/registry/$1.json" file
    if [[ -f $registry && ! -L $registry ]] && command -v python3 >/dev/null; then
        directory=$(python3 - "$registry" "$component" <<'PY'
import json,sys
try:
    state=json.load(open(sys.argv[1]))
    if state.get('component')!=sys.argv[2] or state.get('uninstalled'): raise SystemExit(1)
    print(state['directory'])
except (OSError,ValueError,KeyError,TypeError): raise SystemExit(1)
PY
        ) || directory="$ROOT/$component"
    fi
    [[ -z $DIRECTORY || $COMPONENT != "$component" ]] || directory=$DIRECTORY
    if ! retired_installation "$component" && [[ ! -f $directory/.remnacust-uninstalled && -d $directory && ! -L $directory ]]; then
        for file in compose.json compose.yml compose.yaml docker-compose.yml docker-compose.yaml Dockerfile; do
            [[ ! -f $directory/$file || -L $directory/$file ]] || return 0
        done
    fi
    [[ -n $(component_containers "$component") || -n $(component_project_containers "$component") ]]
}
component_containers() {
    # Also find installations made before the registry existed, including stopped containers.
    command -v docker >/dev/null || return 0
    local component=$1 main=remnawave project="${PROJECT:-remnacust-$1}" rows id name image
    [[ $component != node ]] || main=remnanode
    rows=$(docker ps --all --filter "label=com.docker.compose.service=$main" --format '{{.ID}}|{{.Label "com.docker.compose.project"}}|{{.Image}}' 2>/dev/null) || return 0
    while IFS='|' read -r id name image; do
        [[ -n $id ]] || continue
        if [[ $name == "$project" || $image == *remnacust-"$component"* ]]; then printf '%s\n' "$id"; fi
    done <<< "$rows"
}
component_project_containers() {
    command -v docker >/dev/null || return 0
    docker ps --all --quiet --filter "label=com.docker.compose.project=${PROJECT:-remnacust-$1}" 2>/dev/null || true
    docker ps --all --quiet --filter "label=io.remnacust.installer-managed=$1" 2>/dev/null || true
}
assert_fresh_target() {
    local directory="${DIRECTORY:-$ROOT/$COMPONENT}" project="${PROJECT:-remnacust-$COMPONENT}" existing
    component_installed "$COMPONENT" && die "$COMPONENT уже установлен (в том числе остановленные контейнеры). Используйте upgrade-$COMPONENT; для старой установки укажите --directory или --container."
    if [[ -e $ROOT/registry/$COMPONENT.json || -L $ROOT/registry/$COMPONENT.json ]]; then
        retired_installation "$COMPONENT" || die 'Найдена запись установки, но её файлы недоступны. Проверьте каталог; новая установка поверх неё не выполняется.'
    fi
    [[ $directory == /* && $directory != / && ! -L $directory ]] || die 'Укажите безопасный абсолютный каталог'
    if [[ -d $directory && -n $(find "$directory" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
        if [[ -n $DIRECTORY ]] || ! retired_installation "$COMPONENT"; then
            die "Каталог $directory не пуст. Используйте upgrade/migrate или другой --directory."
        fi
    fi
    if command -v docker >/dev/null; then
        existing=$(docker ps --all --filter "label=com.docker.compose.project=$project" --format '{{.Names}} · {{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null) || die 'Не удалось проверить контейнеры: Docker daemon недоступен. Запустите Docker и повторите проверку.'
        [[ -z $existing ]] || die "Проект $project уже существует: $existing. Используйте upgrade/migrate с --directory."
    fi
}
retired_installation() {
    [[ -f $ROOT/registry/$1.json && ! -L $ROOT/registry/$1.json ]] || return 1
    command -v python3 >/dev/null || return 1
    python3 - "$ROOT/registry/$1.json" "$1" <<'PY'
import json,sys
try:
    s=json.load(open(sys.argv[1]))
    raise SystemExit(0 if isinstance(s,dict) and s.get('component')==sys.argv[2] and s.get('uninstalled') is True else 1)
except (OSError,ValueError,TypeError):raise SystemExit(1)
PY
}
assert_not_uninstalled() {
    case "$ACTION" in start|restart|restore-panel)
        if retired_installation "$COMPONENT" || [[ -n $DIRECTORY && -f $DIRECTORY/.remnacust-uninstalled || -n $DEPLOY && -f $DEPLOY/.remnacust-uninstalled ]]; then
            die "$COMPONENT удалён. Доступна только новая установка: remnacust install-$COMPONENT. Прежние данные сохраняются."
        fi;;
    esac
}
project_has_volumes() {
    docker volume ls --quiet > "$WORK/existing-volumes" || die 'Не удалось проверить тома: Docker недоступен'
    python3 - "$WORK/existing-volumes" "$1" <<'PY'
import sys
raise SystemExit(0 if any(n.startswith(sys.argv[2]+'_') for n in open(sys.argv[1]).read().splitlines()) else 1)
PY
}
select_fresh_target() {
    local stamp project="${PROJECT:-remnacust-$COMPONENT}" collision=false
    stamp="$(date -u +%Y%m%d%H%M%S)-$$"
    REINSTALL_RECORD=''
    if retired_installation "$COMPONENT"; then
        REINSTALL_RECORD="$WORK/retired-registry.json"
        install -m 0600 "$ROOT/registry/$COMPONENT.json" "$REINSTALL_RECORD"
        [[ -n $PROJECT ]] || project="remnacust-$COMPONENT-$stamp"
        [[ -n $DIRECTORY ]] || DIRECTORY="$ROOT/$COMPONENT"
        if [[ -d $DIRECTORY && -n $(find "$DIRECTORY" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
            python3 - "$DIRECTORY" <<'PY'
import json,subprocess,sys
directory=sys.argv[1]
ids=subprocess.run(['docker','ps','--all','--quiet'],capture_output=True,text=True,check=True).stdout.split()
containers=json.loads(subprocess.run(['docker','inspect',*ids],capture_output=True,text=True,check=True).stdout) if ids else []
for item in containers:
 labels=item.get('Config',{}).get('Labels') or {}
 paths=[labels.get('com.docker.compose.project.working_dir',''),*labels.get('com.docker.compose.project.config_files','').split(','),*[mount.get('Source','') for mount in item.get('Mounts',[])]]
 if any(path==directory or path.startswith(directory+'/') for path in paths):raise SystemExit('Каталог используется другим контейнером; новая установка остановлена без переноса файлов')
PY
            local retired_path="$ROOT/backups/reinstalled-$COMPONENT-$stamp"
            mkdir -p "$ROOT/backups"
            mv -- "$DIRECTORY" "$retired_path"
            info "Файлы удалённой установки сохранены: $retired_path"
        fi
        info 'Рабочий каталог постоянный; прежние данные находятся в backups и сохранённых томах.'
    fi
    if project_has_volumes "$project"; then collision=true; fi
    if $collision; then
        [[ -z $PROJECT ]] || die "Тома проекта $PROJECT уже существуют. Для новой установки укажите другое --project-name; прежние данные сохраняются."
        project="remnacust-$COMPONENT-$stamp"
        [[ -n $DIRECTORY ]] || DIRECTORY="$ROOT/$COMPONENT"
        info 'Прежние тома сохраняются; для новой установки выбран отдельный проект Docker.'
    fi
    PROJECT=$project
    info "Каталог: ${DIRECTORY:-$ROOT/$COMPONENT} · проект: $PROJECT"
}
archive_retired_registry() {
    [[ -n $REINSTALL_RECORD ]] || return 0
    local snapshot="$ROOT/backups/reinstall-$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    cmp -- "$REINSTALL_RECORD" "$ROOT/registry/$COMPONENT.json" >/dev/null || die 'Запись прежней установки изменилась; повторите установку'
    install -d -m 0700 "$snapshot"
    install -m 0600 "$REINSTALL_RECORD" "$snapshot/registry.json"
    info "Параметры прежней установки сохранены: $snapshot/registry.json"
}
confirm() {
    $YES && return 0
    local answer
    answer=$(ask_yes_no "$1. Продолжить?") || exit 1
    [[ $answer == yes ]] || { info 'Действие отменено'; exit 0; }
}
cleanup() {
    local result=0
    if [[ -n ${DOMAIN_PLAN:-} && -f $DOMAIN_PLAN && -n ${HELPER_ROOT:-} ]]; then
        python3 -I "$HELPER_ROOT/management.py" rollback --root "$ROOT" --plan "$DOMAIN_PLAN" || { result=$?; printf '  Не удалось завершить откат. План восстановления: %s\n' "$DOMAIN_PLAN" >&2; }
    fi
    if [[ -n $WORK && -f $WORK/.installer-owned ]]; then rm -rf -- "$WORK" || result=$?; fi
    return "$result"
}
operation_log_event() {
    $OPERATION_LOG_ACTIVE || return 0
    printf '[%s] %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "${2:-}" >> "$LOG"
}
operation_interrupted() {
    local signal=$1 result=$2
    operation_log_event INTERRUPTED "signal=$signal"
    if $CHANGED && [[ -n $BACKUP ]]; then recover "$result"; fi
    exit "$result"
}
operation_log_error() {
    local result=$1 line=$2 context=$3
    operation_log_event ERROR "exit=$result line=$line functions=$context"
    return "$result"
}
operation_log_finish() {
    local result=$1 cleanup_status=0
    trap - EXIT ERR INT TERM HUP
    set +e
    cleanup || cleanup_status=$?
    ((result != 0 || cleanup_status == 0)) || result=$cleanup_status
    if $OPERATION_LOG_ACTIVE; then
        operation_log_event FINISH "action=$ACTION exit=$result elapsed=$((SECONDS-OPERATION_STARTED))s"
        if [[ -n $OPERATION_STDERR ]]; then exec 2>&"$OPERATION_STDERR"; exec {OPERATION_STDERR}>&-; fi
        [[ -z $OPERATION_LOG_PID ]] || wait "$OPERATION_LOG_PID"
        if ((result)); then printf '\n  Действие не завершено (код %s). Подробный журнал: %s\n  Просмотр: sudo less -- %q\n' "$result" "$LOG" "$LOG" >&2
        else printf '  Подробный журнал: %s (будет заменён при следующем действии).\n' "$LOG"; fi
    fi
    exit "$result"
}
start_operation_log() {
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Нужен root на Linux'
    [[ ! -L $ROOT && ! -L $ROOT/logs ]] || die 'Каталог журнала не может быть символической ссылкой'
    install -d -m 0700 "$ROOT/logs"
    command -v flock >/dev/null || die 'Нужен util-linux (flock)'
    [[ ! -L $ROOT/logs/.operation.lock ]] || die 'Некорректный файл блокировки журнала'
    exec 8>"$ROOT/logs/.operation.lock"
    flock -n 8 || die 'Другое действие ещё выполняется; предыдущий журнал сохранён'
    local created kind=${COMPONENT:-maintenance}
    case "$ACTION" in
        *subscription-page) kind=subscription-page;;
        *panel|renew-panel-certificate) kind=panel;;
        *node|renew-node-certificate|configure-node-site) kind=node;;
    esac
    case "$ACTION" in status|logs|show-config|check-panel|--check-release) kind=diagnostics;; esac
    case "$kind" in panel|node|subscription-page|maintenance|diagnostics) ;; *) die 'Некорректный компонент журнала';; esac
    created=$(mktemp "$ROOT/logs/.installer-log.XXXXXXXX")
    chmod 0600 "$created"
    LOG="$ROOT/logs/installer-$kind.log"
    mv -fT -- "$created" "$LOG"
    OPERATION_LOG_ACTIVE=true; OPERATION_STARTED=$SECONDS
    trap 'operation_log_finish "$?"' EXIT
    trap 'operation_log_error "$?" "$LINENO" "${FUNCNAME[*]}"' ERR
    trap 'operation_interrupted INT 130' INT
    trap 'operation_interrupted TERM 143' TERM
    trap 'operation_interrupted HUP 129' HUP
    operation_log_event START "action=$ACTION requested=${VERSION:-latest} architecture=$(uname -m) kernel=$(uname -r)"
    printf '  Подробный журнал: %s\n' "$LOG"
    exec {OPERATION_STDERR}>&2
    exec 2> >(tee -a -- "$LOG" >&"$OPERATION_STDERR")
    OPERATION_LOG_PID=$!
}
report_update_progress() {
    [[ -n ${REMNACUST_UPDATE_JOB:-} && -n ${HELPER_ROOT:-} ]] || return 0
    python3 "$HELPER_ROOT/update-agent.py" --root "$ROOT" progress --job "$REMNACUST_UPDATE_JOB" \
        --stage "$1" --label "$2" --event "$3" >> "$LOG" 2>&1 || true
}
step() {
    local title=$1 pid status=0 i=0 display width stage=preparation started=$SECONDS; shift
    case "$1" in
        fetch_source) stage=checking;;
        prepare_image|prepare_subscription_image) stage=download;;
        backup_panel_data) stage=backup;;
        wait_ready) stage=readiness;;
        verify_database) stage=verifying;;
        compose) stage=applying;;
    esac
    [[ -n $LOG ]] || die 'Не настроен журнал операции'
    operation_log_event STEP "started: $title"
    report_update_progress "$stage" "$title" running
    "$@" >> "$LOG" 2>&1 & pid=$!
    local LC_ALL=C.UTF-8
    if [[ -t 1 && -n $ACCENT ]]; then
        local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
        while kill -0 "$pid" 2>/dev/null; do
            width=$(terminal_width); display=$title
            ((${#display} <= width-5)) || display="${display:0:width-6}…"
            printf '\r  %s%s%s %s' "$ACCENT" "${frames[i%10]}" "$RESET" "$display"
            i=$((i+1)); sleep .12
        done
        printf '\r\033[2K'
    else
        terminal_text "… $title" '  ' '    '
    fi
    wait "$pid" || status=$?
    operation_log_event STEP "finished: $title; exit=$status elapsed=$((SECONDS-started))s"
    if ((status)); then report_update_progress "$stage" "$title" failed
    else report_update_progress "$stage" "$title" done; fi
    if ((status)); then printf '%s  × %s · журнал: %s%s\n' "$ROSE" "$title" "$LOG" "$RESET" >&2; return "$status"; fi
    info "✓ $title"
}
package_step() {
    if [[ -n $OPERATION_STDERR ]] && [[ -t $OPERATION_STDERR ]]; then
        package_step_command "$@" 2>&"$OPERATION_STDERR"
    else package_step_command "$@"; fi
}
package_step_command() {
    local title=$1 operation=$2 status=0 plan='' stage=checking; shift 2
    [[ -z ${SOURCE:-} ]] || stage=preparation
    local -a apt_command=(apt-get -y -o DPkg::Lock::Timeout=120 -o APT::Get::Assume-No=false "$operation" "$@")
    command -v apt-get >/dev/null || die 'Нужен APT: системные пакеты обновляются на сервере Ubuntu/Debian'
    info "$title"
    [[ -z ${LOG:-} ]] || printf 'APT %s: started\n' "$operation" >> "$LOG"
    report_update_progress "$stage" "$title" running
    if [[ ! -t 0 || ! -t 1 || ! -t 2 ]]; then
        if [[ $operation != update ]]; then
            plan=$(mktemp "${WORK:-${TMPDIR:-/tmp}}/remnacust-apt-plan.XXXXXXXX") || return $?
            LC_ALL=C DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" --simulate > "$plan" 2>&1 || status=$?
            if ((status)); then
                cat -- "$plan" >&2; rm -f -- "$plan"
                report_update_progress "$stage" "$title" failed
                return "$status"
            fi
            if grep -Eq '^(Inst|Conf|Remv) ' "$plan" || ! grep -Eq '^0 upgraded, 0 newly installed, 0 to remove' "$plan"; then
                cat -- "$plan" >&2; rm -f -- "$plan"
                printf 'Системные пакеты требуют обновления в SSH-терминале для возможных вопросов настройки dpkg/debconf. Продолжение APT подтверждается автоматически (-y); --yes не выбирает настройки пакетов.\n' >&2
                report_update_progress "$stage" 'Обновите системные пакеты в SSH-терминале' failed
                return 75
            fi
            rm -f -- "$plan"
        fi
    fi
    if $OPERATION_LOG_ACTIVE && [[ -t 0 && -t 1 && -t 2 ]]; then
        command -v script >/dev/null || die 'Нужен util-linux (script) для интерактивного журнала APT'
        local package_command
        printf -v package_command '%q ' env DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}"
        script --quiet --return --flush --append --echo never --log-out "$LOG" --command "$package_command" || status=$?
    elif $OPERATION_LOG_ACTIVE; then
        DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" 2>&1 | tee -a -- "$LOG" || status=$?
    else
        DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" || status=$?
    fi
    [[ -z ${LOG:-} ]] || printf 'APT %s: exit %s\n' "$operation" "$status" >> "$LOG"
    if ((status)); then
        report_update_progress "$stage" "$title" failed
        printf 'Обновление системных пакетов не завершено (код %s). Действие остановлено; исправьте ошибку APT/dpkg и повторите команду.\n' "$status" >&2
        return "$status"
    fi
    report_update_progress "$stage" "$title" done
    info "✓ $title"
}
update_system_packages() {
    [[ $ACTION != --check-release ]] || return 0
    if $DRY_RUN; then
        info 'Пробный запуск: системные пакеты не изменяются'
        return 0
    fi
    case "$ACTION" in install-*|upgrade-*|migrate-remnawave-*) supported_os_codename >/dev/null || return $?;; esac
    if [[ $ACTION == upgrade-panel && ${REMNACUST_UPDATE_JOB:-} =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ &&
          ${REMNACUST_RELEASE_ENTRY_FILE:-} == "$ROOT/control/release-${REMNACUST_UPDATE_JOB}.sh" &&
          ( ! -t 0 || ! -t 1 || ! -t 2 ) ]]; then
        info 'Обновление панели без APT. Обслуживание ОС отложено: выполните обновление системных пакетов отдельно в SSH-терминале.'
        report_update_progress checking 'Обслуживание ОС отложено до SSH; обновляется только панель' done
        return 0
    fi
    package_step 'Обновление списка системных пакетов' update -o APT::Update::Error-Mode=any || return $?
    package_step 'Обновление системных пакетов' upgrade --with-new-pkgs || return $?
    if [[ -f /var/run/reboot-required ]]; then
        info 'Системе нужна перезагрузка. Выполните её отдельно в удобное время; установщик сервер не перезагружает.'
    fi
}
helper() {
    if $OPERATION_LOG_ACTIVE; then python3 "$HELPER" "$@"
    elif [[ -n ${LOG:-} ]]; then python3 "$HELPER" "$@" 2> >(tee -a -- "$LOG" >&2)
    else python3 "$HELPER" "$@"; fi
}
get() { helper get --state "$STATE" --key "$1"; }
compose() {
    local -a args=(); local file
    for file in "${FILES[@]}"; do args+=(-f "$file"); done
    docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" "${args[@]}" "$@"
}
load_state() {
    [[ -f $STATE ]] || die 'Установка не зарегистрирована; используйте migrate-remnawave-panel/node'
    DEPLOY=$(get directory); PROJECT=$(get project)
    mapfile -t FILES < <(get composeFiles); mapfile -t APPS < <(get applications); mapfile -t EXTRAS < <(get extraServices)
    ((${#FILES[@]}&&${#APPS[@]})) || die 'Неполные метаданные установки'
}
capture_running_apps() {
    local service id
    RUNNING_APPS=()
    for service in "${APPS[@]}"; do
        id=$(compose ps --all --quiet "$service")
        if [[ -n $id && $(docker inspect --format '{{.State.Running}}' "$id") == true ]]; then
            RUNNING_APPS+=("$service")
        fi
    done
}
start_selected_apps() {
    local service
    local -a stopped=()
    for service in "${APPS[@]}"; do
        [[ " ${START_APPS[*]} " == *" $service "* ]] || stopped+=("$service")
    done
    if ((${#stopped[@]})); then
        compose up --no-start --no-deps --no-build --pull never "${stopped[@]}" || return $?
    fi
    if ((${#START_APPS[@]})); then
        compose up -d --no-deps --no-build --pull never "${START_APPS[@]}" || return $?
    fi
}
load_restore_apps() {
    # An explicitly empty list means all applications were stopped in the backup.
    python3 - "$STATE" > "$WORK/restore-applications" <<'PY'
import json,sys
s=json.load(open(sys.argv[1]));apps=s.get('runningApplications',s['applications'])
if not isinstance(apps,list) or any(a not in s['applications'] for a in apps):raise SystemExit('Invalid application state')
if apps:print('\n'.join(apps))
PY
    local status=$?
    ((status==0)) || return "$status"
    mapfile -t START_APPS < "$WORK/restore-applications"
}
supported_os_codename() {
    local release=${1:-/etc/os-release} id version
    [[ -f $release ]] || die 'Не определена ОС: отсутствует /etc/os-release'
    # shellcheck disable=SC1090,SC1091
    id=$(unset ID; . "$release"; printf '%s' "${ID:-}")
    # shellcheck disable=SC1090,SC1091
    version=$(unset VERSION_ID; . "$release"; printf '%s' "${VERSION_ID:-}")
    case "$id:$version" in
        ubuntu:22.04) printf jammy;;
        ubuntu:24.04) printf noble;;
        ubuntu:26.04) printf resolute;;
        debian:12) printf bookworm;;
        debian:13) printf trixie;;
        *) die "Поддерживаются Ubuntu 22.04 LTS, Ubuntu 24.04 LTS, Ubuntu 26.04 LTS, Debian 12 и Debian 13. Обнаружено: ${id:-неизвестно} ${version:-неизвестно}";;
    esac
}
prepare_host() {
    local id codename
    codename=$(supported_os_codename) || return $?
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Для установки нужен root на Linux'
    case "$(uname -m)" in x86_64|aarch64) ;; *) die 'Нужна архитектура amd64 или arm64';; esac
    id=$(unset ID; . /etc/os-release; printf '%s' "${ID:-}")
    case "$id" in ubuntu|debian) ;; *) die 'Не определён репозиторий Docker для ОС';; esac
    if ! command -v python3 >/dev/null || ! command -v curl >/dev/null || ! command -v flock >/dev/null || ! command -v tar >/dev/null || ! command -v openssl >/dev/null; then
        package_step 'Подготовка системных пакетов' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Python, curl, util-linux, OpenSSL' install ca-certificates curl python3 util-linux tar openssl || return $?
    fi
    installed_helper || return $?
    if ! command -v docker >/dev/null; then
        package_step 'Индекс пакетов' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Ключи репозитория Docker' install ca-certificates curl || return $?
        install -d -m 0755 /etc/apt/keyrings
        download "https://download.docker.com/linux/$id/gpg" "$WORK/docker.asc"
        install -m 0644 "$WORK/docker.asc" /etc/apt/keyrings/remnacust-docker.asc
        printf 'deb [arch=%s signed-by=/etc/apt/keyrings/remnacust-docker.asc] https://download.docker.com/linux/%s %s stable\n' "$(dpkg --print-architecture)" "$id" "$codename" > /etc/apt/sources.list.d/remnacust-docker.list
        package_step 'Индекс Docker' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Docker Engine и Compose' install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return $?
        systemctl enable --now docker
    fi
    docker info >/dev/null 2>&1 || die 'Docker установлен, но daemon недоступен; текущая установка не изменена'
    if ! docker compose version >/dev/null 2>&1; then
        package_step 'Индекс Compose' update -o APT::Update::Error-Mode=any || return $?
        if apt-cache show docker-compose-plugin >/dev/null 2>&1; then package_step 'Docker Compose plugin' install docker-compose-plugin || return $?
        elif apt-cache show docker-compose-v2 >/dev/null 2>&1; then package_step 'Docker Compose v2' install docker-compose-v2 || return $?
        else die 'Нет пакета Compose v2 в настроенных репозиториях; Docker daemon не изменён'; fi
    fi
    docker compose version >/dev/null || die 'Нужен Docker Compose v2'
}
port_free() {
    python3 - "$1" <<'PY'
import socket,sys
port=int(sys.argv[1])
for family,address in [(socket.AF_INET,'0.0.0.0'),(socket.AF_INET6,'::')]:
    s=socket.socket(family,socket.SOCK_STREAM)
    try:
        if family==socket.AF_INET6:s.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
        s.bind((address,port))
    except OSError as e:
        if e.errno not in (97,99):raise SystemExit('Порт занят: '+str(port))
    finally:s.close()
PY
}
choose_subscription_port() {
    local candidate=$1 reserved=${2:-}
    while true; do
        if [[ $candidate == 80 || $candidate == 443 || -n $reserved && $candidate == "$reserved" ]]; then
            printf '  Порт сайта подписки должен отличаться от портов панели и HTTPS.\n' >&2
        elif helper validate --port "$candidate" >/dev/null && port_free "$candidate"; then
            printf '%s' "$candidate"; return 0
        fi
        [[ -t 0 ]] && ! $YES || return 1
        printf '  Выберите другой свободный порт; работающие сервисы сохраняются.\n' >&2
        candidate=$(ask_required 'Свободный порт страницы подписки') || return $?
    done
}
panel_processes_ready() {
    local id=$1 service=$2
    [[ $COMPONENT == panel && " ${APPS[*]} " == *" $service "* ]] || return 0
    [[ $service != remnawave-subscription-page ]] || return 0
    docker exec "$id" node -e 'const fs=require("node:fs");if(!fs.existsSync("/opt/pm2/package.json"))process.exit(0);try{const {execFileSync}=require("node:child_process");const rows=JSON.parse(execFileSync("pm2",["jlist"],{timeout:5000,maxBuffer:16*1024*1024,encoding:"utf8"}));const names=new Set(["remnawave-api","remnawave-jobs","remnawave-scheduler"]);const apps=rows.filter(x=>names.has(x.name));process.exit(apps.length&&apps.every(x=>x.pm2_env.status==="online"&&x.pm2_env.restart_time===0)?0:1);}catch{process.exit(1)}' >/dev/null 2>&1
}
node_application_ready() {
    local id=$1 service=$2
    [[ $COMPONENT == node && $service == "$(get mainService)" ]] || return 0
    docker exec "$id" sh -c 'export PATH="/command:$PATH"; exec /command/with-contenv "$@"' sh node -e '
const fs=require("node:fs"),{execFileSync}=require("node:child_process");
function coreReady(){
 const selected="/var/lib/remnawave/core-manager/state.json";
 const selection=fs.existsSync(selected)?JSON.parse(fs.readFileSync(selected,"utf8")):{};
 if(selection.operation?.status==="running")throw Error();
 if(selection.paused===true)return;
 if(process.argv[1]!=="true"&&!fs.existsSync("/var/lib/remnacust/run/core-state/checkpoint.pb"))return;
 const service=process.env.XRAY_S6_SERVICE_DIR||"/run/service/xray";
 const status=()=>execFileSync("/command/s6-svstat",["-o","up,pid",service],{timeout:2000,maxBuffer:4096,encoding:"utf8"}).trim();
 const before=status();if(!/^true [1-9][0-9]*$/.test(before))throw Error();
 const socket=process.env.XTLS_API_SOCKET_PATH;if(!socket)throw Error();let server;
 if(process.env.REMNACUST_NODE_RUNTIME==="1"){
  if(!/^\/run\/remnacust-xray-[a-zA-Z0-9]{10}\/api\.sock$/.test(socket))throw Error();
  const parent=fs.lstatSync(require("node:path").dirname(socket)),info=fs.lstatSync(socket),uid=process.getuid();
  if(!parent.isDirectory()||!info.isSocket()||((parent.mode|info.mode)&0o077)||parent.uid!==uid||info.uid!==uid)throw Error();
  server="unix:"+socket;
 }else if(/^xtls-api-[a-zA-Z0-9]{10}$/.test(socket)){
  server="unix-abstract:"+socket;
 }else if(socket.startsWith("/")){
  server="unix:"+socket;
 }else{throw Error();
 }
 const binary=fs.existsSync("/usr/local/bin/rw-core")?"/usr/local/bin/rw-core":"/usr/local/bin/xray";
 const response=JSON.parse(execFileSync(binary,["api","statssys","--server="+server,"--timeout=2"],{timeout:3000,maxBuffer:8192,encoding:"utf8"}));
 if(!response||typeof response!=="object"||Array.isArray(response)||status()!==before)throw Error();
}
const s=require("node:net").connect(Number(process.env.NODE_PORT||2222),"127.0.0.1");
s.on("connect",()=>{s.destroy();try{coreReady();process.exit(0);}catch{process.exit(1);}});
s.on("error",()=>process.exit(1));setTimeout(()=>process.exit(1),10000);
' "$NODE_CORE_REQUIRED" >/dev/null 2>&1
}
wait_ready() {
    local service id state before attempt ready
    for service in "${START_APPS[@]}"; do
        id=$(compose ps --all --quiet "$service")
        [[ -n $id ]] || return 1
        ready=false
        for ((attempt=1; attempt<=90; attempt++)); do
            state=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$id")
            if [[ $state == healthy ]] && panel_processes_ready "$id" "$service" && node_application_ready "$id" "$service"; then ready=true; break; fi
            if [[ $state == unhealthy || $state == exited || $state == dead ]]; then return 1; fi
            if (( $(docker inspect --format '{{.RestartCount}}' "$id") >= 3 )); then return 1; fi
            if [[ $state == running ]]; then
                before=$(docker inspect --format '{{.State.Running}} {{.RestartCount}} {{.State.StartedAt}}' "$id")
                sleep 5
                if [[ $(docker inspect --format '{{.State.Running}} {{.RestartCount}} {{.State.StartedAt}}' "$id") == "$before" ]]; then
                    if node_application_ready "$id" "$service" && panel_processes_ready "$id" "$service"; then ready=true; break; fi
                fi
            fi
            sleep 2
        done
        $ready || return 1
    done
}
prepare_image() {
    [[ -f $SOURCE/images.json ]] || die 'В этом старом выпуске нет готовых Docker-образов. Выберите latest; сборка на сервере отключена.'
    if docker image inspect "$IMAGE" > "$WORK/image.inspect.json" 2>/dev/null; then
        verify_loaded_image
        return
    fi
    local docker_directory free_kb needed_kb
    docker_directory=$(docker info --format '{{.DockerRootDir}}')
    free_kb=$(df -Pk "$docker_directory" | awk 'NR==2 {print $4}')
    needed_kb=$(( $(image_field size) * 4 / 1024 + 512 * 1024 ))
    ((free_kb >= needed_kb)) || die 'Недостаточно места для скачивания и распаковки Docker-образа; текущая установка не изменена'
    if docker pull "$(image_field registry)"; then
        docker tag "$(image_field registry)" "$IMAGE"
        docker image inspect "$IMAGE" > "$WORK/image.inspect.json"
        verify_loaded_image
        return
    fi
    info 'GHCR недоступен; скачиваем тот же проверенный образ из GitHub Release'
    download "$(image_field url)" "$WORK/image.tar.gz"
    python3 "$HELPER_ROOT/images.py" archive --image "${IMAGE_METADATA:-$WORK/image.json}" --file "$WORK/image.tar.gz"
    docker load --input "$WORK/image.tar.gz"
    docker image inspect "$IMAGE" > "$WORK/image.inspect.json"
    verify_loaded_image
}
verify_loaded_image() {
    if python3 "$HELPER_ROOT/images.py" inspect --image "${IMAGE_METADATA:-$WORK/image.json}" --file "$WORK/image.inspect.json" --quiet; then return; fi
    # Import into containerd may regenerate the manifest. Verify its exact config,
    # including layer digests, without writing another image copy to the server.
    docker save "$IMAGE" | python3 "$HELPER_ROOT/images.py" saved --image "${IMAGE_METADATA:-$WORK/image.json}"
}
image_field() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])' "${IMAGE_METADATA:-$WORK/image.json}" "$1"; }
select_subscription_image() {
    python3 "$HELPER_ROOT/images.py" select --root "$SOURCE" --tag "$TAG" --assets "$WORK/release.json" \
        --repository "$REPO" --component subscription-page --architecture "$(dpkg --print-architecture)" > "$WORK/subscription-image.json"
    local IMAGE_METADATA="$WORK/subscription-image.json"
    SUBSCRIPTION_IMAGE=$(image_field image)
    SUBSCRIPTION_IMAGE_VERSION=$(image_field version)
}
prepare_subscription_image() {
    local IMAGE=$SUBSCRIPTION_IMAGE IMAGE_METADATA="$WORK/subscription-image.json"
    prepare_image
}
find_existing() {
    local main id
    main=remnawave; [[ $COMPONENT != node ]] || main=remnanode
    if [[ -n $CONTAINER ]]; then id=$CONTAINER
    elif [[ -n $DIRECTORY || -n $COMPOSE_FILE ]]; then
        DEPLOY=${DIRECTORY:-$(dirname "$COMPOSE_FILE")}; DEPLOY=$(realpath "$DEPLOY")
        if [[ -n $COMPOSE_FILE ]]; then FILES=("$(realpath "$COMPOSE_FILE")")
        else for id in compose.json compose.yml compose.yaml docker-compose.yml docker-compose.yaml; do [[ ! -f $DEPLOY/$id ]] || { FILES=("$DEPLOY/$id"); break; }; done; fi
        ((${#FILES[@]})) || die 'В каталоге нет Compose-файла'
        local -a args=(); for id in "${FILES[@]}"; do args+=(-f "$id"); done
        id=$(docker compose --project-directory "$DEPLOY" "${args[@]}" ps --all --quiet "$main")
        [[ -n $id ]] || die 'Не найден контейнер приложения; укажите --container'
    else
        local -a ids=(); mapfile -t ids < <(docker ps --all --filter "label=com.docker.compose.service=$main" --format '{{.ID}}')
        ((${#ids[@]}==1)) || die 'Укажите --directory или --container: контейнер не найден либо их несколько'
        id=${ids[0]}
    fi
    docker inspect "$id" > "$WORK/container.before.json"
    local -a discovery=(); [[ -z $DIRECTORY ]] || discovery=(--directory "$DIRECTORY")
    [[ -z $COMPOSE_FILE ]] || discovery+=(--compose-file "$(realpath "$COMPOSE_FILE")")
    helper discover --inspect "$WORK/container.before.json" --component "$COMPONENT" --target "$WORK/state.json" "${discovery[@]}"
    if [[ -f $ROOT/registry/$COMPONENT.json ]]; then
        python3 - "$WORK/state.json" "$ROOT/registry/$COMPONENT.json" <<'PY'
import json,sys
p=sys.argv[1];new=json.load(open(p));old=json.load(open(sys.argv[2]))
if new['project']==old['project'] and new['directory']==old['directory']:
 for key in ['nodeDomain','nodeSiteMode','nodeSitePort','nodeInboundPort','nodeSelfstealPort','panelDomain','proxy','apiPort','extraServices','version','image','ownedServices','tls','subscriptionUrls','subscriptionPage','subscriptionPort','subscriptionTokenUuid','subscriptionMigration','composeEntryPoint']:
  if key in old and (key != 'apiPort' or key not in new) and (key != 'composeEntryPoint' or old[key] in new.get('composeFiles',[])):new[key]=old[key]
 json.dump(new,open(p,'w'),indent=2)
PY
    fi
    STATE="$WORK/state.json"; load_state
    cp "$STATE" "$WORK/state.before.json"
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.before.json"
    local -a project_ids=(); mapfile -t project_ids < <(docker ps --all --quiet --filter "label=com.docker.compose.project=$PROJECT")
    docker inspect "${project_ids[@]}" > "$WORK/project-containers.json"
    local -a subscription_options=()
    if [[ $COMPONENT == panel && $IMAGE != discovery-only ]]; then subscription_migration_wizard; fi
    if [[ $COMPONENT == panel && $IMAGE != discovery-only ]] && python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(not (s.get("subscriptionPage") or s.get("subscriptionMigration")))' "$STATE"; then
        select_subscription_image
        step 'Готовый образ сайта подписки' prepare_subscription_image
        subscription_options=(--subscription-image "$SUBSCRIPTION_IMAGE")
    fi
    helper transform --source "$WORK/compose.before.json" --inspect "$WORK/container.before.json" --roles "$WORK/project-containers.json" --component "$COMPONENT" --image "$IMAGE" "${subscription_options[@]}" --target "$WORK/compose.after.json" --state "$STATE"
    panel_ipv6_candidate "$WORK/compose.after.json"
    mapfile -t APPS < <(get applications)
    capture_running_apps
    START_APPS=("${RUNNING_APPS[@]}")
    NODE_CORE_REQUIRED=false
    if [[ $COMPONENT == node && " ${START_APPS[*]} " == *" $(get mainService) "* ]] &&
        docker exec "$id" node -e 'try{const s=require("node:child_process").execFileSync("/command/s6-svstat",["-o","up,pid",process.env.XRAY_S6_SERVICE_DIR||"/run/service/xray"],{timeout:2000,maxBuffer:4096,encoding:"utf8"}).trim();process.exit(/^true [1-9][0-9]*$/.test(s)?0:1);}catch{process.exit(1)}' >/dev/null 2>&1; then
        NODE_CORE_REQUIRED=true
    fi
    python3 - "$WORK/state.before.json" "${APPS[@]}" <<'PY'
import json,sys
p=sys.argv[1];s=json.load(open(p));s['applications']=sys.argv[2:];json.dump(s,open(p,'w'),indent=2)
PY
}
subscription_migration_wizard() {
    local script="$HELPER_ROOT/subscription_migration.py" count choice index
    [[ -f $script ]] || return 0
    if python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(not (s.get("subscriptionMigration") or s.get("subscriptionPage")))' "$STATE"; then return 0; fi
    [[ $ACTION == migrate-remnawave-panel || $ACTION == upgrade-panel ]] || return 0
    local -a candidates=()
    mapfile -t candidates < <(docker ps --all --quiet)
    (("${#candidates[@]}")) || return 0
    docker inspect "${candidates[@]}" > "$WORK/subscription-containers.json"
    python3 -I "$script" discover --panel "$WORK/container.before.json" --containers "$WORK/subscription-containers.json" --output "$WORK/subscription-candidates.json"
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$WORK/subscription-candidates.json")
    ((count > 0)) || return 0
    python3 - "$WORK/subscription-candidates.json" <<'PY'
import json,sys
for index,item in enumerate(json.load(open(sys.argv[1])),1):
 print(f"  {index}. Сайт подписки: {item['project']}/{item['service']} · {item['directory']}")
PY
    if $SUBSCRIPTION_PAGE_SET; then
        choice=no; if $SUBSCRIPTION_PAGE; then choice=yes; fi
    elif [[ -t 0 ]]; then
        choice=$(ask_yes_no 'Перенести установленную страницу подписки на Remnacust?') || return $?
    else choice=no; fi
    if [[ $choice != yes ]]; then info 'Страница подписки сохранена без изменений.'; return 0; fi
    index=1
    if ((count > 1)); then
        while true; do
            index=$(ask_required 'Номер страницы для переноса') || return $?
            if [[ $index =~ ^[0-9]{1,3}$ ]] && ((10#$index>=1 && 10#$index<=count)); then index=$((10#$index)); break; fi
            printf '  Выберите номер от 1 до %s.\n' "$count" >&2
        done
    fi
    python3 -I "$script" select --source "$WORK/subscription-candidates.json" --index "$((index-1))" --state "$STATE"
    if [[ -z $PAGE_PANEL_URL && -t 0 ]] && ! $YES; then
        choice=$(ask_yes_no 'Использовать эту панель для переносимой страницы подписки?' y) || return $?
        if [[ $choice != yes ]]; then PAGE_PANEL_URL=$(ask_required 'HTTPS адрес другой панели') || return $?; fi
    fi
}
subscription_migration_apply() {
    local script="$HELPER_ROOT/subscription_migration.py" token_uuid id
    [[ -n $SUBSCRIPTION_IMAGE && -f $script ]] || return 1
    token_uuid=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["subscriptionMigration"]["tokenUuid"])' "$STATE")
    id=$(compose ps --quiet "$(get mainService)")
    local -a connection_options=()
    if [[ -n $PAGE_PANEL_URL && $PAGE_PANEL_URL != auto ]]; then
        subscription_page_token "$PAGE_PANEL_URL" "$WORK/migration-subscription-token.txt" || return $?
        connection_options=(--panel-url "$PAGE_PANEL_URL")
    else
        docker exec -i --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" "$id" node - < "$HELPER_ROOT/subscription.cjs" > "$WORK/migration-subscription-token.txt"
    fi
    chmod 600 "$WORK/migration-subscription-token.txt"
    local result=0
    python3 -I "$script" upgrade --state "$STATE" --image "$SUBSCRIPTION_IMAGE" --token "$WORK/migration-subscription-token.txt" --backup-root "$ROOT/backups" --version "${COMPONENT_VERSION:-${TAG#v}}" --release "$TAG" "${connection_options[@]}" || result=$?
    rm -f -- "$WORK/migration-subscription-token.txt"
    if ((result != 0)); then info 'Панель обновлена. Перенос сайта не завершён; предыдущая конфигурация сайта восстановлена.'; return "$result"; fi
}

backup_panel_data() {
    local id
    id=$(compose ps --all --quiet "$(get mainService)")
    [[ -n $id ]] || return 1
    local backup_image=${IMAGE:-$(docker inspect --format '{{.Config.Image}}' "$id")}
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$backup_image" - > "$BACKUP/database.dump" <<'JS'
const {spawnSync}=require('node:child_process');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const result=spawnSync('pg_dump',['--format=custom'],{env,stdio:'inherit'});process.exit(result.status??1);
JS
    [[ -s $BACKUP/database.dump ]] || return 1
    docker run --rm -i --entrypoint pg_restore "$backup_image" --list < "$BACKUP/database.dump" > "$BACKUP/database.toc"
    grep -q 'TABLE DATA public users ' "$BACKUP/database.toc"
}
backup_current() {
    capture_running_apps
    BACKUP="$ROOT/backups/$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    mkdir -p "$BACKUP"; chmod 700 "$BACKUP"
    if [[ -f $WORK/state.before.json ]]; then cp "$WORK/state.before.json" "$BACKUP/state.before.json"; else cp "$STATE" "$BACKUP/state.before.json"; fi
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$BACKUP/compose.before.json"
    local i=0 file; for file in "${FILES[@]}"; do cp -p "$file" "$BACKUP/original-$i"; i=$((i+1)); done
    [[ ! -f $DEPLOY/.env ]] || cp -L -p "$DEPLOY/.env" "$BACKUP/environment.before"
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$BACKUP/container.before.json"
    python3 - "$BACKUP" "${RUNNING_APPS[@]}" <<'PY'
import json,pathlib,shutil,sys
p=pathlib.Path(sys.argv[1]);s=json.load(open(p/'state.before.json'));c=json.load(open(p/'container.before.json'))[0]
s['image']=c['Config']['Image'];s['runningApplications']=sys.argv[2:];(p/'state.before.json').write_text(json.dumps(s,indent=2))
config=json.load(open(p/'compose.before.json'));files={}
for service in config['services'].values():
 for item in service.get('env_file',[]):
  f=pathlib.Path(item.get('path') if isinstance(item,dict) else item)
  if f.is_file():files[str(f.resolve())]=None
for i,path in enumerate(files):
 name='env-file-'+str(i);shutil.copyfile(path,p/name);files[path]=name
(p/'env-files.json').write_text(json.dumps(files,indent=2))
PY
    if [[ $COMPONENT == panel ]]; then step 'Согласованная копия PostgreSQL' backup_panel_data; fi
    find "$BACKUP" -maxdepth 1 -type f -exec chmod 600 {} +
    backup_hashes
    info "Резервная копия: $BACKUP"
}
recover() {
    local result=${1:-$?}; trap - ERR; trap '' INT TERM HUP; set +e
    operation_log_event ERROR "exit=$result line=${BASH_LINENO[0]} functions=${FUNCNAME[*]} rollback=$CHANGED database-changed=$DB_CHANGED"
    if $CHANGED && [[ -n $BACKUP ]]; then
        if [[ $COMPONENT == node ]] || ! $DB_CHANGED; then
            if [[ $COMPONENT == node ]] && ! compose stop "${APPS[@]}" >> "$LOG" 2>&1; then
                info 'Не удалось остановить новую ноду; автоматический откат не запускает второй экземпляр'
                exit "${result:-1}"
            fi
            helper restore-compose --directory "$BACKUP" >> "$LOG" 2>&1 || { info 'Не удалось восстановить Compose; приложения не запускаются'; exit "${result:-1}"; }
            STATE="$BACKUP/state.before.json"; load_state
            load_restore_apps >> "$LOG" 2>&1 || { info 'Не удалось прочитать исходное состояние запуска; приложения не запускаются'; exit "${result:-1}"; }
            local pending=false
            if [[ $COMPONENT == node && -f $WORK/node-state-plan.json ]]; then
                pending=$(python3 - "$WORK/node-state-plan.json" "$BACKUP/compose-files.before.json" <<'PY'
import json,sys
plan,manifest=[json.load(open(path)) for path in sys.argv[1:]]
print('true' if plan['copies'] and not manifest.get('nodeStateRollback') else 'false')
PY
                ) || { info 'Состояние snapshot не подтверждено; пересоздание исходной ноды запрещено'; exit "${result:-1}"; }
            fi
            if $pending; then
                local original primary
                original=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[0]["Id"])' "$BACKUP/container.before.json")
                primary=$(get mainService)
                if [[ ! $original =~ ^[a-f0-9]{12,64}$ ]] || [[ $(docker inspect --format '{{.Id}}' "$original" 2>/dev/null) != "$original" ]]; then
                    info 'Исходный контейнер с PRIVATE state недоступен; пересоздание до завершённого snapshot запрещено'
                    exit "${result:-1}"
                fi
                if [[ " ${START_APPS[*]} " == *" $primary "* ]] && ! docker start "$original" >> "$LOG" 2>&1; then
                    info 'Исходную ноду не удалось запустить; её PRIVATE state сохранён в прежнем контейнере'
                    exit "${result:-1}"
                fi
            else
                if [[ $COMPONENT == node ]] && ! verify_node_image_policy >> "$LOG" 2>&1; then
                    info 'Предыдущий образ не поддерживает сохранённые квоты или состояние портов; нода оставлена остановленной. Установите совместимый выпуск, не обнуляя состояние.'
                    exit "${result:-1}"
                fi
                if ! start_selected_apps >> "$LOG" 2>&1; then
                    info 'Предыдущую версию не удалось запустить; сохранённое состояние не обнулялось'
                    exit "${result:-1}"
                fi
            fi
            if ! wait_ready >> "$LOG" 2>&1; then
                info 'Готовность предыдущей версии не подтверждена; проверьте status и журнал'
                exit "${result:-1}"
            fi
            if ! helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json" >> "$LOG" 2>&1; then
                info 'Предыдущая версия запущена, но реестр управления не обновился; сохраните журнал и проверьте status'
                exit "${result:-1}"
            fi
            info 'Возвращена предыдущая конфигурация приложения; проверьте status'
        else
            compose stop "${APPS[@]}" >> "$LOG" 2>&1
            printf '%s  Процессы панели остановлены. Копия: %s\n  Восстановление: remnacust restore-panel --backup %q%s\n' "$ROSE" "$BACKUP" "$BACKUP" "$RESET" >&2
        fi
    fi
    printf '%s  Операция не завершена; журнал: %s%s\n' "$ROSE" "$LOG" "$RESET" >&2
    exit "${result:-1}"
}
verify_node_image_policy() {
    # The probe has no public ports and starts no daemon. An old image must not
    # silently ignore reserves already issued to this persistent node state.
    compose run --rm --no-deps --pull never -T --entrypoint node "$(get mainService)" -e '
const fs=require("node:fs");let policy={};
try{policy=JSON.parse(fs.readFileSync("/var/lib/remnanode/host-policy.json","utf8"));}
catch(error){if(error.code!=="ENOENT")process.exit(2);}
const required=[];
const userQuota="remnacust-user-quota-reserves-v1";let userRequired=false;
function privateState(file,limit){
 let info;try{info=fs.lstatSync(file);}catch(error){if(error.code==="ENOENT")return null;throw error;}
 if(!info.isFile()||info.isSymbolicLink()||info.size>limit)throw Error("Invalid private quota state");
 const parent=fs.lstatSync(require("node:path").dirname(file)),uid=process.getuid?.();if(!parent.isDirectory()||parent.isSymbolicLink()||((info.mode|parent.mode)&0o077)||(uid!==undefined&&(info.uid!==uid||parent.uid!==uid)))throw Error("Quota state must remain private");
 const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
 try{const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>limit)throw Error("Private state changed");const data=Buffer.alloc(limit+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}if(count>limit)throw Error("Private state too large");return data.subarray(0,count);}finally{fs.closeSync(fd);}
}
try{
 const portPlan=privateState("/var/lib/remnanode/core/port-plan-state.json",1024);
 if(portPlan){
  const state=JSON.parse(portPlan.toString());
  const counter=value=>typeof value==="string"&&/^[1-9][0-9]{0,18}$/.test(value)&&BigInt(value)<=9223372036854775807n;
  if(!state||![1,2].includes(state.version)||!counter(state.revision)||typeof state.enabled!=="boolean"||typeof state.required!=="boolean"||
   (state.appliedRevision!==null&&(!counter(state.appliedRevision)||BigInt(state.appliedRevision)>BigInt(state.revision)))||
   (state.enabled&&!state.required)||(state.appliedRevision===state.revision&&state.required!==state.enabled))process.exit(4);
  if(state.version===2){
   const capability="remnacust-port-plan-delivery-v2",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
   if(boot.PORT_PLAN_DELIVERY_CAPABILITY!==capability||typeof boot.validateSavedPortPlan!=="function")process.exit(4);
   boot.validateSavedPortPlan(state);
   const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
   if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
   const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
   try{
    const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>64*1024*1024)process.exit(4);
    const data=Buffer.alloc(opened.size+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}
    if(count!==opened.size||!data.subarray(0,count).includes(Buffer.from(capability)))process.exit(4);
   }finally{fs.closeSync(fd);}
  }else if(state.delivery!==undefined||state.pluginDirty!==undefined||state.appliedInputsHash!==undefined||state.desiredPluginHash!==undefined)process.exit(4);
  if(state.required)required.push("remnacust-live-ports-v1");
 }
 const recoveryRequired=privateState("/var/lib/remnanode/quota/recovery-required.json",8192);
 let recovery;try{recovery=privateState("/var/lib/remnanode/quota/recovery.json",8192);}catch(error){if(!recoveryRequired)throw error;recovery=Buffer.from("{}");}
 if(recovery||recoveryRequired){
  const capability="remnacust-quota-recovery-fence-v1",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_RECOVERY_FENCE!==capability||typeof boot.verifyRecoveryState!=="function")process.exit(4);
  boot.verifyRecoveryState(recoveryRequired,recovery);required.push(capability);
  const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
  if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
  const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
  try{
   const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>64*1024*1024)process.exit(4);
   const data=Buffer.alloc(opened.size+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}
   if(count!==opened.size||!data.subarray(0,count).includes(Buffer.from(capability)))process.exit(4);
  }finally{fs.closeSync(fd);}
 }
 const marker=privateState("/var/lib/remnanode/quota/user-quota-required",128);
 const ledger=privateState("/var/lib/remnanode/quota/ledger.json",16*1024*1024);
 let registered=false,watermarked=false;
 if(ledger){
  const frames=ledger.toString().split("\n");if(frames.length>1&&frames.at(-1)!=="")process.exit(2);
  for(let i=0;i<frames.length;i++){
   const frame=frames[i];if(!frame&&i===frames.length-1&&i>0)break;
   const record=JSON.parse(frame),start=frame.indexOf("\"payload\":"),end=frame.lastIndexOf(",\"sha256\":");
   if(start<0||end<start||require("node:crypto").createHash("sha256").update(frame.slice(start+10,end)).digest("hex")!==record.sha256||
    !["remnacust-quota-reserves-v1","remnacust-quota-registrations-v1","remnacust-quota-watermarks-v1"].includes(record.payload?.version)||
    (registered&&record.payload.version==="remnacust-quota-reserves-v1")||
    (watermarked&&record.payload.version!=="remnacust-quota-watermarks-v1"))process.exit(2);
   registered=record.payload.version!=="remnacust-quota-reserves-v1";
   watermarked=record.payload.version==="remnacust-quota-watermarks-v1";
  }
 }
 if(registered||policy.quotaRegistrations){
  const capability="remnacust-quota-registrations-v1";
  if(policy.quotaRegistrations!==capability||policy.offlineReserves!=="remnacust-quota-reserves-v1")process.exit(2);
  const boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_REGISTRATION_CAPABILITY!==capability||typeof boot.registeredQuotaJournal!=="function")process.exit(4);
  const bundlePath="/opt/app/dist/main.js",bundleInfo=fs.lstatSync(bundlePath);
  if(!bundleInfo.isFile()||bundleInfo.isSymbolicLink()||bundleInfo.size>64*1024*1024)process.exit(4);
  const bundle=fs.readFileSync(bundlePath);
  if(bundle.length>64*1024*1024||!bundle.includes(Buffer.from(capability)))process.exit(4);
  required.push(capability);
 }
 if(watermarked||policy.quotaCheckpoint){
  const capability="remnacust-quota-watermarks-v1",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_WATERMARK_CAPABILITY!==capability||typeof boot.quotaJournalCheckpoint!=="function"||typeof boot.verifyQuotaCheckpoint!=="function")process.exit(4);
  boot.verifyQuotaCheckpoint(policy,boot.quotaJournalCheckpoint(ledger));
  const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
  if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
  const bytes=fs.readFileSync(file);if(bytes.length>64*1024*1024||!bytes.includes(Buffer.from(capability)))process.exit(4);
  required.push(capability);
 }
 if(marker){if(marker.toString()!==userQuota+"\n")process.exit(2);userRequired=true;}
 const cached=privateState("/var/lib/remnacust/run/core-state/checkpoint.pb",16*1024*1024+128);
 if(cached){
  const global="REMNACUST-CORE-STATE-2-USER-QUOTA\n",legacy="REMNACUST-CORE-STATE-1\n";
  const header=cached.subarray(0,global.length).toString()===global?global:legacy;
  const checksum=cached.subarray(header.length,header.length+64).toString(),payload=cached.subarray(header.length+65);
  if(cached.subarray(0,header.length).toString()!==header||!/^[a-f0-9]{64}$/.test(checksum)||cached[header.length+64]!==10||payload.length>16*1024*1024||require("node:crypto").createHash("sha256").update(payload).digest("hex")!==checksum)process.exit(2);
  userRequired ||= header===global;
 }
}catch{process.exit(2);}
if(userRequired||policy.userQuota){if(policy.userQuota!==userQuota)process.exit(2);required.push(userQuota);}
try{fs.lstatSync("/var/lib/remnanode/usage");required.push("remnacust-usage-receipts-v1");}
catch(error){if(error.code!=="ENOENT")process.exit(2);}
if(policy.offlineReserves){
 if(policy.offlineReserves!=="remnacust-quota-reserves-v1")process.exit(3);
 required.push("remnacust-quota-reserves-v1");
}
if(Object.values(policy.groups??{}).some(group=>group?.fenceAll===true||Object.values(group?.fencedOwners??{}).includes(true)))required.push("remnacust-quota-fences-v1");
if(required.some(marker=>marker===userQuota||marker==="remnacust-usage-receipts-v1"||marker==="remnacust-quota-reserves-v1"))required.push("remnacust-unreserved-usage-v1");
function selectedCore(){
 const saved=privateState("/var/lib/remnawave/core-manager/state.json",1024*1024);
 if(!saved)return {path:"/usr/local/bin/xray"};
 let state=JSON.parse(saved.toString());
 if(state.operation?.status==="running"){
  if(!state.recovery)throw Error("Missing core recovery selection");
  state=state.recovery;
 }
 if(!["profile","managed","bundled"].includes(state.mode)||typeof state.paused!=="boolean")throw Error("Invalid core selection");
 const binary=state.binary;
 if(state.mode==="bundled"&&["/usr/local/bin/xray","/usr/local/bin/xray-default"].includes(binary?.path))return {path:binary.path};
 if(!binary){if(state.mode==="managed")throw Error("Missing managed core");return {path:"/usr/local/bin/xray"};}
 if(!/^[a-f0-9]{64}$/.test(binary.sha256)||binary.path!=="/var/lib/remnawave/core-manager/"+binary.sha256)throw Error("Invalid managed core");
 return {path:binary.path,sha256:binary.sha256};
}
if(required.length){
 try{
  const selected=selectedCore(),details=fs.lstatSync(selected.path);if(!details.isFile()||details.isSymbolicLink()||details.size>192*1024*1024)process.exit(3);
  const binary=fs.readFileSync(selected.path);
  if(binary.length>192*1024*1024||(selected.sha256&&require("node:crypto").createHash("sha256").update(binary).digest("hex")!==selected.sha256))process.exit(3);
  if(required.some(marker=>!binary.includes(Buffer.from(marker))))process.exit(3);
 }catch{process.exit(3);}
}
'
}
install_cli() {
    local bin_directory=${1:-/usr/local/bin} cache_directory=${2:-/usr/local/lib/remnacust-installer/helpers} temporary
    prepare_helpers_install "$cache_directory"
    bash -n "$WORK/installer-entry.sh"
    install -d -m 0755 "$bin_directory"
    temporary=$(mktemp "$bin_directory/.remnacust.XXXXXXXX")
    if ! install -m 0755 "$WORK/installer-entry.sh" "$temporary"; then rm -f -- "$temporary"; return 1; fi
    mv -f -- "$temporary" "$bin_directory/remnacust"
    ln -sfn "$bin_directory/remnacust" "$bin_directory/remnacust-installer"
    ln -sfn "$bin_directory/remnacust" "$bin_directory/remnacust-setup"
}
configure_panel_updates() {
    [[ $COMPONENT == panel && -f $HELPER_ROOT/update-agent.py ]] || return 0
    if [[ ! -d /run/systemd/system ]]; then
        info 'Обновление из панели требует systemd; обновление через remnacust доступно'
        return 0
    fi
    prepare_helpers_install
    local target=$1
    local -a options=()
    [[ ! -f $WORK/container.before.json ]] || options+=(--inspect "$WORK/container.before.json")
    python3 -B "$INSTALLED_HELPER_ROOT/update-agent.py" --root "$ROOT" setup --state "$STATE" --compose "$target" "${options[@]}" >> "$LOG" 2>&1
}
management_menu() {
    local choice
    terminal_section 'Выберите компонент'
    terminal_action 1 'Панель' ''
    terminal_action 2 'Нода' ''
    terminal_action 3 'Страница подписки' ''
    terminal_action 0 'Назад' ''
    choice=$(ask_menu_choice 3) || return $?
    case "$choice" in
        1) COMPONENT=panel;; 2) COMPONENT=node;; 3) COMPONENT=subscription-page;; 0) ACTION=''; return 0;;
    esac
    component_menu
}
component_title() {
    case "$COMPONENT" in panel) printf 'Панель';; node) printf 'Нода';; subscription-page) printf 'Страница подписки';; esac
}
component_menu() {
    local choice maximum=7
    terminal_section "Управление · $(component_title)"
    terminal_action 1 'Состояние' status
    terminal_action 2 'Адреса и файлы настроек' show-config
    terminal_action 3 'Журнал приложения' logs
    terminal_action 4 'Запустить' start
    terminal_action 5 'Остановить' stop
    terminal_action 6 'Перезапустить' restart
    terminal_action 7 'Сменить домен и сертификат' change-domain
    if [[ $COMPONENT == panel ]]; then
        terminal_action 8 'Перечитать сертификат' renew-panel-certificate
        maximum=8
    elif [[ $COMPONENT == node ]]; then
        terminal_action 8 'Перечитать сертификат' renew-node-certificate
        terminal_action 9 'Выбрать другой случайный сайт' configure-node-site
        maximum=9
    elif [[ $COMPONENT == subscription-page ]]; then
        terminal_action 8 'Удалить страницу; сохранить настройки и данные' uninstall-subscription-page
        terminal_action 9 'Сменить панель и API-токен' configure-subscription-page
        maximum=9
    fi
    terminal_action 0 'Назад' ''
    choice=$(ask_menu_choice "$maximum") || return $?
    case "$choice" in
        1) ACTION=status;; 2) ACTION=show-config;; 3) ACTION=logs;; 4) ACTION=start;;
        5) ACTION=stop;; 6) ACTION=restart;; 7) ACTION=change-domain;;
        8) if [[ $COMPONENT == subscription-page ]]; then ACTION=uninstall-subscription-page; else ACTION=renew-$COMPONENT-certificate; fi;;
        9) if [[ $COMPONENT == node ]]; then ACTION=configure-node-site; else ACTION=configure-subscription-page; fi;; 0) ACTION='';;
    esac
}
service_menu() {
    local selected_component
    terminal_section 'Компонент для обслуживания'
    terminal_action 1 'Панель' ''; terminal_action 2 'Нода' ''; terminal_action 3 'Страница подписки' ''; terminal_action 0 'Назад' ''
    selected_component=$(ask_menu_choice 3) || return $?
    case "$selected_component" in
        1) COMPONENT=panel;; 2) COMPONENT=node;; 3) COMPONENT=subscription-page; component_menu; return;; 0) ACTION=''; return 0;;
    esac
    local panel_available=false node_available=false current_available=false
    local panel_note='Панель не установлена' node_note='Нода не установлена' current_note='Компонент не найден'
    if component_installed panel; then panel_available=true; panel_note=''; fi
    if component_installed node; then node_available=true; node_note=''; fi
    case "$COMPONENT" in
        panel) current_available=$panel_available; current_note=$panel_note;;
        node) current_available=$node_available; current_note=$node_note;;
    esac
    terminal_section "Обслуживание · $(component_title)"
    terminal_action 1 'Проверить состояние' status "$current_note" "$current_available"
    terminal_action 2 'Журнал приложения' logs "$current_note" "$current_available"
    terminal_action 3 'Запустить' start "$current_note" "$current_available"
    terminal_action 4 'Остановить' stop "$current_note" "$current_available"
    terminal_action 5 'Перезапустить' restart "$current_note" "$current_available"
    terminal_action 6 'Создать копию панели' backup-panel "$panel_note" "$panel_available"
    terminal_action 7 'Восстановить из копии' restore-panel "$panel_note" "$panel_available"
    terminal_action 8 'Сертификат ноды' renew-node-certificate "$node_note" "$node_available"
    terminal_action 9 'Проверить панель' check-panel "$panel_note" "$panel_available"
    terminal_action 10 'Сертификат панели' renew-panel-certificate "$panel_note" "$panel_available"
    terminal_action 0 'Назад' ''
    terminal_rule
    local choice
    choice=$(ask_menu_choice 10) || return $?
    case "$choice" in 1) ACTION=status;;2) ACTION=logs;;3) ACTION=start;;4) ACTION=stop;;5) ACTION=restart;;6) ACTION=backup-panel;;7) ACTION=restore-panel;;8) ACTION=renew-node-certificate; COMPONENT=node;;9) ACTION=check-panel; COMPONENT=panel;;10) ACTION=renew-panel-certificate; COMPONENT=panel;;0) ACTION='';;esac
}
select_managed_page() {
    [[ -z $PAGE_ID ]] || return 0
    local count choice
    python3 -I "$HELPER_ROOT/subscription_pages.py" list --root "$ROOT" > "$WORK/managed-pages.json"
    count=$(python3 - "$WORK/managed-pages.json" <<'PY'
import json,sys
print(len(json.load(open(sys.argv[1]))))
PY
    )
    ((count > 0)) || die 'Зарегистрированных страниц подписки нет'
    python3 - "$WORK/managed-pages.json" <<'PY'
import json,sys
states={'running':'работает','healthy':'работает, исправна','exited':'остановлена','created':'создана, не запущена','missing':'контейнер отсутствует, сохранены только настройки','unavailable':'состояние Docker недоступно','unhealthy':'неисправна','restarting':'перезапускается','starting':'запускается','dead':'аварийно остановлена','paused':'приостановлена'}
for number,item in enumerate(json.load(open(sys.argv[1])),1):
 print(f"  {number:2}  {item['name']} · {item['domain']} · {states.get(item['status'],item['status'])}")
print('   0  Назад')
PY
    choice=$(ask_menu_choice "$count") || return $?
    [[ $choice != 0 ]] || return 1
    PAGE_ID=$(python3 - "$WORK/managed-pages.json" "$choice" <<'PY'
import json,sys
print(json.load(open(sys.argv[1]))[int(sys.argv[2])-1]['id'])
PY
    )
}
domain_plan_value() {
    python3 - "$DOMAIN_PLAN" "$1" <<'PY'
import json,sys
value=json.load(open(sys.argv[1])).get(sys.argv[2],'')
print(value if isinstance(value,str) else json.dumps(value))
PY
}
manage_component_action() {
    local requested_component=${COMPONENT:-panel} requested_domain=${DOMAIN:-${NODE_DOMAIN:-}} method
    local -a options=()
    [[ $requested_component != subscription-page ]] || select_managed_page || return $?
    [[ -z $PAGE_ID ]] || options=(--page-id "$PAGE_ID")
    if [[ $ACTION == show-config ]]; then
        python3 -I "$HELPER_ROOT/management.py" info --root "$ROOT" --component "$requested_component" "${options[@]}"
        return
    fi
    if ! $NODE_MIGRATION_TLS; then
        requested_domain=$(ask_confirmed_domain 'Новый домен (без https:// и пути)' "$requested_domain") || return $?
        confirm "Сменить домен $requested_component на $requested_domain"
    elif [[ -n $TLS_METHOD ]]; then options+=(--tls-method "$TLS_METHOD"); fi
    if [[ $requested_component == node && -z $PANEL_IP ]] && ! $NODE_MIGRATION_TLS; then
        PANEL_IP=$(python3 -I "$HELPER_ROOT/node_firewall.py" owned-panel --owner-root "$ROOT") || return $?
    fi
    if [[ $requested_component == node && -z $PANEL_IP ]]; then options+=(--no-firewall); fi
    if [[ $requested_component == node && -n $NODE_SITE_MODE ]]; then
        options+=(--site-mode "$NODE_SITE_MODE" --site-port "${NODE_SITE_PORT:-443}" --inbound-port "${NODE_INBOUND_PORT:-8443}")
    fi
    DOMAIN_PLAN=$(python3 -I "$HELPER_ROOT/management.py" prepare --root "$ROOT" --component "$requested_component" --domain "$requested_domain" "${options[@]}") || return $?
    info "Копия настроек: ${DOMAIN_PLAN%/plan.json}"
    method=$(domain_plan_value method) || return $?
    [[ -z $TLS_METHOD || $TLS_METHOD == "$method" ]] || die 'При смене домена сохраняется способ TLS. Для другого способа сначала настройте сертификат отдельно.'
    TLS_METHOD=$method
    PROJECT=$(domain_plan_value project) || return $?; DEPLOY=$(domain_plan_value directory) || return $?
    COMPONENT=$(domain_plan_value tlsComponent) || return $?; DOMAIN=$(domain_plan_value certificateDomain) || return $?
    PROXY=caddy; NODE_DOMAIN=''; [[ $COMPONENT != node ]] || NODE_DOMAIN=$DOMAIN
    STATE="$WORK/domain-state.json"; domain_plan_value tlsState > "$STATE" || return $?
    SUBSCRIPTION_URLS=$(domain_plan_value certificateSubscriptions) || return $?
    SUBSCRIPTION_PAGE=false; [[ -z $SUBSCRIPTION_URLS ]] || SUBSCRIPTION_PAGE=true
    if [[ $TLS_METHOD == auto || $TLS_METHOD == http ]]; then check_dns "$requested_domain" || return 1; fi
    if [[ $TLS_METHOD == existing ]]; then
        [[ -n $CERT_FILE ]] || CERT_FILE=$(ask_required 'Сертификат для нового домена: путь к fullchain.pem') || return $?
        [[ -n $KEY_FILE ]] || KEY_FILE=$(ask_required 'Приватный ключ: путь к privkey.pem') || return $?
    elif [[ $TLS_METHOD != auto ]]; then
        if [[ -z $EMAIL ]]; then
            while true; do
                EMAIL=$(ask_required "Email для Let's Encrypt") || return $?
                [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] && break
                printf '  Некорректный email, повторите ввод.\n' >&2
            done
        fi
        [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die 'Некорректный email'
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            DNS_CREDENTIALS=${DNS_CREDENTIALS:-$ROOT/acme/$PROJECT/dns.ini}
            [[ -f $DNS_CREDENTIALS ]] || DNS_CREDENTIALS=$(ask_required 'Путь к INI DNS-провайдера (права 600)') || return $?
        fi
        if [[ $TLS_METHOD == http ]]; then
            python3 -I "$HELPER_ROOT/management.py" stop-proxy --root "$ROOT" --plan "$DOMAIN_PLAN" || return $?
        fi
        obtain_certificate || return $?
    fi
    local -a certificate=()
    [[ $TLS_METHOD == auto ]] || certificate=(--certificate "$CERT_FILE" --key "$KEY_FILE")
    info 'Применяем адрес и проверяем готовность приложений.'
    python3 -I "$HELPER_ROOT/management.py" apply --root "$ROOT" --plan "$DOMAIN_PLAN" "${certificate[@]}" || return $?
    if [[ $TLS_METHOD != auto ]]; then
        STATE="$ROOT/registry/$COMPONENT.json"
        schedule_certificate_renewal || return $?
    fi
    info 'Проверяем новый HTTPS-адрес (до 2 минут для работающего Caddy).'
    python3 -I "$HELPER_ROOT/management.py" complete --root "$ROOT" --plan "$DOMAIN_PLAN" || return $?
    info "Новый домен: https://$requested_domain"
    [[ $requested_component != node ]] || info 'Обновите адрес и SNI этой ноды в хостах панели; существующие ссылки клиента сами домен не меняют.'
    DOMAIN_PLAN=''
}
node_migration_wizard() {
    local previous choice
    [[ $ACTION == migrate-remnawave-node ]] || return 0
    PORT=$(get apiPort)
    info "Сохраняем ключ панели, порт API $PORT, конфигурацию Xray и данные ноды."
    previous=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("nodeDomain", ""))' "$STATE")
    if [[ -n $previous && -z $NODE_DOMAIN$TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_MODE$NODE_SITE_PORT$NODE_INBOUND_PORT ]]; then
        if [[ ! -t 0 ]] || $YES; then return 0; fi
        choice=$(ask_yes_no "TLS/XHTTP уже настроен для $previous. Изменить настройки?") || return $?
        [[ $choice == yes ]] || return 0
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$previous") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    elif [[ -n $NODE_DOMAIN ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$NODE_DOMAIN") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    elif [[ -n $previous ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$previous") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    fi
    certificate_wizard || return $?
    if [[ -n $NODE_DOMAIN ]]; then
        NODE_MIGRATION_TLS=true
        certificate_preflight || return $?
        dns_preflight || return $?
    fi
}
node_migration_finish() {
    [[ $ACTION == migrate-remnawave-node ]] || return 0
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        local renewal_project
        renewal_project=$(get project) || return $?
        if [[ -n $renewal_project ]]; then
            python3 -I "$HELPER_ROOT/node_firewall.py" detach-renewal --owner-root "$ROOT" --project "$renewal_project" || return $?
        fi
    fi
    if $NODE_MIGRATION_TLS; then
        local ACTION=change-domain DOMAIN=$NODE_DOMAIN
        info 'Нода перенесена. Настраиваем сайт и TLS/XHTTP с сохранением её данных.'
        if ! manage_component_action; then
            printf 'Перенос ноды завершён, но настройка TLS/XHTTP не завершена. Нода и исходные данные сохранены; подробности в журнале.\n' >&2
            return 1
        fi
        STATE="$ROOT/registry/node.json"; load_state
    fi
    node_acl
}
configure_node_site() {
    COMPONENT=node
    installed_helper; lock_operation
    STATE="$ROOT/registry/node.json"
    [[ -f $STATE && ! -L $STATE ]] || die 'Нода не зарегистрирована'
    load_state; assert_not_uninstalled
    if retired_installation node; then die 'Нода удалена. Сначала установите её заново; файлы сайта не изменены.'; fi
    local domain id status running=false
    domain=$(get nodeDomain)
    [[ -n $domain && " ${EXTRAS[*]} " == *' node-nginx '* ]] || die 'Сначала настройте домен и сайт selfsteal для ноды'
    confirm 'Заменить сайт случайным вариантом? Текущие файлы сохранятся в резервной копии'
    if ! id=$(compose ps --all --quiet node-nginx); then die 'Не удалось проверить состояние сайта. Файлы не изменены.'; fi
    if [[ -n $id ]]; then
        if ! status=$(docker inspect --format '{{.State.Running}}' "$id"); then die 'Не удалось проверить контейнер сайта. Файлы не изменены.'; fi
        case "$status" in true) running=true;; false) ;; *) die 'Неизвестное состояние контейнера сайта. Файлы не изменены.';; esac
    fi
    python3 -I "$HELPER_ROOT/node_site.py" --directory "$DEPLOY" --domain "$domain" --template random --replace --backup-root "$ROOT/backups/node-sites" > "$WORK/node-site-result.json"
    if $running; then
        if ! compose up -d --no-deps --no-build --pull never --force-recreate node-nginx || ! compose exec -T node-nginx nginx -t; then
            local -a rollback=()
            mapfile -t rollback < <(python3 - "$WORK/node-site-result.json" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
if result.get('backup') and result.get('generation'):
    print(result['backup'])
    print(result['generation'])
PY
            )
            if ((${#rollback[@]} == 2)) && python3 -I "$HELPER_ROOT/node_site.py" --directory "$DEPLOY" --restore "${rollback[0]}" --expected-generation "${rollback[1]}" --backup-root "$ROOT/backups/node-sites" > "$WORK/node-site-rollback.json"; then
                if compose up -d --no-deps --no-build --pull never --force-recreate node-nginx && compose exec -T node-nginx nginx -t; then
                    info 'Новый сайт не запущен; предыдущий сайт восстановлен.'
                else info 'Предыдущие файлы восстановлены. Nginx не запущен; проверьте Docker и журнал.'; fi
            else info 'Не удалось перезапустить сайт. Проверьте журнал и сохранённую резервную копию.'; fi
            return 1
        fi
    fi
    python3 - "$WORK/node-site-result.json" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
print('  Сайт обновлён. Файлы: '+result['directory'])
if result.get('backup'): print('  Предыдущий сайт: '+result['backup'])
PY
}
main() {
    local result
    parse_args "$@" || { result=$?; [[ $result == 10 ]] && return 0; return "$result"; }
    if [[ -z $ACTION ]]; then
        interactive_menu "$@"
        return
    fi
    case "$ACTION" in manage-panel) COMPONENT=panel; component_menu;; manage-node) COMPONENT=node; component_menu;; esac
    [[ -n $ACTION ]] || return 0
    run_action
}
interactive_menu() {
    local choice
    local -a selection=()
    WORK=$(mktemp -d -t remnacust-menu.XXXXXXXX)
    touch "$WORK/.installer-owned"; trap cleanup EXIT
    while true; do
        ACTION=''; COMPONENT=''
        show_menu
        choice=$(ask_menu_choice 17) || return $?
        case "$choice" in
            1) ACTION=install-panel;;
            2) ACTION=install-node;;
            3) ACTION=install-subscription-page;;
            4) ACTION=upgrade-panel;;
            5) ACTION=upgrade-node;;
            6) ACTION=upgrade-subscription-page;;
            7) ACTION=migrate-remnawave-panel;;
            8) ACTION=migrate-remnawave-node;;
            9) ACTION=migrate-marzban-panel;;
            10) ACTION=migrate-remnawave-subscription-page;;
            11) ACTION=--check-release;;
            12) ACTION=status;;
            13) management_menu || return $?;;
            14) service_menu || return $?;;
            15) ACTION=uninstall-panel;;
            16) ACTION=uninstall-node;;
            17) ACTION=uninstall-subscription-page;;
            0) return 0;;
        esac
        [[ -n $ACTION ]] || { discard_pending_input; continue; }
        selection=("$ACTION")
        [[ -z $COMPONENT ]] || selection+=(--component "$COMPONENT")
        # A separate shell preserves errexit and confines exit/traps/locks to one action.
        if REMNACUST_MENU_COMPLETION_FD=3 bash "${BASH_SOURCE[0]}" "${selection[@]}" "$@" 3> "$WORK/menu-completed"; then
            [[ ! -s $WORK/menu-completed ]] || return 0
            discard_pending_input
            info 'Возврат в меню'
        else
            discard_pending_input
            info 'Действие не завершено. Исправьте указанную причину и повторите его в меню.'
        fi
    done
}
cleanup_backups_action() {
    installed_helper; lock_operation
    local -a cleanup_options=()
    [[ -z $COMPONENT ]] || cleanup_options=(--component "$COMPONENT")
    python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups "${cleanup_options[@]}"
}
run_action() {
    local result
    WORK=$(mktemp -d -t remnacust-installer.XXXXXXXX); touch "$WORK/.installer-owned"; trap cleanup EXIT
    start_operation_log
    if [[ $ACTION == --check-release ]]; then
        for result in curl python3 tar; do command -v "$result" >/dev/null || die "Нужен $result"; done
        [[ -n $VERSION ]] || VERSION=latest
        installed_helper
        TAG=$(resolve_release); fetch_source
        if [[ -n ${REMNACUST_RELEASE_INFO_FILE:-} ]]; then
            python3 - "$WORK/source" "$TAG" "$REMNACUST_RELEASE_INFO_FILE" "$HELPER_ROOT" "$HELPER_ENTRY" <<'PY'
import json,sys,os,subprocess
from pathlib import Path
source=Path(sys.argv[1]);sys.path.insert(0,sys.argv[4])
import helper_bundle
lock=json.loads((source/'component-sources.json').read_text())
entry=os.environ.get('REMNACUST_RELEASE_ENTRY_FILE')
if entry:
    own=Path(sys.argv[5]).read_bytes();raw=helper_bundle.read(Path(sys.argv[4])/helper_bundle.CONTRACT,32768)
    files=helper_bundle.read_files(Path(sys.argv[4]),raw)
    if helper_bundle.version_key(sys.argv[2].removeprefix('v'))>helper_bundle.version_key(helper_bundle.manifest(raw)['version']):
        own,raw,files=helper_bundle.source_bundle(source)
    script=helper_bundle.render(own,raw,files)
    subprocess.run(['bash','-n'],input=script,check=True)
    Path(entry).write_bytes(script);Path(entry).chmod(0o600)
Path(sys.argv[3]).write_text(json.dumps({'installerVersion':sys.argv[2].removeprefix('v'),'panelVersion':lock['panel']['version']}))
PY
        fi
        info "Выпуск $TAG проверен"; return 0
    fi
    case "$ACTION" in configure-node-site) COMPONENT=node;; *subscription-page) COMPONENT=subscription-page;; *panel|renew-panel-certificate) COMPONENT=panel;; *node|renew-node-certificate) COMPONENT=node;; esac
    case "$ACTION" in
        *subscription-page) ;;
        upgrade-*)
            if ! component_installed "$COMPONENT" && [[ -z $CONTAINER ]]; then
                die "$COMPONENT не установлен. Сначала install-$COMPONENT; для существующего Remnawave используйте migrate-remnawave-$COMPONENT с --directory или --container."
            fi;;
        install-*) assert_fresh_target;;
    esac
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Нужен root на Linux'
    update_system_packages || return $?
    case "$ACTION" in
        change-domain|show-config) installed_helper; lock_operation; manage_component_action;;
        configure-node-site) configure_node_site;;
        status|logs|start|stop|restart)
            if [[ $COMPONENT == subscription-page ]]; then
                PAGE_OPERATION=$ACTION; ACTION=manage-subscription-page; subscription_page_action
            else service_action; fi;;
        normalize-layout) installed_helper; lock_operation; python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --component "${COMPONENT:-panel}";;
        cleanup-backups) cleanup_backups_action;;
        install-subscription-page|upgrade-subscription-page|uninstall-subscription-page|manage-subscription-page|configure-subscription-page) subscription_page_action;;
        migrate-remnawave-subscription-page) migrate_subscription_page_action;;
        migrate-marzban-panel) migrate_marzban;;
        install-*|upgrade-*|migrate-*) deploy;;
        *) service_action;;
    esac
}

# Release validation and deployment functions are defined below.

resolve_release() {
    local endpoint
    if [[ $VERSION == latest ]]; then endpoint="latest?remnacust_check=$(python3 -c 'import uuid; print(uuid.uuid4().hex)')"
    else endpoint="tags/v${VERSION#v}"; fi
    download "https://api.github.com/repos/$REPO/releases/$endpoint" "$WORK/release.json" ||
        die "Релиз $VERSION недоступен в GitHub ($REPO). Проверьте публикацию релиза и сеть. Установка не изменена."
    python3 - "$WORK/release.json" "$REPO" "$VERSION" "$WORK/resolved.json" <<'PY'
import json, re, sys
release=json.load(open(sys.argv[1]))
repo, requested=sys.argv[2:4]
tag=release.get('tag_name','')
if not re.fullmatch(r'v\d+\.\d+\.\d+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?',tag):
    raise SystemExit('Неподдерживаемый тег: нужен vMAJOR.MINOR.PATCH')
if release.get('draft') or (requested=='latest' and release.get('prerelease')):
    raise SystemExit('latest должен быть опубликованным стабильным выпуском')
if requested!='latest' and tag!='v'+requested.removeprefix('v'):
    raise SystemExit('Версия ответа GitHub не совпадает с выбранной')
assets={a['name']:a for a in release.get('assets',[]) if a.get('state')=='uploaded'}
runtime=f'remnacust-runtime-{tag}.tar.gz'
name=runtime if runtime in assets else f'remnacust-source-{tag}.tar.gz'
expected=f'https://github.com/{repo}/releases/download/{tag}/'
result={'tag':tag,'archive':name,'kind':'runtime' if name==runtime else 'source'}
for key, asset_name in [('source',name),('checksums','SHA256SUMS')]:
    asset=assets.get(asset_name,{})
    url=asset.get('browser_download_url','')
    if url!=expected+asset_name: raise SystemExit('Отсутствует готовый файл релиза: '+asset_name)
    result[key]=url
    if key=='source': result['digest']=asset.get('digest')
json.dump(result,open(sys.argv[4],'w'))
print(tag)
PY
}
json_value() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$WORK/resolved.json" "$1"; }
fetch_source() {
    local archive
    archive=$(json_value archive)
    download "$(json_value checksums)" "$WORK/SHA256SUMS"
    download "$(json_value source)" "$WORK/$archive"
    python3 - "$WORK" "$archive" "$REPO" "$HELPER_ROOT/images.py" <<'PY'
import hashlib,json,pathlib,re,sys,tarfile
root=pathlib.Path(sys.argv[1]);name=sys.argv[2]
lines=(root/'SHA256SUMS').read_text().splitlines()
matches=[line for line in lines if line.endswith('  '+name)]
if len(matches)!=1 or not re.fullmatch(r'[a-f0-9]{64}  '+re.escape(name),matches[0]):
    raise SystemExit('Нет однозначной SHA-256 суммы исходников')
hasher=hashlib.sha256()
with (root/name).open('rb') as stream:
    for chunk in iter(lambda: stream.read(1024*1024), b''): hasher.update(chunk)
actual=hasher.hexdigest()
if actual!=matches[0].split()[0]: raise SystemExit('SHA-256 исходников не совпадает')
digest=json.load(open(root/'resolved.json')).get('digest')
if digest and digest!='sha256:'+actual: raise SystemExit('SHA-256 не совпадает с метаданными GitHub')
destination=root/'source';destination.mkdir()
with tarfile.open(root/name) as archive:
    members=archive.getmembers()
    if len(members)>50000 or sum(m.size for m in members)>1024**3: raise SystemExit('Архив исходников слишком большой')
    paths=set()
    for m in members:
        p=pathlib.PurePosixPath(m.name)
        if p.is_absolute() or '..' in p.parts or not (m.isdir() or m.isfile()):
            raise SystemExit('Небезопасный путь или тип файла в архиве: '+m.name)
        if p in paths: raise SystemExit('Повторяющийся путь в архиве')
        paths.add(p)
    archive.extractall(destination, members=members, filter='data') if sys.version_info >= (3,12) else archive.extractall(destination,members=members)
kind=json.load(open(root/'resolved.json'))['kind']
required_files=['installer/installer.sh','installer/runtime.py','installer/database.cjs','installer/marzban.py','panel/backend/.env.sample']
required_files+=['installer/images.py','images.json','component-sources.json'] if kind=='runtime' else ['panel/Dockerfile','node/docker/Dockerfile','xray/core/core.go']
for required in required_files:
    if not (destination/required).is_file(): raise SystemExit('Неполный архив: '+required)
version=json.load(open(root/'resolved.json'))['tag'][1:]
if (destination/'VERSION').read_text().strip()!=version:
    raise SystemExit('VERSION не совпадает с тегом')
lock_path=destination/'component-sources.json'
lock=json.loads(lock_path.read_text()) if lock_path.is_file() else {}
if lock_path.is_file() and (not isinstance(lock,dict) or set(lock)!={'panel','node','core'}):
    raise SystemExit('Неверный список компонентов выпуска')
versions={}
for kind in ['panel','node','core']:
    entry=lock.get(kind,{})
    if not isinstance(entry,dict): raise SystemExit('Неверный компонент: '+kind)
    expected=entry.get('version',version)
    version_pattern=r'\d+\.\d+\.\d+'+(r'(?:\.\d+)?' if kind=='panel' else '')+r'(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?'
    if not isinstance(expected,str) or not re.fullmatch(version_pattern,expected):
        raise SystemExit('Неверная версия компонента: '+kind)
    versions[kind]=expected
if json.load(open(root/'resolved.json'))['kind']=='runtime':
    import subprocess
    subprocess.run([sys.executable,sys.argv[4],'validate','--root',str(destination),
        '--tag','v'+version,'--assets',str(root/'release.json'),'--repository',sys.argv[3]],check=True)
    (root/'source.sha256').write_text(actual+'\n')
    raise SystemExit(0)
for package in ['panel/frontend','panel/backend','node','subscription-page/frontend','subscription-page/backend']:
    actual_version=json.load(open(destination/package/'package.json'))['version']
    expected=versions['node' if package=='node' else 'panel']
    if actual_version!=expected:
        raise SystemExit('Версия исходников не совпадает с закреплённым компонентом: '+package)
core=(destination/'xray/core/core.go').read_text()
numbers=[re.search(rf'Version_{axis}\s+byte\s*=\s*(\d+)',core) for axis in 'xyz']
if not all(numbers) or '.'.join(m.group(1) for m in numbers)!=versions['core'].split('-')[0]:
    raise SystemExit('Версия Xray не совпадает с закреплённым компонентом')
(root/'source.sha256').write_text(actual+'\n')
PY
}

choose_version() {
    if [[ -z $VERSION ]]; then
        if [[ -t 0 ]] && ! $YES; then VERSION=$(ask 'Версия установки' latest); else VERSION=latest; fi
    fi
    valid_version "$VERSION" || die 'Версия: latest или SemVer'
}
release_source() {
    choose_version
    installed_helper
    if [[ $ACTION == install-panel ]]; then DOMAIN=$(ask_confirmed_domain 'Домен панели' "$DOMAIN") || return $?; fi
    if [[ $ACTION == install-node && -n $NODE_DOMAIN && $NODE_DOMAIN_CONFIRMED != "$NODE_DOMAIN" ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$NODE_DOMAIN") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    fi
    if [[ $ACTION == install-node && -z ${REMNACUST_NODE_SECRET:-} ]]; then
        ask_node_secret || return 1
    fi
    installed_helper
    prepare_helpers_install
    TAG=$(resolve_release)
    step "Проверка выпуска $TAG" fetch_source
    SOURCE="$WORK/source"
    bash -n "$SOURCE/installer/installer.sh"
    [[ -f $SOURCE/images.json ]] || die 'В этом старом выпуске нет готовых Docker-образов. Выберите latest; сборка на сервере отключена.'
    python3 "$HELPER_ROOT/images.py" select --root "$SOURCE" --tag "$TAG" --assets "$WORK/release.json" \
        --repository "$REPO" --component "$COMPONENT" --architecture "$(dpkg --print-architecture)" > "$WORK/image.json"
    IMAGE=$(image_field image)
    COMPONENT_VERSION=$(image_field version)
}
installed_helper() {
    [[ -z $HELPER_ROOT ]] || return 0
    HELPER_ROOT=$(python3 -I - "$ENTRY_SCRIPT_PATH" "$WORK" "$HELPER_BUNDLE_SHA256" <<'PY'
import base64,gzip,hashlib,io,json,pathlib,re,sys,tarfile
entry=pathlib.Path(sys.argv[1]).resolve();body=entry.read_bytes().replace(b'\r\n',b'\n');work=pathlib.Path(sys.argv[2]);expected=sys.argv[3]
destination=work/('helpers-'+expected);contract='helper-contract.json';footer=b'\n# REMNACUST_HELPERS_V1\n';cache=pathlib.Path('/usr/local/lib/remnacust-installer/helpers')
def read(path,limit):
    if path.is_symlink() or not path.is_file():raise ValueError('not a regular helper')
    with path.open('rb') as stream:data=stream.read(limit+1)
    if len(data)>limit:raise ValueError('helper too large')
    return data.replace(b'\r\n',b'\n')
def module(raw,code):
    if hashlib.sha256(raw).hexdigest()!=expected:raise ValueError('helper manifest mismatch')
    item=json.loads(raw)['files']['helper_bundle.py']
    if len(code)!=item['bytes'] or hashlib.sha256(code).hexdigest()!=item['sha256']:raise ValueError('helper verifier mismatch')
    namespace={'__name__':'verified_helper_bundle','__file__':'<verified helper_bundle.py>'}
    exec(compile(code,namespace['__file__'],'exec'),namespace)
    return namespace
def finish(raw,files,verified):
    verified['snapshot'](body,raw,files,destination)
    saved=work/('helper-entry-'+expected+'.sh');saved.write_bytes(body);saved.chmod(0o600)
    print(destination);raise SystemExit(0)
hints=re.findall(rb'(?m)^# CACHE ([a-f0-9]{64}(?:-[a-f0-9]{32})?)$',body)
locations=[entry.parent]+([cache/hints[0].decode()] if len(hints)==1 else [])+[cache/expected]
for location in locations:
    try:
        raw=read(location/contract,32768);verified=module(raw,read(location/'helper_bundle.py',2*1024*1024))
        finish(raw,verified['read_files'](location,raw,source=location==entry.parent and location.name=='installer'),verified)
    except (OSError,ValueError,KeyError,TypeError):pass
try:
    tail=body.split(footer)[1]
    encoded=b''.join(line[7:] for line in tail.splitlines() if line.startswith(b'# DATA '))
    if not encoded or len(encoded)>6*1024*1024:raise ValueError('invalid helper payload')
    with gzip.GzipFile(fileobj=io.BytesIO(base64.b64decode(encoded,validate=True))) as stream:data=stream.read(16*1024*1024+1)
    if len(data)>16*1024*1024:raise ValueError('helper payload too large')
    files={}
    with tarfile.open(fileobj=io.BytesIO(data),mode='r:') as archive:
        members=archive.getmembers()
        if len(members)>33:raise ValueError('too many helpers')
        for member in members:
            if not member.isfile() or member.size>2*1024*1024 or '/' in member.name or '\\' in member.name or member.name in files:raise ValueError('unsafe helper payload')
            files[member.name]=archive.extractfile(member).read()
    raw=files.pop(contract);verified=module(raw,files['helper_bundle.py']);finish(raw,files,verified)
except Exception:pass
raise SystemExit('Не найден проверенный комплект помощников этого скрипта. Используйте installer.sh из выпуска или полный каталог исходников; данные не изменены.')
PY
    ) || return $?
    HELPER="$HELPER_ROOT/runtime.py"
    HELPER_ENTRY="$WORK/helper-entry-$HELPER_BUNDLE_SHA256.sh"
}
prepare_helpers_install() {
    installed_helper
    [[ -z $INSTALLED_HELPER_ROOT ]] || return 0
    INSTALLED_HELPER_ROOT=$(python3 -I "$HELPER_ROOT/helper_bundle.py" install --entry "$HELPER_ENTRY" --cohort "$HELPER_ROOT" \
        --cache-root "${1:-/usr/local/lib/remnacust-installer/helpers}" --output "$WORK/installer-entry.sh")
}
lock_operation() {
    command -v flock >/dev/null || die 'Нужен util-linux (flock)'
    mkdir -p "$ROOT/registry"
    exec 9>"$ROOT/.installer.lock"
    flock -n 9 || die 'Другой установщик уже работает'
}
database_environment() {
    python3 - "$WORK/container.before.json" "$WORK/database.env" <<'PY'
import json,pathlib,sys
c=json.load(open(sys.argv[1]))[0];e=dict(x.split('=',1) for x in c['Config']['Env'] if '=' in x)
values={k:e[k] for k in ['DATABASE_URL','APP_SECRET'] if k in e}
if any('\n' in v or '\r' in v for v in values.values()):raise SystemExit('Unsupported database environment')
pathlib.Path(sys.argv[2]).write_text(''.join(k+'='+v+'\n' for k,v in values.items()))
PY
    python3 - "$WORK/container.before.json" "$WORK/database-networks.txt" <<'PY'
import json,pathlib,sys
c=json.load(open(sys.argv[1]))[0]
networks=c.get('NetworkSettings',{}).get('Networks') or {}
pathlib.Path(sys.argv[2]).write_text(''.join(name+'\n' for name in networks))
PY
    local network
    local -a ids=()
    : > "$WORK/database-peer-ids.txt"
    while IFS= read -r network; do
        docker ps --quiet --filter "network=$network" >> "$WORK/database-peer-ids.txt"
    done < "$WORK/database-networks.txt"
    mapfile -t ids < <(sort -u "$WORK/database-peer-ids.txt")
    if ((${#ids[@]})); then
        docker inspect "${ids[@]}" | python3 -c '
import json,sys
peers=json.load(sys.stdin)
json.dump([{"Id":c.get("Id"),"Name":c.get("Name"),
           "State":{"Running":c.get("State",{}).get("Running")},
           "NetworkSettings":{"Networks":c.get("NetworkSettings",{}).get("Networks") or {}}}
          for c in peers],sys.stdout)
' > "$WORK/network-containers.json"
    else printf '[]\n' > "$WORK/network-containers.json"; fi
    helper database-network --inspect "$WORK/container.before.json" --roles "$WORK/network-containers.json" \
        --network "${REMNACUST_DATABASE_NETWORK:-}" --target "$WORK/database.network"
}
database_run() {
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --entrypoint node "$IMAGE" - "$@" < "$(dirname "$HELPER")/database.cjs"
}
verify_database() {
    # The verified helper script and the snapshot use separate input channels.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --mount "type=bind,src=$(dirname "$HELPER")/database.cjs,dst=/tmp/verify.cjs,readonly" \
        --entrypoint node "$IMAGE" /tmp/verify.cjs verify < "$BACKUP/fingerprints.json"
}
check_writers() {
    local -a ids=(); mapfile -t ids < <(docker ps --quiet)
    ((${#ids[@]})) || return 0
    docker inspect "${ids[@]}" > "$WORK/running-containers.json"
    python3 - "$WORK/running-containers.json" "$WORK/container.before.json" "$PROJECT" <<'PY'
import json,sys
env=lambda c:dict(s.split('=',1) for s in c['Config'].get('Env',[]) if '=' in s)
database=env(json.load(open(sys.argv[2]))[0]).get('DATABASE_URL')
for c in json.load(open(sys.argv[1])):
 if database and env(c).get('DATABASE_URL')==database and (c['Config'].get('Labels') or {}).get('com.docker.compose.project')!=sys.argv[3]:
  raise SystemExit('Found an external application using this database; stop it before migration')
PY
}
backup_hashes() {
    helper hash-backup --directory "$BACKUP"
}
validate_node_key() {
    python3 - "$WORK/node-check.env" <<'PY'
import os,pathlib,sys
pathlib.Path(sys.argv[1]).write_text('SECRET_KEY='+os.environ['REMNACUST_NODE_SECRET']+'\n')
PY
    docker run --rm -i --env-file "$WORK/node-check.env" --entrypoint node "$IMAGE" - <<'JS'
const crypto=require('node:crypto');
try {
 const p=JSON.parse(Buffer.from(process.env.SECRET_KEY,'base64').toString());
 const ca=new crypto.X509Certificate(p.caCertPem),cert=new crypto.X509Certificate(p.nodeCertPem);
 const key=crypto.createPrivateKey(p.nodeKeyPem);crypto.createPublicKey(p.jwtPublicKey);
 if (!ca.verify(ca.publicKey)||!cert.verify(ca.publicKey)||!cert.checkPrivateKey(key)||Date.parse(cert.validTo)<Date.now()||Date.parse(cert.validFrom)>Date.now()||Date.parse(ca.validTo)<Date.now())throw Error();
}catch{console.error('Invalid or expired node certificate package');process.exit(1)}
JS
}
backup_password_wizard() {
    local password=${REMNACUST_BACKUP_PASSWORD:-} repeated
    while true; do
        if [[ -z $password && -t 0 ]]; then
            printf '  Защита резервных копий · 16–256 символов без пробелов. Enter — создать пароль автоматически.\n' >&2
            IFS= read -r -s -p 'Пароль резервных копий: ' password || return 1
            printf '\n' >&2
            if [[ -n $password ]]; then
                IFS= read -r -s -p 'Повторите пароль: ' repeated || return 1
                printf '\n' >&2
                if [[ $password != "$repeated" ]]; then
                    printf '  Пароли не совпадают.\n' >&2; password=''; continue
                fi
            fi
        fi
        if [[ -z $password ]]; then password=$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))'); fi
        if REMNACUST_BACKUP_PASSWORD="$password" python3 - "$WORK/backup-password.txt" <<'PY'
import os,re,sys
password=os.environ['REMNACUST_BACKUP_PASSWORD']
if not re.fullmatch(r'[\x21-\x7e]{16,256}',password): raise SystemExit(1)
fd=os.open(sys.argv[1],os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
with os.fdopen(fd,'w') as file: file.write(password)
PY
        then break; fi
        [[ -t 0 && -z ${REMNACUST_BACKUP_PASSWORD:-} ]] || die 'Пароль резервных копий должен содержать 16–256 символов ASCII без пробелов'
        printf '  Нужно 16–256 символов ASCII без пробелов.\n' >&2; password=''
    done
    unset REMNACUST_BACKUP_PASSWORD
}
initialize_panel_backups() {
    local encrypted
    # Fresh Compose has an image only, so run never builds it; refuse any pull here.
    compose run --rm --no-deps --pull never -T --entrypoint node \
        -v "$DEPLOY/backup-password.txt:/run/remnacust-backup-password:ro" "$(get mainService)" - \
        > "$WORK/backup-envelope" <<'JS'
const fs = require('node:fs');
const crypto = require('node:crypto');
const path = require('node:path');
try {
    const password = fs.readFileSync('/run/remnacust-backup-password');
    if (!/^[\x21-\x7e]{16,256}$/.test(password.toString()) || !process.env.APP_SECRET) throw Error();
    const directory = process.env.XERA_BACKUPS_DIR || '/opt/app/backups';
    if (!fs.lstatSync(directory).isDirectory()) throw Error();
    fs.chmodSync(directory, 0o700);
    const salt = crypto.randomBytes(16);
    const derived = crypto.scryptSync(password, salt, 32);
    fs.writeFileSync(path.join(directory, '.backup-key'), Buffer.concat([salt, derived]), {flag: 'wx', mode: 0o600});
    const key = crypto.createHmac('sha256', process.env.APP_SECRET).update('xera-keyring-v1').digest();
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
    const ciphertext = Buffer.concat([cipher.update(password), cipher.final()]);
    process.stdout.write('xera1:' + Buffer.concat([iv, cipher.getAuthTag(), ciphertext]).toString('base64'));
    password.fill(0); derived.fill(0); key.fill(0);
} catch {
    console.error('Не удалось подготовить защиту резервных копий. Проверьте доступ к тому backups.');
    process.exitCode = 1;
}
JS
    encrypted=$(cat "$WORK/backup-envelope")
    [[ $encrypted =~ ^xera1:[A-Za-z0-9+/=]+$ ]] || return 1
    # Override a sample value without putting the password in arguments or the log.
    sed -i '/^XERA_BACKUP_PASSWORD_ENC=/d' "$DEPLOY/.env"
    printf '\nXERA_BACKUP_PASSWORD_ENC=%s\n' "$encrypted" >> "$DEPLOY/.env"
}

panel_net_admin_wizard() {
    [[ $COMPONENT == panel ]] || return 0
    if [[ -t 0 ]] && ! $YES && ! $PANEL_NET_ADMIN_SET; then
        info 'NET_ADMIN разрешает управление сетью внутри контейнера панели.'
        info 'Для сетевых ограничений и закрытия соединений разрешите NET_ADMIN на нодах при их установке.'
        local choice
        choice=$(ask_yes_no 'Добавить NET_ADMIN контейнеру панели?') || return $?
        PANEL_NET_ADMIN=false; [[ $choice != yes ]] || PANEL_NET_ADMIN=true
        PANEL_NET_ADMIN_SET=true
    fi
    if $PANEL_NET_ADMIN && ! python3 "$HELPER" --help | grep -q -- '--panel-net-admin'; then
        die 'Этот выпуск не поддерживает выбор NET_ADMIN панели. Выберите latest.'
    fi
}

node_effective_net_admin() {
    local id=${1:-${CONTAINER:-}}
    if [[ -z ${1:-} && -n ${WORK:-} && -f $WORK/container.before.json ]]; then
        id=$(python3 -c 'import json,sys;v=json.load(open(sys.argv[1]));print((v[0] if isinstance(v,list) else v).get("Id",""))' "$WORK/container.before.json") || return 1
    fi
    [[ -n $id ]] || return 1
    # Read the effective capability of an actual process in this container.
    timeout 10 docker exec "$id" node -e 'const fs=require("node:fs");const m=fs.readFileSync("/proc/self/status","utf8").match(/^CapEff:\s*([a-f0-9]+)/mi);if(!m)process.exit(2);process.stdout.write((BigInt("0x"+m[1])&(1n<<12n))!==0n?"yes":"no")' 2>/dev/null
}
node_net_admin_wizard() {
    [[ $COMPONENT == node ]] || return 0
    local choice enabled=no effective=unknown
    if [[ -n ${1:-} ]]; then
        enabled=$(helper node-capability --source "$1" --state "$STATE")
        effective=$(node_effective_net_admin) || effective=unknown
        if [[ $effective == yes ]]; then
            if [[ $enabled != yes ]]; then
                helper node-capability --source "$1" --state "$STATE" --key enable >/dev/null
            fi
            info 'NET_ADMIN ноды включён; право сохранится после обновления.'
            NODE_NET_ADMIN=true
            return 0
        fi
        if [[ $enabled == yes ]]; then
            info 'NET_ADMIN указан в Compose, но фактическое право контейнера не подтверждено.'
        fi
        NODE_NET_ADMIN=false
    fi
    if $PANEL_NET_ADMIN_SET; then
        NODE_NET_ADMIN=$PANEL_NET_ADMIN
    elif [[ -t 0 ]] && ! $YES; then
        info 'NET_ADMIN нужен для сетевых ограничений и принудительного закрытия соединений. Без него эти возможности ограничены.'
        choice=$(ask_yes_no 'Добавить NET_ADMIN контейнеру ноды?') || return $?
        NODE_NET_ADMIN=false; [[ $choice != yes ]] || NODE_NET_ADMIN=true
    fi
    if [[ -n ${1:-} ]] && $NODE_NET_ADMIN; then
        helper node-capability --source "$1" --state "$STATE" --key enable >/dev/null
        NODE_NET_ADMIN_ADDED=true
    fi
}


subscription_panel_endpoint() {
    local endpoint=${PAGE_PANEL_URL:-} choice
    if [[ -z $endpoint && -f $ROOT/registry/panel.json ]]; then
        endpoint=auto
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no 'Использовать локальную панель для страницы подписки?' y) || return $?
            [[ $choice == yes ]] || endpoint=''
        fi
    fi
    while true; do
        [[ -n $endpoint ]] || endpoint=$(ask_required 'HTTPS адрес панели') || return $?
        if [[ $endpoint == auto ]]; then printf auto; return; fi
        if ! endpoint=$(python3 -I "$HELPER_ROOT/subscription_pages.py" panel-url --root "$ROOT" --panel-url "$endpoint"); then
            [[ -t 0 ]] && ! $YES || return 1
            printf '  Укажите HTTPS адрес панели без пути, пароля и параметров.\n' >&2
            endpoint=''; continue
        fi
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no "Использовать панель $endpoint?" y) || return $?
            if [[ $choice != yes ]]; then endpoint=''; continue; fi
        fi
        printf '%s' "$endpoint"; return
    done
}
subscription_page_token() {
    local endpoint=$1 token_file=$2
    if [[ -n $PAGE_TOKEN_FILE ]]; then
        python3 -I "$HELPER_ROOT/subscription_pages.py" token-file --root "$ROOT" --token-file "$PAGE_TOKEN_FILE" --target "$token_file" || return $?
    elif [[ -n ${REMNACUST_SUBSCRIPTION_TOKEN:-} ]]; then
        printf '%s' "$REMNACUST_SUBSCRIPTION_TOKEN" > "$token_file"
    elif [[ $endpoint == auto ]]; then
        local panel_id
        panel_id=$(python3 -I - "$ROOT/registry/panel.json" "$HELPER_ROOT" <<'PY'
import json,sys
sys.path.insert(0,sys.argv[2])
from subscription_pages import inspect
s=json.load(open(sys.argv[1]));c=inspect({**s,'service':s['mainService']})
if not c or not c.get('State',{}).get('Running'):raise SystemExit('Локальная панель не запущена')
print(c['Id'])
PY
        )
        local reuse_env="$WORK/subscription-reuse.env"
        python3 -I "$HELPER_ROOT/subscription_pages.py" reuse-token-env --root "$ROOT" --directory "$DEPLOY" --project "$PROJECT" --token-file "$reuse_env"
        docker exec -i --env-file "$reuse_env" --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$(python3 -c 'import uuid;print(uuid.uuid4())')" "$panel_id" node - < "$HELPER_ROOT/subscription.cjs" > "$token_file"
        rm -f -- "$reuse_env"
    else
        if [[ -t 0 ]]; then
            local token
            while true; do
                read -r -s -p 'API-токен с правами страницы подписки: ' token || return 1
                printf '\n' >&2
                [[ -z $token ]] || break
                info 'Пустой токен: повторите ввод.'
            done
            printf '%s' "$token" > "$token_file"; unset token
        else die 'Нужен REMNACUST_SUBSCRIPTION_TOKEN или локальная панель (--panel-url auto)'; fi
    fi
    chmod 600 "$token_file"
}

migrate_subscription_page_action() {
    installed_helper
    local script="$HELPER_ROOT/subscription_pages.py" count index=1 selected_container needs_connection endpoint token_file result
    local -a selectors=() connection_options=()
    [[ -z $CONTAINER ]] || selectors+=(--container "$CONTAINER")
    [[ -z $DIRECTORY ]] || selectors+=(--directory "$DIRECTORY")
    [[ -z $COMPOSE_FILE$PROJECT ]] || die 'Выберите существующую страницу через --container или --directory; её Compose-проект сохраняется.'
    python3 -I "$script" migration-candidates --root "$ROOT" "${selectors[@]}" > "$WORK/page-migration-candidates.json" || return $?
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$WORK/page-migration-candidates.json")
    if ((count == 0)); then
        [[ -z $CONTAINER$DIRECTORY ]] || die 'Указанный источник не распознан; его контейнеры и файлы не изменены. Проверьте --container/--directory либо выберите install-subscription-page для новой установки.'
        info 'Страница для переноса не найдена. Открываем мастер установки: укажите панель, API-токен, домен и порт. Существующие контейнеры и файлы не перезаписываются.'
        ACTION=install-subscription-page
        subscription_page_action
        return $?
    fi
    lock_operation
    python3 - "$WORK/page-migration-candidates.json" <<'PYMIGRATE'
import json,sys
for number,item in enumerate(json.load(open(sys.argv[1])),1):
    print(f"  {number}. {item['project']}/{item['service']} · {item['directory']}")
PYMIGRATE
    if ((count > 1)); then
        [[ -t 0 ]] || die 'Найдено несколько страниц; укажите точный --container или --directory.'
        while true; do
            index=$(ask_required 'Номер страницы для переноса') || return $?
            if [[ $index =~ ^[0-9]{1,3}$ ]] && ((10#$index >= 1 && 10#$index <= count)); then index=$((10#$index)); break; fi
            printf '  Выберите номер от 1 до %s.\n' "$count" >&2
        done
    fi
    selected_container=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[int(sys.argv[2])-1]["container"])' "$WORK/page-migration-candidates.json" "$index")
    needs_connection=$(python3 -c 'import json,sys;print("yes" if json.load(open(sys.argv[1]))[int(sys.argv[2])-1].get("needsConnection") else "no")' "$WORK/page-migration-candidates.json" "$index")
    prepare_host; choose_version
    confirm "Перенести выбранную страницу подписки на Remnacust ($VERSION); подключение к панели и настройки сохраняются"
    release_source; select_subscription_image
    step 'Готовый образ сайта подписки' prepare_subscription_image
    if [[ $needs_connection == yes || -n $PAGE_PANEL_URL$PAGE_TOKEN_FILE ]]; then
        info 'Укажите подключение страницы к панели; изменения будут применены только после проверки адреса и API-токена.'
        endpoint=$(subscription_panel_endpoint) || return $?
        token_file="$WORK/page-migration-token.txt"
        subscription_page_token "$endpoint" "$token_file" || return $?
        connection_options=(--panel-url "$endpoint" --token-file "$token_file")
    fi
    result=0
    step 'Перенос страницы подписки' python3 -I "$script" migrate --root "$ROOT" --container "$selected_container" --image "$SUBSCRIPTION_IMAGE" --version "$SUBSCRIPTION_IMAGE_VERSION" --release "$TAG" "${connection_options[@]}" || result=$?
    [[ -z ${token_file:-} ]] || rm -f -- "$token_file"
    ((result == 0)) || return "$result"
    install_cli
    info 'Страница перенесена. Домен, API-токен, сети, тома и состояние запуска сохранены. Панель не обновлялась.'
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}

subscription_page_action() {
    local script choice token_file endpoint
    if [[ $ACTION == uninstall-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для удаления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation
        installed_helper
        select_managed_page || return $?
        info 'Удаляется только выбранная страница и её отдельный proxy, если он принадлежит этой странице. Панель, БД, настройки и тома сохраняются.'
        confirm "Удалить страницу подписки $PAGE_ID"
        local archive
        archive=$(python3 -I "$HELPER_ROOT/subscription_pages.py" uninstall --root "$ROOT" --page-id "$PAGE_ID") || return $?
        info "Страница подписки удалена. Настройки сохранены на месте; копия Compose: $archive"
        return
    fi
    if [[ $ACTION == configure-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для настройки нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation; installed_helper
        select_managed_page || return $?
        local info_file="$WORK/page-connection-info.json"
        python3 -I "$HELPER_ROOT/subscription_pages.py" connection-info --root "$ROOT" --page-id "$PAGE_ID" > "$info_file" || return $?
        DEPLOY=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["directory"])' "$info_file")
        PROJECT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["project"])' "$info_file")
        endpoint=$(subscription_panel_endpoint) || return $?
        confirm 'Сменить панель и API-токен страницы подписки; при ошибке сохранить прежнее подключение'
        token_file="$WORK/subscription-token.txt"
        subscription_page_token "$endpoint" "$token_file" || return $?
        python3 -I "$HELPER_ROOT/subscription_pages.py" configure --root "$ROOT" --page-id "$PAGE_ID" --panel-url "$endpoint" --token-file "$token_file" || return $?
        rm -f -- "$token_file"
        info 'Панель и токен страницы обновлены. Прежняя конфигурация сохранена в backups; состояние запуска страницы сохранено.'
        return
    fi
    if [[ $ACTION == manage-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для управления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation
        installed_helper
        script="$HELPER_ROOT/subscription_pages.py"
        [[ -f $script ]] || die 'Обновите установщик: управление страницами недоступно в старом выпуске'
        case "${PAGE_OPERATION:-list}" in list|status|logs|start|stop|restart) ;; *) die 'Действие страницы: list, status, logs, start, stop, restart';; esac
        if [[ ${PAGE_OPERATION:-list} == list ]]; then
            python3 -I "$script" list --root "$ROOT"
            [[ -t 0 ]] || return 0
            select_managed_page || return $?
            COMPONENT=subscription-page
            component_menu || return $?
            [[ -n $ACTION ]] || return 0
            if [[ $ACTION == change-domain || $ACTION == show-config ]]; then manage_component_action; return; fi
            if [[ $ACTION == uninstall-subscription-page || $ACTION == configure-subscription-page ]]; then subscription_page_action; return; fi
            PAGE_OPERATION=$ACTION
        fi
        if [[ -z $PAGE_ID ]]; then
            select_managed_page || return $?
        fi
        case "$PAGE_OPERATION" in status|logs) ;; *) confirm "$PAGE_OPERATION страницы $PAGE_ID";; esac
        python3 -I "$script" "$PAGE_OPERATION" --root "$ROOT" --page-id "$PAGE_ID"
        return
    fi
    if [[ $ACTION == install-subscription-page ]]; then
        installed_helper
        local target_project=${PROJECT:-remnacust-subscription-page} target_directory=${DIRECTORY:-$ROOT/subscription-page} existing
        if [[ -z $DIRECTORY && $target_project != remnacust-subscription-page ]]; then target_directory="$ROOT/subscription-pages/$target_project"; fi
        existing=$(python3 -I "$HELPER_ROOT/subscription_pages.py" existing-target --root "$ROOT" --directory "$target_directory" --project "$target_project") || return $?
        if [[ $existing != null ]]; then
            PAGE_ID=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["id"])' "$existing")
            python3 -c 'import json,sys;v=json.loads(sys.argv[1]);print("  Страница уже установлена: "+v["name"]+" · "+v["domain"])' "$existing"
            [[ -t 0 ]] || die "Повторная установка не нужна. Используйте upgrade-subscription-page --page-id $PAGE_ID или manage-subscription-page --page-id $PAGE_ID."
            info 'Открываем управление существующей страницей; новая копия и новый токен не создаются.'
            ACTION=manage-subscription-page; PAGE_OPERATION=list
            subscription_page_action
            return
        fi
    fi
    prepare_host; lock_operation
    choose_version
    confirm "Выполнить $ACTION ($VERSION)"
    release_source
    script="$HELPER_ROOT/subscription_pages.py"
    select_subscription_image
    step 'Готовый образ сайта подписки' prepare_subscription_image
    if [[ $ACTION == install-subscription-page && -z $PROJECT && -z $DIRECTORY ]]; then
        local owner
        owner=$(python3 -I "$script" reuse-port --root "$ROOT" --port "${PORT:-$SUBSCRIPTION_PORT}") || return $?
        if [[ $owner != null ]]; then
            PAGE_ID=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["id"])' "$owner")
            if [[ -n $DOMAIN ]]; then
                local current_domain
                current_domain=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["domain"])' "$owner")
                [[ $DOMAIN == "$current_domain" ]] || die 'На этом порту уже работает ваша страница. Сначала обновите её без --domain; смена адреса доступна в управлении страницей.'
            fi
            info "Порт ${PORT:-$SUBSCRIPTION_PORT} занят нашей страницей: обновляем её на месте. Пересоздаётся только контейнер страницы; токен, настройки и остальные сервисы сохраняются."
            ACTION=upgrade-subscription-page
        fi
    fi
    if [[ $ACTION == upgrade-subscription-page ]]; then
        if [[ -z $PAGE_ID ]]; then
            python3 -I "$script" list --root "$ROOT"
            PAGE_ID=$(ask_required 'ID страницы для обновления') || return $?
        fi
        python3 -I "$script" upgrade --root "$ROOT" --page-id "$PAGE_ID" --image "$SUBSCRIPTION_IMAGE" --version "$SUBSCRIPTION_IMAGE_VERSION" --release "$TAG"
        python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups --component subscription-page
        info "Страница подписки обновлена до $SUBSCRIPTION_IMAGE_VERSION; состояние запуска сохранено."
        if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
        return
    fi
    endpoint=$(subscription_panel_endpoint) || return $?
    DOMAIN=$(ask_confirmed_domain 'Домен страницы подписки' "$DOMAIN") || return $?
    PROJECT=${PROJECT:-remnacust-subscription-page}
    DEPLOY=${DIRECTORY:-$ROOT/subscription-page}
    if [[ -z $DIRECTORY && $PROJECT != remnacust-subscription-page ]]; then DEPLOY="$ROOT/subscription-pages/$PROJECT"; fi
    PORT=$(choose_subscription_port "${PORT:-$SUBSCRIPTION_PORT}") || return $?
    if ! $PROXY_SET; then
        PROXY=existing
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no 'Установить отдельный Caddy для HTTPS? Только если порты 80/443 свободны') || return $?
            [[ $choice != yes ]] || PROXY=caddy
        fi
    fi
    if [[ $PROXY == caddy ]]; then port_free 80; port_free 443; docker pull caddy:2.11.9-alpine; fi
    token_file="$WORK/subscription-token.txt"
    subscription_page_token "$endpoint" "$token_file" || return $?
    chmod 600 "$token_file"
    PAGE_ID=$(python3 -I "$script" install --root "$ROOT" --directory "$DEPLOY" --project "$PROJECT" --panel-url "$endpoint" --token-file "$token_file" --port "$PORT" --image "$SUBSCRIPTION_IMAGE" --domain "$DOMAIN" --proxy "$PROXY")
    rm -f -- "$token_file"
    install_cli
    info "Страница установлена. ID: $PAGE_ID. Каталог: $DEPLOY"
    info "Версия страницы подписки: $SUBSCRIPTION_IMAGE_VERSION. Установка страницы не обновляет панель."
    [[ $PROXY != existing ]] || info "Направьте HTTPS домена $DOMAIN на 127.0.0.1:$PORT в вашем reverse proxy."
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}

subscription_wizard() {
    local normalized preset=false choice operation=subscription-urls
    [[ -z $SUBSCRIPTION_URLS && $SUBSCRIPTION_SET == false ]] || preset=true
    if ! python3 "$HELPER" --help | grep -q -- '--subscription-urls'; then
        if $preset || $SUBSCRIPTION_PAGE; then die 'Этот выпуск не поддерживает адреса сайта подписки. Выберите latest.'; fi
        return 0
    fi
    if [[ -t 0 ]] && ! $YES && ! $SUBSCRIPTION_PAGE_SET; then
        info 'Сайт подписки — отдельная страница для пользователей; нужен отдельный домен.'
        choice=$(ask_yes_no 'Установить сайт подписки?') || return $?
        [[ $choice != yes ]] || SUBSCRIPTION_PAGE=true
    fi
    if $SUBSCRIPTION_PAGE; then
        [[ -f ${HELPER%/*}/subscription.cjs ]] && python3 "$HELPER" --help | grep -q -- '--subscription-image' || die 'Для установки сайта подписки выберите latest.'
        operation=subscription-domains
    elif ! $preset; then
        SUBSCRIPTION_URLS="https://$DOMAIN/api/sub"
        info 'Сайт подписки не устанавливается; ссылки выдаёт панель. Позже: remnacust install-subscription-page.'
        return 0
    fi
    while true; do
        if [[ -t 0 ]] && ! $YES && ! $preset; then
            info 'Укажите один или два отдельных домена через запятую; первый — основной.'
            info "HTTPS сайта: тот же способ, что у панели ($PROXY / ${TLS_METHOD:-ваш proxy})."
            SUBSCRIPTION_URLS=$(ask_required 'Домены сайта подписки') || return $?
        fi
        if normalized=$(helper "$operation" --domain "$DOMAIN" --subscription-urls "$SUBSCRIPTION_URLS"); then
            if [[ -t 0 ]] && ! $YES; then
                choice=$(ask_yes_no "Использовать адреса сайта подписки: ${normalized//$'\n'/, }?" y) || return $?
                if [[ $choice != yes ]]; then preset=false; SUBSCRIPTION_URLS=''; continue; fi
            fi
            if $SUBSCRIPTION_PAGE; then
                SUBSCRIPTION_URLS="https://${normalized//$'\n'/,https://}"
            else SUBSCRIPTION_URLS=${normalized//$'\n'/,}; fi
            if $SUBSCRIPTION_PAGE; then info "Будет установлен сайт подписки: $SUBSCRIPTION_URLS"
            else info "Используем существующий сайт: $SUBSCRIPTION_URLS; новый контейнер сайта не создаётся."; fi
            return 0
        fi
        [[ -t 0 ]] && ! $YES && ! $preset || die 'Исправьте --subscription-urls: один или два адреса сайта подписки'
    done
}
panel_ipv6_candidate() {
    [[ $COMPONENT == panel ]] || return 0
    case "$ACTION" in install-panel|upgrade-panel|migrate-remnawave-panel) ;; *) return 0;; esac
    helper panel-ipv6 --source "$1" --state "$STATE" --key "$PANEL_IPV6_MODE"
}
fresh_files() {
    local -a subscription_options=()
    local -a capability_options=()
    if [[ $COMPONENT == panel ]] && $PANEL_NET_ADMIN; then capability_options=(--panel-net-admin); fi
    if [[ $COMPONENT == node ]] && ! $NODE_NET_ADMIN; then capability_options=(--node-no-net-admin); fi
    if [[ $COMPONENT == node ]]; then capability_options+=(--node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" --node-inbound-port "${NODE_INBOUND_PORT:-8443}"); fi
    [[ $COMPONENT != panel || -z $SUBSCRIPTION_URLS ]] || subscription_options=(--subscription-urls "$SUBSCRIPTION_URLS")
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
        subscription_options+=(--subscription-image "$SUBSCRIPTION_IMAGE" --subscription-port "$SUBSCRIPTION_PORT")
    fi
    DEPLOY=${DIRECTORY:-$ROOT/$COMPONENT}; PROJECT=${PROJECT:-remnacust-$COMPONENT}
    [[ $DEPLOY == /* && $DEPLOY != / && ! -L $DEPLOY ]] || die 'Укажите безопасный абсолютный каталог'
    if [[ -d $DEPLOY ]] && [[ -n $(find "$DEPLOY" -mindepth 1 -maxdepth 1 -print -quit) ]]; then die 'Каталог не пуст: выберите upgrade или migrate'; fi
    if [[ -e $ROOT/registry/$COMPONENT.json || -L $ROOT/registry/$COMPONENT.json ]]; then
        [[ -n $REINSTALL_RECORD && ! -L $ROOT/registry/$COMPONENT.json ]] && cmp -- "$REINSTALL_RECORD" "$ROOT/registry/$COMPONENT.json" >/dev/null || die 'Компонент уже зарегистрирован'
    fi
    if [[ $COMPONENT == panel ]]; then
        [[ -z $NODE_DOMAIN$PANEL_IP ]] || die '--node-domain и --panel-ip предназначены для install-node'
        [[ -n $DOMAIN ]] || DOMAIN=$(ask_confirmed_domain 'Домен панели') || return $?
        PORT=${PORT:-3000}
    else
        PORT=${PORT:-2222}
        if [[ -z ${REMNACUST_NODE_SECRET:-} ]]; then
            ask_node_secret || return 1
        fi
        export REMNACUST_NODE_SECRET
    fi
    local -a validation=(--domain "$DOMAIN" --node-domain "$NODE_DOMAIN" --port "$PORT" --project "$PROJECT")
    [[ -z $PANEL_IP ]] || validation+=(--key "$PANEL_IP")
    helper validate "${validation[@]}"
    local project_containers
    project_containers=$(docker ps --all --quiet --filter "label=com.docker.compose.project=$PROJECT") || die 'Не удалось повторно проверить проект Compose: Docker недоступен'
    [[ -z $project_containers ]] || die 'Проект Compose уже существует; используйте upgrade или migrate'
    if project_has_volumes "$PROJECT"; then die 'Тома выбранного проекта уже существуют; для новой установки выберите другое --project-name'; fi
    port_free "$PORT"
    if [[ $COMPONENT == panel && $PROXY == caddy ]]; then port_free 80; port_free 443; fi
    if [[ $COMPONENT == node ]]; then step 'Проверка ключа ноды' validate_node_key; fi
    mkdir -p "$DEPLOY"; chmod 700 "$DEPLOY"
    if [[ $COMPONENT == panel ]]; then
        [[ -f $WORK/backup-password.txt && ! -L $WORK/backup-password.txt ]] || backup_password_wizard
        cp -- "$WORK/backup-password.txt" "$DEPLOY/backup-password.txt"; chmod 600 "$DEPLOY/backup-password.txt"
        helper panel-env --source "$SOURCE/panel/backend/.env.sample" --target "$DEPLOY/.env" --domain "$DOMAIN" --port "$PORT" "${subscription_options[@]}"
        if $SUBSCRIPTION_PAGE; then
            : > "$DEPLOY/subscription.env"; chmod 600 "$DEPLOY/subscription.env"
            tls_helper caddy --domain "$DOMAIN" --email "$EMAIL" --method "${TLS_METHOD:-auto}" --directory "$DEPLOY" --subscription-urls "$SUBSCRIPTION_URLS"
        elif [[ ${TLS_METHOD:-auto} == auto ]]; then
            { [[ -z $EMAIL ]] || printf '{\n    email %s\n}\n\n' "$EMAIL"; printf '%s {\n    reverse_proxy remnawave:3000\n}\n' "$DOMAIN"; } > "$DEPLOY/Caddyfile"
        else tls_helper caddy --domain "$DOMAIN" --email "$EMAIL" --method "$TLS_METHOD" --directory "$DEPLOY"; fi
    else
        helper node-env --target "$DEPLOY/.env" --port "$PORT"
        mkdir -p "$DEPLOY/run" "$DEPLOY/logs"
        install -d -m 0700 "$DEPLOY/state/host-policy" "$DEPLOY/state/core-manager"
    fi
    STATE="$WORK/state.json"
    helper fresh --component "$COMPONENT" --directory "$DEPLOY" --project "$PROJECT" --image "$IMAGE" --domain "$DOMAIN" \
        --port "$PORT" --proxy "$PROXY" --node-domain "$NODE_DOMAIN" "${subscription_options[@]}" "${capability_options[@]}" --target "$DEPLOY/docker-compose.yml" --state "$STATE"
    panel_ipv6_candidate "$DEPLOY/docker-compose.yml"
    if [[ $COMPONENT == panel && $PROXY == caddy && ${TLS_METHOD:-auto} != auto ]]; then
        python3 - "$DEPLOY/docker-compose.yml" "$DEPLOY" <<'PY'
import json,sys
p=sys.argv[1];s=json.load(open(p));s['services']['caddy']['volumes'].append(sys.argv[2]+'/certs:/var/lib/remnacust/tls:ro')
json.dump(s,open(p,'w'),indent=2)
PY
    fi
    load_state; START_APPS=("${APPS[@]}" "${EXTRAS[@]}")
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then START_APPS=(remnawave "${EXTRAS[@]}"); fi
}

managed_subscription_options() {
    local urls=''
    if [[ -n $STATE && -f $STATE ]]; then
        urls=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(",".join(s.get("subscriptionUrls",[])) if s.get("subscriptionPage") else "")' "$STATE")
    elif $SUBSCRIPTION_PAGE; then urls=$SUBSCRIPTION_URLS; fi
    [[ -z $urls ]] || printf '%s' "$urls"
}
initialize_subscription_page() {
    local urls script id token_uuid
    urls=$(managed_subscription_options); [[ -n $urls ]] || return 0
    [[ ! -L $DEPLOY/subscription.env ]] || die 'subscription.env не должен быть символической ссылкой'
    if [[ ! -s $DEPLOY/subscription.env ]]; then
        script="${HELPER%/*}/subscription.cjs"
        [[ -f $script ]] || die 'Не найден помощник настройки сайта подписки'
        id=$(compose ps --quiet "$(get mainService)"); token_uuid=$(get subscriptionTokenUuid)
        # stdout contains the credential: keep it out of the operation log.
        docker exec -i --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" "$id" node - < "$script" > "$WORK/subscription-token.txt"
        chmod 600 "$WORK/subscription-token.txt"
        helper subscription-env --source "$WORK/subscription-token.txt" --target "$DEPLOY/subscription.env"
        rm -f -- "$WORK/subscription-token.txt"
    fi
    chmod 600 "$DEPLOY/subscription.env"
    compose up -d --no-build --pull never remnawave-subscription-page
    local -a START_APPS=(remnawave-subscription-page)
    wait_ready
}
tls_helper() {
    local script="${HELPER%/*}/tls.py"
    [[ -f $script ]] || die 'В выбранном выпуске нет настройки TLS. Используйте latest.'
    python3 "$script" "$@"
}
node_site_wizard() {
    [[ -n $NODE_DOMAIN ]] || return 0
    local choice default_mode=selfsteal default_choice=2
    if [[ -n $STATE && -f $STATE ]]; then
        default_mode=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSiteMode","selfsteal") if s.get("nodeDomain") else "selfsteal")' "$STATE") || return $?
        [[ $default_mode != standalone ]] || default_choice=1
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        printf '\n  Сайт ноды\n  1  Публичный HTTPS-сайт (все интерфейсы)\n  2  Selfsteal через Xray (локальный HTTPS 127.0.0.1:9443)\n'
        choice=$(ask 'Режим сайта' "$default_choice") || return $?
        case "$choice" in 1) NODE_SITE_MODE=standalone;; 2) NODE_SITE_MODE=selfsteal;; *) die 'Выберите 1 или 2';; esac
    fi
    NODE_SITE_MODE=${NODE_SITE_MODE:-$default_mode}
    [[ $NODE_SITE_MODE == selfsteal || $NODE_SITE_MODE == standalone ]] || die 'Режим сайта: selfsteal или standalone'
    if [[ $NODE_SITE_MODE == standalone ]]; then
        helper validate --port "${PORT:-2222}" >/dev/null || return $?
        if [[ -t 0 ]] && ! $YES; then
            while true; do
                NODE_SITE_PORT=$(ask 'Порт HTTPS-сайта' "${NODE_SITE_PORT:-443}") || return $?
                NODE_INBOUND_PORT=$(ask 'Порт входа Xray в профиле панели' "${NODE_INBOUND_PORT:-8443}") || return $?
                if helper validate --port "$NODE_SITE_PORT" >/dev/null && helper validate --port "$NODE_INBOUND_PORT" >/dev/null &&
                   [[ $((10#$NODE_SITE_PORT)) != $((10#${PORT:-2222})) && $((10#$NODE_INBOUND_PORT)) != $((10#${PORT:-2222})) && $((10#$NODE_SITE_PORT)) != $((10#$NODE_INBOUND_PORT)) ]]; then break; fi
                printf '  Порты API, сайта и входа Xray должны быть разными числами от 1 до 65535.\n' >&2
            done
        fi
        NODE_SITE_PORT=${NODE_SITE_PORT:-443}; NODE_INBOUND_PORT=${NODE_INBOUND_PORT:-8443}
        helper validate --port "$NODE_SITE_PORT" >/dev/null || return $?
        helper validate --port "$NODE_INBOUND_PORT" >/dev/null || return $?
        NODE_SITE_PORT=$((10#$NODE_SITE_PORT)); NODE_INBOUND_PORT=$((10#$NODE_INBOUND_PORT))
        [[ $NODE_SITE_PORT != "$((10#${PORT:-2222}))" && $NODE_INBOUND_PORT != "$((10#${PORT:-2222}))" && $NODE_SITE_PORT != "$NODE_INBOUND_PORT" ]] || die 'Порты API, сайта и входа Xray должны отличаться'
    fi
}
certificate_wizard() {
    local choice domain suggested
    if [[ $COMPONENT == panel ]]; then
        [[ -n $DOMAIN ]] || DOMAIN=$(ask_confirmed_domain 'Домен панели') || return $?
        if [[ -t 0 ]] && ! $YES && ! $PROXY_SET; then
            printf '\n  HTTPS панели\n  1  Caddy в Docker (новая установка)\n  2  Свой существующий Nginx/Caddy\n'
            choice=$(ask 'Reverse proxy' 1)
            case "$choice" in 1) PROXY=caddy;;2) PROXY=existing;;*) die 'Выберите 1 или 2';;esac
        fi
        if [[ $PROXY == existing ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL ]] || die 'При --proxy existing сертификат настраивается в вашем proxy; параметры TLS здесь не нужны'
            info 'Ваш proxy и сертификаты сохраняются. Backend будет доступен на 127.0.0.1.'
            return 0
        fi
        domain=$DOMAIN; suggested=auto
    else
        if [[ -t 0 ]] && ! $YES; then
            [[ -n $PORT ]] || PORT=$(ask 'Порт API ноды' 2222)
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR панели, с которого разрешён ping (Enter — без ограничения)')
        fi
        if [[ -t 0 && -z $NODE_DOMAIN ]] && ! $YES; then
            choice=$(ask_yes_no 'Настроить TLS/XHTTP на ноде?')
            case "$choice" in
                yes) NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды') || return $?; NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN;;
                no) ;;
            esac
        fi
        if [[ -z $NODE_DOMAIN ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_PORT$NODE_INBOUND_PORT && $NODE_SITE_MODE != standalone ]] || die 'Для TLS и сайта ноды укажите --node-domain'
            return 0
        fi
        domain=$NODE_DOMAIN; suggested=http
        node_site_wizard || return $?
    fi
    if [[ -z $TLS_METHOD ]]; then
        if [[ -t 0 ]] && ! $YES; then
            printf '\n  Сертификат для %s\n  1  Автоматически · %s\n  2  Cloudflare DNS · API token\n  3  Gcore DNS · API token\n  4  Уже есть сертификат и приватный ключ\n' "$domain" "$suggested"
            case "$(ask 'Способ получения сертификата' 1)" in
                1) TLS_METHOD=$suggested;;2) TLS_METHOD=cloudflare;;3) TLS_METHOD=gcore;;4) TLS_METHOD=existing;;*) die 'Выберите 1–4';;
            esac
        else TLS_METHOD=$suggested; fi
    fi
    [[ $COMPONENT != node || $TLS_METHOD != auto ]] || die 'auto используется только Caddy панели; для ноды выберите http, DNS или existing'
    if [[ $COMPONENT == panel && $TLS_METHOD == http ]]; then TLS_METHOD=auto; fi
    if [[ $TLS_METHOD == existing ]]; then
        [[ -n $CERT_FILE ]] || CERT_FILE=$(ask 'Путь к fullchain.pem' "/etc/letsencrypt/live/$domain/fullchain.pem")
        [[ -n $KEY_FILE ]] || KEY_FILE=$(ask 'Путь к privkey.pem' "/etc/letsencrypt/live/$domain/privkey.pem")
        [[ -z $EMAIL$DNS_CREDENTIALS ]] || die 'Для готового сертификата email и DNS credentials не нужны'
    else
        [[ -z $CERT_FILE$KEY_FILE ]] || die 'Пути к сертификату доступны при --tls-method existing'
        if [[ -z $EMAIL ]]; then
            while true; do
                EMAIL=$(ask_required "Email для Let's Encrypt") || return $?
                [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] && break
                printf '  ! некорректный email, повторите ввод\n' >&2
            done
        else
            [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die 'Некорректный email'
        fi
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            if [[ -z $DNS_CREDENTIALS ]]; then
                [[ -t 0 ]] || die 'Укажите --dns-credentials (INI, права 600)'
                local secret
                while true; do
                    IFS= read -r -s -p "API token $TLS_METHOD (ввод скрыт): " secret || return 1
                    printf '\n'
                    secret=$(trim_answer "$secret")
                    [[ $secret =~ ^[A-Za-z0-9_.=-]+$ ]] && break
                    printf '  ! введите API token без пробелов\n' >&2
                done
                DNS_CREDENTIALS="$WORK/dns.ini"
                if [[ $TLS_METHOD == cloudflare ]]; then printf 'dns_cloudflare_api_token = %s\n' "$secret" > "$DNS_CREDENTIALS"
                else printf 'dns_gcore_apitoken = %s\n' "$secret" > "$DNS_CREDENTIALS"; fi
                unset secret
            fi
        else
            [[ -z $DNS_CREDENTIALS ]] || die 'DNS credentials нужны только для Cloudflare/Gcore'
            info "A/AAAA $domain должны указывать на сервер; для HTTP-01 нужен доступ к TCP 80."
        fi
    fi
}
certificate_preflight() {
    if [[ $COMPONENT == node && $TLS_METHOD == http && ( $((10#${NODE_SITE_PORT:-443})) == 80 || $((10#${NODE_INBOUND_PORT:-8443})) == 80 ) ]]; then
        die 'HTTP-01 использует TCP 80. Выберите другой порт сайта/входа Xray или DNS-сертификат.'
    fi
    if [[ $COMPONENT == node && ${NODE_SITE_MODE:-selfsteal} == standalone ]]; then
        local current_site=''
        if [[ -n $STATE && -f $STATE ]]; then current_site=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE"); fi
        [[ $current_site == "$NODE_SITE_PORT" ]] || port_free "$NODE_SITE_PORT" || return $?
    fi
    if [[ $COMPONENT == node && -n $PANEL_IP && $TLS_METHOD == http ]]; then
        info 'Для HTTP-01 TCP 80 временно открывается во время выпуска и продления сертификата; затем снова закрывается.'
    fi
    local domain=${NODE_DOMAIN:-$DOMAIN}
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    if [[ $COMPONENT == panel && ( $PORT == 80 || $PORT == 443 ) ]]; then die 'Порты 80/443 нужны Caddy. Выберите другой --port для backend панели (по умолчанию 3000).'; fi
    if [[ $COMPONENT == node && $TLS_METHOD == http && $PORT == 80 ]]; then die 'HTTP-01 и его продление используют порт 80. Выберите другой API-порт ноды или DNS/готовый сертификат.'; fi
    [[ -n $TLS_METHOD ]] || return 0
    if [[ $TLS_METHOD == existing ]]; then
        tls_helper validate --domain "$domain" --certificate "$CERT_FILE" --key "$KEY_FILE" "${subscription_options[@]}"
    elif [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
        tls_helper credentials --method "$TLS_METHOD" --source "$DNS_CREDENTIALS" --target "$WORK/dns-validated.ini"
    elif [[ $TLS_METHOD == http ]]; then port_free 80; fi
}
dns_addresses() {
    # Query public DNS rather than /etc/hosts; bound even hostname resolution time.
    timeout 25 python3 - "$1" <<'PY'
import ipaddress,json,re,sys,urllib.request
host=sys.argv[1]
if not re.fullmatch(r'(?=.{1,253}\Z)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}',host):
    raise SystemExit('Некорректный домен; укажите имя без https://, порта и пути')
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
addresses=None
for endpoint in ['https://dns.google/resolve','https://cloudflare-dns.com/dns-query']:
    try:
        found=set()
        for kind in [1,28]:
            request=urllib.request.Request(endpoint+'?name='+host+'&type='+str(kind),headers={'Accept':'application/dns-json'})
            with opener.open(request,timeout=5) as response:body=response.read(131073)
            if len(body)>131072:raise ValueError()
            data=json.loads(body)
            if not isinstance(data,dict) or type(data.get('Status')) is not int or data['Status'] not in [0,3] or data.get('TC') is not False:raise ValueError()
            for row in data.get('Answer',[]):
                if row.get('type')==kind:
                    address=ipaddress.ip_address(row['data'])
                    if address.version!=(4 if kind==1 else 6):raise ValueError()
                    found.add(str(address))
        addresses=found;break
    except (OSError,ValueError,KeyError,TypeError,AttributeError):continue
if addresses is None:raise SystemExit('Публичный DNS недоступен или ответ A/AAAA неполный: '+host)
if not addresses:raise SystemExit('У домена нет A/AAAA: '+host)
print('\n'.join(sorted(addresses)))
PY
}
server_addresses() {
    local addresses='' external family endpoint
    if [[ -n $SERVER_IPS ]]; then
        addresses=${SERVER_IPS//,/$'\n'}
    else
        # Public interfaces cover multihomed servers; HTTPS discovery also covers NAT.
        addresses=$(python3 - <<'PY'
import ipaddress,json,subprocess
try:
    rows=json.loads(subprocess.run(['ip','-j','address','show','scope','global'],capture_output=True,text=True,check=True,timeout=5).stdout)
    print('\n'.join(a['local'] for row in rows for a in row.get('addr_info',[]) if ipaddress.ip_address(a['local']).is_global))
except (OSError,ValueError,KeyError,subprocess.SubprocessError):pass
PY
        )
        for family in 4 6; do
            endpoint=https://api.ipify.org
            [[ $family != 6 ]] || endpoint=https://api6.ipify.org
            if external=$(curl "-$family" --fail --silent --show-error --noproxy '*' --connect-timeout 3 --max-time 5 --max-filesize 128 --proto '=https' "$endpoint" 2>/dev/null); then
                addresses+=$'\n'"$external"
            fi
        done
    fi
    python3 - "$addresses" <<'PY'
import ipaddress,sys
try:
    addresses={ipaddress.ip_address(value.strip()) for value in sys.argv[1].splitlines() if value.strip()}
    if not addresses or any(not a.is_global for a in addresses):raise ValueError()
except ValueError:raise SystemExit('Не удалось определить публичные IP сервера. Укажите --server-ip IPv4[,IPv6].')
print('\n'.join(sorted(map(str,addresses))))
PY
}
check_dns() {
    local domain=$1 actual expected address mismatch=false
    if ! actual=$(dns_addresses "$domain"); then
        printf '  DNS %s не подтверждён. Проверьте записи A/AAAA и доступность DNS; повторите действие.\n' "$domain" >&2
        return 1
    fi
    expected=$(server_addresses) || return $?
    while IFS= read -r address; do
        if ! grep -Fxq -- "$address" <<< "$expected"; then mismatch=true; fi
    done <<< "$actual"
    if $mismatch; then
        info "DNS $domain: ${actual//$'\n'/, }"
        info "IP сервера: ${expected//$'\n'/, }"
        printf '  A/AAAA %s ведут на другой IP. Исправьте записи, включая IPv6, и дождитесь обновления DNS.\n  Для сервера за NAT укажите --server-ip IPv4[,IPv6].\n' "$domain" >&2
        return 1
    fi
    info "✓ A/AAAA $domain указывают на сервер"
}
dns_preflight() {
    # DNS-01 and an external proxy may legitimately use a different frontend IP.
    [[ $TLS_METHOD == auto || $TLS_METHOD == http ]] || return 0
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    check_dns "${NODE_DOMAIN:-$DOMAIN}" || die 'DNS не соответствует серверу. Контейнеры установки не созданы; исправьте домен и повторите действие.'
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
        local host; local -a hosts=()
        local validated_hosts
        validated_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$SUBSCRIPTION_URLS") || return 1
        mapfile -t hosts <<< "$validated_hosts"
        for host in "${hosts[@]}"; do check_dns "$host" || die 'DNS сайта подписки не соответствует серверу. Исправьте записи и повторите установку.'; done
    fi
}
valid_panel_response() {
    python3 - "$1" <<'PY'
import json,sys
try:
    data=json.load(open(sys.argv[1]));response=data.get('response') if isinstance(data,dict) else None
    if not isinstance(response,dict) or any(type(response.get(k)) is not bool for k in ['isLoginAllowed','isRegisterAllowed']):raise ValueError()
except (OSError,ValueError,TypeError):raise SystemExit('Адрес отвечает, но /api/auth/status не вернул ответ панели. Проверьте домен и reverse proxy.')
PY
}
wait_panel_https() {
    local deadline=$((SECONDS+HTTPS_TIMEOUT)) remaining limit
    while ((SECONDS<deadline)); do
        remaining=$((deadline-SECONDS)); limit=8
        ((remaining>=limit)) || limit=$remaining
        if curl --fail --silent --show-error --noproxy '*' --connect-timeout 3 --max-time "$limit" --max-filesize 1048576 --proto '=https' \
            "https://$DOMAIN/api/auth/status" -o "$WORK/https-status.json" 2> "$WORK/https-error.txt"; then
            if valid_panel_response "$WORK/https-status.json" 2> "$WORK/https-error.txt"; then return 0; fi
        fi
        ((SECONDS<deadline)) || break
        sleep 2
    done
    cat "$WORK/https-error.txt" >&2
    return 1
}
wait_subscription_https() {
    local urls host code deadline remaining limit
    local -a hosts=()
    urls=$(managed_subscription_options); [[ -n $urls ]] || return 0
    local validated_hosts
    validated_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$urls") || return 1
    mapfile -t hosts <<< "$validated_hosts"
    for host in "${hosts[@]}"; do
        deadline=$((SECONDS+HTTPS_TIMEOUT))
        while ((SECONDS<deadline)); do
            remaining=$((deadline-SECONDS)); limit=8; ((remaining>=limit)) || limit=$remaining
            code=$(curl --silent --show-error --noproxy '*' --connect-timeout 3 --max-time "$limit" --max-filesize 1048576 --proto '=https' \
                "https://$host/" -o /dev/null -w '%{http_code}' 2> "$WORK/subscription-https-error.txt") || code=''
            # The page needs a user's short UUID; the bare domain normally returns 404.
            [[ $code != 200 && $code != 404 ]] || break
            sleep 2
        done
        if [[ $code != 200 && $code != 404 ]]; then
            printf '  HTTPS сайта %s не подтверждён; проверьте DNS и Caddy.\n' "$host" >&2
            return 1
        fi
    done
}
https_diagnostics() {
    printf '  HTTPS %s не подтверждён. Проверьте A/AAAA, доступ к TCP 80/443 и firewall сервера/провайдера.\n' "$DOMAIN" >&2
    if [[ -f $WORK/https-error.txt ]]; then head -c 600 "$WORK/https-error.txt" >&2; printf '\n' >&2; fi
    if [[ " ${EXTRAS[*]} " == *' caddy '* ]]; then compose logs --tail 30 --no-color caddy >> "$LOG" 2>&1 || true; fi
    printf '  Запущенная панель и данные сохранены. После исправления: sudo bash installer.sh check-panel\n  Журнал, включая Caddy: %s\n' "$LOG" >&2
}
obtain_certificate() {
    local domain=${NODE_DOMAIN:-$DOMAIN} lineage
    local -a domains=(--domain "$domain") hosts=(); local subscriptions host
    subscriptions=$(managed_subscription_options)
    if [[ -n $subscriptions ]]; then
        local validated_hosts
        validated_hosts=$(helper subscription-domains --domain "$domain" --subscription-urls "$subscriptions") || return 1
        mapfile -t hosts <<< "$validated_hosts"
        for host in "${hosts[@]}"; do domains+=(--domain "$host"); done
    fi
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    [[ -n $TLS_METHOD && $TLS_METHOD != auto && $TLS_METHOD != existing ]] || return 0
        ACME_ROOT="$ROOT/acme/${PROJECT:-remnacust-$COMPONENT}"
        install -d -m 0700 "$ACME_ROOT"
        CERTBOT="$ROOT/tools/certbot/bin/certbot"
        if [[ ! -x $CERTBOT ]] || ! "$CERTBOT" plugins --authenticators --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs" 2>/dev/null | grep -q dns-gcore; then
            package_step 'Пакеты для ACME' update -o APT::Update::Error-Mode=any || return $?
            package_step 'Python venv и OpenSSL' install python3-venv openssl || return $?
            [[ -x $ROOT/tools/certbot/bin/python ]] || step 'Среда Certbot' python3 -m venv "$ROOT/tools/certbot"
            step 'Certbot и DNS-плагины' "$ROOT/tools/certbot/bin/pip" install --disable-pip-version-check --only-binary=:all: certbot==5.8.0 certbot-dns-cloudflare==5.8.0 certbot-dns-gcore==0.1.8
        fi
        local -a auth=(--standalone)
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            tls_helper credentials --method "$TLS_METHOD" --source "$DNS_CREDENTIALS" --target "$ACME_ROOT/dns.ini"
            auth=(--authenticator "dns-$TLS_METHOD" "--dns-$TLS_METHOD-credentials" "$ACME_ROOT/dns.ini" "--dns-$TLS_METHOD-propagation-seconds" 90)
        else port_free 80; fi
        local acme_open=false cert_status=0
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP ]] && command -v nft >/dev/null; then
            python3 -I "$HELPER_ROOT/node_firewall.py" acme-open
            acme_open=true
        fi
        step 'Сертификат Let’s Encrypt' acme_certbot "$CERTBOT" certonly --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs"             --non-interactive --agree-tos --email "$EMAIL" --cert-name "$domain" "${domains[@]}" "${auth[@]}" || cert_status=$?
        if $acme_open; then python3 -I "$HELPER_ROOT/node_firewall.py" acme-close || cert_status=1; fi
        if ((cert_status != 0)); then
            info "Подробности ACME: $ACME_ROOT/logs/letsencrypt.log"
            return "$cert_status"
        fi
        lineage="$ACME_ROOT/config/live/$domain"
        CERT_FILE="$lineage/fullchain.pem"; KEY_FILE="$lineage/privkey.pem"
}
acme_certbot() {
    if [[ $TLS_METHOD == http && ( $COMPONENT != node || -n $PANEL_IP ) ]]; then
        python3 -I "$HELPER_ROOT/ufw_guard.py" --root "$ROOT" -- "$@"
    else "$@"; fi
}
configure_certificate() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    [[ -n $TLS_METHOD && $TLS_METHOD != auto ]] || return 0
    tls_helper copy --domain "$domain" --certificate "$CERT_FILE" --key "$KEY_FILE" --directory "$DEPLOY" "${subscription_options[@]}"
    tls_helper record --state "$STATE" --method "$TLS_METHOD" --certificate "$CERT_FILE" --key "$KEY_FILE"
    helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
    if [[ $COMPONENT == node ]]; then
        helper node-proxy --directory "$DEPLOY" --domain "$domain" --node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}"
        step 'Проверка Nginx' compose run --rm --no-deps --entrypoint nginx node-nginx -t
    else step 'Проверка Caddy' compose run --rm --no-deps --entrypoint caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile; fi
    schedule_certificate_renewal
}
schedule_certificate_renewal() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    [[ $TLS_METHOD != auto ]] || return 0
    ACME_ROOT=${ACME_ROOT:-$ROOT/acme/$PROJECT}
    CERTBOT=${CERTBOT:-$ROOT/tools/certbot/bin/certbot}
    install -d -m 0700 "$ACME_ROOT"
    if [[ $TLS_METHOD != existing ]]; then
        hook="$ACME_ROOT/deploy-hook.sh"; renew_cli="$ACME_ROOT/renew.sh"
        printf '#!/usr/bin/env bash\nset -eu\nexport REMNACUST_ROOT=%q\nexec /usr/local/bin/remnacust renew-%s-certificate --yes\n' "$ROOT" "$COMPONENT" > "$hook"
        local -a renewal_hooks=()
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP ]]; then
            printf '#!/usr/bin/env bash\nset -eu\nexec /usr/bin/python3 -I /etc/remnacust-node-firewall/guard.py acme-open\n' > "$ACME_ROOT/acme-open.sh"
            printf '#!/usr/bin/env bash\nset -eu\nexec /usr/bin/python3 -I /etc/remnacust-node-firewall/guard.py acme-close\n' > "$ACME_ROOT/acme-close.sh"
            chmod 0700 "$ACME_ROOT/acme-open.sh" "$ACME_ROOT/acme-close.sh"
            renewal_hooks=(--pre-hook "$ACME_ROOT/acme-open.sh" --post-hook "$ACME_ROOT/acme-close.sh")
        fi
        local -a renewal_command=("$CERTBOT")
        if [[ $COMPONENT != node || -n $PANEL_IP ]]; then
            install -m 0700 "${HELPER%/*}/ufw_guard.py" "$ACME_ROOT/ufw_guard.py"
            renewal_command=(/usr/bin/python3 -I "$ACME_ROOT/ufw_guard.py" --root "$ROOT" -- "$CERTBOT")
        fi
        { printf '#!/usr/bin/env bash\nset -eu\nexec '; printf '%q ' "${renewal_command[@]}"; printf 'renew --quiet --config-dir %q --work-dir %q --logs-dir %q --deploy-hook %q' "$ACME_ROOT/config" "$ACME_ROOT/work" "$ACME_ROOT/logs" "$hook"; if ((${#renewal_hooks[@]})); then printf ' %q' "${renewal_hooks[@]}"; fi; printf '\n'; } > "$renew_cli"
        chmod 0700 "$hook" "$renew_cli"
        service="remnacust-acme-$PROJECT"
        tls_helper timer --service "$service" --script "$renew_cli"
        systemctl daemon-reload
        systemctl enable --now "$service.timer"
    else info "Готовый сертификат подключён. После продления выполните remnacust renew-$COMPONENT-certificate."; fi
}
panel_continuity_preflight() {
    [[ $ACTION == upgrade-panel && $COMPONENT == panel ]] || return 0
    if $ALLOW_DISRUPTION; then
        info 'ВНИМАНИЕ: --allow-disruption: работа нод во время обновления панели не гарантируется.'
        return 0
    fi
    local id count
    # Discovery captured the current container before any Compose changes.
    if ! id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["Id"])' "$WORK/container.before.json" 2>/dev/null) ||
       [[ ! $id =~ ^[a-f0-9]{12,64}$ ]]; then
        info 'ВНИМАНИЕ: проверить автономность нод не удалось. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
        return 0
    fi
    # Inspect the entry without executing it: an old CLI may open an interactive menu.
    if ! timeout --kill-after=5s 10s docker exec "$id" node -e '
try {
    const fs = require("node:fs"), file = "/opt/app/dist/cli.js";
    const stat = fs.statSync(file);
    if (!stat.isFile() || stat.size > 16 * 1024 * 1024 ||
        !fs.readFileSync(file, "utf8").includes("check-node-continuity")) process.exit(1);
} catch { process.exit(1); }
' >/dev/null 2>&1; then
        # Use the already verified candidate image to check older panels without
        # executing their interactive CLI or stopping their applications.
        if ! count=$(python3 -I "$HELPER_ROOT/panel_continuity.py" --inspect "$WORK/container.before.json" --image "$IMAGE" 2>/dev/null) ||
           [[ ! $count =~ ^[0-9]{1,5}$ ]]; then
            info 'ВНИМАНИЕ: автономность нод не подтверждена. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
            return 0
        fi
        info "Непрерывность работы нод подтверждена: $count."
        return 0
    fi
    # Bound both runtime and output inside the container. Only a validated count
    # crosses into installer output; CLI diagnostics may contain private details.
    if ! count=$(timeout --kill-after=5s 130s docker exec "$id" node -e '
try {
    const result = require("node:child_process").spawnSync(process.execPath,
        ["/opt/app/dist/cli.js", "check-node-continuity"],
        { timeout: 120000, maxBuffer: 16384, killSignal: "SIGKILL", stdio: ["ignore", "pipe", "ignore"] });
    if (result.error || result.signal || result.status !== 0) process.exit(1);
    const value = JSON.parse(result.stdout.toString("utf8"));
    if (value?.ready !== true || !Number.isSafeInteger(value.nodeCount) || value.nodeCount < 0) process.exit(1);
    process.stdout.write(String(value.nodeCount));
} catch { process.exit(1); }
' 2>/dev/null) || [[ ! $count =~ ^[0-9]{1,16}$ ]]; then
        info 'ВНИМАНИЕ: автономность нод не подтверждена. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
        return 0
    fi
    info "Непрерывность работы нод подтверждена: $count."
}
node_firewall_cleanup() {
    local record=${1:-$STATE}
    local -a cleanup_options=(--owner-root "$ROOT")
    if [[ -n $record && -f $record ]]; then
        local previous_api previous_https
        previous_api=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("apiPort",0))' "$record") || return $?
        previous_https=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$record") || return $?
        cleanup_options+=(--api-port "$previous_api" --https-port "$previous_https")
    fi
    python3 -I "$HELPER_ROOT/node_firewall.py" uninstall --owner-root "$ROOT" || return $?
    if ((${#cleanup_options[@]} > 2)); then
        python3 -I "$HELPER_ROOT/node_firewall.py" uninstall "${cleanup_options[@]}" || return $?
    fi
}
node_acl_without_panel() {
    [[ -z $PANEL_IP ]] || return 0
    node_firewall_cleanup
}
node_acl() {
    local https_port=0
    if [[ $PANEL_IP == managed ]]; then PANEL_IP=$(python3 -c 'import json;print(json.load(open("/etc/remnacust-node-firewall/state.json"))["panel"])') || return $?; fi
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        info "IP панели не задан: правила доступа не добавляются. Доступ к TCP $PORT настройте в своём firewall."
        return 0
    fi
    if [[ -n $STATE && -f $STATE ]]; then
        https_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$STATE") || return $?
    fi
    local api_port inbound_port
    api_port=$(get apiPort) || return $?
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" || return $?
    info "Ping разрешён с $PANEL_IP. Ограничений по портам в этом правиле нет."
    info 'Отмена ограничения: python3 /etc/remnacust-node-firewall/guard.py remove'
}
deploy() {
    [[ $PANEL_IPV6_MODE_SET == false || $COMPONENT == panel ]] || die '--panel-ipv6 доступен только для панели'
    [[ $ACTION == install-panel || $ACTION == install-node || $ACTION == upgrade-node || $ACTION == migrate-remnawave-node || $PANEL_NET_ADMIN_SET == false ]] || die '--net-admin/--no-net-admin доступны для новой панели, установки, переноса или обновления ноды'
    [[ $ACTION == install-* || -z $PORT ]] || die '--port задаёт порт новой установки. Обновление и миграция сохраняют фактический порт существующего контейнера.'
    if [[ $ACTION == install-* ]]; then
        info "$ACTION · новая установка $COMPONENT"
    else info "$ACTION · настройки и данные будут сохранены"; fi
    choose_version
    confirm "Выполнить $ACTION ($VERSION)"
    prepare_host; lock_operation
    if [[ $ACTION == install-* ]]; then
        assert_fresh_target; select_fresh_target; certificate_wizard
    fi
    trap recover ERR
    release_source
    if [[ $ACTION == install-* ]]; then
        if [[ $COMPONENT == panel ]]; then panel_net_admin_wizard; else node_net_admin_wizard; fi
        if [[ $COMPONENT == panel ]]; then subscription_wizard; fi
        if [[ $COMPONENT == panel ]]; then PORT=${PORT:-3000}; else PORT=${PORT:-2222}; fi
        local -a installation_validation=(--domain "$DOMAIN" --node-domain "$NODE_DOMAIN" --port "$PORT" --project "${PROJECT:-remnacust-$COMPONENT}")
        [[ -z $PANEL_IP ]] || installation_validation+=(--key "$PANEL_IP")
        helper validate "${installation_validation[@]}"
        port_free "$PORT"
        if [[ $COMPONENT == node && -n $NODE_DOMAIN && $NODE_SITE_MODE == selfsteal ]]; then
            ((10#$PORT != 9443)) || die 'Порт 9443 зарезервирован для локального HTTPS Selfsteal. Выберите другой порт API ноды.'
            port_free 9443
        fi
        if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
            SUBSCRIPTION_PORT=$(choose_subscription_port "$SUBSCRIPTION_PORT" "$PORT") || return $?
        fi
        if [[ $COMPONENT == panel && $PROXY == caddy ]]; then port_free 80; port_free 443; fi
        certificate_preflight
        dns_preflight
        if [[ $COMPONENT == panel ]]; then backup_password_wizard; fi
    fi
    step "Подготовка образа $COMPONENT" prepare_image
    if [[ $ACTION == install-panel ]] && $SUBSCRIPTION_PAGE; then
        select_subscription_image
        step 'Готовый образ сайта подписки' prepare_subscription_image
    fi
    if [[ $ACTION == install-* ]]; then
        if [[ $COMPONENT == node && -z $PANEL_IP ]]; then node_acl_without_panel || return $?; fi
        obtain_certificate
        fresh_files
        helper record --state "$STATE" --version "${COMPONENT_VERSION:-${TAG#v}}" --image "$IMAGE" --running "${START_APPS[@]}"
        archive_retired_registry
        helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
        # Keep recovery commands available if first boot or certificate issuance fails.
        install_cli
        configure_panel_updates "$DEPLOY/docker-compose.yml"
        if [[ $COMPONENT == panel ]]; then step 'Защита резервных копий' initialize_panel_backups; fi
        configure_certificate
        if [[ $COMPONENT == node ]]; then node_acl; fi
        step 'Запуск установки' compose up -d --no-build
        # Compose may create its bridge only on first start. Refresh the owned
        # guard before readiness checks so container-originated traffic works.
        if [[ $COMPONENT == node && -n $PANEL_IP ]]; then node_acl; fi
    else
        if [[ $ACTION == upgrade-* && -z $DIRECTORY$CONTAINER$COMPOSE_FILE && -f $ROOT/registry/$COMPONENT.json ]]; then
            STATE="$ROOT/registry/$COMPONENT.json"; load_state
            CONTAINER=$(compose ps --all --quiet "$(get mainService)")
        fi
        if [[ -z $CONTAINER$DIRECTORY$COMPOSE_FILE ]]; then
            local -a detected=(); mapfile -t detected < <(component_containers "$COMPONENT")
            ((${#detected[@]} != 1)) || CONTAINER=${detected[0]}
        fi
        find_existing
        helper check-upgrade --source "$WORK/compose.before.json" --state "$STATE" --inspect "$WORK/project-containers.json" --version "${COMPONENT_VERSION:-${TAG#v}}" --key "$TAG" || return $?
        node_migration_wizard
        if [[ $COMPONENT == node ]]; then node_net_admin_wizard "$WORK/compose.after.json"; fi
        docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/compose.after.json" \
            --profile '*' config --format json > "$WORK/compose.environment.json"
        helper check-runtime-environment --source "$WORK/compose.environment.json" --inspect "$WORK/project-containers.json" --state "$STATE"
        if [[ $COMPONENT == panel ]]; then
            database_environment; check_writers
            step 'Проверка истории миграций и исходных ключей' database_run preflight
        fi
        report_update_progress preparation 'Проверка текущей установки' done
        report_update_progress backup 'Резервная копия текущей установки' running
        backup_current
        START_APPS=("${RUNNING_APPS[@]}")
        report_update_progress backup 'Резервная копия текущей установки' done
        configure_panel_updates "$WORK/compose.after.json"
        if [[ $COMPONENT == node ]]; then
            helper plan-node-state --source "$WORK/compose.after.json" --inspect "$WORK/container.before.json" --directory "$DEPLOY" --target "$WORK/node-state-plan.json"
        fi
        # Validate the merged candidate while the original applications run.
        docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/compose.after.json" \
            --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.validated.json"
        report_update_progress applying 'Обновление приложений' running
        panel_continuity_preflight
        CHANGED=true
        helper commit-compose --source "$WORK/compose.after.json" --state "$STATE" --directory "$BACKUP" \
            --version "${COMPONENT_VERSION:-${TAG#v}}" --key "$TAG"
        load_state
        compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.committed.json"
        python3 - "$WORK/compose.validated.json" "$WORK/compose.committed.json" <<'PY'
import json,sys
before,after=[json.load(open(path)) for path in sys.argv[1:]]
before.pop('x-remnacust-release',None);after.pop('x-remnacust-release',None)
if before!=after:raise SystemExit('Основной Compose отличается от проверенной конфигурации; обновление остановлено')
PY
        compose stop "${APPS[@]}"
        if [[ $COMPONENT == node ]]; then
            step 'Сохранение настроек и лимитов ноды' helper snapshot-node-state --source "$WORK/node-state-plan.json"
            helper preserve-node-state-rollback --source "$WORK/node-state-plan.json" --directory "$BACKUP"
            step 'Проверка совместимости обновления ноды' verify_node_image_policy
        fi
        if [[ $COMPONENT == panel ]]; then
            # Refresh the dump after all known writers have stopped. Infrastructure stays running.
            step 'Финальная копия PostgreSQL' backup_panel_data
            database_run snapshot > "$BACKUP/fingerprints.json"; backup_hashes
            DB_CHANGED=true
            step 'Совместимость старой базы' docker run --rm --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" dist/database-compatibility.js --apply
        fi
        step 'Запуск обновлённых приложений' start_selected_apps
    fi
    step 'Проверка готовности приложений' wait_ready
    if [[ $COMPONENT == node && " ${START_APPS[*]} " == *' node-nginx '* ]] && python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(s.get("nodeSiteMode")!="standalone" and not s.get("nodeSelfstealPort"))' "$STATE"; then
        step 'Проверка HTTPS-сайта' helper node-https --state "$STATE"
    fi
    if [[ $COMPONENT == node ]] && $NODE_NET_ADMIN; then
        local actual_capability
        actual_capability=$(node_effective_net_admin "$(compose ps --all --quiet "$(get mainService)")") || actual_capability=unknown
        if [[ $actual_capability != yes ]]; then
            info 'NET_ADMIN запрошен в Compose, но после запуска не подтверждён. Сетевые функции могут быть ограничены настройками хоста.'
        fi
    fi
    if [[ $ACTION == install-panel ]] && $SUBSCRIPTION_PAGE; then
        step 'Подключение сайта подписки' initialize_subscription_page
        START_APPS+=(remnawave-subscription-page)
    fi
    if [[ $ACTION == install-panel && $PROXY == caddy ]]; then
        if ! step 'Ожидание HTTPS панели (до 3 минут)' wait_panel_https; then https_diagnostics; return 1; fi
        if ! step 'Проверка HTTPS сайта подписки' wait_subscription_https; then https_diagnostics; return 1; fi
    fi
    if [[ $ACTION != install-* ]]; then
        docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.after.json"
        local -a compare_options=()
        if [[ $COMPONENT == node ]] && $NODE_NET_ADMIN_ADDED; then compare_options=(--key net-admin-added); fi
        helper compare --source "$WORK/container.before.json" --inspect "$WORK/container.after.json" "${compare_options[@]}"
        if [[ $COMPONENT == panel ]]; then step 'Проверка сохранности данных' verify_database; fi
    fi
    helper record --state "$STATE" --version "${COMPONENT_VERSION:-${TAG#v}}" --image "$IMAGE" --running "${START_APPS[@]}"
    helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
    if [[ $ACTION != install-* ]]; then install_cli; fi
    CHANGED=false; trap - ERR
    node_migration_finish
    if [[ $COMPONENT == panel ]] && python3 -c 'import json,sys;sys.exit(not json.load(open(sys.argv[1])).get("subscriptionMigration"))' "$STATE"; then
        if [[ " ${START_APPS[*]} " == *" $(get mainService) "* ]]; then
            step 'Перенос и проверка страницы подписки' subscription_migration_apply
            helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
        else
            info 'Панель сохранена остановленной. Перенос страницы подписки отложен: запустите панель и выполните migrate-remnawave-subscription-page.'
        fi
    fi
    step 'Подготовка рабочего каталога' python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --component "$COMPONENT"
    helper_file_copy "$ROOT/registry/$COMPONENT.json" "$STATE"
    load_state
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.layout.json"
    helper layout --state "$STATE" --source "$WORK/compose.layout.json"
    if ! python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups; then
        info 'Не все старые копии удалось архивировать. Рабочие файлы сохранены; повторите cleanup-backups после проверки журнала.'
    fi
    if [[ $ACTION == upgrade-* || $ACTION == migrate-remnawave-* ]]; then
        cleanup_old_images
    fi
    completion_summary
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}
cleanup_old_images() {
    report_update_progress cleanup 'Очистка старых образов' running
    local cleaner="$HELPER_ROOT/image_cleanup.py"
    [[ -f $cleaner ]] || return 0
    local -a options=(--component "$COMPONENT" --keep "$IMAGE")
    [[ ! -f $WORK/project-containers.json ]] || options+=(--before "$WORK/project-containers.json")
    [[ -z $SUBSCRIPTION_IMAGE ]] || options+=(--keep "$SUBSCRIPTION_IMAGE")
    if python3 "$cleaner" "${options[@]}" >> "$LOG" 2>&1; then
        report_update_progress cleanup 'Очистка старых образов' done
        info 'Старые образы очищены; текущая и предыдущая версии сохранены'
    else
        report_update_progress cleanup 'Очистка образов отложена; обновление завершено' done
        info 'Обновление готово; очистка образов отложена, подробности в журнале'
    fi
}

completion_row() {
    if (($(terminal_width) >= 64)); then
        printf '  %s %s%s%s\n' "$1" "$BOLD" "$2" "$RESET"
    else
        terminal_text "$1" '  ' '  ' "$DIM"
        printf '    %s%s%s\n' "$BOLD" "$2" "$RESET"
    fi
}
completion_summary() {
    local -a details=()
    python3 - "$STATE" "$DOMAIN" "$NODE_DOMAIN" "$PORT" "$PROXY" "$TLS_METHOD" "$CERT_FILE" "$KEY_FILE" > "$WORK/completion-details" <<'PY'
import json,shlex,sys
from pathlib import Path
s=json.load(open(sys.argv[1]));directory=s['directory'];env={}
p=Path(directory)/'.env'
if p.is_file():
 for line in p.read_text().splitlines():
  key,sep,value=line.partition('=')
  if sep and key in {'FRONT_END_DOMAIN','PANEL_DOMAIN','NODE_PORT','SUB_PUBLIC_DOMAIN'}:env[key]=value.strip().strip('"\'')
panel=sys.argv[2] or s.get('panelDomain') or env.get('FRONT_END_DOMAIN') or env.get('PANEL_DOMAIN','')
if panel and not panel.startswith(('http://','https://')):panel='https://'+panel
tls=s.get('tls',{})
subscriptions=s.get('subscriptionUrls',[])
primary=env.get('SUB_PUBLIC_DOMAIN','')
if primary:
 primary=primary if primary.startswith(('http://','https://')) else 'https://'+primary
 subscriptions=[primary]+[url for url in subscriptions[1:] if url!=primary]
files=s.get('composeFiles',[])
setup_command=''
if s.get('component')=='panel' and files and s.get('project') and s.get('mainService'):
 args=['docker','compose','--project-name',s['project'],'--project-directory',directory]
 for file in files:
  args.extend(['-f',file])
 args.extend(['exec','-T',s['mainService'],'node','/opt/app/dist/admin-setup-token.js'])
 setup_command=shlex.join(args)
for value in [directory,panel,sys.argv[3] or s.get('nodeDomain',''),s.get('apiPort') or s.get('nodePort') or s.get('port') or sys.argv[4] or env.get('NODE_PORT',''),s.get('proxy',sys.argv[5]),tls.get('method',sys.argv[6]),tls.get('certificate',sys.argv[7]),tls.get('key',sys.argv[8]),', '.join(files),', '.join(subscriptions),setup_command]:
 print(str(value).replace('\n',' ').replace('\r',' '))
PY
    mapfile -t details < "$WORK/completion-details"
    local directory=${details[0]} url=${details[1]} node_domain=${details[2]} port=${details[3]} proxy=${details[4]} method=${details[5]} certificate=${details[6]} key=${details[7]}
    local heading='Установка завершена'
    case "$ACTION" in upgrade-*) heading='Обновление завершено';; migrate-*) heading='Перенос завершён';; esac
    terminal_section "$heading"
    completion_row 'Компонент:' "$COMPONENT v${COMPONENT_VERSION:-${TAG#v}} · установщик $TAG"
    if [[ $COMPONENT == panel ]]; then
        if [[ -n $url ]]; then completion_row 'Адрес входа:' "$url"
        else completion_row 'Адрес входа:' 'Ваш прежний домен панели'; fi
        if [[ -n ${details[9]} ]]; then
            local -a subscriptions=()
            IFS=',' read -r -a subscriptions <<< "${details[9]}"
            completion_row 'Сайт подписки:' "${subscriptions[0]}"
            if ((${#subscriptions[@]} > 1)); then completion_row 'Дополнительный адрес:' "${subscriptions[1]# }"; fi
        fi
        if [[ $ACTION == install-panel ]]; then
            completion_row 'Администратор:' 'Создайте аккаунт при первом входе'
            completion_row 'Пароль аккаунта:' 'От 24 символов: A–Z, a–z и цифры'
            if [[ -n ${details[10]} ]]; then
                completion_row 'Токен настройки администратора:' 'Если форма запрашивает токен, выполните команду и вставьте полученное значение'
                completion_row 'Команда на сервере:' "${details[10]}"
            fi
            if [[ -f $directory/backup-password.txt && ! -L $directory/backup-password.txt ]]; then
                completion_row 'Пароль резервных копий:' "$(cat "$directory/backup-password.txt")"
                completion_row 'Сохранён в файле:' "$directory/backup-password.txt · доступ только root"
                completion_row 'Резервные копии:' 'Используйте этот пароль для открытия раздела и расшифровки копий; сохраните отдельно от сервера'
            fi
        else completion_row 'Авторизация:' 'Прежние имя пользователя и пароль'; fi
        if [[ $proxy == caddy ]]; then completion_row 'HTTPS:' 'Caddy в Docker'
        else
            completion_row 'HTTPS:' 'Ваш существующий Nginx/Caddy'
            completion_row 'Сертификат:' 'Путь указан в конфигурации вашего proxy; установщик его не меняет'
        fi
        if [[ -n $(managed_subscription_options) ]]; then
            completion_row 'Сайт подписки установлен:' 'Токен только для чтения подписок и оформления'
            completion_row 'Настройки сайта:' "$directory/subscription.env · доступ только root"
            if [[ $proxy == existing ]]; then
                completion_row 'Upstream сайта:' "http://127.0.0.1:$(get subscriptionPort) · для обоих доменов сайта"
                completion_row 'Пример Caddy:' "$directory/Caddyfile · внутри Docker; для системного proxy используйте loopback upstream"
            fi
        fi
    else
        local addresses address
        if addresses=$(server_addresses 2>/dev/null); then
            while IFS= read -r address; do
                completion_row 'Адрес в панели:' "$address"
            done <<< "$addresses"
        else completion_row 'Адрес в панели:' 'Публичный IP этого сервера (не IP панели)'; fi
        completion_row 'API ноды:' "Адрес этого сервера · TCP ${port:-2222}"
        completion_row 'Порт в панели:' "${port:-2222}"
        completion_row 'Подключение:' 'Ноды → создать/редактировать → адрес, порт ноды и профиль'
        completion_row 'SSH:' 'Отдельный порт доступа к серверу; установщик его не меняет'
        [[ -z $node_domain ]] || completion_row 'TLS/XHTTP домен:' "$node_domain"
        local site_mode site_port inbound_port
        site_mode=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSiteMode","selfsteal"))' "$STATE")
        if [[ $site_mode == standalone ]]; then
            site_port=$(get nodeSitePort); inbound_port=$(get nodeInboundPort)
            completion_row 'Публичный HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в панели:' "TCP $inbound_port — задайте этот порт в профиле"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
        elif site_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $site_port ]]; then
            completion_row 'Локальный HTTPS Selfsteal:' "127.0.0.1:$site_port"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
        fi
        if [[ $ACTION == install-node ]]; then completion_row 'Ключ ноды:' "$directory/.env · SECRET_KEY"
        else completion_row 'Ключ ноды:' 'Сохранён из прежнего контейнера · SECRET_KEY в Compose'; fi
    fi
    completion_row 'Карта файлов:' "$directory/FILES.txt (скрытые .env: ls -la)"
    completion_row 'Файл настроек:' "$directory/.env"
    [[ -z ${details[8]:-} ]] || completion_row 'Compose:' "${details[8]}"
    if [[ -n $certificate ]]; then
        completion_row 'Исходный сертификат:' "$certificate"
        completion_row 'Исходный ключ TLS:' "$key"
        completion_row 'Копия сертификата:' "$directory/certs/fullchain.pem"
        completion_row 'Копия ключа TLS:' "$directory/certs/privkey.pem"
        if [[ $COMPONENT == node ]]; then completion_row 'В Xray:' '/var/lib/remnacust/tls/fullchain.pem и /var/lib/remnacust/tls/privkey.pem'; fi
        if [[ $method == existing ]]; then completion_row 'После продления:' "remnacust renew-$COMPONENT-certificate"
        else completion_row 'Продление TLS:' "remnacust-acme-$(get project).timer"; fi
    elif [[ $COMPONENT == panel && $proxy == caddy ]]; then
        completion_row 'Сертификат:' 'Caddy получает и продлевает автоматически; хранилище /data в контейнере caddy'
    fi
    completion_row 'Состояние:' "remnacust status --component $COMPONENT"
    completion_row 'Журнал приложений:' "remnacust logs --component $COMPONENT"
    [[ -z $LOG ]] || completion_row 'Журнал установки:' "$LOG"
    printf '\n'
}
helper_file_copy() {
    python3 - "$HELPER" "$1" "$2" <<'PY'
import importlib.util,sys
spec=importlib.util.spec_from_file_location('installer_runtime',sys.argv[1]);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
m.write(sys.argv[3],m.load(sys.argv[2]))
PY
}
service_action() {
    if [[ $ACTION == uninstall-* ]]; then
        command -v python3 >/dev/null || die 'Для удаления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation; uninstall_component; return
    fi
    if [[ $ACTION != status || -n $COMPONENT ]]; then
        COMPONENT=${COMPONENT:-panel}; assert_not_uninstalled
    fi
    installed_helper; lock_operation
    if [[ $ACTION == status && -z $COMPONENT ]]; then
        local item found=false
        for item in panel node; do if [[ -f $ROOT/registry/$item.json ]]; then STATE="$ROOT/registry/$item.json"; load_state; compose ps --all; found=true; fi; done
        python3 -I "$HELPER_ROOT/subscription_pages.py" list --root "$ROOT" > "$WORK/managed-page-status.json"
        if [[ $(cat "$WORK/managed-page-status.json") != '[]' ]]; then cat "$WORK/managed-page-status.json"; found=true; fi
        $found || info 'Нет зарегистрированных установок'; return 0
    fi
    COMPONENT=${COMPONENT:-panel}; STATE="$ROOT/registry/$COMPONENT.json"
    if [[ ! -f $STATE ]]; then
        IMAGE=discovery-only
        find_existing
    else load_state; fi
    assert_not_uninstalled
    case "$ACTION" in
        status) compose ps --all;;
        check-panel)
            DOMAIN=${DOMAIN:-$(get panelDomain)}
            [[ -n $DOMAIN ]] || die 'Домен не записан в старой установке; укажите check-panel --domain DOMAIN'
            PROXY=$(get proxy)
            TLS_METHOD=$(python3 - "$STATE" <<'PY'
import json,sys
print(json.load(open(sys.argv[1])).get('tls',{}).get('method','auto'))
PY
            )
            if [[ $PROXY == caddy && $TLS_METHOD == auto ]]; then check_dns "$DOMAIN" || return 1; fi
            if [[ $PROXY == caddy && $TLS_METHOD == auto && -n $(managed_subscription_options) ]]; then
                local checked_hosts host; local -a subscription_hosts=()
                checked_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$(managed_subscription_options)") || return 1
                mapfile -t subscription_hosts <<< "$checked_hosts"
                for host in "${subscription_hosts[@]}"; do check_dns "$host" || return 1; done
            fi
            if ! step 'Ожидание HTTPS панели (до 3 минут)' wait_panel_https; then https_diagnostics; return 1; fi
            if ! step 'Проверка HTTPS сайта подписки' wait_subscription_https; then https_diagnostics; return 1; fi
            info "✓ Панель отвечает по HTTPS: https://$DOMAIN";;
        logs) compose logs --tail 100 --no-color "${APPS[@]}" "${EXTRAS[@]}";;
        start)
            mapfile -t START_APPS < <(get runningApplications)
            ((${#START_APPS[@]})) || START_APPS=("${APPS[@]}")
            local extra
            for extra in "${EXTRAS[@]}"; do [[ " ${START_APPS[*]} " == *" $extra "* ]] || START_APPS+=("$extra"); done
            if [[ $COMPONENT == panel && -n $(managed_subscription_options) ]]; then
                [[ " ${START_APPS[*]} " == *' remnawave-subscription-page '* ]] || START_APPS+=(remnawave-subscription-page)
            fi
            if [[ $COMPONENT == panel && -n $(managed_subscription_options) && ! -s $DEPLOY/subscription.env ]]; then
                local -a bootstrap_apps=()
                for extra in "${START_APPS[@]}"; do [[ $extra == remnawave-subscription-page ]] || bootstrap_apps+=("$extra"); done
                local -a START_APPS=("${bootstrap_apps[@]}")
                compose up -d --no-build --pull never "${START_APPS[@]}"
                wait_ready
                step 'Подключение сайта подписки' initialize_subscription_page
            else compose up -d --no-build --pull never "${START_APPS[@]}"; fi
            ;;
        stop) confirm 'Остановить приложения'; compose stop "${APPS[@]}" "${EXTRAS[@]}";;
        restart) confirm 'Перезапустить приложения'; compose restart "${APPS[@]}" "${EXTRAS[@]}";;
        backup-panel)
            docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.before.json"
            IMAGE=$(get image); database_environment; backup_current;;
        restore-panel) restore_panel;;
        renew-node-certificate|renew-panel-certificate) renew_certificate;;
        uninstall-panel|uninstall-node) uninstall_component;;
        *) die 'Неизвестное действие обслуживания';;
    esac
}
uninstall_component() {
    local -a ids=() removed=()
    local snapshot="$ROOT/backups/uninstall-$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    if [[ $COMPONENT == node ]]; then installed_helper || return $?; fi
    docker ps --all --quiet --no-trunc > "$WORK/uninstall-inventory.ids" || die 'Не удалось проверить Docker; удаление не выполнялось'
    mapfile -t ids < "$WORK/uninstall-inventory.ids"
    if ((${#ids[@]})); then docker inspect "${ids[@]}" > "$WORK/uninstall-inventory.json" || die 'Не удалось прочитать контейнеры; повторите удаление'
    else printf '[]' > "$WORK/uninstall-inventory.json"; fi
    python3 - "$WORK/uninstall-inventory.json" "$ROOT/registry/$COMPONENT.json" "$COMPONENT" "$DIRECTORY" "$CONTAINER" "$PROJECT" "$COMPOSE_FILE" "$ROOT" "$WORK" <<'PY'
import json,re,sys
from pathlib import Path
inventory,registry,kind,directory,container,project,compose_file,root,work=sys.argv[1:]
all_containers=json.load(open(inventory));record={};registry_path=Path(registry)
if registry_path.is_symlink():raise SystemExit('Запись установки не должна быть символьной ссылкой')
if registry_path.is_file():
 try:record=json.loads(registry_path.read_text())
 except (ValueError,OSError):record={}
 if not isinstance(record,dict) or record.get('component')!=kind:record={}
def labels(c):return c.get('Config',{}).get('Labels') or {}
def group(c):return labels(c).get('com.docker.compose.project','')
def service(c):return labels(c).get('com.docker.compose.service','')
def image(c):return c.get('Config',{}).get('Image','')
def protected(c):return image(c).split('@')[0].rsplit('/',1)[-1].split(':')[0] in {'caddy','nginx','nginx-proxy','nginx-proxy-manager','traefik','postgres','postgresql','valkey','redis'}
def app(c):
 env=dict(v.split('=',1) for v in c.get('Config',{}).get('Env',[]) if '=' in v)
 return not protected(c) and (service(c)==('remnawave' if kind=='panel' else 'remnanode') or ('remnacust-'+kind) in image(c) or (kind=='panel' and env.get('INSTANCE_TYPE') in {'api','processor','scheduler'}))
def working(c):
 value=labels(c).get('com.docker.compose.project.working_dir','')
 return str(Path(value).resolve()) if value else ''
selector=directory or (str(Path(compose_file).resolve().parent) if compose_file else '')
if selector:selector=str(Path(selector).resolve())
expected='remnacust-'+kind
explicit=[]
if container:
 explicit=[c for c in all_containers if c['Id'].startswith(container) or c.get('Name','').lstrip('/')==container]
 if len(explicit)!=1:raise SystemExit('Контейнер не найден либо идентификатор неоднозначен')
 if not app(explicit[0]) and not (group(explicit[0])==expected or labels(explicit[0]).get('io.remnacust.installer-managed')==kind):raise SystemExit('Указанный контейнер не принадлежит выбранному компоненту')
 project=group(explicit[0]) or ''
 if selector and working(explicit[0])!=selector:raise SystemExit('Указанный каталог не совпадает с контейнером')
elif project:
 explicit=[c for c in all_containers if group(c)==project and (not selector or working(c)==selector)]
elif record.get('project') and (not selector or str(Path(record.get('directory','')).resolve())==selector):
 project=record['project']
 explicit=[c for c in all_containers if group(c)==project]
else:
 candidates=[c for c in all_containers if (not selector or working(c)==selector) and (group(c)==expected or labels(c).get('io.remnacust.installer-managed')==kind or (app(c) and 'remnacust-'+kind in image(c)))]
 projects={group(c) for c in candidates if group(c)}
 if len(projects)>1:raise SystemExit('Найдено несколько установок: укажите --container или --directory')
 project=next(iter(projects),'')
 explicit=candidates
if project:
 peers=[c for c in all_containers if group(c)==project]
 anchors=[c for c in explicit if app(c)]
 same_record=record.get('project')==project
 owned=record.get('ownedServices') if same_record else None
 if owned is not None and (not isinstance(owned,list) or any(not isinstance(v,str) or not v or v.startswith('-') for v in owned)):raise SystemExit('Неверный список собственных сервисов в записи установки')
 if owned is not None:
  selected=[c for c in peers if service(c) in owned or (kind=='node' and service(c)=='node-nginx' and service(c) in record.get('extraServices',[]) and labels(c).get('io.remnacust.installer-managed')=='node')]
 elif project==expected:selected=peers
 else:
  app_images={image(c) for c in anchors}
  selected=[c for c in peers if labels(c).get('io.remnacust.installer-managed')==kind or (app(c) and (image(c) in app_images or service(c) in record.get('applications',[])))]
else:selected=explicit
if not selected and not record and not selector:raise SystemExit('Не найдены контейнеры компонента; укажите --container или --directory')
if any(not re.fullmatch(r'[a-f0-9]{64}',c.get('Id','')) for c in selected):raise SystemExit('Некорректный идентификатор контейнера')
anchor=next((c for c in selected if app(c)),selected[0] if selected else {})
path=selector or (record.get('directory') if record.get('project')==project else '') or working(anchor) or str(Path(root)/kind)
path=str(Path(path).resolve())
if path in {'/','/opt','/usr','/etc','/root'}:raise SystemExit('Небезопасный каталог установки')
files=record.get('composeFiles',[]) if record.get('project')==project else []
if not files:
 files=[str((Path(path)/f).resolve()) for f in labels(anchor).get('com.docker.compose.project.config_files','').split(',') if f]
if compose_file:files=[str(Path(compose_file).resolve())]
state=record.copy() if record.get('project')==project else {}
proxies=[service(c) for c in selected if image(c).split('@')[0].rsplit('/',1)[-1].split(':')[0] in {'caddy','nginx'} and service(c)]
state.update({'schema':1,'component':kind,'directory':path,'project':project or expected,'composeFiles':files,'mainService':state.get('mainService') or service(anchor),'applications':state.get('applications') or list(dict.fromkeys(service(c) for c in selected if app(c) and service(c))),'extraServices':state.get('extraServices',proxies),'image':state.get('image') or image(anchor),'uninstalled':True,'recoverable':False,'reinstallOnly':True})
if 'runningApplications' not in state:state['runningApplications']=list(dict.fromkeys(service(c) for c in selected if c.get('State',{}).get('Running') and service(c) and (app(c) or service(c) in proxies)))
if not state.get('ownedServices'):state['ownedServices']=list(dict.fromkeys(service(c) for c in selected if service(c)))
p=Path(work)
(p/'uninstall-containers.json').write_text(json.dumps(selected,indent=2)+'\n')
(p/'uninstall-state.json').write_text(json.dumps(state,indent=2)+'\n')
(p/'uninstall-targets.ids').write_text(''.join(c['Id']+'\n' for c in selected))
PY
    mapfile -t removed < "$WORK/uninstall-targets.ids"
    info "Будут удалены контейнеры $COMPONENT (${#removed[@]}):"
    python3 - "$WORK/uninstall-containers.json" <<'PY'
import json,sys
for c in json.load(open(sys.argv[1])):print('    '+c.get('Name',c['Id']).lstrip('/'))
PY
    confirm "Удалить контейнеры $COMPONENT. Томы, БД, файлы и сертификаты сохраняются"
    install -d -m 0700 "$snapshot"
    install -m 0600 "$WORK/uninstall-containers.json" "$snapshot/containers.json"
    install -m 0600 "$WORK/uninstall-state.json" "$snapshot/state.json"
    [[ ! -f $ROOT/registry/$COMPONENT.json ]] || install -m 0600 "$ROOT/registry/$COMPONENT.json" "$snapshot/registry.before.json"
    if ((${#removed[@]})); then step 'Удаление найденных контейнеров' remove_container_ids "${removed[@]}"; fi
    python3 - "$WORK/uninstall-state.json" "$snapshot" "$ROOT/registry/$COMPONENT.json" <<'PY'
import json,os,sys
from pathlib import Path
p=Path(sys.argv[1]);s=json.loads(p.read_text());s['uninstallSnapshot']=sys.argv[2]
directory=Path(s['directory'])
if directory.is_dir() and not directory.is_symlink():(directory/'.remnacust-uninstalled').touch(mode=0o600)
target=Path(sys.argv[3]);pending=target.with_suffix('.json.pending')
pending.write_text(json.dumps(s,indent=2)+'\n');pending.chmod(0o600);os.replace(pending,target)
print('Данные и прежний каталог: '+s['directory'])
print('Повторная установка: remnacust install-'+s['component'])
PY
    if [[ $COMPONENT == node ]]; then
        local renewal_project
        node_firewall_cleanup "$WORK/uninstall-state.json" || return $?
        renewal_project=$(python3 -c 'import json,re,sys;p=json.load(open(sys.argv[1]))["project"];assert re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,62}",p);print(p)' "$WORK/uninstall-state.json") || return $?
        if [[ -f /etc/systemd/system/remnacust-acme-$renewal_project.timer && ! -L /etc/systemd/system/remnacust-acme-$renewal_project.timer ]]; then
            systemctl disable --now "remnacust-acme-$renewal_project.timer" || return $?
        fi
    fi
    info "$COMPONENT удалён. Копия описаний контейнеров: $snapshot"
}
remove_container_ids() {
    # IDs are immutable; never remove by a name that another process can reuse.
    docker stop --time 30 "$@" || true
    docker rm --force "$@" || true
    docker ps --all --quiet --no-trunc > "$WORK/uninstall-after.ids" || return 1
    python3 - "$WORK/uninstall-after.ids" "$@" <<'PY'
import sys
remaining=set(open(sys.argv[1]).read().splitlines()).intersection(sys.argv[2:])
if remaining:raise SystemExit('Docker не удалил все выбранные контейнеры; данные и запись установки сохранены')
PY
}
restore_panel() {
    [[ -n $BACKUP && -d $BACKUP && ! -L $BACKUP ]] || die 'Укажите --backup с каталогом копии'
    local requested; requested=$(realpath "$BACKUP")
    helper verify-backup --directory "$requested"
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.before.json"
    IMAGE=$(python3 - "$WORK/container.before.json" <<'PY'
import json,re,sys
image=json.load(open(sys.argv[1]))[0]['Image']
if not re.fullmatch(r'sha256:[a-f0-9]{64}',image):raise SystemExit('Не определён установленный образ панели')
print(image)
PY
    )
    helper_file_copy "$STATE" "$WORK/restore-current-state.json"
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/restore-current-compose.json"
    compose --profile '*' config --no-env-resolution --format json > "$WORK/restore-environment-paths.json"
    compose --profile '*' config --format json > "$WORK/restore-current-effective.json"
    helper plan-panel-data-restore --source "$WORK/restore-current-compose.json" --state "$WORK/restore-current-state.json" \
        --roles "$WORK/restore-current-effective.json" --environment-source "$WORK/restore-environment-paths.json" \
        --current-inspect "$WORK/container.before.json" --directory "$requested" --image "$IMAGE" \
        --plan "$WORK/panel-restore-plan.json" --target "$WORK/panel-restore-compose.json"
    docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/panel-restore-compose.json" --profile '*' config --quiet
    confirm "Восстановить данные и ключи из $requested; установленная версия и подключения сохранятся"
    database_environment; check_writers
    backup_current; info "Копия текущей БД перед восстановлением: $BACKUP"
    compose stop "${APPS[@]}"
    # Do not start an old panel against a partially restored database on failure.
    CHANGED=true; DB_CHANGED=true; trap recover ERR
    helper validate-panel-data-restore --source "$WORK/panel-restore-plan.json"
    python3 - "$WORK/panel-restore-plan.json" "$WORK/database.env" <<'PY'
import json,pathlib,sys
values=json.load(open(sys.argv[1]))['database']
if set(values)!={'DATABASE_URL','APP_SECRET'} or any('\n' in v or '\r' in v for v in values.values()):raise SystemExit('Некорректные данные восстановления')
pathlib.Path(sys.argv[2]).write_text(''.join(k+'='+v+'\n' for k,v in values.items()))
PY
    RESTORE_DUMP="$requested/database.dump"
    step 'Восстановление схемы и данных одной транзакцией' restore_dump
    # Persist the restored signing identity even if a later migration fails.
    # Creating the API container stopped makes the next backup/restore inspect
    # the correct key without publishing an API or starting dependent services.
    helper commit-panel-data-restore --source "$WORK/panel-restore-plan.json" --state "$WORK/panel-restored-state.json"
    STATE="$WORK/panel-restored-state.json"; load_state
    helper_file_copy "$STATE" "$ROOT/registry/panel.json"
    compose up --no-start --no-deps --no-build --pull never "$(get mainService)"
    refresh_restored_update_identity
    step 'Совместимость восстановленной базы' docker run --rm --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" dist/database-compatibility.js --apply
    step 'Защита резервов после восстановления' quarantine_restored_quotas
    refresh_restored_subscription_page
    load_restore_apps
    if ((${#START_APPS[@]})); then
        compose up -d --no-deps --no-build --pull never "${START_APPS[@]}"
        step 'Проверка восстановленной панели' wait_ready
    else
        info 'База восстановлена; приложения остаются остановленными'
    fi
    BACKUP=$requested
    if [[ -f $BACKUP/fingerprints.json ]]; then step 'Проверка данных восстановленной панели' verify_database; fi
    helper_file_copy "$STATE" "$ROOT/registry/panel.json"; CHANGED=false; trap - ERR
    info 'Копия восстановлена'
}


refresh_restored_update_identity() {
    [[ -e $ROOT/update-agent.json || -L $ROOT/update-agent.json ]] || return 0
    local script="${HELPER%/*}/update-agent.py"
    [[ -f $script ]] || die 'Не найден помощник обновления панели'
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.restored.json"
    python3 "$script" --root "$ROOT" restore-identity --inspect "$WORK/container.restored.json"
}

refresh_restored_subscription_page() {
    local count script token_uuid
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1])).get("subscriptionServices",[])))' "$WORK/panel-restore-plan.json")
    [[ $count != 0 ]] || return 0
    script="${HELPER%/*}/subscription.cjs"
    [[ -f $script ]] || die 'Не найден помощник настройки сайта подписки'
    token_uuid=$(get subscriptionTokenUuid)
    # Credential stdout must never enter the operation log. Provisioning honors
    # token expiry/scope revocations and does not start the page or API.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" --entrypoint node "$IMAGE" - \
        < "$script" > "$WORK/subscription-token.txt"
    chmod 600 "$WORK/subscription-token.txt"
    helper restore-panel-subscription-token --plan "$WORK/panel-restore-plan.json" --source "$WORK/subscription-token.txt"
    rm -f -- "$WORK/subscription-token.txt"
}

quarantine_restored_quotas() {
    # Called with all panel writers stopped, after migration and before start.
    # Existing node reserves keep working; restored SQL cannot mint fresh credit.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" - <<'JS'
const {spawnSync}=require('node:child_process');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const sql="DO $$ BEGIN IF to_regprocedure('public.xera_quarantine_restored_quotas()') IS NOT NULL THEN PERFORM public.xera_quarantine_restored_quotas(); END IF; END $$";
const result=spawnSync('psql',['--quiet','--set','ON_ERROR_STOP=on','-c',sql],{env,stdio:'inherit'});process.exit(result.status??1);
JS
}
restore_dump() {
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --mount "type=bind,src=$RESTORE_DUMP,dst=/tmp/database.dump,readonly" --entrypoint node "$IMAGE" - <<'JS'
const {spawnSync,spawn}=require('node:child_process'),fs=require('node:fs');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const schemas=spawnSync('psql',['-At','-c',"SELECT count(*) FROM pg_namespace WHERE nspname !~ '^pg_' AND nspname NOT IN ('public','information_schema')"],{env,encoding:'utf8'});
if(schemas.status!==0||schemas.stdout.trim()!=='0'){console.error('Automatic restore requires a dedicated database with only the public user schema');process.exit(1)}
const sql='/tmp/restore.sql';const generated=spawnSync('pg_restore',['--file',sql,'/tmp/database.dump'],{env,stdio:'inherit'});
if(generated.status!==0)process.exit(generated.status??1);
const fd=fs.openSync(sql,'r'),head=Buffer.alloc(65536),count=fs.readSync(fd,head,0,head.length,0);fs.closeSync(fd);const prefix=head.subarray(0,count).toString('utf8');
const create=/^CREATE SCHEMA (?:public|"public");$/m.test(prefix)?'':'CREATE SCHEMA public;\n';
const child=spawn('psql',['--quiet','--set','ON_ERROR_STOP=on'],{env,stdio:['pipe','inherit','inherit']});
child.on('error',()=>process.exit(1));child.stdin.on('error',()=>{});
child.stdin.write('BEGIN;\nDROP SCHEMA public CASCADE;\n'+create);
const input=fs.createReadStream(sql);input.on('error',()=>{child.stdin.destroy();process.exitCode=1});
input.pipe(child.stdin,{end:false});input.on('end',()=>child.stdin.end('\nCOMMIT;\n'));
child.on('close',code=>process.exit(code??1));
JS
}

renew_certificate() {
    local domain certificate key
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    local -a tls_paths=()
    domain=$(get nodeDomain); [[ $COMPONENT != panel ]] || domain=$(get panelDomain)
    [[ -n $domain ]] || die 'У этой установки нет управляемого сертификата'
    if [[ -n ${RENEWED_LINEAGE:-} ]]; then
        [[ $(python3 - "$STATE" <<'PY'
import json,sys
print(json.load(open(sys.argv[1])).get('uninstalled',False))
PY
        ) != True ]] || return 0
    fi
    if ! tls_helper paths --state "$STATE" > "$WORK/tls-paths"; then
        # Compatibility with node certificates installed before TLS metadata was introduced.
        [[ $COMPONENT == node ]] || die 'Caddy панели сам продлевает автоматический сертификат'
        certificate="/etc/letsencrypt/live/$domain/fullchain.pem"; key="/etc/letsencrypt/live/$domain/privkey.pem"
    else
        mapfile -t tls_paths < "$WORK/tls-paths"; certificate=${tls_paths[0]}; key=${tls_paths[1]}
    fi
    if [[ -n ${RENEWED_LINEAGE:-} && $(realpath -m "$RENEWED_LINEAGE") != $(realpath -m "$(dirname "$certificate")") ]]; then return 0; fi
    tls_helper copy --domain "$domain" --certificate "$certificate" --key "$key" --directory "$DEPLOY" "${subscription_options[@]}"
    if [[ $COMPONENT == panel ]]; then
        compose exec -T caddy caddy reload --force --config /etc/caddy/Caddyfile --adapter caddyfile
        info 'Сертификат обновлён; Caddy перечитал конфигурацию'
    else compose restart "${EXTRAS[@]}" "${APPS[@]}"; info 'Сертификат обновлён; Nginx и нода перезапущены'; fi
}
migrate_marzban() {
    prepare_host; lock_operation; release_source
    [[ -n $MARZBAN_URL ]] || MARZBAN_URL=$(ask_required 'URL Marzban (https://...)')
    [[ -n $DESTINATION_URL ]] || DESTINATION_URL=$(ask_required 'URL установленной Remnacust (https://...)')
    [[ -n $INTERNAL_SQUAD ]] || INTERNAL_SQUAD=$(ask_required 'UUID внутреннего сквада в Remnacust')
    local output; output="$ROOT/backups/marzban-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    local -a args=(--source-url "$MARZBAN_URL" --destination-url "$DESTINATION_URL" --internal-squad "$INTERNAL_SQUAD" --quota-mode "$QUOTA_MODE" --output "$output")
    $YES && args+=(--yes); $DRY_RUN && args+=(--dry-run); $PRESERVE_SUBHASH && args+=(--preserve-subhash)
    python3 "$HELPER_ROOT/marzban.py" "${args[@]}"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi

# REMNACUST_HELPERS_V1
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixpz2OwZWmyyTbJnNObQ2EJVgSw1gIJRANlUmxG2tXvvjfDG9S/Y+4j7
# DATA B2Svda31WtJf6P5He175qiqQ7JE1jl2rbQ0BVFbmyZMnzztPHh7s7R+d7n/v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3zBbBHIb83r/Pf58fvfJ3nz/fPzn2P98/2j/ZPfRfvvrs8GDPP2TK8L6M51mSTv2Nur/l/0kwXQbzW7/dbHc9by+d3c6Ty6uF
# DATA X92r0W/+STyZBjfBdez/8GqxmGXbT55cJour5bARppMnc/X0R97+dTy/Taexn2T+LJ5PksUijvxF6ofQqR9MIz9KssU8GS4XsQ9t
# DATA h8EimeDDJM68dOQvruDFcRLG0yz2ozRcTuLpou5Dcz+8CqaXyfTSTxbY+zRd+MF4nN7EUcPzfPn3ch4Hk+E49ryzq9gnNIxG8Tz1
# DATA P4+n8TwY+y+XQ+jeP5QhoKPAH83juE4QjuPRQg8/Sudelo4WN8E8JtDTxVU8918n0yjzAdabdP46q/vZLA6TURICMLd+FGfJ5ZSn
# DATA DJ0s57EXpilgAuYJ2L4BpMEcYxhsMllOk8Wtn0z5hwBGhE6n8QL79bN4Dujx1fgNnpCAliFs/iTNFn4JgLN5EC4QHobQx6cKLg/g
# DATA WgSvoflNcOvfpss5zT5KJwhxdqV6ImTHBBl10vD9z24B6uliHmSLuocvlqOUx0umi3gaMR4ugbYC+B7nx/MK4wEOkSqQMgnFAUwm
# DATA vZwHk/V16GiCgCNOkQSA6IIEWmF3ZpkQL9hJssj8JeAwA8R9dRUD5mNcqOA19oqvaMTV8RG+Oo+BUOZIYDCUAFlHMvNmc5gaYOD4
# DATA gUnbi29gXVwFC5y5d4X7BzFqYdzaDbwJCvD5VcHP/JJJEnqY+MkIuwR6yq5qdT0EzCGMk2t8eTkPscsIiGoOxDX1L+MF7Rx60buB
# DATA BYGv1qvYxlp1PTy8Doj0AbaQocNOpkCnNx7BKQsEGwHh1N29nqY3ut8oxT4z7Bnwi2vyLL6Ox7gvMn4Fh7iPpmCURRwumIKIOWUe
# DATA b6YbINtFDCzJr7ZqfpDBoi9oLzMLS6fOdBjKarsGM4Hl9hBC4jmKIdxcJeGVfwlIzAj8cXwJ4BAry4hhCi+rW0vnQZ9PaENGyejW
# DATA GQ+mugt7GTZOhAx2CNMbAQIBjRGQ2zRCckN6JVqtaMpIGC1eMoGJX8fIBDMgqQg3FrRfxPNpwAxUbxUcVdaijqsM3289RQ83CdDm
# DATA DHhjhCMBPwWIJkD210EyDoBd0r5h7hFZK5N6yTRM57MU2BdugBfB9NZuUKBV/N9VHMxh88M2ALR4MXSwnAeX8HXIqJnH2XK8wIlb
# DATA nBE6/wJYOUyonuOIZm8D5BGup8siszovIHcLSLr1RzArXiec4zBdLhpaHKyQAyyrEMevaUl4LRMYUHBMkxnHCwKccM0dBCFsiww3
# DATA BbZRbBtJE4b1cUIA2TgOMpZcmWdvzUVqddX4AJmlOY0jfGC9WOYQ8RAisyVQM2KS0BSbadlgMDVkhhw8AUxLKVieA2S5f7FMAM/0
# DATA jJcOyQbZdE5sASRIuEmkmInFjkYuIAq/8+V0KridK8x4tC34FWAS3DnAcoZtgGSBkmUZliw9i+tWh3XxAmkGOOL1SpDmubu6bPbi
# DATA mgoSGHjvPuBxl0/9dBzB1EVEgz4Ba4KyANrfv55IWTRydsW7hJuDYAoyR6YAXOlkhu38LJnAUs39yzQYZ4QRoIokg5kCZPA2MAwD
# DATA CalKGtEyBwXTy0NWr+T7VZB5TLC4gZHNr35RmKXaO/AajYiruAThj6LKaHNC3sCEwgQlAbyUsegH3pgsiI0hF0LmCj1Y/FXtPsZ6
# DATA yJrUKEXdDzvdP3lx6u8ePfP3jo+eHZwdHB+del6z4T8DTjvljqHZ2pnF5ddY2NMSq9ltqPk9uAGxN60jrwE7zkDcxwHAr8XO+jgB
# DATA 8T8ObkS8BbMZ7c+cCukpFRJ3KSx2Fk8SRMcyxI01CbLXAnoMii2xdhtyZMZ6ROLitAUF3xGvATFHT0Hu+/sBDCVNWP2NItjStNqZ
# DATA vwYibw1arckLcbZGqF/DVQMVAMTQGrHYIUqiKIEdvoT5o5KQzi+DafKzQCH8LPXXWCBCFwwZI0kZA6M5CDpU16JgRqo8fpmB7FAL
# DATA ge94KO+AoWdXxCOIAbHoUALeiOa6YBcwzhJEmDnyhakXvwGtmN5jBmLJIQIOUCE7NhDArQ2+JjB5INvGCTJ4fAWB509rw4CF0xoN
# DATA bLciDWAtBCk+hxb4y5ogIk4EXBBtUz2iLLTVOfXtiSIjjwXBwGRnwSUI5yKOIyIQUrjY7AARxWJBhJNnY+4mXY4jVlpR64mAzYcL
# DATA IFmAQmkvCXwdJ0pbgIUZ4UqQbiKkhlQO+xNbmPWBTVD34zdhDIscv4nD5UJsONzVHjI00KCQfER9YvELKvd1wEoxrtdLmScSAagk
# DATA 4yWwRc0pPIdTVGmyqZHBNtsAXVlJeK36iKhh3s/6IQpO1B1AdQGDh7RyWiq0q66BpaCszMBuGI9lHQBD13Ge0HF/4k5H2plZEyCO
# DATA EE9xcOnYQ7LHXpXhkM61Ks9mASpfsdhVZN4pYzIg1RH6nKfLyyvg/xqjIpJ5vUEG+GC6TbNRLBKblVgxpBl+wAtLMj3Kdczd0w+j
# DATA AGQ44Ho2Dm6BVezOcFLzBJfpkLTkoxTMTmAZSn2I3yyQOGi+ZDXIwgU83hT5CeEbOpokU/gGJHadkHT2RnGw0OYTqvZ6ZNjdgTW2
# DATA IbUpja9VfG8BC8SCXXAULES9oGmDfJ2jYXpLckdxHL8qxCp0YU9CXkjE3hMVJ1IWmGKrGbFIxin1Qf0adqwECUN6BYYSyqEERC0v
# DATA i68cIYZtH4zQ7rPWAeRoRlZBAMNmxDNpkqiyBSRdYJ1nxIyNfAk82K3LOpvVjHFYGDQnmblQT5M4XmQ8fjiHp3NWcFoN/5TVuD3Q
# DATA hESar1ma3Rob3w4bYoGPdjVwNng8cXg7OTF4O9qblLZBskAxdDz8aUxcG7s3u2qaTtdFLVOdBhazPV0EyLAi/0Chy7xsoZD3ITPh
# DATA hJ6BTZiESTD2MtVDhEoEa2UBbsn0EmQcqs/SIPOHaQT7KC3aLXqgTGnpjAPEPm73cIkKnJhsE0TCGKzvJZhKqLPGYgBmZLvBviDr
# DATA J5ik0M6ywHDSxE+Fragu1Pqc3ma4vofJcB4gI1tjaSic2CgNsje1yBBZ6mlZSq2QhEDpS8exUHw1qCHq5O1IoWAKiwL8QNYGuFv4
# DATA Orhkxv4i+CmgYA+YVDrVrj3WI4UXGRUABqDmntWc9vawxso7UPmU9Spmp8oM0ACLvw0QWRgXtzyQGejTLMICv0g2tFwMHGgQuq3I
# DATA oawgRJQBQfLDmDyIB6DmXW8tB8WaEA1utRQGfQNwCaHCxsCmqJkBwwFkhuolr/oazP94jIx9GgHzyGiNGTWgioKUUzhQ1qEYa7gC
# DATA 3NirJkgGtzWUwjxBZtguVYBNltVZE8Hhk3E8Zzpk+w70VOMi5Hawh8yW5b0GDGBh3sM+cXMLfe6lwBqyWcqeEGYwDiNJ3B6JpARF
# DATA 47GXNy6ncaycjqS6L2LEMGzW8VhIZ8RQmpkSc64RWGTWWoORQyu13To8USZ3wiZwyNmCPCXkG03H0CxFm05rCo5nYwFqWcxkrnac
# DATA 6raSefnNSijliYzXZ8v5DHtepCkr3PIAbVrjxkFnqPLIKcpVrhNLyQSsAkUgMtnkdkHGPemZl91NydDCrJ4jeb4JcFPU/bJ19LTA
# DATA t9QHbZT5o2RMelSWhijHI96sspr8UNydgnb2L8b5rcVe6wiEl6CNwwy302DCfhFvnExfI89eDjVqlC6gdf+VXnxxetQ9JUSH6LNf
# DATA JBPUPaJgESgviRimZMIyKYzAQgVLaXETx1NGsmfDYHnsAbuZg17eHmVYJRp3KEir+cqTOs889LrOY7UJ/GC5SAFgmR5bXsWRneE8
# DATA Hu4+SNxtmud42omZBRM9q3bD/yzIgCO91MYHGou7YP2xV9e/pFhBVKIuETGqx0plQz8CypiCx/el8oUimikkATO4Ttk8UZob09MC
# DATA yc+z/BDYfBIvlF9FjR+/QfsmQS01AE0BHRjkj15Ox8kkwT5cP7HiKUXrTkxQME9AV+f1UP4vtImMrUhmqXwn/6kFDsk+9vRKT+zL
# DATA mpKfkQQKCjr4kC2SBdgErHmbzvPzAzE9TW/ABL5k5/fckzVBP2+QcCBAO4pxX1wHY5bKmUHp8Na1/mB5vwaTElVitG3qhBbR+tl4
# DATA dYDKTAwBTFgMv7Aire1W22EE4m6MGlEgK6FCdwThDfqZJEyEfgQgGQrjKGhEQc8NLj6aTFNYliLBMPfFEOVVcC1+ygkba67uCtbD
# DATA eJnBMozZrgC4iI8rfyhFX5DTAT9MxsxvsZ3xfyIzFseQRacqTIMewFvChafoP8sbDLgdtUlHrhXkVvOEdTKRC4xhT8w/Ylh63Ygy
# DATA SNpcLbVT3AEyt2ieTNWfLDMUcrgyNiZgQ9ACDeOrYDyqy+6mn9jXkKCblr2BCEqdtjHNjaYOiLhKhuTCALTThlGGPHvBOHTmUY96
# DATA GnFkJg6Uk4k/OiGfPK/XVTJjwQNvNjD2rbAmLg3onck9TObhcoJ6P2r0TngbKQQ1dPF5xg6FEnOBeaO30vdPSUEUJ6kbxX6KnhYS
# DATA Ia2mh4RFUQVAOAbesmB+C+BtNJCDYCQM33/FQSM2vk94qz5H1OyCfFrfI4CvUX2EPg9pIx6lzrKh6ATiGKJcBs020mIeNaTRKGYP
# DATA AAx3NU3H6SWKD7AgAwoxGPxYbh/Y7v5oOQbpPSaKgcleyr6Q9mj4gNLVaimh89XBy2OLYSzmYPdDnxEYrxzuaTf9Z4CCyRBeb21t
# DATA 9XA3ecr/TS5WRRyKSGN0BzGKQgcJMCRKcTUHHRzmjUXcwOWQdY6yBogGnKpEA2G5yHoAoh8mIDnygzgY89VovusW4dCM/Spae4x2
# DATA ZqOgpM7DhEhFGHGJUCTiRdmMaivoofmtyQKQnXpZOA6SCc2EAvQLEVQkvnyTpgAIdpzttklFNiBr4PBzPEWuSgYjsHJUtW2FlnSR
# DATA Om9z4qbJnGkMdmtFkCkz09gsLJlXjk1Yu07DN/v1S5VMsscOMyN1ZGVz2SZqUiKRK5mjwLBA0fHThKNpiDjYJslyUs6ap9kMzPp0
# DATA mY0p18Wz3FTwi8R4kKZj9MJLSsy9zqyn3us4nuFqofcaNyv/zoxFK32umoQKz/TWQy+JUkiudcQlEjsdg0lzpXQL4+mbQAWTUXQP
# DATA AIK/YAgWasjRN0CP8qk9JTAuaeOAoWbiByt8XNAqVZ5q18+tl5FTIHAQSshAipqm8hnFj0GqvSSoOnhqC2A/FPiH3Tebpcjs5sYN
# DATA KEkGHF5C1XYUo/7btcnshdLkRAeWPKoSerO99wWlVHSLvNtLW9WJaIXOS+JdUS4vm14VY4g9rRCoRe2U0aoErWIJvIwkP8MIrm3P
# DATA C2qkpLI/D8V6CIi6tVyHpaRIaBYkeYl4bIAO2P2DocVrzD2JMKPA84bfagzKADNhyjJTgfeALYmZ8rmt4MbrKxVYrDzyBAn0mWQr
# DATA mAdo5Cik4mKtrdgaazCxsMZ6Js5JaaXE/IGtzbVFa/nTitE6ifGhLxDa+Byjh9GA5tMsizMVlA1MVMt6+QZkMHu7MVDOG7tu77Kc
# DATA 6NY8wANEEcqA2RIx1RU/IEhtYSDGleRbkS1Zh2W5DObRGCPoqC2jd/sKtwM6zMkRGEd5w4Mj8NM0Zz/ZeFNWplHIboJb9h5aXhVQ
# DATA 88EkSZC4WL5aHUrKFGVhZTEAy1xZWHzETqmo5h9Ywu4qyO4JhgBmiOewzsvhCW9lWOQp4kL8QI7oyY9ie46J3NkOUiP4K0dgScvR
# DATA Bu0lIBOFtGbSyslDzs48LdtdnYepg3Gs8CRRsSieYVbfdKEC166TiBN8QLuecuiGFB0nQclRTIgruz0AYEPyt6uIpXK6sHowwWgH
# DATA SgHtN6+jYYcmKYaJr9PxciJ5INkixawjfOaEB5X4tsK9U28tuLxEssU4aqIgNSiiyS8yJ3NJiWmB3FPuTValSDByFgkA4Cg6aaH/
# DATA iqQqesMYNjuiRHxTJsIuximbHBgOmpJpVbZ8FDGH/1czMh7HMFhyCp7ZeMhhbIlvopFGvquOgHJ6tiQ8AvVChOBzWJpSCei6Mkpc
# DATA uVpuMavxjNzKgMci4rsrxZcVYJvANgS6WccMN+Jmpf6q3GB5FYRpaRobcQgsRgThnh4r5+AmUQ7GCcgM0qsouHZ1m5GuytJ84VWN
# DATA x9h6WkKXtbok+QTTRGfMeeXOt+QN6xWBHy3n7NVSPXNnXgh8KZ1w5J7ok7ylKp2OuAxnfLIg/jebY+DdzNGSnrJuVveJh7MOBtIT
# DATA hDzuB0w0vI2DOTtOrSaZZ/mAlHo3Y3lDhAzGO2HCUvvYucOOBQIfhD6GVDByIMaekrsibFXam4UZiR1S3qlnlNr7vKUsk+1F4OQD
# DATA hkK0m5Uuv3r5enuMWP/R611XcUjSnUHuTlKOtIuXBrZRlk4lkYODy2ostGPsyEGSecbTpJVSohjMsjWpdKKYr6JmVHYLaYQB6n+i
# DATA +LNOJTRqcUbXmrOXR/IjrIVx6QyhsrMUywBTWpXKuSVjMFMuG3bBpmEYZKQvsdmH4WmMCaDxjr+RluQpb62Vph2Vg8wyT28Gbat5
# DATA 8nSoVLXekDWWFRt3KLYObUleB0EzxzfI6w0aBaC/eomWP20VpgzGeY0VPMaW8fe6CZLlCyq2Cvv+g1uVoGJ+5IFphb3Rcs4+Nl5p
# DATA dtFqDUZUcN+yIR+kp5w1aaGFkik4WEsQUOhuVsL2sgI91leSiSc5cbw9dQamkHGVPSu8n4lHIYqNN+S25nF+KzOnzEa1JDlZ3mJL
# DATA HrJJiwZIMvVCYJSWNxVkPuhfWrBbM8sC6vFGJdqOEg6seSs2wImj0N+YTFxQaDNKFSl/tS60jhAqV6B9Msa25dxMdGDliqWbiG6G
# DATA FMpx2Myxy1DziFfugiX5z2ZxPF9fpOv4lxOhdOqbwiadBUimbF1zcCymFAvGU0lsuCxe5vrK5phczZxxRAxdlkNitzrhmHaBODjE
# DATA QrW2eSSnCFAXJ74PRGK55SywUCNHt73tGkgkJoFT1D6F8k2DJO8EoYF36W041AHdyI0vFJiYTsRBBzVaOSjb1ggQS2JS1ly2nLAy
# DATA T02UQaEzfbwFnvmiOcNSkEmKtk8Me8ZOGsFsE1vmqcYg54IJSMO6lyKxwnOwYCMVzMmMlFIRVB34JcE55t7MGQjy0aIBDpscs/8w
# DATA YQ6VcXgPNcpkKvuKkwXVtJiV5Cdb96J0OVyMlmPOzze+eFiYdHzNWB4F15xiTxpBQMzxeS6HSGsPWqxQtpKVZITmRd1fcxDlZBJ7
# DATA i9sZ6WspZ5ABcelUGiDOcBzw5lew+66Rr6KoSznDF+cH93kStDECOvNmkk5yTT0wgpcKSl6i+A06t0k6ETHP2EMOgNNhFjn5goBh
# DATA lo1W6UrRnoNcLZbVB5njuP0WAWXeeEaWozCOlqjRMqrQw6oHYHCXU+qaZDj+AuNJqh555kkLQBojtx87m2JJ3rNO8dBcPG/tgHNX
# DATA 2Aw9IN5En1WKjL3BrPy4CUwqjbI6UkYYR+gur2MOwFU6lwxt/3V8y8hlVpeYvhVrJQRL8gyZ6pwzUzz9kJX4EFQ+mgMgch+v5GgN
# DATA HSrLVutfsQMeelu8bImpenFemEjwDWz0JbKC5ZQ4qKimzskNZlie4pB4oi3l1D1YLgw+MBNgVwzPi9NTKNQ3jMmYdqMkSDdDTPXA
# DATA g1qwegcjJ7A0LTBJ23GpmL1YWzgYB7rsvJSRHMZjE8zGrcmOsbTxMFyitZR5OqzHoi9QQ1m7UHInRrZvEbs0dOk5a4nJHZJPbMk1
# DATA raJJhtEsXizxkKvSKz22Wilpo1rqKHQhzEglhG+gxf5MEm1XaHw8b9cbrJBKDrphbNudnpxGW7XD8MDrcqGOlhkfsPamkN/ES/DE
# DATA Lgs1XOtpyiFRS7eDtxd0UJWDJajE3do7K0eRckiKtWcH45S6phOubBelR1QnHbLcODl+UZPUHRt6y+JZNfFihlrg5bpQO8zuThnW
# DATA qBlSEraKqhA5L2fokuUsAYmL0H41W0ZjYW5NRJ8YFKqqCyF5BeRoWk4e6hRFhDZfAk9p+KLARzE5JW6u4mkhQINMKh6PdEqBCvJF
# DATA yMdiTgoiOWWOx1lamhoIYLlO0jGigye3HHPKGjLrRRpidt9IxLDJKgvCeZpldkeUrHDPPmCOsHKVldZLTi87Fli6cfgUDr2sfRTq
# DATA SJ2njukD3uisskQX/Fy+7OpkWS+fOiZ2J42urD9gz8QLUQUEbeQGAQY0gRwjilhOMbhAgWh0AkoqgFhPgKt+w981cY2zmB2Wa9Zv
# DATA JlSAh57msZ1+gtQtecIF96GOuAxvVU4KnyDgI22UazeN+YDLPFbCzgSmGl45EHJyTGI3EqVRKQQcRVIBBFIdgQtw9gQf5cJcKba3
# DATA QVXmoyN2krbtVHLyEjwlSDlkw362wvkezOsiQzoohd1jr7LKzrazR3U0k91v+ET2HqnvJjLjKUaeqvO53DcHfUqwoCoCXKIiwkn7
# DATA XiFVAhPIWPCoaZfPYEVqCLuSypJEcBKBHFDngxfANiepJI6UD6JivMFCjuMgeyMXDQa5GWkeOfyrK2hEUKf8WiZfVSIx6Y2AAe+h
# DATA 0QaWE1rjbHHcqAnmMpwbNZMkR04SbwX4yCGEGdYlvioeDrKR3GiPm3lGYThVmoA8rqVZEGY0yl5a4BLS2QuV+qVKXqR4bkhxW5u4
# DATA +ZCJJIFhTgfAWQKeXkPKjBdV2YggA9EVHfOlZDNaONV37V4m4abr0CMOLDyTpByyHFUiAsaMMI5Eh0ISpTRov5JK4S0L92d+q0vM
# DATA s9XLj/0U9Ul09J/oY5RkmsyvtaAyB1UsFzCHr3TaB1hohB6gdu3az7TCb/Lt5soHWIhXehKvVBFNRjOHuFC3CNiQThYMcVjDLa4z
# DATA vIAetE3lSFhYsctkqo1WQ5nQiTk5ys/KTBiy2TT8Qzw/On9N/NKzsHFDR9Ayy8unnSoMQKBLmDD4UQ0WQBZTzqKxk4LEHy6s8kdQ
# DATA /Zdgwh84+J3OLYxrW1sByQPENUyQGzPSMICBRJTLGJuDSYLT4Qw9MSPIXT8BGsKnPHLdNGXzUPQ5wkXG441sCsKg8GTqpIoZyCk7
# DATA wAY9WHgGwbdudgPy2MyZnl9Vp0JzSwU8scY7iSvSkMcAjxIsJyJ2CQxL286pkagxUD6faSNSj5NgSvvUh2JBsUkp/9pj4VQ6Yclq
# DATA Z/6US8XKZ1iQpEVHAmhkyJHWxCHu6VRGUkpwxrKn0NZXERedNWpc20okumlsEeWxiYmiZHLCKeJsowSyzcvSbSyxujJzK2DTTqmI
# DATA oDMWJ2JYrchHRn1MZ6RQoyjUf9LwebpD3+qQ9IGyIgR8FMPJ57UVNktul4kEQ4buzK1QtX3q06pW5carKWWrBGq0syj7OlvCFruW
# DATA hJVV8Bt/AgHLqmla4nZZpcvTbD1SqUmm63QynZJlH72pUwoFIIDwLw6AAtm6tQ14M8jrZOgJMWG0LiR68gpBB0e5Fa18t5CAZO2d
# DATA NL+b6koJklRrCamag6FWso/Sk3RpDORwC6UyG7X9qcfWOpKnHWmQyYrFD6IAoN1skDmRTNlvYLIg6NyUPuNg6gPl1kyOG9P4KNYy
# DATA UH01BRVT29B+RYUS5gGMyTrpwMa4Hs2T0bha2nWaiEVIeWHueaCFgB/b5ZXsEh5qp9sxfmIhC6vOSPHoTsx+EHQ/BfBsduWwqxY6
# DATA KL6wUqJI1caMPi4DRkZyqUq3EL117ulSbRzXtFzJeYXNJz8OeQHYUK15WmnkIK14bsnpBYbFuFTvc84Agc0+SqYuCt2DKOa8KtJr
# DATA wEfc6ybHSDr3pHMsXETbGjfOSGKF3NagA5gQFSewdBLy/GKZMj7U2mv6EWkpo4WsA50gEPJ8AVZoSjh3jsw8CoWehUJrRoUJqTdo
# DATA HkmcWTPxHp6JVHRKWBsYJXPM/0gmsTYcjEATDgNdr6QXdeaTNcyasbm8PLgmVT5cSsjP9Kqxu2Fj15N8CQBnpk1cBgrdb4Yv4LPC
# DATA 7nKdLdrxZvYj4ktvL3TOSp0I1JjIgtKIUGkQegCaJs6luI9ZztrQUF/kM9NjR5LKsLAX2lr/unVEy/8L0JXIgkx13QqsHOSUK1SR
# DATA f6MBOrm4qL943laDvHMzOmaDeY2iakpg7ws+e+Wk+KvcQTtsEYRcwiF3JgoEI6d9KCDRMsDTaHaSiHVGb3caArcMOCFZ1+8optyR
# DATA p53UYYkPBCr0BDCp7PgHAtGeBZbAg0WEiLVrylDGfaBxZB0vRmWCophOGRw7zRb5M+9FN9G2TG5w9nTusGAs54TZ4uMCMNauFyYu
# DATA p8pKFsGt3YUOM13zhY/IMZILxyCZ2ESPEDFlcFDY8Vz+hpJdUSveVdJOGoji/Cy9AVrGgqFAZCq1BF6hEkma36w4F+RGOxx5qrhT
# DATA ZqmyRRtRGw11OSpa1/oB+4JlRbjwCI2ZLTlEQLqWg1R3H6BLWIqoYMhAHdHhs4MJYWx4657GsfRFU+Vqd+qvoY8NzSMTlVljzd6O
# DATA 0+hIEI/Chwm57JJdForVLRNZxY0yJhsr5nxTMAZVG8rvYkWj2Mcknl8yzdg1p4irrdqonBXNGbwqD2rqF2cnKd0cuiFEg6Cw54qs
# DATA 11pgm3FwzgempuoGmC2Dm9NwcZVLzzEQDn/fVvAQWxzRST92nFDgEawFYM0RGwLLceSRp8yoVxiqTNIlpd6zhgWq8niJcMlpuvxZ
# DATA gZXhM3sKmlhXwIQKjJd/Tknsi1y1UTmcpsV7PBphglNOSRZ7GjlOiaGUqWiYHIfT8cjcgXEU8nQqe5Xa7BQsENPPs8c3uxXrAc/T
# DATA 22As8avUSk/js0YGFu/Bg+tGr9AzxhoIuLsxpYup1U2gpXDPOh/X49Wn7E36TsEYPPi4RDcIBrUulanuWWq5NDaMOjIRijpLI2Ap
# DATA nMVSN5mCVPU4GPNGRMzMtefKLk2G45g0JDo70Wo1/Jc0dqaKnk3ZQ5jO11QSTE5BxN2kva2UB192EMYVzFZpNKd6iXoMI9GhKxY2
# DATA nuy0ZWYq45nkf5UwIGDCPrSh1uXf5NSE086UZrERLrEj5GvOzx4ImziyqkOMbeey7rhu0ofGGMfCgpWi1sC6oOhkpV79WlfyAcu3
# DATA UaDOWmtSrkF1m6Jqq48re8Wk4lGeLMjxx2d4JViVR0ndQ6+LqH8qUsxTXQkShYOoDFVONVK7vuzQacnYvJc9221KEzLFReqyjOl4
# DATA zZQdM2kOyknqyRJl6lQ2HbCi4juINHbJZdREp5I67gAKAjgyc58PIRqYLaUrIM+FPhaPVffm4wjrO2lus84VXBzD2mL4LgmuoEBU
# DATA KDwutUD5UbiSssE5I5x2N29tU4SEqyXco4bw6DLtVWSBbip1ShFzpJl1UJ1oJaLIt7TmTpHZw/RWuUA8aBqL74lD4cmCfWtyhgoD
# DATA 9akYKlzglDKBqMQDWbEUyqzqwmdT1XNB86Va6eYdHu86ngZ8+JDKlC/FY88t7MqHNWQyqb9Gq7wmqds5xwgnGrBGocszSn1wzvRe
# DATA MdvCvBRh2Eetqd9itlFOXcXCHgAznXcbs749LQDKJ7JWpofaKoIqXeCm7ZI739MVsqk2NOYuqpO70YNHcHSeeOCZkr16kNzxAC2Y
# DATA KeLvFvdlR4K30CFOdHxa6afqMNSKucIc0KOYmsRkkyyKQbpLNjJirFPJ9gilhgiKrDLfdLrDJQc2hpPM9rXoClrVDT1C3eZF3iN4
# DATA UTGsTyH9SOiEtsTYNpG0/WNS67Hq3o/zxKLK52n/i0RHdLkYqSyKIkGZ+jnS8qUyh5U07BVc11Jwk3Uu5VlhwPiQXNk5Qs99k+WO
# DATA Nk7t1IsEjy6CgOEkatZUVODSkw7MGTPxr6DuyuQwTuLr2CRF0J7DAtTzbBlwYhSryTDJaeyU6EShOnZT2zAAxcvMfM06rW6bwmSp
# DATA YRbnUtlW0EJs3nrBSKaj1hT9K+NBpA7Y+blxJqZqWUkXrZbpYjcq31bDpkSFpwMVOFdVc862jAq287SERigBn8FHaeC4qJmQxbmD
# DATA xaLMWRB3CFb3yNFN8WR9/J5U1N08WmCgNayLMU9ImKTzWzoBWlaojaNvXHIO5mZl8nBmdl3XIcny5grr0pkpMWUqArBGYAybXKqQ
# DATA 1llMOpCbErra6rAqHZkSr3mDWDw2pLIaoxdFkiFOHdqzkholwudJDGmIeqMkcpojf+QPU/cuMIAmAYQE4Cy4nVDOUWrCBTKCUzdB
# DATA SqYoH6qUqrvlxHhhKblKcfZ4+b5ZJ6urItqaTRvnKnMR5Y8r7A3lXK3TcR+bfPLMnipkFnmCe2rNYWc6kVVSaaqcx5bEcgOEWOdp
# DATA pmoD11hwYJAB4KDjf5xoOY3KhtYbVPLMM1E61HHkTPFDirmWbF8JlCBsMXkEIq5KIARqmJqnD1m6OMG69kK3deNXb2/6L4I5rFa7
# DATA 2exzts+VLm1qOff0OQkqbDZf6tidGM9W8gyZw5iGmFB9QDEmzU0XI+2ScapZS/oI8DWtGA9jN39RO9bt+KWaJpVaarUb/lHqny5B
# DATA u6CGsNbHVFms4j/naz5Ya8vVnWNnRCQVs/yqsgeprNqSKpZwqMLSGQ2gNZVNhikMURLqlHg1RFkw7VZVWgMkopDFcbUPaPW7OoyA
# DATA Hh+bxbiCPUvlAL86wJUlk+V4EUxjLpTDGXOFSlGOA0CV81DnstAnQVM3r4lYKXjebUePAAjcPaCCHXmnkOKGiFpy1Jkotzq/RlF0
# DATA 0nDBgseyH8pyI8VHH2TUeo61W+EtYC0TS9R7uYRIOR8iVzOxz0+jbZiS1pc6lyc4WNImN4USRnPcvpwjqTLG3ENbpsZOa6OBd3yl
# DATA ML8j0bEPTKXxp5hrbbTO1deofNscPcG7SUP0NFKIOgonRjiNwaoaztatvknH0+U0rOr3c5rg2JxFLRZLp+w/GlJG8vSZTLLVrPLr
# DATA NTrRQQ/5Ii8rfrOqmKYWYGoerNwpT7dz7UjpMdOHj0kbC4rUPV3IWh+CD0BG6fJdcqo00EUt9Cluub5ICrWUAsOM2K5ju/rcu0Rf
# DATA 7YPt+uINz7p4Y8UVKSqhyLqOKHI0b874UB4H7Wv4tgSpDZ18QZrpa5GWWKakECNTmpJzD4fkMZfeM7Lqhh8+Y8hmg2eKopgyuHb1
# DATA i9xNFnJkqjxHnbI/7PMbTvkPygnT5yqLBVtU4rWZqz50QUULdPEW0tDp3K+dO6X21CNQgDypgzwJVghe/tK56MpxuOFcUZ4CuUmh
# DATA g+dgyUVyViwwZdfm0pdc1mXdbCN+vMfcvcTsHGODiDL4SzUdAQV2dx4hAP0HUqUQC0fNknmij2NL+qq5pAgxi8ByVim+EOGxIbzG
# DATA ypMbWmgIoFnQNCais4F8m091yFJRGKCHy8CSbop0sYT5I3moFtMlVlPU6YKePkcg6b/K2ND54vyCe2SvHGFeDmFrsvvxwIvxp7PW
# DATA JKrXwuw3goaz54k9WT7EFVcGiUtHJeMpQD0N6FxVpnMg8J0LlxZ5GvIMDRWTKrVlyOi6te5W4uGVQfEgOZkMxPAqVSEw1Re5OTWY
# DATA XhmYFqmzLmmDWVhMoJ03t3wfHzyJ1F13oyUWa/Lyd8k9vBewJzm2UdfFVN7cVjJx3bkJhG643qDMTiOyIkFKzWK8UO/qDeVhMurL
# DATA IS2tUvD1TBCxl+Kfs3NuqSaUZG979pkPq1Q7CFT7DUs9zSnpeEpdEuLTkpwp0kflbjol/WlS6qJJInHQmR3yRPbXbejDAUxSX8nx
# DATA AGR6X+yf7PsHp/7Rsf/V7snJ7tHZ1/7z4xMfHvgvT44/P9l9UffPjun7/k/O9o/O/Jf7Jy8Ozs72n/mffe3tvnx5eLC3+9nhvn+4
# DATA +xXeC/WTvf2XZ/5XX+wf+cfY/VcHp/v+6dkuvnBw5H91cnB2cPQ5dbh3/PLrk4PPvzjzvjg+fLZ/QtdvPYHR6UX/5e7J2cH+KcLx
# DATA 5cGzfRsmf233FMBe8786OPvi+NWZBt47fg6dfO3/+ODoWd3fP6CO9n/y8mT/9BQAgL4PXgDE+/Dw4Gjv8NUzgKXufwY9HB2f+YcH
# DATA MDNodnZcR9Sotqp3BAb6f7F/svcFfN397ODwAPCFd4Y9Pzg7giEId7sM+d6rw90T7+Wrk5fHp/soTBGF0Akg/OTg9Mc+zEAQ+6ev
# DATA dnVHgF3o48Xu0d4+jmXN2YNlwun6Xx+/QmkB8z585iAFEbXvP9t/vr93dvDlfh1bwjCnr17sC75Pz6BTb/fw0D/a3wN4d0++9k/3
# DATA T7482CM8nOy/3D04QSztHZ+cYC/HR0hCvQYfPdABtUOV747s4gipZ/9LpI1XR4eIhZP9P30F80QK8V0Kwb53Pz/ZJyRb9OB9dQBA
# DATA 4cppovCZKOr0CjwwRPE1kNex/+L42cFzXBIhmr3joy/3vz71bIwAjg257n52jEj5DAA5IHgAAsQQrtmz3Re7n++fWlSBY3py6XHd
# DATA P325v3eAH+A50CIs/iGj6egU5orLCj9IJ/4urC/2gITJa+i9gk2AxHekiAbGxt9sYKtm7CJB+ofHp0h93rPds12fIIa/n+1j65P9
# DATA I0AU7a/dvb1XJ7DXsAW+AdCcvoLdd3DEq4Hzpe19cPLMUxuMaPb57sHhq5M80eHIx4BC7JKIz1oJbnFaq3u4+P7Bcxhq7wtZNt/Z
# DATA xl/7X8BSfLYPzXaffXlAW1HGASAPBCcwO+pB8IiU12+wAYmXf2jqOy0cUTJSK3JYnT4Jhc3GDgmbIxu6cAvnaYsTYhiL9jNOsaAF
# DATA H17iqsqSGy+clw/IcYK5h8phfMNW0JLMPTJuWDuWnoIbdXgI65SOUz7zi4eb3tBtEJmHftNhlo6xSgIVjWblA1Xu5DoZW7CX+OUc
# DATA s1clIztnwsxhFBcR5lh7litEplMisKoDiHm3sC2QHy1n6Q2KX/C1VLuEAc78O1OnDr5GKXYE6qj0n+nwo1xNJDdHzuw7GLiSNt04
# DATA JeE1AfKSDq1mIIpTCd4ts9wh4bqE1bIFF5PCDM8rCsfoTGEJqSYLz72SlpWcWN1LzhdjWNcuW7dP6+BkZs4inEkqYR0z7gPxJRu9
# DATA VJ2K03q9Sh09IJMoC0Y4MYRXvz3RF4su5AgOZZxZpy/40hmMV6oa7ONbj5QpcYZbxR/desvUE3WRXZEziJRqVUSPbJy10FxdOWYj
# DATA Fq88nKXk22AnlSp4NFrqorY4mxFqm4CTHyIi6V1VLs+aeyWjk2TS7XCexCMMvAW6dpTEVho/yl00/0Ms7vcj3/8hvZ6qU5g/QhMv
# DATA yVT3BIe9wNv6lmlnWZOF79zK7CWL8uDzYzTdIHu8Il5XJknB4Df5NnOv6h4VrhUtlEZx3mZ6+qatKwxEqUNayuyE7QMrx+a6UrSQ
# DATA /ytl66l9PzH3o5zkht2MvLy+BLhcpS75Rl06jePHGT9yhz3dm46mrsoKtClXp7e7iZYP9u059d8MFtmYA4rGrJjY/+HVYjHLtp88
# DATA ubm5aVxOl410fvlEZQI9+REd4cvIEHAq0GCtF+aOFCTha8mpYD+6hOfpFEt64QUnwQyTmmBuOj/DqscYBuaiRYaUbzu+x03p6Tsd
# DATA bw2iuJS3e918slDSkWWILh3Dt3pzdqaqeF/uBZ/blAd9xEMV6mAqxztmzL1O7KpWFYoDf01d5UUuMz4nFwdRpmHgGCMw8evY01Gw
# DATA SCeI8xU8XFD+NrO84VLeUwrM0U1P2pQjyUsKhtoJw3ixkKwnc15XXcD0lGhAHz/YUIalDrDmi8x9nUM6opEwFQPi0lvMLBFPtrkp
# DATA Qd3vF89rlFWHth9sTb5+jSKQWA2Kq6Epbmh0oTWTTmFd7W7dCPJc5za49IlE71wvyZoM/iAWp95HdAM0YMJ7cDd87w///if5BzbI
# DATA wd5+YxL9Hsdowr9ep0N/4V/+b6uz0VKf5fd+u9P/nt/8LhCwROUKhvx3uv7f93cXzuXp+iiW553Ek2mAsSA5oc1HnbmIKLtDx+li
# DATA AbwXs7mn8VjOgUUopynbjXzg1MsNaZfTSGpcES9Z32g01zGM+dScdVFaMl+aSyUnWIWRKzvkZssGBS5+Mmdx9VpXzkJRtZxJqtoL
# DATA GKLdaGpvn5xSw/75fRgbVVNQBhd0GZDpI72ZgmW+t3+EispnoLBhDnY6Dk/O9pT6TShRZe7DW1OSTwHNQTSA2eS0fHX2/OXhUwmC
# DATA UFYkSH5A3JOpugPzci6u5DNMQlnnJBQ9CpptdJOEupqK7vJBTKtFA9nzSs2fAd32FbO+BM1hOWwAEp/M1Zo8GQbha+i8fn8rWEhM
# DATA 6H2o2ZQKi5Y0+cnZ4ekTXK51RIfEYvB8D92KSc5dLMHPZCOHbu4dyX53nd6tbjaajWZNoVoRWAPsq8zQFy3q3r5VfsEhOaaBGE2X
# DATA fyf7H++lxASqRvjT7N+G/7eb3X7f5f+tZrvd/QP//y7+PfnYP1lSSUBV3BysSk6hINYE9h7Vkj3mCyh1/Y+rAEzcDIv+ou8qxONd
# DATA dMAAWOvHT7wK+mX4XFblKSUkL/xR5u8oPblaQVaxPcoqNfU4nN/OQPvMN+GfTbO3/st5kk2CvTHXZ+Fv/p394hMwlZ+AGkv8aABW
# DATA PRbOe/LHM2r6JKQ3TY/REN6tVmv+zo/8t54P/zC5lz/hP24lN6RD0yOK3FV54E8b3KuEnT9tcO+fNsC8SRbVSqNSO29e+J9+6jdr
# DATA /o92/L7/qdU1/guiYAaWxza5waqPnIO8tD67rNQaDMnLy1rV7VmAF9fh6QLT1rYpRRhsgkY8vW6gh/mz3dP9wauTQyyO8Wbbb9fv
# DATA 6eMMLI10uXiBl/Zl236rOYDtCoYGiMfcow1+5PR1V4fVA7MmngQ8Wxi1ugqcWiOL0ep7GaAB1gADqlrhdys1RGeF3X0V/65mRrnz
# DATA t4n9003sT/XP4tCckhvSEE9V1rTGLe/Azl6AkmGQiGb1Db22P5+n82rlmTBLOZU3ViVysRoDXstIW+fWt+dRUb17d7Uq0hwVSN67
# DATA isPX1KnkK2c8hP/2znvyhJUTJbI4AB75p396aCrzgXFPBSYCziWloyCU48yVcnRtE+hMhVhZbYGX0jnoT8dUcI8cmGDOYy3jBC/C
# DATA odLOvLdJIJr68k+xLzwdE+H9tb5cqeVPElFZONOK06DBLperbXShlIbsNjPMC/UmbipGeqXdbPeaW61Wu7kB5DOI58EgGKNdP9A5
# DATA lQMqJV/ZttZJYCGkZsvJtl9pbTU3omC42Q5GG6N2q9feaDc7G5vdfrO/0W22N3ujfr/V2gw3e+Fwc7gRbbbiZtje6gZbURA3+8OK
# DATA oSl1clb1DsR97pB1pRNG/fYoGsX9KO424fWgG23FvTAMWu3NdrjZ7m2OwqA3DPpb/c5m2BwCRN2NZrzV3wijbtSvuNukEo6Cbrcf
# DATA 9obDrVHciUbh1lY7Cjai/mar1Rq1+kFrK+q1otEGTqY92tzY6PbbMJvNUTtoB0HX6u+CP97VvTvF7jK+tX0HjyYsY2R6f3J6fNTI
# DATA iD0A9Vbp97pfHdT9a2KKi9tZjGUz/J2dHb8yRLJcVICPXTcWKXMVYJ7b0FgNgfRjD8A8vBGS9/4LeAhb+Spod3vAvLjea5Wh4rFr
# DATA tUaUXMYZ7Pir+A1uIFWeWd27F0eHMWiBmYJ1FixwwPOLugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KPdOeiojSSjvwINPZAO
# DATA qKTFNMQegBfIs8+W6C+Ct/iDmoRDoAjUeQ7RCHXtAkC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJOTQBbJw3Gg0cpu7zdwZE
# DATA M7x4nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8v/xL/yP6uUERjuwrUPWrlTew7VvbFZiaDEVNeHDGxvAWy+fs+IJ5
# DATA NBeq0g8aQtUemAEVZNS9jsKnQeNOjh4nQajpse6Ix92XLwen+3sn+2eaTgm4degGJ7B+3apoWnXGCZMZOvZzQz2L+ffkuloJ4mwd
# DATA Rly/DCcVWp06z6oBlk1A1AeCtdWuqW7pRZCJi12wWs6Cy2qudatd99ubNXeNBD+Y/hUsqufSiUwl1wG+XFfjULGiau2iZrZ4ZbkY
# DATA bSI277wgu52Guma6n02DWXaVLqqKVarFZ1zQzsbVAssNIzrDxg/+YhnPb0+Cm1dTDHtV1073D/f3zrjlgII6z0+OX9ieygHL/oZ0
# DATA 9hVltXB7frKjFII1ZyG4SOIOCfFT0CH4/cYkmFUXxNsaZlCFPGvbzfAuc6Dd8/NKEE2SKSwVUcCAv+EOq2ijdACrgzl0mW5V8uji
# DATA wmYMuD0IxAZssyqOBtoicZXcr62LWs3SR4z+UK0ApKOxXGKMMezwVlBuVA+DD3QYGHmL/8jNDjKtkkQINyzkfDFYLvkbPkRI8PNi
# DATA nv40mA5USWX86RpDz7oxfNQPL4wMIlThAGWdqhcGyGbwh3k6ju23cXbJ5QC2JZWLA8VxiWeUi5iVJzxjmwQsiWD/nEyHGImDrWTT
# DATA R5EEzsNginEauiMkicdRdmFx4hjPNQPTJbw6PJ/flgXZ8XUvLHSYfkCI2uQEQpS/VvxPzAtPc10q+W0oRDcFzdgaaNtqwnDgc4GI
# DATA 0fXUocSPqGuYBH3LQUx0UllFhJQYh7UTudVTnTn8VMjPwG9Ox9zDEirCEkK8qHF6P0/gNqVM4QctylYwe3znB23/+ASzVz7DMGWE
# DATA fG4wSzNK3yOCZC5S53dqeeSrsXa0Xvhpw1DIxacaGBBtTC34SU+ZGE9IOlHDmloNGC5eG8aPPoKtQiw6GgQLhImlB327aKgiBdWw
# DATA VnOXT4ZuYDq/9GQGph8D/DGwR6a1hZ4eWletZAgG0L5wqLSAqSTC9XXHL85caAs5AxInf8J9AH/yPWYUNI2xX9Rr1JY9x3qF8F2m
# DATA f1G7yL8IE7tX/vwHIbYfvFVDmHWqrFU+CT+B/9YaP01Bu6nUK7U7JsW1H7wlIrlb+w+F2YsJhUxHsY3Pbg8iiwvl2AwiH9gKglrL
# DATA eQhKNmOOK1byr+gd7Sq00HuDX/20IfwPRkMtzDzRDxpg9V2CEriCMmRsquYzTRU7zWz9tWSa0kymmh+ybBp6KtIIBPYlgmzxb+Jw
# DATA 1uMHqRmDvEuOUMcaJHixDHga3xoriCJnrOIbd97qbxYqZCOhdlEmWx1pWrM2OKVopTc1/M85/4R6Oivf1m85yJgiz0Wbw3ZJdGE0
# DATA /CLlU1cXtVw3hpbLuhKpiAr5vpKMhY7PwxIfk0vfJYoTKkUMEjVB6YW+NHT55C0ggdwZxJnIXd4yMxwcd6hwkrp2cvKkt63J37ms
# DATA t1QY1Bw1glR8thXKFAjVg/V+g4evlfEDWU206sik4o7L9o8QG+WtIf/R62GLnPJtJ57PcfScJZkRejaUjBSYOQKDCLh4unoT6860
# DATA cYfncstfkAY5RJkeWKZUz9nAJfvvghwWxtK0qFVDB//BNy7Kdm7Jb7TxGHsPc0SRkRhU0SjPS0r4XNnmn6RbESx+Jb/Z7nIUe1du
# DATA gOfsMQzRVm0DXNm0wfzy+rzN+wegjcFsuLxaVIpa68R2zT2oo+nWJNHBhhRPGe6bKWXCDbDkB1eyGmDAEb6LCB2wQ3tgRlyrFIWp
# DATA cU2ik6dUfiZ4FSGWp9IdlW0bbNVwAakZVdUrEj/rKNR7w53n00LnHz358/Ng/We763/WXN8aXHzygycNTFYlA4+lLHVjIWUVJeHh
# DATA RcywWlj+1bxsMiOOYLiLt73OnRqQhlGrUFs9CN/YYjy4oXGgAnUS2GU4EW+bCVFIUMKg/ol6H2nd/N7I/mJcKetR+XNGWSN+A4ud
# DATA nQJBswsKeDz8imV7noO2Yf2eN2Asm2sEXVGXnxbcF9AT1TSvPvlm/s30ySVsum8KqFUsUxy+qjcA5Zw+1GEI/J/VmXQ1x84uWNRx
# DATA CaxH+j+ldc7zibM8vyhZdw2bMQfyi75KEmAlnqkR1SBIjm+m1TK3fJ1JAKZd9vQcH16ULoMGk8dCyi8BmB42cr573if8qOB5/5DJ
# DATA uvEbm+6XUwbLvjFCk6ghff+T0j7JQ//UR3ygMeTsGAcqJP2nOkziNqxqdJy3LnDGFVKlRT0tiIGiGkkKnV6UxmwJNFWyX+9KNB5m
# DATA 59pnl7MhrU6VsFPSI1tE6XLRwML4wPu/RN5Bh6st7lxkJRlP2OrWCDvEkLv5yofSUTctsuherzgyL4sre6WwU9N1ZF3paBKIyGMp
# DATA B+xD43EgsESy6jqsOxx2mQXzLK7mOVwTvWTEryzk5EDSztaH0PdSqyXknKnLhZ7kcsI0cQwg8lXRZEtSaozSunUyQGHqvLdyokRf
# DATA Zcd+YlZEGhRWrcYU30Rdk1CRjuMG/SQPrMiKFRz91DerTyQloVamKnqzMcEM18sYnQYr2kpYVkdUjV+/bpEs0+itOjasfariMsYS
# DATA LVaaA1ajwbI0DXR26aDBm2Sxh6lcO37rKWiTDSn6L9kFqENhxi7H06u4uP/2+T8xJiRj7HgwDm6RbGa3323+T6fdbXVz+T/tVnPj
# DATA D/k/30n+50dPltn8yTCZPomn1/7sdnGVTje8tbW1F3wjnc/laA2d8En8zDJoSCFUB0XIqMF98ywNX2PtJNiTDejOU2VE55fE9NR3
# DATA TGZXn0fTCfIK9fWnGd6izZ/TjEua4FjjZKiKkr6Er6rJXPeZ3WbqI1ZeUJ/Rueh58JBioqBNAD9cILMFLljFnqqDAfLAwQD1RLpa
# DATA G9gXQIuaWU0Pg3d+TKTCip2HaIwYX89tMgkwa5ISV7N4gMzJ87woxjq6s1kcqQg2WLWYS3VT21ZWW5IplqjaAJTy2LICEXR8D9gh
# DATA B35BbFfxR+ixVtu+wK5UsNtXv9PVolbcFddOv0Q6O4guYvPUajVIY+CZRZjOZW6oD1lT4yvS0U5LJKZ7sbpnrEhV7PktyK5t/57u
# DATA ycvijNHAb1m15tjOPC1eCLU2SBNZlT2ShQXRQSQk10YUxzP8IK1rOmak7kBLlHkuiUv8MwYG34JUoNEBJDM9aXBegT1IJFhBR5TM
# DATA s+ShPW1An3lCBUQECFrA8wvHWr5G11ZstWIA+WeE7/zCAqtkdaihLA+JSv6Fu8FIP1AOp4lMo8p2QWnl1ucVzkayZ5l/Yk3RmQHp
# DATA 5gB/VZzgFG3NYhDNi6ySg/37/qnggm6wxypfcuaQky0yLgiMGUXEWLKnklkdxeE4mFtlHIbxOL1pFFy5KivEwSZ7QQqIvJ/UCZcV
# DATA vYb0aLvUAuFtXslTifNzHnkjKi+dLmePwZwzMYuMqYNVFPyvMbtvOzND1PamMzRdDvFDhF2JYlxSBtgi8ghz1OeDdLaQvt2JKDq2
# DATA m12cq85KCH5Fw/xEHa+fsC7Qu0E0gdKq5pWQl1bEThU6IxmMnVVmtNzr66CP8oe/WCYxGESSqVpTrJgy+KKsyNQvbDBQNDfGaRAh
# DATA xywZDfCKRxNgpI+hMxCeDLDehlGVvbaST0x2CecKYlAL9+bOUTqNZVojKYZPLeVEvLxm4BwHsEl5+vKQ12uPiF3IgH45pJYVEoNv
# DATA 72yCcEHg4zDUmF+EqTZ4kg2RGg1pylzPfX0771QiL6Ox1pDhoEPzcSM08KQg6FWDKJnjAlZqxSiK//Ej+5L4IQcPqTOVsFwv7/d8
# DATA gkWPuV8+sMmvydHcJRU7z2P+Bf4uQuXiwsZzMJXsOqWVsE9vlVrCT0UvcdgTITG3A4VEz+aCbPn+HKw2JfPRlB4oqVxFrayubzXl
# DATA ROad1mZT+o3ANKeDQjtcx2uSwh5B1beKMEl7anlzRWfy841+qLuwuI+zUxmCVXsUNhEB5+5VIiqqGYp6yYduSGJ/AENeSYCfUYOU
# DATA jomq8TuPz8dmxuNqKJSAlQbsnXWynE7Jg8VW9IpWX8TBeHFl/4JNlrgjUTwd0eU+lStqdSsrHhJ9CVSl6y0P82T2LYCglISpGv+h
# DATA 4YfzOHhtcsZx8bMxKIjVtjDuAMvCfokUK+6Svd2j46ODvd3DweHu18evzgZHx2eDk/3dZ19XFKOUA8+D5RSLZlXnabqom+NvNt+0
# DATA WCTZYaiMgO0hLzUux+mwql/EPbT+caXmikG+C6qBNRzI/qrClzgLg1ls3kRSn1fWv4netjp38OeTCqfdNthHLKM3kmyQ3U7wKHe1
# DATA xhdwLvQDYFz84z1SoPYA0xS84GkPmJ3/BNM8w9fLWfYEqACvOVlnL0YFHmnw8m+LSdeYvEaQJmkU7zTTPp5k4AfZDvIOFEhg3gzS
# DATA 1/S15hCWdMTRirweZIBU7ZCTUdSoqn5R0ZF1dGShYdrA/3TA3ryK35xvb1rha5oHwGW9nicTUeiETqgAiI1VW5aCKb4r8LEfXBLC
# DATA VJ1punmFbo4xhZKpJgoYe9eWIk02PdE3LgSvh7GaJdFOkd0Ow6TlEv9M+mf+IF9FayLmdT5VAIorHUnC1/BUzIrXLc2lsPMOjr7c
# DATA PTx4Ntg7fvHy+Gj/6ExGs7wbO+RTqBK8wEHpJmfQsCoXGi7TuJTc3cdE9PeB9OrodPf5/uDZ/svD469frADJ6jOHYqxVGgUcPqO4
# DATA dhknsEGClSWYUAKU2BdVlxFURHP4pjFXh4GRB2zencF/e3d/hpzgmwYKH4cflBkuikVI2pdf2Qui6BZVkMaQrvlbp/s7169n00pZ
# DATA B/qSyQKf4Qoa/Cv2V61d2NqswVFBqcV94VnCgnrBpYd9CFs/S34W+z/yN/2P/Vaz3VF/bAybzu9d5cP9z3f3vga6O3p+8Png7PgY
# DATA WP/J5/sVtVHUTsVYs1HqeRfoZ0lGALPMNr+LknOJd37MOT2OqPdCCwagYbzp2RBEVXFPfg3Iu9aYk6iofMyrmRMR3IOD9pwQXkXY
# DATA J/ufH5yenXxtramBtYGmEKgq4lMjBabKY9W4fcDnmzFvRSk+thvJdOXar+i0JEtBvEQUmmNfjMUxXpjgOtsCuUk5qiZ1aXGwLH4u
# DATA 6nOpqc+AU7oY+xbpfZejwArwaQmzq3mK3/f3eAhzJ1UyFVToQM0iTRv+LjPuiGs5YaWYbCElTYKp9KW8Q3UfvTKsrtcls5ov8EIf
# DATA AFc/ta54yhYpGqrat+GZfGxLdbVdm8w1a6S6CpjIpD+mJFZlhsGzabpOBWFmeGVurH8DONcJEUuVjbu+ztm++JnJkoDQ1a7yiq/x
# DATA xlkOH2kTLSezrKpfBfE+xTI4gyALk2SHrAN+lT1QA2WfvaXVk1MtsBWsr7gfVBm3qnhMLb79xHKfluVEGu9RTjg6pHVXAEolDThD
# DATA EVt1HWSawZLEvEymb8jwq9RqJSqj6d7Z+C5fXc2EC56gR7HS4rYp8pHT41cne/urWKfhKXq9P9mhUC3oVaI5BdFgEb9ZVOFxivrM
# DATA DgZX1zelhxlekD6nVKfzRfo6lrKx9Ik4DEbxIrR65pVK5fzPv8nWKm/vntYvPoGvdWtgdsV+TA4jfh36qXya+35uvjODpu1Io99n
# DATA Y69wfzza/kbYrP7P0FNbFzet5bF1QAJEntuerywPlOXu1vvqXo+3V7YLHuGS/p280BeiTwkCxOpY5fDkuRfIGYl+hduyYKSY/Yon
# DATA y4sMoZZT4qxh1Gs7vDPTuS43wr4OMV2yko2T83oUPB+PUBetx2oHa0iVEs5S6B797D7rTjdyVmJFZ0ZblKHNVrtneFTjJI7YkL8h
# DATA iiZzVBR3e03NG78IcokLrEz6KSGVqoYQtkTjieY4/It2XNU+XB3lVRarymLWc7GDxOitWD4Bi5712/LhCb3pcvV5mflSld+VWWux
# DATA +7ltzzxW9/tsd+/Hr14OXu6efVGp5cArsb5X2NvSPryCtlVqKqqhNrP1PKsVtmbXWRUoNa6dlwtQiGhM+Mji+dsKnVTbthdWJe9t
# DATA q1Bwg4LG/Csved6FWsEBVC9GKOKv/h/5MHC/f7diJ4rbXUbinB41c1DgQQdLsHKossHeWgrmNtGg4T+omLHLd5tneFcTdn/NZsOF
# DATA Kn/h8kbexjFdegew/SyZVQ18de5qhQKQp7CVGPM/2uERzhV6Lx6jHIhWgNUnP99/Nnj26uTg6PPB7sneFwdf5lWEEj+K7SVyGxNO
# DATA lHliuBR7+P3PgKPsq9IGRWQxs8LynMDiqKdaqUChsUs22726FVnpZfCrubk8lXDGTAUzlqqVd//v+79594v3f/X+b9/90n/3z+9+
# DATA 8+6373717lf88dfv/yN8+a/vf/7+r6DN/8YPfvvul/D1l+9+DX//Gv++/1tOwELyUh4pJ0ql6jVKhH0cB9PlbGCMtbxD0wn2FPIq
# DATA 0K+T+TrLA61D5tOkN2eGcl3113UWOfyREpgLNjAyEOWXa1jmxiqC/vYWcEGxdrvieZUaxyxR7Nmjlvb244/ZzrWca9tl3rG7nPVM
# DATA uKTVMEraxb0+CR46jqcFm5zrDitzxjUjLAtnOSU9DnPw2ey23NOUe8ieNzMRPOFSKudKlS/N/vwdk9dT4s3Lm9zKuadfJ4U0nj7O
# DATA If2QB7ZmpXrEU/IK6JGUM3eKpu4Y7KT87jBJQQ+6RL+V93O1B1ccRyv2ihNWsDcMU8KOX+bW8YoUYZa65iy1r4iqhHDum6eeHwVW
# DATA Do5Oz3YPD/efCXAUVl/gDVj3OXvrasoamod3BcwKOkflnbvf/vZU8gHxn2JGGPRqwSMmA2KWpoTesXFU6rr+NkEg7IvEj5nt9/39
# DATA N3i6MllQdaP5NBg/kWqIRhnhvBq6HCcZ86UuLHO/PdLKEIADyHR1/IlXp4ABbGZ0syi+Vihzf32EM98E+CzVN3HSH4gK7ewHoUGV
# DATA T3DBrFFAdXQEqxd+7GDjfjc0xxufHeDVH8cnX8PmGLw63TcQlo1Hd4trlD0Y0DCTP0M/DW9CPaJyukiGBciu0AqwWr5uPHb3uASO
# DATA 2uOSM/IIZjE3vFV5AOjq+92HlM6AQfnWxGTQO5sqFQrwFtJ4WpWvxAHxuwGMxkSztrhFK+e7638WrP8MT4CZj4PG+sXbZr3V7t9V
# DATA 6pLvNtdOG6UgWQM8Rmi8PDn+E1hCoBi8B8asJOXb7/glbmB+TKGd8gQFyXr4vfmKnZwm1FVsnP6Q1ReGr8xp9UDUjrU6vJRFo4bv
# DATA 2VG7iYOoO7n8Uh6vbkshbi4lH6y0T2Z0qxqeu67iCw77zIUloKxmylxXlAmsriK6Xb4LPKt9+xLvdaB+Voxw3tS2KCZ54ICO07nO
# DATA tG6QrFJvSXN5KGPkQjQHjjnk+3Y7pjW1HUPciexo8o0UMwQq7B+g9AByDLhZEatdBfz+A9kCtRIzXSCx1CaJdCpj3donq95Uq+e+
# DATA yN/ufxOLAxqvAFpV4hDAJG+s55PKdyEuLL4ji7GtMIrODl4RakufxGmgTtNwkQuvPKaRJ6GiDSbA25uEZSN7Sj0TPZbhzpVfDY8O
# DATA BuiLHCxSznZH2q3mfP61+n1OFxVtexaPArp3DWz2MV4joIsZ4i9zVRoVjxKaYw/sEKHrUBqFgIqa2DReLubBeKAmqPrLeJbnpH/O
# DATA xB25Em92gPH3iYlVtEQunhwNajhqVgB6fjvQHN+iCoWVR8Sdt39PJrekG/pFa1o3mQKaBqpdyfkMmwsryWJe+WinLECQQ0v5mpH9
# DATA TYtmAobKKWc576UMkFjtxu0hijKss7JqLC4gxwTXjXFTdPLlBDJudJaoktyIXzaamDtoSVAbDTm10UWBPHQ9bwpYa4eD+i1t8o8U
# DATA Lpzghi0aNC1uFzx+vrLGJEZa6qYsB1w7DZdTpj6jEDj75F6RW2dFwKaym0GZ0iRSt1ZYFfXCg6qSZHS7fhfi2XknRqHj5UxrVmCi
# DATA ZfrLcJmMI/42W3JWKlV81g0oUxcpQ0ZyRhcp8tjRI63GhTEod0zvHwzXxzKq6881mbJu7q+BovS1YuiV+ykSilSKqOrW58qKuCi1
# DATA IM7vsx4uvGL2lBxe3bH0ID6DX3bKRPJ8VgKzP71mSDC4CpxL2qtR7m1uo+S8coD1wdlHZ96WH8sPsJR68ekCw5MB3bx4cPa18uiX
# DATA ZIIBnxhIcNjXgFclu+cIozUg6eTrsxhvNZYUH0lWt/nFiji5FSPnODKPVwIMks/vCsxDUfvHQ8MOHw3QRzs2fI9djGfHez+Glfjy
# DATA +PDVi/3HLIhSxo2NjQe/TxUpl49r2RgyezI9bMKKKu7ZNSUx6/bpJEe6KoOjVAqI6qF68dxl/DDJr/053Jd9XkGrNsU7KrInlRIJ
# DATA 80C8I6ET54vbEtIDmGVuJKVMkrF6p2rmVSsLapSLM91x3cJL+bJrED5iGMrXOqe4qLiGfrs0XXSF5KUgHGhE2w9MYjX8bjuGqe4X
# DATA pK/TTM7GKxntyPT7Q4KUdnOdl8CO9pUXjKVawYerZRzHpvoD2/fVW/PvVV/Kll2/fI/e5AxSvoy2Elf3q2ik1LEkS1xzVLryTf2A
# DATA JsZ9Wl0WXna1UrSaShL8lZZ6f6K/brVCff1dmFeOWl0eVrCSnRQCd9dt/x4UX7V5LD/GY/TOos6ptMgP1PQ+WOf87vTNshNmhYYm
# DATA Nm/U03xQqTwKohmROpPkPSpqZDeWaIn05Hl40+CA5MdgQGrGYIByfDCQY9xUtWFOh1q4gkNjd365xFDOS3pSjWItwnYGA+Alg0HN
# DATA ehODnoNAXqkCIhE8LLQLis3OS2LXcvtJZHnUVrxrnyEJr1JE8s75Y46HXNzfLWcqrJv8qoBq6u1UqODTAIsVKvfunApHS0f0B7tS
# DATA SY4OhyeGcpk1VCKEdJ+j0WKWBL3Eq8jv60Cct1oW6lIFJp78iH7sBJH/590v3v39u9+8/9/f/erdf8O8kF9gxsi7//7uN+/+Kyd+
# DATA SNnM4vEYEYZVo1DW/eNT+fDj+JY+FTzrp7cw4cn+GzyA+u7/e/dbGPuv3v/du38UGP4BBv81/P2l//4/wsf/RpD8g4/5KP67f4Jf
# DATA /gETVN7/H5Si8puG/+7/fv9X2IJ+/c8AOzT7LfxEPcHXX7//W5zX/09ZLr/GmT313/3q/V/jwO/++/v//O6f3v8c+voXypBRQ77/
# DATA WxkQU2f+E/X1K/j08/f/5/u/ef/X7/+uAXTxP2H9l6t4PCORP13g9bKkIX7H9z/2Ntq9XP2fVr/T+kP9n+/iHxYoWyNPtqTjrW37
# DATA a6N+ZyMatqIg2moNR2EY9+LNoNsZ9reGW/1o2A16UbfTHQajrV6zM+w22+FmfyPqREEcd7aCMFrD/Mc1chqvqYt61uQ+xTVzc88a
# DATA VVOEHzY2NvubKmdyzcDR6W+1+qMIqCEYRkEzjEY9gCtubvWD3qjdgre2wm53Y6sbjZr9Tn+4EfebcasXD4ON3iiIumvq9hvqV191
# DATA WgZCf2ujBIBeHLeCjSCIw2G0OewPN4Nosx9Hw167vRW2el3AUdQJWq1eq9XCUlZB1O5sBJ1R2Ax7m9Fm5AJg37VXBsNmt98tASLu
# DATA D/udTtCGUTb7w614BPjvhVtBO97ohDDhqNPubgxHw1EUhJtbm80o2Ao3N7a2gs5wo9PaGuaAKCn4VQZMqw97sAwl0Wa32Yp77eEI
# DATA FmWj3xn2ol7c2+h2NjojvGQpagajZhtwtrHVAkS0R4CrOGq1Njb6MdCSCw2zn8GQrthcBUmrW0odWxtAGVvNjU4c9dpBtzvsNzvR
# DATA ZmsD0NTuBa2wvbkx6rd7m8NeL4g2ujFgptPudaKtfr+1FUYbLiR0z91AhPAKSDpb3TKUNLutDZh9u9neDLY2w2AjbAW9uNNr9fqw
# DATA JN1RvLXV6QF+2sM2gBp24mEzCnvxVrMDywV0VQJItgKCrV4piURh3AyH7a3uKBwF4QZs1rC52QNa6G8Om81+b9hqxbCRu7121GwG
# DATA m81NINWw2e8Ph/3+VjfMbRRQlQEEOi5aDgXeodUuAQMWpB2M4k14PmzF7S2s4zYMeu0m7JjRRnOrtbmx0eqMIthGsGJhFLRgOwMC
# DATA wl6zF7Wbm3kw5j8bBtNVVNFpdcpgaEfd0cZwCMN2e2GzuQXYH7U7/fYobDVHnc5osxvG/aDf7G9tjUaj4Vaw1d7qb3Y2N2DFmu1e
# DATA 24WBbt8bgZZzA3b0CkjasIpl9NndaPeBQDd7/V673+x2+1E72txqj6L+sDVsb7ZbrVFn1G23tkZbW9FwM+w2gcXCVoYNDTTcGpVA
# DATA koHVtWpNOq3NMuKMYYm7o97WcCOK+v2wu9UHLjnq9LvdELZPa9jvbY1aQQs4SKuLrDUebTab4WbcCTaA4QadFVAMQmBm4/RyBTRA
# DATA aVullNrqDUdbo243bgZRPAS89zc3h8A3o42wGfSGna241e0CDxlGTSDVrRiw12n2gu5w2AqDuNV0wSGFfyBJmcnidtW+7XTLFija
# DATA ilrAGMIW/A/2Zwe2ZifudoCCe11YsLgVwVKMtlrduB+FUdRubcZbnSYQcb/direiHCzKNF6xcbvtUnY6asYdEGkw3Y1eNxw2QbzE
# DATA wNAA+7Cjuy0QLiEM1QLJGm3BorT7IYjYrXjYAs4WbzRbLgxcvXRA8nwVLlplYMBu6HSBjW2FIRBguNUD1t5qxputDuyMZqcTDrth
# DATA f7TV7nUBYNipo43NGPj6RtjHm+jyvNQ2u1YJuw6sbilTb6OQjWHgMOhthEF7I+xtgWoBm6zfi+KtLuzbHsj3Tq8TbG2AsOsB54vb
# DATA UQQvha3uakAG5h7LFagBplBGslvNVtCMg83NVjDsdFrtTeC2rajbgh+2usOwhUvY7A03gb+0+mEQjpq9sAcqSBv4O1LxPSBFKZrY
# DATA K0lmo4zBtTpbzS6gIx6GQBi9CMRwuxWMNkDYhO3WsAdoA7WsB9CBpO61gPEh1HEHKKYJ++iepTIFDFfx3I1mt0xNAu4Bm6M9ajU7
# DATA cdAJgGr6KNv60eYm/LcJXLYT9UcBqDdxvxVEnc3u1nATljMcAb6GwfAekGb3CEPUObql8hj+byPqAssNOrCzN4MYVKbhZhR3e10g
# DATA 5o1R1B4CVO1uM9roRcNmGEbdrTgImltA32HPBWcxXimMO5u9MrbS2uoDUYC8Bdk6bLW7QDZhGAJfH4FY6jfD0SbIQyCQUSdqx8EQ
# DATA uD+03ACJPOw1+xs5elmObgaXy2AereK0QA5latpoA6QrbNluCJsoaI26m6DyBEGvFQLPb45GvVG4GW0BVMCXQKELt0CVDjeB4/Q6
# DATA 3WZeJ2En0TqsxT06AWjgZYuxBUsMiwFjhcEIZE7QBY7RBsG3FQDz2OgFgJX2MAQ2vwmsFSg4BlWtH7VGQCJRrHQCT4BZ45udkBjp
# DATA 6zVfvEtU2Gg32k1A3533vT/8+yD73yjg/wb3f/dAO8vb/6Db/cH+/7et//sZ1ooIpr46dDGXhDcp/4ulg5LJZEkaR91PRyOqkcb0
# DATA 5Icp3iN4X91fvp5TfYvn82mqvlz+LJmpz3jRzTgZqq9J+rsXB75aLpKxrg8czNFPob/Gk5n9nUsGY37Cye7eGd56UeYwq3jPj4/P
# DATA 9k8wOaPyzfT7/sn+i6PdvVenZ4Mv9g9f7p+cDr5sfQPN9o+eUZvv+/BpsKrV7tHeF8cndKM5uWrxhNh8uFb9dFL7c245+OzV0bPD
# DATA /cHpF7vAZncq9i0glR+s1bznB4f7p5iOUslv8ArneYqqit9st0TeaV72m6Mm2JcXV4zFhu9oQ5ZujxyrTzlZoltatrdy4duWlzNQ
# DATA Ts8tQDizRl6tAxaeanWM0FLiKMHfHeuYJmRJaL7TsmCU6AmJAed8t0wp/F38ZPhRe6wqNe/F7k8GJ7tfYWn5nltEgx7hgsOzdu5R
# DATA 7mRZVMXFVnUNsTJ3FIcAR9WpiCGRIXqurjgZ8uUmdSJwXaZObiuxOpV3Zds25IgvNcCManVZrrwv0nvwOla3LW97K4vSVajWlPpP
# DATA 9dPtdev0A34/b6xf2D/VPq59WlEx0nvPOMj9BcK8BCpdnAnz9Qd4Q0KsrvOQRE0M+yzo6shqZV0doqHci1HCR8QWyxlsXqwxjqEV
# DATA jPBK6UWsR5RkgA6s58iVY6otrlNU8+6rPqDObhpoVOnORkV37awjw4B30iR8dGxuv4K3/iKuh2k6rppO4VdrJrpUNpAKbTpBJ0uE
# DATA HZvA+LFaRd6hIaY0VZlH1vwf+a37FuOZvplPlmOUpot4bs4oCa/FoiNTJ8xGX+vS3pfz5DJVGTxf9pDbNuJpxNk7wJYfzDE+MLcz
# DATA lUGoForEYTKVh+fb63iqB/u/YJDweVkJZQSrig/trCIUGc92z3b9ilRQtDcGPtzb3fti37flAG0Q9X2jfUd7Afut1R5zsv7VNH4z
# DATA 43tDnFn6clWRWQ+cF4ssXSmHiYAyC+9d6xdyIaPRMWSsYBqCAuHyI17OOV4ePqsyG/I/YX4k9KkgdmhU3s5BaJFy7bwpS1IdrlXW
# DATA auetC80WqTiUZnc6oeWeAUCgQDflYnqN4G1WgDv3OvgZhqvbu8rUSQ5U9ZRJ8CaZLCc7iskbDvlgwc380fIi/r9gbNNpB6wYhjkp
# DATA y3Ewp5oO5oy/degcqZEHSGew7hUgvpofZNgsDiZmLLoCb0d+plMIVZkJ9NlyaIeEA3AFef4IeKnW2SJN/TFm2rhUkpd1+roFrpNR
# DATA nQfWJQs4PP4Ao2+0+73Nx+BKOiqMLzO2zrlhz/q4cyxiEvfE2wpbsXSHtgibOlbxN2G4iq7VcUfXlcKr5+qtiwf31atptpzNKBtV
# DATA 7SgFd6X2ry9hGTo1k4tvL2vLoXK0WzWag6wPGpKFFl047lZ74Y4Z607JHqv0FD1Vladkv+HaksKtTxVySRR1tFO+IY3dD2ZerrAV
# DATA Val5bqqcUgH4VE4hbawcibh65oTo+gWsMfw0u/1L0PBrfylK51+yxvkNqJw1OTr6CHHoYBeBopo5BVlrYZGLVWgkIspIbZHNoXcA
# DATA OZd4BzxMF9iDqR7zoXCrnFkXbkxOqnLHDAvmZGdy7nCh4Gr6P/SdRkgHimF/IBxYKM/shmw5cYd3dEAmAFW3AylMrIRH8DGmrVVc
# DATA FLeCJYu4UrwklAFbq0tZMimb6MjBt7j62yzC6PS8rs7Ep3V0kTM6Wy4HeN6Wmz1y2ZikPRar9NhngBwOr7fxnbI05L66qiiJNAm7
# DATA cpGwb6cXXfGXrRaSFFinyFUziD9zi7yCQM3L+NX9fMB1uCCeHIbgRykXUcN9UHFEjLCaj3a0wNGYuP88c1Hb44vFV7Aep+ciC9KX
# DATA X9rimFrzkZVaod683H+JkLv0biG30Ka8UtRqkldXM07wvlLAnXXR6Qri19ftFcgG2Jc5zyFTv4fITPFo/VJJ8m2hA9xE1iuwCZQv
# DATA qs4aS61ub1CrKY1eyxfHkFKIBoYV9c/MkW5ZSdyjH38sM1cwbOMYd8Xl1+cQXdCd43eSMs3p9bTYVYtW1FrX8u1VFbgegipa/2QY
# DATA R1FO67eU6pzdKGfGc7ZjvgLfPUZkHfRXsBFsi06MYRw0Igdfhe+5RHPrvL99UWIQOkYgbYPVJp+jHKlhRLmQr8j8e6uKq64WOgp3
# DATA JdLnZ4mcxGdPbWPY64hVJEPWNbla+bpkH6ADt/E5/AePL9O+T4c/3UnSxme4zgfHVe67Vmo5AEnlDAfl+sobDqK5P0Lm7bvTzApi
# DATA T6mAcmaZZiGuYTZ0SiaBw/Ppgp3KfJvNIMnANrBMEMPkClIVB4GK5cdqgQ3KA9IVNx7iamcwBxBXt/lFzHKOCO6URCR3X+py4Gdg
# DATA NkqlX/1iQ0r3ai+jeaJEL2MPa4w8qZhxGrryyDff5H9+nAcCrxkvkKjgsZI/6YLCxRrhwkJ5/IZ89TQzblJjylI3dNwMtFm3I1rV
# DATA LJ1VFZ+rreLu+jWHzaurmorPtUo1jeJ5mUwJAxBSdjW8h0RKulzMlnRuwBBm7QEa5ncU6d6soNxSGSAnHB8SBXmv1nSU8kEjAuYs
# DATA mB/AL9WiPocNid7q/BEhVB8xYuHvONpC3QdB0OnAn7JjOZjdT0uO79dtBLnSxeLbmtPxb1ViZGiVzeMsqzLecAOTyo0VFQiqnaau
# DATA qC1CgwWFrtqGi/qQffag6456+VCrhl7yc/aYgPkJR6LYc0gFUbBxQ6auXF/axZZ/U0ScEVN4Iy+j8jwB+n6zTf9Frt1sXqhu2H6h
# DATA B3gEKphexugdtyVZHV9w60la0hw6UlBgEE3paVy/nKNcYqdQe3svrfJWa0e1Mu3MLQu6YIX2UD7RnxroQOACG6y/1DQ7odid2D/O
# DATA 25USDU6RSc6A0e4U1Hd1T1/un5weHB+pgbmyR4N9oo9x9UmvUkiMoxnqtxKzQsvFnFFnWXMfZMK5mOC7gx5jxD2GFdpuYvupIhG8
# DATA WZsqbajzTE4V0BUL7BAOkaEpq+Ks+neNKXI4CWJk/R5LJra9q12RmFBjvJHbqtO8W3J7panr1jzWhYYFH28rhQ40Exdbb9vh7Xf3
# DATA CiDH9VW7u7M2XtW67QEnWad3MMSo7nVC9jNd7LT1pe6K50k55IILQK3/I138lrtA96y9/ZZNwqe2LQPIenY/66g5rxGc6kZIaq22
# DATA CPsLRHYMmC2yFFM+G8OrxLewgj8p8raMTdW5RtMjzF+6kY3LHM2rBirrjjeKM3/zptnkSJdps6IO0CNFoDmppi5O0v2yCXzP1V+i
# DATA KYF93O3K6T5l4JpuAHHWunsPFcYpnAA3jctCOivrLz4aDZfxNFaX3Xi5W1eLPgd9kPped4MqP+l6GtQZQH3uzz4MWHIGkEtwvQQV
# DATA K55fc6GtKMCMkMgCuuFLpTifEkcy2KW3ctUN1cPM9SZJSrjDnvqSw0BXMAC8oOvCUo2oiObC5DAZEmmUlC/Kr3XV9gneXz9O9L3V
# DATA pBBjrlFAHIbKgakkJKRM/Ixh+VHyZqfSEANvHaMgyXzH2kC11ZT1OzpzdM1xA6fII4cJKb79mPe0E6fTcdvrpqbav9py95ZOSDN9
# DATA 9l71UF60Q2hTSBPtnhg/lN7UTE8alJmmnEZv6Vtjf/8nB6ewJeQbiPD9Fy/Pvr67p8RK4cn3/d0p3bVkBb/x+qbZcjhOsivaBhnK
# DATA erMH1P2iV0lW0t1snoZgpeBhfCofsoAtEy+BKfCVfr4KLqnEDiz+IGl6ZbP/XZjR/QwJKEUddy/hTVwPhXBfdkH0vy6rKq2PgZPX
# DATA dLi6QILTLI8m80RurzD3qHxkcxLrd4Vc/SbSs1NZxmz/R+NcfCjKuwekgSxUMu1KKsFwcmRjPlnMY2sz2b4GV/VY6ckQIqEN77zu
# DATA eHDtNCV6QYfrwbSs/V4KD6QzRWt26QC0DqieGsYIKnWtdz1QMCBfw+DexoSlR7eW4O+jmyNNfRg8vCDF5g+UNlDVDDQiqVoEIdCQ
# DATA JVlbuu6AqNHj8lcZ59a7jjFf6MQueMAlC5TWS00lTcgy0HTVA9ZX+YulETNIrBbXHi6EwbT5v8gZg3zq7Xef/99qddv9Qv5/q/eH
# DATA /P/v4t/a2tpJjBWq/Gw5owtr4siqjMw53FLLOkCnACaERtA4RGVjtBzbd9Pek+5P6fofkKS/HIo+o3+51R/R5+p5J/svj08Pzo5P
# DATA DijTnQ8kSQkY9DdcXoXzRpI+GaeLBZj0T8wFtrpMTOGn/LVNq/soVpZx+it5nO97nIIGVgZV/kHJLS7cGZe5uX+uqhJO8Zf8MPQ7
# DATA 9Hzn8Y2LhFQLn1eLxSzbfvLkEnSR5RC94nq4k9wk7pzJGjAf1QXDcecdvNj9HOsP5s5BiB9p+7y5vhWsjzj5p+Y92999dnhwhDnw
# DATA FMNVgZZZmiVUTUnfmmCy/yp/XHGulStEg81l15Iv/ccVCv6qQuj5VnNptq2bKTBghwXjAZbkrvKWwnTydEEZF8WbXnQJH+teI3oN
# DATA weX3rXCCTtPGKBA+5IKRBxHf1JiPOyi8WtEH0wWpoVaPfHcBw/nATTjOjatVC5ATWISz4DIzFUQ/KTx/Rta0aeIV71G03njk9Qzp
# DATA /JICX+ZaiQZ3IhdZWrWHb9B7eg5TkGJtI/e+QS72aNMS1aizWdC5XsRCQVb0tcvlDU4XjnLP25FnYO58lK1odV67sBcUAM8XW768
# DATA pKJvMlLCTuk88NYs6SAXbwZzz+Jdzp9CMgJNBzRLyWrCkejKYGtWfjDOUqZ2skAzcYnB70mQxVkj1+vudQr2YJC9xp6fUfFB9Nxw
# DATA B3j2jN6DjvyfYoYy/x5hx/F45HZWvoKlc+MEehcf8rQEexclxbVUBUtr42BqPZ6EScJFA8UcupvxyudazfaMjXXsT1HW9oobQEvX
# DATA vuzWz5XwnJsvF240jV9SR3gI7dWPUQmuk5gesCqcy+1DrZdvfdhoIpya4Tq3kutf10lKNyYpTBfjBFXrEhzV1Q93/GbekXvGpS2V
# DATA y4CYnminoGkEESXRgHIP2ntk7pIhx8eOpTU05stp9VwKWmKRPpzeRZ1TwMSpGwazBV4ALdPlHzFSoj4yKDsTUPc3mnUDeM3JQlEj
# DATA ZosIWlMeTufxiThC9bAksMbwDB1UcZTpOY+TSbJwczOtDPP82ACStYK8JG4bWfUh8n2wjTh3VN28x/dt8SWjTmhWmnFk1kznNonH
# DATA ER+FwtsI4M1tfp9jvjIW1iIcsNRSJn1C5euF9CqqzmLAhRV1IXMnRUotNcuiwuVzl/N0SfcnqJnBEPaVf+pFfXe2jA2mI+Y95i+Q
# DATA efu2QbR3h4nFH1PnLjjOiuje3QsPq1bpRa7xKWV1X8fxTIDDyw+Amap9Q79Zukx+EyFm280CLhwUK+K0hrRsa0lozNyjCuR3tl5w
# DATA 4ob3ZXLr/pgBPpif8FLuI7CqqqsukJMk7CO0b4vNrxynfqqy43Y6tIZl9SW+7j3Sdho6Cuky1QgP6rE+NREtv1KzLlDXnBwBwHXd
# DATA fhDyKAe2JkU1gKFJ3bvLmSndruy4YYkMKvQ+Lt9tqtLpAjhnmNt7LsOzhqTDfGiz38fidJ6aGJM492G6nJKl6XgipYGj95ZsbDO8
# DATA pQXzYWO8bw4E4T0o5c28Ep9Kx9iRnKKRow/XHZ1w+sGKvfIb53f1j3b0pt8uK8l5omWmoAgYD26eaHu1cGRP7A7Yzcj64/nc9fYO
# DATA od3re8ORrhlQwsUfvAT9+74WbyN4H1G2jhEJtmWieByjTfsUeIpPRXjrih3OgAgpdVBq17u6XmF15xOqw6uXppbT2XhJP9nxW48L
# DATA Ulp6xKn+WBa2lOVhNcWsicw6TJdjvj4PnfDjW6XYJotVi8P9jSp7uKgA8luB/c72zmhTWYjhqa4eTLemKwabo5RK7du41j+4CK9t
# DATA En1IQV+WPRjX5KuYdpTluqI9slqrPC8rwNbryoZ8wJetJLVbFldcwuquNvpCMvt/PeewLtLwexzjgfov7X5rw/X/Nvvd/h/qv35X
# DATA /t8vJaqq8wGFc8hFXux0FdsfFRaw0JnB3efvzdVtudf9W/dfgh32EkzuNyu8wZbvV+q12PUn+KAzqa1ylou9Djv5MhRWYjTfu0aa
# DATA 7v0HmSkx6Wo5fU2+twXwxHEwGUbBtnNEwbL2algjIx+hZYiUIkj9uUeO+HlJhQwV8uZQ1SK4BH6Uge2jlB+5vJnmY6JkVjq7peVT
# DATA gyeqMAtfBlJU9MewuKXvaf64zk6K1V1Y2axytSYnGXJFADpB4DwWyuPnMMf71Ml3/+XdL7m2tyrk/Q/w57fvf/7+r9/9s1Dm+rvf
# DATA vPt7vML+3T9hIXBdyUPgz6yDfrkrqOXyT/tMnXkm51MfUWb+7sEZUK1xmQGVHscC5L95YAaUOE3a6dvgvEJp3RfbfkBEGiCBMmnw
# DATA nPizuUgokKWgKzj5JqHlDBcYlANzVZ8lBCUnemohrpgeNEvQ8YY0c874cO8px1H4Z3JGCO4cHyYHbAk2fRqcLpRJpnYWdDq3W+KN
# DATA DsnCaig/PHgW8N3/pfDK9dwJ6795/zdEUljJHT5h+ff3f0M14d//J3j8j1R+/p/hpX/hI4MlBfSFWCwQ6RgCWgLA3NSdskxAwSTq
# DATA dZBwgvkEPtw9CPN/wcLzv0Eif/f3QDUIy2+4LD6WpQdKsQrTY737d/8MU/k5fP/blfASyQCEdRNZINjPc3BflGeEyXVnIyuw9FaP
# DATA crf+Fjbx3TrYI8s362+xw7sGcO7G5c8quXSsmXJhjO4JYlk9b79lKHXhvws1GA9TKVgxJmxAF+fREqiTSdZDNiac872PybK0uREs
# DATA BCzDr979y/u/K9nFv6jUys5drbhz/ZHo+GOJhlX4avb8iXgzPX3hJjswPnRqzGh/8e4f4csv3/+1j3/wA5AZzO5envX4Yy8uxKYK
# DATA AN6WVl4BQMUCV3ZCH1Uk7INnDVvq73zaa7+mifLtEPwzzP3n7/4F/u8Xj1hrYsV0ucv/YO9tm9vIrjTB/sxfkZInOpEqECQllcoF
# DATA CfKwJFYVpyRSQ1KuKlNsDAgkRVgggEYComiZEe529/Z0tHe6e3Y/zE7E7GzH7teNsKvtdrXtsiP2F0h/YX7Jnrf7fjMBUqryTI89
# DATA PSUi8+Z9v+ece16eQ/Sb+sYumYrXmBslunrSeYhYS18yTd+/auwXcABWhH0WK73R6RAp+godiZXgMNDnPDOHk9EpXIna6pP2bDIQ
# DATA cspdeEefEusrlk64nJp9JDA0z2UB2YsRYuKIPxdC/KNX/wR///2rrxKY4V9Q+pGfUxYQ3Im/efVl8lF/+vHs0A/gLtdTWmPgGFdC
# DATA 5MpsBAcqss+vCcFBgaldu3bjUudFNgMO4EcVm0REQCWQqHAVWNPuNBT7nIQ+SPKypi/xVciMS1Z+K+3UWsGPIqP8r8QQfy6LxDlV
# DATA JAdKAgvFZwTOTEK1Aj1MuFY3lEJ1d98WvQ58IyqzplYJZ9rH35ICVw4YJnyrBfLQvpKFDmjsSnJC4UQ2LrGGA2c9Xl67Ri+dqBjp
# DATA iJZKKAMrCR76nRJEvHgYu+9QmFlvioeuqXZe9EhiE7Qlm+4GVcAWZNGS7FA1/kcooGyMAZnGObcivFTiU7UFXYcuWt84I2AUBp48
# DATA 58WB5AfVn40KIRckDaSVe+vvQhEG6Kt9ZhxawbIZFEcpDvcjp/z5sYVNRqOa4w7gSJ0yJkfuXKgW1LsF1YRSaWTU/5F6/WcwkL9F
# DATA 8QHku1D0hEdfAFn5MfGhL70pQfEVvnr9V9ZRxIfO1YjojYZd7B+dtSVOVoDG7D3Tj1ytrVEtgmKy+/H6MhSK0T1L8P4CVpJJOxD5
# DATA tCxwmTuYTpogP77lMHuyXpDPxeykdsKx7jozq1Xu22W8oHwXv/oiOngYN67Vvye54jcJZtpCkgkPfvvqny25AWlU4dg5FwzoF9Hc
# DATA 0anUrMj4kFWio3m/aHcOi9FgNhVn9LTRIPcoeotAl0VJLL/ioTUNIUBhARZOgAIVWFwAgwsNCZGwO2C+RPz8HW3/nyTRif1FGh2X
# DATA GkGxUNPI275AJob5x+Ao/TVmQOPjdKHGqUXUWXsx7mifYyeKGDRBqnUSXp5WEWfU16NJuMuDjxVsQ9QPoXzmgWg4Fc0RblVZx5xc
# DATA k46G506VDvVABYIw+u5iUGhfSA5fzw4OLnD4iMBoOQWp4c+RObz6RzxoFgXVNPcrvNHQsVQiTOmFhhkcUccynAlrYCaddrCmdkXR
# DATA dS2p5/LLK/eZv4BR/yMz2Nf/C/z95ZyVNpBOVpdtFA3lVGndCjz1qwoRs9WcFldRd7X5a/yfcFnxTgbL+hesmeFDewluQ2OzZShL
# DATA 72lClJk5uuxTbMo1+RftvTYP/VZybwASW79rjKCowS7IhY7bEiZ72zhD9JxSWqYX9TCLuoPB6JR1gP7E1dVU6tv+gfZJFdfVtYNz
# DATA x5av+m5OpH5EG468FeSiIC0v4M5EWRn/kU7bL/F0lR09JaihJ0TLaXkpWJeXvgjN7hTrjvAJUsKo0O+2C5HQ6dCop+oMnceXteg8
# DATA z3s1Vu67K3r16tV72CNaGzjns86AKH1P7iniJT9Uto3pcQc1FhLdxo6Lhrqi8cTlCRp8SnK9GjyiUBag46+cFMqhXtQwBKXohxVY
# DATA L0aqCF7/QarQ7lM47e+0bGikSqlDoXTRD/LzMAInE/Bvv6GSweQjtU/dP1EuVNRIwpFbQEFVJrBcBCCqlBWV+oegmchacbQVuFJM
# DATA WI85LUbcqIB58hPHuy0a3O9UpKZEYqV5a+43r5OSoJYeDkaHnAiBrz4lHjDMIBeEnfJm4qKMszWPcbqySgCOJZUuxQVM3LRKjNOs
# DATA QR5cWFT7vYhpvsDC93d/CMIMjN1Sx8izW3PlIMrlkIscxTkCygWEk282gzf73jhRtErzSCeFFJisVWTENscPLyU++zbDa6edp9U+
# DATA Q9ogulh9Rsee/j5ykbvqtqqSyg9usWGRqnPRwso39LJp0FXAL3/P2ubIJrE0zrxIrv8BV8Gm7ahfslLzWkvG+H8YOqyfBfnYpVd4
# DATA VHSnmnFwFD+FeqBUjydjZ4c+C5FI1PoV1fk52uW3vR2UQ67bnlKW+xOn1JOReYu5ffozo05vyFw8NSJ9iLtLU6SA9/p1Mw0orVlE
# DATA cXaS7A8bhzNEbSmpvshL61E3NX9m9BVWTUxQdSyfvYKwqduAhuwdWgIoIuyV2qQTFfaUNwqiItH32RzvXWZGu2cF3Gg2XsD9bu2S
# DATA PodONqPfh//f2urNG2t+/vfVmzdX/+D/9w35/+1NOsOCDyVcaDkHFjAyjP8pJMYBtQn5BG6wJtgb6BRKzqPZlMsSrggUQZ/xzqBY
# DATA PPVbdzQ+e/Okbv2n0Hn9a9qZLh5JrlK9TQYocjPyjPsM3ZjRMkv9kWc0osSUIzVLHf+aDelvN4UcHmTOyzIERjnFwCo87HSLbpMu
# DATA DWQtgwYjsDFAqtVQOWWbNSov2xmSHvpDj20gExjP3Zbo6T8BGqBiFYB74+qALNlF5VXyUJMHlnkNHTQ6kfWk1+88HY5AsO6yzgNk
# DATA Z4KdmY6S4nh0qjcKETnaKCTNzqQnHEBGO0Zs3/AxW57oVT0ZjXl3OjGJAuBIU8g5vuy7jEqC46of+JuWcf9scKYh/bISZc6fjUW0
# DATA Cugt8mfiPfLPaMhzU52okXE2hLnJe8Ie/D9wWfhn1LAFDZEJEN1UXLe2aFoflU5IwR2ZmGW3P3qa8IgRomQ70GNcf7NeV9rHjH0U
# DATA 3SpYn/2V73YB17FXv3OdK7DPGioWbmDTdocALGyvYTkQOi+fvclM8r42bs6acR+uJya2QXCOrQli1wz4mCDNO9PGbnvz4fb9jRoj
# DATA HU/b+M74zGLBP05WR8AWy6Hp0alNvgbSgjfvEd1tc/i1yI75z3RL/SnMI1xJ+d75K/Kx+S3qkH6H9mVcFriG/hpmNriT/+b1j9n+
# DATA jrfvX7IfIhnsf/36P6QuEGRb5lquqjLbjpNFio/SptmPCAfKsSDNhOGfU9Krys/khzg9a2uUoPE53LVQrSuzAQ/oislwE+op/PaT
# DATA gMT71TS6VJjQogtHoC+dIrluOMV4cA8ge4Y6FctVNocnpO2tSfk4FLZkFcA9cjRCtboiOoWQuEB+pIZcBaLsp90HW5+4+0nrTnWR
# DATA nY2PwiL67f3NnYq3u9v3vPpLNa6LE0jcdkSVfoqb7lf2lmQbubUp446EFf1j6mU/4lP13nts4Cg9PBcY2D/Afmflzs9oSL9IXv8F
# DATA EzV0ya0eEBwn8v7+J/HfVROBHwGlI3szKpB+hR688Ihd3mpWA7dWQYDwWvkywfwd2smjMx4PztouteN/MC6LLvIOO1WXFCrSLMkb
# DATA QnLECHVIo4ItDVx+n8/xQR2fb7d37m9vPfgczir9gu21cW9ve0c/2Nr+cPvBg+1PBUzVvoTK+YBiR3Q6TJuOlbHmnHnrqJMmUndK
# DATA SMRBPVFPmDocODs8JMjK4qUrEpJkVcREKZ5m6qI090v2EiRXn1+LuwHuCiTA4uuEpJeLWzKE41ZLKxrXXgT0LjarOOWMzWfemuGq
# DATA CWAEB2qLPfr9+ViK4ipC5d0BSJdOyxLDo68U4q9oaT5QoG33ezaIexBdEOrVrN3EhkVOB8yql7wnzUjdzkyaaG9sozMkdy5vhQVD
# DATA Q+CZlaV1hfR9bEWoK2mdzRNVRTNOqWSiKVxQcv1JMMgC4aBrMgYEoI34jDgSXXQU7Fjl9FaYsNcr6HCsW9ZIloKq4VVQNzyzK3cW
# DATA U505T3W6gETzH4FC/owkQHIdVG3j50pgDHdJZst35sbhj5Hm2XTSzLTYYTGaBqcmmEMdQoQleFPNhgrrtZdqCpR7EUhsTNE/F5Hn
# DATA QCgjKvEVWyMSYExoQ/g1O1AbswlxFXLd/0dyMCRfQhK9KZYkFJnr3MM6OsPKXymiNLPcRU/2U9QX7MpD7ZYqmMvtY7gWqlucjqdF
# DATA UuFyHctTWwrD3GeBDEzv6CHcsxH3Qu7d/BFZ0ZornIOGn3DQkfKkx4uPe1OEChrYRbI/wrRzFyvalW9mMAvKSo2/x3BZPh1Nevo3
# DATA 3CTmr9zfmXiKP7OVJ66pixjHV7iiIA78OXvAM4P4EXGE3yS0kCCISNwSiuqv/4pMTv9cfgHVIGNGZVGrYd8pVk8tU12Gh3sB//rT
# DATA WY5Ir/jn0aTz9MSkUXHAhcqWQvCKFE4aFBCvFIUVQwGS7Xz4vIYqWUnebQPUPMvP5KmuOhaV1plC5zEybZL+Se07zfwFrsh+8mR6
# DATA 8E72HdwHJtQGapToGXx9rdW49q9Sm4xiuuwcldw1qZVRglCKajz06Cq+YMA6TBKgy3PIaNJuYveRhrT0VlSVHQ06T4sWVVlhT5D6
# DATA 8R+VCVklQqbsKu+EDcgrB2oXPpcJH09GL85Y/c39cA5pPXnWH/ZaabfT652lRu+i57b2nTtXrLSijeWDzJ1cro7nt/adoKxYOFHX
# DATA iB5NJI+KrKlpSM1P4D4cDQktTX245KJhoQQxG5plGMbWQYYnS6Anf9N2ClO9Un+RYzvWfNdKOORiasmWwVnj0Men/aHj864OnewQ
# DATA nJST7E9qT4prhH4/IfPtk+KdrLb/J7dhr9ZuZwF0pOUNweORZIb0D5wlWgCeOn50nTD3+O8bB7zjYhYkEMWIG65aDqtDG5DFz21O
# DATA +9BCikGQBPSpYLyHEDCQ7fGc6Y5JwLccREXr1ElfoDN0m0tfphyJypXgI/lb1fRS1RRmw3GDqxDf44iDrOye8PcRh5Mh8XeZUK6C
# DATA zttL0qNRVW6sN/X8He1h0aBNgw1kybL/8Ny73NI8Kjw3ytYe7h07u2DhaBNlp87nPP+ATAVvl8ghfk4CxC9QViAh4Su6Zv6cn3yB
# DATA 0sTvyFfhC5Ao/hae/oaYziTHGImcKcht+xJDFxm8xHCoBimU9JvXf5OWg9HpdJsIqFNPLLVMIKcxS9KKYaOEQwLYMvokfSThsUiY
# DATA WLnOLRSkLA/y+4TKUWJlWh9H3bOr3Ie2Dgg9VWuygsxilAtcpZmnJqj5IAEV/lV+/iW26IQ1Xp5iVus93nvvvfIGCIj93F4R6L3K
# DATA rNnrqwgQvR5CPZr2XEdWbSk+K/qeKExMNTR8TrBjaB8nQbJusnGYRHgz8YGkEiw144cS1kvAoVUyZQhRpuvc578cWNd9s9dI22s6
# DATA hDcC+kBpPTxYMWEqjCtGk8wcjGE3PdlFST7KJELCT38yGtKNmGcU7g1TzsZdRCSikjAHmScU8OBzPfH7SoDHJSFfMEv3ooidXGaU
# DATA ScjukT/96kVquRXQUpKWM1hW7gvKa9gVk5XnwA1xWUzKs442gnNw90X3Se1GsjZQIXVCjVzvXZsjX34r2TvOgeMW00TtOjxNndn0
# DATA eDTpw6nrP88l8HCYn2Knbos4y9mE2O41RkDW6WgU5tw4Uuap/rCsC6RJmfSfEv5qyz1etCCWFl0H9vG61y265nuBRMaPjJc6sb+8
# DATA dsCAqUoILhOoWfDUUjS0qLoalZQd540onbHuAqaml9BMk9ft3AUmNMtfvkVt8ud2R77Zd8ofkFM6VqsOKdoEqFdI0AU/UD9086Bb
# DATA 6KOpHCQG2QOG+X3Y9csUhGo0JPKYBECBCpRHcDi8YFJTiTlBdXFvt84UNneU1iXZluqlojjo64XHUSadB0N3ehkIjjFpOYZh6lhm
# DATA Oam7/kZiTK5hUTVW8TdLr6XGFV+BDfZBFpqMRwPxBqNnsADLZAefiXuhA8xp616UV3wE9XBfEoQrtUQ9uWbpWlA13u+S8VnwUdz3
# DATA 5Li7q8gkFTjw2iTSGZJf2wGcx2rT2wOtMiI0PO3eX0HFFbSbUmIqVyaMTqYFs/Qx+KkFJ6Da2Vcev4ej0aBmY8XJ3zzo3SmvgiYc
# DATA knBLzTZuFRJqiHg3E9U8fdYkNw6QZ/Ix/lHjbWTb8lRosrbmuR/wa3+fT6QLTT0YM+BCRlycW7IGdhKJoQjQ+NNgdSrqyntDtvWH
# DATA vhjoSTPE+4OThTKAkXMW/kRIwrK03Tg7GaRh/2oVFVDax8b0BR4GNkLTuMlR1i+RBTlnKzwcIuMIrLU4nVpvkKOLSqiyV9o0V3lf
# DATA R3eU9kkOvFI9QGs6yaj2b2Qq8rs/JJBQ+xE7qwGnmOSnncHAvmVqJZ6RXtiTqabemJx8Z2MKz7Or0pwBzwjykBpnQnUKya1TqYKv
# DATA tBbXUP+fcN/6FVrIX/+V2Hl+4dyr9J1Jt4W3MtLbQSlU5bnYCmic5xsWxsH/jfEpMdPsiPpkEI10nXJVmU+0Ch41pkhuleRCtHsw
# DATA mvWOBh2CaUyfdvFcZwv6yPyc0YtImYkAORr16rdkC/tZsvdgt2RQsP9Hk57WRItJZwGrkdHAq5228JSYL/SMIOR8Mc07ZJhAQb/X
# DATA GcCXbzYDP2IHC1Th/hleuvFW7o9feY/oLrl2A+zzLrx7qNzMdT+zuL2MB4mjX3CAi40Pr/9fiLr6q6rRfRGqpH/6+i/9UZPKns6+
# DATA daLxZ03TCb20/MO/2Ebm6BEn1Lp584bwtBeTzlm0EZv4sHBp/57T1CYXlta+bZqbtxZkzjQzTy8wEOelOwFsdumM+9QCCi9mtupm
# DATA TOdkSLoxf/n+K5sSXv9Nsv5os+4sFsJOCA7FT5PPoObAdcEgT4jrgixgcdyZsPZ0jrVWnDVillcixI48EzGWYa1sMaSarFJWzleK
# DATA lvIZql9eidtWaSOBG2pCAwtszEYgMwNokm8YyyejAU5GTVusHKOUGT0zLcGrMqapBaze2oMwOpVLnq+8MZ1ZE2BX+nhCQOH7KYx9
# DATA f/XgYn0JWrNnGdfqPg8zrEtWku12eDykZOZ6TcJkusy4Yk6qBmgRN14gd1r2wy8OnMmo7pTmKfPP4H8yeC9xpWyl5baRvPoHoqp/
# DATA RT4mP0Xz4C+oOAfLsVlcWRURL/Ar+pSfC1f6qTz8lQbQ4Snx5Cl4SPpKfMnLlKpZMEJYS8+GK5Bozuvw5FigXThF/y/F1v25PTXs
# DATA gUVoOcYlka2gFik67HSfzcaW/wI/YBcKOXHLDkzinIy+/L0kjla5odEjy04ibVSgdGsiCZ39HAmmVWkFiIo1bfElhamDJ/BfdHLk
# DATA 7d80cnVJmvVzSvKFopL+yZehJlxf4cf4GAFWm/AHS+6EiccDkW7xj+zcQnCtkH5d9hUVsexUCAxK3jb82ufq1dzac6RwhJ4s4Jus
# DATA 2Db2QrjPOy1bwoXyup1TRf8oNoYrLa9uL/iLrmb48kOZw9QzC4R1Whdkt2pelvzoCNgRahpb4nriUNArcSooySZC/kqjfKk77bAw
# DATA tTPTaKo72+lDAStY2hZXxQJb0CthoaN52hYoK+ZmUqtX3YXvYTHW/nu2mX1BuRCdRVTTpacyE8xoqVyFFIRtqrQrL7AM7cFltu9W
# DATA Q97yaOYJgFyvSOOlGnuzwTSqRD1pW4fpaJIXxzUVdKp7X/flmXqFVcBfKx3SzS5VbaZJLfdiraY7XiWNDje/7nbktYUqRKDCi/fQ
# DATA fIlWVYZ37g8bRT6VfAC1VDJJsDbPBb4gmz6iT9DHzXj2d3rJJ4ifpZln9qESjtmHv9FJAdHPhR1jUt2cw0KD9Nu0R1aedyYrg/6h
# DATA QYBdAaaaLu6q/H/ry5VmmAzd+hP2RP0Zh4foOHXtc+prLOCSDpLGf7FvbyxY/IJi222Z5QvlhAT//Q82YBTNsdLPvUxRGYNE5rBP
# DATA 6RtSSc3HHMmcSTjt3XyCCQKhjMx/s3RqiBV2em3MfK6EcAtYDZXJg/4P8l5bb5d92QTVC1pth/UGw6yFNoCV5m9FUV3ZkM6Yg/2y
# DATA emAPN7Kdzqu7FNneVWNEJBZrbx5YWRjRf9iaKKficEL10N3zUrKbgXa5iOB455UmDfiEPNDIDTTZxlNb7yCZVx0E4X+nkj/S5dK8
# DATA 3OcKCe9DFlBdqIgd2CWlCrgHOAFmC/qC/xffx4JiIf6SVIFfocumugL8qtJpXI70bfaw+K1gX/6EJXr2CyyZaye51oszcwrm0e99
# DATA TUUPolXsX2dgEccSoOct87ZTW/l0RGbWgVWPr5Gss+dkVGIuIbOVBW1qOA0lldIbez/dlR64W9yxlDykwRpgfWur389RXcrp5Sv3
# DATA uyh99IfSbBb4QTFuHvWSz8KFYm+0KzApk3/i7BW8/SELEB/S+Pby8Y+clZN+2d5b0GPruEguOS2cwZSGb8vtESJAU+F1ijMgAdqN
# DATA abHr8iWRXi/vPcINSt8hH/BKsPUKNpYrhGLp/TkWwXpiSS39owsLcCWrtmO7VQk0jOeApcCW/1dWJXv3dwKtpNjJUCvw1SKs+0tB
# DATA 03VhbVjX93OK80MM9N8a/XJk5LEB+2+UEECfO6Z8LCmWWrOC3t7g2pSB0JIwvRdUT3A/8YLsQkfbi9hdqWkPx720e29uhCUpXrY0
# DATA /WXuJepg2oJTjZ1QG2hhnXNTsS5UlokffZJ0/Gug0DU3mFp82Vx7iqUeyFyQaaeZwHK5yJbQt2m55lfrFC6hUnBc/uwWXc9EvRJO
# DATA ZpzAzUh9qyQYdYWj5VKAT6QFcgaWzXMHTJIFa6on2ubTnnbHEg14gRjI/xxDEgXKtIXt+h6hP/UuBbeRzEjUm5Ci13+v4xrQuOAU
# DATA 19rLL4iV2QpLpcX03VQlOxApTr8k4erP3QApo/nRti/aydXmFvxCldjdePDh7t7G+oP2x3t7j3bbj7Z39haRAo+01SV5WVXXuVH8
# DATA /lIQzi21r7aY/pp4908VaSaSTpUku2pkwAz8MCkXaE0mHm1Amvs3rPlSoQ2xvWWM/ouq1gwBcGmvtGKFJcw9WHVWlZo+pItrZaQL
# DATA vv+Zbsj2lWd/tF4o4ZKvS1y/w+YMiwdyHfuOFQQJuWNQcHxTX6Yf7mxv7bU3tu63728/XN/cwiumbT2yRv5ofWvjgSmm3hihF+0b
# DATA nCjdis+Ch94ksqsqBllhXt1qC5GXkh5b8Fi1GnRoTBGLi08bqZdXWouabtw5Axn+8QftR48/eLB5T02FaojCA8LgIxcqscoJd3/I
# DATA 3lp6XvZdVScpeIakiCWB/7TzPF+OQL9pP94lDY4V2auRjWPZxKL7RgqqVHM2W2sxnoLNC1u25dizXbe0JXkholnJxYMhaLrERDWp
# DATA JqlLLoJnhKpEmwICPq5Fmqtb5MfpWXgLcK4JpXeBCwuvqsHR6TDvOQ3GnBntm4j7RT2+CbO6o58+yKxtNifG+dIEIna8D5YuQQO+
# DATA yUP4MkIrmhWU4txdatlmAYF6qFCWShc+Xhpd4kvONq0dG/gMWq4Vf91cevM25i/U18E3XAFAt1/WSXF4FFPnwT5ZVOlXRluJv4/5
# DATA ZUqppeD6r4glO5erHlCMgAQjWIHp97WHhkWKPXxPZlBWbILUea6zc8L+67Utiq89H8pOKIst+guuh+3qrcQ2n7ICXF8guQx2kHz6
# DATA qoWizmw6Sv3AgDe3MNr1lvoo2slcZFimoLZJe36KVLEa2yL+iqT1LXXCkoZbqseXdn0LXBu/cFPm/eJ2SR4GHTbnXZ5S406gditJ
# DATA qS36r2XpazmGE2AE4nTL/5BsixbAlm8PDPGs8wlmfweaKpu8VXPonX0YsjnbVpOHymZ2rX1VtNK6hDmWUllDSDLjr+CcqlLXMLua
# DATA R5z4UQxxYQ9hF95TVbaCRsizmdQ2Lemo5ylGTVePwQ5cJ+pWNilEDf2JiZHqzKtQ9ZEdEK5dk089skUzYTut2YEJtRQzL3aP0bA6
# DATA zk/wTI0n/edA4OhnVupBH7HiwV+OS/bCvm2+8x073LTLYFNi+CT8SQjZoSuSgE/9uyruU5dkG37HaPJKxAEpRypFgnuYnknbpfw6
# DATA 42As8mn2lJQc7tvWQ3IvpoIhWfHJJWWEeRVdTlwom73YPbNMELCX8cCE7ksvq4MdzJf+dXSBsV5pLdD/SEQ6t2p8SPmBq16WVj2c
# DATA lUig+jPSTnjeLlYT6ke2FM8REJe5uWJX6lZ9upzYPVeBqQzqMeF8/mJUiu7fSh4QdgSDps4KSWzPmEFpkYxnhzCi5PHOg4SR+Thf
# DATA j0BAMBISzPAkL4rGYjofDu3BRJKTfMB5YIZCAmTzskdgaXyrfDYHmKo0y0aZKUOq9XC0h70x8BabPto7QtVFllRloth4uLX+6fp3
# DATA N9qsfYKpY//lmFaHlkU1kjnYO0AZFhxR2VaXERFckf77ws5s8mW1P1tY6MCzAC10pCLV4KU0NqVNF1NJzaFPUf18wsg3eJtdEFcs
# DATA BiqmWZ6utARfLEpg9Uch/YnTcvPBQcivvdqIkaC7nwZ4kFhA07FvYfYOioE1MbsFwZgc5/2JiawWoZihOl5MBRIHOPeZ0AETvK3r
# DATA QcseuxmjxU0/XtZYu054IuWB5ujELDbPaqinE6AJJnTXc9qzk7Nx3K0Xn2wH29txynNDczntg8RfOX3Rg0zpKiJ4d/i3EykYK6aR
# DATA wTiJhKBy54XsDzX9DijlAqsqvNMeK7mnq9XkaAetlOOMrHDmNqckxNrfZT54QjzS1zdkKxulDlNnkT9uDSVJVulvLB1d5iLsiOWY
# DATA BG+aEMEZDpNyxfuoByAaSd8izvYCnmq8hcvbg1g2qyJGlmXDBbHh6Hc+1lHb3XwZDukktwO8e/m40D8OZ/1BT+Li4XpBahX0gKgA
# DATA PbpW20+XewJFKdPEXr9cJbnbkQ70GqfdchF7vQkKuG3ZbEWlN2bind5ZVUC2Sugt3tzKob5GqvVmiIFqIOsb0I3aPmLH5y/y7mza
# DATA ORxQXP1mGoWPRxdDxg+gnaVbaoxh52WUSFqtA+n9l8esDScChZ1BKoHphiiAoU7w+KPZtHVjdVUUyJwOw+rgrv5zw817cRGnJNst
# DATA hZ2S7OjX5NWv2Ji5rCLTXv846vVmYme/VLBDjE0t/nT/RGoW9Lz7NRxEwsany5zQJZD2kGzZYNASvVEO7sg0iWMrDviWjEdikPM8
# DATA Y515bxmr5fuyhF5kUXxdqU9lqTdhA+sofLifRXZTJNrA4LYuzCQXtGDYjM+KQ5eAEvLPf3M2eDnWNjnhLQ5sxiZEqWsTsanCoEdp
# DATA sWgcPqf4gEfEAXkOBLF8t6LhPSi1UtHgKVdpeCNQ/jZXVdxQqpBKM0f7YiHhuJAvwYVBe6sbozlXEMHJkmEIkJHB9y0i6Chcb2M2
# DATA JC+9k36B16b26JlXXehG5QoPXE3dQsMSACyvEwYYq676d8KwzZxzKoJsbR0c210wM1jXpqtzJRA3fMuc75Z7oiPiEfsMsDgkZB92
# DATA YZuUtIsTlqBVGjGyozlNWjEvzklTHpol7E3aY6+yTCvb5tGBqBDgyFMUSU6n0G3ChiiXAVgqT0F7eJaf2cDPF6TFBk3YinfT87gI
# DATA ZIPEUCq1vAqd+CW5GCHX+feOav7rP63mIh/AyckBtWHrXHQ5KVCtylQNXGn5ZGFRz/YgBYkDbU6hqz+ZB27eSOw87Mq7S3zFMPmE
# DATA 9lV1zCKXPjCO7HUR2uKCbVMXxNpG+kC2IXmE1E+4JgaGBips2+NOX7HIwPpCbM48rDNEGhd2IJ/mWRA8fQ9LdCavT0kKs/JlNznL
# DATA RKbiDEp+GIpEKw6Tfd8iAXK6d/1vsG9MLYtkNBV7/1Q0zC/VlDe9Fagn9hxIQBFxeOtx1rCiN+ALmFO7JCID2yXOg5vE4oddZXnl
# DATA u7tGtYvMsrNZrUb0vT/KFFWvSKaqaynP5CNxGEJWcu1R6IxX1IU6TgBCsSkq/olYpIQ/6loEd45rCsKpszlTY+QvNuzZclfdNfBf
# DATA tKo3q0NLo249gdbG9RV3xM0DgTC1xcHypn2KFivJ1XtyZjDiikHwK5SD+f8DXyXI4vYkH+RAeD1mFRuc0rooI6Qjw7uAXE2X0Ue7
# DATA m/kgXudRUEXRfuojGpKZZhkUoug4Y2gipUCW7EFsfejAirifafN7OTYi1+SPVCu8vIn1y0Wr5RxwpEC3+1lisSybG10LeU7Ij0tM
# DATA lfvpm02WquutTdf8c1YlbpeBKC6ojYzIFzryo6U8mJvR27IAMGKkGd2A1Z3YUb9REioyIpD+l6qz/7AT9WKaY6UfXsmn3RUqtWIi
# DATA RqhMp9cZTwXy0oslid8PF9Q2lKZnc5ShOkebZNmgHzWLPdnB/Fp2Eukqe1vzyOoFV9mAxaapA+UduYEG6x1qgtJsHsSE0hUFAW+L
# DATA s41FdUsBQzNSkZb2fJIblYtiIo/lVb+g5iqoqT3onI1mFLPlcPKQ1yx4IAN+U8raoxcSXJalxZZCxPIP4PsN+hNIsXVldVSV7k1W
# DATA Z1XStHyhtEpviLKn0/mVYdqYo9eM4tR6CxKD6PSQbzQyTgCelS3kUvR2cKlIL+j1DO4mD9WlZBHHTPY1rAuYz8PO2L6DzIMBzXRy
# DATA Q851TYp9JifNRfRBcl3Uy3bg+UTG9EWOHrUZbukOCJpEjU1n7AtfVqH8NizuimZxKpI/2hUnNYlXp8pbFR8jL6mVTcgJqnG5Azyo
# DATA pSudcX8F8b5XGI02ZVs4tsH7YkXhZo0R5YT92q38wQ0ydrX5bc17R3zvY5jxAbx7qbCte3mnJ6DsNLUnI5iI0bDfraHCfO06IxSd
# DATA HiMYeVDgjv68WZ7xnfNdUpc4oR95aSnLz7uU+hLYFcxcLMG6FZ3pr4wrvGn/hhJh21q1wNkAJjj+0eGod+YCUKuekiashvloJS0t
# DATA zlY55LmXLgDrtTAxIm9576nW8PBWld43JWXX9osHIzg+6+hghIadOsUFV0Cks+7FqGlI24ZKMrJs/VQnkmLnYZUO98eYYve3DO6C
# DATA Idy/o5jJX6AmLiLYe2sgPMjOi91AO1yVmohB8hkQBETfSR4mXiPXKmCMUCrBNFppkTx+vHm/4cuFkn2Y/K2ADnH7XQn9ubl6M6si
# DATA C4tvvviga9u7NMy6NeV1dypgGHYibGMTLkwoCx3JYpDn49p1YZRx1SkHa0o862+9kHyO3FfKUlnNH736J/j77199JaZQhFpllJ5Y
# DATA JugwaPbXOhmLyj/BZss3MH9eseSc+fr1/90gDvzi9V9j6K+fLgZHl0Z0tCGnK5e7tDX2GxO8+sUYYTFqncnTwiS5w19IXyXleUvp
# DATA qFNP9UyfNdgeRX86Ol96glpJExIUqVj1Mo10XFdfXYWeNsfawxtkwSrQ8LPMzNwyWxtrmFUNzxyhS+p0P5OCOCiUor8b65OnM9w+
# DATA j+hNzZJvW+12b9RttzPrywZ6Bnbkk1qqe5aig8MI/T5a+8oypA1DKlODbb1XpntrNJRj+mikAeFiDcJNEfEe6wQ23nrEaTaB04MY
# DATA 17PNi/FvjaTidNdJi1mPCbXVXQIJbFlLnabeRWNnqivHy+HyCffM1F0GKr1AXeSbkt0uKyOIzFKsqja4q6uLbIoJbWnPpHwBn8JS
# DATA ePY7Fer1NF/uk3huIHlxt6aeYUGsBk7uwWg3UKg0QQ+4+8kjl8rSP1i6qGUOxRiOXPzNmnfQkOSqbYz8kElGJUS9NJkzGXamxwWd
# DATA J2iqCOi8tJdY+zThRiqIneqkjQnaR39YySNAn/Ad0x2D/OZFkB9y9ZRfJkpMHmi0Efs3hzjTbxvMO0wqQEmwvbnPykkdh6Ep8mGT
# DATA DJuUWOTDzsrAKq2j7nA6cFiYYxP26G1pJm7SGJELGCelq6XAsaErmSTlvrezsb6nUnDv3P90x0/HXedkYKYZvhsUjaMeNWDnhU5P
# DATA U7oaYAuuAESjaRzhixr+py5PHmzf+6S98ZkrdrrcMhIOyruEJPze7GRc2IR/7qZRKop6kg8L9MTuFN1+vyX+lGiOGk5b1zNkQLCw
# DATA bXKda7dpv7bbuN/a7dT4oRb9p8PZCS04/tkZNHY3P9rb2HlYT8zvjx8/sr20+Dn/U+MKdBbKa2245pNrX39aU5cTR9BhjmjLJTVb
# DATA HNUy6if5GYuiEamcxa/dM6DCJxsv+lPLXutBAeZcmcahuScO7LTPpSVPjMtU2NyrfzCiqr6MaLk1cJmIuu/NcdkjYCobCEVgYTCM
# DATA 8nevviSUyT/6w/8u+L+TzuQHh0A3xmdfXxur8L9bN2/Sv/A/798bN26+d0s9k+fvvXfr1h8lq9/EBMzQXRia/J90/b91ZWVWTFYO
# DATA +8OVfPg8GZ8BHx3eWLp69epO3unBeaftAXd0hAUimA9y5qabe5FMjyej2dPjWAAVlG9ALUvC45Qcr36jXQmpDFKs3lQ9has73Z/l
# DATA J1zjjuHCrX4iF1B/j4olcjbBixgUUawUJW1VZKIbAyqr/sQ21d/2dd575vTV1dTpp7N+j/sgBFP1gS6WQOXhtgyMpTuAASXansq3
# DATA X3211NcdGLTcw3UacDGEgNRwMsbESv0evLBzHrHrCQkAEmJknNWXbPfO6nzmFFcLfKiY9vrDRr/oTKdntdBBzh1B+pCdQBMruAmq
# DATA nfTRRZ1l6dGQ0rt1GK/8RH3fTFxJWLokS9+Qf2s8bOJRPHLmNP3heDZVL/X0bo12claR+2pVVKyod6JdlaFxLAq/aUvxGt5X6KYG
# DATA UssYzR0oRJ4UT2H64TjAlq9jckdoY+78YMO6fvgDTdd57zYeHDouRxxqRPotDO8yg1kf900P2+3+sD9tt6VnrJwdPYONkDqoLUbZ
# DATA zNdlHWuHfXWcuyW/u3KQfMlabw2icK7VaiY4D21vbsp7N+E9Z4XnP1VW+KjHoDdHj+FZx8wByZuj2dQ6AzDfum5VcxofT6ulIC7I
# DATA bGF6rwe6dv29xir8vzUcLGUQxzL4o9lcS88X6fFOfjKaCq0r1I2eoxN4aTsJpybf3f04mc6GODI8DFgitcOLBkcNWkv6ixaUV1Bn
# DATA dV9BuZ1euF/JPiTXt8+WPxxNTjuTXt5bfjQZobdhYpbTfgt/4TszA+c8dyapywITJOkCzt0OLWTssA4oitvm/NnHTkNUkLoEFefi
# DATA CYzpH5XULs7nTpQYJYyy5gUdNMcU7mmFba6IH9O1a/Y8njtIw3ox3L0gZffTdU72+gOJkkcF4wc5XF8nRNPM535Oad/RlgwXpblI
# DATA 5aOaf6DF1xc/JrqI08JrYt2P6G3WkLJZfBz3OAn58p7AKbsT9WL59PSUcm4u61YZz9y0GM6sY6oHHpIDhcZtNcGIydoNC70FT+pH
# DATA G3tiTV3LFnCRhY0S7rAda/fg/KDVjrYOTmAL/6PJdkuTbwcOJbSB0JXX2td8tSaGoGxiN+cZxdxs965J6sZ1ZZCy7FJlZinEfpaK
# DATA suRu4n87z1rkEy8U4VRvMAcxXEQnT/MSDy9hy05yV+5JzH/4QkYi7UDGEkTUulNlJQxxWF10IL2/vJqRxt28/n49eXf1Ov7nBv7n
# DATA 5jkVUxv2TnI93rRtygEaoj7ISlc/iFqftzC0mZOjTn+Q95rEMRLlOWsGkdmBa5GFqEVtVPVkjzdvzGJVMXm/91mBT4Y5aWxlYm6j
# DATA 2RAdJk6gaDd5tL27h7uCXA39iD7sHNzuTsYcX2SMMWGu9hpF0h/BRp86CR3zYjbAQ9ybNtSNhXD5vKrrWACf/QBab8ym3Zgqq7Sy
# DATA fjHiBMdcWUPi/Gvp95D1vrO62lxd9aINuK7G9AdoiYjHbOnmpKyqlb9pRTss50u+6BSqRM0v3TB9zkx/pavQ6e9ZdsXh83wCcmiB
# DATA zsPFn846PZTpRtMOJ39FqJBOf8h2B+1TjDc/h8VLbleshS3oShy1oCbkLjOBWZ0NBgROX5uk++vL3+ss/2B1+f328sHLG/Ubt87h
# DATA Gy+it1Q+ZZG3N8qZWR/1pyS99wzOf8Lz4G3MSQ4fUqSRlfO5fdIZk4DCdyIUUNbv7W1+d4PMDHDzgrsTOg2l9zd31z94sHGf5LD+
# DATA Cdwn6fGDzYebe/w0fzFGWxI+3fjs0eYOPx0N28ecPcxUofN5mbkT9xWdPMP0bu6MDJ8NR6dDpRdIVE1LDMtxguiM0E6PEqfzootr
# DATA FnDjNhVgDLbVrO6VwM/a00nn6KjfVWXsZV1N7rS4Cfzj/dXV99bef//6uzffu7n6/vtr6tZCpagHkULzRrc5JJfXRHoBe3eGN9hC
# DATA LyI6Fz89I9ksMrI27t5pWxXjQaTDET9Ps8ZsPAZZ2OCDqfr0DWVru72zsQvUF9by/vrn+M+nGxuf4L8Pt7f2PsY/Pt9Y37EvK2UL
# DATA VUBrowk6aFPziekW+wx1JnjoCD3gIOgRcgFqyDbd6tGbft7W9Sg0f/osOcy7I4Qm0AXtYyDQ7Lzj9nEm99WWPDiwd6t5TB3Su9sY
# DATA KPzGt7faH28/uI/1nxWJOgO3yer3nI8r8rWeaLX1DQ5h0fNTQ0cMgWKLuqZRnJMVV9vGFflePhkBA+0MiwRjZOnACrCITSoaycaL
# DATA 486sIK/5bpfTrpzA74QbSOSAN5wLLm7muy2/UX3gYDbXfN8ZmWfaU4bCKPJxHo+qooXRhSqctrnZZT5nzv1JbZEr9h7x/M38JdtR
# DATA c8uTjpWafXPbwOgkR7PpjJZqiDa5IiGnW6NXsq/Xsa1qLHjY7Yo99LhALyVO2gQCTfIDWNzbIC9P4VrPXTzpnCXQ6pB5QWdACBBJ
# DATA MUaBX9GOzlNyRV1yWPFLw7aa4imttrhKca9p+zpeYI2cweeBX6Wcd8bQIHmsrDHXgdgtr11fvrG2d/1G89334f++FwBqpNLTB7ia
# DATA H2DMKLQnJNx5t6sIR1NPLHpMEAvbRPo47Ax2ka8TMBKKq5Q1E526asTvsyyA/EotMx76X+uRACkUlM40xrlY+9xrd6ZpIKbtq7fr
# DATA DCjtz531rZXLr08AKqYFeZba2YJmFjFtoXt8TUplyTKs6fMBhoPSrI2+zx4CxXGnNzrFcNHCGoap5iLke4yane5o0LTOgohcpHUV
# DATA eCLWPlvODOo7kLoouVBdBRxjEGbN9Jq9HOjnY1g41DvVrKEoTZ8Z4CP1hEraQ/WKF4Up6kJMqL4p1ifz6QezePcFpfCW0vuqFvb5
# DATA 41FmfuaQSJhltUZb982oIV2Vo5Wbz8ya24LqqXsa+BqSuWjm2Mdvk2wDt30ugb9uXF+kz49UX7U+1hFVbTFVonngTxJVJ7mkYnRJ
# DATA pxwlHiKeosBUECxVvGdboyTcwrZm184fZEn9DgxOuVbbyLKWE1Qb3ivikTUIu9NSpypMQPhzf3ntwN8nldeGtVv1Wzfx3gDNZYss
# DATA jB10zWpcpe/rJMUxmolwR7DOeJA/7XTPIp6yMoHh8qRUBe07ihSdHYbXt7rmbNq/jrJ1yU0MbTPDXt6T0XwruaeXJgGhCDbLlFSU
# DATA ymstyZ/DGE6Pc67/hDQ3xIE7iIiFLlEowciFnO6PTIn6+aBHUqZzZTMHJyQrLuUgaqpGa/hlPcbAyjjXgSaKgsfNvXJIkrxR88JW
# DATA BLXN0OcSpRr1lsDB/fs2TT5dWjXSdZR9r1MWmSs2h9L12kUCs52pGyan/3RI7OhlATPLO8FVbRROLtKCfVgIv0wfnigTJ6jSc3tD
# DATA IcczPYx+dEBES3XLBCEp8tPGRmudcd+5eisyCc+VVrdG2ieMMsRoCzIzrxyeLau9Q7EZDk1AkUwHjXWOcjSMGTOBjfpiTJ+2Q762
# DATA ktoKeQsfg4cCywJ7sM08hsdhJdc9xKOl4m0K0jOTvIj2HbLsYAputmXgXBoePTo6KnJLTb5aT9bYC8KtVKGNzZ2r73CNLaU55J+E
# DATA rvTHJNzpN1y9y9hIxo0jANErhhDdT+mXm6XReUGbm74IAyKwoFHhEEQP5rxYjKrS9IvzgcJkhcscGaJphW6zNlA97CQEZZjAvbs/
# DATA 6qVePCG6GAsW67705iCMTw1VThkDyPlmovJ+35+xsSQXUYybppDGgkDdsA86b6QXjJkP0Ze0FutHdpvnQt1d8EfmZ1KlEhRPTUvi
# DATA 9vkQhOJnPit0JgS7aVVzN1ZLmTpFuUCqYfMaGc5v1Xsl6F680g2qQu6gqPTO0TglOg1y6XfwxsW/aZlbVlgGL2VwTXVaZeM2uQ/n
# DATA DsWgIgokbjb0HPspSI99QmfT8Wxals+yzJ7M3jC6y6QNwDU4RFsy1HM4Qm8arC0tSVTuNA50bTR4rgx/uqyAazBmciHwfuTwrVC8
# DATA 6omPvNE/sr63B0WOxsOzmvUWeAHWny2iUoVxwQ0+QTvBGV5knAlQEXRFo3sMHapZRNbqmmynFvpK8Pj5SVt7O9iSr1XM4Uhof7fc
# DATA bRh1997j3b32+qPN9t72JxtbSFx3VOJW8oFi83CiEzIqFXHLqerh+s73Pljfaj/e3djZWn9I6helM+30QHiCGrRLj5WMUovx8eoe
# DATA re/ufrq9c9+uTn2CfbImRzsVyE/NMlBC0zyD+rJCRfWxEPWE+tO+0zV1a+dilSf+ijIBxrG3uSLmC3T1LyiI2CjAooyrL6LEMn+C
# DATA uB6GPe+nfU/SsC8juA2N/NNqKQdv/qJNFRrBh+vP5quB+XMub25UdF6wnp6d5dcwfRirKyaoe7e1ial/xHrbRf8HFspcnS2VhQgL
# DATA +0ZkVWyK2qiI5Bx3ztBQW7dVu671JTI58tDoO5XrtLqTwd0Cr2W+1ZdDRdzVZRnPelBXfbJk/4MATVpXZstfCoNOXVpUIV1ltjDv
# DATA tSgBTSVjoLGlv9c/OsoJ84xvBLep0RHMGfISkHg9bkw+9jp5vXSFjoXMfaomHx6qP+3YmmZ0uBZot7LjusNw4xCVv3c9QQeOUtdv
# DATA qo42lemyd8B9gQJDGPIO5ZNK5jmKuz1UukdlQxESzdOanpcyaBtG2rBlPhEp9x4njf6AJ7RRKUdr09+550qph3alIxEUmslLI2Sc
# DATA o3TY6Z3BQ7jBUoDpbP+qWpCrnO1ppiAmsLjS7XKuji6IJ/zpnM9QUQdse1pI89z97Dy1u0jKG/IKFLLBuUGgiqY2/JtEPponc13z
# DATA aNijSQ49eHo81XZzmyPCfZ2F50ayQ5aPxCyDG8XTm5y1QejxAzLS+7B68FxHBbJhnslgeHTcOH8dYXMGhBXHzE6d6T3btZiM+dNj
# DATA OCTYte/QTk/gA2RzZF84Q4W13617uEEH5ePFgDKrMyJ9oGJetMOowj4gpagsuHrA00i/TG4cgsmQdbcvakQM0AbKSZaETBzcVmbs
# DATA CFksp+sG9rGa1hqX2gikY/RSV+pu5UlQJcIDH1ZDkYNqhJa5ezPe2reSdeObhPYVkH8HI2C3omNKNDALe6CTIzGClgy7fcTEJtDw
# DATA 5BAE1N7gjO+AjWhDTnz2m09xfJrVtVdxL3ldxbzKj/I9GS9rszH2uY/7e5Lj+Rvrcz4dmfmIBvfjVtdWEJN+PRwTJ9lcvOuqanNm
# DATA KiuPuczNZ93qtg9sCNiKHjaRHcWvHayp2N4rYZJqAHLGD6LsUmThCHu0uHeEwYkyVFgcN1XKDXc/Xr/+7q3dxw93ya+F83xJGESj
# DATA OO7Ay9rYg3k9zl/0+k/xeJKaJyHmMeYkkfD7yTBlcxBJwKSPt25uTwejw1p6TUh/lrk8lClyT7iYTNNV2UJXD5DV2ZzRLqSfczHl
# DATA 1uaU4YdYwHAdfy3mMrrOhHTWbP66nVjTTXqlgpqewWO0vovoJXwKJD8+pqMeHao0Gop+qSj0MKaZ5CF0qE39UPDbkeIW2Yl+U9KK
# DATA e5VaqCXWHCzaAF1dlvHqooLbyXMOJq0D095agxt6rBGS0sLwcNv3S+kOTWXW67LugHiyzOBssbjuWE/OyExQGgUefqBuQstyE6r6
# DATA WkV1RwO6caetkZbcvQPio3dXVy35QQVnm8luJmv/7Uf/27voB8j3TW1TjNzpdN4WiaqdG906L+j0gncRKzKV3If/ze721n3Coi69
# DATA qjDBudyNQz/VRIZyWLBUSfIl6m3YS69hmbksAkDNgzSMMKdQRUvCoaDZrDyQdu1fQrypnyfkm4//fG/15ns33fjPtbW1m+/+If7z
# DATA 9xv/uX06TEZDEKanhOjUy5Ons86kl5C94nbyLM/HFOWEBwx4CEEqkF/KmfGBeg4HEotHI0Hphic5tqwQTnnCsAw6LhOO4nCkfvTH
# DATA koHvzSNDjwf5C/NjNu0P9K9pR8d6moQ3Oo40PxkjqVha2kMXw0TlPEQ9MWPf0WylSzvb23tKU8/IqbrcMsHoaWySbOn+xofrjx/s
# DATA tbc/3drYacuX6cpoPDUfpUuPtza9GgsiSj35t6yBhoLBypbubW/t7Ww/aD/a2UYkQbe22dHpip3urtHza8Qlmoywx7ubexuXraVg
# DATA gf3eg82Nrb1Ld2XQ55DAh+uftbGC9gef723solOkCZTRL/E5iNA0he29jc9oftN0//GwPz1Yum9Jc0bpT1tftFm0pkvreCVtDfPp
# DATA 6WjyDOWDhngE9TA9wETN89IH5JjVOgFZpk8GbCm3tC/JBg+WkGe24MKIefKWNl7k3V10O2zpMynnManaOCvUK6DdClZ2iV0qqZvI
# DATA qVog8yztbzIo7sHSpx3kdR+cRToGc6GWdOPDzc9wdvbNTGzhTFCs48ETzFw7wEwd6hEw00Nc0SdDWyhmvIgeT6IugSeoaKVq6dcf
# DATA PcKWvIbu0coWqdkg0qWjdP+l+fLc7Qvvh2Tv3qN4RyQeV4qx2cJ0yBj5rqHo5GbDoqgyBzKVnSPcbF38HckeEoKG1Eyq6HbG6MPa
# DATA ZpmbH1YkQ+XW6b92Mi51S5Ed6ES3aFdTTSMb/XHbKUn5vvrdqW13MiEleLPuvxjkBNuzmhB+Or3oF23aMN1OMXUfzyihKN2g/Nua
# DATA DVi4nkixroT8bj7CemD+hvnUdjVKHfMrCoXcVqYzCMLSojETKtEB9Iz0qQbK71hP1znpD8gVuD++RVGMaTNls79B7uyPU7vNIzgI
# DATA bJfvY99eEo0/T16+XEooAbbIlvibLkEoNaKa6ng0UnIniJSjCfpQLa+twj0ErbhntN/G09vwVb97MuZPc7gOLavor+/P4PEYbjxS
# DATA 5Pmt6kLn56pH+Js71O8f0d3/6mB0VVqEpy95Hs6TAvdF8pJGf27e9yajsV3fEccOl4xRva0eJdQG/4dERS0cJzClqa1NZoNcGeMs
# DATA gxIeonR4NOXYFw4/pg8YeC3HB7Qe6nS621jV1OClpMA/QuQvq7ZI3YqsD/3dvMNAD0ov1xmy9yql002gbq5OAfl0hgVfFDFe5Cjt
# DATA 5eQJEW6rJ4w3HOs4HUFJTI/KHZoyfbtTw1nu0n+P6L+pECqr/Sz8oqKspGbqwmXxtD/sjU5rGAIrf2tvwXWiRz09augleyN3ByN0
# DATA 4CdvQRjVvXwCoiERDJQjMZ48EXKZdCdwnc4ljTLPyxsvPxWNLiFni3yDPXC5fWBRFZi2rVEyOkW/PZal+2iWJraMGl3gE2x3Vpy9
# DATA AOLXR+Q3hBdrGEINEkZnQl6qf/KkuGbOP/x48hL1MjQJcIEFfoF6ncZDkCo3H2xubZQmHoxNTUGT7U16SjtDMAPnzpmoPawdFHOa
# DATA tCJpHo/hMk9HNuGUHzJRZGNBW7rCiGBaQnbUacEHI1Fphho22GfZpq+5qGWYfSBhXzyL4uvBAh1kKoiv2yLh3U6OBp2nhWLNt4Hg
# DATA PbEC4bleWOAc7xwzn5swn5h2x0mPrhT/2jTGFNSuKwsPMRMUCgbkszdnsVLcGum3KT7zPI0fn+hC2Y3CLF2uRZkj/HPt3RPugyI2
# DATA NhSriCjijIRwdNrVihy6q7yrbGljJz/i5O7kRWX5Tx316nR7G0065EOlbnKNk2d4exqjcrxFTbG3FEWlgkjUShu0F5djkLQeUt5R
# DATA zyDkYd0eQh62xmNm0U2/1W5PuoM8E04JHchryhg4WoKVGZw5J3BUsC+8JH/T33mmHCgmCR5NCZXEEBEUJRsa4YsIdqLkkG5d4t5n
# DATA lhWPlVVrphwj+pxnXkd1miL469a77954t2oDKEcEvp1YfofQQ3SLost+4/S4D4Q0hWduEDE8KM3RyoMOXOLUc942wWuJnfCKkNdc
# DATA 5GukY7UM/mnPYAxXCOQJbmg5/JpTnoIW/zhZHa1ev141P4+H6C2dPP7w08RaL1WvHZ3BDYWJ3k/yaUewSlQh7oZP/vFpY7e9ubuz
# DATA 8VFNfaX6SqOxH5YM2P8uHOMbjJOP+Nd93yWHW47WMlNGxjy8I3KiRn+62SnEmV6cAW04WLvu5XIsq6Om4sRcE7Ub9gLfFHBJzWs8
# DATA ISRzpvury+8fvFyrv3u+AtzqCVpbuK6skgLjjEtPCO99NjyR2WFbbhEjpAj3pc+5FznKXIJrVFRZ/GRs8vFOkko/Mz83TA2ONaM9
# DATA p5SnXGU3iq15+dcI2r/AV2RGN5Mex/ox1Vppig1nX7QtiWakVRcivgieudPBsHOVp/9rGEHpKOKOA96GkD35ltbcxnQXfafOB4pX
# DATA 5zqxlOKSPFBrUFE8Pxk9zx2wi8tyKEGWbRpiUKEXoe6TfzC5BFBUKz7KQoMl2uz5Hf66rvy/iXGPY/yavhprNm38D7iWRdg2UVCZ
# DATA Jv4sZEn/cjiwHqjDlTSv0OsJd6K2WtMqiv/fG5P23xH7uovc6wLsOz5J85iqZdgGFkd4OE6g5xOf49/jZp54imV56rD7R7QUYhyo
# DATA IZ/sLB+tL3/YaK4cvJMpxl8zDLT2nWbd/Mq+k/kc1V8V6uXcOQonp5Lj+jtJUQdqbH/twIMaQvrEIoT56EpLaAveuZmCnHTGDKPE
# DATA 1Vw/UAG3dXQsoi+807/4aA7zwQg92qcj6Mhoekwe8aQ4sb3wgebGDAlCaw3qIFzFtW9+hPw6jONabT/C2A6smSHxa5+SnWtmhxbI
# DATA 1ATep9MR8cLhWapZEfw3s4AQyXJjH9y5zJeGIbxIRuGmYJ3D3T1OKxGTKh7oa2O8etzOOPTOisuEPL5AOpknXYXVl0zVXOnDDa8m
# DATA K5t9w9bngqzhwSlpLl24R94co9ELZu78okRJ9Pz6DoLScV38CvHAgvAskkwWl5wXXEizGRfKo6O2uyduRWZZJLBB3hnOxu0xJfNk
# DATA kEflw+icXXync1LbqYo4rpEVSCalN2EFNBpiD2Kdz7SoYNpHiiFJj+irJk7z9PjcAt/Q6ZMJbePaBN2Ti5zTJ4nEUGSsuDmoiOkh
# DATA eLeWqa0x8Ji3zDOmSNwaTT9EJ4yIl3WApCEYQcTvH2x9UsN2NK+fQ6CDKRAhC2ZB9/PcRswgGUvHLJqZodOBerOJWUy7h7pXImyg
# DATA NTI4sU7XtbihwodqYWsUcGB3iSMQnEr03Hx377MsizfrV+HIUPc3d9w5jVfCodFeRbVAGnNqSijJOz8gKoUjW7OfinDlekRk2YXX
# DATA lTivvTixFZbjilPrnVXCO+WzypHnXoecAxsc8AgfiGc9oQYkp8n21oPP/awm5vfWB5iDxKFPFefGxxqtSoYyOYzpeuXw4jd0aomz
# DATA 4H+Go1pWLX+Xrrh1FJLozl90d0TgxBbbER6xswCLteRd4+hsB9pWor2xaLZw8/fsnagRa70eyELR1aJHbqZwW54eLX/bYFDK5uoe
# DATA 9we9iWwa2X+VnMWwZJuDhOKYdEGCNlUzBlpP7Z2Cjs+E2yc3WODfDpgO8g7KJ418I3hr4wJLIxliw2n/prLICmdW92Ai4WJw5ixr
# DATA EVlXPRjFUalnDTf5XTCJ9IU9i/yVXLWPRigjq4t5Icw70uYk15GW9NtZbFXCFw9AkPHBXklLIbhKJZYFhv+4iFFBc39jVnBSK7jd
# DATA IqNkLbbh0McvvuHkTDnElDwCVxgCJ1cRJWu3bnz7ponYx88Ccd+nZdi5cac/KSi9cBFDvLVg3gU3p65gUoYU1xZuS0HQ4SoW2IkW
# DATA LAZbeTlrOIWM+tpXxj1C1B0HkypAPdIwk7mbGJZdsUaHmIahTUNvoyNLi/50jriNoMPJsAlFZ5FdYY3C92GCR7IpyP7Pon8N/560
# DATA MYOV2a9kL9fPq5plQX8Aw4CdKM5TRbK8TF9zAkJBUzhlhH7UlDvbjw611YmGkYyDXWmgJTJnkr1NvmSJl46xwcqETS3uUP9IiYQ/
# DATA g82aOh5ZSkVBtahciAeZBhqadrrHbYGGtEZE6llc88vM7w5XJ7VXznC4d6RdcrbL4saWdJ8Bxg72DdDYav3W9fPU73b1tpNhq2+8
# DATA RX8LC87KlS6FrnK1K2zoT+EPaZX3BIlEGDCFhSn4DbrWKI7TUJrTOjuHxHENDlUTUe3xsK9DSIK4X7VU0gEVs9Nr2jowxq8vDUsu
# DATA 05VYpTCXNurMuSjrt+hZDd3hgVUVdvCU6gTrpBbvoOpQDfk8VU/H5AYh8eDP/eZ1gljaTz33/cNOcfxkKL47yXI+ezIkAB+HluJG
# DATA 5GpQRUcwpyifIIpo3k1SvVl1GRwXl0DNQBZJ4chjiU4sxu3iraal69t/t6ng95wNQeAhZJFAp3xRHsrnpmp4xbSMC+F/VSFUZBT9
# DATA F+JrO54Nu9MZR/J2jzuTopXe/uMf3rlby1KvNjSxTPNijK6J1CpUj3V4pbCVnPCgyWvcuamiy1SNigmSEQ1F7CT+qZduHLyTSoaX
# DATA 6OWw5H/0gbNs3xLIw39FWgyGfcHf/875vWj92OHRBGWuDqZuwgHdwcwTpNRQz3TFGT0XfEN5Vvg3zdJt4m0VOeiGxF1wp4mrIfM5
# DATA Tafg2jAoVuQlnRT525Bu7jadqhacKnlfF/LlxKCa5rTLwH7qu+uTn9lmSrS/pkjh7Oi0rTz1CWhD5wjW3eWn6Jrl98DvKVnk2ERP
# DATA lID/vth8ofzD+XIoyHEZf0tcs+oz/ruM110k4dw7OGLT0qLk/EllFX6gwnaOTSsPatjLcRatEfGV6bhPDnP49g69lc3VdBHraD6o
# DATA 2AHuQB4Uq3Tw03fQFml/Tu/sz7AIrTt9uu/U6KPBcflWcr1COa7HrG4vTo1ZvMI1tcAVzBDXmRlPtV+yx2o8mDwWZhzANNVMnJto
# DATA TsLsAR0uiPSSClkPNpNQcwemS5jzNnm8TtxucT/gOQVr6QzEpxOctQmtkuKLtDDBZZ5OjBLRbYmvM+6zJ0jz6xN+p0AHn4EYbyqP
# DATA Cbf61Dqlo9aKoFQoF/tAoLBgH83YCV8LE7pxBMAkhmPhnuuKwzizONQoYsYzNu3TaEOI4SqCvhaO/Wg1BSYji6JvBHQM/XmJ3lov
# DATA 3ZXOEIF14IbZZ+g2uqyrDqViO3lErgUqC4adeVj5R/CNwykegAfbgj+7hRCmpcJOFOeJu8Z3wtFYjDP29PfcJNTXlmsGrp6pcJ4l
# DATA 1cpngfOcOGNwVHP28jgYXDVuirMBqUIKtFv3klTWkYKoqQz0znO2sFopg7vGhvvoIMrGEEuHQ82ybCgkibeSLAUic4FwYx8hbPe2
# DATA 6dCIAWjSpWidtVilaeXxJ+5RIpi52133UbAR5Cxbh4i6ySf+gnTn9zZvpVvAXmKdJoz4BF+8iy7IJErRshT2Mj51LmWi2ObbaKsV
# DATA soEOE8ORt7089SJbYwvFdSyvQxV9dzJ6jsgCWvPLcCbWA/QI9S+9dhRtHZ1i1MV3zPBgLVfBaTEb6gH2FRlvljmKFxfL2PRVa2j6
# DATA 07x0U+i2cYtxn1uJHRoqicmkmG07DsQhmhIlDXmDrc1zEMyySlmLZlen7hBfb3EasXaUHo6SKfC7FZWkr9e3wAbTUIUVzpDEj3rr
# DATA 6IYyWyuphbu+gETF3RUcliPpKCib8l53zBuSsLkDH01NeFW3WokbNLuY0T+G7OQtnj9Cs3wmIjfLFkJ88paOw31ja6cIHJWvXDNl
# DATA 6kbPIX9p3Ij3yNrIdxdZHIdWhEvju1f5uksXKo03aNv0v5aWeKaV+ICkc6/4R+kF/ETm1hZuKXEEk51V7ont7lk14FYwCYtsSH9d
# DATA a4ETlnjZxHywylzFLrmFPae1yB7m2V6Zv5W1UYPHq4DDCp8jDTrDUm6k2FXd4kILsLIlFaPk5wazFPqBkC4NBU06Ji9tf8Urh5i5
# DATA JqNxn7R+iMnQQI0WARXV6KfCMGv07Lw26DEA4mdQq9RlO7/GXT4n+aBztuz4ay6jv2YDcTtT9sppuNB1tjtmIp3Q3sPznG3QK1H5
# DATA Vpb7+ki8vh+7L3/W+mOTaBF1RGkjJX4PP8gkN5YE6ePAOSimUCvzCjK1kfSv+oHeSxg1AwL9TXImGOOfpP/hElYWyAaHWWbzpoVW
# DATA AUYrVs0jWZaX/fF5A6MNl8Jcug5Jp+L15Obq+7fsIWuZ6SjVOBtPhhpb49GoEHyNAvUc0FCyfFSNr+H2yya0IbaAP2FA1W55GAPK
# DATA XQ5J/KQiPrT2nSaFiP5Qgu2zIIbfhOvAqp8nIQOA6k186c2bNySwNBFVdnJ10l3udqAKGK5X2zIUv+pQbjSVAm1+3pn0O7QatbnB
# DATA rbBNpKsyL+eJ258qnnWUdqdCdSjziljeOSdj5UhgpcLuU+LKttlLeIrUTVa2u3rpX4Id8pHCuqQSi4+0KXu5VieTncqP7DdpJiyy
# DATA OW6yrnKMf1cfJ6eHrZa3HE4mG7tZ9xD6k+CYOfpR3y06XzZ3po44FYXhrUUDg9mBKe5zJXSEQsm1oqcRBovuSCedCfJR9BFn+kHc
# DATA nviC3mNN3Fm+gqg4hknucqj+Ya5xVNMLXC+OQFzAJpk3VpnwuD+wDVXI6bAfkC9kcL73BpdjXkj4RJZjEM2q9ATfZ1ZCQ/wsKrj6
# DATA IgoCHSW+cFJmIj3OB2PHhOw4oRhbhuq9lC+7Utb4vWu7isKPPRl+DfhjSAywcLDLrlYjeEFnyLDAg4tWcAGML6e2LHZwZKlKpnnB
# DATA ezB3doE1jrZp+Rc50mipkLe09K892DZbSB2MujpYX+DTjrrD6YBN6vCyLU6gqn18lobOUrqoTvERuoPqMuITem9nY31PuYDu3P90
# DATA Z557KBowbikDhhuG4LlzmvZ/376crmPtRZ06ccoQmFfNnO0BSOvUOKIVtD1e+TnOV3vjM1P8DF234jgECG2A1kFn2uLqtTYHRKjg
# DATA h8L13VFPo0bZS0ROliO6SHyPOjhWPHPRpJb6GGKliYx3RakrqSjW48qY2Wv4oS13wVVDB6TwlAHF5/CnWszy1eJUY+ZO11q9jP+T
# DATA 8r6tcny6tEVtqcLyYOvZLL2nNuwtBa/86+tFnNMuoAwXg+bWyHb1CxXgoZhx2wRLPOsDsQ39Gx0cnHa9+vKOt35/jbNw0srOk+89
# DATA dTsRTc5+MLRRqPDXQ8Cdyn07yKIeBvRx3WRZWNx062/Wnu/aYOOo+34g1boR45Ad40/zNk/1BqrYI1UTWbkX3nASyyeyfDIjvShj
# DATA /f6uLJlvN6CxMAEzIaVeGHDrcuRZekLqpbK4ymEtZSjV7nRAlLlfKASyZRDoSLk4H2TVEs4s1Ls0vcxBtfVe6I7cQN3ms/ysqNkc
# DATA MsYxSsM6I8PsQPPDZbhXYbYSt3ETogQ9qM3T1dW9DkWTjJgkBJMTUqMtRXKHCJJ4SeIGOyVOgyCC1Y2+Rr8aG1vbG1t79UT/2tt4
# DATA +Gjvc/1g47PN3b2qbBzlpJIPgGcT5QUEcs8xytqthfHJNN64ykbjUlBB3kOwNxXXa7PwusahYB09MwBz8m1s0grch98D4hI0iaJ9
# DATA AMhAFw4HpabS6MDFA1wGkp+9V7YYPQelhoVhXj4/DSHVyqkTTXZEL3GidvZ93h/NinYk9iB6r7IhCkiPGy+lJ4d0iBKU4ewDQj2w
# DATA Gy+zTVlWLvlS+eJQ3c4rd0zKyynWjnF3woQllus57cnFPkqUcxJ/43QLlWKBXOl5Y/HparnAsM4Q3hBYEgkqWUOCW3k9iQblIEU8
# DATA CCwWVI0b4V8OabfAdrVQMEYUpPWSo5E587mHK2VHrhnIqLB/ynOTk1sYc2SALePH6DsbyNdP+LXFIXWcKvxY+Mjc08Zot3Ee2m33
# DATA SAXS3EsxvDa1QdA4TzQTG9XOPTtNt1fw2uzeprVtz11Bxz06LXt/M6JXeCo8W7+3F5T12C10EJywsEjJPDoblshVb3YyFotg5s8+
# DATA qyu1YvIyckRYMh+qA3hZcYpBhG338QjcQCB+ePvREj0CvYV7pdcWAoInbVAcXAwUS45DZea1hSW1aiu0BRZhd9GX5u1JUxtGIGLt
# DATA DVuKPuyr7mH4+0TlygdYKUjPW/AIFV50x5V8aiN6OQmeKJfTpbI80XsvYxDjKDtpjkik40HTvpPxg6RIgBpKl5MKbektM6UinRB6
# DATA SS+L7zR/hzwurVvO+foHKdgo+qc/tRrRaGMHFd1elkYrixCVXB6zv1mY/Wm18mO4l/qfYoameOH+kBT6wQdVDQTKqbKBOnFyKmcT
# DATA l40lbqIUSwrKu6WXIFRJkPTB6XNJBCmLNHNQs1CCbZZnGUp3RCTy0PEj/bL3jp2Nkq8Cdtwppww3ApUrkgSANRJNYsSqcEh+X7yN
# DATA a4M4OKGaXk909mGOflygMbzruUdITpYbKBKuIRVid2W3D46LOn9XqRScpy6arzJ6K2qjiNJGbe+GI5CXyOFhUED2hv5v7twJ/Nf+
# DATA 6oGX3MtxmCfZiFoixrOqKzQa7/iWUe3Iz5gCqnrHerTSQMhU3sviIMG+kQvx8o/6LzAKBnq8zItqob48H/V7BRliVsg4OwFeXSSd
# DATA 7mRUGIT4SdEovU1/Azdc1eyF79+X7hvOh2Xac6yDi5r3HHOeB+GCFZXhdNuGL0Hgipu8IjuJ2X3ce3SfMRRQotRoCrXYBhYGqBQ0
# DATA R6q4sZJgYK+5jelDR+ojw4SC86CBS0uZAPkUzDkecRJ4IaWHTyB1WmiLWlXiBmjVgD8SSz9A8TYOHRIFYSUZay5CWZWb56WTZ9mV
# DATA VRsurVnCgjYkdDkwr3fFdr2P6/G4pgp4vGh54yH6ZnfM6JYjKdbbaBYQfSmdV/4mCxLut7eJK/Np88H0V6FyEPOB9MrmpjxEZAFV
# DATA d8n556vL2z743nWeZWjPU75in5D4V3YT8hbZzmkT0GxdxQL5UiVF6r+E/I/k6IQ752vK/Tk3/+fa6vVbq+96+T9Xr7938w/5P7+J
# DATA //lJOdXvYnqx/JxdvKEX0Wydkr5c/5yeDC6Yt7OePJpN8kcI7lGSxjPvAoMuoqk7z/RjTJoMh/ve+t76g+2P2o/W9z5WzNvokI1V
# DATA M9Vnow3MvDMYPWU3PPS2UnWoZJPXJdOknXDy4frW5ocbu3smIyX6etIrtEI+WOent/gRhcWpHJW3bob5LDHTg1U7WS43tz7S38B7
# DATA 94X68NbNSOd0qfsbj2gavr20uwc9am+tPyRfyIbO1cIkfOnfbD/e2Vp/ECmwbOUPk8IkJkeqYs++nY17G5uP9nQBU9Nhp/tsNpZK
# DATA th/cb+/uPf4AAXfSO1d6I9pktIHu3sH/JoPO8Gnraj68evcOoosTQEmRT1tXCf8PnlKc1F0JA7izwj/vjNUTFKeNk+idlfHdOytU
# DATA PTr5b97f2Nrb/HBzY4cjSLqjk3EfeRThNinQJsJsuvne+ZPvwdb4eOOzSNkjAvy+dZPL7G1/srFVWurGdS618dnextbu5vbWLpku
# DATA GtgrCvroFgX9+33+p3hOudMb0xdTeUyiVtp4IeVP80M4qv0jYN/pOez+7qADd8pdmGy+gpnbmFaHFirKqB1ixPn4cHOx4apx4UTd
# DATA pXuT3n/86MHmPdyImDW8/cnG547qP44C5yLASd9xJhhushk1V1kaCAaHOzybBp4UgsIXxZb0IqAWAJtrW2hzKre6DWsVz5deT3by
# DATA 7owiBkrzpwfzuLn13fUHm/dpFuG2RJSVvlHTQyTOg0r0kAxMttDMSeyAAAQCqAi/1r5NCoD0yROKHKIXFR17vLW7/uFGe313d2OP
# DATA SHCaOcDNNqG302OhQB/Hb8ZrIANqXlFQjgp2QSM6I/bCuz4KEuIwxFDZ1pe/p4DZ9J/tBh30998lcLbOZBrFbMIXOAkvOWqj0UjP
# DATA OVhsMrVQtBpp9GOvG7XvNIHV/nA8Gf6wM3vxw+Fs8EOgF/tr0K0fDsZT+iODQk8ajWvZd6RXlO1vMxTyj6QXLs51piPZitnRUf8F
# DATA bN/THLNhyB3ZEKHsEisaAcRs90YkO1943znLKnvvbnL93RsLHIH72w/XN7diyYY0MaMaGxPMizum9YHV4sPe7w078FOd/U7R7ffh
# DATA t0xUGT7dRU6o6p59Rm0AOMl9y8NV8CEVYIKwJWzWdGvtXL2hXQKsztbil0df4WRjWUO6VT6HRppl2UUnPkqjUfkXgO46bkxvAc1d
# DATA bXK8yemaGrDTjkeTBfY14xWYbf0/Oro7TsdTEJamQDbxBZoLpyz+4rP+IUxlQboCVOC+uLm6Oodl0wTtfv7wwebWJ66TZRx8vRoo
# DATA fU5j9qKsb90D8Xp7x220NirYFxEv7gQIyLr88iajjmeVsPJVcPGLzNanO5vkalQyBDNvLWveLBfMggL33nw2qTNb23tt+HDjHvTj
# DATA 8wt3hIzsl8etX7iHUN/jB+s7dN0phZ5vsyWDKQp55VPbsQwRNu0xys7gcOujLYGM1+wjfpAFmW7NWY4rGtsnnWe5Afw3+QkIOO3d
# DATA d51umz/LjxVRNNNqQNaoURqr1ZQZcGwO3R7yuLETpVNKdpU2T4rBNuffnrvbpNQlhibWskS5ww59X+CYm9WmEy9ZY7mr8KZ91Gtx
# DATA i4Fu2Awk4pdclmZAGonkGtDHJzQ/VfSjUl2MZirOBWvHXbmTUum0VBl4ZXaFfQJkA/iJG8oPjuVhw5mQW97sKEYzQr85My3MXoLX
# DATA H2xurQMJwpcxe13bSvhAzWVW6gWQ3fLOSQReWMfrcYkFEzAohF+LeJlHbjCeeT4vtYJP10i/82Dz4eZemExBeluWTqFzNM0nc0cX
# DATA S7pAjtemz/3hqO4Nwf59gnEX7SEjENeoVf2V/sUf6Z/6mwrhisZ/7+P1rY827od5HEoCSh0S0/Q2sU7X7JislTBwRQsDTTda0bWg
# DATA Wma++IauPu5L1fSDibPavOF9JHZLw9SCJMburzU9OFKVmsG0gRdAqlzTnViQaiVViFJBaikmulYGwypFyyUlqbIMAhcRpniJTecu
# DATA HJsa0JxIavK3wv4qkttY7Wbzw2pK6PPF7Ilzt0doNbSPsDvf1psIO+VzFvDNKBeXNUEtm9LJ12LqvXHnDMsgt2L0L0vl7wSlBrr8
# DATA 6uxAi9zrmbJJnQ83d3c3tz4Kb/dOdwWDq6X67asaDRjIkwnDu7vALDp5tWoWtX74O2Bx1JCNwKDyPIueRQq4iO+c45FeEPqKPEX+
# DATA N4fLKU2AMyf34V8bgh2KTzoDykSLbexbSNAaKF6gfRDegyy2aKBiX82afC/nMs2fdwZpVoHPaqppHI56Z3Wq6t6IXjNiK4VHecUa
# DATA bgYZ4LZvYejI32QsMoo2dt9v20vHOZ7U8EPGguXP3kJfJh10QMGKte7LVnTH1dW7Z8Np50VUSw18GKbx4grrSB8jmjFSjHVOMwE/
# DATA cI7womfTFrxE6GKjAVZcoppkzT4lhKFTkU9FuLqCVpqie5yfdJQDdsHKX9pNWGhfvT/wA+7ct97BWmimlAg1Oi3EXLEvfTgoGQkW
# DATA tVCKHeU+viPdvmOrvGSXIgYjqJ/u1tCMixAT9tGbbHgic93vUQAXGvTYUV776BP0H0bF0vwHXCtsYx8rO3AVzsb4ZytZVVkqpn8Z
# DATA DWmsPaWu9dpEI5aXHEaeNlgNreGf1XPc7CedF/2T2UlZPgc7eYOXt0EmXGrSZjtVIeoxa3o610C2QShFd1Zv3FrNDrLsEsTGDiYW
# DATA YEGaPV6mKjRtiTbXmwBf31D7lGOf1UY1FvSL9JA+cIKdBz2Cj8Pt5sZAs7xihQAxeE40CIjtay6GoBohPGx0Qf7CpjA4b6galfFZ
# DATA w5fGzEZJn7xYXSUFt+qH7BL56RPvbA48zMUnSAEFvnzJ+v3zc6c7SrCnUVo2LzJgZ4vK9Fx1GwjPvY2Ptx/c39hpI9Lnxmd7Xk94
# DATA 5jDEo+bNq6sUTinVAvdCmbd4K+Kk3ly9GX8VpR4v087haDbVNnn6tWI1cN7oU56YnFwiZJsupOnc2fi3j+FyeR8k1Y82do346IDB
# DATA FLI7PYwA9IwboochqsRIXtYxnXr7uk/UfWTomV1p2yolJ1sTTJ14k26kC40GxW1YtwcPNtGIGBryNQU9YIJQaijyZH2VbvElkLCm
# DATA pmqKqLFPYAV/yM5tLuTdJljQg/N8YNRh5JPIzIjsl4EvBE5YUx0BI61bR6RObisKYJGrqSd/OhtNxdc206QhODQmPju3gP4q6JLg
# DATA 8NokVlEpScwie0VbU+eTDddlXQyCaq6YP89Oqiqs/v4SctzOxhbSBVuMi+0dXj7y49LzDnMBSzRV+mt+jPKf2KdlmW2ZytsmGkpB
# DATA alKEw5VpIuarT7a2P91iyqokK7fz1n4r9lX1B3rradPp2bBrK8IsXVcroutaTEfxjam/A80FKZJwSDGFQ1S/XaW0seNhWWQPlDYX
# DATA 0GZ/umMP1gk52fjs3oOvXc0tqh8MVSlRdovyl4dNFxL/1dFgVhy7GEZV28W1QHi6ZV8Vpdcu0EHLcjAt6DluH7Lba1ZQgPh95MMC
# DATA uFGbXC1akiMCKVob8W4kuVuRw47qwJIXrVpaRwLfTDOVgygLbrDSD/jgpN+VqbU7U7IL8PSNJh1KW04nwHIOtdwfadqXERMWPUwb
# DATA +J+bwEiOc0llJdtR11b3ZySiCq7Q4i1+lOeoHGXtFLuy+hdm+I3Hnse+FjJhUYxi0m07dAAOZTFtl5AGQ9ka9quABgjx5TZLjK0S
# DATA Wa/L6Z0gL6KGBGfC355pUyP4VZo0rY7J7MVVoHDS8B6pE8dKbCePgsMig+TV+Lg8ebW2g0zyLtwhLfD36WhK+jkOxkSkUMnoJg3B
# DATA rdBK2Sbvm+6NaoJR4mMiuVKgMR6Na5m34VVZN/zIYUmOvWYBMuasINdfemBK+R9/97VyQEn2zY2qROFWZzC5s/XLz+8iIwuHHk0i
# DATA vliqcS/luGwMnXHcc0FHRRYt8d0k9DBvlnqcxYW7vZ2N0DTqnykEeadhJys8Elqg+BDYXsWlyGIVT0QeD4/KQQbrP88VG1C/29NR
# DATA TYAuMXwL9l4tK5vAavcjWsw38coqswDFkUTMwGhFdTaN1ITg1vWos/Lv1VFW34vERbsAzdXxL8txTBawX5UYFy0kXC8AYpnpV7PS
# DATA 5fGSm9BQx3daTldKS/f6T/MCKbVExTSK4871d2/Vyuv/Ohwrohgyb+BsEfvfBRwwStb2LTplXHGXh3wg1IP+cERH0PGJsL+An1lz
# DATA rsfsIi4O5efQ5El1e175GTNc/fH8Ph5KSL3tXHIC912E9rtVNzVl8x2EZX2oxuZCyYXfZILM0WnMxujDVqOG539kZnaZdcYLfMcK
# DATA Lz1Ba1/z4i/mylPS0W/ck+dtjj5gPwRoZzhPOBzZA3C14r9qdqamqJqgVGy6gNODSMgeydaXOKVuE/Eoy+z+aX0NocK4ChvtxW5D
# DATA YDq+7TGAD09cd0yXtu9eGIOYuYomQuuEXknfWG8g3Y290/2uXdIq+qw/ZK2saLVIMUtqLWOzw9dwtwltd5ezo5rH1Dg99LHHCGfA
# DATA by4yxH3T8UWshf4nQdCP1jZSQZmIA5o191HEMMQFRLlr5j4YgraVOR9EbGalbdBqeOP9eOOzcKBUbqHAEI4Y2DOqT6PFFvmoP0yc
# DATA DodGtpiBLWKvp+oqO08lLmTUtHu+gNMiMpwc3XjHg9EZYpDFNJDmLdxldPSsIwFT6psJBcNGNvDy8zWVmcpVJNm6UK4i8HHaIPLj
# DATA RZaE0Sqea3COmf+oPtqy/PdFrYs41DQIeHmUTwgNUXxJStCf42zng8e7n4c+I86t3pZtbeSgKqE6oqOLzZCtjRhOIyk1JRb9pHje
# DATA nUyDt/yYwqRBZnFdv/nVA9gZHzzAPCVri2joAigq52qxSHYPmBfr99YHwWJVQ3RfZJEun0KkDX0hTO3aID/CKMj+0+Opy2iLs6KB
# DATA lBhozYmTgwgY7OxFmsXzjjMQVf9QtMAMc9C4d//BA0nAMCvyNsEdWJA5R7OhIIvoLSVVMIAjbJDO9DpsKwp1U53UX1UmQncaaHQm
# DATA T6lHqI2TvnXbhMmof6HzR3tsPZjzegbvD9xWEPsFI+9bTiWhfhTnnu6H+Edb6XrVW14TfE1/tSNKVNVizamABGNR6eMLTs1Yd6px
# DATA S9EbVew6Z1cvTWstkNo9a3ywaryoxtBHBTC0V0PJ736+q3HkiabpX9uPtrb3dh8/enResYZ8MOTw1Lrk7oqaP+Cj+okxoVBeAHaQ
# DATA RAVLMYXDgTPlaK/Ve7MTFXPR5T21sPUmphmO+2ZsoHplfW9ze4t1LbtWyuSFD1nkjMw9XKWnZ+4Jio5mfW/74ea9tjImA79tP95a
# DATA /+765gN0J7d9gr6R47bokQuOHS87K2boz+Do2RsGi1m/2yWGI30UvSrtYyZOwXLOwkrd0vZek0/WfPhTE9JadRzDVZ17jDR4VCmD
# DATA JlsWCZWxY7YUstjL7Sc2b8nM2UYB7zSKPemKcotu+OvUVuZy7xNNMhhLhRDxLPHSNXxqFxYmFBboQhRykE0NpjLVy5Uk5daKFP/W
# DATA Qile5xx6o9prWZWQLyU/R7Hfr7wQw4IqbbxH5P2CIdwfrN/75PEjAjatCknntDqBsB5XAYwQZBEtdUDu0POMnK+sbwNLdFQ1MOmc
# DATA qmt2yR3BuR0YnB7PbaTq5h+mALCSGJukHDovgHF+6uYgaTkbqDPpHqNdoFmmf5AC0Fcb6adCI/EWdAqmg1qFUBcMum9alyAoRoFK
# DATA QS71pqNUQ7jjynBKqiEy3GutHGLH6WrfvqiH6gg1ITRlB0ES3FpUOyCl56sHpGCWLa4h4BOb2pKM2VnmFDiXZA5j8LehXbjkcERL
# DATA Z5GMGXrDerQAowbs003krnMakk8SW4ySRyZmntQl5MtVqoZNWPzBU+GZ2IaY5oLDKyfoVpM7h93iIvVkOnqWgwg5GvTqyTA/FRDR
# DATA urAoG7lDrUOMtC2ZFAIlXefAbqtpR8yzWIRBHO7lz3FOrW/clwvdSnmOSR/2+e7exkNLBlTbw2kCNkvNQi9DFyCaIsutwYuml2oo
# DATA 2n911Y3sKVtJS40T39I6YCVa0qXBWmutiWgzWVN0tFlJz+qB8GUTs2aEkilK3KQtE37Oe7+ZvMlROs983yHFn9Q+Y2cZh4emp6en
# DATA HMKGmxDIVnynYgF4cbE4ZmGI3vzSvoC/5QiJvCRZZFBssHc7JoIY9GTaQJ7KT+FvPHDOFGKZ3bcwg16talHkbKd8uPEB/XFux2Dp
# DATA 3US8WbnxesiH15Lr82ZQf2Fb25W/nrNyNgwhO3dGgZ1YJjrqD/vFcRk9c/SgcoOwPGbzQ9z8vvRFO8dOLvQ0KOI4B1KJGGWwUlMt
# DATA QlGCpqPaR5eiEt/m3S+jyZzkBvxKdYTUJFBDJKRYshJyubqaGl//uFgHWpiV7tR6QzNU0bhW7UkVdZ71LBL5zDcil9HY0YuyyHWz
# DATA /4LMiUURTRgzbytxNd+HEzIkX7nSPWurJKV4aP5TLy5tAZQK6iXH8c3FbiZnLh0TqiUEq27RJy2JG3Ly9mTyBcx21FlPSCUcztCK
# DATA xUWzuOxuDfZAIdDbuyAmuYeX6Jg0vaBAH0f28yV8XIWDeqJ/8CJERP7obOHiLSDQU7HSSwQv8sK3CCmuW43GXXmAd4ZK2uipqRq3
# DATA qvMiN469nfWt3fV7eyZaSQGcxwzi5lJDUmnp7cm9OkhFrPpchG+4G3PpIsJo5FOL7RgR0XCWuVwvfzEGUZYiJK19ECTWdhZd4Nz5
# DATA 4onnRlXyhuvSXkQ9Mu8i0p1NSIfVeiMZSuxEzxV3wjYdvleX32b5M2WYxKxOWF77k1ByhPh0BtdQ1X19nzTn3aSwGdBmMfNOb2hm
# DATA WqoDc9X+PK+uqMtZJy2is1QliFTpkuzd4YgBF1ARSF09PfdastEK1lLiZOmBJ/2nFAzmHi330yXXKB6Oi2vJqjf9BW/75ow9zR05
# DATA Ti0vzjonrZKJiNpB9I1IRmrfhuJ9vEQ/jdjotlJP/APgi9LxY4L3DW+U8oG3q8vHbrZl5HpNXTWNRmRckm8jwqjVUx91r1QcDUz1
# DATA 3L6u0924F+ikRYHq4XmooEX16JGhMdO829ttzsRbS1Sh4bnIUCIDsEkgdXAxriK2mXvb393Y+RxDyj98sHlvL82q6JYe7vzjFQ4r
# DATA XMlwcdjWWUKy9GnXfaKMRvLxXGpZOeBvkjdKgSua4bi5g8u52ELosxHeND/tnooCM7JE5REVbYQpLerPrFT4sY11NL9+S6oHcl2z
# DATA LYT+Usil76XcQURppNhnbO8a/U6SPs2H+YS2JHyozomn99Geik0tsGnfxTnCyLm6JcMledrvDDjaWp1Wxw1HHpbHoWmXjHjU10Xi
# DATA nLXO4SKhzqqDbynWy1HTqBiLi4d3sflDMwiBDECXq1jg1lF/QkEmQ0y4JCV8fwll56ei5Tl8vUXxvzToijbABl4bw6arva8DBxkv
# DATA dIubWzR0KxY+8oYw2CGA8V22CTqRJVfY3VblLskWHGigzXMWHKUna36DwCjRb2myWFFVLCRssR45huayjjljJ6We+hUo43Rv6yHQ
# DATA XvamI4iFCy8SB1DlY4igbPnkecyX14XzUzoDn6m6tsWlkskQJWUWVmiF6AozwDczzFGf6s6hjo1lVDQgSPy8FdjHjCNiDXl77MBn
# DATA OPJMcy6bZUh2U8HnsG5QPlZHK50A0RydUHwIxZwrcADromabICtRPTB6HBWOUpWmTYej0SDiCq86YdRi+hF7AXDX9I07GhCgUUcW
# DATA 1kchHNDGrgapM2vmOOw4BjdzNowqJ+JiLpcxU3pR1bUJ/w601zArMcW1E4LO023iXKQ2/O1LBrpQlVRhE6bo+aRS9lW+Ve4ZFdiG
# DATA GG8Re2yJcs5NZMmyV/utsixS5v6vAqCe56L+WcRYpTulvvMvK9YkR6n3AiSDETYCiqHvXtFwLptc6N65ATMuTbAKWc8PbDJhFZFn
# DATA B+d+rIe9oS69gRbbRBdSO0b4QOyaERlFXIVaLjYv3nnW1kX2L0tZPEX4FpXDL50GykLf9g9cl7b6Yl/pSL8K4aHuf67fOOF/pR2o
# DATA 3Cqxez4+ExQnZzIuM9UVoFGM3D3qd9mNuN+DD/tH/XxCphzrp6BJqe7X5m8Sg92Jkik+saprtUI+nhlFZpEPlF6/tiC/9+gN839J
# DATA xdjgIdZkpAxvpllmy2KZ9JV649zcVY+i0FoXhteywScdjC3VjoWxZWL7n+UoQfi4PoH9P8JhK70AfBnWdxMSJVGYEsT97KKolNPO
# DATA BO48FACO/V5JArwMYWVcUEPql3bAhjeiT3RPfM9XA8F186Y7AIHwMLh1L2X012wUIAEsBMLLybuf5o3J08HosJZeS7PsvI7If61B
# DATA 5+Sw16FiTT8DXF3lcuEhxHS1PobKMBfFWOjOU+Eu5US4NvU2NrGuTSXbxgOjJeaxqWAFPTJYBvTpqOPmb4zzstbFYcv2zXBIqeP2
# DATA o2eoxPdnEeVd1PfHMVRoPc6ViI/IosHntjb8oo6ObceCaT0KskDa8pXQxV5qyZFR7kMkMJWbUFQci3jelYlnZZvPkb4iYzJyl5op
# DATA W+xSWIqUBDy8rHHBulYttk1rpfezKDR7+HW5H0Kk+MI3q482tjZ21i2D8td6ubrs/cPY+a0ecanMi6yQolbciN2ogphe0INCVUZh
# DATA OheKr0gXvfqg71HpTTNzLpVV5eIeUlWQPtqToP1oY+u+i65r7B0lUvJFVDuhaSOyYWl8C3pNSE0LjdPs7wgpFIM1C0LlNvmYqyLP
# DATA i+c54oxXF1YmQ+Tb6hn603KLamBvZA0XetRre+sS9eWXizM3Pt9Px0Qs2U34i+S+tldLjdm/Png9dtqbK2+aeK1FWZhsGmOJrHt9
# DATA 0N77zqGv5mv8/RuqDVyVgTeNztXDm7QSx2Wq0+FyZsi2UoGgpwPWRhpCEGGfu/lHQV6ckKvUU/q7sT55OsPJfkRvahasdCvdZAae
# DATA HM6GPWDjCZC/ziBBIqvYRUGEcTSbJjRvqPnCDAzY56KhEyFjzYho3u5IY7V0edlGZkPNZeuRViSUfcHSZmUZC4kFJqEDM6PVrJXf
# DATA 8ewtT9jtc7H+iASE7KXLE8bCxBQ2TnVrOEeX+Ey2zcIdVOR52dpEig8TBJt8R//glwVtmCyaXhxfN7DjwfnnAxwqBcjZgj6Tjgdu
# DATA O/TSyb5pHALgTYy9+GWUGKp+i5K80jInw+Z4WjOvMJY/nUFnisTanUQUo1NZ13tfbwXshbdPg3lyRE53AurObNVLJ0HeRJWpoZ1/
# DATA /jybOVtsvvzJke87Zgp7yWwIdzOcSdwyWPWsAKpaMieOzSQ6J8p4Qj+M8cLeAlWzMp704UhY0Mzc9CLYzFnAOlbnGboiyCFBB16m
# DATA VEKYCv2Nl/6wPyAX4z23hUgExRSu85OgQ2tA8vVx1eltUBlnUrpYCQL0ST1YittZnSowbQBeXAmfqN0mVVe7javRboufAnYN5Ntp
# DATA jXgOTNgf/f7+h9yJ9pHSUjbGZ2+7jVX4362bN+lf+J/z7/W1tRs3b7ynnvHztbX33nv3j5LVb2ICZohSAc3/0f+c//Mzxr28ymqu
# DATA q821+lUSWa42919e7feuNq+SgDgFOgNH7mr9KuXWgMev/u71j17/5asvX//5q1+8+tXrP3/949c/evXT5NWXyavfwV+/ff1n8Aye
# DATA vPoK/3r1xavfwseW4IRV/F/w+pevfgaFf1TyVT2Bf/8SWvjN67+BIq9+ja+gUSgKVf4KW4P/+xU8/fXrn0A3fgz//i18yDVC8d++
# DATA /mt4+fNXXzageVKFXW2+vKoyv0An7lzpjQhwglJ13H3yZHgH/0gGIKm1njy5mg/hP3fvHOed3t07J/m0Q3mVinyKL0kLR+/pDR5+
# DATA fPy8n58iABP8qTRx+Pi035set3ognXbzZfpRVzaH5QKExry1Zuo6nk7Hy8gnnuOn97iW5V3Mttafni0/Gg363TOvARHmlotJN3mS
# DATA Fvng6El6O+Ep9x9Ozwa596x/8tR5Qk55zdvJ6PD7sPzyagjMDwsfdop8GfpiPUL4l2UW18zTcHasTeD1fz153i9mJD1P88PR6FlC
# DATA SXZAWn56jHebY2BIx6NBryCWOj0GCbsD7DUpTlAA50sJ5slOUK8Oz4G9nSR5p0BDyHSEzLWR7E5nvTP6djTp9YcI8CSYtSAYomh+
# DATA gtCT1Gva6ncfoc4cxaQj9FNJfpj821k/nybPRwMQIe+scKE75Bk0yQc4jH6XRwbdPcLfK50C9kuxgs8bxfOn+I5kUyx7AtWvwMN3
# DATA XpwMqFW7Jlql4jjPp7H6cAka3aK44GdkUVSf8VIgWH9Q5PtYAi8I+eTunRUuCH/QScBjgkkKaYuQMgk/t0kF1Q6HZQBVUp+e9cd2
# DATA b76FbBAL7cILXB3ZB3dWOnzasFXr+0O8oDjDMUZErMZdFahj2HkOsk6/szzoHPK0PET5Cx73n3Zk82ELJfVtP88neI6pLqtUAfun
# DATA nxe63O64gwc4ked+cdyCuuwO7sfT0eQZrQ0VXYH+yKTigFnE7OGnan7uSEIpMxVjtCrhF0yZ1u7uHXdgCccoW+vQOdji8DfIfMMG
# DATA VL92984YiuUJfgvH4yw57jyHP0bPUUuM+QqP6QBgAkp6jatB4iru1FEjgW/h+k2OdyDRw2mb4hE7G81w6fBjpfBSRxdaHd+90+s/
# DATA N/1m0lD4O+NwNp16B8Zdig9AWFXNHOZwf0ZkX5lorxY0RI6GPTjVTn2LLNoK9BX3Oc92ZNrlAU/69bvbk2Tch47NxjBJQFqOZjAp
# DATA o9EAp/s6Tve9zqA7I8Pn0WBEt4i8w57kCVH7pDfpnCLFQQ9CnGFYL705kt4o56Xs5VPERYSbCMjAMzxb0HG0MBNEDkEmdUcg6vdR
# DATA mc6zfpH9p8e7ghvu7p0juBLgThy7Jwp2lz0VqD3m2wbWazJeQX1Q8K5ae6crJn0afrNOlP2POyfj2yj3P+90z7BDyf/3y+RC/edV
# DATA U71eQaKE50l4OTB90+wfuP0fuP08bs/b8hJM/i3z+Mux+Pkc/n8gBv+W+ftC7P1i3P0bYe68I+3ha4b+388JIoI/n3cCpR8VueKg
# DATA 64ptsloQWiTurvinPWSUazpmmKMjCbWEscO2IvWMLJFMQbc/IeZLikBvImh6SKRRLLggtdwg70woacAJMG3YWYM6MWAYRP8k7yWH
# DATA s/5giiNA+ljwkKGnjwv8hKQt1T81AmzBcPSukgcKXyBgcWA0HJw1ks2pkuG6mJ0cOT5OHLAt0lgb87gSBTo95DCkpqQu4qIsk1iA
# DATA Z70oCDEp2c3zZ8mfwl5BtzBlpDjOB2PSeWEnk87REa4SCiSdo3x6pkf4+Wg2MTxahgaSTpFMZkMtah6iW1U+aSQbktIIpxTHMRuj
# DATA tIJyptqFuMcLkmGgACZrGKGQBOShwDKdwdm03yXpBsaWT6boK/AUhtBBPw7lRId1dY/z7jNSnZKJiNSnTmf+24/+j0LGitpi8i8q
# DATA uqMx1EPypLVmjeQern9C9n3C1oCBneHIpS78Arv6HJvIT2CljlSlpLmFs97pAy0a5HWSAzFfCgrKPLdD03M4E1NabPgGSugZSSgE
# DATA QTbW+O790emQxTycSPZh68KOQd84r2u8T7lIgUI4dBVOOVK4bs4b/XhU8NKi9+KERPxneT42h7rT7aLsPxjhYeh26flTrKiPWIwI
# DATA 8USTCdwD6ykaydaIys1o1aB4PqElw7nUJworHWOHj3NFJGD7/P/svWuTI8d55/tVyiHL7BYBDKpw7+YMd3iTuCYpLocSY0PkiwJQ
# DATA aJQGN1YB3QONJ4KSbGs35Dja8Ik4jnDErmMjznlPyaI9pkQqYv0Fur+CP8l5/s+TmZVVuDS6p7vnlhLJBgpVWXnPJ5/M/P/eR28T
# DATA zyUJFLTdXCjHFlS5uZqr1qpbZfSAjEUk8YQCM1kx4MlLriDfpRibDVApZESw768vHYyHgyxUQkmsT7D2Q0Sx4r2Bzkf2MKBIEoyL
# DATA EfUtqrrSe3BSjH+TKqWs/UtPc3YbbHaa4exoJt+YsX8ZW/8KTP280UT2/vcedqcPyHz5GUA5Xa6lZbryCA89JItnOhqVuxHNheNp
# DATA cpCOKejhI4T7cBwmVBsOqodYKTlK4Po5OA6TvXJ5Fs6iZP+wNx3RI3KJ7LL9Q/RfB35r9uCWX2k2PPkFYe0fYj87dfkn5ZMknB10
# DATA qQbeL1Pa+o/ChxJMPKEGEs8PQREoL7BJlWy9qDwdDChBB5UgiMaPwoMhwnnI9/RBHeFGUqbK37s/obZ7EMwePJJKUoons8W8JPvA
# DATA SngCY81DjqJ6l76zIn8f9uOUhuEl/cyvHoyiB4c0WhxNyrx18KAXAW59+FNqnfFgWVbtS1+m+SkZLRhXD+r12YPDmRgHB5QT1Gd6
# DATA fsXH30MpgQN/9sBLaUrT96z8W8lodB6TeT6nKb36sirNJOzHi1T9LF9KFAMpj/KJxKnZqB7SVCqlcGZTpnQfFrLxABMYlScV08R0
# DATA 7mRXHlrRpG5qksrOq5XqoIL6CVuo2DWeRv3bWLz+7OFKQjn5dgBSxVQQB1QyGFX6D6ezsEezwYNKo6FTo+aAVDkGZCCkZbIHY4xA
# DATA 6tH8Ra4UhWtSRQoXdYUp3rsYU7NY5q8+pKaNGnNQKxQq30V1X37WdZmK5pHEg/rrvZ/wFImHcWqVn+1bF1GU08/2V+owz6QP/Gr1
# DATA u7lK16RKt6F24fX7u7fjrOqi5lZaVsXVla2mE1GIf8m6KPFX0Q2oaR6qqPJnqcTl1U6Eml05HSb05aD6KBcc2eqfPdSRqz4yGWLl
# DATA gt+uUthU2eKfRQdsOdEw9YjnR6Z9HyVx//CIuqFKjVOWaybVqtxd4SSZZzZ1BhxMC6EU278dap1CHYDvQOX/cGsZ6dT5laChQ5UM
# DATA pHhFRzSKP7QDblWr5pGqV6nTI4+GfmkYlIa10kx14eX5dEaPD33p/eR1mF/BTJaASuBDY7wbz/aCSh2vLjUrjeOTUqOCL/vUo1fr
# DATA KqYqT/YPR2QJUZWA2xURkF+pS2CGR6lcqdYa9OjhOHyg0uA3e8NDFanulNrnmBJa40gHu0XOl+60VKOoBZzxiJrfPidqFJeggezM
# DATA v5vfXJM300s8lesUYq0YYP5JbhmPkME6ac1Wb/goHh+V0uMjU2uYuXZotVdVQcLFfPpI5sQl3q8gI7pqKgDT+UGVKnIJE6Y9POmV
# DATA vSb6dBMRGaTskM6tq8WBi93lNPbPT6JowjXZrzQKVdmvNky3YrJtXc19VGHvheRlS/KyLnkZrOalzrWgShVi7ThEc4l8grhfYOsB
# DATA /5GGF6ihlf8+YnfIublQbKeb3u6FMnIpr/5tmMCfFU2PA2OpHBaa5aMKvEEPIdPANw7iB1H/8Gdl9sFQug/RKMs+SvkQbA/KaWT0
# DATA hi7adAtIJ4csQ9BDhIInH1XIpJnqzrEsdMImyi7f69F/zN439L2L8SQ98AeJR/9u6t+4gXL4XoUsB3oNp5W7WG3WZEVab1BDkLsH
# DATA 8dEiiYwhmV3thewNtcKptIMka59IVaXNr1VTifPrQrvwvC9ttKIM/kLWNKpZtea719dp9TB3SPko7NyY7Eyl7nul+2vYseQXedQZ
# DATA 5u+irEPJPdyhLJNoRrPCvVqJ6jkVyl61RCVL3UYWo0eVXpj0H1ojizXqNHmoL9bCdJEMcFj8HPtiuzkq7/VmB5j9l3vDeNRfTSbf
# DATA UoH7vFQZL2hS+tA2EPgKBYTf7crTkTw8wfZ+2xrorG1T683nBnWydfq3Rv82YVoVyonrZ64A2GeXby4bDHUzwCCQQm8oaT6YzIeS
# DATA J3vBZN/TadlUEsGq1faoYvymxbpO3QAlC52EucVT1oBkoBn4MbRi1McHhAhfpTXItdpo23zVswe/VhXXKT3xfJc6SpmpehzdveRa
# DATA CeNzHlXgWzDWXnCd9RJv4sWcVRNRjy0VMd8u0AKDtS2Qw5JNhQ9znZWYe3Y/76k6t6UOqJTx+FFfN6O02kJNuqOTIR/LRG91QJMy
# DATA 7kV1jA4oKfOlSSOPhBXZ/p6zsSsNbTWr5hdIt6J9kWss7bqduuoh7irzAo56S+bHHMUPdzA3CnMU6jlo3hT3ood2lhTnY7o56uYh
# DATA 425FCoWml0eWEWWiXt1hmJBnvRDTDZoP7lBJcnXDM98CfINNt9og7DEl31971d0MtHwsvZk1MKufUhrcJ0cPC34DaiDhUdE7Iqbt
# DATA lrppCiiQSWSSrzPt5uqkckPT7IYF21a3pJWxtWAXFLtwMQhUkJ5MCvHIgW/Ns/w695TSFLKMLjpv+mE6jPIZ/JNh3O9Hk89yDejP
# DATA BEQYTuaPqLk9NH6wB2y623MjzA+y99XPafp2VrY3NeyC2y2cLE/ghn6EtREp5UE4jkfLgzfJxJrSuFz69JX34q7eQ//+dDL99JXS
# DATA mP5wuPk2T3nZp3E4HqVWNgW710flS3lY8EoVnVYFe12/08vNbrkJq0nUec31MD86cowDNfHJQqzZw/06o3MHA7BY5dtZLK3WZ9WB
# DATA BsZXdUPOrcEzld38k9RjZ97qwkx0Q3WozOLRqJxMT863spVNPY9mptR1N1rPfkInbtp/XXXQc7jwOLxiK3jEP+mCoy5yFM5SskrU
# DATA B3sCbddAHpjnw9K8L9MyzosDxCY3ju5UGefbbK1HFYpB9JB7cunAD/xbZZ/HRstHZBkNYjNMF/PZYs4nG4qZJXMq3u1fxrLNGmsW
# DATA x9zC+TR5qIfddbas1Gjd0ZkK/eg/jaN+HO5ZJlqTurX9hxudDranodZE36u8CvnWomyS1dGJK4ucxsB0V7LJrjM8P904/yw0yhpm
# DATA rnZW5ueTxunS4L6a50YXMsa0sbo5PvbL108ha1hsyM8Qd8yWFYNh87Q8GGgfY8OyUvSDd+y5lF09g4L5rM3Y1XpRr3G94DwsaSt3
# DATA Y3zYLSOuFx7VO1nh5CYUgbjp1FQzPzzsnvqdk8udyJr5D3fkVJVMume8pJmWk6i/6EX98njKxSJfqXWsWxPjwL9X+t6BbPqgD+EA
# DATA 7SacxOPMZZSN84e8KBKv+UVHQ0756LYozbCkF6OKDg+xj7k0lflhuXxlpc7qFdgKUHPDLs1P75vZRvGmR49yK4Z61xZ2CNIf78F4
# DATA NOG1T+zLO7h16+TkpHJSq0yTo1tBtVq9pTZ4YQPRG9MHuLHqVb1mnf7hZV/UeE82ANJ3vuhJR5Z9T/g5P8DnAQ1BvGeqVq316x1s
# DATA fLzzGsue8G6h9/2m53eGteC4/YOgfuxXh/Tf9g/85s9yDw+CQW1Qk4cRxfyqaEojZPTkiWzTRJ4m85yC6Ujtb+Mbs81YVHG7S/zC
# DATA ++ay3XVq85O5ai86H2Q7eswegKjPa+FLswHPypJO1avXG16tU/eCRnVUqwae366Va9WW59dr+YzpN/vdqLqaq62aV2vXfuy3mqMg
# DATA 8Mudhhf49Hi1fUx/30PQjWqQDyoaDHzOY54u3Of0f6feaFQbUXaxbIq+tvJShNr2j+uBP66WA7+OV5Y7HY6MiojnS6245BuCoOoF
# DATA df/YD2oj3/e9RvvHQaf9s/frtY5X86n6BO2RX22V660fB812PnntXicKw5UgWw3Klc7QD6rjcrNK/xzjY50u1+rtoe/T5UaD/jmm
# DATA j4WYd5vdan2wLub1jTVVbV+kinqAE4oPlSf4QNXwQ57fH6jGcqintgffaTaa3RouGO8TPcL/OzQGzeqV4OA7kR81otah8rEdfKfR
# DATA abZajUOxMA6+0x302j08wW5n+rnfrAX9Q1neP/j0lXvR0TTyfvQuTRc+Dodke5bu8vaxlLrCcholMZ7VXdpOt6N7qmC3JZlMWZd+
# DATA INakF+Sdzm0xBMztZjRS85vvR9Sm47AkQReW5g6LjjAYZ6VWpX58UmqJI4wDVjvldpneb/Vv0Uw1H2LRUW6beapgVh/QPvT8OJG7
# DATA a5azKsXk5Bsw/vRi7CR6eIHlgWwtQDyABbNInFbVixk3Hly0xY0Yea9AdaMxm0ttaSVp5xl3yrO3UsfYbLhOS+XRalv/KZr6p69g
# DATA 9x51EnFvzjvJJ7wB0vtzCJd5t++YLZCVzxdRsrzH+wKmyV66b91rbr6bJOGyMkim4731z90djehR61m1l+8voyVEHvUzaOEVbAek
# DATA 2PLc0nvV+/SVAzuC42iMU94COHs/nO1xoIZKzsLJ96NlyRuEoxEq9773EMIB9F8JQAT5eU/ZPYkE2NfvUlbvWZF6FVpn+4eGX8wc
# DATA F3rpYjTyXvf2JBaVYZjiZft0SV2hoOTKgRWBAw9HP0XTgGX9D71HOPLcG1Ks1BsuEiIef2Snmg/nS7IVlPahfjyVx/UPhyovculP
# DATA N6S/JPFGLZkcxYOlBmSZbMEWmzVpGeCQ+Gokw+UeJs/7pigiSOH++d6nr3xHPL+fvkJBQ7QoGgEGW8Hd6nQG3Yhvh4Ugh9OTjWGK
# DATA MXrhMCeL8V7c389S88Fi3I2SPQ7zU8gL0q8VnZu5R/tqE+meyMIhcNHFoDd9+gq+3qLmHE8O9TEXOePyShb7RYLo/+ij9yqy4/KH
# DATA fDyEvkMFznsDWnw/QTiflbyHCPgRCkMeDe2GJE+/PYpYd+PTV0LOhrCC3X/QvklG+Kbji9ZEMcal3iju3ac2ha2nH8fjaLqY7+3t
# DATA o40jUkl0TEZFFikKB4R5sl9VVkhUsL6hSwGzCbzczqfpBBua9wYTJBxlgwdYUG8MwZC3jynS7ynNFgojXXTHMRVkyYuOudju0GP8
# DATA sQL1Gfr7lmzM2lNFzQHRdJymQj8GJySeL/f2KfwJbnikovrniN5P5MBFeBx9RpGs0INvh73hntr8yS8akdGchiJqx70LRQhfEZ+f
# DATA fKbe+GfSA8Yp/93jG+iN+rmffKZLifIfu+OhALov4cv1JWtm8v0VGlVGi36UqmhkHSL9Su8zm+Tmd7WIPkrY2vqGqN3jRru3hC6o
# DATA eSZf+fHO16li3pPkUAcjn3He6NGhjupe9viasuH6gvfp5FxFVunPO2QHJUDuIqOaprZ7x4gFKMW3vbW3H3g/qVT4c7+07g5TUGQB
# DATA p0gmx4O7VysxEulcFqF3y54x2Wr2oS9mfb2ZPLeBX+X7G2rb+/o97ofyjITFW9pTtZ0dZ0LJoDiOKtzCH8m/+eptFrzydXz6IKvg
# DATA fEuqi41+MpliHt5chPIwlaEJBYWIQFZsgE9fWbeTz44W/y4R448SAS4GCT6rD/K77onl27oqyidv7DqqTJBMjdeyX7ZF+0DF5VNI
# DATA gY7J9pDaZqKwqeZsyE8dAVV79Fey7yZHNBmE6eOxGe+Z99LFQi3TrWVDvTo0ByrW1yxUm6zeqLqj8wfmqhmh+ZvqyeUGGvVpbsXG
# DATA GN+ivxe7e2ma74omqsl+zmRWQuaQX5dc9P7qryjWqBDUf4336M/0velJlLxJmbdnspgaQsoibvqVuafJSkLCuV7jxATdVz30rAaB
# DATA TM1XOrpgVw0Wb4QIEF23O818bLKayGnZ9/7iL7w9HbXbt3VMECkOyFQBk2+3b6ukoP7iFlnWozf/GUdBmht/3Je0vPqqFJQydrBy
# DATA qLOfv2TmDr7tyx1ZsJIf6B2r2YikFI+kDHGDCUR+21f3FIYPCYtrKccwSnngoJLXJbqmMXI7Qlu0KgWSY8pxawPOPUQvQhxVNaVM
# DATA 1oHs52scblQWx97+7TtsM376yjvmUBiayat7MPs+fUWaHqX/e/Kd54Dc3OfTd7Ctbi/YfxUJ/j+/q3xK/5u8pWfJ0+mcXa1eOPd8
# DATA mrG8KgHwYTMKgB5a/x4ynm7lb83e5fO7/v0frAd1hHZ4rjeWxi0zwOxApjuY7Q5mn3cw2x3IfqEPZHu57cbqHPQzfVDbeM7459wJ
# DATA wJF1fPvejFX3MLLFfWBN9Ont7HbeVszn5J6t89zPy6nG84RbbEcpx188zndeo5622Az1IhmiYVYq2rLeZa3gyYVwxN/yB9WLi1fS
# DATA pHtTZK68aTnp6WgoP/adH66sfbGZSvZA4eC/9Qx/4XRwBszucNEeULlDD4bKC/ZQMl9iU7F5fia6Aekw5BOxukZ5asMFTQv5OPKi
# DATA S+OaB6+uhzkIhfk5x4N3KcXTpOL9cBZN+JzvgM/u00PqMD9XVo/CGqLWUZ30ZBsCA59wN70ZrAYKaKJ0A3ZU3vEKPm6tI8DniTna
# DATA ZC2QkX2Ec2lGhucvccwZFQ6nu5kM4X24MO5eb4LLrH4k74jpp8UMZkNa8WBL8Y8pm1TTAZw81GL6sNRUsyFzecoSAINFQlbEYlUN
# DATA 4cU8bGtCcNabs97Os97yNczp6zh9nYuabRsNxOvS3bmHLWyWHAReA98mhPOMAs/T03jbNlxid59ny9XlLDle/2D7A4siakuOvsaF
# DATA jU5I7Fj2CehMVl7AvfH+a+IT1Q1wwutRKCQJzTxnuqvsCnvFePtHpcGbiLQWNiWfN0Th4jjk/UYNtZkkmvHuo4r07Lc4joWoihfC
# DATA VAd82yGi+ikTT3PBRLNWaV5hNMUzQj9rLw1feE0crSpS+h4TKfPQa1Pu8LPIBXjzHf8gqL52a6qswuI9DXVPY8s9flXdRB+yu25J
# DATA tLKkKFtd56ZaBaMHs2YwtyWPyGzgJ9iQSMb0Xt4TrNKpVkMxeumqmV2Snic+5hfNaJyeSw7ckiAwf1K5Jeu0dijZJb1DzVy5Yxmc
# DATA ISZkVgdgS1Ox0SjNfkGpgvCLMSjfp8GQ+mcxGrXX2mr/GGOjCbd8NhTNQBsnYkdWvLv9vsdnYpVZkOrhM7MhvfewhqJUPTERMCPt
# DATA AvLr4uhlo1QMcepx8EbswqC3zRajEf+4wDIsDepxoo3/H6WRKO+IiI3o/sTdmLJYpOq1iJSu81iwTTkKZJbAsGBTGj0R5jVximkh
# DATA JWkinZ9WuWJ7fQQBfauXwxjYjVgvkzONO3gpEi6NF99qtgdAZzg7w/k8w7lgIDnL2VnO283hZ0Cx8mN6GzeOVDTzwr5qDZnZXNBs
# DATA xOBidN5YEfF+NKcCnRyJtF1eelHYYtMBxq2pkoDMlBJFD7FoJBf8s9iuKKWgtiy+Nqyx/pwWctaNnWJcE5eZEamEBYN9StBbDCW6
# DATA LIY9HQyw/QsyfdwXpN5wekI/e1RCMlxyXlc8ZVxA0pJid4xxF/3MdMAdA+e5JV8pPitOTn7Qm4fszbybYLgamZHOpMhO2nvslAt7
# DATA ZONASPOEeqwsZRh5yzxlkA3RjEwNRylvF4OlgyQekS2W6l6tT4U3pN6MS4mTKad8KIQJi4rDjUim05HMncSI0f6y6ZisxrlSFwxh
# DATA Fdz3tFLIlnS+FS65J96eUJShuCpRxjqN95T/cRBFlKx+PGBpP5rdwVCDwCH2MGIfAlWruWzBYI4y/YKmiF/YBPQ+ZpyPx5xCBMiW
# DATA FbNp4RikqqgTYiy67mIplXo5R33GJtEtifwoStckUMyKXBVeFVQ1VZ2sVPZbnkAVHpVshCbIo04SrTNiUaQlbUeCFBf2Y5y9k4FO
# DATA 7FQlJkm19yPov/QpE8kuZNsPyYedtyBjgp+4Lx5X7VJm2Blq91jeKfaknkprqdNBnIx5cWTd3JYT9THljczHwfqd4RgpmUlGbZ1a
# DATA kLGes8XvVPzXcj/lB1dHMgXU9DxMxRbm3sl7X4t7Uu/KsAc2pRXy2/iQqfHcZ/MYUwMyfKmkw8U8RrcRJqzTNVbKk6x+Kh0K+FLi
# DATA NiYLAdfVlGJjav9yMj2R+olWQk0EfSQEW3WC35py+HPsq0RuS1ukBM3gSuCukcc2sUssvwIaP5UytjTEIwPpSni6kFBxU/aRjUQZ
# DATA JimkIscBaezICFcUZHPdME8RJsuimqyZT9iyspadLzbzC2jtP3pUMgyd+REgv8nSJuj8f2e/PP396ben/3L6lWLkfHX6Df3/y7Pf
# DATA eKf/DKYN/fAF/fubVXTO/6IfHtNNj3E/w2++Ofv16Vceffmtgeh8TYHKZf4K0M4vzn5d8s7+mp6jZ3Ab6Dnf0pv+wBifv6UfhKnz
# DATA h9PHZ7/SkfkT3fJ7AfUAtuNYOs/BbAadMo4vUYfTpT/znGj2UTSlcJK4p02wivf2g9lIxucR94iR9A3pMJ5RbzGyvBG6c8Qq4izK
# DATA fAbZXGg6GqnxiV6qZX63QnWwnKjCUy3FoXXy8xvdg9w0WGddyVwfXierOuZWmHTZ5eIDI9GbNne/J995RL9iwg6Pa2pYn6rNrRhM
# DATA HWBnx2K7esQO1t4jtj5ROKXMxcjGL3IPDpk0inKG6ZDGE85HlttP55ipFnYrazQngjCHUuL5Cl/n/Oq32aG5pmU9LczO+clwnB1n
# DATA CVyHJaCBO5c0AF4S5+aNDf7XMvbvNPRfdOS/mYFfqudqPmQMnmevdV0HjMfKAUbx5F+9Jr2rIA963XimVhJV4VGeJXipAt9EkjWp
# DATA ypuSpySwvWS4nA/HHIocMOEM2hXBo4osW4ikjnjEeJkFVmqhkj5Hbs+Vf1aOyQ3C4ylGBcWa0THGCwRuwsMpPagtBnWu7jCzF4RY
# DATA BN8PzIiTcDK33WK96cwxdhxjxzF2rpOxs+uostM0Z1cr+YZN/stY/Fdh8DvajqPtONqOo+042o6j7TjajqPtONqOo+042o6j7Tja
# DATA jqPtONqOo+042o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+08S7SdoBFelrbTGjQGveeItrO69rwTc4dzV+UedmV6/K5mM6eQ
# DATA 1qgXcr3ebOe5OVHUHiiwEQ43UvR6HGityTIgPQ41kGBYKsOvN/MQnxpl+Bo0Uqvu1YOqB7qN3+iM/HbVC5oFak/TbzTa3VVSTr3m
# DATA 1f3Oj/1OfVhvHwdBY+y3fK/6Y79aG9ZbxzU/H4Ve0K93u2sS0WhXs0T4QcckopYPIOgE/cYqsYcy1qu3gqHKRYueYx5Yoec0L0HP
# DATA 4Rpr0XOo8ufoOY16O7wMPafRjwZ+Rs9pBk2/1Tf0nF67O+h3MnpOs9nw29dPz1F1vMzV2IwLNSHo6OE2d9M6R1WNx5FS5/ik1GZL
# DATA KrfG1OgND3cm7RTfphzctmtLTAx1F44WXA1uxw5xFbejJpptY6yijA95J8cw7E9PDqoevBtVT5dkDtDD7Xr1Fdrtbkzzlqyf5HK9
# DATA cFNurUyG8wIM53DDfoDV0UpRktZ5amXddkvIqqtRQ5tuKFnNqJv4ne9KVX3GZopPrrTPsRFzmWcXpkqMnrzACnGUHUfZcZQdR9lx
# DATA lB1H2XGUHUfZcZQdR9lxlB1H2Xm5KDvxQOw3rHugxj+0v0ndua1GTDVwyW8lrov7h48sTM9DyTdkxm0OBqeOTDCv0hPA73z6yqur
# DATA 71CV+lAPKOolqzdmt6gDGnQX27mHChL0AY5xSctnU3605NM5+q3FKFW8/6rOwFuH0vjgGcqaKpSJQlnfQD+8vm3Ev6KsMDazSSov
# DATA TlXmD+ZZmql3/PSV96yTdyYZ1F2qFMhEt3DOxx1Bd0fQdz6Cnj8Q5s6iu7Poq6cGN+ptPgtn1At1PNdabHEa9vyxAC0qc5qppSjh
# DATA 27gfhWkO3cInoqFsCXIRjzQpdWdyTlgrqfBWusJp2V3PoHMSWJ8RYzmL8ylJUHoVXKgz0ePrsuwi4rfmMKjaZbWqX69sV1RB/qTU
# DATA 4JVwuP4x0zM3V3i7LeQ/Iw7HRC9OrazerPJuDGKWRpfPeY136w7TfdpPrSi0w6LE4U50aHIfi7tuEnRXXSqH9X31efPdcryeVe74
# DATA 0+Y7uc9VMrO9aPN90m9z+vnTFlF5OWiq5dzFDrXV3DHEbNFyz9UE+M9tWdfsF3jruavT8wD5pPO8mGcFsU1265teQKxqrnnJgnPj
# DATA P/7hf5h0FCNu5f+MJUrR54zCWaa/qpYSeU9asoBEAmy0KUsxTKAEz1rUUCuNqRYylCmczahOsr4udcxofTSJnczl+D/0WOfQP9I6
# DATA tKxVzYsfWmT2hCq3OiyufF52y8xOPuumkR2sNo4zXFZJMTmjj17SBfYFc02hey0QQFG19UJFlFXUixbQ3/zvzQWkK70Uz7soBqrI
# DATA qS6gj0+m1EYT6tg8fcovVSYI9UmLCTyRNCTNKt67NMrDyBlPj0WQgtLAggMQNjiKuFtFAcn+YVVOkVa3UKX15KViUnBj5WK6hYsW
# DATA y9/9r83ForoYKRWRA+1NE5qMmJYzURNhuczTnC5rurKusnzyZiEaVl9MB1HwHVAfPj1RRZS3I1manc3i3DhoXY7nMKKfvJTsFN1Y
# DATA QWX98oV7uN9sLindx0tRfRImY493d2Vd3AmuCRynfwwtbCqZIyoYXr9AXxfJcD/pi5RGxOqx0JmOJoDgSAmo2UA3YnJHPBdNDuyO
# DATA tX9m6sSTl0+WjBsrnScZgf6ff959BHoTg2yUyJBg6YCP2a6meCX3laXNTSocsXp56I0XNP6MwgT75GaQT0ZGez8W41ENMGQigWEg
# DATA zQYl/uQlkYvu89BU/n7XpnJvOph7XVT7EKWTdWsY47uURWNo2UAzpkcjDyYHrAgd9n8aYn+OqvEpCithezwexyOcN0BOQaWCLPXP
# DATA F7Go1UAFkYVVpAC1IvQVNJVcMi5VQHkjUDyathForkh23/lgqn2PWlOIZx/KJzhNhMqIAXrKnbguWCX88yTsoJdD3MXBuZ0r7RKu
# DATA NOc5e0k8ZxfldT8T6o65/Zfbsd0y56aBdI6tmmRRHrFTayO5+xlVgXyORNPO04a29z1eB8V7tZVcOct7rYzoJqL3asrVbUYdW5wv
# DATA mARVPN9IYrMzqSS+I1GDPJkax0XmZFLUPuUQHgPKbWT+soIueYtU8KWQBaRgsDNCkpAWtbDX1Bqlz811MtPTvJQW+AfwdE2OAA0U
# DATA wLjo9hgpcEtZUINvlGbWgZEThVmdiYraSqIe+0zIYp1LaWHeA+vbw0Zc6G0e5+qDbGaTzOLtqtBEnWQNXrQLdW4hhysvk/FoB+HM
# DATA R2c+7mw+2nXNrcO6ddgntBo3GqnXsw77vnA/baXojHj4dEgVN0EJ570/qF58bDC3zKl+yvDa6taV9cJsISlbHtu0tmgvb9irNZvu
# DATA LzjaC0sJm57KuX9zPu1NTxTdlEU366bnit6zoldw48pprhR4kxViiurUj/tcH2Sh6fXXtHylKhZ1L/jlsudUWOLqnKkmnRcXwXHI
# DATA XPP3bIvK09x76tRtm0pcZvrVO1DEeVPBeJlrQM8vQhwLTXMmoc7Q06fKUp2O7LdEMz2eyIyTTfBIz6QMRJLaj1mtWrCpQKHRM3ju
# DATA Ld2RoG+xh2dPCYTwBMCY7OqpT2CJS98j6459cS3zvnKKCYS7sUCjnrg1XS24bN643mmc1bVsbyE4nrqPopIulPD5DPAXx0q24IAs
# DATA hTQd59iA/0NB/L49/Yb+/ePpY2D4Hnv4xli+b8H6++b0K0D5VumA//v0T0z8+526+/Hp1x6DAn97+oez/+v096dfnv2Cnv2DCvRr
# DATA hRD8+uyXuEa/fXv2hUdfQCQUECDIhIiDPAdgIXMD/+RggM+D1Z/ruwfRCdkOPImehZCuVRAA9OrjAeQjupDs0hgQ6viwKntXYXWn
# DATA XWYeqO65qzst3WcvZvwaNCEOj4yMnvhPovlithUBeBdSF15/kWKzC7VnBwDM2fu6l7hp/t9qsVwf/Y8tLCasZLfm6luRZ34rWkaz
# DATA OCJrQ9//trrgQWUICO1pcsUYQFYPYyT0Ys7jvzqjRU3MkQB3LcKrRwFSX4NFcGrzk3iATodh8Axxxna5ZPoAGjoRn10WUx4GK2oh
# DATA dW69ObYwLFj6X35M1eYTvfdEVzRxqZIlzowbTOPio8kKFnD3arnZ1llpeE8LDrh7Yhwk0FkIV2chaDTgpQyDl8MJeGNGwTXYBDuZ
# DATA BBe2CG7WIJAqWswOYwY8M63qOpCAVqrV8teGKGq4GLsv7i+9oyTsL0IF/Uuz1QfIGObX2Bg1mF+UWMqmTyzNH7PrCWttLIuYzqIe
# DATA Rn5jiu0EBzTjOitzU4JT2UdHGTgAvowrYHk6KKNycj9LdajiQcUWx2dDsRzgo2MCnoqDYqsh+bOELqW8lqpKW5lvskjIkeUbTfZV
# DATA vA8iAOTkgmzau7eAGZJMF0dDbzGhYprLGXZ+ceowgg4j6DCC14gR3HkY2mmSdFGD+kbnCJeZIlzlDMFRBR1V0FEFHVXQUQUdVdBR
# DATA BR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXwmaEKRq2oP/AvSRX020FUD58jqmBx
# DATA BXonpmAentepW/C8VtXA81r5fO33onp/sIa+1wxs+l49o+81OxvzNiuYsV9te4Hf8ny/7rVbXqdR9huB59d9Ki+6GrS8druA5Ws1
# DATA O+1uex2WLxdl3oe5Gl96oYU89Fsmvo08YLIaNXutNc8HQZA9X6tmyMT2bs/X5JUqvxpBll+7PV9vWPGvWfm94/sbbQv5WK+1Lvp+
# DATA v2mXt5/Fv7Zj/O36ImXLj9d3e7zZspNvwx53zH55RCW/2bno+/O5V93h9ReBREoj0ZBI6cssSGSvFfZbfh4SaR4xkMigWus2OjlI
# DATA ZNCtt5qNDBLZq/ar/YGBRNZ7zXa7nkEiB36/2R5cOyRygv68nN5fZusccoTyOLqCdYfAcnVom4vtB/NabRHmTB95Gc1mMK1fs4dF
# DATA ZbgdTAXaRXn73grFvlNbObsRK3MR1YseiosoJajvUVnycNdcqzQtqqFnZ4u6zdO7WvJ5o2et2Cefc7QWgI5bdiio/QiSjnJKP4yj
# DATA A4hebqY0mnwoFZK7xfQrFnJpa3mxM8UUmdiDK9VEzKdgl5ziEBwF0lEgHQXSUSAdBdJRIB0F0lEgHQXSUSAdBdJRIF8yCuQqxHEc
# DATA Ht2GqUe9Os6YUZJvyVd9kgWZoJCL79uKAmhVr9LTVBfewYbIPX//1U9f+fd/qDDx8O5anQF+Zk/CD2dy2ABvpGD2TTgBwvk/X0o4
# DATA b6LF8/GlcThZDELW6ZdTXXIekZrzTI6+4VBVKMiF6AHdyIc/yRxIaWjLERJzZ3Tc6Xt3+v6c0/drjnC5s/juLP6TnMXfqMd5rWf0
# DATA RRFxygeRs+PeMqy8bvQ5n758zE1odcpoBxlVE4UBH5BVVufeeLyvKIm6hU7YAZIJ+ukgTLdmLhhFy1YjryQ5jiey7lVVqpO8CqT0
# DATA JrHfhn/dzFM0g7JdVS4abysQE3X7mol90FgX+cCKejsX8WqlsTnqZry3o64vqnq014+Okoim6uekwArLpMC+ZlLQXJv9NTv3/WBL
# DATA 5m9U6NStBDVaOojnVZ3TGnGZh0h3JtKa9RH3nNmHedN8fZOhV8U4st5dZo3cvoFF9kU+X4o7SufSlciTgmc0VSILg2/uLgXlmOuX
# DATA tO4A61fo0KgfISNQGYiY783EbOjHmPvxY9AQZkmNk3ApA48UJ4/9qRbWOFqENOLMo4ilwZWwxefUwZH5haP1ShRkTYx2EPB88Q6s
# DATA F0ZFZ1k7y/ocy7pgNDmr2lnVOat6M1vpWVK+yreC0OSXEb/6Efh7Ru0Iq9iZ1hHrycAlXjL6TYIujsZxOmMJGu9jQ1dh4511cyJ4
# DATA 5k4iJrOWPL1nA6NSNMMyfkKPoP4ULeo8wXFF7MrcR0P/O7GSPhpOk/hnUyN5oxT8Qy8NB+DrRAkZRSzBZEolnU0zhXSWKGLRKDWL
# DATA iMJ0ySPvcDqOIMrDswmy+0rCyRApHtxLozUNrDFMCO6sUsotrCIoNXBsVdgwZcjZNv1Ix/09CPPkO0BsnVCqPeBBZh2isYkWk5AN
# DATA G6pXFe+NeDJFHaJnNGZXGwKT6MGcDUleUkEGqX50msJtpXpYZQJJFRjzyyxQ6DpjYm3a/tIGI4ymRzqFH+FEs5SbVKvcnC3GgizU
# DATA P+JMrMhwF0TCa7RUavnc46f3paZl44beFCnyrynrvw4g1c6J0IqkDD1lXJjHZ8GA20b2ztNtifpQ5LykVURLJZmFkXo25i5M0iiq
# DATA YCI/283Kgx2AmXEazo1gWDYeUV5QhaU0yoRT6SlRlmGX6wj7S7gq4whNYlfoZQrfOMfmAQUwJ+Mw7oMGW/HemnKTxPBnlMkgAqcM
# DATA xgE6v8SKzQoBiS2rc3VfTVy6oSrshaWgb9ZTDJPUXJFBYikXtMi+mpzln+cf81MvvTiVm1ZVeQqk+rOsL2NigdTcDGqvZPaf6H2+
# DATA IU+MwqVCh+dNlZR6wqt9Z8BDKON6+vFY+p+rfQO2Kd75QI8dSNMsmvTi0dW+hfdwv61bkF5Cs3vQq31fQwAWg8jsGaKGx7bkhFpb
# DATA /l23FqNrY9C+ePMrR6J1U6vdJYPdROqFn0hdFD37bEkImz2918EwLWb2lRNM1ygdn88vHeUICqIBzG7IvK7wFrzus6Wj/DxKiO6I
# DATA W/ByG8u1EZ7JrUq+mMlGZWVynE17S94RFJqzOQ1mYV6ICTC2Wpl5aI+mwLZ+rKi2YtKUzguz0sybUPAkaPtbBHRztZasl+PofCFp
# DATA 1MlxONMgh53KYE2JfphE7FHPqWGnUZpqVuFLZLplhKtueD9Kcnirfzr9CtSpsy9Ov1EMqt8z5urLs//GuKp/887+Bpip09+uwq3+
# DATA EbQqBlKBY/XF2d95p787+/Xpn06/OvsVBfq45J3+K93yR/r+C3z3Tr81oYGatRl49Qtwrei/jmn1PJBsqQ7jeTgbqIKxBHbIuGcZ
# DATA Isjainkk6MM1Ably1TlhTiYujQk7LbhfGigwT18uTdHHyf5aYeRRz5Gyp2srwuoNbKBFO4nQWTiAlW2ASidw0/SqYolcH7sKktD9
# DATA wnvXIqu4ipkb3+IKdz2wKhr1ZmrTL2opNglP++GS9xFS/bgfOWDVeeV25ZyqN9AMuARmUYKzoqxYj+N4AwZsy+lLj2x3aJmoVRBr
# DATA C55e74dY/lES9eMI3mgwCqhPjRJ4u7LlFNUvxhMyhxaSw954kUp/JmbYUqjevXgWrVCsdqmpm+2ZQtN7WvSqXRLhuFXOCri0FaAx
# DATA VZcY/F8Kz9MNDfxXPu7vNOzvOurf1KAvlTGfejPIP63Gch30qXwSvWE0msE6IcMDCGYTuSzByXA5H46xIitJP5ChFkLvOOEy5w9A
# DATA SyNbZHWUOkzQjN4lAz88pnEy1dmRiLQZbz3AmmyyYC1Fiv84Nlyg7ewptTsCHqYIS9QRn+mSgZhjv2EwFxeHZRAwnojHglRMiDLa
# DATA fz9nXvA+QL2JQqGA+CUsoADUFP2DPRWw8/Qa+WI+hTxUj0ldDjDlAFMOMHV9gKnzxpGd5jK7m7o3aLVfxmi/GpvdkaQcScqRpBxJ
# DATA ypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJ6pkhSTVr9WbQuiRJajAY
# DATA NPq954gklV953okjZWdK0PRqrfbn5XrZb7c9v1EvB9WA/vqeT//UOx59zedQL2p3a41VHlSn5QWgPtU8v9oel/2A/qmrrwUQFGVy
# DATA tdddB4LyOxIwpT+mgVujj2oWeqnWaFpFrzhIAiXKg6uiehg1opWI1lu+F7Qp2Q3PrwXjWrvs1xvq20o8o253sDaetdX6VW149UZj
# DATA 2Kz67/v1wKu3/WFD68VZDKxGPYjWBblaY5t1imnN/3GnPq56QaNM//jtcUCvoWJp43M5aNOX1R8KL223m7Wgt+WlF0EdSQvRqCNp
# DATA bBbqqFtt+UE/jzoa8P9s1BF9DQfVHOpo4PcHXT9DHbW6lFWhQR31w16j08hQR+16o+o3rh11xDtMymx62CwhFdn87NPHSOjJf6mZ
# DATA 25MBm2kkM4NtkB8eubI370AfyjnhmsYJJ0tvq4AiK+xVhzyPsLJtjh6K7u8KJ9KWRlAMwLvAeL3lse2D90YIkVWCti/QExN6c3oK
# DATA hdtCqbZU0ebzZ3NyHEnIkYQcSciRhBxJyJGEHEnIkYQcSciRhBxJyJGEXnqS0EBxhPjoFSW4dHJ78D25NFz2ZfUQsB8ybkqp+SkN
# DATA 2aLkq0tzdRlRj6wua/rQOwiXCUKDVymHjpgP9AnFUC6e5EFE6vd7FDz/nK79+d0JRJFgLND7+L7l2vs+ns7DkZzv47veD+fDCvsN
# DATA 9gavnryavrpUN9ucoewkizsq7Y5K549KW+ea3IFpd2B6s5TfM3CQGmdSB1k1D5deiN9z8uZzVj6R+owSMBLhqDcl/AzZvNFoerL9
# DATA rO84fsDHj2fJdDrQ54+hM24aKo2/2IqySKL0CbTNaURMlkjKnLIE6dPHLe966WKGTjXqqxYdp4Z8RJaNAhslNOChdkJObxTPsYgz
# DATA pclDykrYAjLpJYtx9xDaMPGEz2On5lD1AM7eYz6/+wlcuDkFk4Q13UVBO+1Np/xEbzGDzLaca96moP0mbIhkKfvoPB6isqQNILIO
# DATA FUAEyaU6iaJ+qrszSW86T8RcpnIcTkd9PuuKmFNiaQ7McuAolQF+O6Ioj5YsFG6yzZSdKOuwTDpOpWtVdE4DJnKj6RxJp0vd6cnI
# DATA C0fplA8Gb5UIf4eqNzcdObZNb40Sq/BYsLnL1iZnl745TvUp+hPURXTPLO4zwvle9OMVjxXVs568hw0pEeTR4xGfzMXZ+LTivclq
# DATA zVx3PQ2oQXWgyCNUpDbsYyMQh2WOISpV/3B+nqg75xzH+YQGEqMriO2oOP/u4SgNXkZNJxzz62ig49JRkvC9xVwKF9tqZuo0sOjE
# DATA m/PeuDKKFYUL1eJnkKlnOE5qFM3vS3jiX+EQyTQc2VkSm/PcYTK+nK75GyJEjayjxn9hYXM0wqtWNv8ImY/CG8A5Lb3TNQiaZ2xL
# DATA ETxCUbAh6mV6BNegaW6UGdmomai2h24WY941SJzf5W7f2EpKTeLmlMBfnIPcWSBuRuFmFPkZRbFKuWmFm1bsPH3YOP24vmnFPWRF
# DATA hsOR6OgpxTOvDXgTiFJxpNFl9nx5e0fnYTH1A6bDMhcyOkf1MkDS6masZ+bao1t+oL94e989L7L2gybCuYsZxbO9Ls71hhXlzq4E
# DATA VfY3MqFkNN8hlur2DPGqvudMqpWo2ZlZyxNSt0RNnJ70c84ruUMk9YMmluZCZtdWWudFNNgW0Y0gVJm/YrSyWtrzS0OVphanebEj
# DATA o1n6DvUt1Dq8IzMXL3nN9nc9U2+9MZnUqVerq3tO4J+mWT5NpKOjBB0lP6WRWZh+CzeLb+TuiL8qHTaZmRrIacxqtXHPdHV4Y/RA
# DATA 1kz0lAHLYJjUI6yClBnLc1l9mRawTYVVJk/LKgQm/dm0RGKnTh9EWgVtB8rpi2N7O/qOs723e/Odof1CGtoXpew8ZSFU3gGcbZBd
# DATA NUBtCA2LDobag230QiUJmyk0T1U+9bmQFeT/XjHTqCD0etVEoxWp3LU8ox3Ea6191JmELb5FEK6choOSIeiwlbVIh8rAKtRT7BSX
# DATA klW7xV8b1u68k8RYt8EuRfYi0iUw6uMHsGHY+y/nuZh2GOfNHZpAYhYYrVt2UaqaImQq+qTqIANv4VImT96AoWmp5VE1VouJrh3v
# DATA e1izQszJvivEXGR3zaIKxY7XL0ybEI1RvSyjGKQ4Tobt2dZqEcun8tITziJuiTCa/Y6x5WNtkynTfzm+97ASpBbo9PQ5youjhvmF
# DATA PV4yGZlVP4qjgk9iBQKLYJsjSi9bl68vjXanRQ4iw60HDo/FDvr7069O/3D67dnPTx8D+nP6+7NfM9QH9KCfM8PnC/oNdKHfrMKD
# DATA Vh4+/ebs18AN/fz0T2dfnH55+jv68VfMIPq65NGnr06/LtMTjxG0x/d8S/fQOwQttBEmRKHjLV/SG+hGBxR69i3qH0G/jNeJuTdR
# DATA tLBlSRYEcUk6WrU7NYmOwF/Wcs6y8K/qqxncExZtzlGmqTfeyhB6cxiKqoElGe44QpZ1rbqEmyYJrSuX66MJ8YaA4XRmbvxEXVjP
# DATA FBrEWTf9Tjw3nuArpgkJ1JjtBfEVWUSfl50jtEuJXTlN6K4n4HWAwMvzRTcyJS8e/Bh7aMee7ASveO9PqQZMDAiRCvEYeu+Q9MAa
# DATA AWt4wCwL1WaXEJ9HsukjgftwzDxGcdax8SWwRojEFuFB26vkZiNmTTt7Wuig7Ulw0CA30l9kpNecoEsO8C+H6+ymBvdrGdt3Gtov
# DATA NrJf/8Au1XI1B7KNrjfXWq4DFJSlDCJaFEC6Guc5PG7YrKk3/+n4Lkza+ZAT40R0AYIAE/PvzDfBEhjTVtSWUH7LOJxQ6lKTbkmt
# DATA CV4wQ+MZdWGT+U7YINhXcxzkRz5QSIOEerts0I9luV8vbCEYFpNjiJEhACWRZJVBIi8FqFyyRvopMD/TgaCL8SKqiN69OZIds8cj
# DATA HnjUqu4LDeWEOgrsGUQb5A0GCfJOO0QdPcjRgxw96BrpQbuNKTtCzc+3eW/YeL+M7f6kprtjBzl2kGMHOXaQYwc5dpBjBzl2kGMH
# DATA OXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXbQM8MOiqqD6iC4JDvIb9d6jepzxA5aXXfeiR90
# DATA ZJLMuwjzrJl+I+oPqptYM3de68UJ7H8B+wSSEAX2abFIA8sb+L4iDOVub1br59xucX4obI/u8ei3st+hv1X6t9P4AV0f+Z0qXWt6
# DATA gV+na81yq1MO6sGw3nk/ALCo1R626mO/1ijXG8PmupjUg00RVwCjW0e5ClQPfESG3jAu+171WBA9W7IxGnQ7zfWIpOpK9aQ4N4Lq
# DATA sFmvvo9U1zuN43p1XK/Wy/UqfSoiiDphq9tcF3RwcRqQ1HlNA5LmY9GAKBm9Vi1PA/JbtXa9Y9OAgmq93ejnaEBBu1FrhhkNqDvo
# DATA 1/t9QwNq1FrddpTRgAaD3qDdu24akDJK1js+dFoLtpYaibBxrbzdCvHoZgw72b1F8I+ZKK2bFGk3Gua6pXqlzvyfgPk/q+tRzXyk
# DATA tHFjddNiu3BCKMfDpHyEqTF4FtV+dFSy1t7tz17QmT0ofadWbbSaXXb77Zc2h9S5YFA6yuks6l2USqRtXngPV0wqa0Vu8+K4WgoX
# DATA n3A5pR/G0UE/TO5vZg9lOVyyo77Z5iiYvVKH2HZyJCFHEnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJ6aUlCivTzsXWsKzvPnT/H
# DATA VcTwCDdITnlTHmm6EHYEoBmBztMbVxjm8+Z0zALoK4e8+XgblpJErSrEQZXpRB1f04K0+YNi0kZlIqdPWrgzzu6Mc+6ojTvq7I46
# DATA X/Ko80bxwes5Av1OzFoXfJaWXZDF07P6KPSzJrdxE3rcanBB1aH6qiTDkcq93vg8iWbzrOmwsitGpLm9Vpu7YYs0+341L9Pc2CJ1
# DATA zYMfJF1U78UXXhNb1qgoyz2ZwLV+6LUpd6a2hHSTl3s+or5P4YW4nrx2a6pEAtc80eTsorHFu+XNk+g+a0We+1iDX2SbAWMYNCyf
# DATA nH/2lqRmB6Hqt3X9RJX1UGWfX5Xq96MwXUA0Ggdre2GSCVTfm4skH/Uk0+lcbpBjzZD1CY8g9gx/1AmNWRXvRzy4jaJjqjToANGp
# DATA jlXY3IwVnGaaGOGhZErmZMX7iBcAxDSSB1hvUQn70XCyREFTQcTznHw1YFq5Y/tyjtRLFjjjjSPXIQ7YQ8PRjOfQDySLjeosF35K
# DATA s7NFOotE/5AVs8PJYoCBOMFcSgIEF6kfDwa4suiynnqMcZoCY+zOOltPiRBQEuY7C1y/KOd8nby1M18t89XZqy+FvXpRbeunLNnD
# DATA 69rZAux2beu7NBqx0cgGJNuxaSZFwRyFdIvG9U2L/TwXehfXIWu9Wq+vXNp6rabTZeWts0V/bY6JRaFsnwhkUa5zmag1mz9LMmkE
# DATA qMlLQfS6iveG6AbRLEnEaqJwAhPlE4gIidxLisGNMaNCcOTqBjOKrK5YCz+TDTclm4eMuvv0Bk0MuVjF+aEWYjGqTsYd/nIpnuRy
# DATA xhlDzhgq9KnOm+e8efm+c6MV9ZQFDZkHDHDxdDQSnf0isFu1kzDNJPwq3jvC6WYraZ08X07Lb5ZMe1EfNG6Ropsmny8i8eU8CZ/7
# DATA bmygzobGO6cRVDMBx/FcUNMyknqs5cIxWHAjPwoXRzRqfkTDsKYFljgAMUtkuUfhHdBhhIMBnGLsKslcnmacfneC8X4u/NqFokVE
# DATA 427UhwhaP+omNCILFZmHUBYBxA6lrShrGf0zeUbBAYdUFeAHZU1BZRqk2rqAchz8NYk4S5X4NNkA/VHUDZOK9x7sJ0STKillbqhA
# DATA YP0QHQyQCN2RCK8NWRhvnZAhf0wt1UJxyaagXn9OBR8PoPM2jrD2F/e2wsiHrGrNlWcyhweHvcgmyZ8AyjEdDLwjGrJ0EmWfpDda
# DATA UKb2Qig2cj0GXj08CZfimNLxVGWYarcOZx+PAxSMijnlSyoK3PAvsQr3oZI1hBRmwicLVMU11TkH1pij/jBvxOtSBKKNXmeVah5p
# DATA ZGyBTDjzwTOhaghOmZZFZsyUEh+DTMLyT/GIfi5pPxQnIIPt9MIkWbJy413Ks5D9diogIcwLPE5zfI5DluTLMumDKOZUiZ9YqV/C
# DATA JXc0nfYtd7u8dUoNjUbDgbS1fBFeDvaNtrxk1UfqY16/MOwbcbtq2LfY5bE0cKVfGE8Ajo/61wD9fgPMeyUXqraOXAPj+5OCCum1
# DATA vInh3u+haUgfQ+OabMtJhZhztW/jU0CfGEoiVohmYZx49+EtDldTd51E8RdjqmPBZaZh0j+Cb93Gy/xPhZH5lqEuoMN85Z0+Pv3n
# DATA sy/Ofr3Kk/knuu/3p78V5AvfxeQXUGG+Pf0jffySWTKPS57hyzw+/cPpl8DVPMZPZf3UY4++fqmDotvohb84+6WCy1A8zv7GY8bM
# DATA b8GmAYXGQWWeA0zjRDO7Vnxxs2gKBLQaueciMP2mnq+J3+OIt21jkFPQMNbuZXnhjNxlBj6Knh4KF5P+VsrMXb4le7NjzORmc6Zn
# DATA uGnKzGq5XB9jhhNo7vo+hMQpr0eD4n19aD8boBf2+86TcHmVaBlqAynZ2IkImNNMA9YYz8RQEA4us72orpwqYzqhfkxmPJ/YE1OH
# DATA zFc8BZH7+IHH9cL7iLcHiNv2CPsj120qF/YhNNq10jfKbBLNWdMcez9oDE9XGDLbat5mO2WlDT0tfsy26Dt6jBvSn2hI1ziZS43k
# DATA L4dP9uZG8WsYxHcaw3ccwq97BJe6WEx2tm3yKbaY60DKFBOakWWM5kQWc8rNKFSIGbjfWG4Anq4JFWkqq7VIhuFnyLAK9MRxnDAu
# DATA BoWlsTKU8jDFRRwZN0RhrIbKwHoBiMwS1hb7diXEI9lmhmkCfeyOxON2lER8HkCyXW91U751Gv0hhcDfz+WRHGL85yxJLJshjxmJ
# DATA EgeLcbAYB4u5RljMOWPGbkj4cy3bGzXPL8WpfiLj3PFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwf
# DATA xvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH+aZ4cM0W/VuvXpJPsxgMAj6g+eID1Ncc96JDmNnS63q+Y3WsNaqHQed+g/oez5Huq1W
# DATA q95fzc5G4PntKmVo6zioN39A3/PPUd1sdxWXhctSykoKbikcliCnK1Hv5Mu4Xi9EpBt1WsUAg6B22QD71U7Qaq4E2A6uNoa1un+1
# DATA MaxL1bm6GNqFQmV5BXloFcoFA9xQylahXEkM7UK5khjahXIlMbQLpSaBX11LuWCA57eUK4mhXShXEkO7UK4khrlCadSvtqVcMMDz
# DATA W8qVxDBXKFcRw1yhXEUMG4HVljv5UvZrhRDVhUTlfnHwb0a1Aoqr2amH9bWwtHXQsUajZkHHJPzEIMEsI0WHusJPCxpPFkCj3bEC
# DATA aHQuHkAuCZ3mEyZhtwAuwjMTG03zzMTcs3hmYb1Zr0V5ntmA/2fzzOhrJxrkeGZRux92+xnPrNVtNhtNwzPrN3t+2M54Zu1ePQyu
# DATA nWemvB5qQ4OZCYkznmxJdlBY3gu9SG3mZ21eqVyz6J8Pucgx+35ERmwcliQmhb0oa4KzHZG8yJMPXa37nh8NM31Zv0tO306T46No
# DATA t6Wixi6L01aoxVVn22ei60je7RzIRH5l9dCvWYvE6l4/yHthdHXlPZbDsD894YUYrLhVPV3nrLztsMOCZ8VmNrdhP52exKrcrm5m
# DATA oNl5eo5Hw8qtQp3kyXLgQGgOhOZAaA6E5kBoDoTmQGgOhOZAaA6E5kBoDoT2coPQHqraHVPB3VYoM3ymRJc4Seoiju4hI+R2Ud28
# DATA TR0b1Zk9VK34dvUwfo2fOIxffXX/IS7ybYfxYO8knpB1RXbYcjafvg4j/iNAMcY/5nD2H+oWNLvNoDUGgezVg06902wFneYtjtL+
# DATA 9/iPikL3NmzAH9HsvRZIx+vvH/anD+UdxVfsdfcPH7Fs5l73J9XP7tymd+0fiuQbLnyXg37VP3wUkbGutOCsuAj/jQPcU/HYp7uV
# DATA +uhsQaOe6vYeSfRQOW6rn386jSd73FtRDoIPh8bwqvpRFmj39sJSl4ojfLVbIusxs+RVakfx7Y3W7ChGwYxiu0LeluZB5UZvkrTR
# DATA zBGvZRtfZgQ4QI52P8NWgkl/bxTvH0oe5X/nVWmauKuu+I5f3c/fgCFYxedN3FuR09NU2R5pZJ05+umUVZyyyqqyijkM7NRVnLrK
# DATA BdVVNopiX4PqykeQ49IKIKMp632wZpcRXnm6Ql43QadjU4CuiifImw44Medg6dRDWY+kvufUZFeIdL4FpGvaODp/C4yOzRdUfXzA
# DATA /ANFUYDRqXsyGJ1+aIUR15SgHoiJtJklx2PS2/Cun3enL2rAZIGedyMr7H58Eo2oEz3n3qCq7p2QCVy4d3d0HVdvtHIu0eeWWveX
# DATA mtEg41FK1kPUN1J7Rl6HjCwjiyPme1Fqh0lyu8n2sIiNl04XCVi+A8GpQH9brEZoOGR8OvFakJE4UTI+lMSlpw7dG7EYeueKWsyw
# DATA dsfW/6E01ahgRrpQ2CKzc9PaqKtKYLQTbe5FUAzJxhJndDqjc9XozKwLZ3U6qzM91558alp/9xg1xJFkFzeQo6j+xug0QLJx3Eum
# DATA lgTegi1UpX8XUuua9EC3WNW+M4Ni1qLUYKghJSwl15uOx1HSi/UYyJZrEmGlBRsXdtb+45TN7twTb1V3CZ9ZhF0mGEYNQEnYvzSY
# DATA Yi/FGv0tdd5t1URV7lnURP6kjFNlc+gfMwPIXOGDz0CnRRyOip8sN4jgoI78WtvT+HzBCVKf85andYfpKO2nVgw7OE3RFsCakvvi
# DATA bXagNs7fYgNu0129KYgb1FyO+eY3s6+bn+FKhLs/xIct1qUMzNrCExeqbZJgkNhi3uVKGHs+pEGro50Z0oE6JcPuYI+1rO6ovLTz
# DATA ooAD4t0wpp2LM5hrU7Lg24P/+OL/bppUFKOtclaZYkqqkipIMl+KMUb2HY9MYPJoS5IHIZr2lWF39Xm+6N3t9yGNR08LC6iHxka1
# DATA nyeKzE8GewUPsvknoyMTUTQxGbYpvaXivRFOMirgpC+TUvnpHRBh8JJalQZZQwnSx04ula+F2nOJ7K1vzt5cXZRchr0sNjwlZB6O
# DATA dD7fZZ4MDRKzkuSanlhzroXYBDCPx5ENZZuNFjx7pvnlQix6JiApj753Nx4jrwZkraVDwKrY9MYlP8DX2TRlE73ivQ34Il7Tj9Pe
# DATA IkUBcUiyKHkVuWza20Xzd3PeqparcxU9PnW9c3zQefoW9vaEXu3f/6EGVlKf8gSLBxPwzE+AD6K6taC8o7KQKX7q+VSgHTgtZP2l
# DATA F9EcpOJ9SF02Tb3vSsWW6gsCFHOS+LyiB/fGofeGfQfOEIq7hGfSapNXxfsBfY24IlP5X1lFvnQWb+8hctn8CQ20NMmgIBKdx8ac
# DATA HVDDL4ueU8YCg3Yg1S9Uppnkoaz4pNIXyN2opPDThAo9jgmhPPgBtEtxMjBl3dLQBBJONJSqJC+j37CEInHjTD+KRfIUPLLjeEot
# DATA RD0cSs/zbHQezQt1Hv9lEfPKpx68dSFIBlP9pTEOFZsrINtA2jCS6RCy3UtH8YzykxsH9y0AnfH0psv6ptojCAVVjOqixMpdk3cU
# DATA zaXoOAuxkJhOxxEuHC0i7jjwdDyRiQr1S/Mr6T6uf/B7k8clMJFiU7VNtyhujfnJVDpkyVr0xqkgNEUoOYoTGt1OEIquxyxjGxuF
# DATA X5quo+knquWTLciqzngndU04rUi99bGa3FHYeGI8xUIuzx3QUzB2QroX2KzFzM2bK7JsbJsr5opk1h1qYGqBVwsJy/gtpqJlvlJz
# DATA G3LDk0KpnMd6ehFcLtlsy7lcnMtlDUHBeVlefC/LRgfKM0VUyB0VWB0pRzZrwRvFcxxxZiUURmKCYqlGE3bBZA/yeRLO2KeNYHiW
# DATA tcrP4ydZBz9kVZKPvtx5jTrSYnvTR99zx+vacpbPOpcvF8KRdIdFnMTKkXRpv70paoe8bTnp6agolcfM72aL2XN5rAFzWM/xF06P
# DATA WokZBnfusU1uqgggyOFkaVatfjA9AQ55qerO6x5fWMA7RVbV696bdH9EnSmMIRghmSX8OiZh8Zgr3CQ9kdnDHBvtPF46Zv39WBFd
# DATA NZsKMNqQbDPwcaFdRoZXd/ogWuFF5WvLOzEDM9kBSdmx6M0pkVLsL8OSk825nDKP26Zc/iNjKf8FyMmz33ggUp7+7vTr0y9XCZeF
# DATA O/+UAS9xf8k7+zlde0z//fb0a+/sV2e/OP0KT+Dex7j9D4LApNu/Pf3d2X8HvNKjD1/QbX+UWx3H8jkw2byU/f6JOoBo+nokmifn
# DATA 3BNUPNkt76ULmbDKhnzm1sqD3IAxZvBgwh6BiUyjBpiwcoODnwxLC0PePL+FYvmGyIAJKsMhLPMmnDT6mwZYFork+uiVsAOOre5e
# DATA VTymoMtPxSdUFTRPfKSqJKrgBB6xKwVa8m6JYZiyvwboH+UoVxaMg1ruWoJXjre8C7v0SGwVw44ucbfZh4NNA4JMnyWG9lvxYBD3
# DATA sCEf25Zlx02kGeD61klEYdDPibj7V4iWO9XBzWZJvnU9La7lTolwgEs31j/BWK/xlhcf4l8SD80NDe9XPbrvNLhfeGy/saFdqmUu
# DATA GzLM5VNrN9cBucylEVPyMJ8wbCuVBCDY8WwuQ+EsQdcDTt0w7Ma88DdPdanRE0dHWGC5T9UglXk81WO1zI3ptozMZgQexVQhsfwl
# DATA hL8Uin/JrohLZKNhAmLaQPEfUVePM2xYA1FoRx173va6gpVUNamcMxZkQYhjyRIpCAV5iAzAymdankVJma06KoHFmHvZQ8tMwI2I
# DATA cpkMto1mg2NgOgamY2BeCwNz5wFmp5nMBezhmzPtL2PZX5Fh7+CYDo7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgO
# DATA jungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgOjvnMwDGDZi1i5tYl4ZidqPMcwTFzK887kTEt1JvfyCiLtTxVrFXI8Jr8Ljme
# DATA R5bV281qa02GA7vZDIb1+rhcr3t+eyioMws8VqSRZeCx2gr0rWrFtYBUW4lrtbkprt1us90IV+IaBBTXdvOq4tqx4tpqb42rgtmt
# DATA jWu92+Zf83Gt+VUvoPp7NXGtta+kDrR67Wbor8S1Xr3KOlBvXUkd6LfCfnO1vtY7V1kHGs0rqQOtZrvb6q7EtdF+8jpgBUeh1Zut
# DATA YbNWPfabP2gX8LjUofYal4PYUV+qIXbSLVsQu3qTuo32DhC7/qCRh9jVo3q/mkHsGq1mo9UwELteuxd1exnErtZptFvBtUPssIeq
# DATA LKsbenStW/w6i1bXZpszu/9iXLqi07WWLbU2xenKIfM5ld18qc1tvlQ9J8wCXV2VUb5mPc3AREFNuTqNFTocfGpYcJL/1Ph3w4WL
# DATA J1SnvLaQ4aQy1PN0OlVr1lH2LkeMkxUDtYi7tgiMa6/oL9gIm7NKYIttulpjHF/O8eUcX87x5RxfzvHlHF/O8eUcX87x5RxfzvHl
# DATA HF/O8OVYvVGh5NjnSYn+nnzlw3v09Zb+VUBzbGx++srb6vhf35yExGE9Jpkxk60XxaM9Dp3JaqKfmVY+pf9N7s5xmwSrflAANvWN
# DATA 4TA63D5NuD0+wbMm8FvFUDgY69GURwSDO3M6iO6g/eaD9u6A/Qt8wP6i6ofPzMH7zLG1XQ2RRd74NOuERiiyLCCwPKTv27QQn+45
# DATA /efsxOp56juZo/I6tBELKgRXLIxY1HE4RxXxrgL0sBgC5Sq1oZQDM9JCHy7gjeEdDN7RAlCwbsRssNBS/YbuAU3WMU5779DVKUTu
# DATA tfqhyEQxokGpK1C9nWoBZzlRzlVdiTcg+/lMOc6hd6VC4GnUuejBTKYVSmW6qHq4VUmp0OTgvbbhF6y6fW9KI91QnVaXza9afPuD
# DATA EHKLRqY/iU7CBAfqlaDoSTiSo/mhqqDeCAlhTgI70OMwEWEKiXz+PPQ8ZJHUHy7mSJI5BF3UKF+No85lQ22YSEkwxYY7CGzC8PCl
# DATA H4VGSj1MWaVBCWuFjKfh0+rxfEv03gX15gKRQy9iImYJaeiKBAHMlAo/TBTAYDpKFY/R0HQ4mOS+d4JeiOOL0/ZbIvmhvGZNJr5E
# DATA J9btUJyN7Gzkoo1cqFVOlsrJUl3GOt5ojV+bXNX3Y24DbCSESuhJK9hQjt23tKtuWBPxJuDA4txhCA6sxyRCzkGlcjseWD9meidz
# DATA ISPc1qvnIYJrVTFkd6AEi9cJyF7jYOJL7BLCy8+JsH7eRNhcyCLcWB9hiaOKsl+McnVznNk1ZlddVK09fvEt8Uztn5vNeQqz/p7F
# DATA OVgb58Zlo6wdZnTD++t9bufEOAvARNq6ZOX12mhbsVbVR0e6kYvzRiDyG4t41LdGNPQWzy8X+X0ZhmV0D2d89IYXsPVcyoCTuffi
# DATA UyJKHUqSP6SHIvC47nqD6IRd2uw4nhuPKnSw1gjJHyUsVGfG/0l0rJlXRgLsR6pf110hgGshsOjYP8sGecX7r2Qp9HneQz2j1c2S
# DATA 2d/HziBRXdOMTHFlS0fKjYVSJG9m0wNTOppmCAcunm+asr3ARrg9ujoj3BnhK47qFWvL2eHODt9mVj87srFqsNPNgH1gaAu2Cjxw
# DATA OzRWmVZ4nA11SqK0lKmY8lBjBE6h14m9VRh1EPhMJDsxvConItrcQIAo6SIWzIwcBtmkuXppenL2Um7YkMDvolLoWQSNzn3HT96F
# DATA nzxhHyqeEG/q5jvFnSxTCHzaQk7WbkXL+QeK7bNPUM5y44IYyY83IyR1vgpE8m7Ocw+XNlUZQGmTCMVUAKYm0RHlmPHPsh9WkFj0
# DATA nwHmzkp9lmpkyjfSbZN5TBNmWYHguXLFezNMkiVEWaeTvHs8CZnZyFbrPFkqLzGLsmIPZCIRg898OtF+cjV5sBtptvqjm0i2umT2
# DATA QMoovyX5Jn+1iiJd4M2+3DBDME7NTOSJWKFZVb5gMb+9uZh1o1DFbJz+2ZKM7LXgHkMX9HvoYmHkhMJkTchi16scqYWsFy0AUYrm
# DATA pRcJPB1NT0ZLkYROWNkYnSvGIrPUQ2XOG/jQQQ5Nr/hERbg9aTdWiLle5oLl+NEWmHHWX+kWK+gRJZGcRGCx0pAz6SsxcC5JTQLL
# DATA 2mk/DmkWOGYDdRDNlzSeLpDHsXJehbolK9yYmczzoguNrhkfLTVLODT4PsCMlH1u7AHDAmEswLUnbpvbEnpj5XrpPvjezn0wVdg5
# DATA 3SJ03cibMHs7vb9c6X8120aKFVaNCE2zkTGMxnE6Y+1r7z3uMUP2EozC5Aiy0lBmnKSaU38yTaR/lbYinesgBCIZboEraZfrU/Xs
# DATA d6s/2LlbVWMX2VeQ10dSQzVQ9UNNsDZNUta90V1OtbEodii8LXw6DuI4KErFt46PJnD1yERUW5hwrLA0OIzOZJawXj31ulLMHI+r
# DATA aHs7JOy56FrfulDXqmXdYZj0k/AEDYR3J4zigbVQrZxr+g5lPUQhtoVS5kD2Xuwd257BjIYLS5s8vcW84rHLz6xlq+0BvSScIc/5
# DATA SKjeT6E9ZE9WrltTeKkSvVmA9xN5aF98n2KGwOxFNNrHvTSPwPzq7IvTL0//ePr47Ff0+efgWQJb+Uf683NwLM++0BfXYTG/Pf0D
# DATA /f+r06/P/pZxl2d/zVDMPwoSk4P+HV35FfMzv2Zypnf2y7O/AUDz7JdMx6SwT/9w9ncUxC/p72/onRQCbvo5/fB7+pnu+Wd6yePT
# DATA b85+7TCZz4WjFNvS0F2pblHVPA46PRBfFA9hXZoelPj7ETa7w4vaA7JOgVqOQ/ZchWaKYHyuoQcvXG9Y8d5+MBvBfKHOFIWFWCuD
# DATA JlMH3srPfHNE45e0RMTPETRtH6ruM26aoLlSKNfH0ORKae7C1kJeU1cewBXiJlXteGpuv8dfPYh2LUYQCbtKgGacSlTgPZSdjRHO
# DATA /IbgBy2juaNn7lJ210DO5FVSXi2Px5jqIjRTAVT3NI/4iFoP9ZiP9XvvR2G6UMu3lGMLQKGYroCSo77S+J5T5gx583gUKZd1wv5y
# DATA MpD6i9EqTnO3KrnZ0im2tadF1NwtHQ6p6eyC67ALNGvzMubAS7GcemOmwNVbAjsZAheyA27ODJB6WcgFG7f5rLWp6+BwFpLPiYab
# DATA mtmFJjJF+KZWKM4y5xhOjJHicdoHaTi3eOnZKP9lAD79NmSG+HI0vjK9H8178HvviuPMRnzLYqDIpdnwPxY7oY99eVCNgkINxdeT
# DATA EPlkTc4e4IVvitu0X1Z+fLTzNOV9ZB7v4RJbRDsVaVRCcsUfpWidvFGC3VahWUZz6E2H3nTozWtBb+401uw0BbqI0XyTU4DLzACu
# DATA agLg0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw69+cyg
# DATA N2uNer8ZXBa92Ry0Bu3nCL1ZWHzeCb5Jocc0LHo9kRnrcF72lkI37GQZG9RFh4p/CZp5fmGnP4jaq7kMJmBQG/pB4/Ny22v4XuB7
# DATA frXDf2qNcrvukX1c7tTKjXKrU/aDphd0yq3A81v0pZYvjGa73ehE8o58nIN6kMWZ3pfFuRlkURayqFUxGrVmtIqybHU8v9Eattuj
# DATA sl+l6LU+71Bkm7VyQD8022Xfb5db5Uaj7Nc7hdriR73ILzAPu81wEAbrmIf1dUmpS+x7KsYtC8JYt5KSr+P9dq/XXUNk9NteLWh/
# DATA 3m6W65SSWserUpranh9UPy9TWdTqlELfK6AVw6hVb66NW6PdyuJGAVvZ3LFqRjVPi/TrvXrzEqRGbnqa1Cit2CI1Ulx6nV1Ijbkr
# DATA IDUGUTvqW6TGsNlv9TNSY6sf9EOL1Og3eu3atZMasbe9vM2koQHX8nGJbWwe0paMDSVEKgd+YUZcb3/Xw79kanhsbmRB6PHWWmKU
# DATA X9mc3NHrH1jxWzuX4BAhKGz7/Ku4m+cg2jQ9tAzwnCtUlfvFwIri/sqgkIU8aVCe0L81+Te3WlVvGGxkq/HdtYRHMRYpzTLny5ZL
# DATA rQWs9QjHjajGcyuDtifX1wLJlMAuvp3DKRQNz2ILkyHHgXQcSMeBdBxIx4F0HEjHgXQcSMeBdBxIx4F0HEjHgRyEaNy3/bLwFGXT
# DATA MeCPZM1o5OM9fd79JFL+TMY97ilcJC7gCQkKVfUdbPTb8xnJ2BsL+zEXiJqrWqHIlfODERFZiCer4/Ry1N6bxVEv0qcRcUYO/sMu
# DATA yiPPgcxO3rjT4e50+M6nw4tHtNxBcXdQfLvu9jNzgPxe/ECaUInGp8kSS/6xHLK0wTfmyKMlmoomM5JDnXj2/uqpZxwF5Z5XnZ0e
# DATA IBQ5mZmGo+iC8tlG1VJcj9zE6ebpGK5R+5y3U87eRTmbd5RwVcSHzfehv8RtP6a/WzSzaVCcC/7wQ/n4POhlmzy4oEjkG5tFIlVu
# DATA ikDkGzjFOcCxbgxKmR4kNst4ZLlTVcF5cJzOB5eVpjxLCHiO4oGcYJ7OmQKR8tAEFxSC8QYR1aMRDCKasEzl4DGnRBNRnkQ787JZ
# DATA 8uaOWfK21gSlMVlnyBvhCLoCrNXL0aXGxBfMmWtZwmFZUW8A7zI9jZziBRKe14E5R0Mz/lATJOsvlpP5CGxyFRmj28EF8+XHm/NF
# DATA WpSqKYs+WyZZHZmECc1JvQnNaT30MwwGhXQrFiQgM5DBf2DRcJWKJkIogyBByhwR+jxDf3+81MbNU6wj/3nHOvLhdMEaFj9dHGX5
# DATA odWmZ1p9ejoeYNMIMA3UCcwwvUKDYJqRwhj1ydSgwaxHGTcaThc48VbxPsaEgLUVWClB7LqjUfgzI9TxhOqzWVd4wfz5cIv2rO5U
# DATA JYdofu3N9CXJoQ+T6THqAKWZZjdHkUHH8iY5qjThogcVjrsTbzFBcnUPA4FgBqICyzSC8j6konlx+Sm2m492bDdcqZVyi4WsZUWG
# DATA 8XQB9fEFlCpGYjwkfEYW/n5Qsfp93bNAaTmWrpTNMluIN5TqQv11MT9uVsr2ZVFoyMxsNwl3k/CdJ+Fuxv2Cz7g3Tqafack23sdi
# DATA drQIlZV3tdx5jRp0sYT1/ksk12yra8tWSmtzqFwIR/ytKH+2si9SKkxvip1D8rLlpKdjok4a3/nhyrZKPclfVZezHuMvnJrc+D7K
# DATA kb0An2DWCyuO9al60gRe+xeyh/joNA83z6hu3fMk57SjsK1ntlRJ9c0ZDmYD1RZD7T/+4e+1GcGvHAYiZScWpDePRiOeuijQhCh6
# DATA fR/2Z+odiZUVzpkW0YcKG81YhotxVxdX6CXD5Xw4VtYsG6w8NziK5Wex/FiMDNNmiJpZml8e73mESJeSRi5RbiVRJjhn1AD1CrRg
# DATA hjJ0xUmYrGjq5guUoUbGcGRi1Usoq2UF46w2Z7XtbLWt1De3duLWTi5hsW00Dq9TfJcBTQOlo89i7shrXojPafA+fUH4bYYAzvl5
# DATA 9lrLytKJ2IpsW/Zz13JrGrLUT5ffof6Xz37zFW+vNz4PdK8fNd2ZuWBWGOSASBEZ7+dB9zYyvlrxN6+/qA0FdmTl0i6xNQ+b6GZX
# DATA THw7VxldtfGCfn9f6//Op/Ncldj77nnRNoGYaGdXzsnmqhXv2tZoK/PVLJjJrlRe5ZIqH/EWD9MUUgsRhRp25zU5E6zirLYn2061
# DATA 7JL0P7GgqmY0disj9pYE8YTwJ7GtGKWVdQG2KvWPUrO/BI3PGLfvizPVKDUzcvhkGI+irJ+IoVY7x16dhCVvzUoHteYoE29meWC1
# DATA wgkTVzauyNY3MnULVUDvtPL6CtVnegOtHYwu1ep7KFWLMd2P7cFZOKwn3Qsn0A6eUQJinFMMkxkv9LLnGChyuCtPhpEY8FnHhZRB
# DATA aJr7NV7YIqOj4imYHVJohKbTxYy6HqUfnBeXvsX5/rJYzxaEi+foPIewOVz/wAyur85+IbwrkLO+Pf1nheYCnAssri9XCVz/RLc9
# DATA BqBL0Fqn/2qFQ58YsPUHukdDtr45+/XpvxlK1+mXdONjftfvzv47E7pw0sE7/e3pV6f/SpUmHDng1nNh/7Nxb23dACowmQLvOkY/
# DATA wfXN2DFMak0hT05dEqv3Uc84EdXvE9YNl6ULLbtdUtzQIzT2YdhFPyWzdVHD5joDsfNuhBnCNtjWJ3SXiZBDbeVM/6xnuGnaVqFU
# DATA ro+1JbRvw3/iLdnWW607f5pScesb8xXsKhFboYCtNFxBLRBKYhxe65ziunK01ochGZ34mWLdqJaq1SqPGpQB1EVVvA9pADFWDxMs
# DATA eNI1DGdYC9Y7/+dh9xCRFBx1aiAUKK7oAQ0EOFtQZGidW902myn5xvO04FnnJsBxs9zwftXDu2ZmXXxUfzmceTc4ol/1gL7TeL7z
# DATA cH4jo7nUxlzSbR/ds9SGroORlUs4I35SxWy3k0mT7jBVi2Z9LJp1YZmH2ElcooTGQPpQo4kpCaMYLKlJX792EMYj+Ct7IVhFzBbK
# DATA JwujbWgyekwDnF5gjifpDEmCi5RayK60rCxk1gxI5X0Uf6Y08Vb0IdU5uFfoIp8p59Pm7N+YYIWP57ALJkTNQnHATvuMzBKzIDVn
# DATA xSlF95ZkvD2Apyzuh+okeySGYZRiH2KcDrGOGcKr0RPuCtIVD7ABsTeMxqHHO9+ZwjXjscihtBxKy6G0rhGlde4YtNNUZ0fz+eZm
# DATA AZeZBFzBHMChsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6Gz
# DATA HDrrmUFnBfV6tXFpdFZ90Bq0niN0Vm7VeSdwFmcsx6XDGSdopqqfk6No+u18htc6nc05Xq116qsgp07ASCoVlAWXalXbnU53HVyq
# DATA JoH04oQlqNTLmhZbqsbx5ANz7TxNqt+ptZrrnm80dnq+0+00u+ueb9d3eb4ddVuhX8yEcVCveUHQLFPFbnS4egfjmt8o+4Hv8bWy
# DATA XCv7fq3s11vlVsvz274dNG8YLeC52v12v7MuBxkXVqj5rY5Xr/lU4fFqrzrsVAvBmbxbCa5zCQQWNyGNwJLWaCGwas1mtxVcBoFV
# DATA jTpRaCGwAgqolSGwgn61X88QWEG76Tc714/AoplQmX7fadIeBDRW5v1WuZFGRjwdoscH5Az3SdtwyvjUCdYBJNq1si4QbzF6WHCZ
# DATA WGPAyt1hwew3pnhbmeLZA3rULs4D1835tJewzV5CWR2En3DNYlszn4j8QoDMET174qMMuewJMwyuWbErYrjWenx0Rc17GDZBu4zz
# DATA WEUHfmNr+sXfz8mn/IuaSA77FXNbTzY/b8bpc16zYQq3GetlKvhOOK5tlXfztL5QmdfVycXo3MklR8Fxvhzny3G+HOfLcb4c58tx
# DATA vhzny3G+HOfLcb4c5+sl43yhLqgT8lH/0KZ+zbFkyhmB1N2Wuj5dJL0IFYRr1WE8YCNTNcw7jSoMnvkQsIK3k2SKOL6lLC80LzJ5
# DATA qI9OjqRPNq+9XTCmrTkBm7AlTC5KQv/CtkYuh31hjplA6Dt1FZ++wnaNmOfeO9nRf7Kjl+mavmD/8BHb6A+z2GCr5SCeUHYoqhnL
# DATA iCrdh2Mr+DfR+VBzhUu1hHOM41DOUHGp461d7FGm+SW/yIqfEtSlrgYnoT6YGvvUO8GZRWV90m8cQarWnPs4tVPWP9Ivr2+zO7gM
# DATA qXyydN3OUrb/MBcZEaMycdAijepNOA2IeIjVf/jIGPOfvmICryBu9FZz4VXqq0Bho2vU2rNjkLfkRp0bfPaomF6VXFPZtrYXTue6
# DATA wtstGJrM4fUUENvLkmd7YkP35smIpnx/9VfyFZsB6ev+X/yFfKdHKU8/feVtRjy8sv9wg+WtjG7qCtP5PbbY96RQncS9U1O4lJqC
# DATA U1F4sVUULqpu/1TVFYwDVlIkYn2Wkvs8RHW784GW4eaU8kHWBaQt480JeUuf3c+UBySWeGjbg/e43fI2LywKbXwqlx1iLFhtL3vq
# DATA FmKqdQj5aOxGgXtDYlJSCNSqt4vbP3NiE8/B4Wr+7xWTE/KiGFfNTShqjaylJlxUJeuTJFamWzxhViPZbjBmjEqW0QFh5bIUFvAJ
# DATA hMzGC9FwWLKfumQE9KUyqsrDFQWjZCqK9pamBzQOQrbop4M5w5WSiN3oTOBSwC029D1eGGS98Un0gH28SlnjXI7Ri3FO3oTgjDtn
# DATA 3O1k3BWUcpxmltPMuoBVt9F0vC4trXdFsIkqtprLKycCV/OM7HPTio03IXKvPAs6c3XSX9M7MbTiuL4NquniKcNldpblBNYpI0cj
# DATA 9mgzAAFrxTy6/QVcTIfo0+TTgbqgLGr5VpI/7BZXt/3ELwWl2mc0KOoYbZCUV041ete7/ImrbB5BbG4xfWv20AoBOGBkw8nU460k
# DATA W8DDdTG8wT0s3LkCCt4oJm98WFnVeX515DHlEXkpZSOtkzhbGIGzmbSakpIw+8/hcXhPulilZgbCinaDopmofGC9t5NJXgtNVLNC
# DATA QFpsl5zSx6IBE6JngkgaLZUj1DR3KFyJABc9fYLTXTx0suaU5f6reKa4MCKSjbzozReKwjSKx7jIG40gWAWROKZdQLsr1VEpVIRs
# DATA KmKbydnUQkor7zrF3FKv8BvXoZrzmZpzvuz8i2GhZsOMM1GdibqTiWrbIs5AdQbqVsPzaYu9fpBrJBMMdPN4nEGZ7skyKQugliwK
# DATA oKTOe1vLIEJgEcd3OLvodzSV/pTHauhyslpoeETxwpazydLoQe6o4MrRNbEREhTVAgg6ikFAjZXafcT6lug81njr1InjNZaq7FFA
# DATA BeNPig6kLBn9Y2ZcmSssPQHkfMThqNjJnhvTLW1mFZmNDwz9kc95u9K6w3SJ9lMrJiN2DmB0RMco98XbLEy0SO1L3nyXpWMrGEfz
# DATA dUvIURofcdrf4k9bbNc8G1x2EtgGi6KZbzIbc2WM3dXSWC8BYNe5cUEA+8NHmwnskrFCYMckLtKMdOW0X2oS+8fYMkopTxapbPfi
# DATA Gjhh7VQlpIs5EMicegU6xiaMEBsovO6CDF2lmBr3Kt5bMQusLlho1xvHKc8eZa8LtisxRZQ3gcg1bq28MiwkBiCI6HWJ4rM9Mdq+
# DATA UIMumMH/8bd/2JzDudooGc2Srkkkwr/wq8a9eG6Q9/xLRl9i7VsyqkVLdTrTp+7nVNsS1vHF4dV5LPb53QEfCqe5wbgbHy3AfVSu
# DATA 35Lu7gQVJfTHkIx9lvCN+/ybTNivIkcvWVfH6W519YNwLFUBUtZZ1kltwRQHCrayz1dUbaFTPYrmQGLJ7ibztMcYD/ReDPpYAi0r
# DATA tK4JlAHRIMj6o+hQ70lFoTYomAby9Kvff7lQ5RPWGceeUvH5IlpEOv/ewwwOkzaaQGdKzCdhzM4cvqCOm0cAQL8lDZLXJKTipFlF
# DATA 5YCR9QMcLeD8pAycwIXEAc3lKWB6I1AUaahEoV1J1TNd+wUz8t0tdU8NEpKHxRVKb56ExzRunlAadGZ+pI4SDJVAdijVMiEbJuqn
# DATA yiigXm4yZ3AcwoJdIvMTasgT0zOoXnVMvUbKc8kYEo/WsmoGl5vHSs49ovmvVuGG7fdU8/XjXfP1YybwWctVON+YtW61HJZER9gP
# DATA LgdEKCGpGjIw2mTq9UbyPGVfRWYZRoMB57DdD4TdlMWraYbG7h25R1Vn9KZi9cXobH8qu1kLGZo3EmTPom0kmCuSPWTX6t2FemLH
# DATA zha16486ot5wCv2sEP5SKkldEC/FwpuN0aOSiGyC3j+efnv216dfnf7b6TdnvwH37uznQOLRf789/e3ZrwWN97vTL8++OH2Mv6ff
# DATA nD4++80qUc8Oh1l5P2caH5799uxXeOr0a7rIvD1B79HfP3p0y1dnf0vP/ensF8DpIQbdJDopG/Te12e/pL+/wc9M3PujQ+s9D94a
# DATA qWk2b16mnPdjtNKJbAsGseFHxjcjyvcwx8hi6EPphy0FWd/A7/f1dpIk6sUzZXOlC/RH3NrHUxbr30rSe1PiZTUgB9OzvTTInZvm
# DATA 6K2WyfWh9KTqZCuJH0lVEsmT4s3oiaw1x+jkWmjZvKN6pg5dUFbIhBFvG0eThePp7VBmV47UE7Oe+3LueuBlFr9ZlwwI3buJPc/d
# DATA 2MdZt0TVdXqioD6acM46a4L+5UMHKLR4PMYZHcCEqLANjPhC9W8LBrjYqJ4WYu/8RDjGnhvnn3Cc10i9Sw3vL8kCzI0M7dcwsu80
# DATA sF9kXL+ZYV2qZDEHLLTe02w610HSKyZVL4qISzVkucnCiJjaQyLivzImlgSKJYuzssYqShbH0Xw642eilA+0T8lcmg+n/XQXTN5H
# DATA yENZxirGiLIXHgLeuEvJH8fYYDIlqwx7tmSgz6oLvTNMFwnAYCELjFImsz+/pN32SYT2wylacsmIDo6QAOFYYVKdrgxpOBLcVw/O
# DATA as0zczQ8R8NzNLxrpOHtMnrsNFfZ1di9Ubv9Mmb7VVjtjornqHiOiueoeI6K56h4jornqHiOiueoeI6K56h4jornqHiOiueoeI6K
# DATA 56h4jornqHiOiueoeI6K56h4jornqHiOiueoeM8MFa/RDLq11mWpeINBJ+o/R1S84srzTmC8HPWt1rGocbVqzVDf/FYrz40b9Nod
# DATA lTcUwZhGVhNELQuiXq9mZRMIbU8OTwWdXHitetCr9VYKKmj4XhAEw6BVPfbr9c/LTa/jl/1aw+sE9KdabuNLuROsKblVNF8joNAa
# DATA 1WG9+Xmr5bX8cp3qgV8/hzpnAlvBxAWttRnQtsh9FHmrctYaWQbUcu/9Tr0XNGvVlSjXmlXPb/iflymtdaot5ZY/btQp7p+Xg46+
# DATA cukE+MElQHfcKjToThqYBbpr1Wu1en0H0F1/0MyD7sJ+p1fPQHetZqPTbBjQXb/Vq3Yt0F3Lr/n11g2A7tCkytvtDY+HF+vWIh/u
# DATA +xH1AnFYkoALi3krqLgaL5hly2X5oJXdsuKk0jm04ogs+PvtsNZ54C80qHrse6uy4aSeUUtga5Nu3KqrkTRmeR4hp8IWdN36rQJF
# DATA ot0qZm1tzpiBT69+VbfR4HaoBddliji0m0O7ObSbQ7s5tJtDuzm0m0O7ObSbQ7s5tJtDu71kaDcb5ibJ5gNbtwWk1scpt1f2vyff
# DATA eMmRsVwKeTadhyO5Hy3q1ffD+bDCM8k9vrj/KuUAjqPSe5QTbQaNmcWMb9/LveOWfKMfU+5F5tN3sB1vz7dD+UQOk1mBFN9ZCIaf
# DATA XTlypgliMgU0RzrcIWp3iHrdIerCMR93nNodp77oceotwrfXdcxaWgHbwdBrl1VWc8z6KQp53AR1oa+OZ6uaga/e3tG+krTVzW7C
# DATA DoxMAF49lfVN6nvGLMizGMYxC9A1FLaBff+y6IQtFrwWVfE3C9/KeAopZjOsoRhwqFry/5zo6udNfM0FE2G/uS7CbSvCwe7x5UEV
# DATA lDaOB0eTrpwTSfVQpturvuc4ECsx9K0Ytu0I5qO3kffwpmpRkRENen5xD2+ylcfDGAO8MDnRB5LfHUBlE30IH8NPeaBD20vJLJmV
# DATA 2KdJrXQEr/9o6UFJE5UsBi9PjCLx1gudS2odnxunZqhC7FMQFCDMnKEOsDeF0aNC0sfBmT/BNTlK51h35ykVSzCN2SK2RABwGpwV
# DATA GHkZtY+TZJ6s3RzaYgAw2dD7pdNxpDui92j2cowZ0pABGNy+e9gdrBKEaGd9zfmAhhfnYLGDxDpLdrsl6+zWF9xuvSgU9qnLA/GC
# DATA ubUQvGr0jXKSgEz9SVl0W/EPunyMFKbIVobqU1cVek4UOK4Dm7qigHTV5NQ1alLr4am7KSEW6h+y2qYpsIj0GwnSqoZ1Vm3PFKR5
# DATA T4+eCC1SgVNpfirbYhHmWf1lTtIl9LBRYjFW9hkqGH1II2UoITCpSXkDRaGT3+EbjFFSlODmOH/EYq8S5YiyWMf4XTNRi3kOSFEV
# DATA PaN5nJRYmZ1jo1XZcxaaVry38QFskCIosgJwBGNLtD/Ewtz2WN8DdEXFmrcpRX0d8be1xFWfZreIDSWBc6/EU76St8RmWVF1Qo8x
# DATA nx5FULGqeJZRPWVl0bHHoAJFfdkUXf3C1Ri/RAI2dp/kLE1naa6zNHPjlPOYOo/peQbq0xemlBikSlkxmU7HrFLHDSKTpxyNpKms
# DATA FUmsqHpeEmdFSQYj6M6hGWF9mqlg7FnxZPVOtSteRrwYBewdthKUuqO0SbXcyGGi55sxdhMu4HCEDQwikO2gYLtAwcTisk2rTXca
# DATA PzfTXfSXzfdrlU7OVfV5891axjNvfjz7GLEs/y7IcfEP/OZmlIsuDEG5/HASUWcyY9diGUcWtWWI9Q2/4R3ZKxlBvUoXlBvxk0gR
# DATA yGgKgq1yo2WJ7Hbs/e1SvRjg6xzjJULGHpIUax5yqiPlHgLG1kmYDkVLVVvodGk0Sq+Cg3Mj+ffxyZTzr0/j1Cyfe7VqPvfqbSv3
# DATA 7vFCDZLNfa3KJCiWAug8ZzlKkcaUu8QvPIqAL8JmXU8dwhWh0ivIrVwbvHiGNTZnmNWgJc++T30qxe6dhKeyM5nAZPkWFGpdrdWw
# DATA 8m0OU4qXydhwiieLOYYciJaO8hMrHjEY1kM1j2ZXioJnJmHH2NE4egbyrnmBvHsTVSARWYlsfTCXfYVqVwuqhewr8VSaTdQjKYqU
# DATA 5qmilApin7RG7EfvJ+EJtvLqpQHWm82WBp4kz+w+/IJZ9v7m/MpGA4Xwm94PtXWtM+kd5lQINwLoPqEXHpPNYcx0snDvU8MbKbRT
# DATA n1WHx9M+k/y8IdaBvY9EKJiZVrhilk/MqkxKAz3lOmvyokVfRbbZg9mFa1qwOeOygVEyzjgG8gaazsN7uKq8LhPPb1MN6+u8Cr1a
# DATA k/cMUUXFtkB2IdB0STlixHZjjDzXtal3tIgV34u5scp7w2Yjbzl/VhFeL4pDIsN4DeI5JGZtjtf/e/r47Ben35x+BcbWY+/096e/
# DATA O318+i+nXzF666tVYNf/pJ9+e/otGFtn/w23eILkOv3T6R/op6/Pfn726xLCoTAprG/ot3/zzn6Fn8p0x2P6/Rf8psen39Cbvzr7
# DATA gvFgQHYpAtgv6Ou/UYD0k2N2PQ8ulQzqhy5zbPOApA9JY/hAqUlqXGCy6M1Z/V46FMqwaC7wxWNM/+KxuCCl3cKFOsDpc3AAoFDC
# DATA T4HDyBtRebtnT2nkT8PRVozX21gZ74dLE1PH8bJ9LaqDuGmQ15pSuT6Sl6qF2ZLRPVUtRzHFM1kW75faqG9+N1dJrxLmBZehiolo
# DATA 4f//7L1rkxvHme85r/UpynY4utsEQBTuINXUoajrjC48JGXtrKRlFIBCo0QABaGAbrZlRUjWzJmZGMfxxu5EbMTE2Z3YOC/2zb7g
# DATA 2NaxLFvyi/0C6K8wn2Sf//NkZmXh1ugrm2TKJgkUqrLynk8+mfn/yc78UMfLAb02K7pzZ3rdD1PQQcqCGAOSqrssQ+XgkvMS9DbY
# DATA CyQywgxVMKeI4fk5xNeC91bU0bNj6t1kei3OKZXSBbLX8ZVxtT2z2MqeFtrr+FQ4tJczB87fHNC0r9NZAS/EastlWQAXYQBsNP6f
# DATA cPi/nNFfKuZCLljQryvWqC6CA7aQfEBNsTaUMOd9fcpyXAOhesVJmE/n2xO1NYK3QLBISBSMzZt0UJxyWXBCcSrXwUZksAfs64U/
# DATA CBtwErjewnHQzylLjga0qDNF8YUdLkYYa2OqIbyG3EkxTxxhbQqYHSMwDyhQcXnAOUVtHK6ZaJinLGYQu0fWxSQahtpRxctnCB3L
# DATA 0DBbcmKz0IvFDjEgKEcJc5QwRwm7OErYhkPORnOgTU3ny50GnGYWcB6TAEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcK
# DATA c6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpLArQwqrtMod/vlUpLB6t9ptPUOksIWl541QYXa++FWv7Dd61Vpz
# DATA jjZVo96xES6jTZUbkkNcRlIGFVakFFKW72eUeubLruTbhVfL5L95Zyb0atO/wNCbtTTwSjMTuKQqDdwv12wIWCbwZrfRanXnA69V
# DATA m+ceegb0VhEWm0DK/FoKeqs2MgGE1SBolBeaBT3u+X5jv1LtlxqeXz+GQLa6TtRPASDjxqYBZNJuMwCyatCsbQAgy1wBgKzaaXeL
# DATA KYCs1q6GjaIBkLW77VIntABk1Uq72bxwAJluoGvhUwW/qilkmfvN6KgXCKqb0MayQWjeWNqP65xacGRaj7awKLPkmU2XBQo1ZYGU
# DATA bMdDqbBkTdhngyjz5oxHQSwDPMfzF+NN8qtkJ8CkWuKRLBmPpGTK/DLLkoW+6sILSjf1XIt6bz+1S+ai32B7bhkXrdlsZmloWGVe
# DATA TSnLlFturizWWDvZG+d8D8Z96DBkDkPmMGQOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D9oJhyFAXKJROP8yFvEzU2S3m2OnOn0ZkdofJ
# DATA 7kef5OBQ3Q932YLNoaO9i592USVvmgrNp8tgHY23dz6Putvy0M7nOmhqoTBBgmE7LAzJQt3Jq1fdtIO/yarO+uDGtkRv5ya6go+3
# DATA HqTH2DqCE/vCmuNgH6F+v5Qijn2seS/ST09RUlnJgybG423VW0GfWNJPCRh2ru2O1O795Gcw7G5S+hD4y/Tbzuf89O7oJp/JoDjR
# DATA jz/iaxSPpanJJNhk/U2T4Tel1mFCz40+rWGU528ofWfKe4WE0yd/jPKz9wCHpLLnL8cUfSZ4UH5EsWSf2PI3v1j9Oia9tcOov71N
# DATA Sc0jzTvX2bQF5E1lCcWEkmzqBTUkTn2B3bg7n6cVxroscbfvo4yzuXhpDVKxRK5KDqmxYOfzNMNQdCjOiLIxelmR81jSDemMrl3T
# DATA NxdGUzJNPlcxvyF34pQd3ZfjiNDE+kOcuvuPL/9FnWkENi+65u9QF0ORWAg+7++sCRvHI+2w7+G4JC9/LIb+RVoXvlB1hCeTuk0u
# DATA VmX1wM1M7b8p9WwXM1hd9awbcqVqMduixtOhSAkLoY+rA7cyuvDKOgM3bfPqqTHOkB73FJev3V1YNT/Ngbl+Zl2TuAeV1bQ9qEQh
# DATA KjpJZg64JFp8BiXq03zI9Km6BprHZKzYyUSagj2IhjRdXBYoVtLooXAukxwzxulMnFJnwulLPP/6EiclyVwF3QleWcn469fjZN7F
# DATA IXgQOSC+qg9OB3t41SQexGOama1lylxF0Ypn5wj3RZBmFjU2zhs1s0zE5JSsGS+zRCRVmlfYbvlFLQ0smE0jJ0YvU7dAwFPqSSry
# DATA YQu9PyKrLCeuJ9GyR+SN5S2refEIs0jA9YT10JuOJyz1Fan3jmjkH4p+QqykPoyI/Rqhj+OUR5+jI/qZhuNMKGdCbWhCzfWvTrTL
# DATA iXZZw+9K4+sqiHm9Oo3A1MrKVhkprzdFF8puShh5RmGMhnbQizMjlCAE9ABW8G5DxAZFx5o6gcyFFXwsfETNMehHXSjeQHQbzgeR
# DATA kBqGYUdjxk7KTzERVcAHJacNafXcEiUtB0/ZBJ4yiKXoWO9efV4HRBmzG00k8OXz6rux20e42Xf40+o7tbmj+EL8+VlAp9i5d0KV
# DATA /AYMx9U6+WlZZFgW7NXT4vg8K0pHNoxf43i610sbw6cMe2cJD41Lmg7JeGQtqnTDNNrzfhyxtlWbzUNPn6CH1ThlsbkRy/fC2KQ4
# DATA 7IWT86AMnCH/qifLv9fC5JHHznYLLQBtXAV3MullyThxhSfMM7RNh4Og/4jySssHcni4bdoHpptRjV445DJg8TacgvA607EW16VB
# DATA 6nyYFmkzPCmcobQ+39JWLfn2Ko3xsu+PmTrTyNQ+ZVtRnQvDlUKGWD0agmUhecnSdLKYkCh6V5hMCt7fMBAjbPeG0WfT0CgoUiWl
# DATA CR1YCZMeph29gGsi8nWiKu455GbaTZ00L4+pg7rXk5z8kOoOqyBqqWaDITWZRGnkKsQWqkKNGiQ8WbjtR5CCnDNlVe4FLLuokH/9
# DATA UE0yOduVhpwR9e5mh+Gn1YJrJ2vBrwZ9tiPUVCG0WTQwDjhDkukIEzBKYDBuHaq5QVt0FmWnc8HjlRrkLsuRjxXbjXKtG4YQUcRU
# DATA iyyKMBmF7YiJsKJ+OT5kPUMzCR+GB+eRg/bYd9IKWFyfhelQqmArqFxjc1FTcGnaNeCuDZ29IvWYaVg7AJWHMuqADGyY6thB4fXI
# DATA IkT9QpaxCigLH1Klhg7kPraKqT02Vxaq8hy5NtIgnF/D+TU29Gtka5pzazi3xinXhFa6QC5Mo1xV2Qz9FaY4VXPj3XjqrIx13g1m
# DATA Mq7k2PNGb17mwO5vdXJRXzOTXt7VYI+c5oqe9XIupecjsTOEvsXdrpgGQUfsgoxDgne10M9sI5leZ1ttT9lRfhHdwoe8oR+vkEip
# DATA p03PqL+beX5Zjm9iGBiTcU/GC5+5w8VB8FjuKMo5uXDER/NW+054kwynxCrTjaOqnjZR1d9NVEvHRtVvbBxV2faDyPKn4+Kmb09j
# DATA Z66Y+FWWRc+3oldaEzu1Kmj8WXIugKd/4O1d532KAzKx5UY2P8aDWy+LtEKahTgWYtfB9FKmzo1ocJ/IcdzrEkRakY1vxmof5tIK
# DATA B46YRDQZ7Fimdkbh/2/JNm3rCSpNzLsYJQ1IR6YMBwEN74DtjOhRMtAwA1NUoHQWq4GUik6oJltCSTV7fy2kJYbkuJ9nmCXv2KK3
# DATA dMDDjIUmCi9KzutEv/hFhCGF3SvDaQJB/uSQbN94kKReVDtmvbA/OmbheK5U08Vj26+aLgNL/sueLXr8Lj6kJX6qwGQrlzTKcGJV
# DATA H7FhucReDKvcYh1Ox2QTk0ln0w7/G8MLvwFtMMsgPPo1/l6kHf7r7AnzCP80+2H2O+/o746+nn0/++7ov9CTP9AnxS1kxiGIhRI4
# DATA h+wxEPEJMIpHX9INvz36J3roO9z2w+z3FI5+8nezH4BL/JYxiBSkYx4+CzMMU73SiQVXeBBPkKP0TE75K7nD0UgMFk4ydGeJMFlE
# DATA d6kUhUYAw8oQPKgn1UbPKArbNBtfBze8p7cx0ADAaDWHNrQmE7rALhtuuFAqF4c2VHVE3wbOhibu8C8L92P7itXh3o+7ak/LuaMN
# DATA OQIZsGGUcGV3WMPNiu3csYavPx710csE2hkyiDvTfgDyejxhzZ6C9yH6fu670n1evPiFjfH0rNn/RHGYDrinTGQbFFwo8STQa1nB
# DATA UNAxC0DD46vgaqtlvmU9LZzh8WlwOEM30p9hpNfcwtMM8C+Gp/DSBvfzH9s3GtpPOLJfzsAu1XIuDyxm4dNqORcBJ5xLJVYAQAJS
# DATA nL+obSVWn3OcT1AgLk0FlQNtTW+iTlA8vPlathVriW5YSUP2is7n24ZEQuNlTWOXTOI2rzjyeKxRccyP41rSobn2MDHRD6fj2AsG
# DATA jH/jIT8ksyFqR1gaz9gEGQsgfIyDxQi8E8IbpXZUq7VCsh6oON8NgwQRYtuuPYErRoxE9uoIpU7W1lVRt6aHUr8crdDRCh2t8KJo
# DATA hRsONRtNbTa1jC/Txj+NiX8eFr5jFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlah
# DATA YxU6VqFjFTpWoWMVOlbhlWEVVv1Kpdo+Jasw7HT9sP4MsQrnFp5PTCqs+l7ZL+7nm83P/Hq+XPfqVfq7V66WPqs0vZJXK3nl+n6z
# DATA mcmltt8qt7vzGDsKq7YUY1dZIBvKST8B+DWzAL9q2Z8j+FUaaVnLsbWU4Bc2wqC9CE60+ICNaib4UrmZDb5ZXhm6SWYm9Eqxuib0
# DATA 6qlCt0uk4XuVSn2/0hxQ15qvNPcrzY1z2l+EEdZ9r+rXe7VqdS6UdrXdarWXoihPjh2UdqOxg9IELexgrVNt1DvHYgeDbqtby2AH
# DATA O/R3p2RhBzu1ar1qsIOtdrvSqljYwVK10ihfOHbQbFOD8P/eRvP1Ndw+sW+9BbtIm+NzbzMDpZp6vRlSdxMFOYnfUoBhVa3ElRZo
# DATA fVhYXHjBnNvdNhp1gWTn3WTueT7sAK8mf+ww2TrdOIeq2nRCpoiRmw3qVjBvqFjYwGxk7c0FekRXy17FZd5eWUzJJq0E3yf/pf7Y
# DATA M+71xMG5bM3N58kas2VtktmecMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccfMGAgzbfTZItXgwhpfFRcUR/52eN4rVSMUcz
# DATA S/XTARfhjkzZNObrdTkkwwfd0Miu8a/g0rUHCDj0/r//w2sW8a0ThqPCx/TfELQ1CvfWbvGVj7c+ZC11PkfHCzUIhH6UIAo85aEI
# DATA S1jm8A3i4rUOcS/T8YJWghB3zFP4xO962z7KJqnzwmQCP3J4w/uPX/2/iMxC2rfLpeI1ucrinugaEKRGmTmEmDvbfdzZbnem+3k/
# DATA 031SUthVOOs952Jbjwl7B03DPFHw3kW1t7VdlsLBnurp8GfnaORFUMDmD7OfNwNsURLgtASwrL9Wn9V/h6ldUhHkNd3Q6Nq8Btdj
# DATA 4HVi+iE54DPad+GERNViKaBeEI0L3v1owu4nLfguFVCEy6cjOZ6sCjdzfD9IpYxGEG2Mu3wWORXNmVO4WSjnRyFM5cDI7cAmunyl
# DATA m6d0CtZqQc4YcsbQvDG00KM60RsnenOcGXU1xHDuSn1lokUnNviLT+OWUcS5Z7QbqBlGe0NF/lIaagofOaZhoQ1xiy5uFiWJJAB+
# DATA Fe5RjcfhDfks3yE6NHBD9m3tliWaKRuDvx5AdQb+sVTJxubBsO9CVDsc7msz3BclBfokKukTbjWrYV/sdhRZaP64+l7enss9ywP+
# DATA 9CzAu6y8OCF35f4afpLOVSGu3EGroNIV20qAKw8OYhFriqcQjAkgxyKQlQFaipZIRA0P2AslskxiHtK4tg8v8i8gzzIeZNWLRKWI
# DATA bL84He8CCMJQ7QhEo77LhrI+cyqNRs0Olgs7LwpAm4U3sUnSBJoc01IOGBuwoMwZQw9YgtBn41+duuTubVxy9+SAuVjpuujegS2C
# DATA jjBgNgAVx55S/06Y9BWOWB1HsYSy6DAUH0v6iNo3FYFMUm9rPiM8hmpfFPem/XCiwAJjFZdkFE/OXmSZlF1emaW9yQnL7P11tDLV
# DATA L0mZvQ8BIuRjK6YI2YAolibS6yha0GxPGFmUu9SJ42LcJWvE8LS64YFoTunBbSKS8LhTFne4pA+Y/sbMFdPouPRb0+Tw7KWVTdMz
# DATA UFzvbVxc7wUAt/NiBvX1KY8q6YmWvmkM1OvtwR/+KDwUa78VQEHL68UDaViYHAw5NNaoG3pUUGPQwoDKAa+KHfDd6LHg4xiakBbm
# DATA vPDb2Qstm7JLK7R0FD5hmT1YXWZ6PFe9oigH4lpaXuKPwD58DAPUhBJhBfbFEcPyyG01TrA3zrvN5dtlfBd1QhAhw7gnlieOTXmj
# DATA KR+eY/GEIdAu59DvpXG/+iVS2rRE3guVch2Gj4n6SREu5XxQqAcYaU5ibYhQX+zx8S60gEMRJBQwoGo13L/xzBoBwOzmoSxKtJGC
# DATA 0hX9u3NoM4sJOVUxXS5h7kwYkxfBz2YF4RxtztE272izq5TzsTkf2ykXG1f65C5IcFqm5DLTwwiIyg0b07jYniLU4ILIcxlPlt57
# DATA AnufN1lj+anB+2Z4Jqx+PwZ0loZiuivrUkqNOw51VtuQw3agvWUG3MXzArVrb7s9OBZwJwGkgDv13QLcLcXG+XJZg+OKG0PuZDcP
# DATA 3IX4IIwxoSBDpZjzas6BqB5IvYc6hAWfXb3I2C9sa/cOsJDJ+4vqxdVePt/nRx6Ej9ETdayn6Jc1j1X4sbfo7kP7mUpxjZtwJaJO
# DATA m6bYTUuW2uTZhdTZrruDHoXifUqW5zA8LNiSz0rXWToBOIQOYs/nlhaMFSxOb1gb0TRJme5YdabOguKE6RUP3BS0cceLQ4P7FvHY
# DATA K3e/VtfmF6ttZx4DLqnAyqUi1zurhVMfNdXwS7Unt52tqdCbVjLsFIpWYc+Rhf9Yur4hxbEvU0VWzR5NxwC9y8J2nLB+qiWQvQFE
# DATA 7jkxnlOEHPUiYXscdCcWQu5dfS1/9PezH46+OvoVIHKz3y2i4/5tKf6NvnxDT3199OXRV7js0T/f0MXf8t9PAI6jK9/Nnhz9g0HC
# DATA fTv7RimkQ+FrBO1UGrIdJu7Km/psmQeeqTPeXwf7gfd6J5KzWCJ6r/aV8Oy3O47CYYc6EP52EI/7HWP9w/M9HYnvFK4EcZ31D5mu
# DATA G8OlLRRRdhqkCxSq58FT4WNqaJ21CLlXIaDBWhMe/y08CceRS2cEplO4bI7c8qK5OJhcj6LD5IIUTs31VV8/DiZ3JxBJ8IsAyvHm
# DATA K7Id6V8aE8R1hdEcDcYB5TYrunMHykmeBWzmDNG5ybzKTKe0YaMmUwPpoMhy0RWFF/hoeEO/y9b23jSgRjEJqW97LUoe5WD90NN3
# DATA 7n7gJaNQkTJw/J3SplRhpmwDwbU42YA2t7yOrjZxlrbBq4KdW54Yh55z1sMFWQ8aS3dqo+GFcCFensFwQfbCRubCCa2FyzMWpJIu
# DATA ywxjKFzNhnYRFDsrGwCawyJxJxyBQ0WmjBmoTQ7xbH5FtrTjwWCK7hoLeG9jBtFmhwVLiiSUL+3QHvHHITsoxPuHDEvUZnsa6anI
# DATA +Ho3GvMp2iTZmHAHkFaifLMaJkYZsk8W4Vj8HOrXLs2VIz7gwDuC3o0/pRHN4+S1KQPj7qTg3dPxlgMKChY27wResFvkrIBGkBlN
# DATA CyaZIT+giwPp4B5lctQW7zGnfSjuGt7LGQ6Zo4MT8mhdAJGpKkG56ph3jnnnmHcXyLzbcPQ61cGudWb5pc80zsOjetp5hgPgOQCe
# DATA A+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AN6VAeCV/HKnXDo9
# DATA AK/8TAHwlq1Ab0TBs3hxpRRHJ6fR0nyvzymUVhuZ7KpUm/VqOEdWK5WoACpryGrWq5unfnWj1CrVyqd/dal26leXG/VWpXP6V5fL
# DATA p351rdQsV+qnf3Wl+NTKulJ/amVdrTy1sq75T62sM+262bjMDM+065O9+qwZnmnXJ3v1WTM8065P9uozN67iUyvrTLu+3LLOtOvL
# DATA LetMu77csrbbdalau8wMt9v1CV991gy32/UJX33WDLfb9QlffebGVXxqZW2360sua7tdX3JZ2+36ksvabtdlv3KppkLz1K8+a4bb
# DATA 7fqErz5rhtvt+oSvPnPjKj61srbb9SWXtd2uL7ms7XZ9KWVtux5KRa9cL/WqteJ+vfoWfc06HeqtWrXSXvpYpVLnx8q1xccqcHTU
# DATA T2KOqQmIBZf3a5kg/Ua5XFqMSbVY9UrVaq9UHJSrXrFXKs7lRqsaVlv1pUj2xqlo6uWUpi7+HIum3igGYbWWpan7zbJfqmZo6nN8
# DATA ddDUW2Gz3U1p6tVSrVZpGZp60Gx1g2JKU6/41XapeOE0dXYG51u8Sd94OmWxXWPRU29rQxzW9jPzQHSzFLds2U1v1KjzBk1sz2Qm
# DATA +uJuxxr8rPIaPgi22baMmrUtYyXQ3Qp1PWtdiks5Latm2UXXCD6W0As68cGNJv2IP0VPleIXBXrVAC6wFUuwpYXg1udhGqCntprq
# DATA /WuybGV+HS3ZfaDWenUNM8sAai9o6unOzZ0oyC5vF1fD1u2SWuMOX1bX2MnNfnUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3
# DATA UPUXDKqeWoxKu2F7x9h3lGrvnmh/pMIfN4VYxV0228r9Q8aVi6hIfhB3wl1BV9BF2WaLRp1eE5GJPGyQ3VK1WqvyVczyRDYt2dVs
# DATA dJ4aK8S5+g2NUgPSETG4ICYQZtttSODRQMFG0l9q8oJ40kHIXJj4gmrObaOQ0FAdbhdztcoOjCMcVNm+/tHH6r8buz/5Ef4dczCf
# DATA XN/LUblanHYuW28RTg9Vgd3P94Nh1O8HN0q5UX9K0/7kRjkHybgb1S8+4qjwNNbE5RONp78/3dsLExkXWYDMu3f73RsGG98Oo/42
# DATA 3nBtPnt+VvAbTJN/M3pVoPWvsvxPqsM7F4oEIAI4NMlHEJofP4oEKu8XSjpIdM6KJYJRQQQvoKknQof8QlVnoIk3gTzfhMxlXYNE
# DATA SQiSLQpIz5mQasjS1VfWmVOcwVF3hSX7uZloQCJtTp6Wnk4r+c5NjCxwXM1p5EDsQyUASi625A3HWAaCH+eyAh1Op87p1J1Ep25O
# DATA zMUp1jnFuiWaP6tZFldFyc4bjdFOWUMrGycjZXc7K+m2N4U0LoSZVmm3KbDFELzZqB2poDG/YzVWLVbFNNp5SbosWmtBjs7c1yvd
# DATA uouhiboWHXHxhmu5qZ/LuK0U01LyFWzgmAn1wAACdYNlnDyr6E9YoF6CS6Dl68mYr6e6NyEWC60ppTYHxJZnPck4TyhbUZxDaONT
# DATA UiIY15pDyEf+4i5HJ3wMiJrIeqGnMg/TSLVKqY/T/Zqyi1huL1W6VUOjTv99Y0h52pCCYh3wPqJUTPNhoZ6oHIpYx6Lg/Rwj58Ij
# DATA 7d4UusVaf0yZKwWPJw2ZgVbwwAJAFU9tLkMVTi0KMi6h0Cc9N/pYxqxEiDCDiulV5ixBsi5HbqsuXnJE9ercWExuTOKRYhtwXYnH
# DATA rCYH9bNkOsIIjS3H0HOmutYOO1b/PwkeCVwBViHbM5h8jQ5VoerBJTgIDlOLSgYgiT181d6DkB2ZOm4Mdg0sU4xBxPaQw3UrmqxL
# DATA Nr8fb/s0pkxrYTAMuM7RvEEn/B14UDzLtteqgEyDyuoFCg2VRbsoSljYGnHJsZRc0KEuPDJkGyUopxMgMnQa/qQnGKmgnGbdMKAz
# DATA SFuZMdWYaqdNOZUN1Of040P2+s5D1kQZ7PkXOEtHHWegOgP1JAaqM0dfHHN0pZl5xYWV7QX+RYRZP2OnSouhvyc9HpBgqygLNX2E
# DATA 9XoUCuuqyi8/W2qixwEdrK0cgpvjLTK3XqYOer6l6uNomU1ejeLcJi911Czo87dl7WXxmJi0/nYMt5S88XDY1tFR6ku33l84ZcYe
# DATA fLJ5Vgh5W8/yF07XHARMb6TRWtmvKpuxp5WnOX+0McYG23LxZmWVaXlg5nVMR5YtaRicNNjDHtXTBYP5yhqYWXPUcvDN4Svm68Kr
# DATA 0wg1f1FvWyrFArHrWMLHUL04RxEZh2S6BC2yuhXgY6694/SrNAVNAO6Vb90fCPCbctPQkLm5sZZvoIjI+9lZC8uAg/o+CuNRn1ro
# DATA h7zugbxI5x+sZqaIiyKTnNEJzxqOkwAVV4PejLU4j5TmKKvS09FVkz9j7GP2oMtTMdNkhoGdEDLjZCwJZimqq1KlvSZid8dkRLYn
# DATA 6yN2h9cbvAQW/6GOnrooM2m2wL0AVYnzCDl5MGbV7PhgSFM2+ikaQA5dV9alsbkjk73F2LyAIsWOm+ys+NNa8fNVzvmZnZ/5zAb8
# DATA yunCxfmZDU98nsdhsGpXEvN1GfxlvfJLP7z+eCT7dngVnEyZMJ4m2td6DM84Dcb0e9YlA/BtHAdg9jcGGhuj/0PuBhGxLMBY35Ay
# DATA ls00YZ4rrFbZ8Zty3K9mEKt1eJnm8cfV96LU2Wxjv/0aRvFiyngt3aQO3xgxoQzz7TejV49FTFvBZPNAXzTxrBxXLNUTcKZ51V9B
# DATA /yiqcgF7Qqi9Uiasj7R53MJO6yspb/q46JY3jS1v5Eg7sAF1DNR3zMURu3Ns1Pikk+WMy3cTu9teQhaTXqaxo7oBk/p1jUrmDmIc
# DATA 8pqF9kw/u4Bqs1YgHXA/mA5pPoQFgWSSZVSb9HcAp2Gzi9cILMoQevYxyMxASEsvU/Bu4/J+RPaOvUjGllD4uK1WMzxZj1BHHbqK
# DATA mokNHoEAbA4TbFjjWQfP2MSI4rUKZSiNg0jRm8CSDkbSU8+VZ+pAUb1juokkk7GWe8QgeRa5yGmxSx7N4ZiWcJh4hW0exMRMq04c
# DATA Cj5Kzfw8cKIOUMkoMxgZ2p4ovI8ZhY7nZD9vsyYLmD1Noja8PFFsIbNn/+3o69kfjv4ZVOvZn45+Pft+9uToNx7Y2fTD72ffHv1m
# DATA kZ79L7MfZn+m+/5x9v3Rb+ju2R/o4b/QvV8d/Trn0acf6MnfzX44+hUo2ghaSNpf0d/fzr5ljvaX9Mi/0y0gaf/Ro7vA6/41Bfst
# DATA BfsET89+S9H6Iz9JQfyW/v4eWO6jLx1d++pPCKkTiwdhHmQ5QWRp7hT3VW1qpgDh9XkZmFfL76oRItA2bU6QYOycIjNu1A8VL0zR
# DATA rqj3G2uoPbPBUqN1LUX7Hh6iPih06OzMfC/tHi4bnm2VyMURs1WtSqyZHl/gipnM390Kg7S7fpW+cGVshTTWnycqm8JldnWkRzK1
# DATA tWJhUveCsrI3KLRzJ2Xf6cXQqQ8AMacxdajtV8pgdjspoiT3JlRuC3vAxedLFgt1Uvth/ybi2uNtUmTfJbaXKkikN9SbU05S/1Zb
# DATA MGlrelrs62Mj77DXblg/47Cu8dYnG81fDM/tJY7k5zmQbzSOn2gYv5RRXGqiSXq62/epNpWLAFSbNMr20FXJ485beXy4nHOyk5LS
# DATA sMdSGcGkJ2noYiNkT5ZsZfWZpueBkGnHvcNJb5AWmLUXMtC5oZDFGIo3IVK/F3smugLe1cxljs0w9qTVLIfzFrzb/CMLdCdCJmZF
# DATA Z1nCUr0qAkom8YisrZ6i4E6CFjJMDtiJ9ZCmygCyKb/aUSL6FDpL23BGOL6040s7vvQF8qU3GlI2mq9saPheju1+GtP9HCx3B5J2
# DATA IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYg6SsDkq6UykG1
# DATA ekqQdLfcLXarzxBI2qw4b0SPtvMDLtZqtVcrlvbL5eJb9P0X8/kYVptL8FYNz29UetVKbb8BvFUj+1jb79Q7/vxjA79S9Ur0aLmY
# DATA 9+teqUwfvHIjX6l4Zfo//VbPN7xK2QM8y8+XG3ythNurXrnplX3cjctFr+lVGvmSb7+Vd0Jm2VblTjWoFZexrZbUjSriU9/3S/OA
# DATA tlat5bfay0KpLMD4bEpaOYsMlnAtgFctrb7lLMk8DKr11kIMS6Xa2WNY8stpDKvlc45hs3kOMWzU0hjWa+cbw3K9dPYYlrlJXFAp
# DATA V6iRnDmGlXLp4kq56jfOHsNqsXpxpVxt+ucQw3rjnEv5JCA9GYQ0SE/GMwuk16xU/XIzC9Kbx+bxlWAepNftNMNqCtKrBdWw3jAg
# DATA vXa91aE5ugHpNck6LjcuHKTH2z/z66z7QnmOT/eF9dAiiy7jEvIb2VmPzgS2seCypbzHpsftfKkT7u1kQp4j9L0Z0rgeBTmJ+7zz
# DATA u8yub1nyZjjf/Pq9Cpkna5uuqRW0+c7+3LKVdATj6Y1HGcvdOBZwxED7wrExLH/CJaDKMgc0++Gs8JQXbBHPp2pTtjRQGJZXoo7l
# DATA leXboRZeUUCsyWa1ZvlkourGYJcwWcXVdnM1dC8t4ZxdJmtmEYu1TSXXqkbK2b2+cHgqgFq/chqVFtTJ5qMOAugggA4C6CCADgLo
# DATA IIAOAugggA4C6CCADgLoIIAvGAQQdUFNFHfZOs0FOPSZg4TvOMcybMWbkh98OmxXakvU+V928WMeteUmByLiEbtqeFNfKW4fFXOl
# DATA XCVXoz4y6s73kOq2nR39uLn7Jr/OVMTtYS4C/22ou71d9YTV6+3cHK7NJQDk9IiVxk+9R0bJx7u3Hus3SE9GV5Sd+1h1Z/Qf6HX2
# DATA HGOEo2PbO59ncvImHwLWtiJn6M5cqoa7tyhBfPwSxijP29H8+BwcklCQk58K80dBc6+kIHg7bM5lp6Efb6nzfugo0lq5S6MuS8jK
# DATA KWOqj8LAuyeHjpGEEXWwjLkzCZuwxQvk3o/U23fE8l9eNsekZBLv7fUzKclF1M5RiyRJHOhH+P6JKQIFVIx3uVZq2z9pQ+cRyd3J
# DATA 7WV+epMmEVSxYxqyQsqYYftQCo1fQ28rvuI3ijfK5eLNvcIe3Qtj8ee44TYb9ds4tZBTAco2dFze0XeHj0fxEIJtQf9eMBg9iLPP
# DATA Fv3FZ68VijVEiBIypCLa3kNg+ovcDSW9aMgrm7iTPVDb8ikebS8LsU7FJAV4VzKTBRMBd9zGh2s+MxvjrtfgIuXE619+2rjJdXHX
# DATA msigpHPlIlbgBAAJN0rMde0LNSdhZXyNYNTV4fO07t9UVeML3QZ4CjzBdiMuwtt3dg+iIU2sCnyqnOvl48kvf6kuHoStR9HE/kl6
# DATA izs7kx6N097r4zHXbjmSbo3TSB9nkdSDX/4S88HbdyhCwUEQ0eyPsw/99ADj5JLKfMJWFI+sRiT9ozSUm1/wbN/OEykjiXPWvFg8
# DATA vi6iR6LAA+lDOcXdCr2Qpmm6bVK/Y6ayS7o6Ph8X9Wlal+n0UGTmMRnydqxYUqCqFJYEiTV+esQEZT3HWfuKtHoJRnxq5lCt07Jx
# DATA WjbLtGyyB62dqI0TtdlU1GalAPlFid28jnUXHl2hNjEMbdkWLXzz9ATULkNlXEwBuvwAH7xtFEdyfRANp5PwOB1r/azpnMwFI7ms
# DATA VMPnJaFlb4jShC6tk7DWx3wp2nxcF4rxh+iyOL9jFs6g0uEFtJ6sNHFxUgByfzZjzHqSlRPmRzZLecla8oanQEW+M5sR2oOTZoW5
# DATA NU06P+jPqVuvf5e/+bv8bDbjwdKJ3lXa/F2lzLv4wfKJ3lXe/F3lzLv4wcqJ3lXZ/F2VBan1W9UTvau6+buqmXfxg7UTvau2+btq
# DATA mXfxg/UTvau++bvqC/rvtxrmXVpfxbThlerq9vT1ORBT10OFIF20EpE12lDf90jQSjg6Q1M56cBkhMTsAdhknqQPILU0znR5EoKf
# DATA 88o5r8rDUR0UrXDIQqoedhBw0AIUHhgSmBUxGqiW+0899K8MM7Bkv4y3PVWVomEK8watCIZBEGGK1XhyPbANpMyffTEhB211U6f1
# DATA Uyc3U3o+Z0onBbE+dVlQ3tyV7vO6CISnJb95ztxOW7x0KaxzJU6WNQT55KFpqcJFgcz4GqzsFRBHfUbEAjeUN/fSnYPauBKvpZ4v
# DATA y4kdyh2aTENFEypJxtC6rRRagzGLXMExSsYQniaziuwr5p/y2ouItY5kGs9bu6DDiHk672rK4QFVUKlyI0/oqZCiPr1jHzsRhQq0
# DATA BzYZy0/Sy5mRA10+LYZ+8lyE2ceakXPasZcpmf50LKVMtXTGkjOWlhlLma7KuZlfeDfzSiPr6Wuq65pP1TlgWelDeACGdB9vRko1
# DATA 1kdjNE3IAM81sr0pzY/Z1TwOlQb2grw3NRejAG4pg8dqis91aM6xnLEaFkXUzX00rupmzCMSla7RV8awGXe7XrAfRx1e/RzGUcIu
# DATA 8bHW1JbuIAWPpwnTim4F7z4N0V6XQhMR9YTXSeUoMQbfvsQl4f2LCOTQaIFTzzJtJdTopxMx3FhGDszvjibCIcYF712ls+0NovY4
# DATA HvXYAaPwcWHQZrc8nqccgG41uq/lnvjU3ROwrTFUavA6U+6HEzEjklT6uR9jI8sENF/ZgDcKGGpodXsaoFfwbiMzKehoNFLgbQTB
# DATA LrmbHha2cZXR24HcZZe5hzMS6IuHyB2Nfpd0c6q8A3obr4yvSd57Aewa4RbvxUZ1HlfZ3KKSgFksBayx81TqUskn8SAej+MDpe8t
# DATA 1Z9XyXXRcNX3JBOH2NcZT9vQgGEMuviu0kO8adqE4W6g6VRUGPgUZXldet5geX72jGGBZwGQ0yeLjqcgIaxFsUCVInyMQWrCQ1iP
# DATA TAbbsKQ2iUkDm3qJmIZ0excn1NEUzDgo1QE4RMEE4EWPQobPo+ZRNg6kkJg8TZblHqpyHyR6isx0iIEZa0rxKJlPpNhTx5GCXpV6
# DATA zitXiI/kqOTCdN4jjGjzYJPZSGv1unntOMYwt9KrvM6JnF0oMaWwJvNSvzK/8oyv9eW19Is0K9P4zvc1vFwijSZlYQmzgBvR+b6N
# DATA F0zuccmayjpBp2N1wmgp5/tWXjrBvu/VDTP7wuvT/hl98c/v7CdFXNLbOnE8Tmy+5b/Nfjj6ewApj/6ZuZNfMeHyy6PfzP4HiJKz
# DATA b2ffLAIu/40JlsBTfunNvsM/DLP8bvbt0d97jL788ugf6c/XQrhUAdOLGGv5PQX+zezPml7JYEy67TtQLr85+if67Y8OYXn15233
# DATA ZaY1jmEksSmMRaN4utebMCNHZKbV8NqPJlDXkFPEZiI2HWrbhUwpjHoBw1tlwGcLJpGZGzAoMAsDPoO6ll95n3dcUF8Y9b1PyWJk
# DATA I8qRLNM5nO4FLhtjubRgLg5oyfUyseaPupoK8ih7MyqrufWuqrkY3s6TZknGKgspqDVM2WtCTWLkSJYblNa5gyxvq61VfWoeh/mD
# DATA oP8oJTWRWQ3eDvA/KlmwddsBjhvRKDuGPJvC6wQdjBAGGjUMQzLysQBP9fKQ5waKgoTz86MFkuUxNW+1WbKsOT0touUxiXA8SzfG
# DATA n2WM1zDL0w7tL4Rr9tKG9YsZ1Tca1E8ypl/CkC71ckkOmAH9KbafiyBcLkmqR/NQ+sTsuUAtk0pyEcscr3MGyPaojXEWKebkLosy
# DATA b3xWD49jAQVK39TCujnHN+C4DTOovU3glhlHN6KkkmG0P9ndja1+3gHNsbEGLMoHiVABvQ+S1ISSkZ8sN+zy7lLMIhgCgiaMhry2
# DATA ZGiXsHYieYHyDKPQeCHrtoWGVL7VTkhj5CAis+GgF3IsAo9NE95g1w0d7dLRLh3t8gJpl5sMMRtNaTayiS/bvD+NdX9m494hLx3y
# DATA 0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLyyiAvS5VKUK2d
# DATA FnnZCJut7jOEvFyy8nxS+GWl5FVqNY/yzfPLxb5frHp+vfhOpd7w6o1+qVHyyo05riXd21rEYQ78ZtkrUUZX/XyD/m56zVq+Us37
# DATA fr5E4Vd/8W7Fp7Ab1X6tnPeLda9R9/xSPV+lWyr5Mr2+mS9V8+X6XJlUw3qrs8gHLFO065/51WK+WvRKDd8rTirlhlfcrzfeqpSz
# DATA YdTajU69tBhGo+JVK8XP8qViPd+gSJUqeZ/ygmJURUzzjfoxZE0TuQWOnt+Q17WjMWZLbS7+GkfCa3PR+lJzxwIqzMS3U21UKpVT
# DATA 0PK4/mpanjQFi5bXqlXDsr8BLa/WCTO0vLDeqTZbKS2v2q3Btja0vHKr0iiltLxGveL74YXT8rja59cbBuzdn/NNU1Hh7OUXVgDa
# DATA Nsiw0yTRizg3la+L/j/8oRZ+87g1hOXGzir4mxXL4yl8NmRPHjwZZK+yCNlLgzkBZE87IFfmkZ3TKkMVxk7VP9tjVGI7jY0BM4it
# DATA 2Eagx261wFVczb5L8zVnZ9Uac+KYnDBEOwefc/A5B59z8DkHn3PwOQefc/A5B59z8DkHn3PwuRcIPsdpw2mEvLZ5KI2vrBvQGEEk
# DATA OcRyQ0v7U8/Qx9Ab9HdvbfcX+E4qxTu6I3uFgnn8iUxrPvLwYedaP1vJuObvFD6NoyEF8DH9Bz7UTWNefrylj52ncSlMHiNfP956
# DATA beFEugrgGj5rUtQds0NBh6rBT5qt5BTC3cHqNQer3YHqF+RA9Un1wp/uQWv2S6autEUcUT+jhbkXxx2cLfbYT2iO2TJJAoGs0dl+
# DATA 2uezn4Uzivz3OWu1LztIft6q7cvP5S/Vb9/gmHzqpzX64aEI1KG0teykqhxGY+ZBSFFI4kEIIRg+WitVjU/AK/cbE1lENzB7vjw9
# DATA OZ6DDDLZmmlj5zkj9EzhAY67XTim9YFm0T1E4FLV+BXzh89PIiK+UE3kQG6QWidPR6zmaZxmNc87g8oZVEvU6NIK5QRrnGDNae2o
# DATA lfbaxQjZcJ+umwFZUqJdwRoYvXgS742DUc8SFX9qumnnALCkcfk1JUNjjV4n1CwWYwCBnKNgsRr79WA+CEacOdaYv0z59lxUiz9k
# DATA eW/pG6k2QiEFPd8FCBe/AVudXzT0wseUj14yPHf5YBYtfnuYTPvBRNTLD1XyDpDQEXXiXY/6u37/ImSLp6ypNNHcmSlrgM+1hvN9
# DATA b1WUpyHx3fFEhF6PczT8ne+7mP54NxwnLMWElSrm24ssDLON8kFEBvx0RA0yPGc16nraic5Z0FScAXiwwgARg/ucJaLnWJPptEyC
# DATA zDom6SGtFeQNDo35Ib2NwVGmAEhbUd0sB6WK8pgc2PVHNaHDVH1KBjQ5cZSskJZqA7CodaUsXSqoArG4lHcfAt/h0GPwyrBNBaXl
# DATA p7qKekB5nzMKWbHqnbWkKRaeDrVWEs+IxtNWCyL5XC7MJEY1ifuML5ZxQDSOxlMIeXk604yOl3JvhvICs9gdKN3UzVCPz8/0wzIo
# DATA 3ATETUAWJiBZC9NNQdwUJDsFWTmxeNpamorXwUyLXjBi2HCAGYYtjp2ESndPS0HOiUUyakerQyr0USiTGUvncWILQGKs7B+AnzQV
# DATA XMi8xKO02Ck1Zeq7qBT2wyVKj5uqbXJqR7fe4KXNNN6tw3R2xNzl1jTqd4wWn4oMOxoX3cbq8KgFoNfobVntZ2AVPikLS1lA+scU
# DATA nm2usIpAj1kx3LPJ4qzsXqGh20pKFgKu3mu2EMAqVZ9flo0R6uXWHaZntZ96OeYeNjX8sAaPMZaajbqPbctYOXLnb6cJqjrM8CZ/
# DATA Wn1nux8NWhxRfFh9H3XMMTZl0Z2vy8f03uuStltzmHJta8pqvG1qYkRZY2hmShebgaXZqzPSqeUcjDtmesqbH2SiqvIxmw9zYC7e
# DATA SW26A9lZIBPbKd9e8R4NTDLm420yFcqR5Vv3ImY1dUKGCVFrLYuXYBAnk/6hgl/iJ1iJRoqd12qE1xUNJzIEhiKHiV2SSS9WeqKB
# DATA QM+1eCwDxYdGapZaLk+LtXtbSWF6sMyUdagOal1uBtZOkIEf0py4z777aNym6WKahZijUscAFJfd0alZDjwl1C18qrboUE92h1cJ
# DATA 2DbmvZUw2wdxC49Q7xdKnaaieJTIopmigHFZnEd2Wa3khPnVXJtfpslJhr0PyU9qF3uhySp4E/iebB4ZBJdkZMH7kMbMnMcqeREZ
# DATA YYfK/6QgYtSdCyVOdquIO0xz5mnYYIxb2DmPrDIdzwkzqr42o1QvJtn0Fvw4Ys5HQ6tW8aupQhxQLBN2xATjvlo91b4ZOBGwDS6A
# DATA Vq2sdPE0Gz/D+7d3mPoLQywBYk++kHMBHOM+j9shJHUZXcE3PdU2WT1Bm3wHIDr0adTu8pTovECuTG2zL1NzE2qdykhr5S0MkkMs
# DATA 7mkiHD1CNr9ID3N+ii2SAONlzcifZgXzS5vXsHdiKmIaI/vhIbsJ0jrWp19SC0d5d8XhR7NbaoLsiUuNNWQI9fDssNKLqGpRVKwt
# DATA qAPjRE6s6ihZK+KCAo1wHLWX5lt2IJa9dfZAbK5INtx6L9a74LTyNJtgancanCKqJBUlWud34TiG2PPigEhZYqNwAjSvjRL77wIS
# DATA 82Z/mD3xGOsF+tefj/7L7Mnsz7NvFzFi/8/sm9l3+dmfAAA7+hUAZH8BLuzoK7r++9n39Pdv6e8fZr+b/eAdfS2hI+hvAR17MvvT
# DATA 0a9n3x19Tf/+Bm8Ci4zeTGE8oRCeaDDZn2dPHE3sGaBAD2XlB/t42kqlPqVAj8J4xPxGBqzz0E5tTwzETgzlc/Y2YqCxXNJKDJfv
# DATA Qh+dCqvzG6gHiURCnp3Ha6lib8JcYnb78NDhxGwfiuoILpsmli2Qi8WIRUNrDfd1XUv1L4ssseEEhwBNH4uvMtKF4/PkiQUTQRT0
# DATA goSGU1iwZOnG3a7DiW1aaufOFLsT9NtYdQxlAewwBVQHA95pz0sgfV4n8bqYSnjMhWO5P7PKAZLuYBDy5BdjCa8jRr8Imb7hdaJw
# DATA sgQjdmylW22dZNrS02OIHZsCxxFzo/t5jO6aJ3biQf2FWBS5rAH9nMfzjRdDTjSaX9JgLjXSzoN0u9XTbzoXgRKz0yqOYbWDoxfT
# DATA c1h8yCYUKTCx1IWFRaI1SX8bDPb+KBGqEidtEiSP1F4VRCAa4uQYjvGpLNkMJQaAkQzV++B1KVhTJyU7SbWRYb2tbQLAp2JstINN
# DATA gLWtiAyEJXbBFLoL0WSZPaCsAQYfwQ7A6lXyiAIz8YjgHOfaRPWrj13a2EM2nYwjKbN42A7Hw8RxxBxHzHHELpgjttFIs+EJjA2N
# DATA 40sz8k/nezwHE9/RxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxN
# DATA zNHEHE3s6tDE2tXSIulqU5pYt1sJG88QTcxedj4pRsyvlr1ys/5ZvlzM+5Q/9XLer9b6+QqwWv5nvl/OVz2/UvL8Ysmrl/J1D3fh
# DATA Dr8BDFg26zrdZrPeXSCMAfBVKTa9Er2jUvcqzXyTLpS8Rg1BVr0qMF6ej7CbeF25mQ22Wmt0Gt0lYK5y0QJzlZpVA+byi9n60KrU
# DATA K+GSAKoVK4CyRfZqLFaJyjIyWKl+0uetfCmX616Z8qFU9Rp5+sv3B6WKT3nkIXOLnMWrE2KXIt1ZqVZ71XpjjnRmHlggndVOwSnj
# DATA lmE4ZdzILE4Z1aN6PdiAUxZ0yxlOWbfUqbdrFqesWevWU05Zp9GutCopp6zUqJVr9QvnlI3CybGUMowv+r4NMF+Wo6zMbrJCg5fH
# DATA MKTtLJLATMgac5aZ6VaqP/Wq9KdUZadjBs0lOSohqAhv5lRTqTKOtZKZ7s69vVRhXyC78eZsG/E8rUF46XTlMvFbM4RnbtMuMIfs
# DATA csguh+xyyC6H7HLILofscsguh+xyyC6H7HLIrhcM2aUsDovD1QkOk913g0mv0O3HNLGB2ffxFg5jUep/BpPmurrG56NwUb7SNAuG
# DATA KrUatj4/3ro9ogneY7gow/4h5cY1BH2NcqU7FbkwPh7WtXSu1FkrXkUCKQtILX2YK1CHs6BBhiDl2E3Ah7RxQMWcwRK9P0fZcseO
# DATA T3rs2B03fl6PG58Gr3UFjiGz+077u9ZTtkTAysR76VHlJXytq3J4+Zk6w3cRwK3scetzJm3NVYbTIrYsR2p6iFzldIoFgTyjCMgr
# DATA 1RXOrl751hs8wWddOa1Dx9UHQqFDpTcnB2FN9TkI6IlWfIDTzuHetA/5Pi07N4CcaNyFGn5nOuYKGowHWvpenYnnd+sI3CbbOiLj
# DATA l7fN6ihoShhlTxeLpC3W4pzAT+Tx5hSxTLDU2ue0Qc+O2wJOVLZCvLhDNtl03DLCky/IUU8rDGdXObtqjVibXbmcrovTdTmpQbUG
# DATA t3Uxei9/M4wP0P2L4kAr2BONNUhuqIHNv3w5sXOga/EKhNoBoq9ltOF5ok9XPxhCbyFUMizGLeZtP9rbmSMBDXkdKAXtqCBMN6W/
# DATA Z3BIlGjqkqEnM4hY3rZYQJ9NPYtsyRHjCHs50x9XyNmLHwJAH1uwZYQtrjTYbx8bX/182q/qCymEq1FcFmc7xtiuY0d5TYTZU8KU
# DATA JrirUx0bZNQxcVWPmqjq7xlc2Np4+mtiOUdQUutLaK3K6SJq5FzVLUoSKtWtl2WvqYqnWmO0tXzTS9K7RPuSAhp/FbP1ugRxNgqU
# DATA xWyy2rctfKT06RXiJUCzN/qAr8P1ZDdgbtCslRI+jkTFhYc79DjaBfXZlHohaJUn0729kD3QAEbwyoTqIOIxMBaAKrGqNEZhDnQI
# DATA QEVf07iEgca+cdXuIKBCpvyU/fFUNNCDgUJwsGcYsVCggnGayEjeibosnTIR/SFWdvbUVt7QxEfk6CFNxNFYok6UShKxrDI8jYiM
# DATA F4yozmGA25Tt9JwYu5kRzJm7ztxdae4umDbO4nUW72oT9oooHN5h9T1oFncxyERDljFbznfSfNlUCnAcDiJGdORWqe69IUzBheGG
# DATA hc32plEHOMN0YKTQqL12pgAQ8vA2bwJnoQkLAofmPhrXDdNU+554qP+AOQEYz8YxDR3BRI+5bIcPqIFPYUIpOyDYG4caX7k4ZCr9
# DATA QwqpQ0O1SQ5cVQsDJ0sDQlyGPUcha8J5wQQVmiJ806a2azJk+Ji3R+EdEaAGlOsrZgQi8Rbv8/4mxeDU/NyRZnhhI6eAQh6H43aE
# DATA /Y4ZCKpkOBcMi/ZZQoXKS1bw3gRni7tR9qYxtKsHm4vvYoAJiJVw170TTrif5WTAtAkmc/42HFwzkfX4cAPYJ+vSeFvLUZr+Xify
# DATA Q8zaNHtH9f1QmcyJ5p4GE+ERrD9SQfeTHNMxEkPt1EaXmEnvITD0lIcwwdRGSx5ZxjwktWBph52oHUgJKnwmsnKhpluYs/AxjXn9
# DATA w3WpfI+PFBvzi/ElOp23eaenOiQyHefgSWaF8YEufp4+KlJOBPiJMl+HUOJT4p8WI42TlFWqLHj3w/ARU0LglmWeB/KSb1XVQitW
# DATA Zvgy7D8VbgjUFuEg1o7iIOFJbbA3jJMoWSBzsCF2nM73g5g6Js7PtAviVnNiUjT7tPUYdC6caMvNrRoD3NvsxL4AMvS7qL56Hww1
# DATA 1wBVV/Tf9TTlAijRdzLOcrRZKm+hy14AKfqdaMKzsjF1WxCCFCikYtZwzykCkxcAi77bl3eig+TUpo2Lp1mdCwBF36YOSLd49FId
# DATA o6/LRQpv0bhzzuzk533+ZnFx6KlJYmNx/hUQnNn3sydHv5p9f/TPs2+8oy+BqKGv39Dlb49+s0jG+TdG3fw7Q22yd8/+yJQcj376
# DATA avbb2TdH/6RC+a/g4tC1H47+Hk/Qq35Dv/yZXvhH7+gfMqQdC6bj0DjPAFmYwWxGu1YYWfD8AumRk22owgXucrd1ACj3gbKo9kJW
# DATA DH4Eh7PghCealciQUR5EwRDc668n4LwTBl1+i8PfZOaY3N4vm35jFcbFoW8kaWm3yHWny/Ow+Vsxcpgbeao37h1OeoPzxN3wJlua
# DATA 9vRQ4zs8IwByj7di4naHvTm2xM6dd4NJbtzCHJPrmfZYY6eImg5z/9IPxgO1NJVOPqNEXNELe6hFP51tW5lLUGlRL4ZpHZkucHAv
# DATA 4G/W17/Vxkfajp4W9mZ9zB3xxg3aJxi0NdjmZGP1i+ELvpxx+jyH6Y1G6c0H6Ysfo6X6mUSbAfny2sJFkGpMeoSQnMwnRO+/SDcx
# DATA sD3RiwcaBmOVicx0aUDDYBd0OKFMQTdEikQxltvxdCxsinR81QmXo+z0EuQVB78Zt0ZN8TNjcGCc63r0NuN2Qjd2pv1Qb4nkJSx4
# DATA Fb1kFLajMMmZ+KfsYuVo7Ufieg2psw264eQw4wpU6WCcLmOiGQXclkRlE+QANQ5Q4wA15w+oOX7g2GjOsYn9ejn292nM77Na3w5G
# DATA 42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDRXB0ZTroTl
# DATA zmlhNH63+kzBaMxy80lJNOVSwytXij3Gz5Qqnl8pv1WulrLZ0e42itVF/kmFElCu1H/ul8rz/JNKtV1pLOOfcCllgyk3m16pUvrP
# DATA frPklUpF+lP3mv5nfrXhNTy/XvL8qk/vKnulZvmzkl/L+2UqQxBzKnm/Rrfk6RvdVKGbfHqg8p9LTXq05JUphHLjMx9e5IpXoXvK
# DATA tUy6KmGjWSsuAmIkQnky4fO+3xj4FcoXvKhWBJ5nLq3tZqcZtJelVaFnqBQjMj8Uu6ZSrKbsmkqzaFXginw5XFKbO+2w1u6egh3D
# DATA FdmwY7hNWOyYSqkeVMvHsmNa3U63lmHHUHwa7ZbFjinXmhyQsGOok2gGocWOqVZb5cqFs2P61AqOhcfAafRFequhvFgcF5W6Rcce
# DATA O/dK9G/jp7a5XWfzIQ3yeCSNzZvhzXayt3hZLIzrqrBk/ZQsLA9LlV5N/mRC85RFY4AyPIqa3j9DrpEinksxhQnLyKvKH+MalWQ3
# DATA YFzZ/hzfWuNRQdQpw3z6o/7VFiZbrzwgrqTVbFCW2azLzrGXZsTKgBzUxkFtHNTGQW0c1MZBbRzUxkFtHNTGQW0c1MZBbV4wqI02
# DATA CLW0z9bOK+tGM4bf6F6fT12ox3LoA5d2rZ5KmVWpdm9FuvfaZZN45yba+cdbd1I1LxxWseRchpTDStMF09css8acfHDnht25Yevk
# DATA izs97E4PH3d6eKXW5IWcKn4VNRdKc2ng5mTxU9WfOAe9dGjN4c0HYfiITzhKmz2l1lw6tpyf2lwY9pUqd0tWSShDtPqgcnRfgOyc
# DATA Pm+swG0jKtXOGNpzHs2Rwv7hBWjOvT3EoeaJ9LCJUsqGvdxNBaovQHzuAbu+VBrJBFG9OdUJGjvyUL/uXIDu3D05SgwfIJlyKskG
# DATA LnAh5crac+/hrHVgBOjQ8mSEg8lC5iX2Qk3H4TmrzykPjJGOTzUZM8oA6eFWnRBzapYyDF3AJNODWBL1qSi8SMBDQnXusD73RoVU
# DATA XbMzPtQZnaIagv4BuIWDkCXkcQsWqsjQ6PcL3jtR1zSHHHAP/cW2qFRUh4jK2OvRj+MQC1b9Q3mSu5eDIJHoaKKQUqvlOigq72hs
# DATA 8OaKdjVNKrDEvq8CoNZB0ZT60oNvcKxOxEMnkx7t0pCySjJA54o+7k/d5BAn33mbAY0nLAVAI/W8xM/cSHUvxHFAdYpbJq1yh4w7
# DATA x8vGP+Mnjx1y0tnvqf3uLPbnzmI/KVLyKeoA8WK+WYhez5F8I2L5cwVHgej50OO9vGsgkpcsH3Tl5TQugg+ZihydNxzSloM6LRnS
# DATA 2qSgp033cKzKVAeZ+LFwihKeKs0VJHY1SCmq3Y0gNr46lodBA8AWOg1tvO31p4NoGE9pimhsoiFV8hgiNqOw34e0O8bQnlJcJ/tr
# DATA WPDeb4ncPhkm2HQNLaUemaQKc8A8G/12OxpvwkDjuzgxOhbvwS6iICh2VHmp1lhmF5t8fH4k5G0Ihwm01IOEJdSlhWiN5wEkrMfr
# DATA 3s9uaC/z7jelBSVkXia8FF3w3o2Tibb/RFyI2T861jeRQdK+wF6C8g3117ANIGxP3QhVdZYNmY/J8y4SY/UMzlZztpo9Mjhn64vr
# DATA bF3NnHyaEo7v8mKlrs9KgI2PXltQSkjrMRxhH9pt0n5S502O3QgMmGQnmnYcFry7qRggTuGISptB+3AZstMgsPQD2afJvoNu1PYS
# DATA mu63jWelxVvJUs1A0VzcUAOSUyyOj7Txy1ofYjIMxmPNE+LDJXgPvD5LjER1xnGRdqnWuVFJ+ZPykylPlv4xBSKaK5zjwI6EHI48
# DATA rdxPcb9vpWApAdIsnnM1kc8vy5YA9XLrDtNR2k+9HHOHmbrvsPqMEbPf10ujEfyhsbLm5m8nu4FbVXyw+p49NnsYmcWfVt/ZYjuN
# DATA NbLHYqXoO69LqtJ8kPFYewtlBdr282FoWOMqXGszWp7PYNwxTnhe8Bd3vMpBKwfmQFK8M9i0fllK5yo0nnJO3DYJmI+x5OWIDbY7
# DATA EHGMxhAyRb1PzVbYa3mlyZkTidE8ZmZag5SGsUHcCdmPP4E9C8NPW3CCUrKdiXBAGqnOkIWGtJE98X5BA27B9q9u6Ev1zDY5tjSy
# DATA STFZoyXMAHjFcjc3InrGcrrO27InKp608p2whO6vLiFdjaWQ7o/YB5stIWrG3JGIxx3YF2hl9sj+ETdo4EldV1a/xQ40ayB4XlZB
# DATA RGo1hvoophwoXexgVFbK2cvGTsHVL5i7mxbM3WDcZ1HZoD/QBXM/7jKMdUijGmumHmCSRyPoXnZuVvBu78cRZsaU98atn7Nd31wq
# DATA I+pfMDnrqFkipodnLg874pdWHmnfe8Ly+OvV5aF7cSmPvyaDZaEjm7bb0z6ryWIRUJ0kVI1DT1YVS496KV5JwHlsGjIK3lvUug5z
# DATA VIRkhsRRX1SOB9yLxYOByD+TcTEQlhj9FCEHzXrx2QsqTdHVL6Z7mxbTvWmrNd+fvcoi1qo3C4efxodpD6bFuArehxFNdztT6uj3
# DATA ZCnKyCfrVaHUwgNTm/KqHUyFjnfmsrCjffU7sTc27cRejcYd3jEwhAOIGsfQajw9UbzuTQdRJ4+FQpYYV+XBo07Chj2khSawzD8M
# DATA NJc6Xee3eXsoYdPbUUhkPKltE9BChnvozOW0mKBTlVbW/pNtjLb9Z65I3t96L9YbDrUGt5j8YnHz0j9DLQOasSA7dCmrhdOLYaI9
# DATA 0x6vlIWW9OIwg0L7v2b/fvT17LdHvwarDBgz+vzV7JvZ72ff09+/ZTzaHz2GnX07+9PRrxfBaP/KGLUnsz/Rs7/z6C8OcPZtjkKc
# DATA /YG+MfqM/vfD7BvzEpukRjf9efYNPimO2u9BRcP75b0/zP5y9M+OivYMQLnNNgfe8hpPDjR21ZC5IV4s5NUcz4x4m1UIE0+zAAAN
# DATA hTuBZWSoAxA4AzrQEegGiuhK9Xg84T1jeK4rS1jGKQBPx1pyGpTl0RTEznf4NNvXx13EZdPT5gvk4hBqNFoE/XgvRXzxDkN++TyH
# DATA +3o3SrvpN6KJhe84P4YaTGl1bgM1NJYRnLPB4dOOL61z56e9Kxhwr0XGBXZ00by/R+OOmV7mtJGVxDgMhYyEIYtkortTe1oxv1Gk
# DATA 8cdQSQnTzol1vnJkU8ly5DhkzyITZvUxgQEVkeA1MFhNFthq6+vlaiNmrpU9LcDa+ug7wJob/895/NcQtlMM+y/E8t7lDPnnPuJv
# DATA NOCfYLy/+OFeKmI26WaUv1rN5yK4bdmE8yDJGWKgYybVrUOElJMzjOOpvEriOhGgUzIIsPBllt486ZdaYQKXVjjG0iQnmgbq9NiC
# DATA il4n6hq2GyX70FMkkw2ZbWNlrvG2GhxZIYOC/RJh+xHGJoUm4zom3Cs+Ncw7gYQ2FyW8hyqZCI2Ll2bDZCKmAvIltRxuKooZ6FmT
# DATA KYUwCIbTLj6PbSNBeV7hJ2CbZnyYj4cO2eaQbQ7ZdoHItg1Gl40mOpuYxJdo15/GrD+rVe/AbQ7c5sBtDtzmwG0O3ObAbQ7c5sBt
# DATA DtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtx2ZcBtfrXcLhdPC26rdmth9xkCt2XXnE9KbyNb
# DATA 1StXGp/VqvlyzWuU83651Kd/SiWvUfX8Iv1S9vwSfarlS+V+relVa16z6JXqn5UrdNUrV71K6S3fb36Wb+TLda/k56tzWRo2u6VO
# DATA aw565tcrtXJlGfSsuVhypaJXKVZ71Xppv1x7i75mX2DCylLYSpSCUq3q1f283xjkK3Wv0vDqxbxfpy8Vr1Lzag36snHE/PJCzKo+
# DATA IHH1z/JlKtQ88qL2LgWA2PbLdCFDi+OdnNmXhd16bQXmTlXgdjTmE3aPpdKXUvSbX2eQHKsa1LItwARLAcCw8eTpIrLWk4cbjWy1
# DATA 73b5u+5/WQ6VxV/LDao3FMYJsXHcjDQ2TlqkhY0Lq41KtZrFxtFNlVItg42bA8kJNq7ZaabYuEq7Vq3WU2xcp91udVNsXLNTbhbD
# DATA C8fGof0dj40ra6NATAL9zAp+HJI551+s/tSr0J8y/alVf2oHMceLe3tAU4lJDluBEV/vPVbsoK92zO1pUrVYvDnvzBN3T66xf5Dj
# DATA VbIVK2IqGoBXjT7fdKmgULHywiuPs8F4ej9FxiAx8yXsqtYuPu3lzDLtVCaV6I9f1SY/+4qiCVlY7QzITvuwqV8uLeDniqv5cib3
# DATA c3YOrDFFjkkgWwmOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGEdOWRzZDiAaUvi7sPc+3pI2Rwm/Jt+hCMPZwCbmx1sP
# DATA gjFUaPkRT25G87rGF6havIHNdNv+zjXKjfag8DH9N7xtnRJ//YPsMTx++N1g0ivwDH2bw/mZX6gihPR435JD46nyLaS4TLevUXPp
# DATA sRV3iNodot7kELV9tMmdpXZnqdfoJT/dM9ZyNDinz/ouOWl9z5wLlDqSyyqrmUO9cmBVCbLwWWLY0QdKh1lO8oassp8enhwFh5hM
# DATA y+FJaK0MrZOTG2sgvyGqxy1hRHVAoMKrA9OhoyNwuseb6B63g2QaKNk0fFp9J7pUylrc+qF8XH0vdbCdOOaMfl8+PgsKyGlenFAE
# DATA 8c5qEUSdqyKCSEbZ+LADHaJguB8kqQIiTk5S84KCeDtmt8l0NMK5Z2w0wGE0byyykAnwHHKYnb1g1NTCgketOsLR4TkdHR4PO+PD
# DATA nBcGySE3lLPrHs6l4dIkKq36d36KoaYmK51q2A7jKczItGza06RHNTdkkVycQZcj1IHIVbOZkxoRsCphlwiGAQXVA/cOXUSqTK30
# DATA HPh4+BT1A/7SlmaenEmdOk3AM1AwH25cMPeoqufhVjmEBrilHMoHm3NUIqOQWw83G91AGCSDgqP+CA1H64biHCEUq6AYHo7YNkSG
# DATA W2oaIjiAtS0Z36J+L56y9OjZ9V0zSbm0Ujp15/bOpp3buxF2zkDDYzq2lJFpgkJzPuwKnMQj3XS60XgAcdLpyFMFE49Zgo1/FfWS
# DATA A0rUOG5JdzcO8ZV1w6bDHhlVUDewZTzOUiSZmF9aiViD5AmL5MHqIjHDrZTJg3EQ9UUvJSCzxhQKfZ/AOIH9FksOd2jaAyMPVdPQ
# DATA MMeBag5KsxowYa00kypJpGJvIsLSPxS1tzMXTDb6V7+t3N+0rXwoc1KaoEYjqsKmYFC7YTnT1F22CMGw5mGcp6NQ9RglPN5jmg8e
# DATA LTbmKmRWIprhSiR8wqLWKF14Ts9cFHMxfnG1jp8HORH9uPNuOe/WJt4tu4o575bzbm3sxVrpBLsY7xYLbxkAXuDtxbGI4mnf1pXV
# DATA r13n+8KRBs/2gC04tYRuig0jah+yvpbxNqnlGUYzDbH/nieqaqF0uz3YUW4v3TBlUopSlFDN86YrS68Y10+Jd9eO0XOjFxtEbCCV
# DATA eFv1IOAtr3ojbzjirdcFf7WDjFeQUMtjVa4jo1qW9ZOpG03M9IMLrilfEXph93RueL7XHqz2Y/mFKjsQKLAoHNPdhWrm/gVflrKw
# DATA jKNQNt1QEK9r+cK5XtYyk1B+FAU+XKRTJbuvbNMlvSRNPBLzbETj4UQ2pF+XIM5oAImRgsHIam+2muWDsbhfhRiLfmBBJbrPeo1D
# DATA 7aXNyYyBbTj2igR7QSS7rrAlXjBSNHsoeAZyl9bTgseFluPBzwKysHhlGiT0KhNtHeN1sKZG0VAwVgiTLGIjQYgFRVZQw6ExSDq2
# DATA DqV5ijBfAAVKexUxme6BX8s7BdI1TDVtHWoJStarTGUnp2yhHnpmu4DeEzdiG0bjZZHVz73hmQ41zvR0pucmpqezNZ9fW3OldXgF
# DATA 1ar5RIc5XbBohvUtM/RNmJ0cK1DIx6EsEybaCk0fYtkl7nyvnrr11Zd85b/lnM6tl6kHnW9Y+lggwjVHuBpyws86sygXgj5/mxfh
# DATA nj+uJ820HWOyIO86HLbF/Db6V7feXzjtxzv4qBAXxM2tp/gLp2UDYfH02Iq2x+bg4AfBIU9foOdsDLM7vGQnk6OhWRSEP3GPQhod
# DATA yvKizJ1AIxwF+zx3KXj3eDlroi0odY+yz1Ar4TIWZxwbPPNrXQHWw8lK07SOjSrBfGV6/fGoj1CT6DG2rssypFTvS4d7XLrxlGLK
# DATA qELth/29KXUXNqzs346+PvoVY8lAEPuWP/8J6DLGhv0ORDH8cvT1IqXsfzc/fjX7bvYtUGR/4Qu/O/p69idcynmzP8yeMIrsV/iO
# DATA G/h1R/9IfwAi+y29DiCzb+nnJ4wy+44C+B6/HX1JwXwHWNnRlx6F8YQu/CMuAo3m2GXPhHWItPHUC/4QlivXtfcGiKTB+BFW+YJh
# DATA mIPbg2alY547jgKZ/mCQoRkqjkrzGhL0MrzpkANjbfJp1Gc2KrXogHdz0sQymAgkNcRWferM1lLLBCYdykDpoGW2rWh1GJeNLpsr
# DATA lYsjl3UiOYeZmDtfU1e4oi7QyzDumTup0klNHJ8zvIzn+VHCGxDQHHhnmI6qI5htVmrnTjHTnU034ueCvjiVknYv7Exlm0hf2PGQ
# DATA /GCQM/diHqu9en41P4iGsLWDPlVu7CO5qT29jM4QK2wcUsACUoiG6ILFDFSWkbTJvsE3b1o1V5s42ab2tPBlayPv6GXOAjg3C0Bz
# DATA y04+8L8QDqLLHPTPe8zfaMg/4Yh/4QO+1MdM4m162ZVoPhfBLcuk2Atljp6IR4op3F7cze7b42yY9CiWe7xugkYXYZ+msYwYcTQI
# DATA RpxweS36KDk3QLUT1CUstWhkkuzX5BFX6r1nxNmSDbFlnHOqUniUHVO8TgZ8AEHEXXagDQMqggSx9Do48IOXPxrGB3I6oqM2lwIb
# DATA NQq5qHvxdAz2FzOoolbUR1bBumPQCo1HjJuCsSAaCIznMmcIFMhpGC+HTzmOmeOYOY7ZBXLMNhxpNprybGAfX56JfxoL/4wGvgOZ
# DATA OZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kNmVAZmVGpVq
# DATA vXRakFm3G3SLzxDILLPifFKOWY3ypFjp1WqN/XKz8lZtHkFWCmvt7mJOFn3Kykqv2qjz5zIgY+pzhTKWPzcank85XK4UB36jmKd/
# DATA 1Wdff56DelHOd7qlZVCvUmMhCqUqRaFY+syvFz3fB4LNK/nFiQ+3ceM4fFi9GtTbS99UrS3g0Px6FVwyr1zKNyueX6sAguZXKeP8
# DATA MpPfKs1jXtcu11rLaWUWRC2P6UAAgX6p0V5zCciM4pKCzChSBmQmOLa0BVTK3Xpp4/ytLXlVqVhPX1X2/Qt8VVmIbPKqUq1+ga+q
# DATA luxUNYoX+Koao+h0qsrnnIEngspxl6ahctI7WlC5SqlWbnSyULl5hNxSqFzoh/VONYXKVTu1sFE2ULl2rR22Lahcmd7bqF04VE52
# DATA F+ZlmUEPc2WeQXh6dcrYLg0x/+xn5qFwb4bUmUdBbpH+VllGf4P/s75/kKuJ/1OFPAg2g7wV6uvcmnp6lgY6v0Bim/e6fBY8m6pk
# DATA MuGwuMUK19dPWg3qwDpZp9fJ7DCP3bVYqloNhrOyao09txDn7LToAq1Dx5hzjDnHmHOMOceYc4w5x5hzjDnHmHOMOceYc4y5F4wx
# DATA h7oQTWiGPw6gxU4V7KbBzu3e+tzMSUbJLtcT6aX4/DKufmK1fGn4u7dMs4+62z/iR1XD3flccem0chHEUOXMFyOORtxVi3F58wt5
# DATA dWcqa8+7dkA/E9wdLqUIPObSyZKOfW/e3/mZX73mVxEdHdotCaA1pfkiCtXEjOVmWYF2GIadBLw7/QwgeSJDkBjtpW54IB3ISE7l
# DATA idgXXeITjJnkIKNxinFXm/VjvFiyShaftnlCt1OQxYft7SC3n4uoEIJrytDe3/nZdkRNo/hKrXjD38kVsemLWz3Wn3YHu7e2B7d2
# DATA /Uql+MrHW+9RleQjlhwqMkgZPpxP3X5Mc9bB9Vpx56elyg7NwDqsZ7Vdyn28VcTd/Jh+ZvBTunHxpptpzZEsRw3YTjjWqurAebTL
# DATA 8dtG6hk1+B9f/gsyNrmJK9d2lxXmdvRythBf8as3ijo3OdSbX+wUPo2jIT3L4EKJtPp4bckru9EwSnpKFNWv6sLEaVlxuAgA8YMh
# DATA VCYEB4DnGXq4PVdh8rpW7NjVghoP1yOTLTsUyZtc4FQSeT2roOdfWWcycstD40nD+RzjIBlD6tCxVs7Q4hY6ZM1W1JXOzLsocH0e
# DATA ujB5jH7GiqOEfV+HqR+iARdhGUyjPojmlCKcUsR6pQjrmKLTi3B6ESfWi1ipU3ohOhJ3p5O0AfCuLa3pKSO7EZW4ijJGl6FjL8aK
# DATA yLiPxYqZU67HpVS3Xt9vOi9zwQi9F5s31IK5Eq5foUevBlxWpJ/gZDnzkIyw97YaeY9T0jfBmCilV1Il/UpxmZR+2ZbSr5eKtpa+
# DATA X10tpW8ZNIg+R5wmJjSr4mqVldPP3Gzlmx3Eglo+x+xWuajtj9W6+hWOZ6V6/J01DrO2JMwF7X19gJHSzQcRbymjWJhBaDl0q/yi
# DATA ciZlQmHSwGnKlpt2fMxnQqac3k3HMx4KZQJyy7o8VyDn89p7GDe5xdtvTa9ezEvl4KNHA+2YuonMm7M/pXjPtFxW0hGkJ1OYgGcX
# DATA ifAO/HsidaOMFW3J28oZRmOmQxM6y+7PdPJsBkH4I3OLEuClKszaM5CcYT0NhhuwmINmEKzSoMmKzthUsEX+13JOmGRgZv6AkVCv
# DATA ULBvSw9BNgTsWL7Bsy9ukbUw3LzEzUuOmZdk7E83NXFTk+NnHE9V4g5jPCq4jgQyp5+q3L1hJiICPGDNJ9PWqPSChEWuIDjFmmNG
# DATA hConymmDQByXRghNizXMTy7m0AvYZmNjv4VHaxtgwtf8UITnQiHMwlWK9k2JoQqdmCkNM7ooe5LPpojmHv82TQ5pzB0y04sSKJ1F
# DATA TkGIZHqkB1oG0nN3kTzSgY568STeGwcjHqpHIQxpJe8bjVl6TJKYHfYmAWOV343Hoqyrxrp5uKkgki3LT1Ir5oiFQ+OODH3bgcIg
# DATA Y5ug6tjEd4/VqQOgyKEPd1v4aYKV6AU2XhQechAGWGoNvr11sY86bNWtjfy88SgpMEgBgQgnhiAMFf+JAT23WRBO4S+0JnGqrCcs
# DATA 26z2niqWFrps4RNYvXYg9XdNmm5jh/0wBrl1PlliJmS5sQuqiqYik1l4F+599WbkK5ltPRB8FbJBsoB/ALAXkcdacptl22DU5FCJ
# DATA hpIUMO/gvY2nicoPFXBE+XB7P446LEnNKm0AKEiW0gAVMzF2AKm1EZ90490py6f0HOu/EZqIcoDLpEzHGQvqGeHquCuzMOjQDQZx
# DATA Rxo3Co8vm7Ly9OG5uNuFT12XndawljLMeaNpiywU6znWn+NGGHRgAXljrsNSWWnsYngxv9IDiZ0GHbK0E2qT65J4H2hwBfeaYBCx
# DATA kghCmbyQeoYI2l7U3VFaR/R8d9rvHyreioopu3ESrqiS7kGGVMjKgtInHPRipY5IHSR2glIRj3toh1Jg6OPnEbVimD5/9rSjhTlb
# DATA emM1aGc6P9em80lZYU9ZHdre878eFvYAI4GGXbJRJfV9PS3s6qhJPxOSqscRJNJ9/5rldZ5QsaxC9nkzxeYVx5cixZT7jdW8Uai8
# DATA C42MIKkRiZg1cd92h4Yj3Yndeo+1S4QrRlMV1ieWSRO9j37HPW9EqeWM3gOS2UPY5UIjo3qT3iszE9i0sjs9hoUXQYrsUN10Pe6v
# DATA ap5iL8PORfXlqUWwzMG4FhMCV6whOS/oj8MCYxni0Rg1OglNMxMF58BMV2WbDRn2A9xFdm7G20o2N0SLbS10trR5Cik5NWVRcm3g
# DATA LqyzLdh6z5uVl2LNDsKWEr+2qWb/2+yb2b/nj/5+9gNTxr6dfT/7HdPF6NPR3x19OXtiE8aOvsaVRcDZ/43Ls9/Sw98wouwbj748
# DATA oYvf0uXvQSab/dbje/7AjLN/kvuOfqNAZk9AUqMXfE3//kaBzDg+TxCno38AA415Z7+b/UA/0P1/dGyzZ8WWlUaOhqfF13nJypA3
# DATA sQ5EczhRF+fJW0zBTdDqEUdq5R9AZZEZ8uI9ivfZyxOMU6+SRUJE81iLMntrPhoOZ2bbtGlHcdk0syUFc3FEM/GpJAsvV9fnb5cd
# DATA BObue2FCI1BbBmwupHNGm4l7SfT84VqRhT+mFjiw2UaFd+5cs9uepXeezgxMDeBFYwjpTPtM4Wgd4m+cplDuOVBPJIJi59y5+wHd
# DATA L5rmOc2p0PtdDMSE7Z99wIs9uthf4JltWDNX2ziLze5p0c02TIrjnDlr4LTWgMaanc4IeCGcWpdoAFzE+L/R8H+y0f8SB3+pnws5
# DATA YaHOnkoLugiy2UIimW5GWZUsRguMM1lW9qh6oqbeENBTznvrwYO793PqYKlaGeaS4T2jY7IfeGWHk4ERGk6JlKY0VmWpPQ86T/WY
# DATA uynezFQFj/IaymBZAwApi9rAnKVGQBZwNhqHHfhGskaBbQzkuJmis/BgYAzbyjxgqwAcKjEPBTnF8U/oNSndjJ0qyWHCRynVPS3H
# DATA N3N8M8c3u1C+2WZjzUYTnxMZyJdr8Z/G4D83e99hzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxh
# DATA zxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbs6mDPmpVmrXZa7Fm5W++2niHs2cL680boM85clXlMCRPaVqWUOSzm10rZXC8Ly0myvZHJ
# DATA uE4jrIbdOXxTuVGtCqprHt9UkSy24iHvlngI+yqNR3n+0FopjUZlHlu3jBdWs3hhfrNhGFQZQtpPKp2GXy8v1pxGhapOoyd1zkpe
# DATA UGs128FSftq65JWElHZByStZNK+Nk0cPnVvyysL4uqDkldXTJ0oePXSm5JVLpSvRSMrlxsU1knLNP0MjKTeKZ24kdvLOvZFkknfi
# DATA RoLknbWR2Mk790aSSd6JGwmSd9ZGUvUbV6KRVMuVi2skFIszNJJqvXbmRmIn79wbSSZ5J24kSN5ZG4mdvHNvJJnknbiRIHmnayQ2
# DATA sLXY8CrV6n6l1is3K/v5Sm2Q95s1r1LbLx8HUF3dCE5Dw2RL19Aw2Wi2aJjlVq3UqJ6GhlkMg65v0TDLtbBRMTTMVrvd6bQtGqZf
# DATA lZ8vloapNvPK7M5y9qhlN8PH5Ak7mei2U63Ja+xLtk1kQsX8dfGe+a0Ki0tmDV4yKzSwVUYWzTKhqgXztSHXePUs+5ieBS7fbJje
# DATA TbPJvXEwyKzRHZdc9cyS5fnFG/RK/UKeL96dehFX7ZCUF/lSROIKWAgESw2LqE9V7bLLBc1mEx6Yk8E72WO0JFXsNlzwPS9uF1rJ
# DATA /XS0TkfrdLROR+t0tE5H63S0TkfrdLROR+t0tE5H63S0znOgdS6iOfeilgIoYnUOpqeCY2oGFV257hcrjWq9djMzZ1GP8eFhPKYR
# DATA h2SYT0e4cs3Hk6XKTcXGfF0dY4d+wHDS6x8azhUjEikmVK/ewP7+7RJjEd+MXhWk4js4Zy6nlEf9aeJBsNlTL+JnVZRWPX/bK1V/
# DATA at6WCu3IvJTyYD9kVOc2xeFnWOPfWRaSzTK0zpk6QRgnCJMRhFk8dOzUYZw6zOnVYVYqKV+kaozurCEHIe0FxcVKDthowztvLAmZ
# DATA q6NjdhlAQxkqGfQhAxmrcPDVY0CC+slMN59kkG1wIywFCfoWR5BvKuo7DU5wNU3QDOdgCarPCJsFS0YYFHUSvO2/iV49DohoBWeS
# DATA Yl8zqaken5bSCZIh1gZ6AHhFxSTYfvf4+OrnTGTNBSumm2X6hjHVdhC3UwglQnIktVuo6xpF4XHVJQ0kBU+ml0zU68fFvLYm1ish
# DATA f6YL0FMmHg9VIT/z0L9lpD9jIYam90PPRHVMWB7cPDpGXge2ARdpMOA5AC/PsCCMmmu2aVLFatEMNcHeSJre5LyDHlU+Mg7He6EV
# DATA msrdbpf62tZ0DN8GnqPJ1TiEQlM00QI/yl8tM4+EZblZiYmq1KEYyKyDadezgncnHrBbjLq+nBLrGXaM/lMquqQmcx15IhgrXaTU
# DATA lkkhswOK13TMvlUlPrQBNfB5U4pxzBM3EVgxEXA2/wth85+UdHJVlCLtnRLrkSdvRjxiiloir0dDJG7Iqj3UtgbhWvbJ05OXfLbU
# DATA 1Y5Tl57b43ER4JNFAc3zhp8s0yFdCkDJlJ3eEiMVeRng7w3Y89pEWHoHq3quveNVMa2NoXFCuW9F/mNcZcSCgwCJiMZnMJEyV+bm
# DATA JjjM++m0W+MV33rw7js57879+zk1Dkt74WFBabkDYinzIhFaHEElNNBKqqzUSKVgZD+jJJ03aLAdN/BogmF7DVHxvnQGsuFtPSzy
# DATA thUJVYl1im5DCXSo5FE5dpwgSlgnBM0vHLahCDoMKX5KjzVHtZeqa08vs4k8a1aVdS2aM9uBHBN1LTgr1rSOtoIpssGtDhiG4s8Q
# DATA GCnMftG+ZwN6fKgkMVUsC95dzalBzHl1THdkgdcNov50vI5meU+CwcLVKp7lC2SB2/21s8GdDb7UBleVxHninSc+Y92tNN6vjn47
# DATA 12mM1CnOOfDEU2g88OKriRJs3It5kMyKj2sX+jz9bDoCTrDg/Rx7xA8NooXu6EzbEJEZYCw20sbG385EY7Z3NhZyT3ULpHni662X
# DATA teF3H8e8uWFDvyJRAGyZcai+4OXrxkqcSO89GeOjCHPjVW1x1pO9MY5pDKaG3Vt6wwcypndBbV5xy4cw2ZBK0eJmsWnceh3vvK7f
# DATA L4PRfDSUoaoMOGPx8Js6t15TmxO5Buc8DCtd6vtjKjPGflJVm3T4TjVG5DwZjHNaahucO2CKk56E21HRWhGPd4Mh1amObQuayNxO
# DATA JfDnfpco2Kabsb+oRMchxLt58UBbXsdH5OfReDKFojpLiVtxUAXMZh7XVpaU5z5lHPdNZN4fsaKKuYEqeThhlfQRD56UQf2+ruqJ
# DATA FZ/rqqCuq0q3gku/Hvt9X9t5ad6LyRd0BjTo61lOyvbRSuKK1J704mm/w+1SzNkhLD9sPMfUStTVpYALHtuXZAH348MBB0H2OXjW
# DATA AcThLRl6sOg/jVs8cCqJ+emQWYgqpHVA8GF8oPTKtekcTHo6+h+OWc6e6r3H4ibi7Ob1Fu03ZqczWeMUTKC9zeilqLPje/ADM1JT
# DATA GxdIKEAW9e08MQKpfggHOw3n4VDf21Gsx3RtcF1i3hVXtEpPIOL58Ksb977yrCNiej0j5Sr0wv5I9Wey4Gn1RSyDTwNlnIEqjMLg
# DATA EUpYekzUPaxZdsIBXmDPsBRYgUKR+SBj4dEK7KmZsmNs8LlZ/0T9jAYbMsSfL9v+iy8++eLj4dZLf/W8/0dZH/YfosOIhlNAVUeH
# DATA 5/4OrF3WKpW/UuvGc//6xWq19FfF9L+/Kvp+vVj7K694GRkwRZuj1//Vi/nfj3/843tTIUS0qQOJOjzOoFJsJbwXOc/Yj7SCeHfe
# DATA eZt6DV7mpPYd9zu8hE8PFCisl0QqhWzbPT5so79/Svah/hwnL/HohU6/H7U8dfkufdW3jM2DybSl/DP6Co5kYTjQ36dkurz00of3
# DATA bt+9+/o9bKDe2tp6ic/YvKQ2WHZlXzU7m7ZpMtkJb3STrR3ezYiTIVtg8F2nXvE6qL7X2/2IZjBbN1+SrdbdpIB8gJvv/uGwvY2H
# DATA ct4WzdcbW9YO1C12CuURej7Nra2dHe1fKoSPo8m2v3Pzpfl9n9mo8Tmyh+ohegP1jgdDfnMaUNhGbuW8j1Rklr/7k9xLnud9PpFT
# DATA JDd83u6QGwSPX512sffRr5UbldwjsjLvR3vDoH9j6/7bb/7N2++8s5VLJp0ovvHRFl2n4WErtzWKRvhHff/kix2VPWpjajge09Dz
# DATA y1/qjaoJB2hf4MVy2fi6OktkD/Fu5rSWfr6DsWASq2MVKv91NPjBV7igDvklOBiF1/9IDg8VouR+0A3fJrtoD4cUcHsB+XUHK9k7
# DATA uHPumveyV1x2+RaftlmaBn1FxfUAhsy2iu/8G+n+9NTWfFDeFy+hEr/0Ek2h4aZ8yHSj7WiYjGgUfiiFzpP/nRsoYmQBr6DjEmwA
# DATA /lBgayLBFGp7K7+1gx/64XBbHqSEVP0SruHJcVjAfgLeRrw93vrodv5/DvK/KOabDwvXb/yn/CfXtrIvxH/jAFO5nyNhr6P4t7fe
# DATA Hu7jtI/Vk/AzWzv8jBqId7mlZxKzoxMht3Bl2aaaP3mIk7oU04r3Mw8betU/6+PA4Xrh4zbZuolMJFUMYG+OO+gN0B8VePfDtnon
# DATA qs5D7K/e3tnJ5GlCMZ0EwzaqIj+e83B6wGSnurpD1c7zN8odNdVVGNNwrGKnr+/qeH5U/ER+0Ddiz7fcxIcSt97uULFsqcfD4X40
# DATA jocDtTfcvo+mc91oj+79/IsdufL6cF+OBNlJna8EQb5LNeCTz2uVL+hmE4sdXWmsrLFePpc91i87qvGcJZNwGloOuPBXTNal04iG
# DATA dg6kr1gsRr4/h6O3HMktsvPwtATDF8bzFx4Xi3OXdrfUnhW5lr5vebI+GCbTEYYrml1Y0VSJwn982vMhpUx6Ct4xuE2vyXn+znxi
# DATA lrfWh59YzfaTn9GTOLV6XMx0htvVh56zYsZZXqDhMRx21AFU016ng20UMm4p0GSDujc+54eyxzoEZQ8/jZIvVWsbNN/XrWgsa8I/
# DATA wdoSHBveQHG8Xovbj3C6Bv9Q5aMHx4c8fcrJfLnN9REnGVBw6JQFpkemf0EFiR1Y1PcqWh5sGcxpmd6nFoluCv0MLik984cPmiVD
# DATA MV1MegH2X0lzNb3fLkV2GPJFcWQp06XwIITtEowPX2NhwXh8yMJ20ePdLXrxMGhPcaDcjOTovGmq2tE3pxlIpfZQWTHcq5pbdrzr
# DATA 3pZd08wj2mceozuJkwIIYds6nByuvP/ww3vvv/fO33q/lG937r1++4H+8vr/dOednFeMgfQwYXLq6Oduh0NLX0Hd04FEnppbGAyy
# DATA tVGuqYES7bDwKRXctqoy17hppi+Z2AnnjFY8tV3LSixQgW1/lLkN/211uJagu5Sn8Ckv7l18NLleSHN9F4e9YF0W8FeFBqRe+Di3
# DATA GHQ+r6oEh677qxt42nzjtxlzWl5O0+x8ZxyPdm/D4loWbqKXaMg+3R3G9J6DPGa+EUAyiYRCJZdHyW1xj2YKcmdpgIglVRE8qW1e
# DATA HYpuNfgOM0UP+PgZX5SBnQ32kxycBZPpOHwoWyh3H4yn6uC1/ijW5265mJN1U76+ky1Iq8WoQtVGFPxUo+3s7ZsNVzrMuR5wZQvd
# DATA rJtkS8yL2Cc2sXtJsS+URT9fH63qx0aZZHowmQTtnh3XTxZLbdl/m+a5vzbT1cm8rIG9eX5/3Pncz1XFMmAbGnbncLKtvik7+cYJ
# DATA 8taaZEqkFrKX5QDSl5hfu9jy0Z/rHijaJmMXo7GmiMYDKR8axtphtng8yaZd6+nXXv/5ex+8886xJUdP0ixp2ZNpeVV1cb0BAYcd
# DATA NQPASLStqjFPitBz6xl24fZ4j736d/kXVXRyG87yPQzU7zQHyCujm9Kk915YFWPVM2zCL32CboMtph7kf/BooiKR6bD53MZ2OpnB
# DATA fQUVn5wn33iCoazZx8Bweq/zPxBiNQH9RI3411971eNpZ8JoUNXV2g7rgvc+Bu3AY3SPh91LQ3gp2x6NT8GIjJo5Q+Q+O/dfxyxs
# DATA 670Y+7jTGtk2PvQWX+9G40HY2UIZUUV7+BDmwEOy33a9rYcPUWIPH25JpKX4rqgrcYxT7IPwItx+m/n/SvVS0ffn/H/0d9X5/y7j
# DATA v5/86Po0GV9vRcPrZDp4o8NJLx6WX/rxj3/Mwh3Cq8XiiyyMYY0BK75YrohHoYbe6g1c97QZ5fFsq9+nbmGNVxDLFLWK/oY9Tfpz
# DATA L0jgG9RfI+iDjS0n4On9ibKCaL72ppOob77xHMJ8S/qrvZCUH8YhGYxtf+S8f3LSGwsMz1yg9pZxXnLsp+M+RV46UZ0EusbzQOpj
# DATA eB3Fk4n8VLJdRs90IFUjBOX3bbuvg3VN0x+vdchFZAqGjXasqIzDT0O1FIi8kQlowuWm3/vBaG8cdMKfQ/hAv3gxLmaIomySkQsb
# DATA yrZpmpSkniPpaZckRN+mHmUZHxSpfk4Gf8txwxMevsNy3vAkFBtEt3hD1daODk8mGSN2myoPADb87MpMRt4xwcGYiZ5LcdB6pis/
# DATA FaLkYXI4wH6Zbcuu5GRuzf7P2Tfe7A+zJ7O/zL49+uron2e/pc/fzP7sHf0dffjj7E/e0T/Mvjn6kq79wTv6avbt7M90yw+zP9Ht
# DATA +OGr2XdHXx/9V/qJn/4Tvt7wMI+AZS8xUMOjio6ceywMYNRvy5dE2YA8n30Y25YfL53uan9Jd5VPJCTTQ/K5Mx2MEv1bOMQ658Mg
# DATA aUeR2CfYcoaxdrekJ2vik+nkeHLM6k5qwjt4hO5jZGa5hXSaS6YFxX43k6Il9sPcFBMvoaklopUtcCzNH2AGucuzx1VTT4TU7lEN
# DATA 2FaTUERzGG/vSLXYWT1PRS4u/bnbn0KJZuE12KY8/5b0rhjLCwwi06JVUs62z4fu4Qz9ERkXNEPLpsRM+R92O9aMPpOfalp/7zV7
# DATA Wv/a2/dev/Pg/Xt/m43ywjQ7kw77bdnnltrg6lnGxC95duEZSSxaXoErcMKZsrNQdtMht0H+UTVwWVtWDirjFod3SimywQVVXuHw
# DATA 3n7lRuo8+yTzLf/J58Vczf/C+n3nlY8LO9fUhU8+L+VqZcyD7Fdb3cJ/n31Hzf9/UCP/FTqI31OL/zN1Ad97s3/nnmD2F+oSfqAf
# DATA f6Ab0Rs8ydE1uvIlXXvizb7FHV/T52+NG5u7QnEU9iGHsq0zgQYqsyPyIYYP3XrhMrOyUk3p5nyXKuCPtrBjNLlx/Tr6HpWvJgA0
# DATA 9evBKLpO79r6ZHk+F6vFhWz4X2e/R9dHvdwTdH7UIUryKKWUJ9xlUvq/xW/oEP+RM+PPyC/6Ovt+9j11id8YXzdNU9kPnPGW/v/s
# DATA vXtzW8eVL3r+5qfYdnJnAxIAPiXLUGCHkmibYz14ScqeDMWgQGKTRAwCCDYgiUNjyoknk5wbV1KZSt26NVUzc1L3fgBFsSaKYztf
# DATA wfoK55PcXo/uXv3YAKjYmXPvTM4Zi9i7dz9Xr169Hr9VSR199nLynQbroLF4GX6vzFof6M1zWJ3n0DC0/xS6+WTe7lsWT2fBi1++
# DATA +DGwdbN4rCMQGmzUvpAGGzsq9XsjxOjBf4PLuRonvWAicCw+Zg293eNUuXetvi+r07N1Rhd4qauNLeVLL+QfxNVeY/34W3Lv+4v7
# DATA l8sltRkX7d6rNf++qp5eKi++mbKyN1CPU4XgxtcDUKdjVCar2T1Pa3Cxr9XSCXkA21f4yd7KvqYkNWvlGUP3x1t3tjYRD0Z+VC3t
# DATA JPgdbOYXv/rq84rlAHq3485/ogo/gYpUMcUZvnoKPID5g6pcz/UfX3yiKOxLIE+gXPX7l2JWCcgwtpNprMv7sJP1uOUUwpedHhPq
# DATA 9EmYsRdwQv6otpZa8gQH9XsWdlSPX3yipBzZY1ZEsaEBkA0lt6O3MTZHw7oYp7vQ1jfLOn24PBTguqQCnMGJsTT8QnuWKgKbEQmT
# DATA VwC+MgwWaFmRJTxH84cqhv82GiGHPtIvuXAeHkq/oWG8+Diyal+8+FjNCZIxHEufIm19Qvs2fn7h6XTdeafIWE3YM5pIqDog2Ref
# DATA JFQCHhpK4OXGbsdWW91SS6P+B1nPXd9iA7ZiFw9q038rriCr9EV66vnHwNnVyNa3Nqt2M85BEDyiUrq+tdXcure921hdWl560Nve
# DATA uHN3/f319zaaW+t3N24372/fbnAaG5SOH7UeZvVVwH3opc4uTO2XqjPN3XvvbtxFYwUOgkTxzbu7G9t31283//r93ebOxs3tjV0s
# DATA wvffGhZtnmSPS6sgvbv1P+jtbt/f2W1ubd/7m+81lh/07qxv/+2N9bvN2xtvr9/8XvP25t13mxt312/c3rjVQKxZNNTQasHN1ZfC
# DATA YiuEunrWIMP9hqFttYCGhzeoDFmqUL+uXrmyeiVYon8j3mmZDZHmi58ThSkKVnXBS/reXRTbgO49OQSjOm+eUbBEuGeICYTFlSnS
# DATA oKIoOBBVl0FI+EwRzheq38+A53z+4pcsDPKbJ1rXEhH8uL/CxFeyFvq6K2qcT0JjuSk8zUUAV2Nv35HPwfQdN3ujCfvQwNNNM2Tb
# DATA 7u2pr/YRzA6/K2T52q21yca2krCtDbJsmKs7zsNsOOyoO32aWl0IoUii6kNbbvvgWdw5pMACxK8wPrOahyYHGTgQkxYEhRRQBzf8
# DATA WQOn13Dm7lI7d8CKZgRSqgBOZPVN6t54uN+oXTM/XgnLBifX75HJqnNJUY7iOc+I5H/11a+Rs8Ij4LXAij8FVYTaCkoAgUqruvSL
# DATA Xzis2jmOcRGoD/iU5y8P54FHvJONwISeRyYjJ1piSuTNpCsMz+UEhcYvUK75A3QOpAfvUPmCBwT/qN/sBwBiJuwjteGVfKEOOPhI
# DATA VQenFUzYM7sk8Xlnt47ivs0z83wUfKb68gs6N7gTwbDoBPYXgEVx3YkyUM5ycFHrgcarA6i7pqDiY8El3hB1w2gUS3G+sZfeWt9d
# DATA v7G+swGnUbpfrulvpVGm9G52hjq7ShJoH732jHWVV1y/ih60aq2ATP+IKwesG5nhMxJAQEaDh1aWpgVVkqVinb9PnI5b2Yr7of80
# DATA 12Vz8cBbpGCQwEtg/ZGnONsUnhi/K1wRbxfgY66CnkAgTiZ3wza5k6hynRwnBLRznlcD2ZysUVobm8HSlhW3dVcNT2xfGAsplJQ0
# DATA jZZ9GFVJlJ9/z5ZrHULyDAysOL2FO6ZwSGg87HYQ/kfNPv6pl4YCsOAJdlj3nnq2Th/pg6nsqTHxM1JjTmKNgXETVHElf9rQpyst
# DATA 17p0xYb7n+6Pe2ixHYL6TQ4Xon+YJkBXJYajnuNg0s2tdaoALqJvd/sHre7m1sOr+qHXazU4Q8Pqcz1jLN2bx7pL4cQzhQNUOQf0
# DATA spIRkhKUyzgdmrykYhkvMFCkNu4pobt0SVdEtgHw8YIjjfcPKoyxuORdXBMqEoqVQXYXxw8rZJI/IsWYuid8hkrz59HjAV/QKXBd
# DATA y1FPkcV+gtc7ySES0k88E1o1cSA4217PSOyQ4Bl4+RMaOqim4lcgvxadDgXcTZwDuluS03K3X5rRup1V5aiAmbZncBcUB1ct+erX
# DATA dPI+xa7/DF/8gcf6e17VP+BK4P3lJtwwzLjubuy+f2/7XU9eik2xTtfR5/Hy7xydK0tcvAy+syQ4HpII3ZQnnifYs1Cc43EVtGRl
# DATA ltBgAhFZ5eALEtALP0L/2PpC4DV0PnG4t9EKRkTt0KsVSxPrC/kAr/0/JXgPp+vpM2PIla6fjsrG3KJQkvoI77zPk3c3vtd4b/32
# DATA /Q2tJ1EPPE8dvAmY/NfyUkD6Soihx/y6cDGIOhupGqYMI9rzL9DI9ikKW1+SVuJHeFEXlyvWzZI2By5ef0jnuJSgq6seDbE7x23M
# DATA va/Ynk6dYO+aqv78P/jah9pSmlqxXvjUG4D6+ifm4q096lXPpOFUx1RYg+rCVL9ox3ubL9+ua7u4yYKQC9P4e2RxP9U6ooCPET+G
# DATA MX1JQ1eD+mXkVmu3LVjKmvlJa+XKVTmaducYohkb2kOgxkXK1stW2IXREpYOD+J2QNhkhyfj3gewyVCM7rZOD9qturboYS4GEXdQ
# DATA riQHqa9Ppx7VKEa5hPU54+L3J9lj+svYaigStQkDUUeq9dzly3u/Pwq9etlq1qVkJcTyBiS3os4WnJphJGAPxjN6ACZr+ED9hBNs
# DATA YC2JO++sq5nbuX9nx3Jd0DIOHCv3HBEipEGjmsu2M9jNuRQgSDTWSI7WEyT0p7RHiaDURjCHNZliYbiLchwQDUE+xA75lC+nSZJe
# DATA ph5eRod/r5d6TR4iGkGTlsbOe4VOkR4Yu1OKjpu9TOggrgUpc78Y9h+hKBj0XXoxlEltgo7QUuouNJWodWhVj9D3tZwkJW91yuC+
# DATA 139UbCjRZgAU46HbUYmmcOU0k/pSyDB4XLDa+MVP4AT5WHGtzwW7xaSMDZzBxZgdAq3AMVLUL5is1dOAWQCBaztHdCz/7PeSJTTq
# DATA JSj6p1FhkXpFjA6nEQVsPTbNFRj0Sp331lu8RnHYNXC7YC/hUeY/1K7euXnCso1T0EgrhmRR7URUK6UO6gd2MdUKMHT50EbWrlMJ
# DATA Oh+ASsvf0fd7H/QgWt/AvvIXqRdcxOP+TsMnMUFeqGrXi+GuADzSK0Bnua80wUnTJx3tr3Aey/HpwZFxjD58gndDMZTi4d9FuBN4
# DATA xR2geUjd5dbnQ6qTw1chd8Sw1CGG2UHuDWgNGE+DFe3p5UWEuXS/XI5XKYbrUUjZ3teiX+JRoBUF0IM9GTLC0wZ0dtRRPRuiCy9X
# DATA vU/Rn9Aqsn3trmGD57hLPAbulrMS5psiqpzyrWCJvc4RiQRiIub50p8N0HHscRaRlAxxmJYGLyHUyB4lHaHRU3kcQ9ZO9x3uqj8g
# DATA OgLiQFXQdp/yB/oyhDtsjONFEqgO+QOPdufbUP8PH6jMkv9Bca7fKaFYXZVf/KPlYqSqVMwc78pKOlPXURBNAz6OPNBwSBKd3SvW
# DATA wDkFXRMIc3s8KN0gMsnSWwd5vwv51MQE8Zem3kV4sDDXIaEk8n73IWYKypvDrNsadR5mzVFfxkmBIOCURZNqGGrliPRVI61Mked/
# DATA zgKxdQAkIf4pWFhxZlGRAdZ7vIx/9Ts4d+jW8gTn+6kwI+rB6k2DzCo8Dmd3GI+uX6q61W0d7/g/AnZa3GFXTHfnaoEpoJeNR8MW
# DATA AEkQJWiNhJJrDZYMoAjB/FvbDKAJHvcgxJfyKHVbZ9kwTyCTa9I6GgGOeb+HCWTRT/Q6g7VQEDqhrZiGjKUm5mBj+Zs+MfV3tbPW
# DATA aVcepfYFPaewkGrhd4Xv1ev9kIgtss5iYvTq/kYoXOKI72lUv8qtuftSLIS9BgrKQl0irtCM2gMPQV59DAVRHfXCtxV/uubGb+O4
# DATA 7H0UNtx5qtGT0npyPrGaEG1zuLczzeTg9gK9U/2Z5deFku0TlGif4+4Eqda4uWudH0obsE1+wo4in4Oa4akx8rCB4mkBvyVLG13f
# DATA P0WdG6ktkRc/cxQRrieMXayYXZRBi/TOC+6RLJXFryji8KRy007OBefmwOdb7AjHTibfShjVlnCZGGio06uis6uZXsb2Uvf5hwSi
# DATA 1O+2DWoTktOCf6bOcsKOXlJAqEe1wz+AQvnFj3UHqsHdkqLvtTyhW2UXart/eUaxkJ68iLi5l5o5B3ua5Zw8KmrNKQWyJsiGtjHX
# DATA K8KiDhh5BP0jVlfnnw3n2CmeC61qELxUy0ReD2zTxou+kP2Q5ASPpdhklYSOci2UtOpzRCdqMjbiNvqbIIyFI+YVK0tnOGoUTpnx
# DATA UtZI1GZvuS37g9Dlo9KMfBm/9uoSeFOhluiNP18XuQSHg5zj5uuupek5ajcw/5I6GxDHOyvpIA0RyNm1WANsQjLqY712oPqH65C0
# DATA Np3jCXbEwlwlaQKYglbvTHBSoFiBTurXasS/RdMHGY2eaDfVJBSfnobaKJ0Q1CVes7nnuARg1CdZaTW5QAB/4U1A7g77bZR03Ndx
# DATA 4rFlcKb01g67HFWmbNnhi2uw7jAFS+pYH/wkI6BtgtEen0qdkJxJZK2ia64xXhecxTrn7zH7/ADAYUvN3IkSNW09spPDzmkLfaiL
# DATA BSzRPS7u3RB1JWxJnE6/LzHrgG3Y6iVjVs7o4xaZrusloBm67DPl7vGX242Pos1Iz+TgiiOmgOzcyCX+x969XnFk5Lju+YGIHhI7
# DATA xAAArKL/ndsQ6aZt+1oLfvferY3mzu767oaJh9nc2MEdy0wU4YHghOXO2HGhkr2Iuc5YHsrb5KYCTq2WOOB82hyK9ODYp42Nyjdf
# DATA ijgxDpc57eQAVu1GhZGqL48bGPl7cyHx+AbHKsFEevYY7pUGhTHReNIOEk4dqfWjg2/gDPxVstR/7bXX7I3YzLIMEN/OCEWCkYOz
# DATA h53+OE8276y/vVFJxjklRgB/wEeZSBfdG7HuT22WAaBhihoJ6S754bg/aiU/UCQBBzsu5COMCx9mamrHGUafdxC1CLJ3tfkWi2EZ
# DATA 44ENN+dgRGIBFW/noTvhvrtH9f3MLSm1g+5k4k16/hugPkjxK7WY3LOiBcJyleDOZnxou61ek4AlQa/cZGm+REOr0CxDzP/hSQfT
# DATA wAtXTsYcYYbQbgBJa8UB/xAqyiZViS+kWoFuDzbXhPagMiGvahsCFQhW86gDOG24po9aw7bVJ4Dtt1glTGp1DDbh4UwrFwge/4Qu
# DATA GFLh80eyjlKk2BNt5E1QSnumLp8fk2eMpyVCPxGrHv9FgU+hZ/HlydZIWA6EXAwpTvFhSvYMTDj/EGCxPnzw7Qg0nPSed5xLSLUI
# DATA /Xr+1e/Jig1KKCVRoyHp48hU8IUFLt4YQRIb2kMKTMZ872ap+GHh6Pm9O/6Yl/rl0pv1BzX6s3y+XKFgP/p6nkFr909yRvoRmi/i
# DATA QyUzUzg+TVtNO1CX3IKxBl+wv6F7RIST4n/3krPjV1Oe16BIZh45U67Tb0T6ZuwSdFojAz57zCSK5ypptwQeDeoePyghKJjjll5T
# DATA RxLEQe0t7SeXkrXyXn3NE9Og4mBWYE/Qm6nj+w17RcA1+wmSMC83xxuZkYHe6FPSJvHAwfdjmgXyOuntgVP8u+EYiqR+QpvJ8UL+
# DATA lBX7zykgnTS+mrIsFnTubh/5hgurI7DpfeCSYeQbnWXHL8rP1+UXlaAFa03y6VQUEj4rmHtA9pA5mVMnYxOpd65rZ+/Mb4WdJafs
# DATA ABsU7NrcAX7P+kMYV02nG177aPhTU+MUMjdX/1N/4/ozZyflAoOUfQ2Wwq/KR8ekBRWLMX9b/K1xO4Jp0M/MDIhC4ZCEH3JApbGW
# DATA LuCX4ng3UKz2P6IO8UcUm+nxp8CA88zEE/qci3IrQH8xQYez/eDJDolXAFXsbh7nJdm+WRIjpzUlE1FBI6Chd7fVpHZ6erb83SLf
# DATA mUrVc9PLglkO5vNf1fzQFBjv1z9iYOFvg0iOL5ElfYz//fFXT1nGuehcDgboVbFHyU7YN73RsD1Hx73A5s0U4USyA/1RhZb8+Lch
# DATA bEFxhdTG3wRz8z/UkH6LwZVPXvzixX9n5q3nR4c0RLVuf6K4FlUBSw3gOv1jpNiPVU3PQjHqMxPzwgAvjYKoMXax39rigEEBLsuC
# DATA wuqK1j9TVah2Xlt6/aqelcMTohtsh/zryO72AJHVHqDXCsKp7oez8k/OiAuIIqrNfo4nHzoj4gMxhiK9PbtYTFHOG9134SWKvSOd
# DATA uLqo68Z+FJaAlJGouV+RnI9d0mboLP9FROn6Iraely+Yzj4K9JgB69KqTKPb0pkBeOz03Bk+dqwS3I7ybAOcfLcQTbJcNtZ/lM9A
# DATA FAOn6RqAHn2QneWlvUtcDzexLz+pZY9HoAqez76sffmk+t2zXpiLNNReD9zN5jauz3FwhKrjeKCd6anWe5+TaQTdUMn6Bx5hpMyv
# DATA R3zdgs4bD2XN8iHVO06EY39Oa4oPpHZudKomCrvxL9lAofRXOXa2GFcj17/W7gsqTZ9qlFLCoHZnVfsrk5yOxUlpOcUDn0Zs3e7n
# DATA An++iOUHF9SA7RbaeBGrJbrIU1xgTGdxlaTVVzq4WM8YGqyzklabIz214pTv7j5qtPzN7gS7A5QMBUEt1ge8aL4cj7Nval8o/sGu
# DATA mIA9V2tn2QD+YEWV8BS0AhWc7GlFc3mOFgft8CuN4GGRK06Bf8AvtZP8F2hWg8MdkSkSiJVSc/Y7cMbBcFEbIv7iY320S4wEIQxG
# DATA nGDiUpve/A09K3t2g+/j2C1oRXxrcfEgKMYNQJGiyufGLFF02jvidhGtZEdHGSoIVedLWnM4i13NMyJT8bQxFet74Mcf9HhQzjM+
# DATA rIWrb+8WT4qGi6DVsLamezRAeu7EWYchSFQoiEFy6oWxliLR+y5D5+IeIoAznVSEetfpW6tNjdcCjJoZhdKmkoCrkIowjQebNhp4
# DATA RSlk3he4dqCK5HOKSAFis9FOHKnGITcxUA8BIxzuO82wXPqK+lINM0X/HRBAgXi9FeXsGTqilBfju7gYe0v7taFBK8In1WWDX1TX
# DATA ZeRyiLYQDUn9Gh0PCUhc//1DhkNvd/CxWlNIBgCY4EpGeYyOcq12G58ogSw76nyQRq2TX/1b4c6Fzf4zRf0gmP4UY7XU+nxGUaBa
# DATA Q5XQDnoOGwW3CAagQTkE0/oIPSh/Ie9MH4uF4XXY4wmESC78yy9QG/QHpfRg3OlCIg00Igibz+5JJ2cWAjghYELoI1wduDhhcgDj
# DATA 4gGvh4N+l0zccGJqWUHUN4R8qFkP6IOAidkGBXkFeqpHAMHZheAdVWEPEx+Y+DGAK1YHYi0coYT4h3GeX7oUC3j0pS+bgALOUHFd
# DATA qvPlzYASpqDfT7/9bR2bbEhUnjIxrivPD6PtgE4Js5TsYlgx3uT3Y33mVCCqLMFcyXrYyZQ+c+NmUTFOJ4VQh5NYoHsX+27BDagX
# DATA cnLY6TBUXnOuwqM3yhiKJ2rKWoZnhFP4f7ETwqxd4Zwbk+MQuaMuuXl3Z3f97s2N5u73tjZgWYGbqR2CjIxwevsEtn94krXH3WyY
# DATA TnytIf2vdNDvd2eQHnNhkoSd+dT8udFIiqowPKhc0AEx82o+WDcKLalfYhPSLqS2NOGXncOW5wn0CF/jsWuEHBtb+4QMeL9HnLpn
# DATA Six9zuHBjvfU9MOXYG1xW1xO0uuhbSTUujrBo2QmM860T4vNqMZ/3ViDXRetkB/UReYblCkj3MWj4a45sh0itvozIV/CF462DB7M
# DATA rSqbLXh+GRM8n8UxadDM/BnH6M8Qrqew7lnsfwYjp6vYYbdFdzGnxamsQc2o+U4ydMwTyy9ie+gVBMKJiy3T5+ipc2PRYIYiiiK0
# DATA zVvT7u9gbSLAFdc1gX/Ot2I0Dn6hpR6w/BEw3wUp3qP6c3ca6wnym9jhP3EDKdzLMd5yJZapiZ8CRtfQDhyhea9B2vBKInWjjT28
# DATA zJPqr7xvXloVYkMWEJmnInK38EFGeDtAVw8Mj/LLXSh2X5Vi2aCw4BYxekI6sfrOgrr8LV/wxZaR7r17p+39TPM7Rv1em1TN32uT
# DATA 6pr5sapeXHu9dbDvPNF/L5OfnGkszmYI1WMqzGcYGPEkudj58AzZ/xNyjPgp4KFoVwCLp/5JECGxV7AAIAjbYcnQiXPjKVFPliF6
# DATA x6j/677fKMoS5LnJGiemQTfTiwnoBCco87f6mDRrqJiyqizKEAUOXnWtZ9HRvuoJjQq6xbsWSvGfFfes3rGeV9GtMNG+WDO1+KgJ
# DATA 11C6BhIFfwZBHYWWEAHEixfNmC++dNsk9Mdrk1364+rkb9lB/4GObcZuwSXXAwA3yXhCfXYknFWHZfkB037UVzzYq+ApfEvxr0Hz
# DATA NqY1gFW2Hfcgkdwj3QE7+hJOFKPPQEewmCGnrs4DdXf+LR4P+vjAfcX6V4tJXa3KAJ8QSqhwhW33wVdG5lbKIwppd+KDAMLc4nw8
# DATA 5DQjMYdBcCS0JAm/PG8nBCbBCE7zLvch1+b0xCuMlPkTOO+Ala3wyI1rsUOTI3RyVjhQSZSkoewXfRL4SrvGBjMjhwFAJSuxvVZc
# DATA ZXbhywgA6zwT9CUF0KBTFwtLn0nN9hSztXRS37tEHbNcV8kMl+xgmeuiXSkMvxR+60H0kcm+WmxIsPETIQYQ7AiuYkYAjosNpP0Z
# DATA PMsIeTqwiySb+cn2D5Oqz+Dfcd6Ap3QOT1kA9hd7CsUtk3CCEBGi3gR0n3ZGRVuSzR9NF2Ro+i5+2S0xT6wF1uFFWWiDcyRwLSCg
# DATA +txxs3HSIUt1EK0ZBnlQp4SlHx9YSz/9nJ81zTLvPzXci6DmCqnDQdWxbuk4Ua5D+mwbeqH/uMzAE7qO2xKWuDwWZaLNdcwrEZsj
# DATA /6DYx1QqMb3RLZwiT/ta93ra6ikJvJ2A2kPkjWOnfWoEXBchmTn8q93IpWt4THKf02PwQsjkmmr4lxIgIHn7RZzYhKBNjy6CYf4X
# DATA 3LmscdeAZSx0u7ZYe0Bp6iywtQomSq7nT9HLljDUyNN4CsucPmu0q8z9BCoInfGEYBKT3oMc3NLlzncz845kx9l23xF8dS0X8E4H
# DATA oGR0sGdcCLjE+Rq82XQS60TMxkzL5uiI4LP9b8jAEQHMV3wH99Ikxvm0A4DGhM+g+qwJgVxNYk86kKvEwS7ArC4Ueu8ijdE/DsxY
# DATA z8KHQxtmQ+j2XPwU3gx+1B7J3NQbCsDnamyMaRFEUrjlqcwsCVaXsnL3vgVP0rL6/EGbQTSdCaHDWYnEbPoAVD5CkB36LJQgATrw
# DATA TXY4CDKdg3UGiETqRuVKJi4fDQYdGe7U7amXVboe7xcJVyEhzhc6+p81bLSYZihslJXbLaSHbgaW4v6jHqRs7LUG+Ul/FBq/JeZz
# DATA +rDfHZ/q48a6U43OBqBiSg86vTaay6jTdZlvEAz9tE71xB0aC20vFbpO/NZ+ChLhS+niEtfTtu6yH+OAi+WQJuseiUqNHP0xcdlG
# DATA NAzeuyb6Qeo0vHkYjd3JZcGlDZron6sp9zsSwxWkX2VxZGlMUvqlj8HmmLKA6iAo7Us5zLpZK884Z3V9YabjpQcu+0aythRoGs3d
# DATA uqcId9g5NA6hag/3H2aUR1IRNinuuQu+G+j0zDOvT2zkGv400WvcZrm4VzrejCLMTGwZf+hEl7m6L/jsclJaqpSTS0lpLanyxU89
# DATA LwcTjbaUkgyunBnD6YdtBkNI2dOlYgdjHFO0n0zgabTguio52M6j1jEiknIdtaEAd66nnnCrMZTBo4mSWanP6yGQMlcWdNVSw+x1
# DATA XChETE1LaH3mui6rusqqimrpYfC4/Ca+eLPeOm1fXfuwNTy9uqYe4jlx7IEy2dnRyKMGJN/qiyoCazV46a//eEBAxCVbuZsN1z6X
# DATA qf9K6fHJ4bDW6ds8Uovk1WV+hbTGx0aTAdStN6cRp0zTdqCIUtHwCTbmI2EhcXExTLdDF7YFz2fm3HqcGR80/KM6GPYfn3k/q3Sp
# DATA H0oHNeHeFrq6WQ83cnqbBNRo0cTm9qoBBwuMRp3PESPugCM82x1MGaw76rqBhm8XsXWaf0cwPoIKAUuxlZRYXa715pqMjBQFr/Bf
# DATA 1ywmi0X6EOtYJdrbaEmvKTinlETj9NLp20RuGnmlphFDhg74g+6glNmFJ5G3SSsHBz3/BMx9SAOSlGzsNP/m40kAHeSNUtlJOt0U
# DATA cLThSevWKzN1NG0+7+LvTPv6qLboH0biFh1gJBEr9opGApSRi4RyT3eAN0oE0xMzz1aRa3oSeSenMA7ZwEfC8AMGx7B+/Y+rll55
# DATA lvyMVWKLUhWBV7iDKgx7kcqFdihJYb4foD92La7LuowBTFydgomJfWhKpUYwsdx80On1wB4dJSlm7XZaHcbOB/wcJ1fBIDnOay+G
# DATA 36B7tj/PaM2b+eJi5Rr7sfCqYGE8PHymwY7lm0Jo5VJxbK90D9FPy/oI5GGo6wphhgcVO73uzD7Rcxv6QGOXR/wk1OJhy/WIw/pc
# DATA BFPYajlCRRenpOlbhvrnR1nNSTlH5MtG/NrJmCg0mm3wBO9GMuJxVkDf1dZ60NKHVPh23C+XpSUpRaix1sgdoab1OLkTBx73OtLW
# DATA 27LvHhqpz5aNhDQlmjJ0hLhHHfEEZt6S+oR5zlRQd2dlk0hDneUsYdW565NQKJ0jvmIuco11wJnYC9Gl1xfsfRe3sVyD/vAYE5VY
# DATA +qrRLcwFdZlO6qbuTuSirl+WQ7d3f4tcaHtQyGfFopWdKALqVdhNXl/Kgfk5E1MKh1EJpJBQmEoddBTKiMMgKM/QpfKJkvtICeEK
# DATA iKVwUJVAsgmFNbc91zsBY/Y/wxZRliqKeqUZ8ujCeBrM0qjwvwFOl67B93nVz9/gsYRBUsNWR63IfWr2PWoVsZTZ9dXFk5E+2jqb
# DATA PWRt++/kaFyPu7o+we9oCtSHFXZOQuOSfkuU4rkbaAhjaQA2Xka+jcUgMJnpqlhDTUwlNdUaEzOOLH7tphFYLPut0QUDU5VV6i7a
# DATA kkroPHHwri8G71uIKd/SYZNxrWkUtYA94Am24BtAJUg9B44LoS9Q5wIsj6ifhcEL6nZLnntP4OUwE1Yf3HOCGNYXv4BINp1M3mLM
# DATA 0huBwmQNPkxsRWgKnmNJ/UKYpNKUjsldvkk/TURhBJgGAvXWkXKU1I7MBeNcnVcHZ0nWGnY7KGMxL87pjM5abVFdH9EeB+oO3xox
# DATA gmNHVd45zdRXpyAd5yetdv+RizdbC2EWXL/Rxf9Ir9HFGT6jps//S7qMzkFzZgDsNGoXwfMZXYx5jLqwpBKahF1I3d1Q0wHCbl31
# DATA COyuC28Qc9OqB9AN9lohNxL7JPd76g7W9TM8xEjD0RboD93+2PqKe0TLH9afEANGFG84qD1IJXJaEbkOdFyKYcoQj8IBuf9u/ARF
# DATA UPWXTq62X9Kzi1GFGd9LI70wQ48Yul2BIZIYSvguTgF40Aei6xQbPIUzJEQSkkXlY1vYVhCr9S8JHMHHOxyCmgEWA4i5mgEaiuuG
# DATA FEV1ItL5UmDiFMOnTAGCcCMAn7kD8GW/ehQewhHvop4QyKGnlvDwRMSF3d7gwqZiid78xqJlvOZKdqcVKaUFbAXVFJOVbV/9xM8x
# DATA jCbjGXUJd57GaHqp/CFTcod4HuXaiW8KS7uO4F+UN06df79XT/+g4+e+JBnMA9LERxYp10n64XsM99rZ44qRBDM0DbYMQvVM2JxY
# DATA Npw3kmuXIAcO/meKY7iFjUKX7+cvfqZzwP6WxqoeuOlr0QUHjDcRlBydO6Pu9rKS6HQU9SRMmcEZ6mASoOQpWVSW+leXliaFA/dQ
# DATA O1SftEoUUby9KZGg3pWEvCkagQN+OeJHHM2pUdHpqYpTTciIF1xyo99QNUmnCU2ms11Tjtj1hCucTHOlkJJoU59LFpCOziWRCRTx
# DATA 05W423BSZczkedqBK2bWQC9KYQmoW6YgjBT1mCMf2EtN/Bz/RaTgRIsVeFNaWX7DsGR1OwNpPk+A1ySQ3utM30oJjbw1BGUj5kwl
# DATA NHesVNQFs19LNjCBGAgL6rMcQd/RE6zbZkjrAQB2YCMsUaBH96gWh1kP5a1Z3u1yL8TlUEbQ/lpuXP5ty5dVNeJ/OSgRQv3P759v
# DATA ZKmvzT8p7vUvQow5/dcG/qOozUmb7iS+kjssXq277wQjAKWYvof3Rh6IkBBbJEwBajQIxsAdFqm02p0cb78lgW0vdJuGoTCmvZZ2
# DATA gZglmr2xF8TNCyKmK2JDYHlytgnBqPw9N9ALWR4MT6JGWbnCZYIj/p/DDOEIcep5oXOoGM8/euQ7kNpeGJQ6FX9sE9sXycu/MFoX
# DATA 7GoT9lKJf/AJ0B9+QKDVrrJwfvNJjasADZ9FcIpqBLmkow40HeAepItpgS+/yHqf4MwRrNLzwiRfhRJTtWqPuQIEVHiwb8zc/IDl
# DATA 0jnnhQ6DJp2ZPrRVxW8YtlZJT8ZiMhBT6GcaR+7rqCzpsQCipsCVsq/om56s3JlihOZ1wGafJUIFOHuKI6oUwtWIQ/LOl8uZx1sA
# DATA l6G3onkt0XHjOiWtCAoHK6uGlBO2ruuBfC6hjeHS+RHu55+LwBlOAOFpQ1E36fSYWmi+u/G9yDb4v+MNPyNVM+S2pSbVNVLW42gG
# DATA zhEq6LTFsABSDBJcO5ADmTLJP5l4aF2zFQ8mwHNTZsxbxxWgnhinO3sZJLdk+nsv3WwrIcyt2Ll/19WWoTr2UeofDVsCKWBvfzIl
# DATA +3XdPePhZt/Z6g8p7Gag/rAATOj+vnVvGyGiV9T/UtfPFSvgk1B1oZerfXZqnKXiRyI7sjouUhUX3IAQRtLUeCJGAUqkuPlnnZ8M
# DATA yn6hU1D4mzA6SrG/iYfEHsZLzQVpWAiezswo9S4dJA4bH8YY1FXMG4avxeB9CD/PS4fzzWR59sTVXeZXjoN8oT+G64cxKQZmmwrH
# DATA VoqxU4L3CsgNHgficmmKA2j5ZYG3PF4cATEMexf7YhqqYeCu9LJIlVEctG8Ip/I/yv/3ZWFHTaYWV8ANc26TPvYz8DAwZsJfffXr
# DATA SsIYa1G1pwPv9A1AB7LvMm5012mrCH/PXrn6xrOyYH+VsPY58fqEC7hxXa865e1j8aW4q6rvDb8r7BNCALrscTrWn1t2oYBUtBhP
# DATA mHy2K/WX2IwzAU0vsP3jhz/BfE+ldOu3MkVWdRQRw/5ICULkt6g2WV1Xsad+UMCy+oNMrkIywwsGv+APJsV17wlhBHkkXMZBWOFP
# DATA iwWWckx/E+JZRzZLFBxzZuTyHtq+ayI8ppEC6wMnmQboEeyYCkruRxuUiE2R2kGdZRYCr2pkgz/CHT0iJhvv9P4FBqjtd7BwekDk
# DATA lsHrXLFeGqY/+nTWK86SkKo4prhC8y1/ecG5P790ST2qJJcumRomYUr1irMdHQQt9XVJ9XXQRT//E3WEkMgBfzWB3lxRNbdSqi4L
# DATA tuE+7KySfqKtn3n+iBKOE/peXiPsspPscWl1pbxgkiKg3BXD6/O+UCS+dW9n9+3tjZ3m1vrOzvv3tm+h5p8a8qInROH7OxvbGEQh
# DATA Tkvz8tYN95VfiwcueCTO2friov5RP9fdmHzXcu/2Qf3K2urKYnHtb23fu7vb3Lh7q3nr3p31TQjfT09Go0Gu6gZSsyuSbq3f3bht
# DATA i5k3fpU79280t+7fuL150xZ2JKzxsJuXnFW1Kw9ba+9aHW5Z77y/eUv1bP3G7Q3Vu4231u/fhqVR4sc4CwdyZ2N3e/OmnetW+7SD
# DATA Tib6BaxYdGVX1spBbe9v3Hjn3r13mSCa72ys38Jqo3TBmnq1USFykYnZiNDuFiWCC6XnQWs0yoY9DMD7Pkz8MKshPHUGO7+MUXON
# DATA 2qVvp65Ap/NG8ucV7AVYI2t3PDbK3YNPxge2PCf2a9aTgMHoyo66reO8gVVOSWyL9V9uIMCqqiFkV5fxlWQO8AkzA0SAAF5AE4wR
# DATA nweZ9syjH/q2zK/cAEhMjKThX/1cSfD71fTB8EEPcF9fvZC/HwKWGoXHdXDv4TRRrBS1Jyxnl5KQ7ADUDn+QjZFFOsemM2idgUVb
# DATA DQ7MEDX4G6xaeXZ1rXZwdY2tbHpaNB4URRo5HtSRrHBcN560H5Rd+Bx+t/cBCwzsodW6mQ1HW9kp7JwfPBptjQ8U336XoepVT8Rr
# DATA +KnewC8fSZfcYd+DdScvWMfoULIvKsnu2YD+DFZFTuynoPJjB0gEL9a5F59gZgFSCVpkuScAJQOQsT9CT+Mff/UcldWkt0UIp+fx
# DATA hKdMmUevGsGmcU70NnnQsx1qpOeM6Kpo+lVFwzsbt9/a2d1Yv918Z3d3awe/VEv6+traKlP4o1ZnREAnyF5LOrKtc5r1x6PGypKN
# DATA RBYBBhgir5jFHQQtoQuuWtt2q6vkTKFZcncI65n0x6RsEjrAGQ1k3SNwEtRXd6+wfou14hexwUe6FisWcUcT0CrhES9GdgufGFQO
# DATA RZedIxAxsimZyBAzQJXMF8FaeHiiKqgNFP0a7Z2tJUDKgE2zlHzHKeP5IHynkSyvLi+9thJlML9Fbwlwj3gCl1o3g0+UUp8kOFNV
# DATA iw9kIvkoN3nD6Y21brOSLmsdMcvX2YWr8L8bG29v3k1ubmzvbr61eXN9dwOf1i69if8qWSB4l4qk4aq6HYf5QjPBgH8TDicYDN/F
# DATA hRlAK6ofD/T9xkt/nufd2tbGnSYMuznqK7FgG/8uQSeU6FAu13QWdDtRePDBl5S9vMnwHU1+WTpsoXkQbjhiOstODTXGFcLDMPmQ
# DATA 6ntvY3vzre81/+bK0utKvFBTpmj75jtK4nG+VHJI53R8KnIMw7e7t3c4TgD+fLjcXGEX+FZb0RwQMbCG2mlfTTE49ZVABmBuQba0
# DATA E7ARBYW+Y6oQIDEBZFxndJLkoDYc6UlRve2B74C64ZTS5ZXXakvq/y2n5iS2rEqNp7QC8faPS7Xlimmu6ncFMgC3cnUWPIrkO4cO
# DATA 6Al6NGwNmtSbkipN+sZs2NTbv2GEQ6hPMd7xsOiiokjSpxgqDgxskGVDJJaDTq81VGvZH57yQWqoBvwQNPnVC6+FFr2fwCM/Asc/
# DATA B8YLDKcQ5vJTnXdFInKqBa/Shkdc/h+l5YJbF3U9z4Dhd0tH6dsbu4qFwT5aXK4tg0DzjpqaenKuZ2gCz26apawnh13wgwDJR/0f
# DATA JKZDcaJcLpq9laUlYGMdVGpR84p9PixdWV7RCsjy3vI+0Nna0lLxDAkuLk/+ezt87EsRYBM8oXwZQF/hLBEDeeXdLBuUanx7o2Vw
# DATA 2YrM0Mxr8BGCZ/8xEbCeX1C2zxefXNfaQopJ+kQnkMY1rUTZMmaE/3fKlgNGYBReq6RD1W4K+IsT/JXsHSrvgNOEOjjZPeES0Dqf
# DATA p83R4YCocb77LZzjurp4mgVVIeDppJRyAQCQkiXc1kvqtohygv6+PAGedP1BTxTdq9f3C8ulkYM70pzhI/Xz2OlvasPByIkghUrq
# DATA XBeO0jQlzpCcny+IVsa9zuP64sPWcFHt+0VjHVgcjnuLuBA1YC7QVoK67CboKvqH/e71hXPV1kRrOBTLwQm3u+k62Z7yblPKF5Gm
# DATA Rl1PpIh+2YRbUcHXg2HnoXrtfqs7mid4RtRW+N9VKgKS5ErS711fEEPAq2me9I+OrrNlSRHG4jgfLiqOOMxoRhZPRqddet8aj/ro
# DATA i2g/yWAvNhG+c21pLVlU/6mJD9ptdfNttdU6/E31JokFVRDjq/foNq9IMe91jtSVpPuodZYHX20DDM0wG1a3+upycQbXks7hiP0j
# DATA q49Osl71cNjPc37iVNPtkxYp+f7fJ4uPYQLAB2lRUwSeu90OhECq86l50G+fkWi2dN28Px4ODpskK9GJlqwuLeXee+C5094Da8K/
# DATA 6ouL0+gPu4j0RxVMJu4w1CgePKiV3nzlUdbtVhEtY7GsRqOO1d4ZeI9fDz6BwcKRTr4eybfHww7+ZzFpqIXC8ur/q82ieBHpbDa3
# DATA 3rvavLux+/697XfVFrUQIs3O4OHVZgaqoTyVhW/eu/vW5tugF8O207aiTrSZpwfDTptARbJe66CbQRVr6gWGBDpPIXkk8LOKrKLZ
# DATA HyB4/7m0XPayEWj0a1R37VhtFbXi6MSqK0p7rVE64apM3PK5aw6EslUejfpkGT5wAftxvMyWtdncze5O/W9XtLuB9BqbwzDOQxF2
# DATA aokXp9+6acP9XO5cKIDBoONuc+vh1TrlhiAvLX0Vfk5J3jDzHmNQM3yqcRYhu5lnwVY9iJAJ2M+5I8LlH5yRyYFLv9wLv9334u37
# DATA A23s1t/TdVJSRCR3VilWGgiPSZBg5/kH2tGc8pI8TYC2xeSR/5vy7VX7LdBypOhjUKSpy3I5fIfp6/BdrElvfLOt3ZK8afDLaaxi
# DATA nu/AQWDmNqvQNqO64a8/o3YzhYoR5z8cZxBKQcbjsV46/DM6M9rZETP+ObOkIfa5wOUkbYKKMSRCAtufXSzqqcV77DliGdOMV3n/
# DATA PNdRE4ErmjE/S1G/ICDnmYkwuEgGWZOdpQjdF3bNN+FCMRuIwmmVSQEpy3e/QIsastgimz9NvqwjwTQ3zyAbJV2mQIyn8OdPtF+A
# DATA kOIhELvAa47dfJ7pfKRfvvgJx89jhP0sD4DWaNQCg7gPVWb4erkg+Z/+MGrhFLWSOReBB4QZVxdw2KP5SsBK2ZpUVZPiVlI+kVJq
# DATA azIlV6/teWGq3tknEro4xvKkWR9kd+qiJJKf5YejECeOHwdHSMTyTCULzcy2AUzEiEE2YR5GDcnLpQMvAFDEe/EIij4eIPt+gH66
# DATA D2q1yw9q7U5uT5lKgmYeUrgONYQncMmlNHbJDi1L3B1tWipP2160g3glGMDdjD50jsE0F37eNONKowOaJWB7sJVMf7UwIMg6tIaJ
# DATA 2YQtAN7aAeeO6x6CLRsKIecTjJjW/cgFagsuO7+J+V101I1kBH5aziGon6tFXAq/0sds0dfHj5rTKwj3pC4P4fwjJHtT+XeSpUji
# DATA M78P9sOgd6qC+MxeYK//wfan0IVYH6cx2YimZ89OLLgagL5xuWJqnvKZnFHxpT/UsAZNkORHY9ZpCllaRhqdM30uOJcA/Ym9AwTt
# DATA x2RqjEDUw6onS0qWkgNVTyYLjk9HRKhnPxDdzqxUuYGR1+xY8IWKCFMLEbqNNxalKJKkIFedIqsnGJ2J1r1nqMD7gmiI0j7qNNXP
# DATA 2P4XsqxY3mpzTsN06o4tFJ05sdULB13xboPBLbosLG/TL1rkLAZzpo4QZ7ri35UKhBCW9pDpCt/dUHyskTuCc1qYUU9bY15bp+O2
# DATA A5rO6GJc97ILkiOdJzI5/kLhlR1wqbud45ORvhpU+LhqgnqrwbE84MO4qJ4vqsoX4btF6AH4lbVb2Wmf8jvowtnocJGuLov0luPC
# DATA eSqgA/3xaDAelVrD4zF4PMk4lsCkwv6T5E3MP2rDcc9+DfgMAzXKrEn1orKXnCz0n2xhWb5SLtaci+p3qfzG4wEkPJwhm9ldBarv
# DATA T1yJmTYaXJFMd8Ga5iJ88JhwpcCM8A22p3G9uc181FbjrIGicFAqL5gFIhoo4T37qAUBHiBFBXmnBKkki4kprf5WxX3Z14UsmjLG
# DATA eIAAtYVDsw2p+2eNvWLCMZrIajLduqNkeTIcaOqIj1pU5PB63S7wiLTVJdwcPnbKUY1SRCLE7DU/IUPJV8+u65GR1Oek/7FX2Uet
# DATA YZv0Q9xj3bp9pze8WlD0vBNuL7zf9tLOAL6p/gD/i3oJLI6uzCf9R3I4GjLB1LeHf+FE0F/A+eglojyPtTdDOwOUe+Bc4iGmblDV
# DATA jwFHJWcHB/PLCYOjSgvVc3LyioiFB0FVCYWA13ERZGGWtkHv9nAY+z4RFyfHqtW/WwU49+UrgMhv6nv5i90fEjybf4yGsn+gDNnR
# DATA gWlNwZykXNShAkoNO6GmfUo3xJprKwtlvC+lw5aamdeJNARNk8KNrmjhGFqHwKeb6lsawEpaPKPb61VMA/XRi58haNmPfQVHLyNt
# DATA H94WayEvMY01VmT26lt4nIk+z7dpESdQDauSsKsCToPahnQ8pgKdAPZjFezmLZBf0/Pz2g5anWrsyzCZAJhBaeVaBQTUpXLgWekH
# DATA /MhGOLIiaE9t+eGI6q0kq6twEZdMTKQi0PT+/Ydvlh60L5cf1OQ/qjbmMDzgEB6X6gKAbjcBBT6vHSuiGYC0BOZvnquiVa5iOjzS
# DATA HfrLy+u0Aaa4LFm5dhlMyjoWfqW2ulpbvmyV80J2iZ1L9NplpPITcbS4Gd5J6CGN4ODqCHZgTtpu1JIXky9333wU7Mjryd31Xaa5
# DATA 32G66ie4OUWiai2SodA1hTwjnT1Sws4jdaxUNTw98ejeEQ8hvm+Lh6M/TLi+QNv4ez0E9dBLIP/MoC9eaNOxXT8aKD9FWW2+hXPO
# DATA HJZ2A7FMDX9288hevQs27QlAaKJWC7x2chEzz1pobCBq84kd1dHWO70cXGhSgqxVR7SMRDOxo65mvwCsuch4xLbmOQxHt8hwNMNc
# DATA tIG3P6AI1+Iz21hkvvTtTGHRzakGoYsASPOPl6hGLxNWU0Bj/182KE2RZApNAo6JB+4qXyD6I/Cqz7n4czixTTThS+DCXU+c6r00
# DATA xKgw1ai9hLOp87DCTPoJMWCKow7D8azcMM1oSOGLuRLLx6M+zB6dsf2jo7TA0IysECS+z9FTRB2hPT0L6iv0zEZu+DHIIeCd/WMJ
# DATA mfkpBGbGHK29KOgYNhr77zqJ8SrJpem5AyA9tc2dgGOGwwEGWA9vXvO5BLBrgw8xGHXmj2gs4t+9RD9ISRCvTqsJbkqQ1oivnVEj
# DATA GL/7SvJudkbed+Beib4/TlS3ncReGnPzD5ssgQkjoypdC0xGLYafMAqfvVv/TBHZb9HMYGbyelIM1BjfUQRM5eQTV+JQTk6430gf
# DATA U4nX2RuVuDkQ2pN1tX/q09E8yMDs2SVf/LymNin5KJ+hMkR1MaCiuE8KsZQjxd5OSjGcJGNKN0ARxus2Nc6/jXR1aWmJzO6Pzxom
# DATA cBzDGcg5EUv7kXoFMBPeY/SHVC0sYwu4FxTrb2IAV4P3HrZkn9JOoLSx4JuIEHgicEG+o+rX1lb1007voD/utfnFNXgjs8DJOi2/
# DATA lHXLEIx4LBEQ4lNeYnb0t2zUdYDHsKK0vDArhNjtlxcIYhTHYkWCjv2aeLFvOweU2ohnvsUb/xQTAnBm5q+lu7ZrJv5yDx1NY9Dj
# DATA HO/lL2lkMUOcZ8AopyYIpHw1Csvzb+zB/fNkfWuz4qzPc4j3IpyeJ8nfDFtnNhTpC4YmRzPFTykQSYDtzJocWqTCyXJjcGTc2+yI
# DATA GxzWkRlXUuB7y/caC+Eprmfm5P4jpuV+ElJLYgKBaslX/+RDXjsuMOxNDbNrSKgmMNfdLR9JtubjMmkEXGwV8O6V7Npcv3Vn864b
# DATA fTefcGJRdCNyioUoCxIcBHnZi1DPisMXu/3jY7panQsXS7hmEZAViGYDjUB0rkShx1XwZoVCq0sYhAePsKh6dCVlV1FQb/R1wjlM
# DATA YAivx70uCLn5qD8YZJiXlpuHBDD0VxAHW+hpqVEuGRekLQGdJkE1427ntMN+n70+9/c8zftH0LPlpbVrV167qjp0om7Q9sFkMpkP
# DATA p0uJSdpng4bOh1mDj7Ss95AQABH3zC7pYgIREQ/T8n5UTQXLlTf2jlLhxs7BgHU8EOOfcVLgxh5joFQptIU8hMEn2EKjELZiXl9U
# DATA q7yoRrHIDwpqbmeAY5E3+72GhO5oH7BDba+NEAWY3I9zAZ2oDTo6OUsnDqoHQbLM/mgS7Qa9xty8qh8jRWGAgZXevHOruvPOxu3b
# DATA qMsbD7tJ9SjfQSf1+uIiuC93QbaAqVtepDoQ+RRVm2pO0GV3CfUWbAhDos4JkGQ0pCzDV+n8HY6ag2zY6bdpL+QSniTkKQE2CES6
# DATA DtS7NiFIpIaBCFV6uzVqQSBunLRMGH59+fUaSC4vSWRkoD45RTf1RnpleeX0gGrTQAtqjnf/FoZ5f/cmrKOlL91D63wuMHimNDfP
# DATA Ag6Om50cdIdnSfV+8u1vnztoBpOk2nYe3roxCRZzddZarixNpBiraLJgrmnH8Mapv15bqa1UW91Bp5d9l8K86q1saa11ZWllNbvW
# DATA PmwfHl1tZdlra1fWVg5bq9ey5eyK4ievH7Ta165dy147WDk6eP31w5XVlYOrraurByvLoPGfd98WTSwrlcX3qBpnHbbadvAX/SJA
# DATA GtAQUyA1PVW8/DQ7VTRTHWBgBL3L1JYcGV04xBpQv+C31zX+B8MN/OJqt+CB8dprr9Er4G7w11LhgIrJxAI8VQ+7CDdUzefozwAO
# DATA mz+PSgQOnGCBqpSaUofFIVPUGyTK/PBfR3EY3lY8B0T5ngS4YiCL4i8xYkuHavsvAh+ayKcNLVKAf0fwGoCdri1VEnWxmRTiamnZ
# DATA UAq7ZOMjH77PWHwyUfcxURcfGvmOAusd+es5yYppFHUp35M4U4HP8X6cF4RrFFIvSS2N80uX6Ns9Lccg7RV6P0dz4kaOwCmcXn6v
# DATA uT5IhkeE5Oy8j+27mMgRrDBIH8vRbRsXEF7uoJ+++yk1sdr3IRQLy3xHGdjiXuXj344H+r6oIyNYDni1XBudqPvasPGGdvnIHndG
# DATA pWGt/8GbS/Xlcrl2iKa9UtkroV4V8S+Hy1yZxWWWVyKCxYorWPAJodOFAoK3l+FIMxzBIC23NsLdxPOreUy+hKRWqRfsFXpbsCvo
# DATA bX2ltrxce52PxkCKePverY0b99+GgZ2Ou6MOmAch6HQJpAqmvPTaUv0aiDOgMamT1kT/uThuD6aJFXEpONgjN6GrhNMLerE6emJh
# DATA /xfNq/oQz0R8WoVJrS/Cf+0zdi1bpH+lUlU0ruHUz0VFiLvuVeNjsZs4r3OKN7HYs4nEb9d/wlpTg4DeT38JX0wAi0UVh1nCyKqT
# DATA anFvX1i1ESRV7OJIyK1TCLfk3HciGV/RSOHUenkZlmXphiNHG22avdnzGCtTiEMJD5osogGVaSUJvlGX19z5qH+8mI8HsDqIZxjr
# DATA csi5Qa2+CPOgpa9YN5jtFXx92B9mBigz9jmso1tqPy7aoAIP1jBGR563T0Tjh2cBBY2L9+XwFqTpdl9jJAYjQ7iU4iUZdXPYq0UH
# DATA vAiNL+Jc+La+XFtdVszLsq4YfS5cjNFQ7De5gFpOQ/HP6FjTXmQHISyEPGc6c3vJ2blorbM3wQUrfPToka4wFggOffQ4qOBacg1f
# DATA lkVOvg5UcKt6m40LHgCDh+QRySEH0poHHQ6//Kp9aHBEeo7ggtMksrTEeEV1uWP9ilFtYQoaBIgCBZgGSaDZeHxGc/H4LOwu4Y3X
# DATA E61KT/uPellb9BTtr3qxynOq3dgSKeXT+8NuHkIqTwX8u9AFTCZJOXda3qJM12QZct/Q2AMxetomcirYBUSF++NOm+lwrP6swX/W
# DATA SuWyF8IRTd6mmevU+04sNaMzXgnV1XBtBmQM0VhfDdIzO+aSMhXZJHOJV8oxopQLTpfZpop6bCZCzLD9aVhgHm6oBLw3CKMSehkg
# DATA NUrW6Zs/R6UDyPI5AA2VKDUD7JO/fn+36aBvwo/tjVub9BdCTkrQSPhbY0GmZfQw4JjMcxeYU5W7tbm9cXNX/wqANSsxZEx4aBF6
# DATA 1S8HUNfFg9ZIBngla6pjAG4zTQ8z2E0EkOucP/WY0wVYx+LJBoVnKNfkAsTXQ2eul0kEIFzhLpQMQFv4LuAvFeSH1Nc2HRIVDb2O
# DATA hkWZTJgFYOA6R5gfpT0VHXxuEOhh9sMxRHv4mLUVDyl2YhyDnExjwfFxLglwslAcX6pxn6PBmp1Z25NQyjX6tJlBu5/0uKgktarW
# DATA zRQlEEsnuiOa3086XP6Sc1yy/+bn6H71UTRazMnJTumnMFjDJFIfKJHJWWadArJ1NIIjtdXt9h/5jgvc2X63DQLtI291qYayc00v
# DATA YXVliR4Ls6Nq8NLtzuaForj6nGIaXwHgjkcz5/Kr/8t40qh5YlD9OWZRTBxeT9WpQqkvCWX2UJ2f6gTI2qW90iltB3BDggAt/rnT
# DATA Hw8P5YNbGbhP4r4UT7ffTzlPEfqqc8qMO9ic2gnoBKZnvkm9wAVomh7RH3YJ+LeYfdh7wz6kHi6lB51em699aATu5zWed+7Pxp27
# DATA 6zfv7+w2t+/dw72IFj0jtKveWmsx3huochhSigpzm6hOv2K/M5lMF/vDDMuOjA3m9BajCfU4ZVCffgbKz/7DrMQfUPXfSu6Btzok
# DATA AhydDLPMpgyvDrqtXi9jGFC9oqets+QgA0ynrF1LNjC7oEbv5wqxJIa8tQ46XYw5ZjhvAuZFaYLueGrvoyodRDSE6xj1ecd1cp1p
# DATA 3GYOozX6c5OkRNOJ6anWjSH8SLhhp+ZOQk9LNXRYCZSq7dSH+9KUFKupKwCMefRYBtqzT1f3pXdyJJtALABeN7W3sq/pBwUNJV7s
# DATA bjRJcLm3vbmxM2d9OW5T7RJBVS97N8hh1m1xdmAqbndATb9rjvq0oXTCJ5mGDM4v/8NO3pzrWzzaHL8/A5nNvYK1BRch/QAR/nP0
# DATA rlmhoDA3hErmksQbMW6I6l6reoQJJVdXIJ7KrQ1CGrku5/EyHsPxFdjTC7UfrkW4i/GXoVtBRcToAz4QY++Yi+wT8o1BH+fiYGpX
# DATA 2X2Xtu8dNgWAcH9DESukHYXfN1uD9Xab/7o17GNM39aw81DdyMFjZN850bzz0+bNQPe7sC5vMyk+Iw8aLTfVk3OEdW0NyuoaNciG
# DATA SHwwdeCx2Xmsal5XNwPOgtTClHUlT5QFiM2A0ZjkLeqscSFHYBGgN3TgcL/gH3vY4C9x1EQynegRM5/UFTVM9cmHSnSz6tbJ/JxA
# DATA NoFTWdxG9cJtqPo5N/WsuVMUKjh5ccGoy14on9gK6kaWA/Etvssssl2Bhq2OWji4YbGyLY0ogiFXglAYRwuGKl9MCS1+C4w6ddYS
# DATA Rjgyl1hiN6sDq1/QP40j3Mx7Jy+mqMavp9bqHZ5E4NnDNJlRhGsvWeaLjxk+n7zu0MzsepWyTaN0wQtlef50qjI5HE2xl0wOG5k5
# DATA XojwdTLGmaSI5FgYwEs91w9hBr5UtxPJWo1k6o1bCrUc937YbdEFMHLTFEnntG5ffipuDqW2Fa3LQWwEJm+SJZBJQCi6eAjEQinb
# DATA MWQS/5J6F1G0NqSwdki4ClesRVy3+UyJ1HVblWiBW+cKj0wviiUcodvgK7cq6h+TXEkjcZIdOXeRADbAzCt9XJ6hRdByNZzTj0cl
# DATA Osld8dGstBufwJI1wnHhquADDl/HtikikvvhwswYyY3bZ8rna5dzxZQFMCye4iyJrDgOGr+rx2XDktxblhj1VqVy7u5ldD9+5Rkk
# DATA DCa8m4GKPnGe6VvktHwlRfXtRKaiFJuLV7wP6SaLLjk0AwJJPEbqTp0YpMv+YHTt0yhOThvq3kthQHHYwkIVSEHMyR9Y6ItwJcPN
# DATA 6DRlWloIrjiaRusFwHcBsdp9EiHbcjECjlCSRXYjZldDwVnXtR/f41PnDfyeXnykjq2nGrVdpOlFVFV/ouhIMLlwIVX2z2E+SZZW
# DATA /0fT53WtbIGZG4m0SZXS+C0D6pBWh9pJ9pi9zhUVoSpwWmLbGaY06Ag/hz/LaJIbdJzUtpa1VoxYHmewoYIQE7bT5X0vwuamHHhA
# DATA TJoXNySfcxc/evgUlAYfTH0COYZ03csZfNuwN0aTgckQIy04kCX+l3Mua9PQObGVeqJ1TZon07owRwQXJqKhOo9YsHYghT29cvu2
# DATA YlORXj9bh6h64uAwQV1KKFV7Owd8vHa2A3S42xpu9o76cMKBl0iNfwvEpCYakjJ1Dc1GLXC3KYF5qJJA+hF1/5UASv1RC5RrqiOt
# DATA keoGl1C9a1p4al1L8+BshDO2BEsHVdbAXdoFIOWHyRvJ8tLK2qVLK0gX2Ix6dDW5pJ/HWACMkXVc3JNEN46xlVk7R/VY3jrKEoxm
# DATA EEcEf1Er7Dlk84COWOQigHYHFPHHhROEAwrnUxf0BTZ0eFGcwVZsSnqNHvfG3X7v+JtpWFde1Hg+aA3zrLBtzvyEhTjPvDpdKMeX
# DATA ur+j8hh1nHa5TjvHQy2T0TUKze6HI3GTanJL4N6StU4rZivA6jRxORsrhkBWK5TAkV8sL6n/cR9fffXVGzAxCUHZk+612z/uHCoq
# DATA Q2Kh22/yaNhB0IROb9RHwsEQTAgKfQidVt3IaqqyBUfaxIuXPGr1JjlEXtlIlhZM8hS9B/tql5fgr/7BDxp6eOQ0M/wwxZF21B5t
# DATA +JsYg315Wjz1ZYa+xaCD8V8Tj4O+XG4ky16ujiFeX0gjiFXU8A5OOq8wVSrU8oacaNiu4dfqlto6UPfY8Sijq2paq6WY7BKqLTJg
# DATA 3O/hRu2FuxohwUyKTuxGGsUt5F50croka8HEPCYclsRMmHrExF2e0itDxL0Yw4F6wt5w/ZRiivA95aM3BBUnVaKZoh4INhdwNbOR
# DATA Eowxc7vh3Pr0afuDfqcH81m6RMrT2DTKi5unvY1elKayZMqIqDiAIrV29DbmThkvXhRYVkzhNMDT+z0jxFtJTSftczkR9zIC7iEn
# DATA 4fQD6BPu0KX+a0tLEPMMMmrOUc2IGNLsf0C5YObT6hGfUHtSDKpo+WrU3J/TDzhuT8ajThcwjD9ojvPWcaZXs3YE9qPvOBR6Obm6
# DATA VnT8CrwJtTuOjjqHkL0jgYqRySox65SALL0NLfl+9P6pT2U+DnC/Uq/C0dA3jAV8AYLUidjUl6dq/1t4O/2/byUbjw+74xwLQ6Yt
# DATA 2ECDYfYQZjppj8nrQO/9nAALQBLVBwi5AMWyd0GXK87K4lmQPj5IkbkTRE99KjEenigCKOH6iz2Bvj1/lSz1l5eXyZSy1L+6FIEm
# DATA JsMdifZFpGdzlZnS8f120IUsPcJa1FJ3xA5YaPizSnL1ypXVq8XJq4DfYC2zMndFVvKRmrHRcNyD1WgXJOSiGa3B0mQlbChezk5L
# DATA tYFGpoKyXN+Roo+TUuR1XjvKz3qHJV1OTWKvr2G8DOyDOsGMm8LgLCb1CP2xJhuH96q/ydVTYLENUqF3RqcIuITyRoHrUw3DP9gl
# DATA NIp+uoX0CJWD6RwQPBvy7ebWBj7PhkP/OUs/nVMMmwaTdAvMSgh4OiwtQ3STLv5Bp9sVxWsGDs2AN9FzvBnqPKSA5qGKGAOhA+IS
# DATA QLtOkSddgNKKoycRsCwb+A9sfUVlQILjoa+O4i7xyxi0LA5VkIkHjoqZ3sTrdqd13OurrX6YE9SYLqyaos21fHX12lq5xilm0/Ho
# DATA qHoNggCgK7kSHzN1C3RUYV4lfovGJ1iXg5ynJZHh1MYtEK+E0IWb/XGXJKsjdfElURmYBcp4cgxW3+i9cfIG4DSKbGhWbqMm5wSw
# DATA SW+2enjpUIdO9ww3ljh7rhtnB7FFFFPHgM+2hp3BvoS3JUPooHXqZorbbNED3ina9RH8esUoWfcGjXYlsSJxH4KuTdKGwOsd9IFq
# DATA 4mdbAWXJV8EaEqvJe61BftKXmwK1pKr/417DhUAmhGwq1CjgURKBZeSpMqK5Yb+VrCcMZaDJ4rT1gbov0oEJGAqYXI9EN8z42MmI
# DATA in44VuKSqusw6wzAfYbrO+yfZKgs1GOrJdtq7iBqK/kgywYkKkdWvts6U/9VbLg/RnB0GglB4KGCGWCgJXO18Hh6oFp3t79fIf9O
# DATA FsLmRYzWm8t2ykHrM51hZmHw+NivSKjfNtsMMOf3LJHuoKwrh6mWJrntca+HMlBgPPs3A1Jq8EoxB2Oh+vlLx07IsCJCHYsA8Kx7
# DATA /bgIrIMGITMAe0ZR1sGKwqgM3Te2QvgZpALGhyxGW7euV6Qul7X3L+dEAtV7tu/ZicqlldWb4yfTFPypnYnIncDcAoQzmkyCUrRT
# DATA XTlDTTF8sKd1kYrKccrpoasWd0Xyqd5KVvELk88K2QK3GqpvP+pNUDirf0LE5k/mmD6rxwkmUTj5wjS1OX+cYJrOPgtkNFdJDTUU
# DATA YrB/i7FZ09xemXvtgbqm440KLhTjTn6CfDBpHeTA7brZcQuTMIKnvVuZJWc80Ei0WgQkAThM1Z94S2ORJa8ldzNIzpk/Ql8e5Jbq
# DATA sg8uHv59a8qpb+zyOFCSNIRRLfa60Iv1X0IUesco/zy6uMKmw9lhAbnrC7SXMQAdptFDkMiPZmDXxjV4ehehMgp8qbQ+8hLT0PC4
# DATA 2z8opZfSskexoMsDCQuQfbuUfjxwxGag4CB7eUm/MW4fLqZwedpETkUAR3zMP5ls5uAM8TSc1+exTTNFpWi0GjBok2RdjJBVcHRD
# DATA LdIwovpWmgKEordwwL+ZYuYjinj64ucvfqbNhNHU7kBjSBToLO0yZG8CcEDeXTxYLD0LU2/n4FlkfApiPHYK90bTrcOm0eA/y5+p
# DATA XEHJUjgqD0nsLuFfOjqW02vU8ERx7IM6LBBkleg3zp4hmQ7uUrBxGA9VYIKCcqXTH+fQL/FYcTJQq5wFO4qSgYO/gq1Z+iTQ+7iO
# DATA mN7N6XrHWcc5JwX94i6rR2SYdJV2mJPcK0t4N5HSBcj/WrS4ujbBCwVUOX2jeychAuRqvocIcYQFR6n0FHv9nLxGwfL9W2asGilO
# DATA 7Z5P4VHYVTkZGE2FgakIErWo3i0+HrYQ/ybyuKpTP0zoTqhXjeaHcg4i4R6Me+0uQJPN7Rope/XKbNJfBJUITWnhjP6TNy3P9KR8
# DATA SUjiJM4+17kjn1LqFHFKgQsH+hLAhLpy3ldPEFQYqvkpPtPLIKD4APsOK3oKTmk2PSwDGT91ocydDsYJTO9QJiXBh9Wugb+aRKJe
# DATA ORKPp07Vv8yVNMaZm18Z/HU1aARkhqzsxH/5MJJEaHKq9HMUsAmXWmbvgmsl6uOUnIYSSQdS1QnFNLgqJ4P+I7j39fMcApRAtDps
# DATA Dcks0cseicrokiCcLpOt8UFXiWAo8jw66asW9HVTmw5bvbOEdS8QdVATGh2qpUOImQLDFURfgEZGwpWCBUr1VpgIzhXhAiE/4ygd
# DATA 0SBm1mmwezVGZ9VRs4l/su886C4gcUMm09gLrTPGu6KWS00/6gahvQr8utfcvnXv7u3vJR/SLy25mwd377117/bte++7JDmKMV+j
# DATA NrVNerkIfSWK+JJ0WvJL0negzrepbvrq9lziQ4cxduvBTfLPCg9ig/mg2z87pYhArJND+abcZU9bww/w4p9u64qT//nRr1EQ0alq
# DATA rU8/7DUtrqkN9qDH+CKMAKLjQ+2NTyQSK3aaNQnFXJOySZkp85XppsgRxl0Niv+jW6M4I32oZnitnctQEoIHPtMiag397+gcxskl
# DATA 3NlCoKe81moTNAZtELuJhGmaEkjadVvEQhaLvOS8YzyVWEKPsNXYlwwgCikc0K8KF19R1lf/jK5nsNoEHv1jckELQ0Gh8P9QFAAQ
# DATA qj/VtxtxuujvZPt+PhcEH+B8IOxFV1ePLu2lCX4dMCTZDQ3OsL8fq1UdB27C0eeQ0/wzBJa1AYfTGyM2Zia0vO8kcDLPRTgzzudl
# DATA sIUkMvQL7jMouZM66gtUW/GAq2YfPbvuwSvjQQTrpW+J8ZTRNbaiiNZhBvBD3MHslwgYxeJkqyUa0xlPSVXqc8wz9REpfDSQ25Ow
# DATA XQB8e6YYeJ5Uu60ATYRd3f+kCv4WpATVOH+CY6kk1l8SQcuhcwhdDsGhiPrGIURPkZy+oOy/Ou/v81rYYEq0aKGIzTeYxZ4rpSwz
# DATA TyxFk78i7AkNrVUOx/J/IlD8F4hh/HMv/gC9YFWVYYWEKRTWBp18RmTpxzIo4gzrGWbH6roD94f4oGm3QhXoa3vYjm469TAh9bGO
# DATA OE8GGGOFtkbm9bC1xmpFqxa1I77x9yOxXBaUqxJBsTPgZdVBK88f9Yft2ugxYpoJjJ2KhsOpEIJNhWexwpc5+AOAaNy4L5e5kc9P
# DATA eEU0u0O7Nbqh2gGTxHpE0AMJXSxvsNG+7EZUA0fXDdP1tVCR4uVVykAT1+kdN9iEVnbcUJEx+7oVSg6AegZ1O5B5TWGDv7V5e2MH
# DATA ZjgQdu1wxeESsY6g0R3N1O6QyVjLs+EeK6ZRWCclDqB3TwknHf1lH+iLeKfXzh7POHNe/LwCXOcniXVJN2wLcdNjjDxN92VKMqZh
# DATA JE9CLNC4g45FSF0z2tYd1244cKe2tUACBk+ZgNGg8LW4wmhroX1hFt+zHGIzGcXhoOKCPvGuTDhVwNCdntAq2iocsa4IlkbtdTXP
# DATA TxBp84kju1miQGGmoN6yu8iFmdnwONVnOdZMwpgDym/bEGln9HlOAfj7vhw2u3fFMlE4oTAd/+pSERxpc88E49l5arhj9Oz2BifZ
# DATA 4Z0CryPkIMfZrB7/ho5npPl/jGCu1lmQOc7moonpdCHAXb2JCRqYlzh8AgmaiNAKNeZJfHan8w624lpwdi4GYEnqaK7xpVZn7d2r
# DATA r664J8vMPRzGZNH6R7czLzBRxLinARLa6axKBQEE47jAcs9D7/FlJUqP1TnXVrejLtzkYogC53QRZVcpw/2JNFj+WfEx59n4CLVT
# DATA OLQEP3qmM/x89TyUGXUr3wlrfGORjFoM71m9tMhiNNApBvi4smU0q9BXzyugjTK6O/rq+Ve/J80+3ZqeRbVyYWdBEOL5+Pc55FGC
# DATA pmXq15f4aYInpc9ERA8z7U+oEZjK33LJP5o4VCfVRSjm/kZcOJ7xDeap6tunmPYEBk6ZQ/gKgTcRO0t8IdQ2fCX2a+1mVHunxAQN
# DATA PvDiJzWbZBf5AKgNjZwiMm2xDKN5RVx6QcK00gupchAWk3ctOmwP0Vn0GP+urXM+6i18YzRBasc2mk0lgzebZfElXNGbOoV1Ke0P
# DATA sqEOMzo86YNepMEAioCDjLIwKAv7jAs/GrZ6OaRoRAw/kHGqLG7jN/JvQviDTMoQSKDTpbaGKFajy0iVA9arEmKKcIgRQQn+PiYk
# DATA YmJuKWbcyE+qtJU472rn6Ew8cFgW4PgFDxkHPXjOnaeujQfHOl8fwH92RlWR7BVylIBWXTzSOMpVkVQSjFXCawIbZNWp91i7Ykkf
# DATA iyG78piaaLqhoSp3QE5WwWvufPylHge9dSZjBBCCZi0tKI5dd50vkVSM2hkiSmXVqo7XvV5UQAdUFhbQLkhTm7F3RknOnixe3IY9
# DATA iKa2YnDaijt7igCJhe9p4YvfM2FRopypfQEc+HxKTUN2cIIgyOFx3gCl+tSxKUqb1jEKT7WrUVhS7OmqE61dUN7uG7aWNdIZPUUq
# DATA VJ9VEX9FfdhCq1ojRaJuUm7NqU0iTmz/z68D8CWrp4QqY8muKAPbvhiiLTNnK5wEw1SAyeCuT/2OwTKDTymR3LRmiVO6S1LYll89
# DATA JhyazhQirHrOxXc+pd02Xy9diTbo8vLSzK2Ph5pdZZ1aMNWJc531pbez1/ZCMw05XYrf6kzkZekpz2XxHygtsijDr5qRAyzcIjH4
# DATA AqcH/IiQOr1YYoPy4eWDFZ/p0GC2SuFDgA2EWDlM81r2VELiM2PE8kF9salN6DLAtYZpgjVQkh/uHEvayngkzJIsYku0W8Kfo+zl
# DATA 0sTEmzqluhRg6e5SShFQxmQhTwUCphwOoSajoVzrpJ+Bz5YG4I0vohDi7CKCczQ5M+Obkr+Y06vko77uzoM2Mvp1VZJgzefosRA1
# DATA 6iFpBTX6YPRxkBm/a/56C1MW5GwGFRngOcyHxIV4XxZ0SrGC9du3XYQux4yoE3nhhZTwN+TrgQUcQyd4J6e3njjYLjBl1F+bTpP7
# DATA H03J4cT0O50wcM92FFF8fEpC1gYILsxCBqObNso2YagxLsJ8swkODrHkZnNyA3cRnbnjPXmmKAIjL7gU7a5eP51OnPLeYaeXHjTh
# DATA ZUbxEDWLVDG1Pv9ycCFiZxCNIvgtls6aStqg7/lBmZmt18U5p1YU0d6f0IHpw4xdeMSZEgnKuCDTmHp1EtdvLiYjOXQxd9gXWUT3
# DATA rijyO+aqsVGTXzT5SM5jh2DINfEHf2JPx9lZbGxNerkNu+AHROul8jyDit3NBY0WQnpPHaKlw4sdPN4VXO4VeNHkF86JPGVRi+Z4
# DATA eif8W7+06dB1wenGRfhA5Hru8xjt+VG0gSVLILEL0Ty4uvkoD59wc8ajldERSWtd8axFls/Yz2zMjfspk2KYAc12BG+z5QgD43tn
# DATA M0ZAElDaYRmB0/q0oVWSWSPw3HDJFbnTG4xHDnoN+v3UrckTLn/kAlt3vA3xZVympLg0y1yncF+MxBAJpYrIbJqayMlujaXmoqC5
# DATA tuzU5nj3zkeu/pVj1jYtVGqF+5Y64OTbwKKiG7gYFbEFuV8zrOqAIDhjolwNplgLfN6k5xdiKUZhW59GPbpUaZa0IDLcRNmoTikA
# DATA xD1jrIGWdHoPuXSTS0/rachD8Ad/OaNbVqvtS2EVyLOAaEi6SIw0LzqDnNHM77M5rvGnPqw15QeZZqbyhugtOXJ7vx5PAAMXIDXw
# DATA 63H3N5D9jQ1PNCsRrffnuywXHovGtjCVRGjnqmKlaTvTyL2Uw4h+ELh7OLegiJpBL6Hiqu7fMoxFJ8wrFG/S6WL5Ih3Q9ow5+6DT
# DATA wH7d3Zi5Vk5bM5fMMM85dAYzm0ahH5osdnSmKEyTmsTIKyLF0NQ+cEIruwazBLbOKSa/zc8sHoD6u0Y+XD24P5SWRAaHJvLXZlPs
# DATA MY7oLQd1mqRHLiboIuVpm+JgIIJq5oFGhmDoz9CREjPphrFypiM1dj/AH6VBRSf7c4jNfGa7SqGpLrLPdfHehKBdueKzQ1XG8fXD
# DATA H03ii6WQHbjZpwwrjuWPsqp8C9s/g0TIBhqeLpot4/vSXMetSVsnj5Kp7I1yrInxOAWLWEAkb3HkhWzGTWFfIVhU02ivL99FJje6
# DATA EPKhk/XL1//+OSeUW8UGAK1tQQgyJYabUc0cp/D1lzsDtb3cEZiDtD6B8DG3WKKViMb+VcX8KGmgxv7qN9ZnGh0lOYE2OEY+n56H
# DATA IQAVN/xh1k0lrQdaT84aGmMeQVmZZtT5IJpfVH8FpFWnROeW+4elaAuaTI5N8N4tyVflmMa2nnQGaobBGlDrDIxUazQ8QGqdw5FE
# DATA LiiaJERDXfCDTwI1t656vwDsGD+sYNqXMNdLURiKL1yo/fGQtN0P4ZZNoSnTkKypBhHCUnyVQ6+PC9igvHyL2hZW9xQ+KZkM64KH
# DATA TsIlY9u5ROeJZgzkcuuBBC0qmS0NLyyodptISs0mDr/ZBCJtNnkCnNgx8glaEJBNISgQYDchpk99mtCh9/i/vviZ2ry/pfiLAgez
# DATA mdEI2JziL5iTGcQZAjwQkEsIYLRzlo+y0w3Khy4HUXoPqAJ7X0nezc74L4Aq5z/v7fAfiBbz1zv37t5COCh8WpZxkZuomsHUT53e
# DATA YXfc1mh8mM8pryc9RH/A8SfD7AcEfkPxYBgaOu52E2ig9g1PXy356t9s1OiLTwg6hqE8TPBKxUWT+TlF3Qq+THEsbtKzFz8H1LML
# DATA rcZ/+6///Wf8n+JCB12QLBSbqQ3OvpE2ANji6toa/qv+5/+7dHV11fyNz5eXl5bX/luy9JeYgDHEwKjm/5Ou/6uvvgqMRp0eZH3X
# DATA 0bkYDauT65FSsgO4n8Osm7VyQCqjIPDl2krt9ZXawsLuCbjZy4KYJzMZnahzFBEhOYYLcXw7x5BT5CTrDjBU7ATYK2CNqrf98fHJ
# DATA AhYyF65k9+ZWlYCQj7IWAI2h5RvC2G0fQasMT09aDzPVuwyCP8DQ3K6pvmVDjJBvK5HjAEQNAMvr9Y33wKE8RBF1+XF2OCbwDgC/
# DATA A4mbgEgXAAx71pEd8Nd0d9Z4TtShLTud/oU4shNCd/iD/D9g/7929cqyv/9Xllb/a///Jf6XjvOMLyDp9YUFtRHyUXKebA07+Wnr
# DATA ZreDCgn6lUww5gi3dSn97gAfLh5imbR8nb/9waORLAbi2qPsgEwwZdPCzs17W5jd7B5m0kQw5r/LSnuUmSzHnVPXkP6+y3ZeB9xG
# DATA Jbxz3IROaBaErfD7vM7u5MUF4CqkqtmHHh6Ne4SuM8zGOZyOpWH/UZnzsOm83/1HyV/9FfxT4zR1DpyBbAgDU1JV2uq54LPs8UBN
# DATA 0PoIP+2BzPnhh4nz4g1MxXsLrjTlcvB9fqguTXlN8dVjwAdQldCc6icffujcWeb65nKyrEfFRVmCzt3gsjolwXE6xTWBbH1Wwq+T
# DATA xhvRqvB3Wc30ZGGhBQAYiZlxdY1+2IG7Womoq4LZZHQuVr0GoNV8ZfH7e0vV11vVo/3za5Oq+XttUl0zP1bVi2uvtw72nSf67+WV
# DATA ybcXa6MsH5WgFZh/SLkiJg5SnfSPdCbYV0gLCLlXUihMj/XcfSdZXSkDBLCiDFg3xmfd7KFiQ59TdMCo79pq03RakBbuugbEVHTD
# DATA ScanUpIsr51P4dYJPn4JTVutNejswo7LawBbd7/X+eFY3YuTR3AO1tX2xvFOkgk3vriYbGf5WLWNmQ6TFh7YVbyzati8ivalgeaQ
# DATA Rs90qjVIHgHD6QPc6DB72D/kc/QoGXaOT0Z5zSyb6bAis1fM/tJPy3qFcfL9qWS/vQR5SXJ40uodZ+3r2pqL0oBJ2uRgIpA7PQ2V
# DATA sgR11XJC7Q07g2pBC6YQ4dBh+oAX1UUPiTZhzSqJ3rV1u2nhP7Ve/1EJAnuWl5JLyerVK+q/166u4TkHrrC4NerJXq1Wow3EMXXO
# DATA 2uyCCNXvtpPjYUsNh+6vh/2hGvmgD8lPIBExACWOldik1gGhwQ2gYk2tLYgUurY+ZVBuAfW0Dg2uIoJHO4sMMlgH6XRES41jZDEo
# DATA tqD677mYh5hHWomC2ddKHaLdc5jzSQVX4pxnT0zeZOIsMzNrdSTVQOIsnfOSqTNvCMtWR8YLsERdiCtc39oUIWadllrMO2CWOer2
# DATA +0NkoEQK7XXM1wQg35glexkX03youlPA4d9MzgGUsgVq/jqguGeTRBGUKhi0pD8OG5qUk0lF+L8CE6qoPd3qHvfVhj05VSN5Zwcc
# DATA T5CGpjDZt/rDTWJLUXZbsUntJecNHuoNddhtdU7z6xKfXHWLngLMr1oFcm6wVdimzk33YTvwAPbVANRWOASMOFXV4qVkPWl3jo4I
# DATA /hgNDwhzq1jOB4riLVuFbE25YmOwFzUJ15JLi8nEMY1x3xTp0l9ogaezHGgBXvARwO+RbzbkOSBOQNxfX+epJBp19ovl/1N3jmT9
# DATA mvNDXXU5GrNj5Lw4gk/Z5NoKDmdRjzmjbW2TcCfOON+RWqkDKD7WKMcqplRrj9XSKCat8bpbw+OHlKC6AfD+en5oXqh2wEpU+0aJ
# DATA IecuUUZmsk+SJYDtjyE/RIlk3jdrVNV7pEJ+s0bi7pu1fNCFe10tBYjq5M03IePXG43kNdjjge5cSbGDESR5BnosGdkYwbVag8Ei
# DATA 2iZoiPmiFqz5o+rgOC3XqDdbx+XSedQhVA2iR+iCO0iYdTNP6iCs3VrfXb+xvrPRvL99u6Ju+I/ryUplRj27hNh9p9NVsnFdsZ7m
# DATA EuAsd9rdzHu1Sq+C+ibAlfLDk+y0RSNXrZeKulWu5RlAAW+1hi1FUoRngN+qpVXTm2Ig7SHwNLcl4KCQAUxRu5IGIjgj2LS8z5R4
# DATA rSWpah7jorb5Esgt9kxSAk8H2Ezn70jQAREJRBFib4kcVxpuiHKJn01jxHKerLfCzv0bOze3N7d2N+/dbe7ee3fjbvP+/c1bbvH1
# DATA rS32aKgEGRGmVLe9cV91GSu1muIaSBQlkrjUPvJSOZBRg95y7LL4FKdUb0DcZoq71jKayiLM469+D48QQBGcDQwIxU8F7AxaHj/D
# DATA VM4W1iGAqIir13/11a/ReBkHZ/QBhWoYcKXn7nFndBO9AZJldSyJkTJQH4+VGfG30dMOt1OJbju0w+Fo71MOsnNLApUYNVT0PXly
# DATA feEvoP9p2t3/taqCp+t/lq9cXfP1v6srr/2X/ucvpf/dQjnKrr12B8Y0MKBmVfsWbxSB+sS5ZWVtdQPDXIFsLgNOeXVN/wJFkP67
# DATA ny8gUDs4PXU7B9q+Bu4Wusgw03+BndT8bfJ16Cej7HQA9zuqcDxUR9IBxTvqWsG3BQ7rBVM1hS8wygL5nqHbL7pmkwb3qD0P+qcG
# DATA +7S/7964fe/mu2Wb/hBAPtuU+7ANofec84oSIAoDLcGlIyQogKXTey+TkoAEhEK1nebmzvbG2yUJuO0gcOs0o5A/J5ZQxlpdS+nm
# DATA 3ffWb2/e4lMFYCpcCCoPiZaQx3RDIBYz4v35Ek6VOsAz9bRUnkQhwZdee608q0e2J807cFrd2GhubW++t7674eDW49HEE2rzBV3x
# DATA 8wUZz8IFx+OdVh7/66SrwidMItHCTh4Y4VuBb9GnA5eiaz4IF2LGIuiEF0SutcCPkjutyZgckwhhV9/9jTNQYXdtSd1jiifkZAw8
# DATA Av0bBrGytHYNY3YfPMDcR7IsRE/2h+3SYRn0YavwiH8qKX155TUKG5RfleeZDgrrRWkKS7MLjcyMhZF93BG4EWBAcehBoieToJN8
# DATA /Ca8UfrwazJVDc9m6fzSJfbi0OGmGPoRhhRPgp1rq9OJ0y+eqyY+W4rzrN/Wc3V3/b31zdvrN5xtrCObKVpWtnqX3uxkI1Dg5LL9
# DATA u144tF+bQfFH9iDRGk1zMHR4xiyilJ70c1TIHww7bYzhT3vgV1l2IPqxDVKI+r1VT8lbF3JLwK6GLNn+TOv+xVLcpHvr1b9tVf8O
# DATA IOftn81adV/xL0Wok5QUexeadA45L5h8S55JClHY9UWEZTcAkQaRk0kUvdH0D+n5ZyaDFwjk/a172+i/TOgLxitVumCJ9s2fkOIE
# DATA +yH3MUXGYqA491G/wrrUeaqq0KeqZQ16G6o3Nby5yfVWlSGKD8alGzYDRYEUcA7UM/itdXP6twby1L9/OM4obRH8OBq2jlH4MIXV
# DATA kWtaRQBrag1fwuGveMPSy7Acd2CvNPRYTAg2U9u0ut/Z3d3a4Zq3N/73+5vbG7dS59QxOtuhJeuKrlpx+q3tezc2gI0pMYv0Fjq/
# DATA s7pMrI9HJ/0h30nrSXpDXagVm0HkNv/69/76exvN9a1NOmnU9QI9xaOlzEwwWuj7gBZqKJgUU9yLvfRvqur28qg1bGdt+Av94VK1
# DATA n2pL6v8tp9fjJbeGfcWt9xMzq3Bb8rSWQOoooEF7NPbWAa4o3tDX4e+bhCzWhTDziknLmJMGFbAK6IKG39Xwv1DuGmhV1Y1cq4ZY
# DATA tYbK9Twz+rWjDBjHjDlidGfFPnmggDVPrtz1FK++iihBF93q1qkb9IO0cGjY0g3X+h9oexLTDwXHtA6hA6RXALUrCHmNJcAmGfc+
# DATA yBt7+/AC2DB1u0TDwbdokdHVH/TbZ2oy4fPLDXzNpqzrnaMSPH1j7RKmn4H/lM+dSbse6ZeuWPVsQn2pDSBf6I0xKGxrIJ+X8Lm6
# DATA DE/MNKPfXQPd7SgpNRdXbw+VHEwVlWujPum1UJpTwpydLnKC/fBDranF3680GmkfLctoqaNCNbOkXmnzQnwWnXoxxAWzZ90q1IuJ
# DATA Bu5Pzg+7ag9q4kN6hLFPFkpI3KVy4w1DzNrY3aBlQ86+2Bp0FskYvmiM4eXrauAl7r9+qn1cYQSsmi5HBmBAYq7rZtkAHrZaZCoX
# DATA 36rq88b6cNg6q3Vy/JehCPLym9qwzv/W+F/1rer8K+5HUE851l3ZpPoMyu0t7b9JGvG5e7yYXsYYzez+9uZNHWWhK2PtumI45VLZ
# DATA qKzUuvj6KqFLImdPgetioMSfAHKg0U5BqS/Ip5Ow4T+lp1HNFB4OlUSVQTRCSIdCSZhIF2YbQNB0Cc+KuZ483ZeaMl9t1Vi+DlwG
# DATA /ZfwyqAKHGQlDvGw9wC+wPCho/gKxWBXtIMVi0TFN6jwksFtyBsGPpp2WG6tv73R3LwD/w3lKbxa66t/bTeDi31reHZLx8yUCF0E
# DATA csPqNIZIETjkKl3Bj/pdxaCddAY6dotelTkmXKvEINzMdpgFM1KBItp8GjkPGlJ8Ih1p5PzFUo4aNSayl3glnKxPLyO4B9lI0BYW
# DATA qbz4LkLXf1/K5j+F6E8FuW6buDOW6QiJy6Yf3UdsrewQszdDqF+VUd/R37z3sGwocw+q3Nc4f1Ac/ouikgcQE4QkEKZFP0cVgjMS
# DATA daFRCzssmYHY20p5vs4ztHy1SqiZ1epA3T7wqpMxqqZEv6NeFKN9FM0BPlcLigSW2kngLRedC+10b3zqpfe9SIm7Y/70veyLtixQ
# DATA /frNmxs7O8231I4F8ZZSMuI9ndgO6AktZA0mRiliPtyiYlnbdNaq7xU/ztqgY38IN3o9J6R9vJ7kJ60heX8klB1GcaAzkfIWuJ/w
# DATA 6Kf8WHCDWLCJMeNYUpxwzsWO4qgBJXzHNn9aFyNLI/teFcABTxZ0oheoy3YKWA4m+cpLOrSMuiGhk/FbHjfhV2ngi2hF/dEJYOEX
# DATA 1OOmu+K7fCXBj2xGHTkxNagJUhHoS/4rJoeqnisHjQN7wch4hF1ynuJSqck4n0z0CUIDqns5S/dSiUsDF4bzS5c0K9aABPKuzGkq
# DATA dR4f8yloGi5douWbRC7LYuosrJ2smLA6zlN0mFJd1wSdwtjVb/hnUkkCsqkwzdij0r83qmey1/y+SfniZm9BdV5qPcQdiG2+f3fn
# DATA /haoB8xdM9QEQZIkiRJmEPAqDvwdBg7GlD0Vi8KtP5VkEUaeUSYkOBpIeqaRglYHNYV6+yNWrT3AAc7V0fJAh6SeyRxKokX9cg/i
# DATA 4XTL9rCi504HXml4/GfO6b557+5btzdv7kamWc4uhvydq7NtBIqOrqIVSpFNzdf1N2LeW6NRC7gX4FGElIEQ56nONegmJxbzoCvh
# DATA KXBHpl+G/ZxMi+gTHQMH2hLUjBc99W1e2rtk24RJLpeD3WyGgHFzXNpxGEGsG+IP+06KM2T4JXxT0T6AHEJZX3C5lyFOylbFlCl4
# DATA i1oLyF6J9qrawdU1thzgd3spRTpAHjPPokDg/eR9iEoz/oB4wn6BrEh9gjYr+gPc2/tBdZwu9S/m/8/hsV97GNB0++/Kytpra579
# DATA d2Xtv/z//2L2352z3qG6e/fAWAjBKeRp43oe94ed4w5msm3JlDLkgmdx71G+QoEPE/k8HgnrLj/hlKTaGHt02Bt19Q/AU1Rf6J8m
# DATA bPprtSHDhf9lrMXvbnwPFJQ79280t+7fUIy+eevenfXNu+nC+s7O5tt372zc3cXIBxREIC/MMP1+6c06uXvsJQ9G+5fLbwaf44tL
# DATA jdqlb6fAx2p3wKJ32G3leXILtyMdNfbUMRkB1LwQQ+z1h6fgjMQcq9DWx4evvIYTa2QrH32dvJFcWV4hv0p2yoL8vA/yBw/+tze/
# DATA 9eDx0lL1wePlowePXzvaT5mFBVY82fWUBtpk1Tofj54ZgXm0sEfQk9AYIQLIC5Xyc9oSGDWFzAVwRakka2urUfPExQcIX9IITSU1
# DATA 0kOV0k6710rNeVKudSFPK5umndu5gxzAf5agOid82hKHAKIB+giP7Xl7DyoBoAlsC6y+V9Cam9ZM5nscn3oE/6qBtSmNGLhEQkpA
# DATA TIVs/0KDn5cGDFTU3W7JSwStdszSY+0Ne/lD+EvtmxQwn4ajMl8lhqYHwhEzqB2BSMIW9tjup1riP9Hqd3V5ot+U35yrvZegek7m
# DATA qW1Ve/Xq8r4mY8rspicSLVdI/fqdXpeudlWBZVlbomWppfpyBb/pCmiThDnjX+SBr1f/Vg221vz76v5l9WjRf1a+RNMO+dsuPlIW
# DATA 4JBKyCgiHG60S82AgkYcuU3mO8XGJTeL5DPlu6WFZgFGAE/m6bO6Ha2/BVf23XfSyPb7OtyAeI8CQs3d/ugtgLLxtip41/BM1GMO
# DATA rMbJwYzlG/UvKl3cwWhpZS25RP+Itz3AmoLVWA4zGNtSF/cdWlmJXszmW19MtdgatXyfITGEy8lyWW42KF52h/lytMXrCfWpzfBd
# DATA TyKCzdEF/SF5prjbQfuq1EzAMzDWD9IZ3mrvb2uivLm9sb47i2Ir+s5RRF+tywX0FXFLKyQ2Q0p/3ioGamyUJSGG5vADbrPCz2Bs
# DATA zY2/UcMVv+/eCFSiN+DbTu948563RQv6d3/r1vruRvPG/Z3vOZpO/clZJ+u2me/xasu11V5JiGkCLkl5CYlxqmOSIU0CvbEZzzAB
# DATA DiGpk64EMeZtoYJkcMXTfvfebvPO+t31t43qyOgLp2T7luza5pMPeLZ95TBu24JTJo5ddxGKAfkLk4XHcC9pNRBAS5RxscUWJHuU
# DATA CiaomMGUtNSxnHyngawDX5bh1/LVIvHEq4sFdDi8I4ILHdDoqLRcWV65ZhyVXM8rbDbWoGiMx1vUdX6Nnb/2kvSiM7Sf22XVif7q
# DATA JAiEL4RYgLh/kwWLnId1TWyqd+wipWTEzkrxF9mmrJ7K+IeAEUemMBYDzS82Kh4KgUlFWlLu9zoxhKLpc3jz3p2tezue2jbCWcLb
# DATA XTTZfTmq7rtg81YcguXcg8kCfR0eY+4U2Zf0e8E3JRjijKaqiFpecERI4r7NEk8cKhczKHr5LZ2U9egWJNJW6BdkK93bjzXleM1y
# DATA PVEQNb+lPfPDrRcmhVBA0P0uSPIu64rQcwm/3SPk8X1P3YvvtLobrxH4JLTy0JrqJvb1jtAPHEGIktMrSWh15eX4gRaALLYlc0+e
# DATA TKYibSlUfcDbPm02o9bAndvJPWQ2X1hGronzj7ppq6TBwEg07qLnjKfULTsHGFdS3IrG4OOCe+o+B14lfEtsKG62XN5b3neczzXI
# DATA 3l4dLn/gqfiqKvdq+qqgox+O+ygaUMElmaqmrR/jQEpYsqJFVtKud7rmUyivBNq66QK7SkO04hKrV1LJVuDddxK8VpawJn2NhB8y
# DATA Y3j6rbQ8N2NxL4dy5qiby3XV7n5EYaGLgTIKJ1Wdg6hL+5ZWPmFEI75rLJdx8sVcSyctJiudfaQ0iwytpwv2wJIj7Znw6Np31zek
# DATA UW0IrTANF5okRLJ3fTnSHlXBDg77RxcWnRzXaZ2PMltfjeyRASTwdIZNd0pIui6c6mMG2Cn8XPiVuKbZsKWjBLSvqICGNutRNwk9
# DATA D1RmT32xbz2VZFYg53zXX/lK1IULHutMirox0iaiXoMl5+MM9YGs465xOojyQpwuOMe0Qx6iNapOgyOYpBNawQiIEwcp6Gox4ZjX
# DATA JpJHjaogfqA5qsa7JL5wkJ528hz9fZzNdJ7iYJUIx4NWFxUKXVSPuGcn2WPdgM5WSuU77Yneh9buwGErhOnRwBAARtKCmxDfNfDi
# DATA ZG8L9o4aXpqdu0rB7uawAnMls4lXCNmscQFGIfknDSLc+2ICqYVA5yKFOaxEmKvzbMQP8ZqklwCdpAYIebKt12AS07bQt3th6X2o
# DATA jjq0Z9dxf36J8Z31u29vxBi73VG6ceozpQXznoXU54i7p/024Mq1rfz/0ux0Giv1chmyOLtQ5BgzhTm+pFQrOqu/jhLSTEn3Qkza
# DATA F4Wn8eIYP9Z3xwKRurjrxSdl8Vhqg/6gpJr3Q4UCqTnq7RfWhweFlkMKy5tUeL4DElUSfMc+BXhhbI9PB7lxect6OTgTtfLDTocU
# DATA 3xVMTN8bNVZ0CvA53Ba5AWTmMP8HaRo4KMQOUtwDr7g3CZJejKAnRGW2/0FjBctYSH3cQVnZ+ACDcrC2YO1p13vFgczUlDSM4Y+/
# DATA XphGSYaPvNSAuN/wjwnDAZdcXhr1T9Cp2KqBGxdUYU7kV+jGHDaqeZu5Ozvf+Td+XXqeg8WkENMKRXqQL7J+UN0hYzlFqjAwMJOj
# DATA c/xaqQynudMRqsfV3NGzP0+ly/VS+gdQETeW+q8B7AilvMhJI1TgWGMTeZ22ep0jkEI4xZf1MNxzuhfN2qUzMuFD2JiPcek5Jxjm
# DATA kJR6kOi55fnx2kxgniQmKipLkWmuRiaBwI69rZhjLuuNTxHstKSJxk7dvpeCbIQu0ELxEWrXbQMle+iW4w1FRFZBPjETIK4s0JEY
# DATA d3yDXkQWEY0WzGdBG3HKKsVpgpHPufZAo7AwvXY7mbO/5KXSaedcvaU2YrTybAP/hDjAYA01dQzBDT1XcjPXedGlIlQmwbnqRbKC
# DATA N/PTD3q05Y57pOpfuPjBHpvbuRfHGlcFUzXXgEvOfeH/H5Dpjv/faeeY8f2+VhfA6f5/q8urr13x8V+WV678l//fX+J/33plcZwP
# DATA Fw86vUUImhicjU76vVWIErs3GFUVm+BkthA62vp/23v35kau6140f/NTtEbWaWAGAB/zkAwZkTkkNGI8QzIkR7ICIigQaJKwQABB
# DATA AzNDU7xlScmNU3bZdVL3j1unKknl3lPn77EsWSPJkr8C+Y3OXo/97N2NJodSnBzC1hDox36uvfba6/FbAw2XmcAltaAjAYvT8Qpk
# DATA d7r2+AD97eaUV+DomLzxQJMBK1d64snfFMj7czgNvrQbYAI+BlI6SCQZ8PKb7RdoehHOXTpzlxeKphvRkIodTcf4E6frt/cE20si
# DATA IawwALJWpT3EJ62YL9NqSwUpq3GFApbkqVDmsamAV7aYyJZ4lYAWJGAZ3M1djPGqPgvPeFWGSuhXE7ZkUwfN8f1GF2sQ9G+BkRy2
# DATA x4hHsqTwSPCKCUkiLsCeqPO1ySOt7LJ9wk23Byj0BjNFkJUdiLvj2nZn41Fw3cX0yqXBKeck04mUrE4Mp8F2i5I99MomzAYg8YsG
# DATA U5qw6XrGqEi7T8dQptUMtRo3qaaynHFna/y35Iu5U8b5GqvjMJjqsViZNViF5gmmKHFyZDhNu98TYlKsF5obdBZzRCUGXl4aLIUu
# DATA q1haGU7xUstZamExAxPqqqX/KGVjktEO+qxzsyB7w4gh1Hlp7IRYKOeJ1fVtAFkxHkni4WRhsZRm9+wddorltIsaSvYC/IHeaqrT
# DATA v1QtU046clq3nKKtU81VuCCngp6cOKAnp98v6EkOR0K6VtBNL9nOykxUJe0qDSbBO3duOx2uab9rHKo3Forp1hOV0imFW9D8UcK/
# DATA yZBSNBfwX4OkQGH2RIwAMGp7tZY4jDsbN6fkvY+1UMs53KFmE5K9RHwBn0iUinXKoIkUS7U2DnHERS04seoTjcPoNFrXHOwmw2w5
# DATA +EDU+PbWxvpOq76+Kq+xifcJthPy25+6LRpwlYk2KRsZiHQtI0oQ7Q+XZ4NzTtBhHPF4X4KjAtq8kMwwKL9gtZOqeTVYRZYhMdFi
# DATA 9v1qd8bDOA4wQ4EK9lYhbJMhAp530LcSk1hyYT8DGH64JV/hWFvCIBDXKQhmLwLBl3w5u4SP3j7a6x1Mh9OY43I5ijZmT2Z4S2oo
# DATA zcGAAHm8gc8b12pMjxTw7j8cMyR/wYjFLxjlXHjO0j7YPqSmBjkxuBsrxxnLTZVsJrpRnnnzWVlU4LFe8JKW1ehmLKx9PyqB7Xqt
# DATA esE81O0Jcx9/TGhC/a1XmZguhXylKgHWBaBZT9Kxu7ysWy1Mq4/sWSrh1OMEp4wNVlkjmzTh/bcgDYDldy9Wy7Q/0UrAOCJgRdFM
# DATA baTW6HVkRuNazEyDgAuaQ7BZw1SMltT5YwTTVkUNnw7Q4IdFVsb8UJVcahaalBDzsDOu9Ibz/eEE/KjndbhwAg7GcnIxBoFIGeqa
# DATA MbPjSAggPT5H2Y2ap0aVF5XnT9XuC2rS1OtKREg20gp5Tt4+nU19UHj+/RPdxvQPV8+sp3gm3U+iI3BQ851hnQjyQgJ8QOIRyHOj
# DATA uqAC5ymQHOpIGoflHZhIqIGHFwjYdTME1Wm3i5uis8qA+KVaFUqzPB7YG4OewmjmWl/wn24bK67KHmU0v6i8wAkqBIKNhdgNCUFR
# DATA GqkZuBvip7smxaVC46bxUpMMYTWKHe+0R5BFrDWcTkZTeXFCuFO1xTcWFNPkflK3QBGqB8jIwcox/iT+WmcKqNqwtQENyxxMQTjC
# DATA UyRjZMLXKcq/DIQST4b0E+FQJBgKQrycgt2FoVMMb1NKPIO+X9hqSmOJ8U4GEE/Ujgm4v2AnPAohv9u0cxgYJwbInHn+i7NPAScp
# DATA OPv2/OPzjzDdJmTn/PT8E0ieGZx9KlNvhg7UPLjQfzAQrCLY77exx4zg9BGmPGapg1+W0E8IzPQZVvuHsxcA30S1OBk7k3VBphBw
# DATA vxkC7MmgF3WxQgMeKjj7Qrz/J8wD+k8AYp4sY6U9YIhRADGSMg43tNuOjtA8FvIFhLMy8ac+95XJPKLNrk6Gqgff/wpzRP8CM5R+
# DATA DGhXYmT8iVHFDc9AF52ZVdSIdlkgRspQSPRPhgyiAEGWdEsdh3sDSUTyEhAaw3GZ4FtyAF6kNfU3gUk6Z89DN5mqPFAk0/EW9sOz
# DATA /0GpssVwfHb2XNZWOFFL7rTI5PIFInxBw36JKbWfAzB+iVr1WXCSWL6nVbgI/T+tBGa+bga0F1T9K1EgvAzIYJAZ9vxj2xlXLy7B
# DATA LDSXQicRYDgFwuhBFYvpmpWIBUlCyjjOWr6gEDD0JjV4WJ5+rj3oHNonRh5tmN0CDO9zTK8LKch/PxsdLYXQLRVaw/WXGVlNknHP
# DATA NnckPRgGreFY2AEkxaY5CupRqUOToY1wo1C0THUJ9Zrd/f/Xyg/8peJALzUQTB0K0qoUyO4wmhWt+zKrcLx6T2dXdFiJUYgmGlKg
# DATA az2s2O4gnTkOBwI9yeEgiMsxurI2wvI+vwn3is2mxAph6wXFKbXIGsjQWKgs5Etk4G2RF6JKF865Tn37s6isH0WjGiFzw1eNYmUu
# DATA Em148GVZgEg6/WsuFahat54XEslaHKZkFv5IWvB0vFIyRAtWWGKxovTEz6oZ00+qS1VL4nNpPDN4ClOn1JLMpTiXFmRjS0tEMAyB
# DATA Ft4kkpTCR7k8GJZRNTDCdAXqGkCEIR/CfK50eR9cE3HPYg8RmGEQu1xjhSPGzTm+eZZrthN6g2ed1DX7z2Kl/o4XJ22S9mr1JDTJ
# DATA I7DMmZj4yEU1mRcrlOsAdlMbDX8WxLzlFQsWu0pXUDx8Ya+2oqsy9wCo8dem9WgjxNVInnTwzbqLrn7h3rTXB+FHu/vpty8IB2Zr
# DATA 8FxAsNkQbbpi0lLLOp2C+5bSHkruDSvqWCdV2GXINibK95wCT+cs9y2cSINHFZOeWwhvCbppaTbFzIPSclqZTjo45ftwpRC+9v5r
# DATA R691d15757VHr23/Dfm2eb2+GtU3WNF0AdcsRHwIpEcYOGRRFCquNRpHdqmg0SMBwwhi9Y5JKbCg9atyEUJUshnMWQ0UqZ3OJT1C
# DATA sHEl1YLiXJYjGbWbSF86k+V7U5or7HfpF/M7qbWxRkpdNUbLrsNInmcuvqftuDUmeE5RoFaBSVxPI1eCOpi3MFTBYbJ0iiuX23RA
# DATA K5f/btrD9LlqvCWzdIOazHI149MN8DB2CzFTnxzNkgzmbGpU7P5aCKOpsKUckMHWicETAhHTPuVGEgndfuXG3i0ZKQ8MXFgp5CZW
# DATA KZv7TXxL1hq0qo7zstkYE3I2iZVpNsdBy0zxi0whGNuNShebZj3x4MP6TCCOw6os1VXEeBl4w1ti04wl6IrhHvXbHcHEADAp/MEP
# DATA HG+/XH1PaZqZ/8oER/aMOelSFTYyz6uhoKmmq3q0oEF2Gpr56ky3VmOsHL6iCvFgmCSW2gxJPqHKSpHTPUo8LYbrJKHNmXKb5C9y
# DATA aBLjAD3oTVrcaMnBjamlIUpK7kXfzJrwgc64oWFDPPXEK6aWbKEcm1FMHPJUQa8G25PhaIQoaQcSiTamS5VgOZDMCxNp9WLRZs4u
# DATA i5YlcRYPELRWulOJEXyGJuDV+5XE3FKjlcYN5d5uJDm5+CFlKA8M8U1BGeUuBRCbTBX1rA16HT1u4ACX3ATM5W68nvQ7baGuBoJ+
# DATA CvcWiv6Abc+upLp2yX3JquJKtyJ3y6MRO0mGXx1G7T5Gb2fvUu/gY+YVeGQa+92Z8+14ZEjkBoC6lvhWSFeOXXtCWvlp5ht02CaT
# DATA D+DFpW8biQ1DC9hYBnLV2U69fHj6F6VZhWMQ61YRXB+UHN+Aco+0X9/yGesLVO3lyic5Q2US+m2Ve2LpfuCbJjn3NbE2B3LUMSAv
# DATA c/7kzJOKvSvObaQsF3yomzZpziD9+8zjpM5NcP5L0DUGpmb07KvzT4Kz38OZEy9xLgLvCKACpLCUB23do7r6GLXGX599C9pKUBz/
# DATA EVTG36K6/DPuwG8vNDMpmokc7Nu/B7f67WPI4EHKmavXqTDnuHlTni30Fv02B674unRqCzVJ0cHUeuF3yy8nJU5AFsFQtGrbpU02
# DATA /5aqUXntoB3nuPEfuGORtz8pCuFoWVCQW+MYMwdJZ+XK8vhgCuxsE+8UpJFT9L3Waolto9UqGm+CibHV5lcKodLyE8w/qENqQCZx
# DATA Z8iJAGIhrkiLGeorpRxBWs+o3yUtJ4VtkfjEZln4RVY/srGx5ouwbtAcJ+3syGJDFeBUhiMK/JQ5YdDyjGIT2ucwAct03Dc1ft7u
# DATA lVFxgK3MGIRyGcNmIPrveBTVVMIwNCjW5Dv4B96K9akSflUM46TgpGrs0mRmegeHpWS6R1gcAB8ipy+xmzvSHd40rN+23wRStDxG
# DATA +dvIc2rI4TT1Lh/CV2m6LFkKr+OYqQBJNhYsgP+tcftH6JrLxbveI4mN0zXQ0Ub5DRqoBNu/EJ/1KqupQ5rbqAdTNdUgGVHrG7pb
# DATA zayp5eSLJk+zdhup9jcfpqLpQIff+SSH3y0DAF5RZwn8pUwBSsmvqaclVgmY98WktdDu0WohBbRawFRardDjekrsJtVLUmXm+El0
# DATA PDsvB5gRIgf9dQxuRuHZv+FW/jnt3jkNQpYVEuzKbwYekymrnEtkGOUcRZhWG3b0b89/C5VAYWRQhU3+Sygd6q8EghKfc2sgMRJW
# DATA /Sm++xFa8lCGEzIBinSlQLz2ESVaAl35Pxo5w7FlL4B20ZaFdQICLZw2axCeQU4DBikeU0qkwuJ/jQCuq4z/woPqlcO/Z8d/LS7c
# DATA Xbzr5v9eWlp6/Tr+6z82/mtLw7xjoo5oTAgcpN1PxH/Fb4rNSTDLvd4EUnFJJweW9uJ8MWBJ1HiZPbHF/gl+pPjLR4Rh9sU/+/iw
# DATA C5mRsY3+uE6Nxa91WyqxW8lw3jOlppLlBc/ycg8AK3qTYzLgVi3IZzvGvRDuLoSVnw3BgR6ip+Eg84H0aSePdlOtGBoORdLuWixq
# DATA ZCMrTr5RXbrTVLjSneEYEFQ1DBAGoWuPVkrrZsAhKHzVhLUpDqX4SS9lApCaGWEY12Cr/mBte2fr/dDGdzKRnajcg/5wrxDelNiu
# DATA lmey9AjxVHyRyg2PAUtQs4PHZX2QbBK1Op4JzpM29wHUv7KxtZpMyAwlZULRqjlLOmKSu7xn6gxo3DnVD7ikXWmkk7267hlQryhr
# DATA RIQkMXdNmtkkZZisaDbobqKn3ozi5Ar8tP0kKnvtoQTXAQ8C0D4vMW8DHwv2BHmCmmjnhuXfHhBeFxxlTvP0UQvsL9XR7KMA54YY
# DATA 9P4OIaQMrFekYAgEgMIMSR8fNfMW2YRLdgoLxZJe8cNYmjS9s7EB8JXvI1Fv225RVIaM2+XjqI1Bhltou1tGH3PtYj3cD8iHlPT+
# DATA R2gbYO4tw1DEgS961u5IipVJ64gNO4DgWQtBEX3LcS5DdmRe9/E2DjM8NepOXyU2WKjxtIc6dPUzIazTmmMdpiRvYKU9rCWjeGtF
# DATA Jao1XQpKxoILi6cJ/oUve6MzDKV/rxsb1gvLqJBiwZDxD0U7QGEgKDmm1Bv3ZDizJ499u7wPQcMni0ule3dOQ79jIpSUl4WvbKzv
# DATA LK+t17cAs7O+vrNhbySKkC9iRLkJDSAXfjE8pKfTB3wxHsOnhO2mJ2A+heNhMGhvOJ/5oE8/rmJFZlRxkZCS02RULMobyKwsrmXE
# DATA W6RYOfTueIFgGU9YDHjp04AaKhQZR2AQqtZHGVORK8bHCw9kFFmB3HaCGJJxSQ1VXNOM4XQMBx6FiNSDFHMAPZvjzi1K7kfkWqYC
# DATA xkMfmpy3j+zEmOLxPOeDs0EPE/YCgD8s5senXmBBvWg9Kn+/5cdMmeLEJntwrJM5VLLReDg1nthsVBYaby8lGmmDDA43sR7uakq0
# DATA otfJmkYqpR+JVKKpBszE1qYgHTDPDgCZxFldTxWvUcZ1gMucuodxReZCDQemEjgJQYh5WVjybk8KxSysxLwpUwq+nClmrCmNDPne
# DATA w+XE84sLCwvFYjZ8YvYAbbwnthB/rmSf92+O3MTFnCDvxOwathzYtFwNOUxXCAToEHbqShlUxNzMZMm51LM+GWZu7mH9wfIKyZaU
# DATA 5nz7O97/8m6BEkOB7R0YqItiqgWkwF1JyS6nM7vm2K2SIyEBgqejER6WZzQiraW0FFJbaAPWzmzpRcNNiwqL4iAylDWtcSTEPjgr
# DATA SNeIqnRHlE4T2R54xaR0r/EClH/YDIiC9MB/x3dM2Xgx2gvMybhnZtWlXTsMOISMTHU5IpyVAqtlGvMIM1pKFBzerOFlzDAMw1Mn
# DATA LS1aDgQeF5UppyCtwXR0kJNKVWyHOhWTiXI8D6gtLY8qyt2uXvaA8h0fTi5zMLnqQ4kbCr+v/XUsYd5YKOSzZvr0rHUNDKs04CfP
# DATA EImicmAM2OSsf73itMIPz6NlgaSDzqzmqTVANfe6Jh6XvlvMF6nu5fH5fM8uEZFuclBHMYmbhb0+U2R8GGNnUeZpyqwTR+K0cYGT
# DATA Rv5ThuXn3Ujmo7ng6SN58oAxNX46/IzyCtBpwg+4fZmjhOEdrrSM48LMw4Vz7sxxtHjJY8WljhR5jxM5jxJXd4zIPBxcwRnj4ueL
# DATA FL8/TR5zOU8i+U8hHpQQE0lCHzkw/4Wrm9aOXOKmYKVpgjv4vkXdeEWJY6jKnCFXnl4thEVJDa9sska1IPksckUyFWubDKklwVU3
# DATA 35TWtGYql9zn4IywfCL9oTD/aJZ4gdT0aO3B1vLO2sZ6a3vj8dZKPbQCbaV3EocfjQjiRjN1Mbf6ebrkzpfJ7UeQZoNgoSyjJe5u
# DATA ULjWo/OTtlmQLyYo/ZVaDq6dMgC4nFT6t0dr24+Wd1beSVoQQbfO9Qu+jMRNG4x0uaLZIUTY/LPvXigZUw911BKQLFCDPCeiqx1b
# DATA X2TdqANtadOMhXWUzOhGL5mp0VMEoSWUgnCW8gitdKpdtelpxqyT8jLWOQzcvlQTMo5jgcouc+ZqgMRtZESub9VXw3Tc0jyHJhcJ
# DATA J8+obde33l1Tq/BVFCjiQOz/aPYqEzKUtHzRbh5DHJwYgmBvPHwao/J6NJ3ElbmEZNPwRC7d9C2cZiKdpE/DOjsz9SVM+K5AkLJX
# DATA SS2MuCBz5jFAc0vI5EAEtCSSSKtpIB7GQVP3JCeyrc641+D1hC1lwUr+JsgWcwFwroC5pKSShitiDHLNyRnrutYDaB79aJrbA7cV
# DATA 0zpnUeTyo/trDx5vPN6mKdlZ3npQ3wkvliPQ6LtOFLggA+ETvMvJtYWCAxURYohe1ROipzwBtBWJL+HZ71T5yExBEBaiANc3mB7t
# DATA KXUGWqyRjwQMjMYYbFD7mwpWRCKCj6Ix4CjEiCmEiGO4KDGKDTRGymwNHkeYbVuJ5NgCrju3VuI/iTLCsgRehTbCWFYJu6JRGTP5
# DATA XAFhMEImKFtFyKoSUHvSGRlPwaztQb7MwYGG7d0U0yfO37i2YHKhRfwQNIq/xgwdbBnmRGUl/QB4f+lGZ4BTQo0mBChnF2lKwM/e
# DATA /n6E6pm1TV36EQRcAlhn0MZ2VoJ13CGEOAd03B4Y7oqQIzQCuEIvk3BkSGd9a+1LYnnPRMUzNBDpFcxSH0iB1DpdMBfhPdIROoyb
# DATA 6OFZU08mRQf9mNlC49VUHsYFnCifR9YJKIdHZ/HpUhOhTpj0Lhl4lnbMnwlIpXQAs7Uep1cjQL8a7Ag+qSYEFhg5+Ui+KqcP9qsn
# DATA EbLecXzYGwFi7YDgjuRBq8v4kwnLkm+3MEfVu2foB3w7R06sr6TxwJPhHeIo2hDP25oMkVoMUshpJtCL4hJIo3MpOJ7K9sPGnopr
# DATA /VHJ3/0p6dMS2tfIT8u4Mhw7tkrVllcuaF9yi3LkbI0Ing4ymuJZWCxm8TqvIMoMU1J3EbILX8K7jijPA7k/CxifL9owO8nMZmZW
# DATA CaJgumxGh9KlAv2h7KjUKjNXsh2TlMefGCB7kE9D3ijy9jV9E19C3NO9kGKedIQzXHfNPUpKIsm5zAqzd89xLvoLA01SLRnLNqcV
# DATA 5KVMbVzpJaL8CWSGLeB0lDKdOl3LkPQwT26uyUNP4pCeSFMqpVm4nlhCyTBz8qs1XF+NQ1dKG+gVX8VaDJPOESU0yXp8eWdt+dJL
# DATA 1HA2Sxg3NBSDRaw2SgyX48WeMSTcxEuoWjOcPNORFTC1rn6QL4OHiMx8bPee9xxvi2bvPDP9SXJ5kehellSDwumg/aTd67f3CGQl
# DATA TNNHX8lxMl1NTe3C5InUwJCDs8WlveGwb/qnqyNJRnkUvVylfjaq4oDXdPzXsVTdTH0rq1jt/5NK9qcekFR1im53jxkSRoEsL0lM
# DATA EwBr4Jy7uEUcDQW/Gw56HczKzc8TZNchAFomHvqRKsIHouVfLhdeKrafv306dDz7tyI08Or7yQVT1NLGWD8NhGQjVyTez1iZUJqD
# DATA VuKFxk/pklVOsh32us9oho3ckcWONRaohMLIVK8ur76vfIR4V7UU2CqcXOusdYS5Fu4Q58CE146MS5Kb9YfiOJ1fX72xWSdriK22
# DATA zqdn12gPVotla1NaRAHLWZIJoD7YwokjkTTtCjEIn+qTyBBYKRYgNnsUbxYXFhTiRGfYH449xZp2YoPkstqqWsFgFQrdwtNGOWFS
# DATA 51NMilrJ0XylxjNuClqSK0mqUkEX5i5tqPom4sRCmj7Q4MnZVeCmaLSdQCgKoCv2JuI5VgcCFBWYEKMRaHwwc6lU9s2SD/5sMWBt
# DATA 6FeNYepDdTWNKp4jl3x4pp2FzRygLdheW38g4VtRc6/0fSYpsrprA+MYwXLVbffBSMTiJ5gGEVES54nDWuJKILW6k8P2xNArwNRz
# DATA iRgzClRAKokDUIWhnmHydFiWBKEzOkpbS1smw0GSqDCuZbd7jFDNqboCOCutyMdIVBGtahHEWQ1AMMW9UMqrNANWlyiUTR3K7eBC
# DATA QwSg7SZSGe5j5OcnCcs212i7yqB7k2ylJ5zQuqdVAbRsHLHJPFKL9UQLreYeQsXRMDjZHdBqxuy8PCaJ82T19sLiwu7g1Mw6fjQU
# DATA h1JKrkSdbXC3mtSUJ4L8j6yxwwUJintOUGT6ypYwWx+78lIBgNzCOyLoWMPUBET8PIPQ4BsECsgDZpeK5M7lzkeTzjw+N68JhFR0
# DATA QA7UxaKZIkZRjf4OrivULXsKNfwxBhML3lWTaYChcjkvmt2qEuWUXwmRaUrglS6Fc35AI9+AHaOtU8pJxiDrI79lIrMISohblO78
# DATA tOhkyeI3rcMM5kZqH0lvKJNxebJ3p3Cwd5a3W6v1zfr6an19R/Izqc3JARmdlqGectMbUYNlP9qxP0v9BbCK1Vn1AjDELtxwU0ep
# DATA 4nTpqaoa2t86b6OQI2za7jM6Fm3ngA0puPdQnDnFAe5N9liSu2QgRsj0V3/VzuARsAQRHEGmMlKuxHAMEIy8PQiMQcR9WCuNFZ+A
# DATA VjfxBLivnKYaRh4icx5g1KGYZmoxUqCBUsLBMLw4wrKG9cl+Lf/zs+GYU9+0AZltyDXad1NDcvOpAS8R20sO/+1+ixrgRuQazSqS
# DATA BUf9Vh6KTh4lVaIKtE8J8dXhvVnF6fPqCVBF1YzN5XWmg3LhidOib/2csj8YoIZ2LVjr/3iI21QSyQ15q9kx5hJ0oE4KBnqRH9TL
# DATA wcVNWR0ZpCxxczFpaKgyeEctdtRykfvUPKhYDfL86rYnUYIIvc3x+ZOZfFcDHnKpCWNcYtK9Wuzk8PP5+GZiK7xgOZS+Co8PGDKe
# DATA LJB37hwUb6Zb81B/MZfhcav+aEOc3VGrsLKx/vba1qO6A75hL+6q4zpO693eo+03HCXovl8O8nmHY7bKBFJG01rKSn6Vtk1Oc5kJ
# DATA QeG2SL2M4rc0hMurnDvzIEppIxnXc1ZlNE6zhmI6AKjxvGQ5xczEKs7wJfyZU5aGN1ZWZY21hBYAjXTOU6GQi8dtdaGYGlfLJXpI
# DATA Kdl2yF4LsgQStknhxm0wCCWF3KZ31EHvkUXMyY1cb1XsdZqGlWrskSWDK5nAFQSWohA0Ucst9wGpL2b1vgdXFYJ2iIH6ufksvFXv
# DATA WjZZyEWGYsb6duWLC9RijaNTjgsQnCKaeKownpoO6KCdiN2gw4yNXsCBRAmDlzeSKrOX3FPON4FWB8dGne5z5Y/EmKnYujg0bmZI
# DATA hgmbmw2ZCyPpwuSaoQSa6pVFBHSJ3ZxOp3LrNzhlNZH2SzHGqnzbhkZKA+PQEnFOadz2mnLlckWiL4kAZvr8J0X1ol0PK5pMPHnp
# DATA 9S6LMeIAfAg7CvLKesZUWmh53XQNpWxRZtRx2lyWmFNrhfJmO47ZcVQSBIMF4oGnI37DSIvfqM9BPMGONA7EYhp0Nm2lTs7wT07E
# DATA 1CY8cnL5ZRQvOrGua7bMtsU2Vyu4I9+qkPHfgenKLJoN0d+hGwpCjmODJ5pOrC2G71jjANcoIgzir+Lez6PgL4N7d+/evncRb/T6
# DATA +ruGLKSdUsGToweK6H5hHP6tJwy8VjBCA8rNW7uV7N/FH1BGkyx9HcSSVB4lEJOUw2bNctg0p8lx0LQ3L8qYRnQt84GtPN7eaW0/
# DATA vr+9srW2iSFCW/XH23XuG6hDqGjBOHYHyqL3cuEwZPd0QmDMeHaOS7JkdvvxopaK5aVkeuf/tGaaHKpFmkZ/LjqvXSXLxs4QExpI
# DATA 0zzAZA60tTrRUmGY6N2A8aKM4aIDiQ61Y29f1+ePgl9fLoo63ykzJUAuZWySiBzcmIZsSLPBDWg6EJT2SrDCoHIiaczoiTgjr9dX
# DATA eCH/9eO1Lfe0nNaGhPMBTE03D1iHre+/cNZCes2bszBT4NOS380TcdSqqjbjwcuTSMs+Maagh3hzuJyeZuRUS51USOacY+EknMfk
# DATA YAmBIxpPWsxrW8xY42RkMrGL0kskG3StOekDnzAPuMzmNPlycktoMAE1jVw8ykPAdSaT4/GYBuJdKg2J3oMNn0xa7XmPF8vqxnvr
# DATA YuGv1lv3H26s/KS+KkZL7HQgrGOp4D8PpmP8MefSuS+3p76flt0zhWKSdKHT6snN3X3P82hmCj/aBvXDvBEU0zPEXcgTEKUxczXT
# DATA ABVLbldUM40Uc7zBXiZnYFrpvsyRdLLlTqH9NF+iqTz2vD8jG1726s6xiL8Lq9blrVQXtodlWbW+o6yEr8JeTBlP40jMovjSP34T
# DATA D31GOJGMhokjiM+mu8N+H+oLyKGgMvef3ubjs2hdnS3x6q2Dl7ROXo0t0dr+r9z2ldx6b94snISuKUwiZc/anZBlJoUafeQC54xZ
# DATA FrX82Sovb3u7hF0h01L2nefx8jpFzko8aTpFXsx+dXG72MuYa3IbLZJZ9TLU78mQiqQBwbKX2feyDHBcuDKsYTn5X08zFl5owFNM
# DATA jAac/EsYzy5nRpKZArkWJ+NyZt69q7APXTYn37VtKcO29H0nLExldGa+QqKr6djWMDqCvo79S0HxpKdS8Xs4/EJ6h7hayoJbXVHH
# DATA Hxpu5z7bQfJEgmAQSkdKLrE1ckoZPjuuhRLYJJyNXJITroRxKXyYFHNXdWbMNfQcEmkZMmwYmRxRx8CI7XGotAedw+F4thPn6tpW
# DATA fQUQLNCHpP5oc+d9HUfZk/AAF7BlWFYZJdVJSAmjM0LkR4C4ogHKivW8RJvRVgJOuypGRpGO8sHNFwqztfFTo1AiSSO8XcYq+wOH
# DATA 7bbUtFe77KlbXlpHNx4tryVUlWi3zo/gSpr0Xn9C56Q+xE7XRAEVxpOWB0+eRbRqyBmVcb5oUTOmiIFHk6cw8jPH5vTjq25F5sxJ
# DATA 9AUxc38lqKNV/+na9s52mFiKpLphVpOueiH2Z+ldevtW95NUbnr8LuuYmnHEPDFojzuHvScRn2y5LHS7DYaDTvSmTEBvqNNeDaYD
# DATA BE6IdI09yBrTHnAcRgTGFEocszeGZa+dfLm+NJWMatgFXayNonPpaBJsIRskwbkCbM+EjvAUc1lkLRepAvcJOWjz8gg/tZzB9PPZ
# DATA XS8RHFdr+IExEvrlzqF4sYDvFTMwwK1UbuIR3jq0/t6jqK8dTiaj6rwGeq/eXqBQN9/DMM1yGVTGGibYp0NKWqhLZrstQJoTO37X
# DATA iE6sgmeVoPm4DH6Zo4iCM4WYiuqTatCw3EFUVUVH8R6OEBdIPL8fLi69XlkQ/1usnsDVUwyRcTX1xHTgjRMHLILErfJ42E9zL3FL
# DATA Gh4cUGDzSdgd9zAdMRkpy1IHNBxJ/eFJeNR+VgbTOzy0uHBEOshnZe5veDs8dSugmNPOYdT5AEuYiLGDroYrj1ZRuhRUhzwV/92P
# DATA AEnhBs+7HgwYhXk0tgpZeZ7KvFGsCO4zKIxrfynDzTEl6rgy/OCthepisVjpIDBDoeg8IW4xcoIoUEg00PS7yOQ5sFlfELwNuJS4
# DATA sLhEwajjSWsUjXtD8KQLlxbi8PQ0bXOFEW/IyRLHuJnAHnC0o6+2hfpEBrknnIhoWpLzTNHxumm8Hbht48syWIIhGFTqbEttQvZn
# DATA 640T9YZoxal6C5oE2XNgsrS/IXeBC9BNc2WLNGWttZB0XJUUsy8Xd1ZMdNAwsMvIM4sJ0MXqUmVxsfJDIaKMeoMozMEUlMETRufB
# DATA xmr9/uMH8PCRGL4enNsmnVFtIcRRlPwgfGOh+gYyvDt3blfFf8bX+Wl3hFQsI+J8/EYPE/qEVX2RadXxUMmUZQiDrc7Dv/oajUx1
# DATA nvXAlvc6jZlsAo2ULkmShVkOXjudxZNJmCpLYUocFlz1/nfjfudwL9u/uIpgKoUkpTgmbDcKIDkvnu4VLcgK+nL6EjA9qR6BpkYt
# DATA UxmaqvfPoUHtztYoyMOZrdv0KqJy28RO3cgmQha1IeUY7RmTl1d5px/HCCokk/pWlscHU1itm3inIKHvQGHQaonZa7WKxpsVQd+t
# DATA Nr9SCFWEO9AsoS7XGqHSp5c1DDSBtKB7f0hQPhM+9LAmQ9tfpuNI8eXydNznO3waKAMwOe5gIFapvVv5U+JRRdALw0fgSbLMQavI
# DATA vKZxVAa+o39RSSQbuZgHciv0YTY0M0amXAbyFU9DFG5tE1Vg0gHGkC5NJ3vbgShEiR6RA1MT7lpDZI+H7rHsa+/ITkNKRT3DMtmq
# DATA Qp0jA4oJ9uDvIIih2vVY3InRpI/P4h94OtaIU/CrYoMpeCnFRZlAr7Xu9GgUF7wA41guaTjwq4Fnjr9NPhkNYkFerXbc6fUYYppl
# DATA +X5WC6PQUvyi0R0fJiWbmAF0BdPXyTEXg6evwMtJnktNI1YtcFpQsrVd4IuJmiu3PUU1F+pVx4Knh14Cxc8aYj4v4HdloaOXUp0m
# DATA PZ2aMRe4rDOoQwKAqdZeZsJdnpFRnwve7I6SoW+j8WblyCVaZbCtjAYZeMFuW+Di5SvWHNIEMPF7oOccBf5lEGZmOyR3d3svddcX
# DATA q9VYNKiEdZti+DIrVZYxkKDxCPG86qF/FtLhkVBXTjgHhlo8u7tyUzQyJ7PCPzGx6LTZzbsQs6vVG3DVEX3BdJFd9cUZ0aymWDt+
# DATA AkRfOUOnNKuYvk7IvZJS20NMm+VH6d1si6eXWDt6e04CJyXsEsleqOGUJorGQjO7QkMESDtbGuQu/eavYra0+OV2VaMapc2TLNm0
# DATA lEuErWyS05hbQtQVDWuh2ajVwia1WrAOWy1uEcxx3DsYTBFYsQBf2/3K9tqDnfrWo1Kgf7/zeNNMNE/X6U+BCigFnIrlZkucxI61
# DATA riXp/0Ky99ylnT9JXNg+jgWt1qEW7coJGpbhk2g0jvZ7zzL8P22oXitNrwI1zJUY09M8cRSOMSO6i/acLtWIFp39c3D2p/NfnH1+
# DATA 9oezb8S/XwbnH51/LC48Fz9fnP/fZ58HcP38Y/HY2bdnn519dfb1+W/O/1E8Cvd/G5x9BXee48tfn72oBGf/v3jmuSjuxfnH8Pbz
# DATA s8+g/POPrOcC+D9U/OLs07Pn4slvzn8Flf+9eOTLs6+D5c21srj6rSgLanr+JrTrk/N/goLE9U/F99+IX89FC5wGP8cGi/LPvjj7
# DATA I76MBVTcUzbpcJdXVurb2623l9ce8oD8myjrW9Goz8Xfr6C0XP3mSv+EL38pnqdKA7O481/jiLyzs7O5XdbjUgrE499iLz4RRX7D
# DATA 338trtNrH4kKf+MfvecweoE5UM5wnP9KduBP4udH4imYon8RA0ePQWO/Us23xuz8V4kxQ5f11ttirFqPILbnPhiM1t5d3qnj0P3P
# DATA lMnDDop2/wF+ymn/BkZAXATKew79JSsLdg4agZeMTi7cW1gQTf//ZLFyxPH3c9Fw0eNEg6VBUjccG+qQ6Ldnvzv/lZhbosGLkGWA
# DATA zcNBw8H8I7fqd9jfz8XXxXvBT3r3Uxum4wM87UpbOr8TX76Adn4inntRwrtY/ddAmC/k7+c8jEiA1QD023F1nn0Oo2fto1EfvQET
# DATA jUMK5aZZzOL/oRpEqwSp/h6Ix24ZVva5GM1PsOKPxMNYlpg3fvVrnq6vz38NlO4WgDT6J+zJr8++EMV8iSPRnk6GZitP05myZIPo
# DATA QqU5tJAfzv5VlAzT9FxwiRcJxuFZKTyZXyAFwkr8ZcayFl//e3D2BzEnv0Da/hpn4ivx1DeCfF6c/R7vUN2/AXYmyvoKp1dSmeBq
# DATA vxJFiibAXXFPEOXHFdg0/uL68+f3mfSFDHT83daxID737tzBv+Lj/F1aurN4T17j668vLt37i2Dh+xiAKajeRJX/h87/jRs3VqLx
# DATA hEKxo4CdlEAK57yy2vhNusXoabAlLXHS0YvCJDBou3eE51mpDZa/qSDS5clrcH6S34fxHMYRgTWn39sL+DIcLuQjY1WYFinVlWP1
# DATA VbDQEZwv5qhAlo5lgXSWLlmGrRZdjEsBnmhYyS2OAoM47hduwsGghCCnHJa73+714dzGTLoWCknkc+CRgtf9Avmh5IWbdXEQAM4r
# DATA eO6L879nbgusmnkly2MgLODG8S08KHZGEtksGe4FMltRxcdQlHjqK9zan4cuMr0hcIvOFxoh9wT8EKEvkMgRUqPVoEvisNYeTaA3
# DATA w+kELpLFUaFa3zXcXhBHnOwCnWE3K4ucM0IeJO0KYVxJZ0ZNga1RuzcuHA7jCcN56FslSh5kTl1cC5U/IHlfyTfZ3iLeBt+03hOK
# DATA EMLDqlFkkdU1omADMR/Pc9ardow9OLF1EC9R7MwjiprE3+HuYHe8uxDOVNHSgQUFHyAS3qKlfClEigCFORAeQZxm8VHIHnheeHH+
# DATA D0AMIGB+iq8IKknmmR4ZSBLQqyQEwOLC0p3gJv6Z2eB/T9IeiwZMwarxIILIxou+laXYiZLcC1O0FDLHL0G4DB717qtUf1tRu4ue
# DATA UEE8dNkRTH30d1NwjwHncHChncaMWStRjMH2ATRUUQTQIkIXc4zfwItTXCXVxN4xKPyLaqKtqxTMwnwgfHZ34YdojBsMwc8BvqFv
# DATA RjRAk8ob9+6ggw0yClWt7NWGKGV7+6GMNomDLmasQkzTXoyYBOArNGHc/DfFMgE1kZjIwc+j8VBmNaDgEn6eVqxKWLUXdodRTPgG
# DATA 5rIJpSPkzJ7A2hG/9OKz+5Iz2NhE5UlwSi8ZgcT4GbBFoCJHNv89rAWgLTrRPc923byK8hUfgHHAVe7ZKwoWF9JjhrYQ654M2rXt
# DATA PVc5Vy8/TxeYK/sMDOcgkPDpnAlH3U9hlzJGVHADceU5HoGeJ84mOTjl99IKTihFskTcJxIA8QEMgpb8wL9pi/y5NHC9GsA8SRiG
# DATA ONgbTg6Dre1lXLD1ldXt5TfFBsUpco7ARRDvHg27034PMXMMdjWa7vV7HUA0ThCBuCXYmEUPPn7DzMxT0ki+Lm5Jehq1IdUJmX/j
# DATA uCrLlPxSOxwbjXul5lSSuSr/LaGL0PsGbAdiGr4Vss/HKOx8LHVjqLDzCT3nn0g/TDDXegdKrxa0rHfJS8AZq0o3AkGmkEhlJMqq
# DATA 4GMwya3JsBWLBwfduIAVyuRgNUoOttiE1JOSMCqD4dOCpI3KdNIpVuCXaMXRqDCDd6G891WAercvaRT4iO8T/OCs/k9wWv+G1JvP
# DATA z/8RVRIfnf/WzoLk2QNVEMnoeLbAZVi+0mQvva1eTozj6YzAlCUxRJygjvkQyogVHpLxcG4Ep7P/QUOHItPvsVGxI3shR1GylyFk
# DATA KVWPGOCPBA1/jVqRL8NE0z0+wT4vYOOFhB8wjBnQdSGEHFmdQ7HjVEbREdmPek8gYSf8ZAGl39X5qEz3DyzFsJ5QHkpZ6zzctmBP
# DATA LpSn+Ox/obLrc9xcP7cEPRAAbXnWFAndMRWv/xEPN2pUUU405FnRQYmQPrLkM2p1MmrYYzax8QFBgBQD9HOx5nGQiDM4fW5Phke9
# DATA DtflDpwqx7KFsPkjf7Wia27YadYsGYiFWFacEjU3koFsnMXKJr30UNJEt0dOP90oNPth9EmSz8tkSDLxKaEKQlIkPqCLdQL6zhGs
# DATA 8RpG35HrPMIQ7/ee1cLKpB+XQ89sIlzyMK7sd4HzF8xKwqd7IRqWBEuP2kdu1iy4xobLRMeMJ/b70/jQCQOE+uLjQacgnxF9GAwL
# DATA RjT3MFY++TTpGORO6xIiFftGF5C7ocSYOlfMoxVsXlw4iiaHw26JcRAcBD4zRTk9YEWXyUzkxokQriQPhfduv3HHcxv4WfDfgoXh
# DATA wuuvZ/HY1fVts81VwQvEVv4HZewwjn7ATdfW1xTjCNBGIG0lyBbuiTOVgzlmqpIqhLTCroYaUkxiqJmvEuuAnX5wUAgb3UHc3B2E
# DATA t7CbhneGnK+ojxmpIQmGclsV7ygfvWh81JtQ6H3hBO60Ov3htLvfb4NJf9Qjq3eIgAE0b+SFoB7ihD/07kFnSK/xW2rqUl6VKSCo
# DATA nZRwwm1EdMRJjjyNAzHQSERh9sYoVslDRk0g+amnjWTbT9AdRYwosDj+MeYfKn8HFVLBhBOz8kuc/TMQhzLcEhWJ7eL8H0iA/xoN
# DATA vbj//I4NIN/wgU7QYFmpz56TJRMeCR1kOBPuT/aV4XlyixT/giT9+dkXojKwWH2kDXCf4IZnLAarfmZ3lwkhstgulQYhupWfDXuD
# DATA wn548sEp2M+fgJc+uaKUrOGX2T0qCKuIuXeZ14CzuSG1IQWVAsl2cgiCPiWcTcVgBbOdH7EWIwDUSAw6Dg1oyMqt3XLz1o/1lYoJ
# DATA Htk8WSpB4lAsbbb4kqaypUWjefqh4Azo3xxygAS1NryFf2+FGAuBVC87YqaJxdnuxxod1N5zdeGJx+XX+Sft8Xy/t6dTAc+Ly/OW
# DATA XJj2kCEryjxBiotS1bfkTN3CAJDwlnjtVpiMA7HDyIy8Q662w+ibKDkmdXR+7YnjIxbcqiFLuQVcjKgbiy3mbW55ZuIkw4nJPGuY
# DATA QTLSLZ7WCJzmxjLVj1gIWLpO0echYZ1Hpd05isoNIt5mQyGeAlQQFzib1zhEK7gOujz8Ec6JHyOz+6PF7LhNJBZQY5Px5VqjjU9k
# DATA arQvsJgUD0Tr82d4RH0RLK88qit1b4xGb7GZjaKOOCCKSSSdybOos41Jbf5uOgT/xgB0Jl30dexMSDcTH0b9vrxP+hMhCLZHtIth
# DATA R3SM5O4u0NCu+IRG5OQNunjDvPYaXHvtNW6hQR+UnIobzH/D4rykhVuhDCK0E6SGjceD3kTIGqtGJMRWZBvSdh5um2fk3cHyvpBl
# DATA ahzxVR6CiBixh13A4dJc2+7gvTbsFt5nkTdZjeGQHNGeHQgkEEJSfDgUzz1+1I4/qC0I6W53oEa/dkMwOhrTW+GNXVAS8UZ1786d
# DATA SwwQLp5cwyMHxhgUsa7EoLX70KfGDpQk3toYrLSFHN5tj2s3y+J/wcLt0uLd6sJCFfiU1fUtQVhi3/x51F2N+u3j7ahTu30PntoE
# DATA pXwMh4HaROyxWP4aWTabNLpR9/5xDRsfq4F1xsITGnOpqJhcATESS4IiWUao0jPlDAV0gPEXgG9C6r3JoYrVHEtJ1vBVbRihHKZW
# DATA WvxkvaHly0q7OgayUKY3K0wkZqhAFTUGX7HTZq6LUTIK5JayxiVvSpmWgydrMrNy8kmL80/HOCjuW6C0GvlDSxx3VDXghhuzq+1q
# DATA V6R1uV2x9F3tCmq82nYkN7TJ9IFNuCuPji2naamqm12N6ap+sToNEjKqNk6g7YoUBkXJfAptV0wR2l+wE55KgqbZExY1zfIv3Q0i
# DATA 76qVmBfGTW3a4ivthD5HYQaTNKCtycW5QrCKybNiCsnwurMl0VeDn0TRCC2VEr8okFsxnrghp/eg058C2nkAnhl7w0kYB31AI+AD
# DATA SVxJZklvhJO+DCLlZVk1BtNazRTsyZ0yjeEVLRQUeclbz8K6NJ+x02XSRsDDZIFQ+pVNJOgaSZgn/diTz53lF/BTIsA2oycou1h3
# DATA oc0+jCevzELmhW/P/4GOj+f/nRwz8ICJxnk4YIqd2UkBRG7oosqG1Zhm8U3zFrSkmcONfIZ3t9+9GrbuhKe1pRi5lPc1WN9/RoAl
# DATA mMCVVWQkkomXn/TguGLwA51yUCKQREF/eFBxXPbDs381HFvEiFbFAcrwa0RIPp17NKK2656zbjc0XWLYYRFdbNbW10raoUL8n83t
# DATA ELELHakZqdTSnS4X/090UZzuP20dTNvj7nfoBZjt/7e4dPfeku3/t7hwe3Hh2v/ve/L/24nAtt0e9/oA+BCDoQXyhjIO0eO33xNS
# DATA LGbT5e2oRPr33oCSzoIlYkwJpo+zXAD3O4NJ/wL+fvHhdNJTL1C8zMU8APk3YBdJBRc67FCE1wy/OXL783vHic3fcZS7czfb6yIa
# DATA PKmd3Lw5jGWSALG/PlxpLT9El/kVQ+E7089uizwajX0MfMQ+I6vm+Udw2tYREC+kzQ3DMcS/v4WL4hUxrW8GHn66L4Sup4BTdfYp
# DATA +MhgPMEn578JZ/rwiTFrGduhzAciIQgPe2imNAZ5E203FrqWjfTL1mt4s/K0LRi0HOy7dxbyAGrSmxNQVg+gRcX0hAKeShYXEjD7
# DATA RuN36Kn6s5GNVqcL+6DX77tAkrqWLHOabUijU6ZWMEk7Tqp2Okkf2fppMMWi9fVj1KEDOXytAoQEmWgL90tY8sQ247XkgVGNzN9m
# DATA +djjfNa+/1rGvnG0NxxOWpKdFsSwlVhF1pmI45FYZEKiGfaFJFNjlUtC9VuGsZYlgAQ0HfQmtVQFTeJFxIfVqixNeVTvldDeV5Yf
# DATA Rk4K5PpzuVcctccfoGadXiLUFwLLCFnzuINoeWK4y+jg9bPhnljgotOAzTcaPhUv9YdxDMPX730QSUWlOItNxu1B3INtDw+WruZR
# DATA jOLLqx2ZE8DUldJUZDhRuAid3Vs0Q4ya1CFCe5Sq0FSIBZCnotujrKyTwzr6UdRkeg8awSKltdodpOoN7RJNzSGAyvGoiEJuBJwz
# DATA V+yF7b1+ZGgZN4fxpDY/jcfze73B/PgoKO8HiWZY1aSp6BARqjyFA5ChpjO0legRbyyokFKoC7KHo75UiSWeoiaHtJYqmOfcmidq
# DATA JaSNQKFJ1ir9eXgroyDfKhPnDFaAQnnUlRtkKaCgZdE0DkOIxPCJczj/enrY6xzWSGaq4I+SlMrMxGHidUIWxOxTJA3xVoqliZvy
# DATA G4Aw2ns64QTvPxUPYQ2FUPywzQziQmIH5wLtrZ4dmms01sjnJFJOM+mPhzcq6MoXw3ZAiUimMeQVpyG3LBQZ9XI7M0r0lOfjbf/u
# DATA E6nY8elbjkb+jH2kBE97U0rPRjjenygW+OwbHkNpC1HDyxfKYoysRwRRug+JS/ZMyMJYQ6KemtEtjnB0uLZ0lP4Uu0WipboIjptu
# DATA YDGNhXL8SHak24vb46MW8F/woGBSRaKz98CibxNkyGqxGAPUtHm2Pi92KbP+ZcFjZPkylRzIFqBzAxWGFIIrwXIAcpzgYBIldQyo
# DATA q+jHC6qKftBjB3yDZXRdyNvOsN9ngKVyGXdjbBvx9nJZsB+iuRriQmpGJ+7hDgNpRUaCeo5ry53OdNzuoO1iEbRltHB0NnLJqZpF
# DATA b+oMudKMF2AijDdmrZ+EbGNoNLGx4tx3JMbr6WE0YLB5Dh5r9/qG5tLfGLv1pkk1g0vkXMVpJK+XLbqFsxfyL8TifQHhr5/atH32
# DATA +ZsB+SehT/OX0gKbKsIgP+Ab8uK3UASYScEpGj0gLTBatTIKRXu8zC2JscNwDQBCnbLpfOcYbTmRyLzvMi2FcIYQB+yaatFWHWCu
# DATA V+tbucC/uBjqUlzhn43FalNhUclr1cUmqF0BZT9skh7RvG+yTFkqs0wKFuNiFpqO2XyW6Kud3p6f/Q4d3IGKkpbxr5SWv5hw4wvn
# DATA xbQ7Ajr4EFT6w84HiXMZOMIjhMmAT5Di10ZrZau+vBN8SD+2Vt/bkt/XN97eePhw4z1LUiH0fiE2jqcjgMKR+CT7Yzi9OI6tiJXv
# DATA gJ+sre+Y2CfZWChJPBSZBkC/0Vp7sO4qbX8SHe8NhXi0JltaKGZDslyoVX6EFmNU2PA9+1gK02SMGSjAxGlTXCzAPyW+AsAqrfpP
# DATA MzTTCVlQA5K9vIUhMZgZYDGhEmJQwBH/YTjrm+n871tEQzj/B4y4IV7p10aFttnDXE6G4eNi9owMsBu/ycGsVRkdTNsFBvP+E6rV
# DATA fpWqQ/N0UEoU4Z+bjYES1ZTbB+CK+B2ZADL1/4sLd+/due3q/19fuI7//14+r76iDt6QgXx0PDkcDm7P3bhx4yGnbodMQEQl0kmt
# DATA AuuEU71TGnfMcIBwcJDXYDycHhyiRKik5tyGgcN2DAYB9fOo3SFLAQC/oB4Dthy6CXpfQGbZgpjgePKOYI39q4AXECKk+g6uVhOq
# DATA Nt34ADzDsjZgZdNxX9RVGVPrZJ3c2BLcho1jTjWAeI9Ri3Z4QGxi7x3GPJ+j7ORoUGd7fQtd/YUkZ+RImFt5uAYnJpzzPkwwqVyk
# DATA hBHOrWys7whBrL4FWFs7WxsP8XFbDAFl6njYD+e261vvrq3U7TMYg9QhxSg14tzj9bWd1tbGxo6WbXzOYnObj7cghQckIk0ps/xk
# DATA UdS8s/ygvo0hUqjF4Owu3eHTASpyMFKKkkwyDC1lvQg5tecxvwDOHL2BmEoGre3tyzsdQc4D8UJx7tHyT1sPNx607r+/g1UaYfNK
# DATA bUsppMbDAzHWMWfHGcuZFgQFGIqIZl8Koic6PEasik0In4wPgz0wsYl1JMZhRM/EJc7uIeVSKUbHeExuPw2YDGUkOKwxOr8RxdVA
# DATA qdnqQcZHvMDKKDpy2wk2rDyq6OECy0chZvOMz7PaxEgnyNoZduEQ9cks5rIRUv+gH0pT2BjlHUQyEJonWpSCY6KT+nAOLZp1wpGH
# DATA I2bUTWpuHiPdJLP7PNiqb2/bYrfTYcqRIucVVQqyX07OzcEQ1GIYAQr/FDznb1mMNcLaasCSDyCfrw8nbwM5ONFkRgEnIY4S+udQ
# DATA Zg38i+rUqLsMGN+iRXCiRkoCJHUESWcol9iAkhfr5ElviLo4WUGDS28q9AJ4STALsaQiTEMDPEgQaiy1IQAcSF5NgmDBfKh9oWDh
# DATA PRXyZayQCmhOK2BAflbAmiCC1roqG1VM9r5h9KLZkA+C69NR+1lhoYRTUXb7okemWUwUWSHOQm2p8Yjar9VEqfQiLmOcQ3BKgxCF
# DATA 3WcLC+XdZ4v7u89e3xdffrjf5JRp+GxRnEGXFppzdid4YqDdBc/VW0HjJGzrecSSAEafmAg9KH7j39NmsVFeulN16+AshMuUZV4U
# DATA NOfL3Ic5Dfkdn08rleJyN/LvqjoMJ8kLbMd4fC6hqfWnevWul9kL1OF5xkK1TxjqTGF6WElvqmJ6G/0rHclWXHeo2FlPSnsx6kcc
# DATA baUHbHSIMOns/cmPhDzAsMtTgm7VEJv1JrlqwsoN2QbANzyTxfMmK7omqovdzLGoI5DLDzZpLtJalK7/HmC1ElMXnFu/jad1eZnG
# DATA rYHjVm160zTqIUB3lAIv93h6VFCFNrDAZmbZgjkUZvKIYjLVKDpnqEbUgoWq1+XDnSvOBNZHkyJYXpTPXLcXj/rt46CNEXVtyM0Q
# DATA 3FgIGGzgRsX1P8gmWcMrMJHKVoiqBinrzSNBoHIjWYOxgrxNSNa3gkV5Y0UMPfCdfjQo0Lj6Mngg6W5PMKOG9SwnrmPyxwM2VuGm
# DATA dYrGHeJviwsLnneIAKhxN/GZebMWt0mxsS0aS0ZfpvQbkllW/SzUKTTqt0cxpDjB2RIvWVRZMOrZF+QQH1JFJA89BSL0tgS3r2Ki
# DATA BxARfgQN2ZLUZdQrL5nbfXJLORXsvNMXpGDJQ4aTpVQWC2Ihxi8RPvrDA2b67OnAey7kTIVURZ6MnJKrYMqLZE7IvNGVawN0vFcI
# DATA XqI4XUqOZGwXS7/GMqCZbkaF3+93/erV97Y21h++L3WqlrK1/tOVh5nK1gRCgRLFgE8ms2RWXcaqnoegXGg8nBKs6DN3qvTkVQiu
# DATA SIZdqstWglHy+9V3KHjcAzggn7ES6KahIogR6fQhhfF+1/WDMriUVq3udzmuP0mXLaTuAh2A+GwFcR4THQTKhyOSdgphA2QEyqs3
# DATA Ge/jDh6+9n75taPya92d196pvvao+tr234Tk2lc5OKI9HsWIJnol0DkEUmbBL6qKvCRCFVEbTif75TcgGhV6HtdCdvOQMgi3SXoe
# DATA JbvFaExMaZGxPm2iyUWVy5ub9fVVlxRTHazUcINGlVpadR3gU8Y/ZAhqsg1JXHGlnIY8Wsqzg24W85YsTuAQJgmIe3BkyqYwg4lR
# DATA 3jmJbpVgZXJZpA4xDk4qJ2QG+P2OFC8QuGXxWeZX2UNjirM0QlJpYvQO3d20xeeKOLt1DgeNyuP15XfFMCzff1gPU1mwbEtyamaZ
# DATA vrZWzVUg6V7/XkdM+3yOhmMJK4JBT/YsHwkewBBI6DcImBn0nMdv0HFCqWy31ra36g8KshCJtZEaxZJjFPUJYDrotOmgYZbPUB+W
# DATA Yss2ylHr4yj6QAo0iffL9vtOF0E9VZPlwGmjYD/todFUA052jykYGF9UGA6y32ZJ0B7xLxiTJ+j0VthDnt1YogOLeqJRhcfGQmrr
# DATA 8iMgANND4PrN5TB4WDqrz2hNNOjySQYGGbLNFsZhGT7AqAHRIGjeZFD64Cf19/FWSJ7nepz3ooPeYJBS0P36g7X13EUBegG1CbZ8
# DATA BPTQpYPyDW+Sp4WQC36k78prDr3yQIWNrfrq8spOfTUw2tDEPVg80eByAdupyOoLcfwRPCrWmFbWmue7EhAqeY61DFp0em1QHhN5
# DATA /L6oAkAdn8zcy7XgRNZImTtLijNyXlb505Nqj8UcykJo8FR5SR76QasMVWHuRHmzctAf7hXCm1Kp0ajeuwP6InxIPeWtORYSSuLt
# DATA 20saOoyqBPGTK8/QJiCIi61KwHcSrM4ws+I7dOQxxHjc1j38zhhvcCMhswYW0TBebxaLV35QhrHQe5AhjfeirCHxbki+hMmX2p5e
# DATA ZotK23VS96uMbYjxOSa9wTSa8wS6GCms0/l/TvZpno4ILRVpswLMGc5Fgtv97W58s/BWNXoGxrHd+FbxrQJDwrSaBnpM82ZRPFiD
# DATA hys3iz+ws1aDsabyqFj163w0ZyXu8yHQyVNB6h8iX/mQpbwPdWDkh4Cx9NYH0fGHsGWCkgxilj+M2/3Jh90YoQOgM43FJta8ljLK
# DATA conRw0tNw+MNU3Tv3tgNw6L3VdFwUIhgCcXgL2vBnWpqgJLDU+kdd00lBMnEgqFiEEVkCNqMwgm1H9Gf8BvcYu7u4QvEBnADcpp+
# DATA ipiRNXG1JJFe6ERvrEXab+CP8qmnukrGJtSUMSi8jUsVfuGt3lGx0J5ODsUS/zmqEgWhNKq1JhHXniCAaPyhmMhepwg0trsNmDTj
# DATA cHfRKNvcVN0aQq5DFNa4IXjWW7t7FnGK69v1la36zoeby9vb721srX6I6V4+5G2z9ZbYNz8UD6zW13fWlh9+uLy5RteWH++8s7G1
# DATA 9jfLkBap6BbKlanOFBt/uzveHTRvheHFOjBbqGjsxrvbzZtviVpniTIf/qAYllKFg6xm7O5Fx39ldNKEgEr7vRfaNJBVfgFgecTr
# DATA Tf4ryrhVKTdvVufnYeji+R9Xm7eq9K1568eJMfxxduufLe7tNhoL5beaNxtBeV78++Py/yWtRYn3JKRX57A9bncgwBqBedQvsZ7w
# DATA SVCQmhchPmISgtwmmJR+GxfT7aWAfBytG6/UgsWl17NEViXQrfJxMeCcnTFFfbfjCSG5V4Kdw0gpbC3VHWkqwXOEsNrRraICMHws
# DATA D9paannyE0dh+ZUy905INwxvAOSIbCxckt9P+XDbB8TeSUs5orTYT6WgLfBbZAQPjqYT8D4OHuIriEFfgnYOBDuaYIPBe4KcBMTP
# DATA 9oSA54NJ+8AwvY+GcY+Pyjrak0Serfqj9eUVSDm1Vd/c2F7b2dh6n/ICTyZH7cG8Qr0pq+a69rNUbDRB5/POb6BN1Zx8RvGt+sP6
# DATA 8nZdRXtKsx47rRS04imUiZjETlc5EFLJdA9cauexxvkTXfHpvPQMmqe5eEu5dbTQdaN24nrpnxpO8IRTFtdOwuUO7EOgFgEHDghI
# DATA AXzUJ4MuV38LJdoSZG4X5ZZX2EBYBYG83IFroSdGN3wsqLC8fMB5sfUUmOeI8JTeNBw/2XunoJw8jJQZIISNo3g0HMRR4gTK10km
# DATA Wrp7jz1J4Iip5hq2P/E4WMX1E5eaQBx5G80ECjaJytiGVW5dQL28DMWIpYB9xGIY1aN9gEotTckFp1bxBG/97CvikPmT3a7g6fIf
# DATA 4JPtAydac2zX2R2398HW0ouxPEytmXhoJHZ0mZraevIyHee8DtAX8EK3wr74GjMk+SSJN9WUmTAFIv+oWIMitlz8W3xLDI9Z8oxO
# DATA vFvf2hZSg1K+jfHcPZkK1l04ao8AUZXLk6DnkMlLoyQNjgvwEtDp4p3X77xx+96d18mSAVfFToRFXqYtPHbUpFtBYaFUFOugcCco
# DATA 4+qgcnXYrOVOU8202PiPXV6fbtSEj1MAhVnjxwHCuJwBO/eutYoRV1qi6uYahu0dSETIVMXyv7F6LUR+P9HkX7xmXTzgWAYPK3tS
# DATA XIhSQSmN/Pzx47VVfhXFC/yac2X99eP69k56u2JxaWS6obRkxPyR2HXkL05yq6CAqzO839gBwuMENmfgbovftolM9DlL95RfIf54
# DATA fXv57Xprc3nnndBqUT67pnw4YdVMevXpMVOUpAfLgGala6g9dtGw9PPpgFgGkaiiSqimci2ZRkXqe2Oh6Sj9KFgUzXJmenD1RpH4
# DATA +vLmZouOUihW+zC+wNO5FlBPGD7L1CcpRY3VNyOEAvQQtsr1b3WtNThC7APC58m9O6dS08AahmSXpCIAYXIpD5ABIMtshJ4Gvevt
# DATA pUwierS2vb22/kAOAO/KoKUAzNejdqcyiJ5ycQr+txSw121Jul9X4sO2kDxQGuv2DkD0K3p8x9LpviTEd1K6Vqn6UwfFWxYENFUw
# DATA F24xkceAZ8iQ+mITQZBdjBUyeEMCDoJ7IIZq65kD5xVEHWNHdsFJGBOwED4Z9qdHETgCNywXQeUd2cDXSRWF3yB5E5XY2/cqVwrG
# DATA EsAnmTlTHie4IGUkBE1E16+EAzawmLylKwVK0o1bNlZu5NWwKKSSpWaxaWh61DIUs3c8goNXuNcbmBCPBAjHzKaoAR+rySrZvboF
# DATA cQLiPrCq0zmf94LpZQBbRUM2pOmL3rTonatqPdp4vL4DFb/9cG1lx5MMjYt3DHc4e1LvJWv1Ubq9tUhEYKMCOSSodze9pFV+irQE
# DATA 6ikvwgpin74qyaXg044ugmJWel2EI2Anyyqacy+a94mnjhOGy0KCEDWx/PM0CfgKgLtRt8UbKW4M3enRKC5Ie3QxFdWCA7YLMzBf
# DATA QUkgjvhA2JCrOCgQf0G9gXTrlOgWLhauA0iRBLyNe6CYMDFuVQAMB78E5ftoeje6RtEVvn6hIwhFxOJL5ujALdRxJBoF4B1Q9XBQ
# DATA Zs+E3QFfQ1haG443P9aFj3R15MV8wAEbJQ4+d6c2kTpSYwskoTJKhB9hiCDZrysMjbBcHgyfii/cmguXNKaRSi1BHgoQIEVIsKCT
# DATA nxyzwGhILoYGCABwAfOsDxzrWOU9FbwQN7U3Jd1BTGe7G0wAO4a21agttmwcbqUDShUxVeKB9I0zIw2BJWpK2fSlBEyJrUl1eRiV
# DATA jsvQ0qMJ9popmMlrPOJiH4hMuTFLXOOG3V4KflSzBaBacGfhh/cUZvmhtimwbpRwjHfHCLGD+iBwzw+bxT8juUmmbEjKSMpHEzVS
# DATA VRWT3Wr1xIpttUQT+vtkWzYjlsXFSjrZqUf0EUe/YZ5zVHUocmFdSUd44xxhlunue0Zh7ScRtzuhmrCGJas8fteJT9Ah66Qv7Sbb
# DATA jAbtmttq1+LO+eQdb/eeDO1i6FkQAsBLmyKc2PAfKLs5PSVYq2yNH37CIrz1jZ3W2ro4iD8EbzBdtVQTUcmNkH97YDoST+hhAYcu
# DATA JhippgQ3APM8PDteTOHOgTO9L+OUPGDiwBLlJHwAMmPErsDTSdoHAjktUn/rhmyJIQkzQImT+o0RBwOlKOJCddhbugPpR+DxfK5b
# DATA fnWHO6ipq60QQlXYP5waN8zFP/g8FN/1BDgNy54FpmPLDVEtUsMXUdM1+rIkl7oG8nQiZyt9TBxhFFu0/K4hIQ45FkARjiOT6+QB
# DATA HwCLyzc3UHRDiOsY0uWfIZ4lUaYdB4RhjmLMphEewGTAIx3wjPijoKzfNQMJFkDx+PrSQkqcCrzDcW9YY03GT7IvRk1Q6E59a+vx
# DATA 5o7FmVSTsWeiFIIdFxJUVbUDkMLNxAIm4YmumEkNuLvq3IH2sANQzYQOwPjsAEl/01TAlGVcHHFwCs35qbFdJcOrmYl2DtuDJPdE
# DATA nTESACJ7kAkBFMbtDmHieDmMvIk6U4NxpgVzZcl1m6vgIHD/8fb7Cf/PY18gFXkPJ7tZAcTLQyG+9X4emSuQ+l30TYavlFX8k+bS
# DATA md4Rw9WZfDrJR9lc9C1yNqTpIM6saEltchfd2XSoqgoulucLibJkHDmEzH4wbnejHHt7OodHhuPlVKJrqIQwx586KiSK4dNWtxcj
# DATA bpkFtZToCIQQynYiu4AKibSO2gNRXJdsXkisM/uxufyg3nq09mALXUywO2tbFk9IXQPwM2UF0K3vlP7Zmzz3zjl78RjqQF8Md0p8
# DATA TnLvrWXsvd6XNcvEjVv9TPfqurDI4TAIWf/sjl1iw7ILcHatH2XsWhea//w7hnJkc+Uv2iggoI7C7PU8VE3WY0xuVQvbWl+nR8WM
# DATA RTTGxNW72WvSE7Ht5NdIpdgUVQphMWYiFbJOrYwwbwAGaAAYmtAcB5aU7ddCivcUiKFWbVGB6gajLz1qPwMlGNAAPOCq5/Cl+6D8
# DATA QaVcan0MUge7ihb7SiydQqasaMz1w4VeN5SMVlwC0UHtJ5Z2yXL08BFb4ZJYVRbhzRDMxHFxa6elIohYXqolQ53m/O6eamfJKap7
# DATA HhyHZT75lJsnt++d7vKDvqiuC5BwyhK3OuwEmshgKACotYUFmGRLVrikgHDlJ8ILseZLb2LOplyszjhgJrexPGdHMvonQAxAP8JM
# DATA L00EtS6De6CjlpIxbYWcVFp0C2x1xhFHP6FEMptZUnQeIqHogD9jvUBuG3ZDzLcgktRttwtYip8FNNQxqMmoTuJ30SOQpEYY4qKR
# DATA a7dmDp/euRTctzGFhqhR9B/7rlh0VaOv5Vc5BrotTZ8cciUS70tJvld+jngp8c23eSgx7GV4MjlGeSJcVdp4AmxtrDxc031Lpl+l
# DATA HVeqKhHXBnxCw2bGbKI/BBdMc5lWLq5JU7mgvjf9O6EjG92kpC9+meAYHApggLq9Qc14c7X+7vrjhw/xDsgFcv1Rvin10ydCvL64
# DATA sOCXwTOW9crGo82H9R3c+e2lnY8eNLSMlCd0pvQLxlFdTsLp7ZtM0E9OHCBPMAGzh0iGy4vvUgS5lGCF631js87r3StwMGcyQD2a
# DATA HjygHGvMsrZME/rMTLW6H/vHc9BKARlB3eC9BTdxDeYDaJF2k/tJ6np7/SSB1xM6dxan7ELsoWljUsPaDGNvL2Z0dPuwAk1o6pV0
# DATA t2hkTEJwHq/SDWpMEhzg83SFGBTQqUAD9PSjtmghwJntjYdPY0hOzFoLgJ4BCphE/eOKn1umqUNSD/zpN3NZWdIFN4s8PJYYMVzG
# DATA 1Fcz3UisVcSw9eydkkOLDNp8uWxqBqEWs+vELqMV0d6dknmcpuMxRx7CO9oseMEQ0WJasV5d8s2bnPMybD8RnUc3h6p6iV3L2blG
# DATA NUm73fCDyYOswjUTD7kgbIaMRYNyapr9OvLcA8mm3FA5MjA/TFAb2ZkxkWOrVegNBpEvKBevY5wowx2Qq7R0tHZtuIwDioDlpSQI
# DATA uQWY44LkwIDe8sgtXtHdRdjW7XRwtkVtBcSUgrEh4cK4v36/mKkV8wrsMg8ZVCxErbWNFC2TPX6Zu5s1zBbVeRqVPN3wXD5DnwEs
# DATA qxTcbPkDXHVVF24x1/8Qz5fWhqa09NLXIXn2pjstdOUvGSdxHUuBjial1KP55bXOKWqXWezVb8iepcu1NBQvpc+8pKU9q4GpjZuF
# DATA LnipDijHJpp1cOeRs+0y7HxVgfvEev29+pZT0avBxiBSmLooaPxsKDra7gM/jqf7+71ODx27IK5PxihCiBZoHWBU2uIAd9iLEdQm
# DATA EYpuAnWZHI/RFRQepYRZqObnYUzsFkxXA1ygDJTLYrWMV7j0ZmoI+Msje2UjfOU8M6SUm6F0V56vdGDyKdKl66vWtrv+rMx6/H26
# DATA lCI+VRL5ftTvaaruhEre7wBTSlXDz9TZfz+qeVMr/+eigs8l416lQn6G8xIEnFsPXUgNn0nAV6V8N/Tul9G4u3rrtB39pf3OcmGT
# DATA Z+ise4P9oU8zz2GlWXDhOhKJEIBylxEfXlDPDfdNE4JPuz6D5IpXojjHVrD2fDYJX7HivOW30RtqTaKyg2pOdRxqmrSKnYcs6hLz
# DATA ZbU6tsbeldANDEi/Zoy0f/+mKDU3a7QBIrCxscPxOBYX1U+wIPZXG/etfdLEIcAg5tba+tsbrbfFAufygLKLqfEkngLq6ztb75sl
# DATA IGE7DlzONNGeDpOkczjMXej8b69POweDQXy652auiLN/04l7KLfPp+e/wrxcH8FPy4Mh5VwkUwLWMmAmcimeSbktBABoX1mGpTu6
# DATA clV4EyMKaxBVmCfkZ6bGGmmZ1dX43bfX/jBNVa1BBrQpEekn5Wn0TO9qmIAG8QK1QPxISModml73Fw7mOVK07t94Vyam0dN0or6e
# DATA VjmxzYks8FSFeIhX+J5/AZ/uDm6oEID0dviyShsbU6JDwY/0Uchbb/FCrj5yYcIBaau+vPp+eJGmXOhYdonjmeVgz1SgJkezyldq
# DATA evYu6ehkgjR4akc2lYiyAaFA3Zl1Mrp09a8G90mrDPVRil3ExT9qH8NxCzMutYNBBLjxI8oSo/MsVeZmamcVPfOA1vx0JVU08ilJ
# DATA BkrYxeLS2eB3xJ3/WTNjK8caZJWrQq5OyDP3+dnX578OaCeVraZ0MPn4rj7B7LWFZFUyti7DiikBHv3c2DQOfl9sOZWe3eUKS8g/
# DATA 7RciaMbmaD1a2360vLPyTvgys8yJlWCS//Xsd8lsqV9gplRIp/dLSiEYzpjUmce1PCbPWaKeY3bNFvL8RafqfKheT7aTpNNPdiqi
# DATA 4szi3ew5Tv4HI42O67A5O51Otn+B3zJgJxqBkDgzR5G31acp4vIlDDuZ2qjv1Aj+KqKk8dGDMGQgiDBADXs32DumGNPRsDeYVIJN
# DATA MQgQSBxsoqJlfhBN4JDtKZWVDRCdOizh+UbUEXSGI8hrphSd3V77YDCMJ70OqDAnQ9pfOjIt+qVM9in2+JYJYZ9fDWosh5mmr0vz
# DATA ogT5k28z10w4HHpTyhVen8LTvkllbDJp2dxV0nOCllFxTZOCAfjb72/v1B+1NpdXfgIZU6RnkzgIbj7eCbN66s2baqyBFdx5Nu1l
# DATA MOgSAThG+tfvZtWE4z8rY6uxTcmErXzq9SqsLqXe44FzA96cROiX8w/JJUHBcUoq3o96sRiEAxv8J6FSSn1a5YAZ9J5tI/5iwcxx
# DATA Wdk5pJSIB496z9YGJSsBZgVfQl5Fr8r0AAgM0Jrgq7GpnAFtIFh7eMW5Li5iNxhQNHgpaHe7vN7j6Ui0CiNB1ItFzzuA3sKn08Ld
# DATA hE3SU7aCjxJtL2DMPbeFhoTzhxb8aUWLZt4BYodHokxRDKs6E+ZVaxESIsGofyxjycQSKCGGmPPW3rB7bONq4EPqxOmxR0SDbkvi
# DATA ChbgqbSHCEyxEK4QhGYZADFkRkwJqOhRUnoKsCAWSwixiGgLYd6qH0aDg4mUuMGYBf12/U3xdf127Ov9UzRMk4iBZVhDfoiTl0Z/
# DATA ZmB8NlGZcABaPCPchjzI8z5TNMIKgGjaHkctRgvA1nBvGR/BBCUmiATxz30EJMaTD9ZQTLfs4r6HlHdn4TYIWNK8Fb69sXV/bXW1
# DATA vh6e5lDxytOFzEYKPpoP6jvkbYt3SM0M+WJJjgiz7eG6YUuAaUbjxr5w/hDZHPVTOoIYBJ9COA9Kbgrtn0/1s81qjdJiQ9FkhXXK
# DATA bF5tSw+i1IZKdMaU9tCbTQnvNJ+NC074iXA6XPruIsjSxxSrR/Rz+rZw+WEkguNo3ou3hkLJX7J2yx2ZomAvRfueyOOcLdvc2H7Z
# DATA pvWRIysKM5hQCxI4Jjl3o5lJYlweYUurME+Lt+2M24N4PxqX67C5Uawgq9/4bUEZlV4smGNvolVzC8GP4NRS0M+gytIGyb0yYmac
# DATA TwMBkWYP9x2E/XTaUsx0xzBEWChZIsLh+EwYL/QVcIFAvBOMi2dcsq3oSQ/VC6ff95L1ESa29CWJExfffLtD8ZT/Naly6e69/0JE
# DATA CTPmwXDQoWHfBW1qTs3x/9CghmxLk8RoK1ZIXtLtauYn+6VL7Q2pRE5i4TV5/2cgb1uN+z0RtknTCdvMVdBxukxtHQ7uWIcDMN29
# DATA vfF4fdU9HHynalGrQT8kDx6lAILlZPqWkr7njtinstRIuk+X0CW582iMRXfYEvIgwMNZZ0zzPvAE/wOkVpGOOTRNSa95eEohAhqv
# DATA KKg+JGHjuh8L0HnZZ+107+PPwuywZcYU3N5Y+UndpHKzPMtjFD1uTOXTRCqgyEWnJNUwhLmOD1W9xUqg63umYwIrqvBPa3+IyYIw
# DATA wWoP/OE5uSbQUasFUkyrFcqsx+MYHTnE+sPvleXxwRRgDDfxjsq0BRbSlpCBOq1W0XgT8pO12vxKQbs4ovPmJmrAGWgYf4nz2XA0
# DATA mVcum9Jy4y3M3Gk7h0NANq4RyDGKh9pp0kE2QJh0GXQqhqIskTDxWRla0szshoyDzHyIlOfFN9Pu99t7UT/jPprZsqsAb9D0AlBt
# DATA mnGf0XsznmBcSm4EB7Pys/gHnpb6JwhVxc00mvbYxrrgoktuo5tv/RmcxbemlO+G3EpobSvYasgVArSikyqIiip2KKyOA5pLM2/g
# DATA W2TewK9iwPgbzg5/x5ng7zjqEh3dXy9RkIkzCcD7blUc/ITfeaT5F49qdiUJ6rQg3WwIV7fqXBXwitDFIramLqtYQYdVOWzZhZlr
# DATA LKNEjT+BF/Fnr6vnxodKT3ppt6ji3F9cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/r
# DATA z/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/8vO/AQ68gx0AeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
